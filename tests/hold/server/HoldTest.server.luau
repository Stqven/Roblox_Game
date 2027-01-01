-- Test only, built by hold.project.json and never published. Prints PASS or FAIL lines for holding,
-- throwing and letting go, between three real clients on the school map.
-- To run it with delay, first set the inbound and outbound minimum delay in Studio's NetworkSettings
-- to 75 ms each, and set them back to 0 afterwards.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts

-- Yaws that face along the map's axes.
local NORTH, SOUTH, EAST = 0, math.pi, -math.pi / 2

local passed, failed = 0, 0

local function say(text: string)
	print(`[HoldTest] {text}`)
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
ask.Name = "HoldTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "HoldTestReady"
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

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function degreesApart(a: number, b: number): number
	return math.deg(math.abs(math.atan2(math.sin(a - b), math.cos(a - b))))
end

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

local function face(player: Player, yaw: number)
	question(player, "face", yaw)
	waitFor(5, function()
		return degreesApart(yawOf(rootOf(player).CFrame), yaw) < 2
	end)
end

-- Every change of Status, to count catches.
local caught: { [Player]: number } = {}

local function isHolding(chaser: Player): boolean
	return chaser:GetAttribute("Holding") == true
end

-- Presses grab until the Student is held. Now and then a frozen window loses a press.
local function grab(chaser: Player, student: Player): boolean
	for _ = 1, 4 do
		task.spawn(question, chaser, "press", { "ChaserContext", "Grab" })
		if waitFor(2.5, function()
			return isHolding(chaser)
		end) then
			return PlayerState.getStatus(student) == "Grabbed"
		end
	end
	return false
end

-- Stands them a grab apart. The Student's back is turned to her.
local function pair(chaser: Player, student: Player, x: number?, z: number?)
	local atX, atZ = x or -20, z or 39
	stand(chaser, atX, atZ)
	stand(student, atX + 6, atZ)
	face(chaser, EAST)
	face(student, EAST)
end

local function free(chaser: Player): (boolean, string)
	local root = rootOf(chaser)
	local humanoid = (chaser.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local ok = not isHolding(chaser)
		and not root.Anchored
		and root:FindFirstChild("Hold") == nil
		and humanoid.WalkSpeed > 0
		and chaser:GetAttribute("HoldUntil") == nil
		-- Her speed only drops to 0 in the next movement step.
		and time() >= ((chaser:GetAttribute("RootedUntil") or 0) :: any)
	return ok, `holding {isHolding(chaser)}, speed {humanoid.WalkSpeed}, anchored {root.Anchored}`
end

-- Walks her, and turns her view, and says whether both work.
local function hasControl(name: string, chaser: Player)
	-- The head start runs on time(), which falls behind real time while the server is busy.
	local since, sinceReal = time(), os.clock()
	waitFor(30, function()
		return free(chaser) or time() - since > GameConfig.Finisher.HeadStart + 1.5
	end)
	local waited = string.format("waited %.2f s, %.2f s in real time", time() - since, os.clock() - sinceReal)
	stand(chaser, -20, 39)
	face(chaser, EAST)
	local from = rootOf(chaser).Position
	walk(chaser, Vector3.new(1, 0, 0))
	task.wait(0.8)
	walk(chaser, nil)
	local walked = (rootOf(chaser).Position - from).Magnitude
	face(chaser, NORTH)
	local off = degreesApart(yawOf(rootOf(chaser).CFrame), NORTH)
	local view = question(chaser, "view")
	local ok, why = free(chaser)
	check(
		`AC6 {name}`,
		ok and walked > 3 and off < 3 and view.type == "Custom" and not view.hint,
		string.format("%s, %s, walked %.1f, view off by %.0f, camera %s", waited, why, walked, off, view.type)
	)
end

-- Measures the two bodies on the server for a while.
local function watch(chaser: Player, student: Player, seconds: number): (number, number, number, number)
	local least, most, facing, through = math.huge, 0, 0, 0
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("Map") :: Instance }
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		local a, b = rootOf(chaser), rootOf(student)
		local offset = a.CFrame:PointToObjectSpace(b.Position)
		least, most = math.min(least, -offset.Z), math.max(most, -offset.Z)
		facing = math.max(facing, degreesApart(yawOf(b.CFrame), yawOf(a.CFrame) + math.pi))
		if Workspace:Raycast(a.Position, b.Position - a.Position, params) then
			through += 1
		end
		RunService.Heartbeat:Wait()
	end
	return least, most, facing, through
end

local function carrying(chaser: Player, student: Player, third: Player)
	pair(chaser, student, -40, 39)
	check("grabbed from behind", grab(chaser, student), PlayerState.getStatus(student))
	task.wait(GameConfig.View.FaceTurnTime + 0.4)
	local _, _, facing = watch(chaser, student, 0.3)
	local view = question(student, "view", chaser.UserId)
	local toHer = (rootOf(chaser).Position - rootOf(student).Position) * Vector3.new(1, 0, 1)
	local look = (view.frame.LookVector * Vector3.new(1, 0, 1)).Unit
	local off = math.deg(math.acos(math.clamp(look:Dot(toHer.Unit), -1, 1)))
	check(
		"AC4 turned to face her",
		facing < 5 and off < 5,
		string.format("body off by %.1f degrees, their view by %.1f", facing, off)
	)
	check("she is shown her keys", question(chaser, "view").hint == true, tostring(question(chaser, "view").hintText))

	local from = rootOf(chaser).Position
	walk(chaser, Vector3.new(1, 0, 0))
	task.spawn(question, chaser, "face", EAST)
	local gaps = question(third, "gap", { chaser.UserId, student.UserId })
	local least, most, turned, through = watch(chaser, student, 1)
	walk(chaser, nil)
	local walked = (rootOf(chaser).Position - from).Magnitude
	check(
		"AC5 walks with them in front",
		walked > 8 and most < 4 and least > 3 and turned < 5 and through == 0,
		string.format("walked %.1f, gap %.2f to %.2f, facing off %.1f", walked, least, most, turned)
	)
	check("AC5 on another screen", gaps[1] > 3 and gaps[2] < 4, string.format("gap %.2f to %.2f", gaps[1], gaps[2]))

	for index, yaw in { NORTH, EAST, SOUTH } do
		face(chaser, yaw)
		local near, far, wrong, walls = watch(chaser, student, 0.3)
		check(
			`AC5 turns {index}`,
			degreesApart(yawOf(rootOf(chaser).CFrame), yaw) < 3 and near > 1 and far < 4 and wrong < 5 and walls == 0,
			string.format("gap %.2f to %.2f, facing off %.1f, walls %d", near, far, wrong, walls)
		)
	end

	-- The Student tries everything while she stands still.
	local before = rootOf(chaser).Position
	task.spawn(question, student, "cheat", 2)
	local near, far = watch(chaser, student, 2)
	check(
		"AC3 nothing the Student does frees them",
		isHolding(chaser)
			and PlayerState.getStatus(student) == "Grabbed"
			and near > 1
			and far < 4
			and (rootOf(chaser).Position - before).Magnitude < 0.5,
		string.format("gap %.2f to %.2f, she moved %.2f", near, far, (rootOf(chaser).Position - before).Magnitude)
	)
	question(chaser, "press", { "HoldContext", "LetGo" })
	waitFor(1, function()
		return not isHolding(chaser)
	end)
	check("G lets go", PlayerState.getStatus(student) == "Alive", PlayerState.getStatus(student))
end

-- Grabbed facing a wall that is nearer than arm's length to the Student, then pushed at it.
local function walls(chaser: Player, student: Player)
	stand(chaser, -18, 39)
	stand(student, -18, 34.5)
	face(chaser, NORTH)
	check("grabbed beside a wall", grab(chaser, student), PlayerState.getStatus(student))
	-- Until they are at arm's length.
	task.wait(GameConfig.View.FaceTurnTime + 0.4)
	walk(chaser, Vector3.new(0, 0, -1))
	local _, most, _, through = watch(chaser, student, 1.5)
	walk(chaser, Vector3.new(1, 0, 0))
	local _, slid, _, more = watch(chaser, student, 1)
	walk(chaser, nil)
	check(
		"AC5 never through a wall",
		through == 0 and more == 0 and most < 4 and slid < 4 and rootOf(student).Position.Z > 31,
		string.format(
			"walls between %d and %d times, gap up to %.2f and %.2f, Student at z %.1f, she at %.1f",
			through,
			more,
			most,
			slid,
			rootOf(student).Position.Z,
			rootOf(chaser).Position.Z
		)
	)
	question(chaser, "press", { "HoldContext", "LetGo" })
	waitFor(1, function()
		return not isHolding(chaser)
	end)
	hasControl("after letting go", chaser)
end

-- The height of the floor at a point on or under the stairs. On them, that is the slope over the steps.
local function floorAt(x: number, z: number): number
	local params = RaycastParams.new()
	params.IncludeInstances =
		{ Workspace:FindFirstChild("Map") :: Instance, Workspace:FindFirstChild("Baseplate") :: Instance }
	-- From above the gym's highest step, so that it can't start inside one.
	local hit = Workspace:Raycast(Vector3.new(x, 24, z), Vector3.new(0, -30, 0), params)
	return if hit then hit.Position.Y else 0
end

-- How far a player's feet are above the floor right below them, less than 0 inside a step.
local function aboveFloor(player: Player): number
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	return root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight - floorAt(root.Position.X, root.Position.Z)
end

-- Up one of the gym's stairs to the gallery with a Student and down again, and a Student grabbed from
-- below.
local function stairs(chaser: Player, student: Player, x: number)
	local south = math.pi
	stand(chaser, x, 86)
	stand(student, x, 91)
	face(chaser, south)
	check("grabbed at the foot of the stairs", grab(chaser, student), PlayerState.getStatus(student))
	task.wait(GameConfig.View.FaceTurnTime + 0.4)
	walk(chaser, Vector3.new(0, 0, 1))
	local lowest, farthest = math.huge, 0
	local arrived = waitFor(6, function()
		lowest = math.min(lowest, aboveFloor(student))
		farthest = math.max(farthest, (rootOf(student).Position - rootOf(chaser).Position).Magnitude)
		return rootOf(chaser).Position.Z > 119
	end)
	walk(chaser, nil)
	task.wait(0.5)
	check(
		"AC5 carried up the stairs",
		arrived and isHolding(chaser) and math.abs(aboveFloor(chaser)) < 0.5 and rootOf(chaser).Position.Y > 16,
		string.format("she is at %.1f, %.1f, %.1f", x, rootOf(chaser).Position.Y, rootOf(chaser).Position.Z)
	)
	check(
		"AC5 never inside a step",
		lowest > -1.3 and farthest < 5.5,
		string.format("feet at least %.2f above the floor, up to %.2f studs from her", lowest, farthest)
	)
	question(chaser, "press", { "HoldContext", "LetGo" })
	waitFor(1, function()
		return not isHolding(chaser)
	end)
	task.wait(GameConfig.Finisher.NoRegrabTime + 0.5)

	stand(chaser, x, 124, 16)
	stand(student, x, 119.5, 16)
	face(chaser, NORTH)
	check("KAN-79 grabbed at the top of the stairs", grab(chaser, student), PlayerState.getStatus(student))
	task.wait(GameConfig.View.FaceTurnTime + 0.4)
	walk(chaser, Vector3.new(0, 0, -1))
	lowest, farthest = math.huge, 0
	arrived = waitFor(6, function()
		lowest = math.min(lowest, aboveFloor(student))
		farthest = math.max(farthest, (rootOf(student).Position - rootOf(chaser).Position).Magnitude)
		return rootOf(chaser).Position.Z < 91
	end)
	walk(chaser, nil)
	task.wait(0.5)
	check(
		"KAN-79 AC3 carried down the stairs",
		arrived and isHolding(chaser) and math.abs(aboveFloor(chaser)) < 0.5 and lowest > -1.3 and farthest < 5.5,
		string.format(
			"she is at %.1f, %.1f, %.1f, their feet at least %.2f above the floor, up to %.2f studs from her",
			x,
			rootOf(chaser).Position.Y,
			rootOf(chaser).Position.Z,
			lowest,
			farthest
		)
	)
	question(chaser, "press", { "HoldContext", "LetGo" })
	waitFor(1, function()
		return not isHolding(chaser)
	end)
	task.wait(GameConfig.Finisher.NoRegrabTime + 0.5)

	stand(chaser, x, 96.3, floorAt(x, 96.3))
	stand(student, x, 100.5, floorAt(x, 100.5))
	face(chaser, south)
	check("grabbed from three steps below", grab(chaser, student), PlayerState.getStatus(student))
	lowest = math.huge
	local untilTime = os.clock() + 1.5
	while os.clock() < untilTime do
		lowest = math.min(lowest, aboveFloor(student))
		RunService.Heartbeat:Wait()
	end
	question(chaser, "press", { "HoldContext", "LetGo" })
	waitFor(1, function()
		return not isHolding(chaser)
	end)
	task.wait(0.7)
	local from = rootOf(student).Position
	walk(student, Vector3.new(0, 0, 1))
	task.wait(0.8)
	walk(student, nil)
	check(
		"AC5 not pulled into the steps",
		lowest > -1.3 and (rootOf(student).Position - from).Magnitude > 3,
		string.format(
			"feet at least %.2f above the floor, then walked %.1f",
			lowest,
			(rootOf(student).Position - from).Magnitude
		)
	)
end

local function lettingGo(chaser: Player, student: Player)
	task.wait(GameConfig.Finisher.NoRegrabTime)
	pair(chaser, student)
	grab(chaser, student)
	-- Too soon: she has only just grabbed them.
	question(chaser, "press", { "HoldContext", "LetGo" })
	task.wait(GameConfig.Finisher.PressDelay + 0.2)
	question(chaser, "press", { "HoldContext", "LetGo" })
	local letGo = waitFor(1, function()
		return not isHolding(chaser)
	end)
	local at = os.clock()
	check("AC3 she lets go", letGo and PlayerState.getStatus(student) == "Alive", PlayerState.getStatus(student))
	local from = rootOf(chaser).Position
	walk(chaser, Vector3.new(-1, 0, 0))
	while os.clock() - at < GameConfig.Finisher.HeadStart - 0.15 do
		RunService.Heartbeat:Wait()
	end
	local moved = (rootOf(chaser).Position - from).Magnitude
	check("2 s head start", moved < 0.3, string.format("she moved %.2f", moved))
	task.wait(0.5)
	walk(chaser, nil)
	check("and then she walks", (rootOf(chaser).Position - from).Magnitude > 1, "0.35 s after it")
	-- A swing inside the 3 s, then one after it.
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	face(chaser, EAST)
	waitFor(5, function()
		return os.clock() - at >= GameConfig.Finisher.NoRegrabTime + 0.2
	end)
	check("caught again after 3 s", grab(chaser, student), PlayerState.getStatus(student))
end

-- Leaves the hold that lettingGo ended with to run out.
local function runsOut(name: string, chaser: Player, student: Player)
	local ends = chaser:GetAttribute("HoldUntil")
	waitFor(GameConfig.Finisher.ReleaseTime + 2, function()
		return not isHolding(chaser)
	end)
	local late = Workspace:GetServerTimeNow() - (ends or 0)
	check(
		`AC2 {name}`,
		ends ~= nil and math.abs(late) <= 0.2 and PlayerState.getStatus(student) == "Alive",
		string.format("ended %.3f s from the 10 s mark, Student %s", late, PlayerState.getStatus(student))
	)
end

local function noRegrab(chaser: Player, student: Player)
	-- Straight after a hold ran out.
	stand(student, rootOf(chaser).Position.X + 6, rootOf(chaser).Position.Z)
	question(chaser, "press", { "ChaserContext", "Grab" })
	task.wait(0.8)
	check("no grab again within 3 s", not isHolding(chaser), PlayerState.getStatus(student))
	task.wait(GameConfig.Finisher.NoRegrabTime)
end

local function throwing(chaser: Player, student: Player, third: Player, down: boolean)
	pair(chaser, student, if down then -40 else -18, 39)
	if not down then
		stand(student, -18, 34)
		face(chaser, NORTH)
	end
	question(chaser, "pitch", if down then -math.rad(50) else 0)
	-- Down since before the grab, so it is not a press.
	question(chaser, "hold", { "HoldContext", "Throw", true })
	check("held before a throw", grab(chaser, student), PlayerState.getStatus(student))
	task.wait(1)
	check("a button already down doesn't throw", student:GetAttribute("Thrown") ~= true, "after 1 s")
	question(chaser, "hold", { "HoldContext", "Throw", false })
	for _, player in { chaser, student, third } do
		question(player, "stages")
	end
	caught[student] = 0
	local left = ReplicatedStorage:FindFirstChild("RoundState") :: Instance
	local before = left:GetAttribute("StudentsLeft") :: number
	task.spawn(question, chaser, "spam", { "HoldContext", "Throw", 3 })
	local threw = waitFor(2, function()
		return student:GetAttribute("Thrown") == true
	end)
	local at = os.clock()
	-- Letting go is too late now.
	task.spawn(question, chaser, "spam", { "HoldContext", "LetGo", 1 })
	local out = waitFor(4, function()
		return PlayerState.getStatus(student) == "Spectating"
	end)
	local took = os.clock() - at
	task.wait(1)
	local surface = if down then "Floor" else "Wall"
	check(
		`AC1 {surface}: out once`,
		threw and out and caught[student] == 1 and left:GetAttribute("StudentsLeft") == before - 1,
		`{caught[student]} catches, Students left {before} to {left:GetAttribute("StudentsLeft")}`
	)
	check(
		`{surface}: out 1.5 s after the throw`,
		math.abs(took - GameConfig.Finisher.Duration) < 0.2,
		string.format("%.2f s", took)
	)
	check(`{surface}: their body is gone`, student.Character == nil or student.Character.Parent == nil, "server")
	task.wait(2.5)
	for _, player in { chaser, student, third } do
		local seen = table.concat(question(player, "stages"), ", ")
		local view = question(player, "view")
		local wanted = `WindUp {surface} by {chaser.Name}, Thrown, Landed{surface}, Gone`
		check(`{surface} as {player.Name} sees it`, seen == wanted and view.copies == 0, `{seen}; {view.copies} left`)
	end
	local view = question(student, "view")
	check(`{surface}: they watch the school`, view.type == "Scriptable", `camera {view.type} at {view.frame.Position}`)
	question(chaser, "pitch", 0)
	hasControl(`after a throw at the {string.lower(surface)}`, chaser)
end

local function roundEnds(chaser: Player, student: Player, inThrow: boolean)
	pair(chaser, student)
	grab(chaser, student)
	task.wait(1)
	caught[student] = 0
	if inThrow then
		question(chaser, "press", { "HoldContext", "Throw" })
		waitFor(1, function()
			return student:GetAttribute("Thrown") == true
		end)
		task.wait(0.5)
	end
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(1)
	local ok, why = free(chaser)
	local view = question(student, "view")
	check(
		`round ends in a {if inThrow then "throw" else "hold"}`,
		ok and caught[student] == 0 and student.Character ~= nil and view.type == "Custom" and view.copies == 0,
		`{caught[student]} catches, Student {PlayerState.getStatus(student)}, {why}, camera {view.type}`
	)
	finish()
end

-- Two real throws in one round, which the second one ends.
local function bothThrown(chaser: Player, student: Player, third: Player)
	local id = RoundState.getId()
	for index, victim in { student, third } do
		pair(chaser, victim)
		check(`both thrown: grab {index}`, grab(chaser, victim), PlayerState.getStatus(victim))
		task.wait(GameConfig.Finisher.PressDelay + 0.2)
		question(chaser, "press", { "HoldContext", "Throw" })
		local out = waitFor(5, function()
			return PlayerState.getStatus(victim) == "Spectating"
		end)
		task.wait(0.5)
		check(
			`both thrown: {index} out, their body gone`,
			out and (victim.Character == nil or victim.Character.Parent == nil),
			PlayerState.getStatus(victim)
		)
		local ok, why = free(chaser)
		check(`both thrown: she is free after {index}`, ok, why)
		if index == 1 then
			check("both thrown: one left, still Playing", RoundState.getState() == "Playing", RoundState.getState())
		end
	end
	local result = RoundState.getResult(id)
	check(
		"both thrown: every Student caught",
		RoundState.getState() == "Results"
			and result ~= nil
			and result.reason == "AllCaught"
			and result.winner == "Chaser"
			and result.caught == 2,
		`state {RoundState.getState()}, result {ReplicatedStorage:WaitForChild("RoundState"):GetAttribute("Result")}`
	)
	finish()
end

local function run()
	local wanted = 3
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
	local chaser, student, third = players[1], players[2], players[3]
	for index, player in players do
		for _, context in { "StudentContext", "ChaserContext", "HoldContext" } do
			for _, action in (player:WaitForChild(context, 10) :: Instance):GetChildren() do
				addBinding(player, context, action.Name)
			end
		end
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		player:GetAttributeChangedSignal("Status"):Connect(function()
			if player:GetAttribute("Status") == "Spectating" then
				caught[player] = (caught[player] or 0) + 1
			end
		end)
		question(player, "force", true)
	end

	begin()
	stand(third, -45, 45)
	carrying(chaser, student, third)
	hasControl("after a walk with a Student", chaser)
	task.wait(1)
	walls(chaser, student)
	lettingGo(chaser, student)
	runsOut("runs out", chaser, student)
	noRegrab(chaser, student)
	hasControl("after it ran out", chaser)
	finish()

	begin()
	stand(third, -45, 45)
	stairs(chaser, student, -56)
	task.wait(GameConfig.Finisher.NoRegrabTime)
	stairs(chaser, student, -18)
	finish()

	begin()
	stand(third, -45, 45)
	throwing(chaser, student, third, false)
	finish()
	begin()
	stand(third, -45, 45)
	throwing(chaser, student, third, true)
	finish()

	begin()
	stand(third, -45, 45)
	bothThrown(chaser, student, third)

	begin()
	stand(third, -45, 45)
	roundEnds(chaser, student, false)
	begin()
	stand(third, -45, 45)
	roundEnds(chaser, student, true)

	-- Last, because the players are gone afterwards. In a hold the Student leaves, then she does.
	begin()
	stand(third, -45, 45)
	pair(chaser, student)
	grab(chaser, student)
	task.wait(0.6)
	student:Destroy()
	task.wait(0.5)
	hasControl("after the Student left", chaser)
	pair(chaser, third)
	grab(chaser, third)
	task.wait(0.6)
	chaser:Destroy()
	task.wait(1)
	local humanoid = (third.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	check(
		"she leaves during a hold",
		PlayerState.getStatus(third) ~= "Grabbed"
			and PlayerState.getStatus(third) ~= "Spectating"
			and not humanoid.PlatformStand
			and rootOf(third):FindFirstChild("Hold") == nil,
		`Student {PlayerState.getStatus(third)}`
	)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
