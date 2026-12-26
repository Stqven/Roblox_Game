-- How fast a character should move. Pure. Speeds switch at once: stamina and building up speed are
-- not here yet.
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

function Speed.target(role: PlayerTypes.Role, running: boolean, quiet: boolean): number
	if role == "Chaser" then
		local chaser = GameConfig.Chaser
		return if running then chaser.ChaseSpeed elseif quiet then chaser.QuietSpeed else chaser.WalkSpeed
	end
	return if running then GameConfig.Student.SprintSpeed else GameConfig.Student.WalkSpeed
end

return Speed
