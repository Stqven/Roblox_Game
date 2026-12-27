-- Test only, built by grab.project.json and never published. Prints PASS, FAIL or SKIPPED lines for
-- the grab rules, then for real grabs between real clients, sent through extra Scriptable bindings.
-- Run it as a multiplayer test with 3 clients. With 2 it skips the checks that need two Students.
-- To run everything with delay, first set the inbound and outbound minimum delay in Studio's
-- NetworkSettings to 75 ms each, and set them back to 0 afterwards.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Simulation = require(Movement:WaitForChild("Simulation") :: ModuleScript) :: any
local Swing = require(Movement:WaitForChild("Swing") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local PureTests = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts

-- Yaws that face along the map's axes.
local NORTH, SOUTH, EAST = 0, math.pi, -math.pi / 2

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[GrabTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local function skip(name: string, why: string)
	skipped += 1
	say(`SKIPPED {name}: {why}`)
end

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "GrabTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "GrabTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local directions: { [Player]: Vector3 } = {}
Simulation.directionOverride = function(player: Player): Vector3?
	return directions[player]
end

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function waitFor(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return true
end

local function waitState(state: string)
	if not waitFor(30, function()
		return RoundState.getState() == state
	end) then
		error(`Timed out waiting for {state}, state {RoundState.getState()}`)
	end
end

local function attribute(player: Player, name: string): any
	local character = player.Character
	return character and character:GetAttribute(name)
end

local function startedAt(player: Player): number
	return attribute(player, "GrabStartedAt") or -1
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function degreesApart(a: number, b: number): number
	return math.deg(math.abs(math.atan2(math.sin(a - b), math.cos(a - b))))
end

-- Every time each player's GrabStartedAt changes, seen just after the grab rules run.
local starts: { [Player]: { number } } = {}
-- How far a body has turned while its player's swing lasted.
local turnedFrom: { [Player]: number } = {}
local turnedMost: { [Player]: number } = {}
-- A Student's speed build-up on the second step that finds them Grabbed, the first to act on it.
local grabbedSteps: { [Player]: number } = {}
local afterGrab: { [Player]: { gain: number, speed: number } } = {}

-- Whether the server has seen a player's grab button down since this was cleared.
local arrived: { [Player]: boolean } = {}

RunService:BindToAnimation(function()
	for player, list in starts do
		local context = player:FindFirstChild("ChaserContext")
		local action = context and context:FindFirstChild("Grab")
		if action and (action :: InputAction):GetState() == true then
			arrived[player] = true
		end
		local value = startedAt(player)
		if value >= 0 and value ~= list[#list] then
			table.insert(list, value)
		end
		local from = turnedFrom[player]
		if from and Swing.isSwinging(value, time()) then
			turnedMost[player] = math.max(turnedMost[player] or 0, degreesApart(yawOf(rootOf(player).CFrame), from))
		end
		if PlayerState.getStatus(player) == "Grabbed" and not afterGrab[player] and player.Character then
			grabbedSteps[player] = (grabbedSteps[player] or 0) + 1
			if grabbedSteps[player] == 2 then
				local humanoid = player.Character:FindFirstChildOfClass("Humanoid") :: Humanoid
				afterGrab[player] = { gain = attribute(player, "SprintGain"), speed = humanoid.WalkSpeed }
			end
		end
	end
end, Enum.StepFrequency.Hz60, 3002)

local function addBinding(player: Player, contextName: string, actionName: string)
	local context = player:WaitForChild(contextName, 10) :: Instance
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = context:WaitForChild(actionName)
end

-- Starts a round and leaves it Playing. The roles stay as the test set them.
local function begin(during: ((string) -> ())?)
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	-- From Preparing on, at normal speed.
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	if during then
		during("Preparing")
	end
	waitState("Playing")
	task.wait(1)
end

local function finish()
	Workspace:SetAttribute("RoundSpeed", 60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

-- Stands a player on the floor and waits until their own client agrees. Roblox can take seconds to
-- show a client a move just after it joins.
local function stand(player: Player, x: number, z: number)
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local position = Vector3.new(x, humanoid.HipHeight + root.Size.Y / 2 + 0.1, z);
	(player.Character :: Model):PivotTo(CFrame.new(position) * root.CFrame.Rotation)
	local settled = waitFor(30, function()
		local seen = question(player, "where")
		return seen ~= nil and ((seen - rootOf(player).Position) * Vector3.new(1, 0, 1)).Magnitude < 0.5
	end)
	if not settled then
		check(`{player.Name} settles`, false, "the client never agreed where it is")
	end
end

local function face(player: Player, yaw: number)
	question(player, "face", yaw)
	waitFor(5, function()
		return degreesApart(yawOf(rootOf(player).CFrame), yaw) < 2
	end)
end

-- Presses grab until a swing starts, as a player would. Now and then, mostly while a window freezes,
-- the engine never delivers a press to the server. A press that arrives and starts nothing is a
-- fault. False if no swing starts.
local lost, refused = 0, 0
local function pressUntilSwing(chaser: Player, last: number): boolean
	for _ = 1, 4 do
		local finished = false
		arrived[chaser] = nil
		task.spawn(function()
			question(chaser, "press")
			finished = true
		end)
		if waitFor(1, function()
			return startedAt(chaser) ~= last
		end) then
			return true
		end
		waitFor(5, function()
			return finished
		end)
		if arrived[chaser] then
			refused += 1
		else
			lost += 1
		end
		-- What the lost press showed on its own screen.
		for player in readyPlayers do
			if player.Parent then
				question(player, "effects")
			end
		end
	end
	return false
end

-- Presses grab, and calls during this long after the swing starts. Returns "Hit", "Miss" or "none",
-- and waits out the cooldown.
local function swing(chaser: Player, delay: number?, during: (() -> ())?): string
	local before = chaser:GetAttribute("GrabResult")
	local last = startedAt(chaser)
	if not pressUntilSwing(chaser, last) then
		return "none"
	end
	if during then
		local at = startedAt(chaser) + (delay or 0)
		while time() < at do
			RunService.Heartbeat:Wait()
		end
		during()
	end
	waitFor(2, function()
		return chaser:GetAttribute("GrabResult") ~= before
	end)
	local result = chaser:GetAttribute("GrabResult")
	task.wait(GameConfig.Grab.Cooldown + 0.3)
	return if result ~= before then string.match(result, "%a+$") :: string else "none"
end

local function revive(player: Player)
	PlayerState.setStatus(player, "Alive")
	-- HoldService drops a hold whose Student is no longer Grabbed.
	task.wait(0.2)
	grabbedSteps[player] = nil
	afterGrab[player] = nil
end

local function noSwing(name: string, chaser: Player)
	local last = startedAt(chaser)
	question(chaser, "press")
	task.wait(0.5)
	check(`no swing {name}`, startedAt(chaser) == last, `GrabStartedAt {startedAt(chaser)}`)
end

local function wrongStates(chaser: Player, student: Player)
	waitState("Waiting")
	noSwing("in the lobby", chaser)
	begin(function()
		task.wait(1.5)
		noSwing("in Preparing", chaser)
	end)
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	face(chaser, EAST)
	PlayerState.setRole(chaser, "Student")
	task.wait(0.5)
	noSwing("as a Student", chaser)
	PlayerState.setRole(chaser, "Chaser")
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(0.5)
	noSwing("in Results", chaser)
	finish()
end

local function places(chaser: Player, student: Player)
	local function try(name: string, cx: number, cz: number, sx: number, sz: number, yaw: number, wanted: string)
		revive(student)
		stand(chaser, cx, cz)
		stand(student, sx, sz)
		face(chaser, yaw)
		local outcome = swing(chaser)
		local status = PlayerState.getStatus(student)
		check(
			name,
			outcome == wanted and status == (if wanted == "Hit" then "Grabbed" else "Alive"),
			`{outcome}, Student {status}`
		)
	end
	try("open floor control", -20, 39, -14, 39, EAST, "Hit")
	check("AC1 HUD time set", type(chaser:GetAttribute("GrabReadyAt")) == "number", "GrabReadyAt")
	try("AC2 through a window", -32, 45.5, -32, 52.5, SOUTH, "Miss")
	try("AC2 through a wall", -18, 35, -18, 28, NORTH, "Miss")
	try("AC2 behind", -20, 39, -25, 39, EAST, "Miss")
	try("AC2 beyond reach", -26, 39, -16, 39, EAST, "Miss")
	try("over a table", -39, 54.5, -39, 60.5, SOUTH, "Hit")
	revive(student)
end

local function stepping(chaser: Player, student: Player)
	for _, case in { { 0.1, "Miss", "during the wind-up" }, { 0.3, "Hit", "after it" } } do
		revive(student)
		stand(chaser, -20, 39)
		stand(student, -14, 39)
		face(chaser, EAST)
		local outcome = swing(chaser, case[1], function()
			local root = rootOf(student);
			(student.Character :: Model):PivotTo(root.CFrame + Vector3.new(14, 0, 0))
		end)
		check(`AC3 steps out {case[3]}`, outcome == case[2], `moved at {case[1]} s, {outcome}`)
	end
	revive(student)
end

local function effects(chaser: Player, student: Player)
	for _, case in { { -14, "Hit" }, { -5, "Miss" } } do
		revive(student)
		stand(chaser, -20, 39)
		stand(student, case[1], 39)
		face(chaser, EAST)
		face(student, EAST)
		question(chaser, "effects")
		question(student, "effects")
		swing(chaser)
		for _, player in { chaser, student } do
			local seen = table.concat(question(player, "effects"), " ")
			check(`AC4 {case[2]} as {player.Name} plays it`, seen == `WindUp {case[2]}`, seen)
		end
	end
	revive(student)
end

local function sprintStops(chaser: Player, student: Player)
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	face(chaser, EAST)
	face(student, EAST)
	directions[student] = Vector3.new(1, 0, 0)
	question(student, "sprint", true)
	task.wait(GameConfig.Student.SprintBuildTime + 0.5)
	local before = attribute(student, "SprintGain")
	local outcome = swing(chaser)
	local after = afterGrab[student]
	check(
		"being grabbed stops the sprint",
		before == 1
			and outcome == "Hit"
			and after ~= nil
			and after.gain == 0
			and after.speed == GameConfig.Student.WalkSpeed,
		`gain {before} before, then {after and after.gain} at speed {after and after.speed}, {outcome}`
	)
	question(student, "sprint", false)
	directions[student] = nil
	revive(student)
end

local function spam(chaser: Player, name: string)
	table.clear(starts[chaser])
	local fired = question(chaser, "spam", 10)
	task.wait(1.5)
	local list = starts[chaser]
	local closest = math.huge
	for index = 2, #list do
		closest = math.min(closest, list[index] - list[index - 1])
	end
	check(
		`AC1 {name}`,
		#list > 5 and closest >= GameConfig.Grab.Cooldown,
		string.format("%d presses in 10 s, %d swings, closest %.3f s apart", fired, #list, closest)
	)
end

local function turning(chaser: Player, student: Player)
	stand(chaser, -20, 39)
	face(chaser, NORTH)
	turnedMost[chaser] = 0
	turnedFrom[chaser] = yawOf(rootOf(chaser).CFrame)
	-- Its own client turns the view as the swing starts, so no message is waited for.
	question(chaser, "faceInSwing", SOUTH)
	swing(chaser)
	turnedFrom[chaser] = nil
	local most = turnedMost[chaser]
	local allowed = GameConfig.Grab.TurnLimit * (GameConfig.Grab.WindUp + GameConfig.Grab.ActiveTime)
	-- One step of slack.
	check(
		"body turns slowly in a swing",
		most > 20 and most <= allowed + 3.1,
		string.format("%.1f degrees at most, limit %.1f", most, allowed)
	)
	local after = degreesApart(yawOf(rootOf(chaser).CFrame), SOUTH)
	check("and follows the view after it", after < 3, string.format("%.1f degrees off", after))

	-- A Student this far round is caught only by an aim that turns at the full limit, and one further
	-- round never is.
	local where = rootOf(chaser).Position
	for _, case in { { 80, "Hit" }, { 130, "Miss" } } do
		local yaw = -math.rad(case[1])
		revive(student)
		stand(student, where.X - 6 * math.sin(yaw), where.Z - 6 * math.cos(yaw))
		face(chaser, NORTH)
		question(chaser, "faceInSwing", yaw)
		local outcome = swing(chaser)
		check(`turning {case[1]} degrees during a swing`, outcome == case[2], outcome)
	end
	revive(student)

	question(chaser, "face", nil)
	local turned = question(chaser, "flick", math.pi)
	check(
		"own camera turns slowly too",
		turned ~= nil and turned > 0 and turned <= 45,
		`{turned and math.floor(turned)} degrees of 180 in 0.1 s`
	)
	task.wait(GameConfig.Grab.Cooldown + 0.3)
end

local function roundEnds(chaser: Player, student: Player)
	revive(student)
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	face(chaser, EAST)
	local before = chaser:GetAttribute("GrabResult")
	local outcome = swing(chaser, 0.1, function()
		RoundService.endRound(RoundState.getId(), "Test")
	end)
	check(
		"round ends in the wind-up",
		outcome == "none"
			and chaser:GetAttribute("GrabResult") == before
			and PlayerState.getStatus(student) ~= "Grabbed",
		`{outcome}, Student {PlayerState.getStatus(student)}`
	)
end

local function twoStudents(chaser: Player, near: Player, far: Player)
	revive(near)
	revive(far)
	stand(chaser, -20, 39)
	stand(far, -14, 42)
	stand(near, -15, 39)
	face(chaser, EAST)
	local outcome = swing(chaser)
	check(
		"two in reach, only the closest",
		outcome == "Hit" and PlayerState.getStatus(near) == "Grabbed" and PlayerState.getStatus(far) == "Alive",
		`near {PlayerState.getStatus(near)}, far {PlayerState.getStatus(far)}`
	)

	-- Last, because the player is gone afterwards.
	revive(near)
	stand(near, -30, 39)
	stand(far, -14, 39)
	starts[far] = nil
	readyPlayers[far] = nil
	local gone = false
	outcome = swing(chaser, 0.1, function()
		-- Kick can take over a second to land.
		far:Destroy()
		gone = far.Parent == nil
	end)
	check("target leaves in the swing", gone and outcome == "Miss", `{outcome}, gone at once {gone}`)
end

local function run()
	PureTests(check)
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	local function count(): number
		local total = 0
		for _ in readyPlayers do
			total += 1
		end
		return total
	end
	if not waitFor(180, function()
		return count() >= wanted
	end) then
		error(`Timed out waiting for {wanted} clients, {count()} ready`)
	end
	local players = {}
	for player in readyPlayers do
		table.insert(players, player)
	end
	-- Several test windows starting on one computer can lag by many seconds. Each must answer and draw
	-- 5 frames within a second, three times running.
	for _, player in players do
		local quick = 0
		local keepsUp = waitFor(180, function()
			local asked = os.clock()
			question(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
		if not keepsUp then
			error(`{player.Name} never kept up`)
		end
	end
	if #players < 2 then
		skip("grabs between players", "needs a multiplayer test with 2 or 3 players")
		return
	end
	local chaser, student, other = players[1], players[2], players[3]
	for index, player in players do
		addBinding(player, "ChaserContext", "Grab")
		addBinding(player, "StudentContext", "Sprint")
		starts[player] = {}
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		-- Only one window can be in front, and the others count as blocked.
		question(player, "force", true)
	end

	wrongStates(chaser, student)
	begin()
	if other then
		stand(other, -45, 39)
	end
	spam(chaser, "50 presses a second")
	places(chaser, student)
	stepping(chaser, student)
	finish()
	begin()
	if other then
		stand(other, -45, 39)
	end
	effects(chaser, student)
	sprintStops(chaser, student)
	turning(chaser, student)
	roundEnds(chaser, student)
	finish()
	if other then
		begin()
		twoStudents(chaser, student, other)
		finish()
	else
		skip("two in reach and a target leaving", "needs a multiplayer test with 3 players")
	end
	check("every press that arrives counts", refused == 0, `{refused} arrived and did nothing, {lost} never arrived`)
	say("PEOPLE AC4: stand facing away from a Chaser and name hit or miss by sound, 10 tries")
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
