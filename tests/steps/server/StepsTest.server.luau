-- Test only, built by steps.project.json and never published. Prints PASS or FAIL lines for the Chaser's
-- footsteps and quiet walk, between three real clients on the empty ground beside the school.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local LANE = 300 -- x of the line she walks along, on open ground
local SOUTH = Vector3.new(0, 0, 1)

local passed, failed = 0, 0

local function say(text: string)
	print(`[StepsTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

HoldBot.start()

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "StepsTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "StepsTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local function walk(player: Player, way: Vector3?)
	player:SetAttribute("TestWalk", way)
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

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function addBinding(player: Player, contextName: string, actionName: string)
	local context = player:WaitForChild(contextName, 10) :: Instance
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = context:WaitForChild(actionName)
end

local function stand(player: Player, x: number, z: number, floor: number?)
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local position = Vector3.new(x, (floor or 0) + humanoid.HipHeight + root.Size.Y / 2 + 0.1, z);
	(player.Character :: Model):PivotTo(CFrame.new(position) * root.CFrame.Rotation)
	local settled = waitFor(30, function()
		local seen = question(player, "where")
		return seen ~= nil and ((seen - rootOf(player).Position) * Vector3.new(1, 0, 1)).Magnitude < 0.5
	end)
	if not settled then
		check(`{player.Name} settles`, false, "the client never agreed where it is")
	end
end

local function key(player: Player, name: string, on: boolean)
	question(player, "key", { "ChaserContext", name, on })
end

local function quietNow(player: Player): boolean
	local held = (player.Character :: Model):GetAttribute("ActionsHeld")
	return type(held) == "number" and Actions.has(held, "Quiet")
end

-- Watches the server's side for this long. Returns the highest speed limit and real speed she had while
-- she was marked quiet, from the first moment on.
local function watch(player: Player, seconds: number): (number, number, number)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local limit, speed, quiet = 0, 0, 0
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		if quietNow(player) then
			quiet += 1
			limit = math.max(limit, humanoid.WalkSpeed)
			speed = math.max(speed, (rootOf(player).AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude)
		end
		RunService.Heartbeat:Wait()
	end
	return limit, speed, quiet
end

local function resetAll(players: { Player })
	for _, player in players do
		question(player, "reset")
	end
end

local function run()
	if
		not waitFor(180, function()
			local total = 0
			for _ in readyPlayers do
				total += 1
			end
			return total >= 3
		end)
	then
		error("Timed out waiting for 3 clients")
	end
	local players = {}
	for player in readyPlayers do
		table.insert(players, player)
	end
	table.sort(players, function(a, b)
		return a.Name < b.Name
	end)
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
	local chaser = players[1]
	local students = { players[2], players[3] }
	for index, player in players do
		for _, action in (player:WaitForChild("ChaserContext", 60) :: Instance):GetChildren() do
			addBinding(player, "ChaserContext", action.Name)
		end
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		question(player, "force")
	end

	waitState("Waiting")
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	Workspace:SetAttribute("RoundSpeed", 1)
	key(chaser, "Slide", true)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	task.wait(1)

	local function back()
		stand(chaser, LANE, -60)
		task.wait(0.5)
	end
	stand(students[1], LANE + 20, -30)
	stand(students[2], LANE + 30, -30)

	-- Shift held since before the round.
	back()
	question(chaser, "face", math.pi)
	resetAll(players)
	walk(chaser, SOUTH)
	local heldLimit, heldSpeed, heldQuiet = watch(chaser, 3)
	check(
		"AC3 Shift held since before the round",
		heldQuiet > 50 and heldLimit <= 7 and heldSpeed <= 7.1,
		string.format("limit %.2f, speed %.2f, over %d frames", heldLimit, heldSpeed, heldQuiet)
	)
	for _, student in students do
		local seen = question(student, "steps", 0)
		local total = seen.Walk + seen.Run + seen.Quiet
		check(`AC2 Shift held since before the round: {student.Name} plays no step`, total == 0, `{total} steps`)
	end
	walk(chaser, nil)
	key(chaser, "Slide", false)
	task.wait(0.5)

	-- Tapping Shift hides only what she sneaks.
	back()
	resetAll(players)
	walk(chaser, SOUTH)
	task.spawn(question, chaser, "tap", 4)
	local loudStuds, at, tapUntil = 0, rootOf(chaser).Position, os.clock() + 4
	while os.clock() < tapUntil do
		RunService.Heartbeat:Wait()
		local now = rootOf(chaser).Position
		loudStuds += if quietNow(chaser) then 0 else ((now - at) * Vector3.new(1, 0, 1)).Magnitude
		at = now
	end
	walk(chaser, nil)
	task.wait(0.7)
	for _, student in students do
		local seen = question(student, "steps", 0)
		check(
			`tapping Shift: {student.Name} hears the rest`,
			math.abs(seen.Walk + seen.Run - loudStuds / GameConfig.Sound.WalkStride) <= 1.5,
			string.format("%d steps in %.1f loud studs", seen.Walk + seen.Run, loudStuds)
		)
	end

	-- Walking.
	back()
	question(chaser, "face", math.pi)
	resetAll(players)
	walk(chaser, SOUTH)
	task.wait(4)
	walk(chaser, nil)
	local stopped = Workspace:GetServerTimeNow()
	local moved = rootOf(chaser).Position.Z + 60
	task.wait(1.5)
	local expected = moved / GameConfig.Sound.WalkStride
	for _, player in players do
		local seen = question(player, "steps", stopped + 0.15)
		check(
			`{player.Name} hears one step for each stride`,
			math.abs(seen.Walk - expected) <= 1.5 and seen.Run == 0 and seen.Quiet == 0,
			string.format(
				"%d walking steps in %.1f studs, %d running, %d quiet",
				seen.Walk,
				moved,
				seen.Run,
				seen.Quiet
			)
		)
		check(`{player.Name}: steps stop with her`, seen.after <= 1, `{seen.after} after she stopped`)
		check(
			`AC4 {player.Name}: no doubled steps`,
			seen.gap > 0.25 and seen.engine == 0,
			string.format("shortest gap %.2f s, engine's walking sound at %.2f", seen.gap, seen.engine)
		)
		check(`{player.Name}: steps are at her feet`, seen.off < 2, string.format("up to %.2f studs away", seen.off))
	end
	for _, student in students do
		local loud = question(student, "ownEngine")
		check(`{student.Name} keeps their own walking sound`, loud > 0, `loudness {loud}`)
	end

	-- Sneaking, and pressing sprint meanwhile.
	for _, sprint in { false, true } do
		local name = if sprint then "sneaking with sprint pressed" else "sneaking"
		back()
		key(chaser, "Slide", true)
		task.wait(0.5)
		if sprint then
			key(chaser, "Sprint", true)
		end
		resetAll(players)
		walk(chaser, SOUTH)
		local limit, speed, quiet = watch(chaser, 4)
		for _, student in students do
			local seen = question(student, "steps", 0)
			local total = seen.Walk + seen.Run + seen.Quiet
			check(`AC2 {name}: {student.Name} plays no step`, total == 0, `{total} steps`)
		end
		local own = question(chaser, "steps", 0)
		check(
			`{name}: she hears soft steps`,
			own.Quiet >= 5 and own.Walk + own.Run == 0,
			`{own.Quiet} quiet, {own.Walk + own.Run} others`
		)
		check(
			`AC3 {name}: never faster than 7`,
			quiet > 100 and limit <= 7 and speed <= 7.1,
			string.format("limit %.2f, speed %.2f, over %d frames", limit, speed, quiet)
		)
		walk(chaser, nil)
		key(chaser, "Sprint", false)
		key(chaser, "Slide", false)
		task.wait(0.5)
	end

	-- Running, then sneaking from the speed that is left.
	back()
	resetAll(players)
	key(chaser, "Sprint", true)
	walk(chaser, SOUTH)
	task.wait(3)
	for _, student in students do
		local seen = question(student, "steps", 0)
		check(
			`{student.Name} hears her run`,
			seen.Run >= 3 and seen.last == "Run" and seen.gap > 0.15,
			string.format("%d running, %d walking, last %s, gap %.2f s", seen.Run, seen.Walk, seen.last, seen.gap)
		)
	end
	task.spawn(function()
		question(chaser, "sneak")
	end)
	local limit, speed, quiet = watch(chaser, 0.7)
	-- What is under way when Shift goes down has to reach the others first, so they count from here.
	resetAll(players)
	watch(chaser, 2)
	check(
		"AC3 sneaking straight after a run",
		quiet > 10 and limit <= 7 and speed <= 7.1,
		string.format("limit %.2f, speed %.2f, over %d frames", limit, speed, quiet)
	)
	for _, student in students do
		local seen = question(student, "steps", 0)
		check(
			`AC2 after a run: {student.Name} plays no step`,
			seen.Walk + seen.Run + seen.Quiet == 0,
			`{seen.Walk + seen.Run}`
		)
	end
	walk(chaser, nil)
	key(chaser, "Slide", false)
	task.wait(0.5)

	-- How far steps carry, and from which side, heard through the engine by the first Student's screen.
	for _, case in
		{
			{ "walking", false, { [40] = true, [70] = false } },
			{ "running", true, { [70] = true, [100] = false } },
		} :: { { any } }
	do
		back()
		if case[2] then
			key(chaser, "Sprint", true)
		end
		walk(chaser, SOUTH)
		task.wait(if case[2] then 1.6 else 0.5)
		for distance, heard in case[3] do
			local level = question(students[1], "listen", { distance, chaser })
			check(
				`{case[1]} at {distance} studs is {if heard then "heard" else "silent"}`,
				if heard then level.peak > 0.0005 else level.peak < 0.00001,
				string.format("peak %.5f", level.peak)
			)
		end
		walk(chaser, nil)
		key(chaser, "Sprint", false)
		task.wait(1)
	end
	for _, side in { "Left", "Right" } do
		back()
		walk(chaser, SOUTH)
		task.wait(0.5)
		local level = question(students[1], "side", { side, chaser })
		check(
			`from the {string.lower(side)}`,
			if side == "Left" then level.left > level.right * 1.2 else level.right > level.left * 1.2,
			string.format("left %.4f, right %.4f", level.left, level.right)
		)
		walk(chaser, nil)
	end
	for _, behind in { false, true } do
		back()
		walk(chaser, SOUTH)
		local gain = question(students[1], "tone", { behind, chaser })
		check(
			if behind then "steps behind are duller" else "steps in front are not",
			if behind then gain < -GameConfig.Sound.StepBehindCut * 0.7 else gain > -1,
			string.format("high sounds at %.1f dB", gain)
		)
		walk(chaser, nil)
	end
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
