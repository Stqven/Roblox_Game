-- The rules of building up speed, as pure maths. Gain is the share of the extra speed a player has
-- reached, from 0 at walk speed to 1 at top speed. Nothing here reads an instance.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local Sprint = {}

-- One view direction is kept for each step of the sharp-turn window.
Sprint.SLOTS = 18

local SNAP = 1e-6
local YAW_PARTS = 720 -- half a degree each
local BACKWARDS = -0.01

export type Situation = {
	allowed: boolean,
	backing: boolean,
	blocked: boolean,
	sharp: boolean,
	airborne: boolean,
	running: boolean,
}

function Sprint.inAir(state: Enum.HumanoidStateType): boolean
	return state == Enum.HumanoidStateType.Jumping
		or state == Enum.HumanoidStateType.Freefall
		or state == Enum.HumanoidStateType.FallingDown
end

-- move and look are world directions.
function Sprint.isBackingAway(move: Vector3, look: Vector3): boolean
	local flatLook = Vector3.new(look.X, 0, look.Z)
	return flatLook.Magnitude > 0.1 and Vector3.new(move.X, 0, move.Z):Dot(flatLook.Unit) < BACKWARDS
end

-- A yaw in whole half degrees, from 0 to a full turn. The client and the server can work out one view
-- a hair apart, or as 180 degrees on one side and -180 on the other. Kept exactly, that difference
-- makes the engine correct the client on every step.
function Sprint.roundYaw(yaw: number): number
	local part = 2 * math.pi / YAW_PARTS
	return math.floor(yaw / part + 0.5) % YAW_PARTS * part
end

-- Which slot of the look history belongs to the step at this time, from 1 to SLOTS.
function Sprint.slot(now: number, step: number): number
	return math.floor(now / step + 0.5) % Sprint.SLOTS + 1
end

-- Whether the view has turned too far from any yaw in the history, in radians.
function Sprint.isSharpTurn(yaw: number, history: { number }): boolean
	local limit = math.rad(GameConfig.Movement.SharpTurnAngle)
	for _, old in history do
		local difference = yaw - old
		if math.abs(math.atan2(math.sin(difference), math.cos(difference))) > limit then
			return true
		end
	end
	return false
end

-- The gain after one step of dt seconds.
function Sprint.nextGain(gain: number, situation: Situation, dt: number): number
	if not situation.allowed or situation.backing or situation.blocked then
		return 0
	end
	if situation.sharp then
		gain *= GameConfig.Movement.SharpTurnKeep
	end
	if not situation.airborne then
		if situation.running then
			gain += dt / GameConfig.Student.SprintBuildTime
		else
			gain -= dt / GameConfig.Student.SlowdownTime
		end
	end
	if gain < SNAP then
		return 0
	end
	return if gain > 1 - SNAP then 1 else gain
end

return Sprint
