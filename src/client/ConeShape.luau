-- The outline of what the Chaser sees, on level ground, as pure geometry: where each line of sight
-- ends, from her left to her right. VisionCone draws it.
local ConeShape = {}

-- From her, how far a line in this direction gets and the face it stops at. nil if nothing is in the way.
export type Cast = (direction: Vector3) -> (number?, Vector3?)

type Sight = { angle: number, point: Vector3, normal: Vector3? }

local RAY_STEP = math.rad(1.5)
local SPLITS = 7 -- halvings of a step to find where a wall ends
local WALL_GAP = 0.1 -- studs kept off a wall, so that nothing shows on its far side
local SAME_POINT = 0.02 -- studs
local STRAIGHT = math.cos(math.rad(1))

-- Whether one straight line joins two ends: both on the same flat wall, or both at full range.
local function joined(a: Sight, b: Sight): boolean
	if not a.normal or not b.normal then
		return a.normal == b.normal
	end
	return a.normal:Dot(b.normal) > 0.999 and math.abs((b.point - a.point):Dot(a.normal)) < 0.05
end

-- Leaves out points on the line between their neighbours, so that a wall is one piece.
local function simplify(points: { Vector3 }): { Vector3 }
	local kept = { points[1] }
	for index = 2, #points do
		local point = points[index]
		local last = kept[#kept]
		if (point - last).Magnitude < SAME_POINT then
			continue
		end
		local after = points[index + 1]
		if after and (after - point).Magnitude >= SAME_POINT then
			if (point - last).Unit:Dot((after - point).Unit) > STRAIGHT then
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
	return simplify(points)
end

return ConeShape
