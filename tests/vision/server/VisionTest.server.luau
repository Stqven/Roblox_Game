-- Test only, built by vision.project.json and never published. Prints PASS, FAIL or SKIPPED lines
-- for the sight rules, then for real sight between real clients. Run it as a multiplayer test with 3
-- players, and again with 6 for the server time check.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Vision = require(ReplicatedStorage.Shared.Vision)
local Server = ServerScriptService:WaitForChild("Server")
local Services = Server:WaitForChild("Services")
local VisionRules = require(Server:WaitForChild("VisionRules") :: ModuleScript) :: any
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local VisionService = require(Services:WaitForChild("VisionService") :: ModuleScript) :: any
local PureTests = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local TRIALS = 20
local PASSES = 100

-- Yaws that face along the map's axes.
local NORTH, SOUTH, EAST = 0, math.pi, -math.pi / 2

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[VisionTest] {text}`)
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
ask.Name = "VisionTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "VisionTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

-- Holds Preparing while the test places everyone. RoundService cuts it off after Spawn.LoadTimeout.
local holdPreparing = false
RoundService.register("VisionTestHold", function()
	while holdPreparing do
		RunService.Heartbeat:Wait()
	end
end, function() end, true)

type Event = { kind: string, chaser: Player, student: Player, at: number, real: number }

local events: { Event } = {}
local sighted: { [Player]: Player } = {}
local faults: { string } = {}

local function record(kind: string, chaser: Player, student: Player)
	table.insert(events, { kind = kind, chaser = chaser, student = student, at = time(), real = os.clock() })
end

VisionService.onSpotted(function(chaser: Player, student: Player)
	if sighted[student] then
		table.insert(faults, `Spotted twice for {student.Name}`)
	end
	if RoundState.getState() ~= "Playing" then
		table.insert(faults, `Spotted in {RoundState.getState()}`)
	end
	sighted[student] = chaser
	record("Spotted", chaser, student)
end)

VisionService.onLostSight(function(chaser: Player, student: Player)
	if sighted[student] ~= chaser then
		table.insert(faults, `LostSight without its Spotted for {student.Name}`)
	end
	sighted[student] = nil
	record("LostSight", chaser, student)
end)

-- The first event of a kind for a student after the first `mark` events.
local function eventAfter(mark: number, kind: string, student: Player): (Event?, number)
	local found: Event? = nil
	local count = 0
	for index = mark + 1, #events do
		local event = events[index]
		if event.kind == kind and event.student == student then
			found = found or event
			count += 1
		end
	end
	return found, count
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

local function humanoidOf(player: Player): Humanoid
	return (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
end

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function degreesApart(a: number, b: number): number
	return math.deg(math.abs(math.atan2(math.sin(a - b), math.cos(a - b))))
end

local playingAt = 0
ReplicatedStorage:WaitForChild("RoundState"):GetAttributeChangedSignal("State"):Connect(function()
	if RoundState.getState() == "Playing" then
		playingAt = time()
	end
end)

-- Starts a round and leaves it Playing. The roles stay as the test set them.
local function begin(during: (() -> ())?)
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	-- From Preparing on, at normal speed.
	holdPreparing = during ~= nil
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	if during then
		during()
		holdPreparing = false
	end
	waitState("Playing")
	task.wait(1)
end

local function finish()
	Workspace:SetAttribute("RoundSpeed", 60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

local function standingHeight(player: Player): number
	return humanoidOf(player).HipHeight + rootOf(player).Size.Y / 2 + 0.1
end

-- Moves a player at once, on the server. lower is how far under standing height.
local function move(player: Player, x: number, z: number, lower: number?)
	local position = Vector3.new(x, standingHeight(player) - (lower or 0), z);
	(player.Character :: Model):PivotTo(CFrame.new(position) * rootOf(player).CFrame.Rotation)
end

-- Stands a player on the floor and waits until their own client agrees.
local function stand(player: Player, x: number, z: number)
	rootOf(player).Anchored = RoundState.getState() == "Preparing"
	move(player, x, z)
	local settled = waitFor(30, function()
		local seen = question(player, "where")
		return seen ~= nil and ((seen - rootOf(player).Position) * Vector3.new(1, 0, 1)).Magnitude < 0.5
	end)
	if not settled then
		check(`{player.Name} settles`, false, "the client never agreed where it is")
	end
end

local function face(player: Player, yaw: number)
	-- A new body keeps the way it was placed until the view is turned there, so place it this way too.
	(player.Character :: Model):SetAttribute("SpawnLook", Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)))
	question(player, "face", yaw)
	if not waitFor(8, function()
		return degreesApart(yawOf(rootOf(player).CFrame), yaw) < 0.3
	end) then
		check(`{player.Name} turns`, false, `{degreesApart(yawOf(rootOf(player).CFrame), yaw)} degrees short`)
	end
end

-- Long enough for a check and SpotTime after it.
local function look()
	task.wait(0.6)
end

local function partAt(player: Player, name: string): Vector3
	return ((player.Character :: Model):FindFirstChild(name) :: BasePart).Position
end

-- The two rays VisionService casts, from the same eye.
local function rays(chaser: Player, student: Player): (boolean, boolean)
	local root, humanoid = rootOf(chaser), humanoidOf(chaser)
	local floor = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
	local eye = Vector3.new(root.Position.X, floor + GameConfig.View.StandEyeHeight, root.Position.Z)
	return VisionService.isClear(eye, partAt(student, "Head")),
		VisionService.isClear(eye, partAt(student, "UpperTorso"))
end

local function protection(chaser: Player, student: Player)
	local mark = #events
	begin(function()
		waitFor(8, function()
			for _, player in { chaser, student } do
				local character = player.Character
				if not character or character:GetAttribute("SpawnRound") ~= RoundState.getId() then
					return false
				end
			end
			return true
		end)
		face(chaser, EAST)
		stand(chaser, -30, 40)
		stand(student, -10, 40)
		face(chaser, EAST)
		task.wait(1)
		check(
			"nothing outside Playing",
			RoundState.getState() == "Preparing"
				and eventAfter(mark, "Spotted", student) == nil
				and not VisionService.isSpotted(student),
			`in view in {RoundState.getState()}, not spotted`
		)
	end)
	waitFor(4, function()
		return eventAfter(mark, "Spotted", student) ~= nil
	end)
	local event = eventAfter(mark, "Spotted", student)
	local after = if event then event.at - playingAt else math.huge
	check("spawn protection", after >= 2 and after <= 2.35, string.format("first Spotted %.3f s after Playing", after))
end

local function angles(chaser: Player, student: Player)
	stand(chaser, -30, 40)
	stand(student, -10, 40)
	for _, case in { { "Tunnel", 5, 7 }, { "Noise", 36, 39 }, { "Full", 48, 52 } } do
		local state = case[1] :: string
		Workspace:SetAttribute("ForceVision", state)
		for index, degrees in { case[2] :: number, case[3] :: number } do
			for _, side in { 1, -1 } do
				face(chaser, EAST + side * math.rad(degrees))
				look()
				local to = (rootOf(student).Position - rootOf(chaser).Position) * Vector3.new(1, 0, 1)
				local ahead = rootOf(chaser).CFrame.LookVector * Vector3.new(1, 0, 1)
				local actual = math.deg(math.acos(math.clamp(ahead.Unit:Dot(to.Unit), -1, 1)))
				local seen = VisionService.isSpotted(student)
				check(
					`AC1 {state} {side * degrees} degrees`,
					seen == (index == 1) and PlayerState.getVision(chaser) == state,
					string.format("body at %.2f degrees, seen %s", actual, tostring(seen))
				)
			end
		end
	end
	Workspace:SetAttribute("ForceVision", "tunnel")
	task.wait(0.3)
	local kept = PlayerState.getVision(chaser)
	Workspace:SetAttribute("ForceVision", nil)
	task.wait(0.3)
	check(
		"ForceVision invalid and cleared",
		kept == "Full" and PlayerState.getVision(chaser) == "Tunnel",
		`invalid left {kept}, cleared gives {PlayerState.getVision(chaser)}`
	)
	-- From here on a sighting must not widen her view, which ChaseService does otherwise.
	Workspace:SetAttribute("ForceVision", "Tunnel")
end

-- What each client draws of the cone, against the numbers the server spots with.
local function cone(chaser: Player, student: Player, other: Player)
	local shape = Vision.shape("Tunnel")
	face(chaser, EAST)
	stand(chaser, -30, 40)
	stand(student, -10, 45.5)
	stand(other, -50, 43)
	look()
	check("KAN-35 the Chaser sees no cone", question(chaser, "cone").parts == 0, "her own client draws none")
	local down = RaycastParams.new()
	down.IncludeInstances =
		{ Workspace:FindFirstChild("Map") :: Instance, Workspace:FindFirstChild("Baseplate") :: Instance }
	local below = Workspace:Raycast(rootOf(chaser).Position, Vector3.new(0, -30, 0), down)
	local floor = if below then below.Position.Y else math.huge
	local width = 2 * shape.range * math.tan(math.rad(shape.angle / 2))
	for _, player in { student, other } do
		local seen = question(player, "cone")
		local reach = seen.high.X - rootOf(chaser).Position.X
		local across = seen.high.Z - seen.low.Z
		check(
			`KAN-35 {player.Name} sees it lie on the floor`,
			seen.fill - floor > 0.02 and seen.fill - floor < 0.15,
			string.format("fill %.3f studs above it", seen.fill - floor)
		)
		check(
			`KAN-35 {player.Name} sees it at full size`,
			seen.parts > 0 and math.abs(reach - shape.range) < 0.6 and math.abs(across - width) < 0.6,
			string.format("%d parts, %.2f long, %.2f wide", seen.parts, reach, across)
		)
	end
	check(
		"KAN-35 room beside it in the hallway",
		not VisionService.isSpotted(student),
		"5.5 studs to the side, 20 away"
	)

	face(chaser, NORTH)
	stand(chaser, -18, 39)
	look()
	local params = RaycastParams.new()
	params.IncludeInstances = { Workspace:FindFirstChild("Map") :: Instance }
	local hit = Workspace:Raycast(rootOf(chaser).Position + Vector3.yAxis, Vector3.new(0, 0, -30), params)
	local wall = if hit then hit.Position.Z else math.huge
	local seen = question(student, "cone")
	check(
		"KAN-35 it stops at a wall",
		seen.parts > 0 and seen.low.Z >= wall and seen.low.Z < wall + 0.5,
		string.format("wall at %.2f, cone up to %.2f", wall, seen.low.Z)
	)

	-- Holds her still at a height, and returns the cone a Student draws.
	local function raised(position: Vector3): any
		local root = rootOf(chaser)
		root.Anchored = true
		(chaser.Character :: Model):PivotTo(CFrame.new(position) * root.CFrame.Rotation)
		task.wait(1)
		return question(student, "cone")
	end
	local map = Workspace:FindFirstChild("Map") :: Instance
	local up = standingHeight(chaser)
	stand(student, -40, 100)
	face(chaser, NORTH)
	local gallery = raised(Vector3.new(-40, 16 + up, 122))
	local flat = gallery.flat
	check(
		"KAN-35 from the gallery it lies on the gym floor too",
		#flat > 1 and math.abs(flat[1] - 0.08) < 0.05 and math.abs(flat[#flat] - 16.08) < 0.05,
		string.format("level parts from %.2f to %.2f, %d parts", flat[1] or -1, flat[#flat] or -1, gallery.parts)
	)
	local top = (map:FindFirstChild("Tables") :: Instance):FindFirstChildWhichIsA("BasePart", true) :: BasePart
	stand(student, top.Position.X, top.Position.Z + 8)
	local onTable = raised(top.Position + Vector3.new(0, top.Size.Y / 2 + up, 0)).flat
	check(
		"KAN-35 from a table it lies on the floor",
		#onTable > 0 and math.abs(onTable[1] - 0.08) < 0.05 and math.abs(onTable[#onTable] - 0.08) < 0.05,
		string.format("level parts from %.2f to %.2f", onTable[1] or -1, onTable[#onTable] or -1)
	)
	rootOf(chaser).Anchored = false
	stand(chaser, -18, 39)
end

-- Only the spotted Student's screen turns red.
local function redScreen(chaser: Player, student: Player, other: Player)
	face(chaser, EAST)
	stand(chaser, -30, 40)
	stand(other, -50, 43)
	stand(student, -10, 45.5)
	task.wait(1.6)
	question(student, "redFrom")
	question(other, "redFrom")
	local before = question(student, "red").amount
	local toldAt: number? = nil
	VisionService.onSpotted(function(_, seen: Player)
		if seen == student and not toldAt then
			toldAt = Workspace:GetServerTimeNow()
		end
	end)
	move(student, -10, 40)
	waitFor(3, function()
		return toldAt ~= nil
	end)
	task.wait(1)
	local red, others = question(student, "red"), question(other, "red")
	local took = if toldAt and red.since then red.since - toldAt else math.huge
	check(
		"KAN-35 the spotted Student turns red",
		before == 0 and red.amount == 1 and took <= 0.3,
		string.format("%.2f before, %.2f after, %.3f s after Spotted", before, red.amount, took)
	)
	check(
		"KAN-35 no one else does",
		others.amount == 0 and others.since == nil and question(chaser, "red").since == nil,
		"the other Student and the Chaser stay clear"
	)
	move(student, -10, 45.5)
	task.wait(1.8)
	check("KAN-35 it fades out of sight", question(student, "red").amount == 0, "clear 1.8 s later")
	move(student, -10, 40)
	task.wait(1)
	local again = question(student, "red").amount
	PlayerState.setStatus(student, "Grabbed")
	task.wait(0.4)
	local grabbed = question(student, "red").amount
	PlayerState.setStatus(student, "Alive")
	check("KAN-35 it clears when they are caught", again == 1 and grabbed == 0, `{again}, then {grabbed}`)
end

local function walls(chaser: Player, student: Player)
	local function try(name: string, cx: number, cz: number, sx: number, sz: number, yaw: number, wanted: boolean)
		face(chaser, yaw)
		stand(chaser, cx, cz)
		stand(student, sx, sz)
		look()
		local seen = VisionService.isSpotted(student)
		local head, chest = rays(chaser, student)
		local distance = (rootOf(student).Position - rootOf(chaser).Position).Magnitude
		check(
			name,
			seen == wanted,
			string.format(
				"%.2f studs, head ray %s, chest ray %s, seen %s",
				distance,
				tostring(head),
				tostring(chest),
				tostring(seen)
			)
		)
	end
	try("AC2 through a wall", -18, 38, -18, 24, NORTH, false)
	for _, case in { { "Tunnel", 39, 41 }, { "Noise", 59, 61 }, { "Full", 89, 91 } } do
		local state = case[1] :: string
		Workspace:SetAttribute("ForceVision", state)
		try(`AC2 {state} {case[2]} studs`, -65, 40, -65 + (case[2] :: number), 40, EAST, true)
		try(`AC2 {state} {case[3]} studs`, -65, 40, -65 + (case[3] :: number), 40, EAST, false)
	end
	Workspace:SetAttribute("ForceVision", "Tunnel")
	try("window control", -32, 42, -32, 58, SOUTH, true)
end

local function tables(chaser: Player, student: Player)
	local function report(name: string, wanted: boolean, headOnly: boolean)
		look()
		local seen = VisionService.isSpotted(student)
		local head, chest = rays(chaser, student)
		check(
			name,
			seen == wanted and (not headOnly or (head and not chest)) and (wanted or not (head or chest)),
			string.format(
				"head ray %s, chest ray %s, seen %s, head y %.2f, chest y %.2f",
				tostring(head),
				tostring(chest),
				tostring(seen),
				partAt(student, "Head").Y,
				partAt(student, "UpperTorso").Y
			)
		)
	end
	face(chaser, EAST)
	stand(chaser, 112, 1)
	stand(student, 126, 1)
	report("AC3 head over the front office counter", true, true)

	face(chaser, SOUTH)
	stand(chaser, -39, 54.5)
	stand(student, -39, 60.5)
	report("over Table_C1, standing", true, false)
	rootOf(student).Anchored = true
	move(student, -39, 60.5, 1.5)
	report("AC3 only the head over Table_C1", true, true)
	move(student, -39, 60.5, 3)
	report("AC3 control, all of it under Table_C1", false, false)
	rootOf(student).Anchored = false
	stand(student, -39, 60.5)
end

local function blocking(chaser: Player, student: Player, other: Player)
	face(chaser, EAST)
	stand(chaser, -30, 40)
	stand(other, -22, 40)
	stand(student, -14, 40)
	look()
	check(
		"a Student in the line does not block",
		VisionService.isSpotted(student) and VisionService.isSpotted(other),
		`near {VisionService.isSpotted(other)}, far {VisionService.isSpotted(student)}`
	)
end

local function timing(chaser: Player, student: Player)
	face(chaser, NORTH)
	stand(chaser, -18, 39)
	stand(student, -18, 34.5)
	stand(student, -18, 27)
	local worst, worstReal, best = 0, 0, math.huge
	local good = 0
	for trial = 1, TRIALS do
		move(student, -18, 27)
		-- A different moment between two checks each time.
		task.wait(0.4 + (trial - 1) * 0.1 / TRIALS)
		local hidden = not VisionService.isSpotted(student)
		local mark = #events
		local longest = 0
		local watching = RunService.Heartbeat:Connect(function(delta)
			longest = math.max(longest, delta)
		end)
		local at, real = time(), os.clock()
		move(student, -18, 34.5)
		waitFor(2, function()
			return eventAfter(mark, "Spotted", student) ~= nil
		end)
		watching:Disconnect()
		local event = eventAfter(mark, "Spotted", student)
		local took = if event then event.at - at else math.huge
		local tookReal = if event then event.real - real else math.huge
		worst, worstReal, best = math.max(worst, took), math.max(worstReal, tookReal), math.min(best, took)
		if hidden and took >= 0.2 and took <= 0.35 and tookReal <= 0.35 then
			good += 1
		else
			say(
				string.format(
					"trial %d: hidden first %s, %.3f s, real %.3f s, longest frame %.3f s",
					trial,
					tostring(hidden),
					took,
					tookReal,
					longest
				)
			)
		end
	end
	check(
		"AC4 Spotted after clear sight",
		good == TRIALS,
		string.format(
			"%d of %d in 0.2 to 0.35 s, best %.3f, worst %.3f, worst real %.3f s",
			good,
			TRIALS,
			best,
			worst,
			worstReal
		)
	)
end

local function cost(chaser: Player, students: { Player })
	if #students < 5 then
		skip("AC5 server time", `needs 6 players, {#students + 1} here`)
		return
	end
	-- Wide enough for all of them side by side.
	Workspace:SetAttribute("ForceVision", "Noise")
	local function measure(name: string, yaw: number, cx: number, cz: number, places: { { number } }, wanted: boolean)
		face(chaser, yaw)
		stand(chaser, cx, cz)
		for index, student in students do
			stand(student, places[index][1], places[index][2])
		end
		look()
		local function asWanted(): number
			local count = 0
			for _, student in students do
				local inView = VisionRules.inView(
					rootOf(chaser).Position,
					rootOf(chaser).CFrame.LookVector,
					rootOf(student).Position,
					Vision.shape("Noise")
				)
				if inView and VisionService.isSpotted(student) == wanted then
					count += 1
				end
			end
			return count
		end
		local before = asWanted()
		local count, total, most = 0, 0, 0
		VisionService.observer = function(seconds: number)
			count += 1
			total += seconds
			most = math.max(most, seconds)
		end
		task.wait(PASSES / GameConfig.Vision.ChecksPerSecond + 2)
		VisionService.observer = nil
		local after = asWanted()
		local average = total / math.max(count, 1) * 1000
		check(
			`AC5 {name}`,
			count >= PASSES and average < 1 and before == #students and after == #students,
			string.format(
				"average %.4f ms, most %.4f ms over %d passes, %d and %d of %d Students as meant",
				average,
				most * 1000,
				count,
				before,
				after,
				#students
			)
		)
	end
	measure("all seen", EAST, -30, 40, { { -18, 40 }, { -12, 37.5 }, { -12, 42.5 }, { -6, 38 }, { -6, 42 } }, true)
	measure(
		"all behind a wall",
		NORTH,
		-18,
		39,
		{ { -18, 28 }, { -20, 26 }, { -16, 26 }, { -21, 23 }, { -15, 23 } },
		false
	)
	Workspace:SetAttribute("ForceVision", "Tunnel")
	task.wait(0.3)
end

-- Puts the Chaser and a Student in the south hall, the Student in view, and waits to be spotted.
local function sight(chaser: Player, student: Player): boolean
	face(chaser, EAST)
	stand(chaser, -30, 40)
	stand(student, -14, 40)
	return waitFor(5, function()
		return VisionService.isSpotted(student)
	end)
end

-- Does something that should end a sighting, and checks for exactly one LostSight.
local function cause(name: string, chaser: Player, student: Player, act: () -> ())
	local spotted = sight(chaser, student)
	local mark = #events
	local at = time()
	act()
	waitFor(2, function()
		return eventAfter(mark, "LostSight", student) ~= nil
	end)
	task.wait(0.5)
	local event, count = eventAfter(mark, "LostSight", student)
	check(
		`LostSight when {name}`,
		spotted and count == 1 and event ~= nil and event.chaser == chaser,
		string.format("%d after %.3f s", count, if event then event.at - at else -1)
	)
end

-- A new character has its own spawn protection.
local function reload(player: Player)
	player:LoadCharacterAsync()
	task.wait(0.5)
end

local function causes(chaser: Player, student: Player, other: Player)
	-- Out of the way of the sightings.
	stand(other, -50, 43)
	cause("sight breaks", chaser, student, function()
		move(student, -30, 28)
	end)
	cause("Grabbed", chaser, student, function()
		PlayerState.setStatus(student, "Grabbed")
	end)
	PlayerState.setStatus(student, "Alive")
	cause("Spectating", chaser, student, function()
		PlayerState.setStatus(student, "Spectating")
	end)
	PlayerState.setStatus(student, "Alive")
	cause("the Student's role changes", chaser, student, function()
		PlayerState.setRole(student, "None")
	end)
	PlayerState.setRole(student, "Student")
	cause("the Chaser's role changes", chaser, student, function()
		PlayerState.setRole(chaser, "None")
	end)
	PlayerState.setRole(chaser, "Chaser")
	cause("the Chaser changes", chaser, student, function()
		PlayerState.setRole(chaser, "Student")
		PlayerState.setRole(other, "Chaser")
	end)
	PlayerState.setRole(other, "Student")
	PlayerState.setRole(chaser, "Chaser")

	local loadedAt = 0
	cause("the Student's character is replaced", chaser, student, function()
		loadedAt = time()
		reload(student)
	end)
	local mark = #events
	sight(chaser, student)
	local event = eventAfter(mark, "Spotted", student)
	local after = if event then event.at - loadedAt else math.huge
	check(
		"a new character is protected",
		after >= 2 and after < math.huge,
		string.format("Spotted %.3f s after it was loaded", after)
	)
	cause("the Chaser's character is replaced", chaser, student, function()
		reload(chaser)
	end)
end

local function roundEnds(chaser: Player, student: Player)
	cause("the round ends", chaser, student, function()
		Workspace:SetAttribute("RoundSpeed", 60)
		RoundService.endRound(RoundState.getId(), "Test")
	end)
	waitState("Waiting")
end

local function deaths(chaser: Player, student: Player, other: Player)
	begin()
	stand(other, -50, 43)
	cause("the Student dies", chaser, student, function()
		humanoidOf(student).Health = 0
	end)
	cause("the Chaser dies", chaser, other, function()
		humanoidOf(chaser).Health = 0
	end)
	finish()
end

local function leaves(chaser: Player, student: Player, other: Player)
	begin()
	task.wait(2)
	stand(other, -50, 43)
	cause("the Student leaves", chaser, student, function()
		student:Destroy()
	end)
	cause("the Chaser leaves", chaser, other, function()
		chaser:Destroy()
	end)
	check("a leaver is not spotted", not VisionService.isSpotted(student), "no record")
	finish()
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
	local players: { Player } = {}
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
	if #players < 3 then
		skip("sight between players", "needs a multiplayer test with 3 or 6 players")
		return
	end
	local chaser, student, other = players[1], players[2], players[3]
	for index, player in players do
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		question(player, "force", true)
	end
	local students = table.clone(players)
	table.remove(students, 1)
	say(`{#players} players, Chaser {chaser.Name}`)

	protection(chaser, student)
	stand(other, -50, 43)
	angles(chaser, student)
	cone(chaser, student, other)
	redScreen(chaser, student, other)
	walls(chaser, student)
	tables(chaser, student)
	blocking(chaser, student, other)
	finish()

	begin()
	-- Past spawn protection.
	task.wait(2)
	for index, extra in students do
		if index > 1 then
			stand(extra, -50 - 3 * index, 43)
		end
	end
	timing(chaser, student)
	cost(chaser, students)
	causes(chaser, student, other)
	roundEnds(chaser, student)

	deaths(chaser, student, other)
	-- Last, because the players are gone afterwards.
	leaves(chaser, student, other)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("one LostSight for each Spotted, none outside Playing", #faults == 0, table.concat(faults, "; "))
say(`{#events} events, {#Players:GetPlayers()} players left`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
