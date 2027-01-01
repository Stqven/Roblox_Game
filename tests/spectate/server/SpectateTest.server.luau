-- Test only, built by spectate.project.json and never published. Catches real players on the school map
-- and checks what they are shown until the next round. With 4 players it checks everything. With 3 the
-- lines that need a second Student to watch are SKIPPED.
--   StudioTestService:ExecuteMultiplayerTestAsync(4, 4)
local LogService = game:GetService("LogService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintBot") :: ModuleScript) :: any
local WallBot = require(ReplicatedStorage:WaitForChild("WallBot") :: ModuleScript) :: any
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local LostItem = require(ReplicatedStorage.Shared.LostItem)
local Seen = require(ReplicatedStorage.SpectateSeen)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any
local Dummy = require(script.Parent:WaitForChild("DummyTask") :: ModuleScript) :: any
local pure = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local EAST = -math.pi / 2
-- Low gap G3, in the north wall of classroom B: a clear lane along Z, with room to sprint and to stop.
local GAP_X, GAP_FROM, GAP_SLIDE, GAP_PAST = -8, 20, -15, -30
-- Bare ground west of the school, for a wall to run along: the run-up, the jump, and the wall. The same
-- distances as in the wall run's own test.
local LANE_X, LANE_FROM, LANE_JUMP, LANE_WALL, LANE_END = -110, 60, -6, -10, -70
local HALL_FROM, HALL_Z = 62, 66 -- the west end of the main building's north hall
local LANE_FACE = 1.6 -- studs from the runner's line to the wall
local WORD_DELAY = 0.3 -- s the server's word on who is watched is kept back
local STREAM_NEAR = 80 -- studs round the watched Student that have to be there
local FAR = Vector3.new(230, 0, 225) -- the far corner room of the school

local arguments = StudioTestService:GetTestArgs()
local wanted = if type(arguments) == "number" then arguments else 3
local passed, failed, unjudged = 0, 0, 0

local function say(text: string)
	print(`[SpectateTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local FEWEST = 6 -- frames a second a screen has to draw for its measurements to count
local LONGEST_GAP = 0.3 -- s between two frames of a wall run

local function enoughFrames(frames: number, seconds: number): boolean
	return frames >= FEWEST * seconds
end

-- For what is measured on a watcher's screen. set says whether what it looks at really happened. If it did
-- but the screen drew too little of it, the line says so: it isn't passed, but it is no fault of the game.
local function judge(name: string, set: boolean, enough: boolean, ok: boolean, frames: number, detail: string)
	if set and not enough then
		unjudged += 1
		check(
			name,
			false,
			`CAN'T JUDGE, the screen drew too few frames ({frames}), which says nothing about the game. {detail}`
		)
	else
		check(name, set and ok, detail)
	end
end

-- What the engine says when a client sends an input action the server doesn't have.
local unknownActions = 0
LogService.MessageOut:Connect(function(message)
	if string.find(message, "Unknown action", 1, true) then
		unknownActions += 1
	end
end)

-- HoldBot last, as both say which way a character walks.
SprintBot.start()
WallBot.start()
HoldBot.start()
-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)
-- So that every round has tasks to count. The real ones are off in this place.
local dummyType = Dummy.new("Dummy", "TaskSpot")
local setUpDummy = dummyType.setup
dummyType.setup = function(this: any)
	setUpDummy(this)
	this.clue = { number = 701, symbol = "Star" }
end
TaskService.registerType(dummyType)

-- Lets a test keep the server's word on who is watched from one player for a while, as a slow connection
-- would. The watcher's screen has to move on without it.
type Delay = { seconds: number, since: number?, passed: number? }
local delays: { [Player]: Delay } = {}
local setWatching = PlayerState.setWatching
PlayerState.setWatching = function(player: Player, userId: number?)
	local delay = delays[player]
	if delay and not delay.passed and userId ~= PlayerState.getWatching(player) then
		local since = delay.since or os.clock()
		delay.since = since
		if os.clock() - since < delay.seconds then
			return
		end
		delay.passed = os.clock() - since
	end
	setWatching(player, userId)
end

local ask = Instance.new("RemoteFunction")
ask.Name = "SpectateTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "SpectateTestReady"
ready.Parent = ReplicatedStorage
local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	table.insert(readyPlayers, player)
end)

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
	if not waitFor(40, function()
		return RoundState.getState() == state
	end) then
		error(`Timed out waiting for {state}, state {RoundState.getState()}`)
	end
end

local function begin(roles: { [Player]: string })
	waitState("Waiting")
	for player, role in roles do
		PlayerState.setRole(player, role)
	end
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	-- The checks take longer than a round.
	local state = ReplicatedStorage:WaitForChild("RoundState")
	state:SetAttribute("EndTime", Workspace:GetServerTimeNow() + 900)
	task.wait(1)
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function stand(player: Player, x: number, z: number)
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local position = Vector3.new(x, humanoid.HipHeight + root.Size.Y / 2 + 0.1, z);
	(player.Character :: Model):PivotTo(CFrame.new(position) * root.CFrame.Rotation)
	waitFor(30, function()
		local seen = question(player, "where")
		return seen ~= nil and ((seen - rootOf(player).Position) * Vector3.new(1, 0, 1)).Magnitude < 0.5
	end)
end

local function grab(chaser: Player, student: Player): boolean
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	question(chaser, "face", EAST)
	task.wait(0.5)
	for _ = 1, 4 do
		task.spawn(question, chaser, "press", { "ChaserContext", "Grab" })
		if waitFor(2.5, function()
			return PlayerState.getStatus(student) == "Grabbed"
		end) then
			return true
		end
	end
	return false
end

local function throw(chaser: Player, student: Player): boolean
	task.wait(GameConfig.Finisher.PressDelay + 0.3)
	for _ = 1, 3 do
		task.spawn(question, chaser, "press", { "HoldContext", "Throw" })
		if waitFor(1.5, function()
			return student:GetAttribute("Thrown") == true
		end) then
			return true
		end
	end
	return false
end

-- One hat with a type and one without, as older ones have.
local function giveHats(player: Player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	for index, kind in { Enum.AccessoryType.Hat, Enum.AccessoryType.Unknown } do
		local hat = Instance.new("Accessory")
		hat.Name = `TestHat{index}`
		hat.AccessoryType = kind
		local handle = Instance.new("Part")
		handle.Name = "Handle"
		handle.Size = Vector3.new(1.4, 0.6, 1.4)
		handle.CanCollide = false
		handle.CanQuery = false
		handle.Massless = true
		local attachment = Instance.new("Attachment")
		attachment.Name = "HatAttachment"
		attachment.Parent = handle
		handle.Parent = hat
		humanoid:AddAccessory(hat)
	end
end

local function watching(player: Player): number?
	return player:GetAttribute("Watching") :: any
end

-- Has the server show the watcher that Student, without keys, so that a fault in the keys fails only the
-- checks of the keys.
local function show(watcher: Player, target: Player)
	-- Past any limit an earlier check used up.
	task.wait(1.1)
	question(watcher, "ask", { { RoundState.getId(), target.UserId } })
	local shown: boolean = question(watcher, "watches", target.UserId)
	if not shown then
		check("set up: the right Student is watched", false, `{watching(watcher)}, not {target.UserId}`)
	end
end

-- set says whether what is being looked at really happened.
local function throughEyes(name: string, watcher: Player, target: Player, seconds: number, set: boolean?): Seen.Sample
	local seen: Seen.Sample = question(watcher, "sample", { target.UserId, seconds })
	judge(
		name,
		set ~= false,
		enoughFrames(seen.frames, seconds),
		seen.away < 2 and seen.tilt < 0.5 and seen.shown == 0 and seen.near >= 0.5 and seen.inside == 0,
		seen.frames,
		string.format(
			"%d frames, up to %.2f studs from the eyes, tilt %.2f degrees, %d head or hat parts shown, nearest %s at %.2f, %d frames in a wall, hidden as too near: %s",
			seen.frames,
			seen.away,
			seen.tilt,
			seen.shown,
			seen.part,
			seen.near,
			seen.inside,
			if seen.limbs == "" then "none" else seen.limbs
		)
	)
	return seen
end

-- That the view went down or up as fast as it is meant to, and not in one step. Half as much again is
-- allowed, for uneven frames. Something overhead may push it down faster, which is only told. set says
-- whether the eyes really went down. On a screen so slow that one step would look no faster, it can't tell.
local function noJolt(name: string, seen: Seen.Sample, seconds: number, set: boolean)
	local view = GameConfig.View
	local most = (view.StandEyeHeight - view.GroundEyeHeight) / GameConfig.Fall.ViewTime * 1.5
	judge(
		name,
		set,
		seen.fastest > most or (enoughFrames(seen.frames, seconds) and seen.inOneStep > most),
		seen.fastest > 1 and seen.fastest <= most,
		seen.frames,
		string.format(
			"at most %.1f studs/s up or down, %.1f allowed, in one step it would be %.1f. Under something low %.1f",
			seen.fastest,
			most,
			seen.inOneStep,
			seen.pushed
		)
	)
end

local function refusals(watcher: Player, target: Player, chaser: Player, spare: Player?)
	local id = RoundState.getId()
	local bad: { { any } } = {
		{ id, chaser.UserId },
		{ id, watcher.UserId },
		{ id, 0.5 },
		{ id, 1e300 },
		{ id, 0 / 0 },
		{ id, tostring(target.UserId) },
		{ id },
		{ id + 1, chaser.UserId },
		{ chaser.UserId },
	}
	local before = watching(watcher)
	question(watcher, "ask", bad)
	task.wait(1.2)
	check(
		"the server refuses the Chaser, oneself and nonsense",
		watching(watcher) == before,
		`{before} to {watching(watcher)}`
	)
	if not spare then
		return
	end
	-- A Student who may be watched, so that only the round is wrong. Then the same with the right round.
	local other = if before == target.UserId then spare else target
	question(watcher, "ask", { { id + 1, other.UserId }, { id - 1, other.UserId } })
	task.wait(1.2)
	local stale = watching(watcher)
	question(watcher, "ask", { { id, other.UserId } })
	local taken: boolean = question(watcher, "watches", other.UserId)
	check(
		"the server refuses another round's request, and takes the same one for this round",
		stale == before and taken,
		`{before} to {stale}, then {watching(watcher)}`
	)
end

local function choosing(watcher: Player, first: Player, second: Player)
	local other = if watching(watcher) == first.UserId then second else first
	local left = if other == first then second else first
	for _, way in { "Next", "Previous" } do
		local target = if way == "Next" then other else left
		local count: number = question(watcher, "press", { "SpectateContext", way })
		local shown: boolean = question(watcher, "watches", target.UserId)
		check(
			`{way} changes who is watched`,
			shown and count == 1,
			`{watching(watcher)}, wanted {target.UserId}, pressed {count} times`
		)
	end
	check("the one left has their head back", question(watcher, "head", other.UserId) >= 2, "head and hats")
	task.wait(1.1)
	local changes = 0
	local connection = watcher:GetAttributeChangedSignal("Watching"):Connect(function()
		changes += 1
	end)
	local calls = {}
	for index = 1, 40 do
		table.insert(calls, { RoundState.getId(), if index % 2 == 1 then other.UserId else left.UserId })
	end
	question(watcher, "ask", calls)
	task.wait(0.8)
	connection:Disconnect()
	-- Signals may be merged, so this is a most.
	check("too many requests are dropped", changes <= GameConfig.Network.MaxCallsPerSecond, `{changes} changes of 40`)
end

local function farEnd(watcher: Player, target: Player)
	stand(target, FAR.X, FAR.Z)
	task.wait(3)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("Map") :: Instance }
	params.MaxParts = 0
	local at = rootOf(target).Position
	local here = #Workspace:GetPartBoundsInRadius(at, 80, params)
	local there = question(watcher, "parts", { at, 80 })
	check("AC3 nothing missing at the far end after 3 s", here > 0 and there == here, `{there} of {here} parts`)
	check(
		"AC3 the world is loaded round the watched Student",
		watcher.ReplicationFocus == rootOf(target),
		tostring(watcher.ReplicationFocus)
	)
	throughEyes("AC2 through their eyes at the far end", watcher, target, 1)
end

local function moving(watcher: Player, target: Player)
	target:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
	task.spawn(function()
		for index = 1, 6 do
			question(target, "face", index * 1.2)
		end
	end)
	throughEyes("AC4 level and close while they walk and turn", watcher, target, 1.8)
	target:SetAttribute("TestWalk", nil)
	question(target, "face", EAST)
	task.wait(0.7)
	local still: Seen.Sample = question(watcher, "sample", { target.UserId, 1 })
	judge(
		"AC4 faces the way they do",
		true,
		enoughFrames(still.frames, 1),
		still.off < 3,
		still.frames,
		string.format("%.1f degrees off", still.off)
	)

	-- Both screens, with the Student looking level and then up.
	local level: Seen.Looks = question(watcher, "looks", target.UserId)
	question(target, "pitchTo", 50)
	local own: Seen.Looks = question(target, "looks", target.UserId)
	local copied: Seen.Looks = question(watcher, "looks", target.UserId)
	question(target, "pitchTo", 0)
	check(
		"the view stays level when they look up",
		own.view > 45 and math.abs(copied.view) < 0.5,
		string.format("%.1f degrees on their screen, %.1f on the watcher's", own.view, copied.view)
	)
	say(
		string.format(
			"INFO up and down on the watcher's client: their head turned %.1f degrees there, and the engine gave %s",
			copied.head - level.head,
			question(watcher, "pitch", target.UserId)
		)
	);

	((ReplicatedStorage :: any).RemoteEvents.Spotted :: RemoteEvent):FireClient(target, true)
	task.wait(0.4)
	local targetView: Seen.View, watcherView: Seen.View = question(target, "view"), question(watcher, "view")
	local theirs, mine = targetView.spotted, watcherView.spotted
	check("their red screen isn't copied", theirs > 0.5 and mine == 0, `theirs {theirs}, the watcher's {mine}`);
	((ReplicatedStorage :: any).RemoteEvents.Spotted :: RemoteEvent):FireClient(target, false)
end

-- A sprint through classroom B and a slide under the low gap into the hall.
local function lowGap(watcher: Player, target: Player)
	stand(target, GAP_X, GAP_FROM)
	question(target, "face", 0)
	task.wait(0.5)
	local result: Seen.Run? = nil
	target:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
	task.spawn(function()
		result = question(target, "run", GAP_SLIDE)
	end)
	task.spawn(function()
		waitFor(4, function()
			return rootOf(target).Position.Z < GAP_PAST - 8
		end)
		target:SetAttribute("TestWalk", nil)
	end)
	-- Someone who runs into a wall after the slide goes lower still.
	local fell = false
	local watchFall = RunService.Heartbeat:Connect(function()
		local character = target.Character
		fell = fell or (character ~= nil and Knockdown.isDown(character))
	end)
	local seen = throughEyes("AC2 through a sprint and a slide under a low gap", watcher, target, 3.5)
	watchFall:Disconnect()
	waitFor(3, function()
		return result ~= nil
	end)
	local z = rootOf(target).Position.Z
	check(
		"and they did sprint, slide and come out of the gap",
		result ~= nil and result.slid and result.top > GameConfig.Slide.MinEntrySpeed and z < GAP_PAST,
		if result
			then string.format("%.1f studs/s, slid %s, now at z %.1f", result.top, tostring(result.slid), z)
			else "no answer"
	)
	local slid = result ~= nil and result.slid
	local lowest = if fell then GameConfig.View.GroundEyeHeight else GameConfig.View.SlideEyeHeight
	judge(
		"a slide: the watcher goes down with them",
		slid,
		enoughFrames(seen.frames, 3.5),
		math.abs(seen.low - lowest) < 0.2,
		seen.frames,
		string.format("down to %.2f studs, wanted %.1f, ran into a wall %s", seen.low, lowest, tostring(fell))
	)
	noJolt("a slide: with no jolt", seen, 3.5, slid)
end

-- The watched Student is knocked down where they stand, as a crash does it. The watcher goes down with
-- them, not in a jolt and without the shake of their own view, and up again after it.
local function falling(watcher: Player, target: Player)
	stand(target, -30, 39)
	task.wait(0.5)
	local character = target.Character :: Model
	local downFor = 0
	task.spawn(function()
		task.wait(0.5)
		CrashState.knock(character, "Wall", time())
		local since = os.clock()
		waitFor(4, function()
			return not Knockdown.isDown(character)
		end)
		downFor = os.clock() - since
	end)
	local seen: Seen.Sample = question(watcher, "sample", { target.UserId, 3.5 })
	local view = GameConfig.View
	local enough = enoughFrames(seen.frames, 3.5)
	local fell = downFor > GameConfig.Fall.KnockdownTime - 0.3 and downFor < 3
	judge(
		"a fall: the watcher goes down with them, and up again",
		fell,
		enough,
		seen.low < view.GroundEyeHeight + 0.2 and math.abs(seen.height - view.StandEyeHeight) < 0.2,
		seen.frames,
		string.format("down for %.2f s, the view down to %.2f studs, then at %.2f", downFor, seen.low, seen.height)
	)
	noJolt("a fall: with no jolt", seen, 3.5, fell)
	judge(
		"a fall: with no shake and no tilt",
		fell,
		enough,
		seen.side < 0.3 and seen.tilt < 0.5,
		seen.frames,
		string.format("%.2f studs to the side, tilt %.2f degrees", seen.side, seen.tilt)
	)
	judge(
		"a fall: nothing of their body in the view",
		fell,
		enough,
		seen.shown == 0 and seen.near >= 0.5 and seen.inside == 0 and seen.away < 2,
		seen.frames,
		string.format(
			"%d head or hat parts, nearest %s at %.2f, %d frames in a wall, %.2f studs from the eyes",
			seen.shown,
			seen.part,
			seen.near,
			seen.inside,
			seen.away
		)
	)
end

-- Builds a wall beside the lane, and stands the Student at the start of the run-up.
local function readyRun(watcher: Player, target: Player, side: number): (Part, boolean)
	if not target:FindFirstChild(SprintBot.CONTEXT) then
		-- Its jump is an input action, so that the runner's own screen predicts it. It stays until they leave, as
		-- taking it away could make their client send an action the server no longer has.
		local context = Instance.new("InputContext")
		context.Name = SprintBot.CONTEXT
		local action = Instance.new("InputAction")
		action.Name = "BotJump"
		action.Type = Enum.InputActionType.Bool
		local binding = Instance.new("InputBinding")
		binding.Name = "Test"
		binding.Type = Enum.InputBindingType.Scriptable
		binding.Parent = action
		action.Parent = context
		context.Parent = target
	end

	local wall = Instance.new("Part")
	wall.Name = `SpectateTestWall_{side}`
	wall.Anchored = true
	wall.Size = Vector3.new(2, 20, LANE_WALL - LANE_END)
	wall.CFrame = CFrame.new(LANE_X + side * (LANE_FACE + 1), 10, (LANE_WALL + LANE_END) / 2)
	wall:AddTag("WallRunnable")
	wall.Parent = Workspace:FindFirstChild("Map")

	stand(target, LANE_X, LANE_FROM)
	question(target, "face", 0)
	target:SetAttribute("WallTestStamina", 100)
	task.wait(0.5)
	local loaded = question(target, "loaded", wall.Name) and question(watcher, "loaded", wall.Name)
	show(watcher, target)
	return wall, loaded
end

-- Sets the Student off. Returns what waits for their run to be over and gives what their screen showed.
local function startRun(target: Player): () -> Seen.OwnRun?
	local driven: Seen.OwnRun? = nil
	target:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
	task.spawn(function()
		driven = question(target, "runWall", LANE_JUMP)
		target:SetAttribute("TestWalk", nil)
	end)
	return function(): Seen.OwnRun?
		waitFor(14, function()
			return driven ~= nil
		end)
		target:SetAttribute("TestWalk", nil)
		target:SetAttribute("WallTestStamina", nil)
		return driven
	end
end

local function isWallRunning(player: Player): boolean
	return player.Character ~= nil and (player.Character :: Model):GetAttribute("WallRunning") == true
end

local function describe(cover: Seen.Cover): string
	return string.format(
		"nearest %s at %.2f studs with %.1f%% of the screen, largest %s with %.1f%%, all together %.1f%%, in the middle third %d rays (%s)",
		cover.nearPart,
		cover.near,
		cover.nearShare * 100,
		cover.mostPart,
		cover.most * 100,
		cover.covered * 100,
		cover.middle,
		cover.middlePart
	)
end

-- A real wall run, on each side, as a watcher sees it. Every line needs the run to have happened on the
-- server. How much of it the watcher's screen drew is a line of its own, by time, as a slow one draws few frames.
local function wallRun(watcher: Player, target: Player)
	for side, sideName in { [1] = "right", [-1] = "left" } do
		local wall, loaded = readyRun(watcher, target, side)
		WallBot.record(target)
		local finished = startRun(target)
		local seen: Seen.WallRun = question(watcher, "watchWallRun", target.UserId)
		local driven = finished()

		local steps, right = 0, 0
		for _, entry in WallBot.take(target) do
			if entry.running then
				steps += 1
				right += if entry.side == side then 1 else 0
			end
		end
		local lean = if driven then driven.roll else 0
		local ran = steps > 30 and right == steps
		-- A screen that drew all the while and never showed a run is a fault, and is judged.
		local enough = seen.gap <= LONGEST_GAP and seen.drawn >= FEWEST
		local drawn = seen.frames > 0
		local name = `wall run, wall on the {sideName}`
		check(
			`{name}: they really ran, and their own view leaned`,
			ran and lean >= GameConfig.View.WallTilt - 1,
			string.format(
				"%d server steps, %d of them on that side, their own view rolled %.2f degrees, wall loaded %s",
				steps,
				right,
				lean,
				tostring(loaded)
			)
		)
		judge(
			`{name}: the watcher's screen shows it from start to end`,
			ran,
			enough,
			drawn and seen.seconds >= steps / 60 * 0.8,
			seen.drawn,
			string.format(
				"%d frames over %.2f s of %.2f, at most %.2f s apart",
				seen.frames,
				seen.seconds,
				steps / 60,
				seen.gap
			)
		)
		judge(
			`{name}: the watcher's view stays level`,
			ran,
			enough,
			drawn and seen.tilt < 0.5,
			seen.drawn,
			string.format("tilt %.2f degrees, theirs %.2f", seen.tilt, lean)
		)
		judge(
			`{name}: no part of them blocks the view`,
			ran,
			enough,
			drawn and seen.cover.middle == 0 and seen.cover.near >= 0.5 and seen.heads == 0,
			seen.drawn,
			`{describe(seen.cover)}, {seen.heads} head or hat parts`
		)
		judge(
			`{name}: the view follows them through it`,
			ran,
			enough,
			drawn and seen.away < 2 and seen.travelled > 15 and seen.inside == 0,
			seen.drawn,
			string.format(
				"up to %.2f studs from the eyes, moved %.1f as they moved %.1f, %d frames in a wall",
				seen.away,
				seen.followed,
				seen.travelled,
				seen.inside
			)
		)
		if driven then
			say(`INFO {name}: on the runner's own screen, {describe(driven.cover)}`)
		end
		task.wait(1.5)
		local arms: Seen.Arms = question(watcher, "arms", target.UserId)
		check(
			`{name}: both arms are back after it`,
			ran and not arms.running and arms.Left and arms.Right,
			`running {arms.running}, left {arms.Left}, right {arms.Right}`
		)
		throughEyes(`{name}: the view is right again after it`, watcher, target, 1, ran)
		local still: Seen.Sample = question(watcher, "sample", { target.UserId, 1 })
		judge(
			`{name}: and faces the way they do`,
			ran,
			enoughFrames(still.frames, 1),
			still.off < 3,
			still.frames,
			string.format("%.1f degrees off", still.off)
		)
		wall:Destroy()
	end
end

-- The watcher turns to someone else in the middle of a wall run: the arm that was left out is back at once.
local function leaveMidRun(watcher: Player, target: Player, spare: Player)
	local wall = readyRun(watcher, target, 1)
	local finished = startRun(target)
	waitFor(12, function()
		return isWallRunning(target)
	end)
	task.wait(0.3)
	local before: Seen.Arms = question(watcher, "arms", target.UserId)
	question(watcher, "ask", { { RoundState.getId(), spare.UserId } })
	local shown: boolean = question(watcher, "watches", spare.UserId)
	local after: Seen.Arms = question(watcher, "arms", target.UserId)
	local head: number = question(watcher, "head", target.UserId)
	check(
		"wall run left in the middle: the whole body is back",
		before.running and not before.Right and shown and after.running and after.Left and after.Right and head >= 2,
		string.format(
			"before: running %s, right arm drawn %s. After: running %s, arms %s and %s, %d head and hat parts",
			tostring(before.running),
			tostring(before.Right),
			tostring(after.running),
			tostring(after.Left),
			tostring(after.Right),
			head
		)
	)
	finished()
	wall:Destroy()
end

-- The Chaser really grabs the watched Student in the middle of a wall run, kept behind them as they go.
local function grabMidRun(chaser: Player, watcher: Player, target: Player)
	local wall = readyRun(watcher, target, 1)
	stand(chaser, LANE_X - 8, LANE_FROM)
	question(chaser, "face", 0)
	local finished = startRun(target)
	waitFor(12, function()
		return isWallRunning(target)
	end)
	task.spawn(question, chaser, "press", { "ChaserContext", "Grab" })
	local ran = false
	local grabbed = waitFor(1.5, function()
		if PlayerState.getStatus(target) == "Grabbed" then
			return true
		end
		ran = isWallRunning(target)
		local character = chaser.Character :: Model
		character:PivotTo(CFrame.new(rootOf(target).Position + Vector3.new(0, 0, 4)))
		rootOf(chaser).AssemblyLinearVelocity = rootOf(target).AssemblyLinearVelocity
		return false
	end)
	target:SetAttribute("TestWalk", nil)
	check(
		"the watched Student is grabbed in a wall run",
		grabbed and ran,
		`{PlayerState.getStatus(target)}, running {ran}`
	)
	if not grabbed then
		-- What follows needs a grab all the same.
		finished()
		grab(chaser, target)
	end
	task.wait(0.5)
	local arms: Seen.Arms = question(watcher, "arms", target.UserId)
	check(
		"grabbed in a wall run: both arms are back",
		grabbed and ran and not arms.running and arms.Left and arms.Right,
		`running {arms.running}, left {arms.Left}, right {arms.Right}`
	)
	throughEyes("the view stays with a Student grabbed in a wall run", watcher, target, 1, grabbed and ran)
	finished()
	wall:Destroy()
end

-- delay is how the server's word was kept back meanwhile. A screen that waits for it shows the school in
-- between, so without the delay the second line could pass by luck.
local function handedOver(
	name: string,
	moved: boolean,
	took: number,
	seen: Seen.Handover?,
	delay: Delay,
	seconds: number
)
	local kept = delay.passed or 0
	local frames = if seen then seen.first + seen.second + seen.other else 0
	check(
		name,
		moved and took < 1 and seen ~= nil and seen.took >= 0 and seen.took < 1,
		string.format("%.2f s, %.2f s on their screen", took, if seen then seen.took else -1)
	)
	-- At least two frames before the server's word.
	judge(
		`{name}: straight from one to the other`,
		seen ~= nil and kept >= WORD_DELAY,
		frames >= 2 / WORD_DELAY * seconds,
		seen ~= nil and seen.first > 0 and seen.early > 0 and seen.other == 0 and seen.stayed == 0,
		frames,
		if seen
			then string.format(
				"%d frames with the first, %d with the second, %d of them before the server's word, kept back %.2f s, %d elsewhere, %d in the first one's place in their throw",
				seen.first,
				seen.second,
				seen.early,
				kept,
				seen.other,
				seen.stayed
			)
			else "no answer"
	)
end

-- With another Student still in, the view moves on to them as the throw starts.
local function throwOneOfTwo(chaser: Player, watcher: Player, target: Player, spare: Player)
	local seen: Seen.Handover? = nil
	local delay: Delay = { seconds = WORD_DELAY }
	delays[watcher] = delay
	task.spawn(function()
		seen = question(watcher, "handover", { target.UserId, spare.UserId, 7 })
	end)
	local threw = throw(chaser, target)
	local at = os.clock()
	local moved: boolean = question(watcher, "watches", spare.UserId)
	local took = os.clock() - at
	waitFor(8, function()
		return seen ~= nil
	end)
	handedOver("AC1 moves on when they are caught with another still in", threw and moved, took, seen, delay, 7)
	delays[watcher] = nil
	throughEyes("AC2 through the next one's eyes", watcher, spare, 1)
end

-- What the watcher sees, and whether it is a room camera.
local function inRoomCamera(watcher: Player, target: Player): (boolean, string, number)
	local view: Seen.View = question(watcher, "view")
	local seen: Seen.Sample = question(watcher, "sample", { target.UserId, 1 })
	local label = string.find(view.room, "Their eyes") ~= nil
	return label and seen.away > 5,
		string.format("button %s, %.1f studs from their eyes", view.room, seen.away),
		seen.frames
end

-- A lost item in the watched Student's hand, joined to it as LostItemService does. The real ones are off
-- here, so that the tasks can be counted. This one stands in a dummy task, whose clue makes LostItemView
-- write its label and show it again on every frame, as it does with a real one.
local function carrying(watcher: Player, target: Player)
	stand(target, -30, 39)
	local folder: Folder = Dummy.made[2].task.folder
	local kind = LostItem.kinds[1]
	local model = LostItem.build(kind)
	model:SetAttribute("Kind", kind)
	local body = model.PrimaryPart :: BasePart
	local hand = (target.Character :: Model):FindFirstChild("RightHand") :: BasePart
	local inHand = CFrame.new(0, -0.6, -0.1)
	model:PivotTo(hand.CFrame * inHand)
	local weld = Instance.new("Weld")
	weld.Part0, weld.Part1, weld.C0 = hand, body, inHand
	weld.Parent = body
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
		end
	end
	model.Parent = folder
	folder:SetAttribute("Carrier", target.UserId)
	task.wait(1)

	local function describeItem(seen: Seen.Item): string
		return `{seen.shown} of {seen.parts} parts, label {seen.label}`
	end
	local through: Seen.Item = question(watcher, "item", target.UserId)
	question(watcher, "reducedMotion", true)
	local fromRoom: Seen.Item = question(watcher, "item", target.UserId)
	question(watcher, "reducedMotion", false)
	local again: Seen.Item = question(watcher, "item", target.UserId)
	local frames = math.min(through.frames, fromRoom.frames, again.frames)
	judge(
		"what they carry is left out through their eyes, and shows from a room camera",
		true,
		enoughFrames(frames, 1),
		through.parts > 0
			and through.shown == 0
			and not through.label
			and fromRoom.shown == fromRoom.parts
			and fromRoom.parts > 0
			and fromRoom.label
			and again.parts > 0
			and again.shown == 0
			and not again.label,
		frames,
		`eyes: {describeItem(through)}. Room: {describeItem(fromRoom)}. Eyes again: {describeItem(again)}`
	)
	local theirs: Seen.Item = question(target, "item", target.UserId)
	check(
		"a watcher gets no prompts, and the watched Student does",
		theirs.prompts and not through.prompts,
		`theirs {theirs.prompts}, the watcher's {through.prompts}`
	)
	local fewest = math.min(theirs.frames, through.frames, fromRoom.frames)
	judge(
		"the picture of an item in the hand is only on the carrier's own screen",
		true,
		enoughFrames(fewest, 1),
		theirs.held and not through.held and not fromRoom.held,
		fewest,
		`theirs {theirs.held}, the watcher's {through.held} and {fromRoom.held}`
	)
	folder:SetAttribute("Carrier", nil)
	model:Destroy()
end

-- What the server says to a hold and to a trigger of one task, as if the engine had sent both. The trigger
-- needs no hold, so that a refused hold can't be why it is refused.
local function tryTask(player: Player, made: any): (boolean, boolean)
	local prompt = made.part:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
	local hold = prompt.HoldDuration
	local began: boolean = TaskService.tryHold(player, made.task.id, made.part)
	prompt.HoldDuration = 0
	local used: boolean = TaskService.tryInteract(player, made.task.id, made.part)
	prompt.HoldDuration = hold
	return began, used
end

-- A caught Student has no body, which alone would get them refused. So the watcher is given one beside the
-- task, taken away before anything else runs: only being caught is left to refuse them for. The watched
-- Student then does the same from the same place.
local function refusedTasks(watcher: Player, target: Player)
	local made = Dummy.made[1]
	local character = target.Character :: Model
	local home = character:GetPivot()
	for _, step in { { "a pick-up", "Progress" }, { "a delivery", "Complete" } } do
		Dummy.result = step[2]
		local calls = Dummy.calls.interact

		local body = Instance.new("Model")
		local root = Instance.new("Part")
		root.Name = "HumanoidRootPart"
		root.Anchored = true
		root.CanCollide = false
		root.CFrame = CFrame.new(made.part.Position + Vector3.new(0, 0, 3))
		root.Parent = body
		body.Parent = Workspace
		local before = watcher.Character
		watcher.Character = body
		local began, used = tryTask(watcher, made)
		watcher.Character = before
		body:Destroy()
		local reached = Dummy.calls.interact - calls

		character:PivotTo(root.CFrame)
		local theyBegan, theyUsed = tryTask(target, made)
		character:PivotTo(home)
		check(
			`the server refuses {step[1]} from a caught Student`,
			not began and not used and reached == 0 and theyBegan and theyUsed,
			`hold {began}, trigger {used}, handled {reached} times. Someone still in: hold {theyBegan}, trigger {theyUsed}`
		)
		task.wait(0.5)
	end
	Dummy.result = "Complete"
end

-- The setting for less motion, turned on and off while watching. Only until V is pressed.
local function reducedMotion(watcher: Player, target: Player)
	stand(target, -30, 39)
	question(watcher, "reducedMotion", true)
	local on, seenOn, framesOn = inRoomCamera(watcher, target)
	question(watcher, "reducedMotion", false)
	local off, seenOff, framesOff = inRoomCamera(watcher, target)
	local frames = math.min(framesOn, framesOff)
	judge(
		"reduced motion turned on while watching shows the room cameras, and off their eyes",
		true,
		enoughFrames(frames, 1),
		on and not off and question(watcher, "watches", target.UserId),
		frames,
		`on: {seenOn}. Off: {seenOff}`
	)
end

local function roomCamera(watcher: Player, target: Player)
	stand(target, -30, 39)
	local on: number = question(watcher, "press", { "SpectateContext", "RoomCamera" })
	task.wait(0.5)
	local view: Seen.View = question(watcher, "view")
	local label = view.room
	local seen: Seen.Sample = question(watcher, "sample", { target.UserId, 1 })
	judge(
		"AC4 the room camera is still, with a whole body in it",
		on == 1 and watching(watcher) == target.UserId,
		enoughFrames(seen.frames, 1),
		string.find(label, "Their eyes") ~= nil
			and seen.moved < 0.01
			and seen.turned < 0.1
			and seen.away > 5
			and seen.shown >= 2,
		seen.frames,
		string.format(
			"pressed %d times, button %s, moved %.3f, turned %.2f, %.1f studs away, head shown %d",
			on,
			label,
			seen.moved,
			seen.turned,
			seen.away,
			seen.shown
		)
	)
	-- Along the main building's north hall, out of sight of any one camera.
	stand(target, HALL_FROM, HALL_Z)
	question(target, "face", EAST)
	task.wait(GameConfig.Spectate.RoomCameraStay + 0.5)
	local from = rootOf(target).Position
	target:SetAttribute("TestWalk", Vector3.new(1, 0, 0))
	local walk: Seen.RoomWalk = question(watcher, "roomWalk", { target.UserId, 5.5 })
	target:SetAttribute("TestWalk", nil)
	local walked = (rootOf(target).Position - from).Magnitude
	judge(
		"AC4 the room camera only cuts as they walk, and never moves",
		walked > 50,
		enoughFrames(walk.frames, 5.5),
		walk.cuts >= 1
			and walk.moved < 0.01
			and walk.turned < 0.1
			and walk.gap >= GameConfig.Spectate.RoomCameraStay - 0.1
			and walk.lost <= GameConfig.Spectate.RoomCameraStay + 0.5,
		walk.frames,
		string.format(
			"walked %.1f, %d cuts at least %.1f s apart, between them moved %.3f and turned %.2f, out of view for %.1f s at most",
			walked,
			walk.cuts,
			walk.gap,
			walk.moved,
			walk.turned,
			walk.lost
		)
	)
	local off: number = question(watcher, "press", { "SpectateContext", "RoomCamera" })
	check(
		"and back through their eyes",
		question(watcher, "watches", target.UserId) and off == 1,
		`pressed {off} times`
	)
	question(watcher, "reducedMotion", true)
	local forced, seenForced, framesForced = inRoomCamera(watcher, target)
	question(watcher, "reducedMotion", nil)
	judge(
		"a view chosen with V stays, whatever the setting",
		true,
		enoughFrames(framesForced, 1),
		not forced,
		framesForced,
		seenForced
	)
end

-- Real keys can't be pressed from a script. This checks which are set, and that typing keeps them off.
local function keys(watcher: Player)
	local found = question(watcher, "keys")
	check(
		"each action has its keys and its button",
		found.Previous == "DPadLeft Left button"
			and found.RoomCamera == "DPadUp V button"
			and found.Next == "DPadRight Right button",
		`Previous: {found.Previous}. RoomCamera: {found.RoomCamera}. Next: {found.Next}`
	)
	local before = watching(watcher)
	local typed: Seen.Typing = question(watcher, "typing")
	check(
		"a press while typing does nothing",
		typed.focused and typed.elsewhere and typed.pressed == 1 and watching(watcher) == before,
		`text box focused {typed.focused}, pressed {typed.pressed} times, {before} to {watching(watcher)}`
	)
end

-- With little of the school loaded round each player: from watching someone near to someone far off, in a
-- part this client has never loaded.
local function streamed(watcher: Player, target: Player, spare: Player, reach: number)
	show(watcher, spare)
	task.wait(1)
	local at = rootOf(target).Position
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("Map") :: Instance }
	params.MaxParts = 0
	local here = #Workspace:GetPartBoundsInRadius(at, STREAM_NEAR, params)
	local seen: Seen.Cold = question(watcher, "cold", {
		userId = target.UserId,
		roundId = RoundState.getId(),
		at = at,
		radius = STREAM_NEAR,
		seconds = 3,
		expected = here,
	})
	local far = (at - rootOf(spare).Position).Magnitude
	check(
		"the far end wasn't loaded before",
		here > 0 and seen.before <= here * 0.1 and far > reach + STREAM_NEAR,
		`{seen.before} of {here} parts, {math.floor(far)} studs away, {reach} loaded round a player`
	)
	check(
		"AC3 from a cold start, nothing missing near them after 3 s",
		here > 0 and seen.before < here and seen.after == here and seen.body,
		string.format(
			"%d of %d parts, all of them after %.2f s, body %s",
			seen.after,
			here,
			seen.loadedIn,
			tostring(seen.body)
		)
	)
	check(
		"AC3 the game isn't paused after 3 s",
		not seen.pausedNow,
		string.format("paused for %.2f s of them", seen.paused)
	)
	throughEyes("AC2 through their eyes from a cold start", watcher, target, 1)
end

local function run()
	pure(check)
	if not waitFor(180, function()
		return #readyPlayers >= wanted
	end) then
		error(`Timed out waiting for {wanted} clients, {#readyPlayers} ready`)
	end
	for _, player in readyPlayers do
		local quick = 0
		if
			not waitFor(180, function()
				local asked = os.clock()
				question(player, "frames")
				quick = if os.clock() - asked < 1 then quick + 1 else 0
				return quick >= 3
			end)
		then
			error(`{player.Name} never kept up`)
		end
	end
	local chaser, watcher, target, spare = readyPlayers[1], readyPlayers[2], readyPlayers[3], readyPlayers[4]
	local reach = Workspace:GetAttribute("SpectateStreamRadius") :: any
	if reach and spare and target.UserId < spare.UserId then
		-- The lowest id is watched first. That has to be the near one, or the far end would load early.
		target, spare = spare, target
	end
	local roles: { [Player]: string } = {}
	for index, player in readyPlayers do
		roles[player] = if index == 1 then "Chaser" else "Student"
	end

	for _, player in readyPlayers do
		for _, name in { "StudentContext", "ChaserContext", "HoldContext" } do
			for _, action in (player:WaitForChild(name, 10) :: Instance):GetChildren() do
				local binding = Instance.new("InputBinding")
				binding.Name = "Test"
				binding.Type = Enum.InputBindingType.Scriptable
				binding.Parent = action
			end
		end
	end

	begin(roles)
	giveHats(target)
	if spare then
		giveHats(spare)
		stand(spare, -45, 45)
	end
	if reach then
		stand(target, FAR.X, FAR.Z)
	else
		stand(target, -45, 39)
	end
	question(watcher, "ask", { { RoundState.getId(), target.UserId } })
	task.wait(0.5)
	check("someone still in can't watch", watching(watcher) == nil, tostring(watching(watcher)))

	check("the watcher is caught", grab(chaser, watcher) and throw(chaser, watcher), PlayerState.getStatus(watcher))
	waitFor(4, function()
		return PlayerState.getStatus(watcher) == "Spectating"
	end)
	local chosen = waitFor(1, function()
		return watching(watcher) ~= nil
	end)
	check("someone to watch is picked at once", chosen, tostring(watching(watcher)))
	-- Their own throw is shown to its end first.
	task.wait(3)
	if reach then
		if spare then
			streamed(watcher, target, spare, reach)
		else
			say("SKIPPED everything on streaming: needs 4 players")
		end
		return
	end
	local view: Seen.View = question(watcher, "view")
	local tasks = (ReplicatedStorage:WaitForChild("RoundState"):GetAttribute("TasksTotal") or 0) :: any
	local first = if watching(watcher) == target.UserId then target else (spare or target)
	check(
		"the name, the timer, the tasks and the buttons show",
		view.panel
			and view.buttons
			and string.find(view.name, first.DisplayName, 1, true) ~= nil
			and string.find(view.timer, ":") ~= nil
			and tasks > 0
			and string.find(view.tasks, tostring(tasks), 1, true) ~= nil,
		`"{view.name}", timer "{view.timer}", tasks "{view.tasks}" of {tasks}, mouse {view.mouse}`
	)
	throughEyes("AC2 no head or hat in the view", watcher, first, 1)
	refusals(watcher, target, chaser, spare)

	if spare then
		choosing(watcher, target, spare)
	else
		say("SKIPPED next, previous and the request limit: needs 4 players")
	end
	show(watcher, target)
	farEnd(watcher, target)
	moving(watcher, target)
	lowGap(watcher, target)
	falling(watcher, target)
	wallRun(watcher, target)
	if spare then
		leaveMidRun(watcher, target, spare)
		show(watcher, target)
	end
	refusedTasks(watcher, target)
	carrying(watcher, target)
	reducedMotion(watcher, target)
	roomCamera(watcher, target)
	keys(watcher)
	say(`INFO what the Chaser's client can read of the watcher: {question(chaser, "reads", watcher.UserId)}`)

	-- The last Student in.
	local last = target
	if spare then
		grabMidRun(chaser, watcher, target)
		throwOneOfTwo(chaser, watcher, target, spare)
		last = spare
	else
		say("SKIPPED grabs in a wall run, and AC1 caught with another still in: needs 4 players")
	end

	check("the watched Student is grabbed", grab(chaser, last), PlayerState.getStatus(last))
	task.wait(0.5)
	throughEyes("the view stays with a grabbed Student", watcher, last, 1)
	question(watcher, "ask", { { RoundState.getId(), last.UserId } })
	local threw = throw(chaser, last)
	local at = os.clock()
	local moved: boolean = question(watcher, "watches", false)
	local took = os.clock() - at
	view = question(watcher, "view")
	local away = view.position - rootOf(chaser).Position
	check(
		"AC1 leaves them as the throw starts",
		threw and moved and took < 1 and away.Magnitude > 10,
		string.format("%.2f s, then %.0f studs from her", took, away.Magnitude)
	)
	waitState("Results")
	task.wait(0.5)
	view = question(watcher, "view")
	check("no Student left: the results show", view.result ~= "" and not view.buttons, `"{view.result}"`)

	-- The watcher is the next Chaser, and the old Chaser a Student.
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")
	task.wait(3)
	local back = { watcher, target }
	if spare then
		table.insert(back, spare)
	end
	for _, player in back do
		view = question(player, "view")
		local who = if player == watcher
			then "the watcher"
			elseif player == last then "the last one caught"
			else "another"
		check(
			`back in the lobby as {who}`,
			view.type == "Custom" and view.mine and not view.panel and player.ReplicationFocus == nil,
			`camera {view.type} on {view.subject}, body {view.humanoid}, panel {view.panel}, focus {player.ReplicationFocus}`
		)
	end
	local nextRoles: { [Player]: string } = { [watcher] = "Chaser", [chaser] = "Student", [target] = "Student" }
	if spare then
		nextRoles[spare] = "Student"
	end
	begin(nextRoles)
	for _, player in back do
		view = question(player, "view")
		local from = rootOf(player).Position
		player:SetAttribute("TestWalk", rootOf(player).CFrame.LookVector)
		task.wait(1)
		player:SetAttribute("TestWalk", nil)
		local walked = (rootOf(player).Position - from).Magnitude
		check(
			`AC5 next round as the {PlayerState.getRole(player)}`,
			view.type == "Custom"
				and view.mine
				and view.acts
				and not view.panel
				and watching(player) == nil
				and player.ReplicationFocus == nil
				and walked > 2,
			string.format(
				"camera %s, own %s, mouse %s, walked %.1f",
				view.type,
				tostring(view.mine),
				view.mouse,
				walked
			)
		)
	end
	check("AC5 the new Chaser can grab", grab(watcher, target), PlayerState.getStatus(target))
	if spare then
		-- Now that one watches, with two still in.
		check("AC5 and throw", throw(watcher, target), PlayerState.getStatus(target))
		waitFor(4, function()
			return PlayerState.getStatus(target) == "Spectating"
		end)
		-- Their own throw is shown to its end first.
		task.wait(3.5)
		show(target, spare)
		local seen: Seen.Handover? = nil
		local delay: Delay = { seconds = WORD_DELAY }
		delays[target] = delay
		task.spawn(function()
			seen = question(target, "handover", { spare.UserId, chaser.UserId, 3 })
		end)
		task.wait(0.5)
		local leftAt = os.clock()
		spare:Destroy()
		local followed: boolean = question(target, "watches", chaser.UserId)
		local lasted = os.clock() - leftAt
		waitFor(4, function()
			return seen ~= nil
		end)
		handedOver("AC1 moves on when they leave", followed, lasted, seen, delay, 3)
		delays[target] = nil

		stand(chaser, -45, 39)
		task.wait(1)
		local gone: Seen.Unloaded = question(target, "unload", chaser.UserId)
		judge(
			"a body that isn't loaded: the view waits 0.3 s, then shows the school",
			true,
			enoughFrames(gone.frames, 1),
			gone.left >= 0.3 and gone.kept <= 0.4 and gone.school < 0.5,
			gone.frames,
			string.format(
				"still there at %.2f s, gone at %.2f s, then %.2f studs from the school camera",
				gone.kept,
				gone.left,
				gone.school
			)
		)
		check(
			"and goes back to them once it is",
			question(target, "watches", chaser.UserId),
			`watching {watching(target)}, wanted {chaser.UserId}`
		)
	else
		say("SKIPPED AC1 the watched Student leaves: needs 4 players")
	end
	check("no key press the server doesn't know", unknownActions == 0, `{unknownActions} errors`)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE {passed} passed, {failed} failed, {unjudged} of them only for too few frames`)
