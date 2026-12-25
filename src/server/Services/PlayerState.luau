-- Owns each player's role and status. The attributes on Player are the only copy.
--
-- A caught Student ends in "Spectating".
-- GrabReadyAt, also on Player, is when the Chaser may grab again. The grab system must set it on each
-- accepted press to Workspace:GetServerTimeNow() + GameConfig.Grab.Cooldown. The HUD draws it.
-- Holding, also on Player, is whether the Chaser has a Student in her hands. The grab system sets it.
-- Attributes used by predicted movement live on the character and are written only by the movement
-- simulation. Never mix them with these.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local PlayerState = {}

function PlayerState.getRole(player: Player): PlayerTypes.Role
	return (player:GetAttribute("Role") or "None") :: any
end

function PlayerState.getStatus(player: Player): PlayerTypes.Status
	return (player:GetAttribute("Status") or "Lobby") :: any
end

function PlayerState.setRole(player: Player, role: PlayerTypes.Role)
	player:SetAttribute("Role", role)
end

function PlayerState.setStatus(player: Player, status: PlayerTypes.Status)
	player:SetAttribute("Status", status)
end

function PlayerState.getHolding(player: Player): boolean
	return player:GetAttribute("Holding") == true
end

function PlayerState.setHolding(player: Player, holding: boolean)
	player:SetAttribute("Holding", holding)
end

-- Publishes the starting values without replacing any that are already set.
local function onPlayerAdded(player: Player)
	PlayerState.setRole(player, PlayerState.getRole(player))
	PlayerState.setStatus(player, PlayerState.getStatus(player))
	PlayerState.setHolding(player, PlayerState.getHolding(player))
end

function PlayerState.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return PlayerState
