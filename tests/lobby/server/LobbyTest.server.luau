-- Test only, built by lobby.project.json and never published. Joins and leaves in every round state
-- through the real services, with roles assigned by the game, and prints PASS, FAIL or SKIPPED lines.
-- Takes several minutes. It kicks players and adds new ones: a line is SKIPPED if Studio would not
-- add one. Run it as a multiplayer test with 4 clients:
--   StudioTestService:ExecuteMultiplayerTestAsync(4, { name = "LobbyTest", players = 4 })
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any
local Dummy = require(script.Parent:WaitForChild("DummyTask") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local FREEZE_LIMIT = 1 -- s, the most anyone may be frozen after someone leaves
local WATCH = 3.5 -- s watched after the moment a freeze is counted from
local EAST = -math.pi / 2 -- the yaw that faces east

local args = StudioTestService:GetTestArgs()
local wanted = if type(args) == "table" then args.players else 4

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local warnings: { string } = {}
local errors: { string } = {}

local function say(text: string)
	local line = `[LobbyTest] {text}`
	table.insert(lines, line)
	print(line)
end

-- The lines that have been printed, so that a missing one can't go unseen.
local reported: { [string]: boolean } = {}

local function check(name: string, ok: boolean, detail: string)
	reported[name] = true
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local function skip(name: string, why: string)
	reported[name] = true
	skipped += 1
	say(`SKIPPED {name}: {why}`)
end

LogService.MessageOut:Connect(function(message, kind)
	if kind == Enum.MessageType.MessageWarning then
		table.insert(warnings, message)
	elseif kind == Enum.MessageType.MessageError then
		table.insert(errors, message)
	end
end)

local function setMinPlayers(count: number?)
	Workspace:SetAttribute("RoundMinPlayers", count)
end

local function setSpeed(speed: number?)
	Workspace:SetAttribute("RoundSpeed", speed)
end

-- Before anything yields, so no round starts until the test asks for one.
setMinPlayers(HELD)
setSpeed(60)
HoldBot.start()

local ask = Instance.new("RemoteFunction")
ask.Name = "LobbyTestAsk"
ask.Parent = ReplicatedStorage
local readyEvent = Instance.new("RemoteEvent")
readyEvent.Name = "LobbyTestReady"
readyEvent.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
readyEvent.OnServerEvent:Connect(function(player)
	for _, contextName in { "StudentContext", "ChaserContext", "HoldContext" } do
		for _, action in (player:WaitForChild(contextName, 10) :: Instance):GetChildren() do
			local binding = Instance.new("InputBinding")
			binding.Name = "Test"
			binding.Type = Enum.InputBindingType.Scriptable
			binding.Parent = action
		end
	end
	ready[player] = true
end)

-- When each leaver was removed, and the round state then.
local removed: { [Player]: { at: number, state: string } } = {}
Players.PlayerRemoving:Connect(function(player)
	removed[player] = { at = os.clock(), state = RoundState.getState() }
end)

local function roundFolder(): Instance
	return ReplicatedStorage:WaitForChild("RoundState")
end

-- When each state was last entered, on the clock of os.clock().
local entered: { [string]: number } = {}

local function within(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return true
end

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	if not within(seconds, condition) then
		error(`Timed out waiting for {what}, state {RoundState.getState()}`)
	end
end

local function waitState(state: string, seconds: number?)
	waitFor(state, seconds or 40, function()
		return RoundState.getState() == state
	end)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function flatDistance(a: Vector3, b: Vector3): number
	return ((a - b) * Vector3.new(1, 0, 1)).Magnitude
end

-- The tagged part a character stands on, read from where it really is.
local function onTagged(player: Player, tag: string): boolean
	local root = rootOf(player)
	if not root then
		return false
	end
	for _, spot in CollectionService:GetTagged(tag) do
		if flatDistance((spot :: BasePart).Position, root.Position) < 2 then
			return true
		end
	end
	return false
end

local function inLobby(position: Vector3): boolean
	local floor = (Workspace:FindFirstChild("Map") :: any).Lobby.Lobby_Floor :: BasePart
	local offset = position - floor.Position
	return math.abs(offset.X) < floor.Size.X / 2
		and math.abs(offset.Z) < floor.Size.Z / 2
		and position.Y > 0
		and position.Y < 14
end

local function standsInLobby(player: Player): boolean
	local root = rootOf(player)
	return root ~= nil and inLobby(root.Position) and not root.Anchored
end

local function connected(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
			table.insert(list, player)
		end
	end
	return list
end

local function without(list: { Player }, gone: Player): { Player }
	local rest = {}
	for _, player in list do
		if player ~= gone then
			table.insert(rest, player)
		end
	end
	return rest
end

local function withRole(role: string): { Player }
	local found = {}
	for _, player in connected() do
		if PlayerState.getRole(player) == role then
			table.insert(found, player)
		end
	end
	return found
end

local function theChaser(): Player
	local chaser = withRole("Chaser")[1]
	if not chaser then
		error("there is no Chaser")
	end
	return chaser
end

-- Several test windows on one computer can lag by many seconds. Each must answer and draw 5 frames
-- within a second, three times running.
local function keepUp(player: Player)
	local quick = 0
	waitFor(`{player.Name} to keep up`, 180, function()
		local asked = os.clock()
		ask:InvokeClient(player, "frames")
		quick = if os.clock() - asked < 1 then quick + 1 else 0
		return quick >= 3
	end)
end

-- Adds one client. Returns it, or nil and why. added is run with it as soon as it is in the server.
local function join(added: ((Player) -> ())?): (Player?, string)
	local new: Player? = nil
	local connection = Players.PlayerAdded:Connect(function(player)
		new = player
		if added then
			added(player)
		end
	end)
	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	local came = ok and within(90, function()
		return new ~= nil and ready[new :: Player] == true
	end)
	connection:Disconnect()
	if not came then
		return nil, if ok then "no new client within 90 s" else `could not add a player ({err})`
	end
	keepUp(new :: Player)
	return new, ""
end

-- Whether there are at least this many, adding clients if not.
local function need(count: number): boolean
	while #connected() < count do
		local new, why = join()
		if not new then
			say(why)
			return false
		end
	end
	return true
end

-- Returns when they were removed, not when they were kicked, and the state then.
local function kick(player: Player): (number, string)
	player:Kick("test")
	waitFor(`{player.Name} to leave`, 30, function()
		return removed[player] ~= nil and player.Parent == nil
	end)
	return removed[player].at, removed[player].state
end

-- What holds a player still, or nil. Someone who is caught has no body to hold.
local function frozen(player: Player): string?
	if PlayerState.getStatus(player) == "Spectating" then
		return nil
	end
	local root = rootOf(player)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return "no character"
	elseif root.Anchored then
		return "anchored"
	elseif humanoid.PlatformStand then
		return "PlatformStand"
	elseif root:FindFirstChild("Hold") then
		return "welded"
	elseif time() < ((player:GetAttribute("RootedUntil") or 0) :: any) then
		return "rooted"
	elseif PlayerState.getStatus(player) == "Grabbed" then
		local holder = Players:GetPlayerByUserId((player:GetAttribute("HeldBy") or 0) :: any)
		if not holder or holder:GetAttribute("Holding") ~= true then
			return "Grabbed with no holder"
		end
	end
	return nil
end

type Sample = { at: number, why: { [Player]: string } }
type Watch = { players: { Player }, samples: { Sample }, connection: RBXScriptConnection }

-- Samples these players on every frame, from before someone leaves.
local function watch(players: { Player }): Watch
	local samples: { Sample } = {}
	local connection = RunService.Heartbeat:Connect(function()
		local why: { [Player]: string } = {}
		for _, player in players do
			why[player] = (if player.Parent then frozen(player) else "gone") :: any
		end
		table.insert(samples, { at = os.clock(), why = why })
	end)
	return { players = players, samples = samples, connection = connection }
end

-- The AC3 line: the longest anyone was frozen, counted from origin.
local function judge(name: string, watching: Watch, origin: number)
	waitFor("the watched time", 30, function()
		return os.clock() >= origin + WATCH
	end)
	watching.connection:Disconnect()
	local longest, who, what = 0, "nobody", "nothing"
	local counted = 0
	for _, player in watching.players do
		local since: number? = nil
		for _, sample in watching.samples do
			if sample.at < origin then
				continue
			end
			counted += 1
			local why = sample.why[player]
			if why then
				local start = since or sample.at
				since = start
				-- A freeze that is still on counts as far as it has been seen.
				if sample.at - start >= longest then
					longest, who, what = sample.at - start, player.Name, why
				end
			else
				since = nil
			end
		end
	end
	check(
		`AC3 {name}`,
		#watching.players > 0 and counted >= 30 * #watching.players and longest <= FREEZE_LIMIT,
		string.format(
			"longest freeze %.2f s (%s, %s), %d players, %d samples",
			longest,
			who,
			what,
			#watching.players,
			counted
		)
	)
end

-- The way with the most room from here for a whole body, so that a low table counts as in the way.
local function clearWay(root: BasePart): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("Map") :: Instance }
	local best, room = Vector3.xAxis, -1
	for step = 0, 7 do
		local turn = CFrame.Angles(0, step * math.pi / 4, 0)
		local way = turn.LookVector
		local hit = Workspace:Blockcast(turn + root.Position, Vector3.new(2, 4, 1), way * 20, params)
		local distance = if hit then hit.Distance else 20
		if distance > room then
			best, room = way, distance
		end
	end
	return best
end

-- Every one of them who has a body really walks.
local function walks(name: string, players: { Player })
	local from: { [Player]: Vector3 } = {}
	for _, player in players do
		local root = rootOf(player)
		if root and PlayerState.getStatus(player) ~= "Spectating" then
			from[player] = root.Position
			player:SetAttribute("TestWalk", clearWay(root))
		end
	end
	task.wait(1)
	local short, count = {}, 0
	for player, start in from do
		player:SetAttribute("TestWalk", nil)
		count += 1
		local root = rootOf(player)
		local walked = if root then flatDistance(root.Position, start) else 0
		if walked < 3 then
			table.insert(short, string.format("%s %.1f", player.Name, walked))
		end
	end
	check(
		`AC3 {name}, walking`,
		count > 0 and #short == 0,
		`{count} walked, short: {if #short == 0 then "none" else table.concat(short, ", ")}`
	)
end

local function hold()
	roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow() + 600)
end

local function release()
	roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow())
end

-- From Waiting into a Preparing of normal length, with no round after it.
local function startPreparing()
	waitState("Waiting")
	setSpeed(60)
	setMinPlayers(1)
	waitState("Intermission")
	setSpeed(1)
	waitState("Preparing")
	setMinPlayers(HELD)
end

local function everyoneIn(): boolean
	local id = RoundState.getId()
	for _, player in connected() do
		if PlayerState.getRole(player) ~= "None" and PlayerState.getStatus(player) ~= "Spectating" then
			local character = player.Character
			if not rootOf(player) or not character or character:GetAttribute("SpawnRound") ~= id then
				return false
			end
		end
	end
	return true
end

local function startPlaying()
	startPreparing()
	waitState("Playing")
	waitFor("every round character", 30, everyoneIn)
	task.wait(1)
end

-- Back to Waiting from wherever a round is, with no other round after it.
local function finish()
	setMinPlayers(HELD)
	setSpeed(1)
	if RoundState.getState() == "Intermission" then
		waitState("Waiting")
		return
	end
	if RoundState.getState() == "Preparing" then
		release()
		waitState("Playing")
	end
	if RoundState.getState() == "Playing" then
		task.wait()
		RoundService.endRound(RoundState.getId(), "Test")
		waitState("Results")
	end
	if RoundState.getState() == "Results" then
		release()
	end
	waitState("Waiting")
	task.wait(1)
end

-- One part of the test. An error fails it and the rest still run.
local function section(name: string, run: () -> ())
	local ok, err = xpcall(run :: () -> ...any, debug.traceback)
	if not ok then
		check(name, false, tostring(err))
	end
	local recovered, why = pcall(finish)
	if not recovered then
		say(`could not get back to Waiting: {why}`)
	end
end

-- Stands a player on the floor and waits until their own client agrees.
local function stand(player: Player, x: number, z: number)
	local root = rootOf(player) :: BasePart
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local position = Vector3.new(x, humanoid.HipHeight + root.Size.Y / 2 + 0.1, z);
	(player.Character :: Model):PivotTo(CFrame.new(position) * root.CFrame.Rotation)
	waitFor(`{player.Name} to settle`, 30, function()
		local seen = ask:InvokeClient(player, "where")
		return seen ~= nil and rootOf(player) ~= nil and flatDistance(seen, (rootOf(player) :: BasePart).Position) < 0.5
	end)
end

-- The Chaser grabs the Student in the 7th grade south hall. Anyone else is stood out of the way.
local function grab(chaser: Player, student: Player)
	for index, other in without(without(connected(), chaser), student) do
		if PlayerState.getRole(other) == "Student" then
			stand(other, -46 - 4 * index, 44)
		end
	end
	stand(chaser, -20, 39)
	stand(student, -14, 39)
	ask:InvokeClient(chaser, "face", EAST)
	for _ = 1, 4 do
		task.spawn(function()
			ask:InvokeClient(chaser, "press", { "ChaserContext", "Grab" })
		end)
		if within(2.5, function()
			return chaser:GetAttribute("Holding") == true
		end) then
			task.wait(GameConfig.View.FaceTurnTime + 0.3)
			return
		end
	end
	error("the grab never landed")
end

-- AC2: a joiner sampled on every frame until the round they joined has ended.
type Joiner = {
	player: Player,
	state: string,
	samples: number,
	bodies: number,
	wrong: string?,
	ended: boolean,
	paused: boolean,
}
local joiners: { Joiner } = {}

local function sampleJoiner(player: Player)
	local joiner: Joiner = {
		player = player,
		state = RoundState.getState(),
		samples = 0,
		bodies = 0,
		wrong = nil,
		ended = false,
		paused = false,
	}
	table.insert(joiners, joiner)
	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function()
		local state = RoundState.getState()
		if state == "Waiting" or state == "Intermission" or not player.Parent then
			joiner.ended = player.Parent ~= nil
			connection:Disconnect()
			return
		end
		if joiner.paused then
			return
		end
		joiner.samples += 1
		local role, status = PlayerState.getRole(player), PlayerState.getStatus(player)
		local root = rootOf(player)
		if role ~= "None" or status ~= "Lobby" then
			joiner.wrong = `{role} {status} in {state}`
		elseif root then
			joiner.bodies += 1
			if not inLobby(root.Position) or root.Anchored then
				joiner.wrong = `at {root.Position}, anchored {root.Anchored}, in {state}`
			end
		elseif joiner.bodies > 0 then
			joiner.wrong = `lost their character in {state}`
		end
	end)
end

-- The AC1 line for a join. Returns the joiner, if one could be added.
local function joinIn(state: string): Player?
	local name = `AC1 join in {state}`
	local stateThen = ""
	local new, why = join(function(player)
		stateThen = RoundState.getState()
		if state == "Preparing" or state == "Playing" or state == "Results" then
			sampleJoiner(player)
		end
	end)
	if not new then
		skip(name, why)
		return nil
	end
	local there = within(20, function()
		return standsInLobby(new :: Player)
	end)
	local role, status = PlayerState.getRole(new), PlayerState.getStatus(new)
	check(
		name,
		stateThen == state and RoundState.getState() == state and there and role == "None" and status == "Lobby",
		`joined in {stateThen}, now {RoundState.getState()}, in the lobby {there}, {role} {status}`
	)
	return new
end

-- Kicks in a held state and judges the AC1 and AC3 lines for it. Returns those left.
local function leaveIn(state: string, victim: Player): { Player }
	local rest = without(connected(), victim)
	local watching = watch(rest)
	local at, stateThen = kick(victim)
	task.wait(1)
	local here = 0
	for _, player in rest do
		if player.Parent and rootOf(player) then
			here += 1
		end
	end
	check(
		`AC1 leave in {state}`,
		stateThen == state and RoundState.getState() == state and here == #rest and #rest > 0,
		`left in {stateThen}, now {RoundState.getState()}, {here} of {#rest} others still have characters`
	)
	judge(`leave in {state}`, watching, at)
	return rest
end

local function fallInLobby(name: string, player: Player)
	local root = rootOf(player) :: BasePart
	local started = os.clock();
	(player.Character :: Model):PivotTo(CFrame.new(root.Position.X, -30, root.Position.Z))
	local back = within(10, function()
		return standsInLobby(player) and onTagged(player, "LobbySpawn")
	end)
	local took = os.clock() - started
	check(
		name,
		back and took >= GameConfig.Spawn.FallReturnTime - 0.1,
		string.format("back on a lobby pad %s after %.2f s", tostring(back), took)
	)
end

-- What the sign says, against the HUD's line and the state. In Playing the HUD shows only the timer,
-- and the sign says what it is.
local function sign(player: Player, state: string)
	local seen: any = {}
	local function matches(): boolean
		local hud = seen.hud
		if state == "Playing" and hud then
			hud = `Round in progress {hud}`
		end
		return seen.sign ~= nil and seen.sign == hud and RoundState.getState() == state
	end
	within(5, function()
		seen = ask:InvokeClient(player, "sign")
		return matches()
	end)
	check(`lobby sign in {state}`, matches(), `sign "{seen.sign}", HUD "{seen.hud}"`)
end

local function betweenRounds()
	waitState("Waiting")
	local all = connected()
	local there = 0
	for _, player in all do
		if within(20, function()
			return standsInLobby(player) and onTagged(player, "LobbySpawn")
		end) then
			there += 1
		end
	end
	check("everyone waits in the lobby", there == #all and #all > 0, `{there} of {#all} on a lobby pad`)
	sign(all[1], "Waiting")

	local rest = leaveIn("Waiting", all[1])
	walks("leave in Waiting", rest)
	joinIn("Waiting")

	setSpeed(1)
	setMinPlayers(1)
	waitState("Intermission")
	hold()
	rest = leaveIn("Intermission", connected()[1])
	walks("leave in Intermission", rest)
	joinIn("Intermission")
end

-- AC1 and AC2 in the three states of a round.
local function duringRound()
	if RoundState.getState() ~= "Intermission" then
		startPreparing()
	else
		release()
		waitState("Preparing")
		setMinPlayers(HELD)
	end
	hold()
	waitFor("every round character", 30, everyoneIn)

	local first = joinIn("Preparing")
	if first then
		sign(first, "Preparing")
		for _, joiner in joiners do
			joiner.paused = true
		end
		fallInLobby("a fall in the lobby during Preparing", first)
		for _, joiner in joiners do
			joiner.paused = false
		end
	end
	-- The round is cancelled if its last Student leaves, so one is kicked only if another stays.
	local students = withRole("Student")
	if #students >= 2 then
		local victim = students[1]
		local rest = without(connected(), victim)
		local watching = watch(rest)
		local at, stateThen = kick(victim)
		task.wait(1)
		check(
			"AC1 leave in Preparing",
			stateThen == "Preparing" and RoundState.getState() == "Preparing",
			`left in {stateThen}, now {RoundState.getState()}`
		)
		release()
		local scheduled = os.clock()
		waitState("Playing")
		judge("leave in Preparing", watching, math.max(at, scheduled))
		walks("leave in Preparing", rest)
	else
		skip("AC1 leave in Preparing", "only one Student, as a client could not be added")
		release()
		waitState("Playing")
	end

	students = withRole("Student")
	if #students >= 2 then
		walks("leave in Playing", leaveIn("Playing", students[1]))
	else
		skip("AC1 leave in Playing", "only one Student, as a client could not be added")
	end
	local second = joinIn("Playing")
	if second then
		sign(second, "Playing")
	end

	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Results")
	hold()
	-- Not one of the joiners, who are sampled.
	local leaver: Player? = withRole("Student")[1] or withRole("Chaser")[1]
	if leaver then
		walks("leave in Results", leaveIn("Results", leaver))
	else
		check("AC1 leave in Results", false, "nobody from the round is left to kick")
	end
	local third = joinIn("Results")
	if third then
		sign(third, "Results")
	end
	release()
	waitState("Waiting")
	task.wait(1)

	local seen = {}
	for _, joiner in joiners do
		seen[joiner.state] = true
		check(
			`AC2 a joiner in {joiner.state}`,
			joiner.ended and joiner.wrong == nil and joiner.samples >= 30 and joiner.bodies >= 30,
			`{joiner.samples} samples, {joiner.bodies} with a character, wrong: {joiner.wrong or "nothing"}`
		)
	end
	for _, state in { "Preparing", "Playing", "Results" } do
		if not seen[state] then
			skip(`AC2 a joiner in {state}`, "no client could be added")
		end
	end
end

local function nextRound()
	startPlaying()
	if #joiners == 0 then
		skip("AC2 joiners in the next round", "no client could be added")
	end
	for _, joiner in joiners do
		local player = joiner.player
		local role = if player.Parent then PlayerState.getRole(player) else "gone"
		check(`AC2 the {joiner.state} joiner in the next round`, role == "Chaser" or role == "Student", `role {role}`)
	end

	-- A caught Student and a survivor, through Results into the lobby.
	if not need(3) then
		skip("caught and survivors to the lobby", "needs three players")
		return
	end
	local chaser, caught = theChaser(), withRole("Student")[1]
	local body = chaser.Character
	PlayerState.setStatus(caught, "Grabbed")
	RoundService.catchStudent(RoundState.getId(), caught);
	(caught.Character :: Model):Destroy()
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Results")
	task.wait(2)
	local root = rootOf(chaser)
	check(
		"a survivor stays in the school for Results",
		chaser.Character == body and root ~= nil and not inLobby(root.Position),
		`same character {chaser.Character == body}`
	)
	release()
	waitState("Waiting")
	local moved = within(10, function()
		return standsInLobby(chaser)
	end)
	check(
		"a survivor is moved to the lobby",
		moved and chaser.Character == body and body ~= nil and body:GetAttribute("SpawnRound") == nil,
		`in the lobby {moved}, same character {chaser.Character == body}`
	)
	local back = within(20, function()
		return standsInLobby(caught)
	end)
	check(
		"a caught Student is in the lobby after Results",
		back and PlayerState.getStatus(caught) == "Lobby",
		`in the lobby {back}, {PlayerState.getStatus(caught)}`
	)
	walks("after Results", connected())
	fallInLobby("a fall in the lobby", chaser)
end

-- AC4, with the real minimum of 3 and nothing done by the test after the kick. She holds a Student as
-- she goes.
local function nextRoundByItself()
	if not need(4) or #connected() ~= 4 then
		skip("AC4", `needs exactly four players, there are {#connected()}`)
		return
	end
	waitState("Waiting")
	setSpeed(nil)
	setMinPlayers(nil)
	waitState("Playing", 60)
	waitFor("every round character", 30, everyoneIn)
	task.wait(1)
	local chaser, student = theChaser(), withRole("Student")[1]
	grab(chaser, student)
	local id = RoundState.getId()
	local rest = without(connected(), chaser)
	local watching = watch(rest)
	local at = kick(chaser)
	local ended = within(5, function()
		return RoundState.getState() == "Results"
	end)
	local result = RoundState.getResult(id)
	check(
		"AC4 the Chaser leaves in Playing",
		ended and result ~= nil and result.reason == "Cancelled",
		`state {RoundState.getState()}, result {result and result.reason}`
	)
	judge("the Chaser leaves while holding", watching, at)
	walks("the Chaser leaves while holding", rest)

	local again = within(60, function()
		return RoundState.getState() == "Preparing" and RoundState.getId() > id
	end)
	task.wait(1)
	local chasers, students = #withRole("Chaser"), #withRole("Student")
	check(
		"AC4 the next round starts by itself",
		again
			and #connected() == 3
			and chasers == 1
			and students == 2
			and Workspace:GetAttribute("RoundMinPlayers") == nil,
		`new round {again}, {#connected()} players, {chasers} Chaser, {students} Students`
	)
end

local function chaserLeavesPreparing(name: string, late: boolean)
	if not need(3) then
		skip(name, "needs three players")
		return
	end
	startPreparing()
	local scheduled = os.clock() + (RoundState.getEndTime() - Workspace:GetServerTimeNow())
	waitFor("every round character", 30, everyoneIn)
	if late then
		-- A kick takes about a second to land.
		waitFor("the end of Preparing", 10, function()
			return os.clock() >= scheduled - 1.3
		end)
	end
	local chaser = theChaser()
	local rest = without(connected(), chaser)
	local watching = watch(rest)
	entered.Playing = nil
	local at, stateThen = kick(chaser)
	if stateThen ~= "Preparing" then
		watching.connection:Disconnect()
		skip(name, `the kick landed in {stateThen}`)
		return
	end
	waitFor("Playing", 30, function()
		return entered.Playing ~= nil
	end)
	local delay = entered.Playing - scheduled
	local arrived = within(10, function()
		local new = withRole("Chaser")[1]
		return new ~= nil and onTagged(new, "ChaserSpawn")
	end)
	task.wait(0.5)
	check(
		name,
		arrived and delay <= FREEZE_LIMIT + 0.2 and #withRole("Chaser") == 1 and RoundState.getState() == "Playing",
		string.format(
			"left %.2f s before the scheduled start, Playing %.2f s after it, new Chaser placed %s, %s",
			scheduled - at,
			delay,
			tostring(arrived),
			RoundState.getState()
		)
	)
	judge(name, watching, math.max(at, scheduled))
	walks(name, rest)
end

local function preparingLeaves()
	chaserLeavesPreparing("the Chaser leaves early in Preparing", false)
	finish()
	chaserLeavesPreparing("the Chaser leaves late in Preparing", true)
end

local function heldLeaves()
	if not need(3) then
		skip("a held Student leaves", "needs three players")
		return
	end
	startPlaying()
	local chaser, students = theChaser(), withRole("Student")
	-- Down to one of each.
	for index = 2, #students - 1 do
		kick(students[index])
	end
	grab(chaser, students[1])
	local rest = without(connected(), students[1])
	local watching = watch(rest)
	local at = kick(students[1])
	judge("a held Student leaves", watching, at)
	walks("a held Student leaves", rest)
	check(
		"one Chaser and one Student play on",
		RoundState.getState() == "Playing" and #withRole("Chaser") == 1 and #withRole("Student") == 1,
		`{RoundState.getState()}, {#withRole("Chaser")} Chaser, {#withRole("Student")} Students`
	)
end

local function letGoLeaves()
	local name = "the Student she just let go leaves"
	if not need(3) then
		skip(name, "needs three players")
		return
	end
	startPlaying()
	local chaser, student = theChaser(), withRole("Student")[1]
	grab(chaser, student)
	task.wait(GameConfig.Finisher.PressDelay + 0.2)
	task.spawn(function()
		ask:InvokeClient(chaser, "press", { "HoldContext", "LetGo" })
	end)
	waitFor("her to let go", 3, function()
		return chaser:GetAttribute("Holding") ~= true
	end)
	local headStartEnds = (chaser:GetAttribute("RootedUntil") or 0) :: any
	local from = (rootOf(chaser) :: BasePart).Position
	-- Held down from now, so she moves as soon as she is free.
	chaser:SetAttribute("TestWalk", Vector3.new(-1, 0, 0))
	local rooted = time() < headStartEnds
	local rest = without(connected(), student)
	local watching = watch(rest)
	local at = kick(student)
	local soon = headStartEnds - time()
	local walked = within(math.max(soon - 0.2, 0), function()
		local root = rootOf(chaser)
		return root ~= nil and flatDistance(root.Position, from) > 1
	end)
	chaser:SetAttribute("TestWalk", nil)
	if soon < 0.7 then
		skip(name, string.format("they were removed %.2f s before the head start ended anyway", soon))
	else
		check(
			name,
			rooted and walked,
			string.format(
				"rooted before %s, walked with %.2f s of head start to go %s",
				tostring(rooted),
				soon,
				tostring(walked)
			)
		)
	end
	judge(name, watching, at)
end

local function workerLeaves()
	local name = "a Student leaves while working on a task"
	if not need(3) then
		skip(name, "needs three players")
		return
	end
	table.clear(Dummy.made)
	startPlaying()
	local students = withRole("Student")
	local made = Dummy.made[1]
	local function standAt(player: Player)
		local root = rootOf(player) :: BasePart
		root.Anchored = true
		(player.Character :: Model):PivotTo(CFrame.new(made.part.Position + Vector3.new(3, 0, 0)))
		task.wait(0.3)
	end
	standAt(students[1])
	local working = TaskService.tryHold(students[1], made.task.id, made.part)
	local rest = without(connected(), students[1])
	local watching = watch(rest)
	local at = kick(students[1])
	judge(name, watching, at)
	walks(name, rest)
	standAt(students[2])
	local taken = TaskService.tryHold(students[2], made.task.id, made.part);
	(rootOf(students[2]) :: BasePart).Anchored = false
	check(name, working and taken, `they were working {working}, then another could take it {taken}`)
end

local function run()
	roundFolder():GetAttributeChangedSignal("State"):Connect(function()
		entered[RoundState.getState()] = os.clock()
	end)
	waitState("Waiting")
	waitFor(`{wanted} clients`, 180, function()
		return #connected() >= wanted
	end)
	if not need(4) then
		error("Needs 4 clients")
	end
	for _, player in connected() do
		keepUp(player)
	end
	say(`{#connected()} clients`)
	Dummy.hold = GameConfig.Tasks.PickupHold
	TaskService.registerType(Dummy.new("Dummy", "TaskSpot"))

	-- Not through section, as the round that follows starts from the held Intermission.
	local ok, err = xpcall(betweenRounds :: () -> ...any, debug.traceback)
	if not ok then
		check("AC1 between rounds", false, tostring(err))
	end
	section("AC1 and AC2 during a round", duringRound)
	section("the next round", nextRound)
	section("AC4", nextRoundByItself)
	section("the Chaser leaves in Preparing", preparingLeaves)
	section("a held Student leaves", heldLeaves)
	section("the Student she just let go leaves", letGoLeaves)
	section("a Student leaves while working on a task", workerLeaves)

	for _, state in { "Waiting", "Intermission", "Preparing", "Playing", "Results" } do
		for _, way in { "join", "leave" } do
			local name = `AC1 {way} in {state}`
			if not reported[name] then
				check(name, false, "never got this far")
			end
		end
	end
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`{#warnings} warnings: {table.concat(warnings, " | ")}`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if type(args) == "table" and args.name == "LobbyTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
