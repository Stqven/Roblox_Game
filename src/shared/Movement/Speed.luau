-- How fast a character should move. Pure. Sprint builds up the gain. Stamina only decides who may run.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Speed = {}

-- Running needs the sprint key and movement towards the front. move and look are world directions.
function Speed.isRunning(role: PlayerTypes.Role, sprintHeld: boolean, move: Vector3, look: Vector3): boolean
	if not sprintHeld or (role == "Chaser" and not GameConfig.Debug.FreeChaserSprint) then
		return false
	end
	local flatMove, flatLook = Vector3.new(move.X, 0, move.Z), Vector3.new(look.X, 0, look.Z)
	if flatMove.Magnitude < 0.1 or flatLook.Magnitude < 0.1 then
		return false
	end
	-- The small allowance keeps the edge of the angle inside it despite rounding.
	return flatMove.Unit:Dot(flatLook.Unit) >= math.cos(math.rad(GameConfig.Movement.SprintAngle)) - 1e-3
end

-- gain is how much of the extra speed has been built up, from 0 to 1. See Sprint.
function Speed.current(role: PlayerTypes.Role, gain: number, quiet: boolean): number
	local walk, top = GameConfig.Student.WalkSpeed, GameConfig.Student.SprintSpeed
	if role == "Chaser" then
		local chaser = GameConfig.Chaser
		walk, top = chaser.WalkSpeed, chaser.ChaseSpeed
		-- At once, whatever speed is left over from a run: she is never both quiet and fast.
		if quiet then
			return chaser.QuietSpeed
		end
	end
	return walk + gain * (top - walk)
end

return Speed
