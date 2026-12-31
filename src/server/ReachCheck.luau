-- Finds where a Student can walk to from a point on the school's floor, by trying a body-sized box
-- at every step of a grid. It doesn't yield, so it costs one long frame: use it while a round is
-- being prepared, not during play. Jumps, slides and stairs are left out, so what it finds can
-- always be reached on foot.
--
-- The grid is fixed to the world and not to the starting point, so every start in one connected
-- area finds the same points.
local Workspace = game:GetService("Workspace")

local ReachCheck = {}

local STEP = 3 -- studs
-- Wider than a step, so that no wall fits between two free boxes unseen. Just under 4, because a box that
-- only touches a wall counts as blocked, and the school is laid out in whole studs.
local WIDTH = 3.8 -- studs
local BOX = Vector3.new(WIDTH, 4, WIDTH)
local LIFT = 2.6 -- studs from the floor to the middle of the box
local MOST = 20000 -- boxes, more than the school has room for
local ROW = 100000 -- more than any row of the grid is long

-- By place in the grid.
export type Reach = { [number]: Vector3 }

local function keyOf(column: number, row: number): number
	return column * ROW + row
end

-- The up to four places of the grid around a point.
local function around(point: Vector3): { { column: number, row: number } }
	local x, z = point.X / STEP, point.Z / STEP
	local places = {}
	for _, column in { math.floor(x), math.floor(x) + 1 } do
		for _, row in { math.floor(z), math.floor(z) + 1 } do
			table.insert(places, { column = column, row = row })
		end
	end
	return places
end

-- Every point reached, at the height of the box's middle.
function ReachCheck.from(floorPoint: Vector3): Reach
	local reached: Reach = {}
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return reached
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	params.RespectCanCollide = true
	params.MaxParts = 1

	local height = floorPoint.Y + LIFT
	local tried: { [number]: boolean } = {}
	local count = 0
	local waiting: { { column: number, row: number } } = {}
	local function try(column: number, row: number)
		local key = keyOf(column, row)
		if tried[key] then
			return
		end
		tried[key] = true
		count += 1
		local point = Vector3.new(column * STEP, height, row * STEP)
		if #Workspace:GetPartBoundsInBox(CFrame.new(point), BOX, params) == 0 then
			reached[key] = point
			table.insert(waiting, { column = column, row = row })
		end
	end

	for _, place in around(floorPoint) do
		try(place.column, place.row)
	end
	while #waiting > 0 and count < MOST do
		local place = table.remove(waiting) :: { column: number, row: number }
		try(place.column + 1, place.row)
		try(place.column - 1, place.row)
		try(place.column, place.row + 1)
		try(place.column, place.row - 1)
	end
	return reached
end

-- Whether the walk came by a point on the floor. Walking works both ways, so someone who starts there
-- gets everywhere it went.
function ReachCheck.includes(reach: Reach, floorPoint: Vector3): boolean
	for _, place in around(floorPoint) do
		if reach[keyOf(place.column, place.row)] then
			return true
		end
	end
	return false
end

-- Whether someone standing at a reached point is this close to a position, with no wall between.
function ReachCheck.isNear(reach: Reach, position: Vector3, distance: number): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	for _, point in reach do
		if (point - position).Magnitude <= distance and not Workspace:Raycast(point, position - point, params) then
			return true
		end
	end
	return false
end

return ReachCheck
