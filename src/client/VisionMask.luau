-- The sums for the Chaser's vision mask. No instances, so tests can check them on their own.
--
-- The opening is a circle around the middle of the screen, where the engine's camera looks. Angles are
-- degrees away from straight ahead, in any direction. Radii are pixels out from the middle.
local VisionMask = {}

-- tan has no useful value at 90.
local MAX_ANGLE = 89

-- How far away, in pixels, the picture would stand for the eye to see it as the camera does.
function VisionMask.focalLength(height: number, fieldOfView: number): number
	return (height / 2) / math.tan(math.rad(fieldOfView / 2))
end

local function radiusAt(focal: number, angle: number): number
	return focal * math.tan(math.rad(math.clamp(angle, 0, MAX_ANGLE)))
end

-- Where the fade starts and ends. It is clear inside the first and black outside the second, which
-- is at the angle itself, so that nobody the server can't see shows through the fade. It takes the
-- height because the camera's field of view is vertical, so wider screens need no rule of their own.
function VisionMask.edges(height: number, fieldOfView: number, angle: number, edgeFade: number): (number, number)
	local focal = VisionMask.focalLength(height, fieldOfView)
	return radiusAt(focal, angle - edgeFade), radiusAt(focal, angle)
end

-- The angle at which the whole fade has just left the screen, corners included.
function VisionMask.openAngle(width: number, height: number, fieldOfView: number, edgeFade: number): number
	local corner = Vector2.new(width, height).Magnitude / 2
	local toCorner = math.deg(math.atan2(corner, VisionMask.focalLength(height, fieldOfView)))
	return math.min(toCorner + edgeFade, MAX_ANGLE)
end

-- The angle this long into a change. Eased at both ends, so that the edges don't jerk.
function VisionMask.ease(from: number, to: number, elapsed: number, duration: number): number
	local t = if duration > 0 then math.clamp(elapsed / duration, 0, 1) else 1
	return from + (to - from) * t * t * (3 - 2 * t)
end

return VisionMask
