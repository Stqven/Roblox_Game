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
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local pure = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local EAST = -math.pi / 2
-- Low gap G3, in the north wall of classroom B: a clear lane along Z, with room to sprint and to stop.
local GAP_X, GAP_FROM, GAP_SLIDE, GAP_PAST = -8, 20, -15, -30
-- Bare ground west of the school, for a wall to run along: the run-up, the jump, and the wall. The same
-- distances as in the wall run's own test.
local LANE_X, LANE_FROM, LANE_JUMP, LANE_WALL, LANE_END = -110, 60, -6, -10, -70
local LANE_FACE = 1.6 -- studs from the runner's line to the wall
local FAR = Vector3.new(230, 0, 225) -- the far corner room of the school

local arguments = StudioTestService:GetTestArgs()
local wanted = if type(arguments) == "number" then arguments else 3
local passed, failed = 0, 0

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
	local shown = question(watcher, "watches", target.UserId)
	if not shown then
		check("set up: the right Student is watched", false, `{watching(watcher)}, not {target.UserId}`)
	end
end

-- set says whether what is being looked at really happened.
local function throughEyes(name: string, watcher: Player, target: Player, seconds: number, set: boolean?)
	local seen = question(watcher, "sample", { target.UserId, seconds })
	check(
		name,
		set ~= false
			and seen.frames > 5
			and seen.away < 2
			and seen.tilt < 0.5
			and seen.shown == 0
			and seen.near >= 0.5
			and seen.inside == 0,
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
end

local function refusals(watcher: Player, target: Player, chaser: Player)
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
end

local function choosing(watcher: Player, first: Player, second: Player)
	local other = if watching(watcher) == first.UserId then second else first
	local left = if other == first then second else first
	for _, way in { "Next", "Previous" } do
		local target = if way == "Next" then other else left
		local count = question(watcher, "press", { "SpectateContext", way })
		local shown = question(watcher, "watches", target.UserId)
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
	throughEyes("AC2 through their eyes at the far end", watcher, target, 0.5)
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
	local still = question(watcher, "sample", { target.UserId, 0.3 })
	check("AC4 faces the way they do", still.off < 3, string.format("%.1f degrees off", still.off))

	-- Both screens, with the Student looking level and then up.
	local levelHead = question(watcher, "looks", target.UserId).head
	question(target, "pitchTo", 50)
	local own, copied = question(target, "looks", target.UserId), question(watcher, "looks", target.UserId)
	question(target, "pitchTo", 0)
	check(
		"the view stays level when they look up",
		own.view > 45 and math.abs(copied.view) < 0.5,
		string.format("%.1f degrees on their screen, %.1f on the watcher's", own.view, copied.view)
	)
	say(
		string.format(
			"INFO up and down on the watcher's client: their head turned %.1f degrees there, and the engine gave %s",
			copied.head - levelHead,
			question(watcher, "pitch", target.UserId)
		)
	);

	((ReplicatedStorage :: any).RemoteEvents.Spotted :: RemoteEvent):FireClient(target, true)
	task.wait(0.4)
	local theirs, mine = question(target, "view").spotted, question(watcher, "view").spotted
	check("their red screen isn't copied", theirs > 0.5 and mine == 0, `theirs {theirs}, the watcher's {mine}`);
	((ReplicatedStorage :: any).RemoteEvents.Spotted :: RemoteEvent):FireClient(target, false)
end

-- A sprint through classroom B and a slide under the low gap into the hall.
local function lowGap(watcher: Player, target: Player)
	stand(target, GAP_X, GAP_FROM)
	question(target, "face", 0)
	task.wait(0.5)
	local result: any = nil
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
	throughEyes("AC2 through a sprint and a slide under a low gap", watcher, target, 3.5)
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
end

-- A real wall run, on each side, as a watcher sees it. Every line needs the run to have happened.
local function wallRun(watcher: Player, target: Player)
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

	for side, sideName in { [1] = "right", [-1] = "left" } do
		local wall = Instance.new("Part")
		wall.Name = `SpectateTestWall_{sideName}`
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

		local driven: any = nil
		WallBot.record(target)
		target:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
		task.spawn(function()
			driven = question(target, "runWall", LANE_JUMP)
			target:SetAttribute("TestWalk", nil)
		end)
		local seen = question(watcher, "watchWallRun", target.UserId)
		waitFor(14, function()
			return driven ~= nil
		end)
		target:SetAttribute("TestWalk", nil)
		target:SetAttribute("WallTestStamina", nil)

		local steps, right = 0, 0
		for _, entry in WallBot.take(target) do
			if entry.running then
				steps += 1
				right += if entry.side == side then 1 else 0
			end
		end
		local lean = if driven then driven.roll else 0
		local ran = steps > 30 and right == steps and seen.frames > 20
		local name = `wall run, wall on the {sideName}`
		check(
			`{name}: they really ran, and their own view leaned`,
			ran and lean >= GameConfig.View.WallTilt - 1,
			string.format(
				"%d server steps, %d of them on that side, %d frames for the watcher, their own view rolled %.2f degrees, wall loaded %s",
				steps,
				right,
				seen.frames,
				lean,
				tostring(loaded)
			)
		)
		check(
			`{name}: the watcher's view stays level`,
			ran and lean >= GameConfig.View.WallTilt - 1 and seen.tilt < 0.5,
			string.format("tilt %.2f degrees, theirs %.2f", seen.tilt, lean)
		)
		check(
			`{name}: no part of them blocks the view`,
			ran and seen.middle == 0 and seen.near >= 0.5 and seen.heads == 0,
			string.format(
				"nearest %s at %.2f studs with %.1f%% of the screen, largest %s with %.1f%%, all together %.1f%%, in the middle third %d rays (%s), %d head or hat parts",
				seen.nearPart,
				seen.near,
				seen.nearShare * 100,
				seen.mostPart,
				seen.most * 100,
				seen.covered * 100,
				seen.middle,
				seen.middlePart,
				seen.heads
			)
		)
		check(
			`{name}: the view follows them through it`,
			ran and seen.away < 2 and seen.travelled > 15 and seen.inside == 0,
			string.format(
				"up to %.2f studs from the eyes, moved %.1f as they moved %.1f, %d frames in a wall",
				seen.away,
				seen.followed,
				seen.travelled,
				seen.inside
			)
		)
		task.wait(1.5)
		throughEyes(`{name}: the view is right again after it`, watcher, target, 0.5, ran)
		local still = question(watcher, "sample", { target.UserId, 0.3 })
		check(
			`{name}: and faces the way they do`,
			ran and still.frames > 5 and still.off < 3,
			string.format("%.1f degrees off", still.off)
		)
		wall:Destroy()
	end
end

local function roomCamera(watcher: Player, target: Player)
	stand(target, -30, 39)
	local on = question(watcher, "press", { "SpectateContext", "RoomCamera" })
	task.wait(0.5)
	local label = question(watcher, "view").room
	local seen = question(watcher, "sample", { target.UserId, 1 })
	check(
		"AC4 the room camera is still, with a whole body in it",
		on == 1
			and watching(watcher) == target.UserId
			and string.find(label, "Their eyes") ~= nil
			and seen.moved < 0.01
			and seen.turned < 0.1
			and seen.away > 5
			and seen.shown >= 2,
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
	local off = question(watcher, "press", { "SpectateContext", "RoomCamera" })
	check(
		"and back through their eyes",
		question(watcher, "watches", target.UserId) and off == 1,
		`pressed {off} times`
	)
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
	stand(target, -45, 39)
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
	local view = question(watcher, "view")
	local first = if watching(watcher) == target.UserId then target else (spare or target)
	check(
		"the name, the timer and the buttons show",
		view.panel
			and view.buttons
			and string.find(view.name, first.DisplayName, 1, true) ~= nil
			and string.find(view.timer, ":") ~= nil,
		`"{view.name}", timer "{view.timer}", mouse {view.mouse}`
	)
	throughEyes("AC2 no head or hat in the view", watcher, first, 1)
	refusals(watcher, target, chaser)

	if spare then
		choosing(watcher, target, spare)
	else
		say("SKIPPED next, previous and the request limit: needs 4 players")
	end
	show(watcher, target)
	farEnd(watcher, target)
	moving(watcher, target)
	lowGap(watcher, target)
	wallRun(watcher, target)
	roomCamera(watcher, target)

	if spare then
		show(watcher, spare)
		local at = os.clock()
		spare:Destroy()
		local moved = question(watcher, "watches", target.UserId)
		local took = os.clock() - at
		check("AC1 moves on when they leave", moved and took < 1, string.format("%.2f s", took))
	else
		say("SKIPPED AC1 the watched Student leaves: needs 4 players")
	end

	check("the watched Student is grabbed", grab(chaser, target), PlayerState.getStatus(target))
	task.wait(0.5)
	throughEyes("the view stays with a grabbed Student", watcher, target, 0.5)
	question(watcher, "ask", { { RoundState.getId(), target.UserId } })
	local threw = throw(chaser, target)
	local at = os.clock()
	local moved = question(watcher, "watches", false)
	local took = os.clock() - at
	local away = question(watcher, "view").position - rootOf(chaser).Position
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
	for _, player in { watcher, target } do
		view = question(player, "view")
		check(
			`back in the lobby as {if player == watcher then "the watcher" else "the last one caught"}`,
			view.type == "Custom" and view.mine and not view.panel and player.ReplicationFocus == nil,
			`camera {view.type} on {view.subject}, body {view.humanoid}, panel {view.panel}, focus {player.ReplicationFocus}`
		)
	end
	begin({ [watcher] = "Chaser", [chaser] = "Student", [target] = "Student" })
	for _, player in { watcher, target } do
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
	check("no key press the server doesn't know", unknownActions == 0, `{unknownActions} errors`)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE {passed} passed, {failed} failed`)
