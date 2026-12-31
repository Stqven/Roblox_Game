-- Finds the wall in one direction, on both sides alike. It sees only the map, so another player can
-- never be taken for a wall.
local Workspace = game:GetService("Workspace")

local WallRun = require(script.Parent.WallRun)

local WallFinder = {}

WallFinder.TAG = "WallRunnable"

export type Wall = {
	normal: Vector3,
	distance: number,
	position: Vector3,
	runnable: boolean, -- the first part hit is tagged and upright enough
}

-- The first solid part of the map within range studs of origin, or nil.
function WallFinder.find(origin: Vector3, direction: Vector3, range: number): Wall?
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	params.RespectCanCollide = true
	local hit = Workspace:Raycast(origin, direction.Unit * range, params)
	if not hit then
		return nil
	end
	return {
		normal = hit.Normal,
		distance = hit.Distance,
		position = hit.Position,
		runnable = hit.Instance:HasTag(WallFinder.TAG) and WallRun.isUpright(hit.Normal),
	}
end

return WallFinder
