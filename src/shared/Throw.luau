-- Where a thrown Student goes. The server chooses, and tells every client how the throw began.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local Throw = {}

export type Surface = "Wall" | "Floor"
-- What every client is told, once for each throw.
export type Started = {
	roundId: number,
	from: CFrame, -- the Student's root
	direction: Vector3, -- level
	surface: Surface,
	distance: number, -- studs from her to the wall
	seed: number, -- so that the body falls alike on every screen
	at: number, -- on the clock of Workspace:GetServerTimeNow()
}

-- How far the map is in a direction, up to most.
function Throw.distanceToMap(from: Vector3, direction: Vector3, most: number): number
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return most
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	local hit = Workspace:Raycast(from, direction.Unit * most, params)
	return if hit then hit.Distance else most
end

-- A wall if one is close enough ahead and she isn't looking at the floor. pitch is in radians, less
-- than 0 looking down. It comes from her client, and only picks between two throws she may make.
function Throw.choose(from: Vector3, direction: Vector3, pitch: number?): { surface: Surface, distance: number }
	local range = GameConfig.Finisher.WallRange
	local distance = Throw.distanceToMap(from, direction, range)
	local down = pitch ~= nil and pitch < -math.rad(GameConfig.Finisher.FloorPitch)
	return { surface = if distance < range and not down then "Wall" else "Floor", distance = distance }
end

return Throw
