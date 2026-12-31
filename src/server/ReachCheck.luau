-- Finds where a Student can walk to from a point on the school's floor, by trying a body-sized box
-- at every step of a grid. It doesn't yield, so it costs one long frame: use it while a round is
-- being prepared, not during play. Jumps, slides and stairs are left out, so what it finds can
-- always be reached on foot.
local Workspace = game:GetService("Workspace")

local ReachCheck = {}

-- As wide as a step, so that two free boxes side by side leave no wall between them unseen.
local STEP = 4 -- studs
local BOX = Vector3.new(STEP, 4, STEP)
local LIFT = 2.6 -- studs from the floor to the middle of the box
local MOST = 20000 -- boxes, more than the school has room for
local ROW = 100000 -- more than any row of the grid is long

export type Reach = { [number]: Vector3 }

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

	local origin = floorPoint + Vector3.new(0, LIFT, 0)
	local tried: { [number]: boolean } = { [0] = true }
	local waiting = { 0 }
	reached[0] = origin
	local count = 1
	while #waiting > 0 and count < MOST do
		local key = table.remove(waiting) :: number
		for _, step in { 1, -1, ROW, -ROW } do
			local nextKey = key + step
			if tried[nextKey] then
				continue
			end
			tried[nextKey] = true
			count += 1
			local point = reached[key]
				+ (if math.abs(step) == 1 then Vector3.new(STEP * step, 0, 0) else Vector3.new(0, 0, STEP * step / ROW))
			if #Workspace:GetPartBoundsInBox(CFrame.new(point), BOX, params) == 0 then
				reached[nextKey] = point
				table.insert(waiting, nextKey)
			end
		end
	end
	return reached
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
