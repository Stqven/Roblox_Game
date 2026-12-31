-- Fixed cameras, for watching a Student without moving with them. The view never turns or moves: when
-- the Student has gone out of it, it cuts to another place with a clear sight of them. The places are
-- the map's LastSafePoints, which every room and hall has.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Throw = require(ReplicatedStorage.Shared.Throw)

local RoomCamera = {}

local EDGE = math.cos(math.rad(30)) -- from the middle of the view, further than which they have left it
local NEAREST = 7 -- studs along the floor, so that it never looks straight down
local ROOM = 0.6 -- studs kept from the ceiling

type Place = { at: Vector3, apart: number }
export type State = { frame: CFrame?, who: Instance?, cutAt: number }

function RoomCamera.new(): State
	return { frame = nil, who = nil, cutAt = 0 }
end

local function isClear(from: Vector3, to: Vector3): boolean
	local along = to - from
	return along.Magnitude < 0.1 or Throw.distanceToMap(from, along, along.Magnitude) >= along.Magnitude
end

local function sees(frame: CFrame, target: Vector3): boolean
	local along = target - frame.Position
	return along.Magnitude > 0.1 and frame.LookVector:Dot(along.Unit) >= EDGE and isClear(frame.Position, target)
end

-- The nearest place that sees the target, turned to it.
local function choose(target: Vector3): CFrame?
	local places: { Place } = {}
	for _, point in CollectionService:GetTagged("LastSafePoint") do
		if point:IsA("BasePart") and point:IsDescendantOf(Workspace) then
			local apart = ((point.Position - target) * Vector3.new(1, 0, 1)).Magnitude
			if apart >= NEAREST then
				table.insert(places, { at = point.Position, apart = apart })
			end
		end
	end
	table.sort(places, function(a: Place, b: Place): boolean
		return a.apart < b.apart
	end)
	local height = GameConfig.Spectate.RoomCameraHeight
	for _, place in places do
		local up = Throw.distanceToMap(place.at, Vector3.yAxis, height + ROOM) - ROOM
		local eye = place.at + Vector3.new(0, math.max(up, 0), 0)
		if isClear(eye, target) then
			return CFrame.lookAt(eye, target)
		end
	end
	return nil
end

-- The view of the target now, or nil if no place has ever seen them. who is the body it belongs to: a
-- new one is cut to at once.
function RoomCamera.step(state: State, who: Instance, target: Vector3, now: number): CFrame?
	local frame = state.frame
	local new = who ~= state.who
	if new or not frame or (now - state.cutAt >= GameConfig.Spectate.RoomCameraStay and not sees(frame, target)) then
		-- Counted from each look, so that a Student nobody can see isn't looked for on every frame.
		state.cutAt = now
		state.who = who
		state.frame = choose(target) or frame
	end
	return state.frame
end

return RoomCamera
