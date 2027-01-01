-- Owns each player's role and status. The attributes on Player are the only copy.
--
-- A caught Student ends in "Spectating".
-- GrabReadyAt, also on Player, is when the Chaser may grab again, on the clock of
-- Workspace:GetServerTimeNow(). GrabService sets it at each swing. The HUD draws it.
-- GrabResult, also on Player, is how her last swing ended: its number then "Hit" or "Miss", as one
-- string so that both arrive together.
-- Holding, HoldUntil and RootedUntil, also on the Chaser's Player, and HeldBy and Thrown on the
-- Student's, describe a hold. HoldService sets them. RootedUntil is on the clock of time(), and she
-- can't walk before it.
-- Watching, also on a Spectating player's Player, is the UserId of the Student they watch, or nil.
-- SpectateService sets it.
-- VisionState, also on Player, is how much that player sees as the Chaser: Tunnel until something
-- sets it otherwise. ChaseService and HearingService set it, and VisionService checks sight with it.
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

function PlayerState.setHoldUntil(player: Player, untilTime: number?)
	player:SetAttribute("HoldUntil", untilTime)
end

function PlayerState.setRootedUntil(player: Player, untilTime: number)
	player:SetAttribute("RootedUntil", untilTime)
end

function PlayerState.setHeldBy(player: Player, userId: number?)
	player:SetAttribute("HeldBy", userId)
end

function PlayerState.setThrown(player: Player, thrown: boolean)
	player:SetAttribute("Thrown", thrown)
end

function PlayerState.getThrown(player: Player): boolean
	return player:GetAttribute("Thrown") == true
end

function PlayerState.getWatching(player: Player): number?
	return player:GetAttribute("Watching") :: any
end

function PlayerState.setWatching(player: Player, userId: number?)
	player:SetAttribute("Watching", userId)
end

function PlayerState.setGrabReadyAt(player: Player, readyAt: number)
	player:SetAttribute("GrabReadyAt", readyAt)
end

function PlayerState.setGrabResult(player: Player, result: string)
	player:SetAttribute("GrabResult", result)
end

function PlayerState.getVision(player: Player): PlayerTypes.VisionState
	return (player:GetAttribute("VisionState") or "Tunnel") :: any
end

function PlayerState.setVision(player: Player, state: PlayerTypes.VisionState)
	player:SetAttribute("VisionState", state)
end

-- Publishes the starting values without replacing any that are already set.
local function onPlayerAdded(player: Player)
	PlayerState.setRole(player, PlayerState.getRole(player))
	PlayerState.setStatus(player, PlayerState.getStatus(player))
	PlayerState.setHolding(player, PlayerState.getHolding(player))
	PlayerState.setVision(player, PlayerState.getVision(player))
end

function PlayerState.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return PlayerState
