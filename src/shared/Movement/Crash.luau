-- The rules of crashing into a wall or another Student, as pure maths. Times are in seconds on the
-- clock of time(), and speeds are measured ones. CrashState and CrashService apply them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Crash = {}

-- A wall has stopped a body that keeps less than this share of its speed towards it.
Crash.STOPPED_SHARE = 0.3

local SNAP = 1e-6
local ANGLE_SNAP = 1e-3 -- radians
-- Two bodies meet within this much of touching, and only if one isn't above the other. As high as the
-- box that collides for an avatar: two steps of the school's stairs are 2 studs, which two people one
-- behind the other can be apart, and a floor is 16.
local TOUCH = 0.2 -- studs
local LEVEL = GameConfig.Body.BoxHeight
-- They meet if their paths would bring their middles within this share of touching. Further to the side
-- is a brush or a near miss.
local SQUARE_SHARE = 0.85

-- What the movement step had the body doing: running is sprinting, sliding or running along a wall,
-- and aloft is in the air or on a wall.
export type Moment = { velocity: Vector3, running: boolean, aloft: boolean }
export type Body = {
	position: Vector3,
	radius: number,
	recent: { Moment }, -- its last few steps, the newest first
}

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

-- Whether a crash can knock this player down. The Chaser never falls, and nobody does while held.
function Crash.canFall(role: PlayerTypes.Role, status: PlayerTypes.Status, anchored: boolean): boolean
	return role == "Student" and status == "Alive" and not anchored
end

-- freeSince is when the character was first free to move, -1 before that.
function Crash.isProtected(freeSince: number, now: number): boolean
	return freeSince < 0 or now < freeSince + GameConfig.Fall.SpawnProtection - SNAP
end

function Crash.isOver(untilTime: number, now: number): boolean
	return now >= untilTime - SNAP
end

-- Whether a body that moved like this ran hard and straight enough into a wall, whose normal points
-- back at it.
function Crash.isHeadOn(before: Vector3, normal: Vector3): boolean
	local velocity, out = flat(before), flat(normal)
	if velocity.Magnitude < GameConfig.Fall.CrashSpeed - SNAP or out.Magnitude < 0.001 then
		return false
	end
	local angle = math.acos(math.clamp(-velocity.Unit:Dot(out.Unit), -1, 1))
	return angle <= math.rad(GameConfig.Fall.CrashAngle) + ANGLE_SNAP
end

-- Whether the wall has taken the speed that the body had towards it.
function Crash.wasStopped(before: Vector3, current: Vector3, normal: Vector3): boolean
	return -current:Dot(normal) < -before:Dot(normal) * Crash.STOPPED_SHARE
end

-- Whether a body has lost enough speed for any wall within the crash angle to have stopped it. Cheap, so
-- that nobody looks for a wall while running freely.
function Crash.mayHaveStopped(before: Vector3, current: Vector3): boolean
	local least = math.cos(math.rad(GameConfig.Fall.CrashAngle) + ANGLE_SNAP) * (1 - Crash.STOPPED_SHARE)
	return (flat(before) - flat(current)).Magnitude > flat(before).Magnitude * least - SNAP
end

-- Someone who holds sprint but is getting nowhere isn't running into anybody.
local function isRunning(moment: Moment): boolean
	return moment.running and flat(moment.velocity).Magnitude >= GameConfig.Fall.StudentCrashSpeed - SNAP
end

-- Whether two Students have just run into each other, with at least one of them running or sliding: two
-- walkers never crash, however fast they meet. Judged by the last few steps, because the bodies have
-- already stopped each other when they touch, and that can end a sprint or a slide.
function Crash.haveMet(a: Body, b: Body): boolean
	local offset = b.position - a.position
	local between, touching = flat(offset), a.radius + b.radius
	if math.abs(offset.Y) > LEVEL or between.Magnitude > touching + TOUCH then
		return false
	end
	for index = 1, math.min(#a.recent, #b.recent) do
		local one, other = a.recent[index], b.recent[index]
		local difference = flat(one.velocity) - flat(other.velocity)
		if
			not (isRunning(one) or isRunning(other))
			or difference.Magnitude < GameConfig.Fall.StudentCrashSpeed - SNAP
		then
			continue
		end
		local way = difference.Unit
		local ahead = between:Dot(way)
		if ahead > 0 and (between - way * ahead).Magnitude <= touching * SQUARE_SHARE then
			return true
		end
	end
	return false
end

-- The same for either order of the two.
function Crash.pairKey(a: number, b: number): string
	return `{math.min(a, b)} {math.max(a, b)}`
end

-- last is when this pair last crashed, or nil.
function Crash.pairReady(last: number?, now: number): boolean
	return last == nil or now >= last + GameConfig.Fall.PairCooldown - SNAP
end

local function ease(part: number): number
	local u = math.clamp(part, 0, 1)
	return u * u * (3 - 2 * u)
end

-- How high the eyes are: down from where they were, and up again by the time movement returns. since
-- is how long this screen has shown the crash, and left is how long it still lasts.
function Crash.eyeHeight(since: number, left: number, from: number, up: number): number
	local ground, time = GameConfig.View.GroundEyeHeight, GameConfig.Fall.ViewTime
	local down = from + (ground - from) * ease(since / time)
	return down + (up - down) * ease(1 - left / time)
end

return Crash
