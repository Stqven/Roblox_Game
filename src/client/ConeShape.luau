-- The shape of what the Chaser sees, as pure geometry: where each line of sight ends, from her left to
-- her right, and how high the floor is along a line. VisionCone draws it.
local ConeShape = {}

-- From her, how far a line in this direction gets and the face it stops at. nil if nothing is in the way.
export type Cast = (direction: Vector3) -> (number?, Vector3?)

-- A stretch of level floor: from and to are parts of the way out from her, 0 to 1.
export type Band = { from: number, to: number, height: number }

type Sight = { angle: number, point: Vector3, normal: Vector3? }

local RAY_STEP = math.rad(1.5)
local SPLITS = 7 -- halvings of a step to find where a wall ends
local WALL_GAP = 0.1 -- studs kept off a wall, so that nothing shows on its far side
local SAME_POINT = 0.02 -- studs
local FLOOR_STEP = 4 -- studs between looks at the floor
local FLOOR_SPLITS = 5 -- halvings of that to find a step
local SAME_HEIGHT = 0.05 -- studs
local STRAIGHT = math.cos(math.rad(1))
-- For the curve at full range, where no wall is near: 0.06 studs off it at most in Tunnel.
local CURVE = math.cos(math.rad(3.5))

-- Whether one straight line joins two ends: both on the same flat wall, or both at full range.
local function joined(a: Sight, b: Sight): boolean
	if not a.normal or not b.normal then
		return a.normal == b.normal
	end
	return a.normal:Dot(b.normal) > 0.999 and math.abs((b.point - a.point):Dot(a.normal)) < 0.05
end

-- Leaves out points on the line between their neighbours, so that a wall is one piece.
local function simplify(points: { Vector3 }, origin: Vector3, range: number): { Vector3 }
	local function isFree(point: Vector3): boolean
		return (point - origin).Magnitude > range - 0.001
	end
	local kept = { points[1] }
	for index = 2, #points do
		local point = points[index]
		local last = kept[#kept]
		if (point - last).Magnitude < SAME_POINT then
			continue
		end
		local after = points[index + 1]
		if after and (after - point).Magnitude >= SAME_POINT then
			local limit = if isFree(last) and isFree(point) and isFree(after) then CURVE else STRAIGHT
			if (point - last).Unit:Dot((after - point).Unit) > limit then
				continue
			end
		end
		table.insert(kept, point)
	end
	return kept
end

-- origin and look are level. angle is in degrees in total, like in Shared/Vision.
function ConeShape.outline(origin: Vector3, look: Vector3, angle: number, range: number, cast: Cast): { Vector3 }
	local half = math.rad(angle / 2)
	local function sight(at: number): Sight
		local direction = CFrame.Angles(0, at, 0) * look
		local distance, normal = cast(direction)
		local reach = if distance then math.max(math.min(distance, range) - WALL_GAP, 0) else range
		return { angle = at, point = origin + direction * reach, normal = if distance then normal else nil }
	end

	local points: { Vector3 } = {}
	local function between(a: Sight, b: Sight, splits: number)
		if splits > 0 and not joined(a, b) then
			local middle = sight((a.angle + b.angle) / 2)
			between(a, middle, splits - 1)
			table.insert(points, middle.point)
			between(middle, b, splits - 1)
		end
	end

	local steps = math.max(math.ceil(half * 2 / RAY_STEP), 1)
	local last = sight(half)
	table.insert(points, last.point)
	for index = 1, steps do
		local nextSight = sight(half - 2 * half * index / steps)
		between(last, nextSight, SPLITS)
		table.insert(points, nextSight.point)
		last = nextSight
	end
	return simplify(points, origin, range)
end

-- The levels of the floor over a length, nearest first. heightAt takes a distance from her.
function ConeShape.floors(length: number, heightAt: (distance: number) -> number): { Band }
	local bands: { Band } = {}
	local from, height = 0, heightAt(0)
	local function step(at: number, after: number)
		table.insert(bands, { from = from / length, to = at / length, height = height })
		from, height = at, after
	end
	-- Finds each step between two distances whose heights differ, such as on stairs.
	local function between(near: number, nearHeight: number, far: number, farHeight: number, splits: number)
		if math.abs(farHeight - nearHeight) < SAME_HEIGHT then
			return
		end
		local middle = (near + far) / 2
		if splits == 0 then
			step(middle, farHeight)
			return
		end
		local middleHeight = heightAt(middle)
		between(near, nearHeight, middle, middleHeight, splits - 1)
		between(middle, middleHeight, far, farHeight, splits - 1)
	end

	local count = math.max(math.ceil(length / FLOOR_STEP), 1)
	local last, lastHeight = 0, height
	for index = 1, count do
		local at = length * index / count
		local atHeight = heightAt(at)
		between(last, lastHeight, at, atHeight, FLOOR_SPLITS)
		last, lastHeight = at, atHeight
	end
	table.insert(bands, { from = from / length, to = 1, height = height })
	return bands
end

return ConeShape
