-- Whether the Chaser can see a Student, as pure maths over positions. VisionService gives it where
-- both are and a way to see whether anything is between two points.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Vision = require(ReplicatedStorage.Shared.Vision)

local VisionRules = {}

export type Target = { root: Vector3, head: Vector3, chest: Vector3 }

local function flat(vector: Vector3): Vector3?
	local level = Vector3.new(vector.X, 0, vector.Z)
	-- A length that is not a number fails the comparison.
	return if level.Magnitude > 0.001 then level.Unit else nil
end

-- origin and look are the Chaser's root position and facing, target the Student's root position. The
-- distance is between the roots. The angle is horizontal.
function VisionRules.inView(origin: Vector3, look: Vector3, target: Vector3, shape: Vision.Shape): boolean
	local offset = target - origin
	if not (offset.Magnitude <= shape.range) then
		return false
	end
	local ahead, direction = flat(look), flat(offset)
	if not ahead or not direction then
		return false
	end
	return direction:Dot(ahead) >= math.cos(math.rad(shape.angle / 2))
end

-- In view, with nothing between the eye and the head, or else the chest.
function VisionRules.canSee(
	origin: Vector3,
	look: Vector3,
	eye: Vector3,
	target: Target,
	shape: Vision.Shape,
	isClear: (from: Vector3, to: Vector3) -> boolean
): boolean
	if not VisionRules.inView(origin, look, target.root, shape) then
		return false
	end
	return isClear(eye, target.head) or isClear(eye, target.chest)
end

return VisionRules
