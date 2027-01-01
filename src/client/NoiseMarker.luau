-- The sums for the mark of a noise on the Chaser's screen. No instances, so tests can check them on their
-- own. Pixels are from the top left of the whole screen. Like VisionMask, it takes the middle of the screen
-- for where the camera looks.
--
-- A place she can see gets a ring. For any other she gets an arrow at the side to turn to, a double one if
-- it is behind her, or one above or below if it is straight ahead but out of the picture. Right under her it
-- is a ring low on the screen, so that a noise always shows something.
local VisionMask = require(script.Parent.VisionMask)

local NoiseMarker = {}

export type Spot = {
	shape: "Ring" | "Arrow",
	x: number,
	y: number,
	-- For an arrow: the way it points, in degrees clockwise from the right.
	rotation: number,
	double: boolean,
	-- 1 for the right, -1 for the left. Kept for the next frame.
	side: number,
}

-- Shares of the screen's height.
local RING_EDGE = 0.1 -- a ring stays this far inside the screen, or it is an arrow
local ARROW_EDGE = 0.14 -- clear of a phone's notch
local SIDE_Y = 0.3 -- above the slots and touch controls at the sides
local AHEAD_Y = 0.26 -- from the middle, clear of the HUD's text

local STRAIGHT_BEHIND = 165 -- degrees, past which the arrow keeps its side, so that it can't flicker over
local HERE = 1 -- studs on the floor, inside which the place has no side

-- lastSide is the side of the last frame, or 0.
function NoiseMarker.spot(
	camera: CFrame,
	fieldOfView: number,
	width: number,
	height: number,
	place: Vector3,
	lastSide: number
): Spot
	local focal = VisionMask.focalLength(height, fieldOfView)
	local under: Spot =
		{ shape = "Ring", x = width / 2, y = (0.5 + AHEAD_Y) * height, rotation = 0, double = false, side = lastSide }
	local seen = camera:PointToObjectSpace(place)
	local look = Vector3.new(camera.LookVector.X, 0, camera.LookVector.Z)
	local offset = place - camera.Position
	local flat = Vector3.new(offset.X, 0, offset.Z)
	if look.Magnitude < 1e-3 then
		return under
	end
	look = look.Unit
	-- Level angle from straight ahead, to the right.
	local angle = math.deg(math.atan2(flat:Dot(look:Cross(Vector3.yAxis)), flat:Dot(look)))
	local side = if angle >= 0 then 1 else -1

	if seen.Z < -0.1 then
		local x, y = width / 2 + focal * seen.X / -seen.Z, height / 2 - focal * seen.Y / -seen.Z
		local edge = RING_EDGE * height
		if x >= edge and x <= width - edge and y >= edge and y <= height - edge then
			return { shape = "Ring", x = x, y = y, rotation = 0, double = false, side = side }
		end
	end
	if flat.Magnitude < HERE then
		return under
	end

	local halfWidth = math.deg(math.atan2(width / 2 - RING_EDGE * height, focal))
	if math.abs(angle) <= halfWidth then
		local isAbove = math.atan2(offset.Y, flat.Magnitude) > math.asin(math.clamp(camera.LookVector.Y, -1, 1))
		local way = if isAbove then -1 else 1
		return {
			shape = "Arrow",
			x = width / 2,
			y = height / 2 + way * AHEAD_Y * height,
			rotation = way * 90,
			double = false,
			side = side,
		}
	end
	if lastSide ~= 0 and math.abs(angle) > STRAIGHT_BEHIND then
		side = lastSide
	end
	return {
		shape = "Arrow",
		x = width / 2 + side * (width / 2 - ARROW_EDGE * height),
		y = SIDE_Y * height,
		rotation = if side > 0 then 0 else 180,
		double = math.abs(angle) > 90,
		side = side,
	}
end

-- How strong the mark is, from 0 to 1, this long after it appeared and with so long left.
function NoiseMarker.amount(elapsed: number, left: number, fadeIn: number, fadeOut: number): number
	return math.clamp(math.min(elapsed / fadeIn, left / fadeOut), 0, 1)
end

-- The ripple: how far out it is, from 0 to 1, and how strong. It swells and goes, and never flashes.
function NoiseMarker.ripple(elapsed: number, period: number): (number, number)
	local t = elapsed % period / period
	return t, math.sin(math.pi * t)
end

return NoiseMarker
