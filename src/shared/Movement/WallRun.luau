-- The rules of the wall run, as pure maths. Times are in seconds on the clock of time(), yaws in
-- radians. A wall's normal points out of it, towards the player. WallRunState applies these to a
-- character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local WallRun = {}

local SNAP = 1e-6
-- Slack under MinSpeed, so that a run begun at exactly that speed doesn't end at once.
local SPEED_SLACK = 0.5 -- studs/s
local REACH = 1.4 -- studs from the wall, further than which the run heads in, so the hand can reach
local INWARD = math.rad(12)
-- Two hits are of one wall if their planes are this alike.
local SAME_YAW = 10 -- degrees
local SAME_OFFSET = 0.5 -- studs
local OFFSET_STEP = 0.25 -- studs

export type Situation = {
	blocked: boolean, -- not allowed, held, holding, rooted, anchored, sliding or low
	grounded: boolean,
	verticalSpeed: number,
	closed: boolean, -- no more runs until landing
	forward: boolean,
	commanded: number, -- the speed the character is told to walk at
	speed: number, -- measured, along the wall
}

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

-- Whether a wall leans no further than Wall.MaxLean.
function WallRun.isUpright(normal: Vector3): boolean
	return math.abs(normal.Unit.Y) <= math.sin(math.rad(GameConfig.Wall.MaxLean)) + SNAP
end

-- The level direction along the wall that is nearer to look.
function WallRun.along(normal: Vector3, look: Vector3): Vector3
	local along = normal:Cross(Vector3.yAxis).Unit
	return if along:Dot(look) < 0 then -along else along
end

-- move and look are world directions.
function WallRun.isHoldingForward(move: Vector3, look: Vector3): boolean
	local flatMove, flatLook = flat(move), flat(look)
	if flatMove.Magnitude < 0.1 or flatLook.Magnitude < 0.1 then
		return false
	end
	return flatMove.Unit:Dot(flatLook.Unit) >= math.cos(math.rad(GameConfig.Movement.SprintAngle)) - 1e-3
end

-- Whether a run may start. The wall and its cost are not looked at here.
function WallRun.canStart(situation: Situation): boolean
	return not situation.blocked
		and not situation.grounded
		and situation.verticalSpeed <= 0
		and not situation.closed
		and situation.forward
		and situation.commanded >= GameConfig.Wall.MinSpeed
		and situation.speed >= GameConfig.Wall.MinSpeed
end

function WallRun.isOver(startedAt: number, now: number): boolean
	return now - startedAt >= GameConfig.Wall.RunTime - SNAP
end

function WallRun.isTooSlow(speed: number): boolean
	return speed < GameConfig.Wall.MinSpeed - SPEED_SLACK
end

-- The wall's plane, as its yaw in whole degrees from 1, and how far it is from the origin. Zero
-- stands for no wall. No part is named, so streaming can't break it.
function WallRun.wallKey(normal: Vector3, position: Vector3): Vector3
	local yaw = math.floor(math.deg(math.atan2(-normal.X, -normal.Z)) + 0.5) % 360
	local offset = math.floor(normal:Dot(position) / OFFSET_STEP + 0.5) * OFFSET_STEP
	return Vector3.new(yaw + 1, offset, 0)
end

function WallRun.sameWall(a: Vector3, b: Vector3): boolean
	if a == Vector3.zero or b == Vector3.zero then
		return false
	end
	local apart = math.abs((a.X - b.X + 180) % 360 - 180)
	return apart <= SAME_YAW and math.abs(a.Y - b.Y) <= SAME_OFFSET
end

-- Where to walk during a run. Holding forward follows the wall, unless steered away from it; letting
-- go stops, so that the run ends for want of speed.
function WallRun.steer(move: Vector3, look: Vector3, along: Vector3, normal: Vector3, distance: number): Vector3
	if not WallRun.isHoldingForward(move, look) then
		return Vector3.zero
	end
	local out = flat(normal).Unit
	if flat(move).Unit:Dot(out) > math.sin(math.rad(GameConfig.Wall.LeaveAngle)) then
		return move
	end
	if distance > REACH then
		return along * math.cos(INWARD) - out * math.sin(INWARD)
	end
	return along
end

return WallRun
