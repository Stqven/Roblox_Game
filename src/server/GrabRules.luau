-- Who a grab catches, as pure maths over positions. GrabService gives it the living Students and a
-- way to see whether anything is between two points.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local GrabRules = {}

-- Above both roots, so that the line passes over tables and counters. Walls and windows still block.
local SIGHT_UP = Vector3.new(0, 1.5, 0)

-- sight, if given, is where the line to them ends instead, for a body lying low.
export type Candidate = { id: number, position: Vector3, sight: Vector3? }

local function flat(vector: Vector3): Vector3?
	local level = Vector3.new(vector.X, 0, vector.Z)
	return if level.Magnitude > 0.001 then level.Unit else nil
end

-- origin and look are the Chaser's root position and facing. originSight, if given, is where the
-- line from her starts instead. Returns the closest candidate she can catch, the lower id if two are
-- as close, or nil.
function GrabRules.choose(
	origin: Vector3,
	look: Vector3,
	candidates: { Candidate },
	isClear: (from: Vector3, to: Vector3) -> boolean,
	originSight: Vector3?
): Candidate?
	local ahead = flat(look)
	if not ahead then
		return nil
	end
	local reach = GameConfig.Grab.Reach + GameConfig.Grab.LagTolerance
	local narrowest = math.cos(math.rad(GameConfig.Grab.HalfAngle))

	local best: Candidate? = nil
	local bestDistance = math.huge
	for _, candidate in candidates do
		local offset = candidate.position - origin
		local distance = offset.Magnitude
		local direction = flat(offset)
		-- A distance that is not a number fails both comparisons.
		if not direction or not (distance <= reach) or not (direction:Dot(ahead) >= narrowest) then
			continue
		end
		if distance > bestDistance or (best and distance == bestDistance and candidate.id > best.id) then
			continue
		end
		if isClear(originSight or origin + SIGHT_UP, candidate.sight or candidate.position + SIGHT_UP) then
			best, bestDistance = candidate, distance
		end
	end
	return best
end

return GrabRules
