-- Test only, built by spawn.project.json and never published. Drives rounds through the real
-- services and prints PASS, FAIL or SKIPPED lines. Takes about six minutes. Run it as a multiplayer
-- test with 6 clients, and again with 2:
--   StudioTestService:ExecuteMultiplayerTestAsync(6, { name = "SpawnTest", players = 6 })
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts

local args = StudioTestService:GetTestArgs()
local wantedPlayers = if type(args) == "table" then args.players else 1

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local warnings: { string } = {}
local errors: { string } = {}

local function say(text: string)
	local line = `[SpawnTest] {text}`
	table.insert(lines, line)
	print(line)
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

LogService.MessageOut:Connect(function(message, kind)
	if kind == Enum.MessageType.MessageWarning then
		table.insert(warnings, message)
	elseif kind == Enum.MessageType.MessageError then
		table.insert(errors, message)
	end
end)

local function setMinPlayers(count: number)
	Workspace:SetAttribute("RoundMinPlayers", count)
end

local function setSpeed(speed: number)
	Workspace:SetAttribute("RoundSpeed", speed)
end

-- Before anything yields, so no round starts until the test asks for one.
setMinPlayers(HELD)
setSpeed(60)

local report = Instance.new("RemoteEvent")
report.Name = "SpawnTestReport"
report.Parent = ReplicatedStorage
local ask = Instance.new("RemoteFunction")
ask.Name = "SpawnTestAsk"
ask.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
type Seen = { [Player]: { [Model]: any } }
local views: Seen = {}
local unlocks: Seen = {}
local log: { [Model]: string } = {}

report.OnServerEvent:Connect(function(player, kind: any, character: any, data: any)
	if kind == "ready" then
		ready[player] = true
	elseif typeof(character) == "Instance" and (kind == "view" or kind == "unlock") then
		local store = if kind == "view" then views else unlocks
		store[player] = store[player] or {}
		store[player][character] = data
	elseif typeof(character) == "Instance" and (kind == "start" or kind == "anchor") then
		local model = character :: Model
		log[model] = (log[model] or "") .. `{kind} {data.anchored} {string.format("%.3f", data.time % 100)}, `
	end
end)

-- How many of each player's next characters must be broken, so that the load does not succeed.
-- "error": the root part goes before the engine is done, so LoadCharacterAsync raises.
-- "hang": the character is taken out of the world once it is in, so the try runs out of time.
local breakLoads: { [Player]: number } = {}
local breakWay = "error"
local added: { [Player]: number } = {}

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		added[player] = (added[player] or 0) + 1
		local breaks = breakLoads[player] or 0
		if breaks > 0 then
			breakLoads[player] = breaks - 1
			if breakWay == "error" then
				local root = character:WaitForChild("HumanoidRootPart", 5)
				if root then
					root:Destroy()
				end
			else
				if not character:IsDescendantOf(Workspace) then
					character.AncestryChanged:Wait()
				end
				-- The engine is still moving it, so not yet.
				task.defer(function()
					character.Parent = ReplicatedStorage
				end)
			end
		end
	end)
end
Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end

-- A round system that never finishes starting, while the flag is set.
local hang = false
local hung: thread? = nil
RoundService.register("Hang", function()
	if hang then
		hung = coroutine.running()
		coroutine.yield()
	end
end, function() end, true)

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			error(`Timed out waiting for {what}, state {RoundState.getState()}`)
		end
		RunService.Heartbeat:Wait()
	end
end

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

local function waitState(state: string, seconds: number?)
	waitFor(state, seconds or 30, function()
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

local function tagged(tag: string): { BasePart }
	return CollectionService:GetTagged(tag) :: any
end

-- The lobby pad, spawn pad or Chaser point a character stands on, read from where it really is.
local function spotUnder(player: Player): BasePart?
	local root = rootOf(player)
	if not root then
		return nil
	end
	for _, tag in { "LobbySpawn", "StudentSpawn", "ChaserSpawn" } do
		for _, spot in tagged(tag) do
			if flatDistance(spot.Position, root.Position) < 2 then
				return spot
			end
		end
	end
	return nil
end

-- Standing free on a lobby pad.
local function inLobby(player: Player): boolean
	local spot = spotUnder(player)
	local root = rootOf(player)
	return spot ~= nil and CollectionService:HasTag(spot, "LobbySpawn") and root ~= nil and not root.Anchored
end

local function facing(player: Player, spot: BasePart): number
	local root = rootOf(player) :: BasePart
	return math.deg(math.acos(math.clamp(root.CFrame.LookVector:Dot(spot.CFrame.LookVector), -1, 1)))
end

local function players(): { Player }
	return Players:GetPlayers()
end

local function names(list: { string }): string
	return if #list == 0 then "none" else table.concat(list, "; ")
end

-- Starts a round, held in Playing until finish() is called. Returns its id and how long Preparing
-- lasted in real seconds. before runs during Preparing, which is sped up unless fullLength.
local function begin(before: (() -> ())?, fullLength: boolean?): (number, number)
	waitState("Waiting")
	setSpeed(60)
	setMinPlayers(1)
	if fullLength then
		waitState("Intermission")
		setSpeed(1)
	end
	waitState("Preparing")
	local started = os.clock()
	local id = RoundState.getId()
	-- Takes effect when Playing begins.
	setSpeed(1)
	setMinPlayers(HELD)
	if before then
		before()
	end
	waitState("Playing")
	local preparing = os.clock() - started
	-- With deferred signals the services hear of Playing after this thread, so let them.
	task.wait()
	return id, preparing
end

local function finish()
	setSpeed(60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

local function inRound(player: Player, id: number): boolean
	local character = player.Character
	return character ~= nil and rootOf(player) ~= nil and character:GetAttribute("SpawnRound") == id
end

local function everyoneIn(id: number): boolean
	for _, player in players() do
		if PlayerState.getStatus(player) ~= "Spectating" and not inRound(player, id) then
			return false
		end
	end
	return true
end

local function waitingRoom()
	local good, problems = 0, {}
	for _, player in players() do
		if
			not within(20, function()
				return rootOf(player) ~= nil
					and views[player] ~= nil
					and views[player][player.Character :: Model] ~= nil
			end)
		then
			table.insert(problems, `{player.Name} has no character or view`)
			continue
		end
		local spot = spotUnder(player)
		local view = views[player][player.Character :: Model]
		local root = rootOf(player) :: BasePart
		if
			spot
			and CollectionService:HasTag(spot, "LobbySpawn")
			and not root.Anchored
			and view.angle >= 0
			and view.angle < 5
			and view.clear >= 10
		then
			good += 1
		else
			table.insert(
				problems,
				`{player.Name} on {spot and spot.Name or "no pad"}, angle {view.angle}, clear {view.clear}`
			)
		end
	end
	check(
		"waiting characters",
		good == #players(),
		`{good} of {#players()} on a lobby pad, free, camera on its way, 10 studs clear. Problems: {names(problems)}`
	)
end

local function zoneRounds()
	local zones: { number } = {}
	local placed, placeChecks, viewCount, unlockRounds = 0, 0, 0, 0
	local worstClear, worstAngle, worstSpread, longest = math.huge, 0, 0, 0
	local destroyed, replaced = 0, 0
	local anchored, anchorChecks = 0, 0
	local problems: { string } = {}

	for number = 1, 12 do
		local old: { [Player]: Model } = {}
		for _, player in players() do
			old[player] = player.Character :: Model
		end
		-- Preparing runs at its real length, so clients unlock as they would in the game.
		local id, preparing = begin(function()
			waitFor("every round character", 30, function()
				return everyoneIn(RoundState.getId())
			end)
			for _, player in players() do
				anchorChecks += 1
				if (rootOf(player) :: BasePart).Anchored and RoundState.getState() == "Preparing" then
					anchored += 1
				end
			end
		end, true)
		longest = math.max(longest, preparing)
		task.wait(1)

		local zone: number? = nil
		for _, player in players() do
			placeChecks += 1
			local spot = spotUnder(player)
			local root = rootOf(player)
			if not spot or not root then
				table.insert(problems, `round {number}: {player.Name} is on no spot`)
				continue
			end
			local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
			local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
			if math.abs(feet) < 0.6 and facing(player, spot) < 5 and PlayerState.getStatus(player) == "Alive" then
				placed += 1
			else
				table.insert(problems, `round {number}: {player.Name} feet {feet}, facing {facing(player, spot)}`)
			end
			if CollectionService:HasTag(spot, "StudentSpawn") then
				local spotZone = spot:GetAttribute("Zone") :: number
				if zone and zone ~= spotZone then
					table.insert(problems, `round {number}: two zones`)
				end
				zone = spotZone
			end
		end
		table.insert(zones, zone or 0)

		for _, player in players() do
			replaced += 1
			-- A destroyed instance refuses a new parent.
			local previous = old[player]
			local moved = pcall(function()
				previous.Parent = Workspace
			end)
			if previous ~= player.Character and not moved then
				destroyed += 1
			end
		end

		local first, last = math.huge, -math.huge
		local unlocked = 0
		for _, player in players() do
			local character = player.Character :: Model
			local seen = unlocks[player] and unlocks[player][character]
			if not seen then
				table.insert(problems, `round {number}: no unlock report from {player.Name}`)
				continue
			end
			unlocked += 1
			viewCount += 1
			first, last = math.min(first, seen.time), math.max(last, seen.time)
			worstClear = math.min(worstClear, seen.clear)
			worstAngle = math.max(worstAngle, if seen.angle < 0 then 180 else seen.angle)
			if seen.round ~= id or seen.paused then
				table.insert(problems, `round {number}: {player.Name} round {seen.round}, paused {seen.paused}`)
			end
		end
		if unlocked < #players() or last - first > 0.3 then
			for _, player in players() do
				local character = player.Character :: Model
				local seen = unlocks[player] and unlocks[player][character]
				local at = if seen then string.format("%.3f", seen.time % 100) else "none"
				say(`round {number} {player.Name}: {log[character]}unlock {at}`)
			end
		end
		if unlocked == #players() then
			unlockRounds += 1
			worstSpread = math.max(worstSpread, last - first)
		end
		finish()
	end

	local used, repeats = {}, 0
	for index, zone in zones do
		used[zone] = true
		if zone == zones[index - 1] then
			repeats += 1
		end
	end
	local count = 0
	for zone = 1, GameConfig.Spawn.StudentZones do
		if used[zone] then
			count += 1
		end
	end
	check(
		"AC1 zones",
		repeats == 0 and count == 4 and used[0] == nil and #zones == 12,
		`zones {table.concat(zones, " ")}, {repeats} repeats, {count} used`
	)
	check(
		"placed",
		placed == placeChecks,
		`{placed} of {placeChecks} standing, on a spot, facing its way. Problems: {names(problems)}`
	)
	check("anchored in Preparing", anchored == anchorChecks, `{anchored} of {anchorChecks}`)
	check(
		"AC3 view",
		viewCount == 12 * #players() and worstClear >= 10 and worstAngle < 5,
		string.format(
			"%d camera reports at unlock, least clear %.2f studs, most %.2f degrees off",
			viewCount,
			worstClear,
			worstAngle
		)
	)
	check(
		"AC3 unlock",
		unlockRounds == 12 and worstSpread <= 0.5,
		string.format("%d clients, %d rounds, widest spread %.3f s", #players(), unlockRounds, worstSpread)
	)
	check("old characters destroyed", destroyed == replaced, `{destroyed} of {replaced}`)
	check(
		"Preparing ends when all are ready",
		longest < GameConfig.Spawn.LoadTimeout - 2,
		string.format("longest Preparing %.2f s, of at least %g", longest, GameConfig.Round.Preparing)
	)
end

-- What blocks sight: the map without its panes of glass.
local function sightParams(): RaycastParams
	local map = Workspace:WaitForChild("Map")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local opaque = {}
	for _, folder in map:GetChildren() do
		if folder.Name ~= "Windows" then
			table.insert(opaque, folder)
		end
	end
	params.FilterDescendantsInstances = opaque
	return params
end

local function chaserSight()
	if #players() < 2 then
		skip("AC2", "needs two players")
		return
	end
	local params = sightParams()
	local chaser = players()[1]
	local pairsSeen: { [string]: boolean } = {}
	local pairCount, rounds, rays, clear = 0, 0, 0, 0

	while pairCount < 8 and rounds < 60 do
		rounds += 1
		for _, player in players() do
			PlayerState.setRole(player, if player == chaser then "Chaser" else "Student")
		end

		local function sample()
			local head = (chaser.Character :: Model):FindFirstChild("Head") :: BasePart
			local body = rootOf(chaser) :: BasePart
			for _, player in players() do
				if player == chaser then
					continue
				end
				local eye = ((player.Character :: Model):FindFirstChild("Head") :: BasePart).Position
				for _, target in { head.Position, body.Position, body.Position - Vector3.new(0, 2.5, 0) } do
					rays += 1
					if not Workspace:Raycast(eye, target - eye, params) then
						clear += 1
					end
				end
			end
		end

		begin(function()
			waitFor("every round character", 30, function()
				return everyoneIn(RoundState.getId())
			end)
			while RoundState.getState() == "Preparing" do
				sample()
				RunService.Heartbeat:Wait()
			end
		end)
		local until_ = os.clock() + GameConfig.Vision.SpawnProtection
		while os.clock() < until_ do
			sample()
			RunService.Heartbeat:Wait()
		end

		local zone: any = nil
		for _, player in players() do
			local spot = spotUnder(player)
			if player ~= chaser and spot and CollectionService:HasTag(spot, "StudentSpawn") then
				zone = spot:GetAttribute("Zone")
			end
		end
		local point = spotUnder(chaser)
		if zone and point and CollectionService:HasTag(point, "ChaserSpawn") then
			local key = `zone {zone} point {point:GetAttribute("Zone")}`
			if not pairsSeen[key] then
				pairsSeen[key] = true
				pairCount += 1
			end
		else
			check("AC2 Chaser placing", false, `round {rounds}: zone {zone}, spot {point and point.Name}`)
		end
		finish()
	end
	for _, player in players() do
		PlayerState.setRole(player, "None")
	end
	check(
		"AC2",
		pairCount == 8 and clear == 0 and rays > 0,
		`{pairCount} of 8 zone and point pairs in {rounds} rounds, {clear} of {rays} rays unblocked`
	)
end

local function caught()
	local player = players()[1]
	setMinPlayers(HELD)
	-- A second round participant keeps the round from ending by itself.
	local id = begin()
	waitFor("every round character", 30, function()
		return everyoneIn(id)
	end)
	PlayerState.setStatus(player, "Spectating");
	(player.Character :: Model):Destroy()
	local before = added[player] or 0
	task.wait(Players.RespawnTime + 1)
	local playing = (added[player] or 0) - before

	-- Something else loading a character for a caught player is undone.
	pcall(function()
		player:LoadCharacterAsync()
	end)
	check(
		"respawn guard",
		within(5, function()
			return rootOf(player) == nil
		end),
		`character in Workspace after a forced load: {rootOf(player) ~= nil}`
	)

	before = added[player] or 0
	setSpeed(1)
	RoundService.endRound(id, "Test")
	waitState("Results")
	task.wait(3)
	local results = (added[player] or 0) - before
	waitState("Waiting", 30)
	task.wait(Players.RespawnTime + 1)
	local waiting = (added[player] or 0) - before - results
	setSpeed(1)
	setMinPlayers(1)
	waitState("Intermission")
	setMinPlayers(1)
	task.wait(Players.RespawnTime + 1)
	local intermission = (added[player] or 0) - before - results - waiting
	-- No character until the round is over, then one, in the lobby.
	local lobby = inLobby(player)
	check(
		"AC4",
		playing == 0
			and results == 0
			and waiting == 1
			and intermission == 0
			and PlayerState.getStatus(player) == "Lobby"
			and lobby,
		`CharacterAdded: Playing {playing}, Results {results}, Waiting {waiting}, Intermission {intermission}, in the lobby {lobby}`
	)

	-- The next Preparing brings the player back.
	setSpeed(60)
	waitState("Preparing", 30)
	local nextId = RoundState.getId()
	setSpeed(1)
	setMinPlayers(HELD)
	waitState("Playing", 30)
	check(
		"back next round",
		within(5, function()
			return inRound(player, nextId) and PlayerState.getStatus(player) == "Alive"
		end),
		`status {PlayerState.getStatus(player)}`
	)
	finish()
end

local function deaths()
	for _, way in { "server death", "client reset" } do
		local player = players()[1]
		local id = begin()
		waitFor("every round character", 30, function()
			return everyoneIn(id)
		end)
		task.wait(0.5)
		local before = added[player] or 0
		if way == "server death" then
			((player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0
		else
			ask:InvokeClient(player, "reset")
		end
		local out = within(5, function()
			return PlayerState.getStatus(player) == "Spectating"
		end)
		task.wait(Players.RespawnTime + 1)
		local count = (added[player] or 0) - before
		check(
			`{way} in the round`,
			out and count == 0,
			`status {PlayerState.getStatus(player)}, {count} new characters`
		)
		if RoundState.getState() == "Playing" then
			finish()
		else
			setSpeed(60)
			waitState("Waiting")
		end
	end

	local player = players()[1]
	-- Through a round, so that the waiting character is one that was moved to the lobby.
	begin()
	task.wait(1)
	finish()
	waitFor("a waiting character", 20, function()
		return rootOf(player) ~= nil
	end)
	task.wait(1)
	local old = player.Character :: Model
	local died = os.clock();
	(old:FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0
	local back = within(20, function()
		return player.Character ~= old and rootOf(player) ~= nil
	end)
	check("death while waiting", back, string.format("new character after %.2f s", os.clock() - died))

	task.wait(1)
	old = player.Character :: Model
	old:Destroy()
	back = within(20, function()
		return player.Character ~= old and rootOf(player) ~= nil
	end)
	check("removed while waiting", back, `new character: {back}`)
end

-- tag: the parts a fallen player is put back on.
local function fallTest(player: Player, name: string, tag: string)
	local root = rootOf(player) :: BasePart
	local character = player.Character :: Model
	local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
	local from = Vector3.new(root.Position.X, -30, root.Position.Z)
	local nearest, nearestDistance = nil, math.huge
	for _, point in tagged(tag) do
		local apart = flatDistance(point.Position, from)
		if apart < nearestDistance then
			nearest, nearestDistance = point, apart
		end
	end
	local point = nearest :: BasePart
	local started = os.clock()
	character:PivotTo(CFrame.new(from))
	local recovered = within(10, function()
		return root.Position.Y > 0 and flatDistance(root.Position, point.Position) < 2
	end)
	local took = os.clock() - started
	task.wait(1)
	check(
		name,
		recovered
			and took >= GameConfig.Spawn.FallReturnTime - 0.1
			and player.Character == character
			and humanoid.Health > 0
			and not root.Anchored
			and root.Position.Y > 0
			and root.Position.Y < 8,
		string.format(
			"back at %s after %.2f s, height %.2f, anchored %s",
			point.Name,
			took,
			root.Position.Y,
			tostring(root.Anchored)
		)
	)
end

local function falls()
	local player = players()[1]
	waitState("Waiting")
	waitFor("a waiting character", 20, function()
		return rootOf(player) ~= nil
	end)
	task.wait(1)
	fallTest(player, "fall while waiting", "LobbySpawn")
	local id = begin()
	waitFor("every round character", 30, function()
		return everyoneIn(id)
	end)
	task.wait(0.5)
	fallTest(player, "fall in the round", "LastSafePoint")
	finish()
end

local function countWarnings(pattern: string): number
	local count = 0
	for _, warning in warnings do
		if string.find(warning, pattern, 1, true) then
			count += 1
		end
	end
	return count
end

-- Others in the round who are placed and free to move.
local function othersFree(player: Player, id: number): number
	local count = 0
	for _, other in players() do
		local root = rootOf(other)
		if other ~= player and inRound(other, id) and root and not root.Anchored then
			count += 1
		end
	end
	return count
end

local function retried(name: string, way: string, earliest: number, latest: number)
	local player = players()[1]
	local warned = countWarnings("did not load in two tries")
	task.wait(2)
	breakWay = way
	breakLoads[player] = 1
	local started = 0
	local id, preparing = begin(function()
		started = os.clock()
	end)
	local others = othersFree(player, id)
	local joined = within(15, function()
		return inRound(player, id)
	end)
	local after = os.clock() - started
	task.wait(1)
	local root = rootOf(player)
	local spot = spotUnder(player)
	-- The client reports a moment after its character arrives.
	within(5, function()
		return views[player] ~= nil and views[player][player.Character :: Model] ~= nil
	end)
	local view = player.Character and views[player] and views[player][player.Character :: Model]
	check(
		name,
		joined
			and others == #players() - 1
			and after >= earliest
			and after <= latest
			and root ~= nil
			and not root.Anchored
			and spot ~= nil
			and view ~= nil
			and view.clear >= 10
			and view.angle < 5
			and PlayerState.getStatus(player) == "Alive"
			and countWarnings("did not load in two tries") == warned,
		string.format(
			"Preparing %.2f s, %d others free, joined after %.2f s at %s, camera %s",
			preparing,
			others,
			after,
			if spot then spot.Name else "no spot",
			if view then string.format("%.1f degrees off, %.0f studs clear", view.angle, view.clear) else "unseen"
		)
	)
	finish()
end

local function givenUp(name: string, way: string, earliest: number, latest: number)
	local player = players()[1]
	local warned = countWarnings("did not load in two tries")
	task.wait(2)
	breakWay = way
	breakLoads[player] = 2
	local started = 0
	begin(function()
		started = os.clock()
	end)
	local out = within(25, function()
		return PlayerState.getStatus(player) == "Spectating"
	end)
	local after = os.clock() - started
	task.wait(2)
	check(
		name,
		out
			and after >= earliest
			and after <= latest
			and rootOf(player) == nil
			and breakLoads[player] == 0
			and countWarnings("did not load in two tries") == warned + 1,
		string.format("Spectating after %.2f s, character %s", after, tostring(rootOf(player) ~= nil))
	)
	breakLoads[player] = 0
	finish()
end

-- Preparing is held for as long as the first try, so a second try runs into Playing. The round
-- ending then must stop it.
local function roundEndsFirst()
	local player = players()[1]
	-- A round has to pass after the last test, for its loads to finish.
	begin()
	task.wait(1)
	finish()
	task.wait(2)
	breakWay = "hang"
	breakLoads[player] = 2
	local warned = countWarnings("did not load in two tries")
	local id = begin()
	task.wait(1)
	local trying = PlayerState.getStatus(player) == "Alive" and not inRound(player, id)
	finish()
	task.wait(GameConfig.Spawn.LoadTimeout + 2)
	breakLoads[player] = 0
	check(
		"round ends during the second try",
		trying
			and countWarnings("did not load in two tries") == warned
			and PlayerState.getStatus(player) == "Lobby"
			and rootOf(player) ~= nil,
		`still trying at the end {trying}, status {PlayerState.getStatus(player)}, waiting character {rootOf(player) ~= nil}`
	)
end

-- A load that was given up on can finish late and replace a round character.
local function strayCharacter()
	local player = players()[1]
	local id = begin()
	waitFor("every round character", 30, function()
		return everyoneIn(id)
	end)
	task.wait(1)
	local spot = spotUnder(player)
	local old = player.Character
	player:LoadCharacterAsync()
	local placed = within(10, function()
		return player.Character ~= old and inRound(player, id) and spotUnder(player) == spot
	end)
	task.wait(1)
	check(
		"stray character",
		placed and PlayerState.getStatus(player) == "Alive",
		`placed back at {spot and spot.Name}: {placed}, status {PlayerState.getStatus(player)}`
	)
	finish()
end

local function failedLoads()
	retried("first try errors", "error", 0, 5)
	retried("first try hangs", "hang", 9.5, 20.5)
	givenUp("both tries error", "error", 0, 5)
	givenUp("both tries hang", "hang", 19, 22)
	roundEndsFirst()
	strayCharacter()
end

local function hangingSystem()
	hang = true
	local id, preparing = begin()
	hang = false
	check(
		"holding system hangs",
		preparing >= GameConfig.Spawn.LoadTimeout - 0.2
			and preparing <= GameConfig.Spawn.LoadTimeout + 1
			and everyoneIn(id),
		string.format("Preparing lasted %.2f s, then Playing", preparing)
	)
	finish()
	check(
		"hung start is cancelled",
		hung ~= nil and coroutine.status(hung) == "dead",
		`thread {hung and coroutine.status(hung)}`
	)
end

local function joiner()
	-- A server holds 6 players and the lobby has 6 pads, so a seventh would share a pad and be pushed off.
	if #players() >= 6 then
		local leaving = players()[1]
		leaving:Kick("test")
		waitFor("a free place", 30, function()
			return leaving.Parent == nil
		end)
	end
	local known = {}
	for _, player in players() do
		known[player] = true
	end
	local id = begin()
	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	local new: Player? = nil
	if ok then
		within(60, function()
			for _, player in players() do
				if not known[player] and ready[player] then
					new = player
				end
			end
			return new ~= nil
		end)
	end
	if not new then
		skip("joiner mid-round", if ok then "no new client within 60 s" else `could not add a player ({err})`)
		finish()
		return
	end
	local other = new :: Player
	-- A lobby character at once, and no part in the round.
	local function waiting(): boolean
		return inLobby(other)
			and PlayerState.getStatus(other) == "Lobby"
			and PlayerState.getRole(other) == "None"
			and not inRound(other, id)
	end
	local playing = within(20, waiting) and RoundState.getId() == id
	setSpeed(1)
	RoundService.endRound(id, "Test")
	task.wait(3)
	local results = waiting() and RoundState.getState() == "Results"
	local character = other.Character
	waitState("Waiting", 30)
	task.wait(1)
	local still, same = waiting(), other.Character == character
	check(
		"joiner mid-round",
		playing and results and still and same,
		`in the lobby in Playing {playing}, in Results {results}, after {still}, same character {same}`
	)
end

local function leaver()
	if #players() < 2 then
		skip("leaves while loading", "needs two players")
		return
	end
	local player = players()[1]
	local remaining = #players() - 1
	task.wait(1)
	-- Still loading when they go.
	breakWay = "hang"
	breakLoads[player] = 1
	local id, preparing = begin(function()
		task.wait(0.5)
		player:Kick("test")
	end)
	task.wait(1)
	local good = 0
	for _, other in players() do
		local root = rootOf(other)
		if inRound(other, id) and root and not root.Anchored then
			good += 1
		end
	end
	check(
		"leaves while loading",
		player.Parent == nil and good == remaining and preparing < GameConfig.Spawn.LoadTimeout - 2,
		string.format("%d of %d others in and free, Preparing %.2f s", good, remaining, preparing)
	)
	finish()
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	waitFor(`{wantedPlayers} clients`, 180, function()
		local count = 0
		for _, player in players() do
			if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
				count += 1
			end
		end
		return count >= wantedPlayers
	end)
	say(`{#players()} clients`)

	waitingRoom()
	zoneRounds()
	chaserSight()
	caught()
	deaths()
	falls()
	failedLoads()
	hangingSystem()
	joiner()
	leaver()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`{#warnings} warnings: {table.concat(warnings, " | ")}`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if type(args) == "table" and args.name == "SpawnTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
