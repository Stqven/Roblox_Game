-- Loads and places every character, because the game turns automatic spawning off.
--
-- In a round, each player in it gets a character in one Student zone, anchored until Playing. A
-- player with the role Chaser gets a Chaser point instead. A player with the status Lobby gets a
-- character on a LobbySpawn pad in any state, so someone who joins while a round is on waits there.
-- Survivors stay in the school for Results, then the same character is moved to the lobby. A
-- Spectating player gets no character until then.
--
-- A character with the attribute SpawnLook should start the camera looking that way, and one with
-- SpawnRound belongs to that round. Its client then sends SpawnReady.
--
-- A map with no LobbySpawn pads uses StudentSpawn instead. One with neither, like the movement gym,
-- uses its own spawn and nothing is placed.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PlayerState = require(script.Parent.PlayerState)
local RemoteGuard = require(script.Parent.RemoteGuard)
local RoundService = require(script.Parent.RoundService)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local SpawnService = {}

-- Below this a character has fallen out of the map. The baseplate's underside is at -16.
local FALL_HEIGHT = -20
SpawnService.FALL_HEIGHT = FALL_HEIGHT
-- The most a Chaser who leaves may delay Playing past its scheduled start. Real time.
local LEAVE_DELAY = 1 -- s

-- One call to LoadCharacterAsync. It can't be cancelled, so it may finish after it stopped mattering.
type Load = { startedAt: number, done: boolean, ok: boolean }

type Record = {
	-- The one thread giving this player a character, if any.
	job: thread?,
	load: Load?,
	-- This round's pad or Chaser point.
	spot: BasePart?,
	-- Whether the round is still waiting for this player.
	pending: boolean,
	-- When the round stops waiting, on the clock of Workspace:GetServerTimeNow(). Only for someone
	-- who took over from a Chaser who left.
	cutoff: number?,
	-- The character being watched for death, removal and falling.
	character: Model?,
	connections: { RBXScriptConnection },
	fall: thread?,
}

local records: { [Player]: Record } = {}
local random = Random.new()
-- Zones still to play before the next shuffle.
local zoneBag: { number } = {}
local lastZone: number? = nil
-- The one cutoff of this round, so that a second Chaser leaving adds no more.
local leaveCutoff: number? = nil
local lobbyTurn = 0

local function tagged(tag: string): { BasePart }
	local found = {}
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
			table.insert(found, instance)
		end
	end
	return found
end

local function lobbyPads(): { BasePart }
	return tagged("LobbySpawn")
end

-- The pads in turn, or nil on a map with none to wait on.
local function waitingPad(): BasePart?
	local pads = lobbyPads()
	if #pads == 0 then
		pads = tagged("StudentSpawn")
	end
	if #pads == 0 then
		return nil
	end
	table.sort(pads, function(a: BasePart, b: BasePart)
		return a.Name < b.Name
	end)
	lobbyTurn = lobbyTurn % #pads + 1
	return pads[lobbyTurn]
end

local function shuffle<T>(list: { T }): { T }
	random:Shuffle(list)
	return list
end

local function recordFor(player: Player): Record
	local record = records[player]
	if not record then
		local created: Record = { pending = false, connections = {} }
		records[player] = created
		return created
	end
	return record
end

local function rootOf(character: Model?): BasePart?
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isAlive(character: Model?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return rootOf(character) ~= nil and (not humanoid or humanoid.Health > 0)
end

-- Stands the character on the floor under the spot, facing the way the spot does.
local function place(character: Model, root: BasePart, spot: BasePart)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	-- An R6 character has no HipHeight: its legs are 2 studs.
	local legs = if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else 2
	local floor = spot.Position.Y - spot.Size.Y / 2
	local position = Vector3.new(spot.Position.X, floor + legs + root.Size.Y / 2, spot.Position.Z)
	local look = (spot.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(CFrame.lookAlong(position, look))
	character:SetAttribute("SpawnLook", look)
end

local function unwatch(record: Record)
	for _, connection in record.connections do
		connection:Disconnect()
	end
	table.clear(record.connections)
	record.character = nil
end

local function stopFall(record: Record)
	local fall = record.fall
	if fall then
		record.fall = nil
		task.cancel(fall)
		local root = rootOf(record.character)
		if root then
			root.Anchored = false
		end
	end
end

local function stopJob(record: Record)
	local job = record.job
	record.job = nil
	record.pending = false
	if job and job ~= coroutine.running() then
		task.cancel(job)
	end
end

local startWaiting: (player: Player, delay: number) -> ()
local watch: (player: Player, record: Record, character: Model) -> ()

-- A load that was given up on can finish late and replace a good character, so whatever replaced
-- the watched one is stood where the player should be.
local function adopt(player: Player, record: Record, character: Model)
	local spot = record.spot
	local deadline = os.clock() + GameConfig.Spawn.LoadTimeout
	while player.Character == character and not rootOf(character) and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	local root = rootOf(character)
	-- A job, or a new round, has taken over.
	if player.Character ~= character or not root or record.job or record.spot ~= spot then
		return
	end
	if PlayerState.getStatus(player) == "Spectating" then
		return
	end
	local point: BasePart? = spot or player.RespawnLocation
	if point then
		place(character, root, point)
	end
	if spot then
		root.Anchored = RoundState.getState() == "Preparing"
		character:SetAttribute("SpawnRound", RoundState.getId())
	end
	watch(player, record, character)
end

-- The watched character died or was removed.
local function onLost(player: Player, record: Record, character: Model)
	if record.character ~= character then
		return
	end
	stopFall(record)
	unwatch(record)
	if not player.Parent then
		return
	end

	local current = player.Character
	if current and current ~= character then
		task.spawn(adopt, player, record, current)
		return
	end
	if PlayerState.getStatus(player) == "Spectating" then
		return
	end
	local state = RoundState.getState()
	if record.spot and (state == "Preparing" or state == "Playing") then
		-- Dying or resetting without being caught is out until the next round.
		record.spot = nil
		record.pending = false
		PlayerState.setStatus(player, "Spectating")
	else
		startWaiting(player, Players.RespawnTime)
	end
end

function watch(player: Player, record: Record, character: Model)
	unwatch(record)
	record.character = character
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		table.insert(
			record.connections,
			humanoid.Died:Connect(function()
				onLost(player, record, character)
			end)
		)
	end
	table.insert(
		record.connections,
		character.AncestryChanged:Connect(function()
			if not character:IsDescendantOf(Workspace) then
				-- Later, when the engine has finished and any replacement is in place.
				task.defer(onLost, player, record, character)
			end
		end)
	)
	if not isAlive(character) then
		task.defer(onLost, player, record, character)
	end
end

-- Calls LoadCharacterAsync on its own thread, because it may hang.
local function startLoad(player: Player, record: Record, spot: BasePart?): Load
	local load: Load = { startedAt = os.clock(), done = false, ok = false }
	record.load = load
	if spot then
		if spot:IsA("SpawnLocation") then
			player.RespawnLocation = spot
		end
		task.spawn(function()
			pcall(function()
				player:RequestStreamAroundAsync(spot.Position, GameConfig.Spawn.LoadTimeout)
			end)
		end)
	end
	task.spawn(function()
		local ok, err = pcall(function()
			player:LoadCharacterAsync()
		end)
		load.ok = ok
		load.done = true
		if not ok and player.Parent then
			warn(`Loading a character for {player.Name} failed: {err}`)
		end
	end)
	return load
end

-- One try. Returns the root part of the new character, or nil on an error or at the deadline.
local function try(player: Player, record: Record, spot: BasePart?, deadline: number): BasePart?
	-- Only one load at a time, unless the one running has hung.
	local running = record.load
	while running and not running.done and os.clock() - running.startedAt < GameConfig.Spawn.LoadTimeout do
		if os.clock() >= deadline then
			return nil
		end
		RunService.Heartbeat:Wait()
	end

	local load = startLoad(player, record, spot)
	while os.clock() < deadline do
		if load.done then
			local character = player.Character
			local root = rootOf(character)
			if not load.ok then
				return nil
			elseif root then
				return root
			elseif character and character:IsDescendantOf(Workspace) then
				-- In the world with no root part, it will not get one.
				return nil
			end
		end
		RunService.Heartbeat:Wait()
	end
	return nil
end

-- Moves a survivor's character from the school to the lobby, without loading it again. On a map with
-- no lobby it stays where it is.
local function toLobby(player: Player, record: Record, character: Model)
	local root = rootOf(character)
	if not root or #lobbyPads() == 0 then
		return
	end
	local pad = waitingPad() :: BasePart
	stopFall(record)
	if pad:IsA("SpawnLocation") then
		-- For a late load that replaces this character.
		player.RespawnLocation = pad
	end
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(pad.Position, GameConfig.Spawn.LoadTimeout)
		end)
	end)
	character:SetAttribute("SpawnRound", nil)
	root.Anchored = false
	place(character, root, pad)
end

-- Gives a player who is waiting a character in the lobby, or moves the one they have there.
function startWaiting(player: Player, delay: number)
	local record = recordFor(player)
	local function wanted(): boolean
		local state = RoundState.getState()
		local status = PlayerState.getStatus(player)
		local between = state == "Waiting" or state == "Intermission"
		return player.Parent ~= nil
			and player.Presence == Enum.PlayerPresence.Connected
			and status ~= "Spectating"
			and (status == "Lobby" or between)
	end
	if record.job or not wanted() then
		return
	end
	local current = player.Character
	if current and isAlive(current) then
		if record.character ~= current then
			watch(player, record, current)
		end
		if current:GetAttribute("SpawnRound") and PlayerState.getStatus(player) == "Lobby" then
			toLobby(player, record, current)
		end
		return
	end

	record.job = task.spawn(function()
		task.wait(delay)
		while wanted() do
			local spot = waitingPad()
			unwatch(record)
			local root = try(player, record, spot, os.clock() + GameConfig.Spawn.LoadTimeout)
			local character = player.Character
			if root and character and wanted() then
				if spot then
					place(character, root, spot)
				end
				record.job = nil
				watch(player, record, character)
				return
			end
			task.wait(Players.RespawnTime)
		end
		record.job = nil
	end)
end

-- Gives a player in the round their character, with a second try if the first fails.
local function roundJob(player: Player, record: Record, spot: BasePart, roundId: number)
	local function wanted(): boolean
		local state = RoundState.getState()
		return player.Parent ~= nil
			and roundId == RoundState.getId()
			and (state == "Preparing" or state == "Playing")
			and PlayerState.getStatus(player) ~= "Spectating"
	end

	local root = try(player, record, spot, os.clock() + GameConfig.Spawn.LoadTimeout)
	if not root and wanted() then
		root = try(player, record, spot, os.clock() + GameConfig.Spawn.LoadTimeout)
	end
	local character = player.Character
	record.job = nil
	if not wanted() then
		record.pending = false
		return
	end
	if not root or not character then
		record.spot = nil
		record.pending = false
		PlayerState.setStatus(player, "Spectating")
		if character then
			character:Destroy()
		end
		warn(`{player.Name} did not load in two tries, so is Spectating this round`)
		return
	end

	place(character, root, spot)
	root.Anchored = RoundState.getState() == "Preparing"
	-- Last, so the client has the rest when this arrives.
	character:SetAttribute("SpawnRound", roundId)
	watch(player, record, character)
end

local function nextZone(zones: { number }): number
	if #zoneBag == 0 then
		zoneBag = shuffle(table.clone(zones))
		-- The last entry is played first.
		if #zoneBag > 1 and zoneBag[#zoneBag] == lastZone then
			zoneBag[1], zoneBag[#zoneBag] = zoneBag[#zoneBag], zoneBag[1]
		end
	end
	local zone = table.remove(zoneBag) :: number
	lastZone = zone
	return zone
end

-- Whether the walls hide one spot from the other at eye height.
local function wallBetween(a: BasePart, b: BasePart): boolean
	local map = Workspace:FindFirstChild("Map")
	local walls = map and map:FindFirstChild("Walls")
	if not walls then
		return false
	end
	local function eye(spot: BasePart): Vector3
		local up = GameConfig.View.StandEyeHeight - spot.Size.Y / 2
		return spot.Position + Vector3.new(0, up, 0)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { walls }
	return Workspace:Raycast(eye(a), eye(b) - eye(a), params) ~= nil
end

-- A Chaser point far from every used pad and hidden from all of them, or else the farthest.
local function chaserPoint(points: { BasePart }, used: { BasePart }): BasePart
	local passing = {}
	local farthest, farthestDistance = points[1], -1
	for _, point in points do
		local nearest, hidden = math.huge, true
		for _, pad in used do
			nearest = math.min(nearest, (point.Position - pad.Position).Magnitude)
			hidden = hidden and wallBetween(point, pad)
		end
		if nearest >= GameConfig.Spawn.ChaserDistance and hidden then
			table.insert(passing, point)
		end
		if nearest > farthestDistance then
			farthest, farthestDistance = point, nearest
		end
	end
	if #passing > 0 then
		return passing[random:NextInteger(1, #passing)]
	end
	warn("No Chaser point is far from and hidden from every used pad, so the farthest is used")
	return farthest
end

-- Picks this round's zone and gives each player a spot in it.
local function chooseSpots(players: { Player }): { [Player]: BasePart }
	local byZone: { [number]: { BasePart } } = {}
	local zones = {}
	for _, pad in tagged("StudentSpawn") do
		local zone = pad:GetAttribute("Zone")
		if type(zone) == "number" then
			if not byZone[zone] then
				byZone[zone] = {}
				table.insert(zones, zone)
			end
			table.insert(byZone[zone], pad)
		end
	end
	local spots: { [Player]: BasePart } = {}
	if #zones == 0 then
		return spots
	end
	table.sort(zones)
	local pads = shuffle(byZone[nextZone(zones)])
	local points = tagged("ChaserSpawn")

	local used: { BasePart } = {}
	local others: { Player } = {}
	local chasers: { Player } = {}
	for _, player in players do
		if PlayerState.getRole(player) == "Chaser" and #points > 0 then
			table.insert(chasers, player)
		elseif #used < #pads then
			table.insert(used, pads[#used + 1])
			spots[player] = used[#used]
		else
			table.insert(others, player)
		end
	end
	-- A zone has fewer pads than a full server, so anyone left over takes a Chaser point too.
	for _, list in { chasers, others } do
		for _, player in list do
			spots[player] = if #points > 0 then chaserPoint(points, used) else pads[1]
		end
	end
	return spots
end

-- Whether anyone in the round is still waiting for their character.
function SpawnService.isPending(): boolean
	for player, record in records do
		local cutoff = record.cutoff
		local late = cutoff ~= nil and Workspace:GetServerTimeNow() >= cutoff
		if record.pending and not late and PlayerState.getStatus(player) ~= "Spectating" then
			return true
		end
	end
	return false
end

local function startRound(roundId: number)
	leaveCutoff = nil
	local players = {}
	for _, player in Players:GetPlayers() do
		if player.Presence == Enum.PlayerPresence.Connected then
			table.insert(players, player)
		end
	end
	local spots = chooseSpots(players)

	for _, player in players do
		local record = recordFor(player)
		stopJob(record)
		stopFall(record)
		unwatch(record)
		record.spot = spots[player]
		record.pending = record.spot ~= nil
		record.cutoff = nil
		PlayerState.setStatus(player, "Alive")
	end
	for player, spot in spots do
		local record = recordFor(player)
		-- Deferred, so the job is recorded before it can finish.
		record.job = task.defer(roundJob, player, record, spot, roundId)
	end

	-- RoundService holds Preparing while this runs, and limits how long. It runs to the end of
	-- Preparing even when everyone is ready, so that a respawn made late in it is waited for too.
	local deadline = os.clock() + GameConfig.Spawn.LoadTimeout
	local function preparing(): boolean
		return RoundState.getState() == "Preparing" and Workspace:GetServerTimeNow() < RoundState.getEndTime()
	end
	while (SpawnService.isPending() or preparing()) and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
end

local function cleanupRound(_roundId: number)
	for player, record in records do
		-- Only round jobs: a lobby player's job must finish.
		if record.spot then
			stopJob(record)
		end
		record.pending = false
		stopFall(record)
		record.spot = nil
		local root = rootOf(record.character)
		if root then
			root.Anchored = false
		end
		local status = PlayerState.getStatus(player)
		if status ~= "Lobby" then
			PlayerState.setStatus(player, "Lobby")
		end
	end
end

-- Loads a player in the round again, at a Chaser point, when they are made the Chaser during
-- Preparing. A new character, so that the camera is turned to face the new way. chaserLeft is true if
-- the old Chaser left the game: the round then waits only LEAVE_DELAY, and Playing may begin before
-- this player has arrived. Does not yield.
function SpawnService.respawn(player: Player, chaserLeft: boolean)
	local points = tagged("ChaserSpawn")
	if RoundState.getState() ~= "Preparing" or #points == 0 then
		return
	end
	local used = {}
	for other, record in records do
		local spot = record.spot
		if other ~= player and spot and CollectionService:HasTag(spot, "StudentSpawn") then
			table.insert(used, spot)
		end
	end
	local record = recordFor(player)
	stopJob(record)
	stopFall(record)
	unwatch(record)
	local spot = chaserPoint(points, used)
	record.spot = spot
	record.pending = true
	record.cutoff = nil
	if chaserLeft then
		leaveCutoff = leaveCutoff or math.max(Workspace:GetServerTimeNow(), RoundState.getEndTime()) + LEAVE_DELAY
		record.cutoff = leaveCutoff
		-- Playing may begin without her, and her old body must not stand among the Students as the
		-- Chaser.
		if player.Character then
			player.Character:Destroy()
		end
	end
	-- Deferred, so the job is recorded before it can finish.
	record.job = task.defer(roundJob, player, record, spot, RoundState.getId())
end

-- Everyone in the round can move from the same moment.
local function release()
	for _, record in records do
		local root = rootOf(record.character)
		if root and not record.fall then
			root.Anchored = false
		end
	end
end

local function onStateChanged()
	local state = RoundState.getState()
	if state == "Playing" then
		release()
	elseif state == "Results" then
		-- Nobody stays frozen, whatever happened in Playing.
		release()
		-- A second try is not worth finishing once the round has ended.
		for _, record in records do
			if record.spot then
				stopJob(record)
			end
		end
	elseif state == "Waiting" or state == "Intermission" then
		for _, player in Players:GetPlayers() do
			startWaiting(player, 0)
		end
	end
end

local function nearestSafePoint(position: Vector3): BasePart?
	local nearest, nearestDistance = nil, math.huge
	for _, point in tagged("LastSafePoint") do
		local apart = (point.Position - position) * Vector3.new(1, 0, 1)
		if apart.Magnitude < nearestDistance then
			nearest, nearestDistance = point, apart.Magnitude
		end
	end
	return nearest
end

local function nearestLobbyPad(position: Vector3): BasePart?
	local nearest, nearestDistance = nil, math.huge
	for _, pad in lobbyPads() do
		local apart = (pad.Position - position).Magnitude
		if apart < nearestDistance then
			nearest, nearestDistance = pad, apart
		end
	end
	return nearest
end

local function checkFalls()
	for player, record in records do
		local character = record.character
		local root = rootOf(character)
		if record.fall or not character or not root or root.Position.Y >= FALL_HEIGHT then
			continue
		end
		local status = PlayerState.getStatus(player)
		-- Waiting players are recovered too, back to the lobby.
		local lobby = if status == "Lobby" then nearestLobbyPad(root.Position) else nil
		local point = lobby or nearestSafePoint(root.Position)
		if not point or (status ~= "Alive" and status ~= "Lobby") then
			continue
		end
		root.Anchored = true
		record.fall = task.delay(GameConfig.Spawn.FallReturnTime, function()
			record.fall = nil
			if record.character == character and PlayerState.getStatus(player) == status then
				place(character, root, point)
				-- Someone in the lobby is never held for the countdown.
				root.Anchored = RoundState.getState() == "Preparing" and status ~= "Lobby"
			end
		end)
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		-- A caught player must not come back before the next round.
		local deadline = os.clock() + GameConfig.Spawn.LoadTimeout
		while not character.Parent and player.Character == character and os.clock() < deadline do
			RunService.Heartbeat:Wait()
		end
		if PlayerState.getStatus(player) == "Spectating" then
			character:Destroy()
		end
	end)
	player:GetPropertyChangedSignal("Presence"):Connect(function()
		startWaiting(player, 0)
	end)
	startWaiting(player, 0)
end

local function onPlayerRemoving(player: Player)
	local record = records[player]
	if record then
		stopJob(record)
		stopFall(record)
		unwatch(record)
		records[player] = nil
	end
end

function SpawnService.start()
	RoundService.register("Spawn", startRound, cleanupRound, true)

	-- Counts once, and only from a player the round is waiting for.
	RemoteGuard.handle("SpawnReady", function(player)
		local record = records[player]
		if record and record.pending and record.character and record.character == player.Character then
			record.pending = false
		end
	end)

	ReplicatedStorage:WaitForChild("RoundState"):GetAttributeChangedSignal("State"):Connect(onStateChanged)
	RunService.Heartbeat:Connect(checkFalls)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return SpawnService
