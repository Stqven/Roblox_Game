-- Test only, built by run.project.json and never published. Prints PASS and FAIL lines for the Chaser's
-- model and her chase run, as another player sees them. The test decides which way her keys point. Run
-- it as a multiplayer test with 2 players.
--   StudioTestService:ExecuteMultiplayerTestAsync(2, 2)
-- Played alone, it checks only the figure.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Simulation = require(Shared:WaitForChild("Movement"):WaitForChild("Simulation") :: ModuleScript) :: any
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local VisionService = require(Services:WaitForChild("VisionService") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local EAST = -math.pi / 2
local FORWARD = Vector3.new(1, 0, 0)
local TRACK = -110 -- the Z of an open strip north of the school
local START = -60
local TRIALS = 6

local passed, failed = 0, 0

local function say(text: string)
	print(`[RunTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "RunTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "RunTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local directions: { [Player]: Vector3 } = {}
Simulation.directionOverride = function(player: Player): Vector3?
	return directions[player]
end

-- The movement step only works out her speed, so walk her too.
RunService:BindToAnimation(function()
	for player, way in directions do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:Move(way)
		end
	end
end, Enum.StepFrequency.Hz60, 3100)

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

local function humanoidOf(player: Player): Humanoid
	return (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
end

local function move(player: Player, x: number, z: number)
	local height = humanoidOf(player).HipHeight + rootOf(player).Size.Y / 2 + 0.1
	(player.Character :: Model):PivotTo(CFrame.new(x, height, z) * rootOf(player).CFrame.Rotation)
end

local function standIn()
	local model =
		Players:CreateHumanoidModelFromDescriptionAsync(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	model.Name = "RunStandIn"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	root.Anchored = true
	root.CFrame = CFrame.new(150, humanoid.HipHeight + root.Size.Y / 2, 200)
	model.Parent = Workspace
end

type Frame = {
	t: number,
	run: number,
	mouth: number,
	chasing: boolean,
	sneak: number,
	spotting: boolean,
	wall: boolean,
}

local function press(chaser: Player, way: Vector3?, sprint: boolean, quiet: boolean?): number
	directions[chaser] = way or Vector3.zero
	return question(chaser, "press", { way = way or Vector3.zero, sprint = sprint, quiet = quiet == true })
end

local function begin(chaser: Player, student: Player)
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	move(student, START - 40, TRACK);
	(chaser.Character :: Model):SetAttribute("SpawnLook", FORWARD)
	question(chaser, "face", EAST)
	move(chaser, START, TRACK)
	local turned = waitFor(20, function()
		return rootOf(chaser).CFrame.LookVector:Dot(FORWARD) > 0.9999
	end)
	task.wait(3.5)
	check("setup", turned and VisionService.isSpotted(student) == false, `turned {turned}`)
end

-- From a walk or from standing, at the start of the strip, with the Student ahead of her.
local function trial(chaser: Player, student: Player, watcher: Player, walking: boolean, seen: boolean)
	press(chaser, nil, false)
	move(student, if seen then START + 34 else START - 40, TRACK + 3)
	move(chaser, START, TRACK)
	waitFor(5, function()
		return VisionService.isSpotted(student) == seen
	end)
	local character = chaser.Character :: Model
	character:SetAttribute("StaminaTired", false)
	character:SetAttribute("Stamina", GameConfig.Stamina.Max)
	task.wait(0.6)
	if walking then
		press(chaser, FORWARD, false)
		task.wait(0.6)
	end
	question(watcher, "frames")
	local at = press(chaser, FORWARD, true)
	task.wait(2)
	local fastest = (rootOf(chaser).AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
	local frames: { Frame } = question(watcher, "frames")
	local started, early, most, mouth = math.huge, 0, 0, 0
	for _, frame in frames do
		if frame.t < at then
			early = math.max(early, frame.run)
		elseif frame.run > 0 then
			started = math.min(started, frame.t - at)
		end
		most, mouth = math.max(most, frame.run), math.max(mouth, frame.mouth)
	end
	return { started = started, early = early, most = most, mouth = mouth, speed = fastest, count = #frames }
end

local function chase(chaser: Player, student: Player, watcher: Player)
	local blind = trial(chaser, student, watcher, true, false)
	check(
		"AC2 sprint without a sighting: no run",
		blind.count > 30 and blind.most == 0 and blind.mouth == 0,
		string.format(
			"run %.2f, mouth %.2f, %.1f studs/s, %d frames",
			blind.most,
			blind.mouth,
			blind.speed,
			blind.count
		)
	)
	for _, walking in { true, false } do
		local worst, least, shut, early, slow = 0, 1, 1, 0, math.huge
		for _ = 1, TRIALS / 2 do
			local seen = trial(chaser, student, watcher, walking, true)
			worst, least = math.max(worst, seen.started), math.min(least, seen.most)
			shut, early, slow = math.min(shut, seen.mouth), math.max(early, seen.early), math.min(slow, seen.speed)
		end
		check(
			`AC2 the run starts within 0.3 s, from {if walking then "a walk" else "standing"}`,
			worst <= 0.3 and least == 1 and early == 0 and shut == 1,
			string.format(
				"slowest %.3f s, reaches %.2f, before %.2f, ping %.0f ms",
				worst,
				least,
				early,
				chaser:GetNetworkPing() * 1000
			)
		)
		check("AC3 her speed is 27", math.abs(slow - GameConfig.Chaser.ChaseSpeed) < 0.3, string.format("%.2f", slow))
	end

	-- She is still running. The Student is gone.
	move(student, START - 40, TRACK)
	move(chaser, START, TRACK)
	question(watcher, "frames")
	task.wait(GameConfig.Chaser.ChaseMemory + 1.5)
	local frames: { Frame } = question(watcher, "frames")
	local over, still = nil :: number?, nil :: number?
	for _, frame in frames do
		if not frame.chasing and not over then
			over = frame.t
		end
		if over and frame.run == 0 and not still then
			still = frame.t
		end
	end
	local took = if over and still then still - over else math.huge
	local last = frames[#frames]
	check(
		"it ends with the chase",
		took < 0.4 and last.mouth == 0,
		string.format("%.2f s, mouth %.2f", took, last.mouth)
	)
	press(chaser, nil, false)
end

-- Her sneak and her reaction, as the other player sees them.
local function clips(chaser: Player, student: Player, watcher: Player)
	press(chaser, nil, false)
	move(student, START - 40, TRACK)
	move(chaser, START, TRACK)
	task.wait(0.6)
	question(watcher, "frames")
	local at = press(chaser, FORWARD, false, true)
	task.wait(1.5)
	local speed = (rootOf(chaser).AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
	local swing = question(watcher, "swing")
	local released = press(chaser, FORWARD, false)
	task.wait(1)
	local frames: { Frame } = question(watcher, "frames")
	local before, most, whole = 0, 0, math.huge
	for _, frame in frames do
		if frame.t < at then
			before = math.max(before, frame.sneak)
		else
			most = math.max(most, frame.sneak)
			if frame.sneak == 1 then
				whole = math.min(whole, frame.t - at)
			end
		end
	end
	local last = frames[#frames]
	check(
		"Shift shows as the sneak on the other screen",
		before == 0 and most == 1 and whole < 1 and math.abs(speed - GameConfig.Chaser.QuietSpeed) < 0.3,
		string.format("%.2f before, %.2f after, all there in %.2f s, %.1f studs/s", before, most, whole, speed)
	)
	check(
		"a grab from the sneak blends slowly on the other screen",
		swing.frames >= 3 and swing.sneak == 1 and swing.off < 1 and swing.quick > 10,
		string.format(
			"arms within %.2f degrees of it, the quick blend is up to %.1f away, sneak %.2f, %d frames",
			swing.off,
			swing.quick,
			swing.sneak,
			swing.frames
		)
	)
	check(
		"her model is drawn in the sneak",
		swing.drawn > 0 and swing.model == 1,
		string.format("%.2f at least, drawn %d times", swing.model, swing.drawn)
	)
	check(
		"letting go ends it",
		last.sneak == 0 and last.t > released,
		string.format("%.2f after %.2f s", last.sneak, last.t - released)
	)

	for _, wall in { false, true } do
		press(chaser, nil, false)
		move(student, START - 40, TRACK)
		move(chaser, START, TRACK)
		-- Any chase is over.
		waitFor(GameConfig.Chaser.ChaseMemory + 3, function()
			return (chaser.Character :: Model):GetAttribute("SpottedChase") ~= true
		end)
		task.wait(1)
		question(watcher, "wall", wall)
		task.wait(0.3)
		question(watcher, "frames")
		move(student, START + 34, TRACK + 3)
		local spotted = waitFor(5, function()
			return VisionService.isSpotted(student)
		end)
		task.wait(1.5)
		frames = question(watcher, "frames")
		question(watcher, "wall", false)
		local chased, started, ended, starts, flagged = nil :: number?, nil :: number?, nil :: number?, 0, 0
		local was = false
		for _, frame in frames do
			if frame.chasing and not chased then
				chased = frame.t
			end
			if frame.spotting and not was then
				starts += 1
				started = started or frame.t
			elseif was and not frame.spotting then
				ended = frame.t
			end
			was = frame.spotting
			flagged += if frame.wall then 1 else 0
		end
		if wall then
			check(
				"a wall run holds the reaction back on the other screen",
				spotted and chased ~= nil and starts == 0 and flagged == #frames,
				`spotted {spotted}, {starts} reactions, the wall run was set in {flagged} of {#frames} frames`
			)
		else
			local late = if chased and started then started - chased else math.huge
			local lasted = if started and ended then ended - started else math.huge
			check(
				"a sighting starts the reaction on the other screen, once",
				spotted and starts == 1 and math.abs(late) < 0.15 and lasted < 0.9,
				string.format("%d times, %.2f s after the chase shows, for %.2f s", starts, late, lasted)
			)
		end
	end
	move(student, START - 40, TRACK)
end

local function testBinding(action: Instance)
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = action
end

local function run()
	standIn()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	local players: { Player } = {}
	if
		not waitFor(80, function()
			table.clear(players)
			for player in readyPlayers do
				table.insert(players, player)
			end
			return #players >= wanted
		end)
	then
		error(`Timed out waiting for {wanted} clients, {#players} ready`)
	end
	-- Several test windows starting on one computer can lag by many seconds. Each must answer and draw
	-- 5 frames within a second, three times running.
	for _, player in players do
		local quick = 0
		if
			not waitFor(80, function()
				local asked = os.clock()
				question(player, "frames")
				quick = if os.clock() - asked < 1 then quick + 1 else 0
				return quick >= 3
			end)
		then
			error(`{player.Name} never kept up`)
		end
	end
	-- Alone, only the figure itself is checked.
	for _, result in question(players[#players], "figure") do
		check(result.name, result.ok, result.detail)
	end
	if #players < 2 then
		return
	end
	local chaser, student = players[1], players[2]
	for index, player in players do
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		question(player, "force", true)
	end
	local context = chaser:WaitForChild("ChaserContext", 10) :: Instance
	testBinding(context:FindFirstChild("Sprint") :: Instance)
	testBinding(context:FindFirstChild("Slide") :: Instance)
	task.wait(0.5)

	begin(chaser, student)
	chase(chaser, student, student)
	clips(chaser, student, student)
	RoundService.endRound(RoundState.getId(), "Test")
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
