-- How fast a character should move. Pure. Sprint builds up the gain. Stamina only decides who may run.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Speed = {}

-- Running needs the sprint key and movement towards the front, and the Chaser needs a chase too. move
-- and look are world directions.
function Speed.isRunning(
	role: PlayerTypes.Role,
	chasing: boolean,
	sprintHeld: boolean,
	move: Vector3,
	look: Vector3
): boolean
	if not sprintHeld or (role == "Chaser" and not chasing) then
		return false
	end
	local flatMove, flatLook = Vector3.new(move.X, 0, move.Z), Vector3.new(look.X, 0, look.Z)
	if flatMove.Magnitude < 0.1 or flatLook.Magnitude < 0.1 then
		return false
	end
	-- The small allowance keeps the edge of the angle inside it despite rounding.
	return flatMove.Unit:Dot(flatLook.Unit) >= math.cos(math.rad(GameConfig.Movement.SprintAngle)) - 1e-3
end

-- The walking speed and the top speed of a role.
local function range(role: PlayerTypes.Role): (number, number)
	if role == "Chaser" then
		return GameConfig.Chaser.WalkSpeed, GameConfig.Chaser.ChaseSpeed
	end
	return GameConfig.Student.WalkSpeed, GameConfig.Student.SprintSpeed
end

-- gain is how much of the extra speed has been built up, from 0 to 1. See Sprint.
function Speed.current(role: PlayerTypes.Role, gain: number, quiet: boolean): number
	if role == "Chaser" and quiet and gain == 0 then
		return GameConfig.Chaser.QuietSpeed
	end
	local walk, top = range(role)
	return walk + gain * (top - walk)
end

export type NoiseSituation = {
	role: PlayerTypes.Role,
	allowed: boolean,
	chasing: boolean,
	holding: boolean,
	quiet: boolean,
	sliding: boolean,
	low: boolean,
	wallRunning: boolean,
	noiseUntil: number,
	now: number,
}

-- Whether a noise speeds the Chaser up. Everything with a speed of its own goes first, and so does a quiet
-- walk: TEMPORARY, she speeds up only after letting go of Shift.
function Speed.isDrawnByNoise(situation: NoiseSituation): boolean
	return situation.role == "Chaser"
		and situation.now < situation.noiseUntil
		and situation.allowed
		and not (situation.chasing or situation.holding or situation.quiet)
		and not (situation.sliding or situation.low or situation.wallRunning)
end

-- The gain at which a role walks this fast.
function Speed.gainFor(role: PlayerTypes.Role, speed: number): number
	local walk, top = range(role)
	return math.clamp((speed - walk) / (top - walk), 0, 1)
end

return Speed
