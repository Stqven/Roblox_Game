-- Test only, built by controls.project.json and never published. Prints PASS, FAIL or SKIPPED lines
-- for the action rules, then for the same actions sent from real clients through extra Scriptable
-- bindings. It needs no key to be pressed. Never press Ctrl+W in Studio: it can close the place.
--
-- The check that actions reach only their owner needs a multiplayer test with 2 players. To run
-- everything with delay, first set the inbound and outbound minimum delay in Studio's
-- NetworkSettings to 75 ms each.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local StudioTestService = game:GetService("StudioTestService")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Actions = require(Movement:WaitForChild("Actions") :: ModuleScript) :: any
local Simulation = require(Movement:WaitForChild("Simulation") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local PureTests = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local NAMES = { "Sprint", "Slide", "Quiet", "Interact", "Grab", "Throw", "LetGo" }
local FORWARD = Vector3.new(0, 0, -1)
local EVERYTHING = { Sprint = true, Slide = true, Interact = true, Grab = true, Throw = true, LetGo = true }
local NOTHING = { Sprint = false, Slide = false, Interact = false, Grab = false, Throw = false, LetGo = false }
-- s, long enough for speed to build up to the top
local BUILD = GameConfig.Student.SprintBuildTime + 0.2

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[ControlsTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local ask = Instance.new("RemoteFunction")
ask.Name = "ControlsTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "ControlsTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local directions: { [Player]: Vector3 } = {}
Simulation.directionOverride = function(player: Player): Vector3?
	return directions[player]
end

-- How often the server has seen each action pressed, counted every step because a press lasts one.
local presses: { [Player]: { [string]: number } } = {}
local printPresses = false
RunService:BindToAnimation(function()
	for player, counts in presses do
		local character = player.Character
		local pressed = character and character:GetAttribute("ActionsPressed")
		if type(pressed) ~= "number" or pressed == 0 then
			continue
		end
		for _, name in NAMES do
			if Actions.has(pressed, name) then
				counts[name] += 1
				if printPresses then
					say(`pressed: {name} by {player.Name}`)
				end
			end
		end
	end
end, Enum.StepFrequency.Hz60, 3001)

local function resetPresses(player: Player)
	local counts = {}
	for _, name in NAMES do
		counts[name] = 0
	end
	presses[player] = counts
end

local function counted(player: Player): string
	local found = {}
	for _, name in NAMES do
		if presses[player][name] > 0 then
			table.insert(found, `{name} {presses[player][name]}`)
		end
	end
	return if #found > 0 then table.concat(found, ", ") else "no presses"
end

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function fire(player: Player, values: { [string]: boolean })
	question(player, "fire", values)
end

local function held(player: Player): number
	local character = player.Character
	return ((character and character:GetAttribute("ActionsHeld")) or 0) :: any
end

local function humanoidOf(player: Player): Humanoid
	return (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
end

local function speedCheck(name: string, player: Player, wanted: number)
	local speed = humanoidOf(player).WalkSpeed
	check(name, math.abs(speed - wanted) < 0.01, `speed {speed}, wanted {wanted}`)
end

local function become(player: Player, role: string, status: string)
	PlayerState.setHolding(player, false)
	PlayerState.setRole(player, role)
	PlayerState.setStatus(player, status)
	-- Time for the client to hear and switch its contexts.
	task.wait(0.5)
end

local function raw(player: Player, contextName: string, actionName: string): boolean
	local context = player:FindFirstChild(contextName) :: Instance
	local action = context:FindFirstChild(actionName) :: InputAction
	return action:GetState() == true
end

local function setup()
	check("AC2 mouse lock is off", not StarterPlayer.EnableMouseLockOption, "EnableMouseLockOption")
	check("jumping uses a height", not StarterPlayer.CharacterUseJumpPower, "CharacterUseJumpPower")
	local contexts = Actions.contexts
	local sprint = contexts.StudentContext.Sprint
	check(
		"AC1 sprint keys",
		#sprint == 2
			and table.find(sprint, Enum.KeyCode.LeftControl) ~= nil
			and table.find(sprint, Enum.KeyCode.C) ~= nil,
		"LeftControl and C"
	)
	check("AC2 slide key", contexts.ChaserContext.Slide[1] == Enum.KeyCode.LeftShift, "LeftShift")
end

local function addTestBindings(player: Player)
	for contextName, actions in Actions.contexts do
		local context = player:WaitForChild(contextName, 10) :: Instance
		check(`{contextName} exists`, context ~= nil, player.Name)
		for name in actions do
			local binding = Instance.new("InputBinding")
			binding.Name = "Test"
			binding.Type = Enum.InputBindingType.Scriptable
			binding.Parent = context:FindFirstChild(name)
		end
	end
end

-- Typing must stop every action, and no key may be stuck or count as new when it ends.
local function typing(player: Player)
	become(player, "Student", "Alive")
	directions[player] = FORWARD
	resetPresses(player)
	fire(player, { Sprint = true })
	check("input reaches the server", raw(player, "StudentContext", "Sprint"), "Sprint held")
	task.wait(BUILD)
	speedCheck("AC4 running before typing", player, GameConfig.Student.SprintSpeed)

	check("the text box takes the keys", question(player, "type", true) == true, "focused")
	speedCheck("AC4 typing stops the sprint", player, GameConfig.Student.WalkSpeed)
	fire(player, { Slide = true, Interact = true })
	check("AC4 typing makes no action", held(player) == 0 and presses[player].Slide == 0, counted(player))
	fire(player, { Slide = false, Interact = false })
	question(player, "type", false)
	task.wait(BUILD)
	speedCheck("a key still held runs again", player, GameConfig.Student.SprintSpeed)
	check("and is not a new press", presses[player].Sprint == 1, counted(player))

	question(player, "type", true)
	fire(player, { Sprint = false })
	question(player, "type", false)
	check(
		"a key let go while typing is not stuck",
		held(player) == 0 and not raw(player, "StudentContext", "Sprint"),
		"Sprint state on the server"
	)
	speedCheck("and the player walks", player, GameConfig.Student.WalkSpeed)

	local flicker = question(player, "flicker")
	check(
		"off and on within one step leaves actions on",
		flicker.blocked and flicker.canAct and not raw(player, "GateContext", "Blocked"),
		`was off {flicker.blocked}, client on {flicker.canAct}, server off {raw(player, "GateContext", "Blocked")}`
	)
	directions[player] = nil
end

-- A change of role fills the stamina bar, so that a long list of cases can't run it out.
local function refill(player: Player)
	local role = PlayerState.getRole(player)
	PlayerState.setRole(player, "None")
	task.wait(0.1)
	PlayerState.setRole(player, role)
	task.wait(0.5)
end

local function sprinting(player: Player)
	local directionsToTry: { { any } } = {
		{ "W", FORWARD, true },
		{ "S", -FORWARD, false },
		{ "A", Vector3.new(-1, 0, 0), false },
		{ "D", Vector3.new(1, 0, 0), false },
		{ "W+A", Vector3.new(-1, 0, -1).Unit, true },
		{ "standing", Vector3.zero, false },
	}
	become(player, "Student", "Alive")
	for _, case in directionsToTry do
		local name, move, runs = case[1], case[2], case[3]
		local wanted = if runs then GameConfig.Student.SprintSpeed else GameConfig.Student.WalkSpeed
		for _, keyFirst in { false, true } do
			refill(player)
			if keyFirst then
				fire(player, { Sprint = true })
				directions[player] = move
			else
				directions[player] = move
				fire(player, { Sprint = true })
			end
			task.wait(if runs then BUILD else 0.2)
			speedCheck(`AC1 {name}, {if keyFirst then "key" else "direction"} first`, player, wanted)
			fire(player, { Sprint = false })
			directions[player] = nil
		end
	end

	refill(player)
	directions[player] = FORWARD
	fire(player, { Sprint = true })
	task.wait(BUILD)
	directions[player] = -FORWARD
	task.wait(0.1)
	speedCheck("AC1 S during a sprint, at once", player, GameConfig.Student.WalkSpeed)
	fire(player, { Sprint = false })
	directions[player] = nil

	become(player, "Chaser", "Alive")
	local chaserCases: { { any } } = {
		{ "W", FORWARD, GameConfig.Chaser.ChaseSpeed },
		{ "S", -FORWARD, GameConfig.Chaser.WalkSpeed },
	}
	for _, case in chaserCases do
		directions[player] = case[2]
		fire(player, { Sprint = true })
		-- Backing away is checked straight after running, so it must be at once.
		task.wait(if case[1] == "W" then BUILD else 0.1)
		local wanted = if GameConfig.Debug.FreeChaserSprint then case[3] else GameConfig.Chaser.WalkSpeed
		speedCheck(`AC1 Chaser {case[1]}`, player, wanted)
		if case[1] ~= "W" then
			fire(player, { Sprint = false })
		end
	end
	directions[player] = nil
end

local function shift(player: Player)
	become(player, "Student", "Alive")
	resetPresses(player)
	fire(player, { Slide = true })
	local during = held(player)
	fire(player, { Slide = false })
	check(
		"AC2 Student Shift press and release",
		presses[player].Slide == 1 and Actions.has(during, "Slide") and held(player) == 0,
		counted(player)
	)

	become(player, "Chaser", "Alive")
	resetPresses(player)
	fire(player, { Slide = true })
	speedCheck("Chaser quiet walk", player, GameConfig.Chaser.QuietSpeed)
	directions[player] = FORWARD
	fire(player, { Sprint = true })
	task.wait(BUILD)
	speedCheck("Chaser quiet walk with sprint pressed", player, GameConfig.Chaser.QuietSpeed)
	check("and stays quiet", Actions.has(held(player), "Quiet"), counted(player))
	fire(player, { Sprint = false })
	directions[player] = nil
	fire(player, { Slide = false })
	speedCheck("Chaser walk again", player, GameConfig.Chaser.WalkSpeed)
	check("AC2 Chaser Shift press and release", presses[player].Quiet == 1 and held(player) == 0, counted(player))

	resetPresses(player)
	directions[player] = FORWARD
	fire(player, { Sprint = true })
	fire(player, { Slide = true })
	fire(player, { Sprint = false })
	check(
		"Chaser Shift while running is a slide",
		presses[player].Slide == 1 and presses[player].Quiet == 0 and Actions.has(held(player), "Slide"),
		counted(player)
	)
	speedCheck("and doesn't turn quiet", player, GameConfig.Chaser.WalkSpeed)
	fire(player, { Slide = false })
	directions[player] = nil
end

local function oneClick(player: Player)
	for _, seconds in { 0.1, 0.5, 2 } do
		become(player, "Chaser", "Alive")
		resetPresses(player)
		fire(player, { Grab = true })
		PlayerState.setHolding(player, true)
		task.wait(seconds)
		fire(player, { Grab = false })
		check(
			`AC3 left click held {seconds} s into holding`,
			presses[player].Grab == 1 and presses[player].Throw == 0,
			counted(player)
		)
		task.wait(GameConfig.Finisher.PressDelay)
		resetPresses(player)
		fire(player, { Grab = true })
		fire(player, { Grab = false })
		check("AC3 left click while holding", presses[player].Throw == 0 and presses[player].Grab == 0, counted(player))
		fire(player, { Throw = true })
		fire(player, { Throw = false })
		check("AC3 right click", presses[player].Throw == 1 and presses[player].Grab == 0, counted(player))
		resetPresses(player)
		fire(player, { LetGo = true })
		fire(player, { LetGo = false })
		check("G lets go", presses[player].LetGo == 1, counted(player))
	end
end

local function allOff(player: Player)
	local cases = {
		{ "None", "Lobby" },
		{ "Student", "Lobby" },
		{ "Student", "Grabbed" },
		{ "Student", "Spectating" },
		{ "Chaser", "Spectating" },
	}
	directions[player] = FORWARD
	for _, case in cases do
		become(player, case[1], case[2])
		check(`AC4 client can't act as {case[1]} {case[2]}`, not question(player, "canAct"), "on the client")
		resetPresses(player)
		fire(player, EVERYTHING)
		local humanoid = humanoidOf(player)
		local walk = if case[1] == "Chaser" then GameConfig.Chaser.WalkSpeed else GameConfig.Student.WalkSpeed
		if case[2] == "Grabbed" then
			walk = 0 -- carried by the Chaser
		end
		check(
			`AC4 {case[1]} {case[2]}`,
			counted(player) == "no presses"
				and held(player) == 0
				and humanoid.WalkSpeed == walk
				and humanoid.JumpHeight == 0,
			`{counted(player)}, speed {humanoid.WalkSpeed}, jump {humanoid.JumpHeight}`
		)
		fire(player, NOTHING)
	end
	directions[player] = nil

	for _, role in { "Student", "Chaser" } do
		become(player, role, "Alive")
		check(`client can act as {role} Alive`, question(player, "canAct") == true, "on the client")
		local jump = humanoidOf(player).JumpHeight
		check(`{role} can jump`, math.abs(jump - GameConfig.Movement.JumpHeight) < 0.01, `jump {jump}`)
	end
end

-- A new character must not take a key that was already down for a new press.
local function heldThroughSpawn(player: Player)
	for role, name in { Student = "Interact", Chaser = "Grab" } do
		become(player, role, "Lobby")
		fire(player, { [name] = true })
		resetPresses(player)
		PlayerState.setStatus(player, "Alive")
		player:LoadCharacterAsync()
		task.wait(1)
		local still = raw(player, `{role}Context`, name)
		check(`{name} held through a spawn is no press`, still and counted(player) == "no presses", counted(player))
		fire(player, NOTHING)
		fire(player, { [name] = true })
		check(`{name} pressed again after it`, counted(player) == `{name} 1`, counted(player))
		fire(player, NOTHING)
	end
end

-- One Student and one Chaser press at once; each must be counted once, for its owner only.
local function twoPlayers(student: Player, chaser: Player)
	become(student, "Student", "Alive")
	become(chaser, "Chaser", "Alive")
	resetPresses(student)
	resetPresses(chaser)
	local done = 0
	local function press(player: Player, values: { [string]: boolean })
		task.spawn(function()
			fire(player, values)
			fire(player, NOTHING)
			done += 1
		end)
	end
	press(student, { Interact = true })
	press(chaser, { Grab = true })
	while done < 2 do
		task.wait()
	end
	check("two clients, Student", counted(student) == "Interact 1", counted(student))
	check("two clients, Chaser", counted(chaser) == "Grab 1", counted(chaser))
end

local function run()
	PureTests(check)
	setup()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	local deadline = os.clock() + 90
	local function count(): number
		local total = 0
		for _ in readyPlayers do
			total += 1
		end
		return total
	end
	while count() < wanted and os.clock() < deadline do
		task.wait(0.2)
	end
	-- A second player who is slow to join must still be there for the two-client check.
	task.wait(8)
	local players = {}
	for player in readyPlayers do
		table.insert(players, player)
	end
	if #players == 0 then
		check("test run", false, "no client reported ready")
		return
	end
	for _, player in players do
		addTestBindings(player)
		resetPresses(player)
		-- Only one window can be in front, and the others count as blocked.
		if #players >= 2 then
			question(player, "force", true)
		end
	end
	task.wait(1)
	-- A window that has just lost focus can need a moment to turn its actions back on, and can flicker
	-- until then, so this waits for a whole second without a block.
	if #players >= 2 then
		local began = os.clock()
		local blockedAt = began
		while os.clock() - blockedAt < 1 and os.clock() - began < 8 do
			for _, player in players do
				if raw(player, "GateContext", "Blocked") then
					blockedAt = os.clock()
				end
			end
			task.wait()
		end
		local took = blockedAt - began
		check("actions come back on within 2 s", took < 2, string.format("last block %.2f s in", took))
	end

	local player = players[1]
	if #players == 1 then
		typing(player)
	else
		skipped += 1
		say("SKIPPED typing: needs a test window in front, so press Play with 1 player")
	end
	sprinting(player)
	shift(player)
	oneClick(player)
	allOff(player)
	heldThroughSpawn(player)
	if #players >= 2 then
		twoPlayers(players[1], players[2])
	else
		skipped += 1
		say("SKIPPED two clients: needs a multiplayer test with 2 players")
	end

	for _, each in players do
		become(each, "Student", "Alive")
		question(each, "release")
	end
	printPresses = true
	say("PEOPLE: you are a Student who is Alive, and each press is printed. Try the keys and the chat.")
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
