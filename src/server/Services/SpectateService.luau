-- Decides who each Spectating player watches, and publishes it as Watching on their Player. It picks
-- someone at once, moves on when that Student is thrown or leaves, and takes requests for another.
--
-- A caught player has no character, so the world would not be loaded for them anywhere. Their
-- ReplicationFocus is put on whom they watch, and given back when they are no longer Spectating.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PlayerState = require(script.Parent.PlayerState)
local RemoteGuard = require(script.Parent.RemoteGuard)
local RoundState = require(script.Parent.RoundState)
local Spectating = require(ReplicatedStorage.Shared.Spectating)

local SpectateService = {}

-- Everyone whose focus this service has set, and to what.
local focused: { [Player]: BasePart | false } = {}

-- Someone in the server with that id. The id may come from a client, so it is only compared.
local function find(userId: number?): Player?
	if userId then
		for _, player in Players:GetPlayers() do
			if player.UserId == userId then
				return player
			end
		end
	end
	return nil
end

local function canStart(watcher: Player, target: Player): boolean
	return target ~= watcher and Spectating.canStart(PlayerState.getRole(target), PlayerState.getStatus(target))
end

local function canKeep(watcher: Player, target: Player): boolean
	return target ~= watcher
		and Spectating.canKeep(
			PlayerState.getRole(target),
			PlayerState.getStatus(target),
			PlayerState.getThrown(target)
		)
end

local function another(watcher: Player, current: number?): Player?
	local ids = {}
	for _, player in Players:GetPlayers() do
		if canStart(watcher, player) then
			table.insert(ids, player.UserId)
		end
	end
	return find(Spectating.pick(ids, current, 1))
end

local function setFocus(watcher: Player, target: Player?)
	local character = target and target.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local part: BasePart? = nil
	if root and root:IsA("BasePart") and root:IsDescendantOf(game) then
		part = root
	else
		part = Spectating.restPoint()
	end
	if focused[watcher] ~= (part or false) then
		focused[watcher] = part or false
		watcher.ReplicationFocus = part
	end
end

local function update(watcher: Player)
	if PlayerState.getStatus(watcher) ~= "Spectating" then
		if focused[watcher] ~= nil then
			focused[watcher] = nil
			watcher.ReplicationFocus = nil
			PlayerState.setWatching(watcher, nil)
		end
		return
	end
	local current = PlayerState.getWatching(watcher)
	local target = find(current)
	if not target or not canKeep(watcher, target) then
		target = another(watcher, current)
		PlayerState.setWatching(watcher, if target then target.UserId else nil)
	end
	setFocus(watcher, target)
end

-- The guard has checked that the caller is Spectating, in this round, and not asking too often.
local function onAsked(watcher: Player, userId: number)
	local target = find(userId)
	if RoundState.getState() ~= "Playing" or not target or not canStart(watcher, target) then
		return
	end
	PlayerState.setWatching(watcher, target.UserId)
	setFocus(watcher, target)
end

function SpectateService.start()
	RemoteGuard.handle("Spectate", onAsked)
	RunService.PostSimulation:Connect(function()
		for _, player in Players:GetPlayers() do
			update(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		focused[player] = nil
	end)
end

return SpectateService
