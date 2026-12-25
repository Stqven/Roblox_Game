-- The rules of the Chaser's grab swing, as pure maths. Times are in seconds on the clock of time().
-- A startedAt of -1 means there has been no swing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Swing = {}

export type Phase = "Idle" | "WindUp" | "Active" | "Done"
export type Situation = {
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	holding: boolean,
	playing: boolean,
}

-- There is no tolerance, so two swings can never start closer together than the cooldown.
function Swing.canStart(now: number, readyAt: number, situation: Situation): boolean
	return situation.role == "Chaser"
		and situation.status == "Alive"
		and not situation.holding
		and situation.playing
		and now >= readyAt
end

-- A hit can land only in Active.
function Swing.phase(startedAt: number, now: number): Phase
	local elapsed = now - startedAt
	if startedAt < 0 or elapsed < 0 then
		return "Idle"
	elseif elapsed < GameConfig.Grab.WindUp then
		return "WindUp"
	elseif elapsed < GameConfig.Grab.WindUp + GameConfig.Grab.ActiveTime then
		return "Active"
	end
	return "Done"
end

function Swing.isSwinging(startedAt: number, now: number): boolean
	local phase = Swing.phase(startedAt, now)
	return phase == "WindUp" or phase == "Active"
end

return Swing
