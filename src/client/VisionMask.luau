-- The sums for the Chaser's vision mask. No instances, so tests can check them on their own.
--
-- Angles are degrees to one side of straight ahead. Widths are pixels out from the middle of the
-- screen. The camera is taken to look along the middle of the screen, as the engine's does.
local VisionMask = {}

-- tan has no useful value at 90.
local MAX_ANGLE = 89

local function focalLength(height: number, fieldOfView: number): number
	return (height / 2) / math.tan(math.rad(fieldOfView / 2))
end

local function halfWidth(focal: number, angle: number): number
	return focal * math.tan(math.rad(math.clamp(angle, 0, MAX_ANGLE)))
end

-- Where the fade starts and ends. It is clear inside the first and black outside the second, which
-- is at the angle itself, so that nobody the server can't see shows through the fade. It takes the
-- height because the camera's field of view is vertical, so wider screens need no rule of their own.
function VisionMask.edges(height: number, fieldOfView: number, angle: number, edgeFade: number): (number, number)
	local focal = focalLength(height, fieldOfView)
	return halfWidth(focal, angle - edgeFade), halfWidth(focal, angle)
end

-- The angle at which the whole fade has just left the screen.
function VisionMask.openAngle(width: number, height: number, fieldOfView: number, edgeFade: number): number
	local toEdge = math.deg(math.atan2(width / 2, focalLength(height, fieldOfView)))
	return math.min(toEdge + edgeFade, MAX_ANGLE)
end

-- The angle this long into a change. Eased at both ends, so that the edges don't jerk.
function VisionMask.ease(from: number, to: number, elapsed: number, duration: number): number
	local t = if duration > 0 then math.clamp(elapsed / duration, 0, 1) else 1
	return from + (to - from) * t * t * (3 - 2 * t)
end

return VisionMask
