-- Gives each round one Chaser and makes everyone else a Student. Roles are picked as Preparing
-- starts and picked again if the Chaser is lost before Playing. The server alone decides: clients
-- only read the Role attribute. Status belongs to SpawnService.
--
-- Studio only, ignored by the published game:
--   ForceRole on a Player, "Chaser" or "Student", from the next Preparing until cleared.
--   RoundAutoRoles = false on Workspace turns this service off, for tests that set roles.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ChaserTurns = require(script.Parent.Parent.ChaserTurns)
local PlayerState = require(script.Parent.PlayerState)
local RoundService = require(script.Parent.RoundService)
local RoundState = require(script.Parent.RoundState)
local SpawnService = require(script.Parent.SpawnService)

local RoleService = {}

local random = Random.new()
local turns = ChaserTurns.new(function(min, max)
	return random:NextInteger(min, max)
end)
-- This round's Chaser, or nil.
local chaser: Player? = nil

local function enabled(): boolean
	return not (RunService:IsStudio() and Workspace:GetAttribute("RoundAutoRoles") == false)
end

local function forcedRoles(players: { Player }): { [number]: ChaserTurns.Forced }
	local forced: { [number]: ChaserTurns.Forced } = {}
	if RunService:IsStudio() then
		for _, player in players do
			local role = player:GetAttribute("ForceRole")
			if role == "Chaser" or role == "Student" then
				forced[player.UserId] = role
			end
		end
	end
	return forced
end

local function choose(players: { Player }): Player?
	local ids, byId = {}, {}
	for _, player in players do
		table.insert(ids, player.UserId)
		byId[player.UserId] = player
	end
	local id = turns.choose(ids, forcedRoles(players))
	return if id then byId[id] else nil
end

local function chaserIsIn(): boolean
	return chaser ~= nil and chaser.Parent == Players and PlayerState.getStatus(chaser) ~= "Spectating"
end

local function pick()
	chaser = nil
	local players = {}
	for _, player in Players:GetPlayers() do
		if player.Presence == Enum.PlayerPresence.Connected then
			table.insert(players, player)
		end
	end
	chaser = choose(players)
	for _, player in players do
		PlayerState.setRole(player, if player == chaser then "Chaser" else "Student")
	end
	if not chaser and #players > 0 then
		warn("Everyone is forced to Student, so this round has no Chaser")
	end
end

-- Replaces a Chaser who left, died or did not load. With nobody to take over, nothing changes.
local function ensureChaser()
	if chaserIsIn() then
		return
	end
	local left = chaser ~= nil and chaser.Parent ~= Players
	local players = {}
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) == "Student" and PlayerState.getStatus(player) == "Alive" then
			table.insert(players, player)
		end
	end
	local new = choose(players)
	if not new then
		return
	end
	if chaser and chaser.Parent == Players then
		PlayerState.setRole(chaser, "None")
	end
	chaser = new
	PlayerState.setRole(new, "Chaser")
	SpawnService.respawn(new, left)
end

local function startRound(roundId: number)
	if not enabled() then
		return
	end
	-- Before anything yields, so that SpawnService reads the roles.
	pick()
	-- Polled, so that it does not matter when PlayerRemoving arrives.
	while true do
		RunService.Heartbeat:Wait()
		if RoundState.getState() ~= "Preparing" or RoundState.getId() ~= roundId then
			return
		end
		ensureChaser()
	end
end

local function cleanupRound(_roundId: number)
	if not enabled() then
		return
	end
	chaser = nil
	for _, player in Players:GetPlayers() do
		PlayerState.setRole(player, "None")
	end
end

-- The last check before Playing. A turn counts from here, so someone who leaves in Preparing is not
-- charged one, and the turn counts need no leave step. A Chaser replaced in the last moments has no
-- character yet, so Playing waits for it, until RoundService says this is the last time it asks.
local function beforePlaying(_roundId: number, last: boolean): boolean
	if not enabled() then
		return true
	end
	ensureChaser()
	if SpawnService.isPending() and not last then
		return false
	end
	if chaser and chaserIsIn() then
		turns.record(chaser.UserId)
	end
	return true
end

local function onPlayerAdded(player: Player)
	local others = {}
	for _, other in Players:GetPlayers() do
		if other ~= player then
			table.insert(others, other.UserId)
		end
	end
	turns.join(player.UserId, others)
end

-- Must start before SpawnService, so that its round system runs first.
function RoleService.start()
	RoundService.register("Roles", startRound, cleanupRound)
	RoundService.setBeforePlaying(beforePlaying)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return RoleService
