-- Test only, built by sighting.project.json and never published. Prints PASS, FAIL or SKIPPED lines
-- for the minimap's sightings, between three real clients on the school map. Each client reports
-- what it drew and what it was sent, so this one output holds every result. It takes about 3 minutes.
-- AC1 needs the delay: set the inbound and outbound minimum delay in Studio's NetworkSettings to
-- 75 ms each, run it again, and set them back to 0 afterwards.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local SightingBot = require(ReplicatedStorage:WaitForChild("SightingBot") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local VisionService = require(Services:WaitForChild("VisionService") :: ModuleScript) :: any
local PureTests = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local TRIALS = 10
local DELAYED = 0.14 -- s, the round trip that shows the delay is set
local LIMIT = 0.5 -- s, AC1's
local WALK = 50 -- studs, AC2's

-- Yaws that face along the map's axes.
local NORTH, EAST, WEST = 0, -math.pi / 2, math.pi / 2

-- Places, as x and z.
local SPOTTER = Vector2.new(-30, 40) -- the south hall
local AWAY = Vector2.new(-18, -38) -- the north hall, facing away from what happens
local IN_VIEW = Vector2.new(-10, 40) -- 20 studs east of the spotter
local ELSEWHERE = Vector2.new(-4, 43)
local HIDDEN = Vector2.new(-18, 27) -- classroom B, with a clear lane north from there

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[SightingTest] {text}`)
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

SightingBot.start()

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "SightingTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "SightingTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

-- Holds Preparing while the test places everyone. RoundService cuts it off after Spawn.LoadTimeout.
local holdPreparing = false
RoundService.register("SightingTestHold", function()
	while holdPreparing do
		RunService.Heartbeat:Wait()
	end
end, function() end, true)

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

local function flat(position: Vector3): Vector2
	return Vector2.new(position.X, position.Z)
end

local function degreesApart(a: number, b: number): number
	return math.deg(math.abs(math.atan2(math.sin(a - b), math.cos(a - b))))
end

-- Starts a round and leaves it Playing. The roles stay as the test set them.
local function begin(during: () -> ())
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	-- From Preparing on, at normal speed.
	holdPreparing = true
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	-- A new body is loaded and placed some time into Preparing.
	waitFor(8, function()
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if not character or character:GetAttribute("SpawnRound") ~= RoundState.getId() then
				return false
			end
		end
		return true
	end)
	during()
	holdPreparing = false
	waitState("Playing")
	task.wait(1)
end

local function finish()
	Workspace:SetAttribute("RoundSpeed", 60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

-- Moves a player at once, on the server.
local function move(player: Player, place: Vector2)
	local height = humanoidOf(player).HipHeight + rootOf(player).Size.Y / 2 + 0.1
	local position = Vector3.new(place.X, height, place.Y);
	(player.Character :: Model):PivotTo(CFrame.new(position) * rootOf(player).CFrame.Rotation)
end

-- Stands a player on the floor and waits until their own client agrees.
local function stand(player: Player, place: Vector2)
	rootOf(player).Anchored = RoundState.getState() == "Preparing"
	move(player, place)
	local settled = waitFor(30, function()
		local seen = question(player, "where")
		return seen ~= nil and (flat(seen) - flat(rootOf(player).Position)).Magnitude < 0.5
	end)
	if not settled then
		check(`{player.Name} settles`, false, "the client never agreed where it is")
	end
end

local function face(player: Player, yaw: number, pitch: number?)
	-- A new body keeps the way it was placed until the view is turned there, so place it this way too.
	(player.Character :: Model):SetAttribute("SpawnLook", Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)))
	question(player, "face", { yaw = yaw, pitch = math.rad(pitch or 0) })
	local function off(): number
		return degreesApart(Authority.yawOf(rootOf(player).CFrame), yaw)
	end
	if not waitFor(8, function()
		return off() < 0.5
	end) then
		check(`{player.Name} turns`, false, `{off()} degrees short`)
	end
end

-- Long enough for SpotTime and the message to arrive.
local function look()
	task.wait(1)
end

local function state(player: Player): any
	return question(player, "state")
end

-- Waits until every one of these clients draws this kind of mark, nil being none.
local function allShow(students: { Player }, kind: string?, seconds: number?): boolean
	return waitFor(seconds or 3, function()
		for _, student in students do
			if state(student).shown.kind ~= kind then
				return false
			end
		end
		return true
	end)
end

local function kinds(students: { Player }): string
	local result = {}
	for _, student in students do
		table.insert(result, `{student.Name} {tostring(state(student).shown.kind)}`)
	end
	return table.concat(result, ", ")
end

local function counts(players: { Player }): { [Player]: number }
	local result = {}
	for _, player in players do
		result[player] = question(player, "count")
	end
	return result
end

local function logSince(player: Player, from: number): { any }
	return question(player, "log", from)
end

local function sightings(entries: { any }): { any }
	local result = {}
	for _, entry in entries do
		if entry.name == "Sighting" then
			table.insert(result, entry)
		end
	end
	return result
end

-- The kinds of the Sighting messages among these, as one string.
local function sent(entries: { any }): string
	local result = {}
	for _, entry in sightings(entries) do
		table.insert(result, tostring(entry.args[2]))
	end
	return table.concat(result, " ")
end

local function holdsPlace(value: any): boolean
	local kind = typeof(value)
	if kind == "Vector3" or kind == "CFrame" or kind == "Vector2" or kind == "Vector3int16" or kind == "UDim2" then
		return true
	end
	if type(value) == "table" then
		for key, inner in value do
			if holdsPlace(key) or holdsPlace(inner) then
				return true
			end
		end
	end
	return false
end

-- Whether a Sighting message is one of the three shapes. Only "Seen" may say where she is.
local function wellFormed(entry: any): boolean
	local args = entry.args
	if type(args[1]) ~= "number" or holdsPlace(args) then
		return false
	end
	if args[2] == "Seen" then
		return entry.count == 4 and type(args[3]) == "number" and type(args[4]) == "number"
	elseif args[2] == "Hidden" then
		-- A time and not a coordinate: the server clock when it was sent.
		return entry.count == 3 and type(args[3]) == "number" and math.abs(args[3] - entry.at) < 5
	end
	return args[2] == "Clear" and entry.count == 2
end

local function near(a: Vector2?, b: Vector2?, within: number): boolean
	return a ~= nil and b ~= nil and (a - b).Magnitude <= within
end

-- Whether nothing on the map is between a Student's eyes and the Chaser's head.
local function clearLine(chaser: Player, student: Player): boolean
	local root = rootOf(student)
	local floor = root.Position.Y - root.Size.Y / 2 - humanoidOf(student).HipHeight
	local eye = Vector3.new(root.Position.X, floor + GameConfig.View.StandEyeHeight, root.Position.Z)
	local head = (chaser.Character :: Model):FindFirstChild("Head") :: BasePart
	return VisionService.isClear(eye, head.Position)
end

local function behind(chaser: Player, spotter: Player, other: Player)
	local students = { spotter, other }
	local from: { [Player]: number } = {}
	begin(function()
		face(spotter, EAST)
		face(other, NORTH)
		face(chaser, EAST)
		stand(spotter, IN_VIEW)
		stand(other, AWAY)
		stand(chaser, SPOTTER)
		from = counts(students)
		for _, student in students do
			local seen = state(student)
			check(
				`map in Preparing for {student.Name}`,
				RoundState.getState() == "Preparing" and seen.mapVisible and seen.shown.kind == nil,
				`visible {tostring(seen.mapVisible)}, mark {tostring(seen.shown.kind)}`
			)
		end
	end)
	task.wait(1)
	local offset = rootOf(chaser).Position - rootOf(spotter).Position
	local angle = math.deg(rootOf(spotter).CFrame.LookVector:Angle(offset))
	local setUp = RoundState.getState() == "Playing"
		and math.abs(offset.Magnitude - 20) < 0.5
		and angle > 170
		and clearLine(chaser, spotter)
	local quiet = true
	local shows = true
	for _, student in students do
		quiet = quiet and #sightings(logSince(student, from[student])) == 0
		local seen = state(student)
		shows = shows and seen.mapVisible and seen.shown.kind == nil and seen.icons == 0
	end
	check(
		"AC5 a Chaser 20 studs directly behind a lone Student is not marked",
		not not (setUp and quiet and shows),
		string.format(
			"%.2f studs, %.1f degrees off the view, nothing sent %s, no mark %s",
			offset.Magnitude,
			angle,
			tostring(quiet),
			tostring(shows)
		)
	)
	face(spotter, WEST)
	check("AC5 control, turned round to her", allShow(students, "Seen"), kinds(students))
end

local function timing(chaser: Player, spotter: Player, other: Player, delayed: boolean)
	local students = { spotter, other }
	stand(spotter, SPOTTER)
	face(spotter, EAST)
	stand(chaser, HIDDEN)
	local good, best, worst = 0, math.huge, 0
	for trial = 1, TRIALS do
		move(chaser, HIDDEN)
		local hidden = waitFor(3, function()
			for _, student in students do
				if state(student).icons > 0 then
					return false
				end
			end
			return true
		end)
		-- A different moment between two sends each time.
		task.wait(0.4 + trial * 0.2 / TRIALS)
		for _, student in students do
			hidden = question(student, "arm") == 0 and hidden
		end
		local at = Workspace:GetServerTimeNow()
		move(chaser, IN_VIEW)
		local slowest = 0
		for _, student in students do
			local appeared: number? = nil
			waitFor(3, function()
				appeared = question(student, "appeared")
				return appeared ~= nil
			end)
			local took = if appeared then appeared - at else math.huge
			slowest = math.max(slowest, took)
			best = math.min(best, took)
		end
		worst = math.max(worst, slowest)
		if hidden and slowest <= LIMIT then
			good += 1
		else
			say(string.format("trial %d: hidden first %s, slowest Student %.3f s", trial, tostring(hidden), slowest))
		end
	end
	local detail = string.format("%d of %d trials, best %.3f s, worst %.3f s", good, TRIALS, best, worst)
	if delayed then
		check("AC1 one sighting shows her icon to every Student within 0.5 s at 150 ms", good == TRIALS, detail)
	else
		check("a sighting reaches every Student within 0.5 s, with no added delay", good == TRIALS, detail)
		skip("AC1 at 150 ms", "no delay: set 75 ms each way in NetworkSettings")
	end
end

local function hiding(chaser: Player, spotter: Player, other: Player)
	local students = { spotter, other }
	stand(chaser, IN_VIEW)
	local shownFirst = allShow(students, "Seen")
	stand(chaser, HIDDEN)
	local lost = allShow(students, "Hidden")
	task.wait(0.5)
	local from = counts(students)
	local before: { [Player]: any } = {}
	for _, student in students do
		before[student] = state(student)
	end

	local start = flat(rootOf(chaser).Position)
	chaser:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
	waitFor(20, function()
		return rootOf(chaser).Position.Z <= HIDDEN.Y - WALK - 0.6
	end)
	chaser:SetAttribute("TestWalk", nil)
	task.wait(1.5)
	local walked = (flat(rootOf(chaser).Position) - start).Magnitude
	local setUp = shownFirst and lost and walked >= WALK

	for _, student in students do
		local was, is = before[student], state(student)
		local still = was.shown.kind == "Hidden"
			and is.shown.kind == "Hidden"
			and was.shown.position == is.shown.position
			and was.questionAt ~= nil
			and was.questionAt == is.questionAt
			and is.questionText == "?"
			and is.icons == 0
		local older = was.shown.seconds ~= nil and is.shown.seconds ~= nil and is.shown.seconds > was.shown.seconds
		-- The ? is where she was last sent from.
		local there = near(is.shown.position, IN_VIEW, 1)
		check(
			`AC2 the ? has not moved for {student.Name}`,
			setUp and still and older and there,
			string.format(
				"she came into view %s and hid %s, walked %.1f studs, ? at %s then %s, %s s then %s s, %s",
				tostring(shownFirst),
				tostring(lost),
				walked,
				tostring(was.shown.position),
				tostring(is.shown.position),
				tostring(was.shown.seconds),
				tostring(is.shown.seconds),
				tostring(is.secondsText)
			)
		)

		-- AC4: every message of every remote while she walked, and the one that hid her.
		local entries = logSince(student, from[student])
		local places = 0
		for _, entry in entries do
			if holdsPlace(entry.args) then
				places += 1
			end
		end
		local all = sightings(logSince(student, 0))
		local last = all[#all]
		check(
			`AC4 no position sent to {student.Name} while she is hidden`,
			setUp
				and #sightings(entries) == 0
				and places == 0
				and last ~= nil
				and last.args[2] == "Hidden"
				and wellFormed(last),
			string.format(
				"walked %.1f studs, %d messages, %d Sighting and %d with a position; before them %s",
				walked,
				#entries,
				#sightings(entries),
				places,
				if last then tostring(last.args[2]) else "nothing"
			)
		)
	end
end

local function again(chaser: Player, spotter: Player, other: Player)
	local students = { spotter, other }
	local setUp = allShow(students, "Hidden", 1)
	stand(chaser, ELSEWHERE)
	local back = allShow(students, "Seen")
	task.wait(0.4)
	for _, student in students do
		local seen = state(student)
		local where = flat(rootOf(chaser).Position)
		local wanted = question(student, "place", where)
		check(
			`AC3 a new sighting brings the live icon back for {student.Name}`,
			setUp
				and back
				and seen.icons == 1
				and seen.questionAt == nil
				and seen.secondsText == nil
				and near(seen.shown.position, where, 1)
				and near(seen.iconAt, wanted, 0.01),
			`{seen.icons} icon, ? {tostring(seen.questionAt)}, at {tostring(seen.shown.position)}, she is at {where}`
		)
	end
end

local function results(spotter: Player, other: Player)
	local students = { spotter, other }
	local marked = allShow(students, "Seen", 1)
	Workspace:SetAttribute("RoundSpeed", 1)
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(1)
	local cleared = RoundState.getState() == "Results"
	for _, student in students do
		local seen = state(student)
		cleared = cleared and seen.mapVisible and seen.shown.kind == nil and seen.icons == 0
	end
	check("the round's end clears the mark", marked and cleared == true, kinds(students))
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")
end

local function mapCorners(student: Player)
	local low = question(student, "place", Vector2.new(-72, -68))
	local high = question(student, "place", Vector2.new(276, 272))
	local north = question(student, "place", Vector2.new(0, -20))
	local south = question(student, "place", Vector2.new(0, 20))
	check(
		"the map spans the school with north up",
		near(low, Vector2.zero, 1e-4) and near(high, Vector2.one, 1e-4) and north.Y < south.Y,
		`{low} to {high}`
	)
end

local function edges(chaser: Player, spotter: Player, other: Player)
	local students = { spotter, other }
	local from: { [Player]: number } = {}
	begin(function()
		face(spotter, EAST)
		face(other, NORTH)
		stand(spotter, SPOTTER)
		stand(other, AWAY)
		stand(chaser, HIDDEN)
		from = counts(students)
	end)
	local clean = true
	for _, student in students do
		clean = clean and state(student).shown.kind == nil and #sightings(logSince(student, from[student])) == 0
	end
	check("a new round starts with no mark", clean == true, kinds(students))
	mapCorners(spotter)
	-- Sent by the test, as a late message from the round before would be.
	local remote = Remotes.get("Sighting") :: RemoteEvent
	remote:FireClient(spotter, RoundState.getId() - 1, "Seen", -10, 40)
	task.wait(0.5)
	local stale = state(spotter)
	check("a message from another round is not drawn", stale.shown.kind == nil and stale.icons == 0, kinds(students))

	-- In view for less than SpotTime. Tried again if a slow frame kept her there too long.
	local mark = counts(students)
	local long, lineWasClear = math.huge, false
	for _ = 1, 3 do
		mark = counts(students)
		local at = time()
		move(chaser, IN_VIEW)
		lineWasClear = clearLine(chaser, spotter)
		task.wait(0.05)
		move(chaser, HIDDEN)
		long = time() - at
		look()
		if long < GameConfig.Sighting.SpotTime - 0.03 then
			break
		end
	end
	check(
		"a sight under 0.2 s gives no mark",
		lineWasClear and long < GameConfig.Sighting.SpotTime and sent(logSince(spotter, mark[spotter])) == "",
		string.format("in view %.3f s, sent '%s'", long, sent(logSince(spotter, mark[spotter])))
	)

	stand(chaser, IN_VIEW)
	stand(other, Vector2.new(-50, 40))
	face(other, EAST)
	local both = allShow(students, "Seen")
	mark = counts(students)
	task.wait(2)
	local messages = #sightings(logSince(spotter, mark[spotter]))
	-- With the spotter turned away, only the other Student can be keeping the icon.
	face(spotter, WEST)
	task.wait(1)
	local otherSees = sent(logSince(spotter, mark[spotter]))
	face(spotter, EAST)
	local one = state(spotter)
	check(
		"two Students seeing her make one icon and one stream",
		both
			and not string.find(otherSees, "Hidden")
			and one.icons == 1
			and state(other).icons == 1
			and messages >= 8
			and messages <= 14,
		`{one.icons} icon, {messages} messages in 2 s`
	)
	face(other, NORTH)
	stand(other, AWAY)

	for _, case in { { EAST, -89, "Seen" }, { EAST, 89, "Seen" }, { WEST, -89, "Hidden" }, { WEST, 89, "Hidden" } } do
		local yaw, pitch, wanted = case[1] :: number, case[2] :: number, case[3] :: string
		face(spotter, yaw, pitch)
		look()
		local held = math.deg(Authority.viewPitch(spotter) or 0)
		check(
			`looking {if pitch < 0 then "down" else "up"}, {if wanted == "Seen" then "at her" else "away"}`,
			math.abs(held) > 70 and math.sign(held) == math.sign(pitch) and state(spotter).shown.kind == wanted,
			string.format("pitch %.0f degrees, mark %s", held, tostring(state(spotter).shown.kind))
		)
	end

	face(spotter, EAST)
	local live = allShow(students, "Seen")
	local arrow = state(spotter)
	local place = question(spotter, "place", flat(rootOf(spotter).Position))
	check(
		"own arrow at their place, turned the way they look",
		near(arrow.arrowAt, place, 0.01) and degreesApart(math.rad(arrow.arrowTurn or 0), math.rad(90)) < 3,
		`at {tostring(arrow.arrowAt)}, turned {tostring(arrow.arrowTurn)} degrees facing east`
	)

	for _, status in { "Grabbed", "Spectating" } do
		PlayerState.setStatus(spotter, status)
		local hidden = allShow(students, "Hidden")
		mark = counts(students)
		look()
		local seen = state(spotter)
		check(
			`a {status} Student keeps the map and adds no sighting`,
			live and hidden and seen.mapVisible and sent(logSince(spotter, mark[spotter])) == "",
			`map {tostring(seen.mapVisible)}, mark {tostring(seen.shown.kind)}`
		)
		if status == "Spectating" then
			check("a caught Student has no arrow", seen.arrowAt == nil, `arrow at {tostring(seen.arrowAt)}`)
		end
	end
	PlayerState.setStatus(spotter, "Alive")
	check("Alive again, they add one again", allShow(students, "Seen"), kinds(students))
	finish()
end

-- Everything sent since the start, to every client.
local function messages(chaser: Player, spotter: Player, other: Player)
	for _, student in { spotter, other } do
		local all = sightings(logSince(student, 0))
		local bad, hidden = 0, 0
		for _, entry in all do
			if not wellFormed(entry) then
				bad += 1
			end
			if entry.args[2] == "Hidden" then
				hidden += 1
			end
		end
		check(
			`AC4 every message to {student.Name} has its shape`,
			bad == 0 and hidden > 0,
			`{#all} messages, {hidden} of them Hidden, {bad} malformed`
		)
	end
	local seen = state(chaser)
	local count = #sightings(logSince(chaser, 0))
	check(
		"the Chaser has no map and is sent nothing",
		count == 0 and not seen.mapVisible,
		`{count} messages, map {tostring(seen.mapVisible)}`
	)
end

local function changes(chaser: Player, spotter: Player, other: Player)
	local students = { spotter, other }
	begin(function()
		face(spotter, EAST)
		face(other, NORTH)
		stand(spotter, SPOTTER)
		stand(other, AWAY)
		stand(chaser, HIDDEN)
	end)
	stand(chaser, IN_VIEW)
	local marked = allShow(students, "Seen")
	stand(chaser, HIDDEN)
	marked = allShow(students, "Hidden") and marked
	messages(chaser, spotter, other)

	local from = counts(students)
	PlayerState.setRole(chaser, "None")
	local gone = allShow(students, nil)
	check(
		"the Chaser changing clears the mark",
		marked and gone and sent(logSince(spotter, from[spotter])) == "Clear",
		`sent '{sent(logSince(spotter, from[spotter]))}', {kinds(students)}`
	)
	PlayerState.setRole(chaser, "Chaser")

	-- Last, because the player is gone afterwards.
	stand(chaser, IN_VIEW)
	local seen = allShow(students, "Seen")
	spotter:Destroy()
	local left = allShow({ other }, "Hidden")
	check("the only one who sees her leaving gives the ?", seen and left, kinds({ other }))
	finish()
end

local function run()
	PureTests(check)
	local function count(): number
		local total = 0
		for _ in readyPlayers do
			total += 1
		end
		return total
	end
	if not waitFor(180, function()
		return count() >= 3
	end) then
		skip("sightings between players", `needs a multiplayer test with 3 players, {count()} ready`)
		return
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
	-- The quickest of several round trips, so that a slow frame can't pass for the delay.
	local delayed = true
	for _, player in players do
		local trip, ping = math.huge, 0
		for _ = 1, 8 do
			local asked = os.clock()
			ping = question(player, "ping")
			trip = math.min(trip, os.clock() - asked)
		end
		say(string.format("%s round trip %.0f ms, ping %.0f ms", player.Name, trip * 1000, ping * 1000))
		delayed = delayed and trip >= DELAYED
	end

	local chaser, spotter, other = players[1], players[2], players[3]
	for index, player in players do
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
	end
	say(`Chaser {chaser.Name}, Students {spotter.Name} and {other.Name}`)

	behind(chaser, spotter, other)
	timing(chaser, spotter, other, delayed)
	hiding(chaser, spotter, other)
	again(chaser, spotter, other)
	results(spotter, other)
	edges(chaser, spotter, other)
	changes(chaser, spotter, other)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`{#Players:GetPlayers()} players left`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
