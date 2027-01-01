-- The rules of the slide, as pure maths. Times are in seconds on the clock of time(), yaws in
-- radians. SlideState applies them to a character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Slide = {}

local SNAP = 1e-6

export type Situation = {
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	held: boolean,
	holding: boolean,
	rooted: boolean,
	anchored: boolean,
	sliding: boolean,
	airborne: boolean,
	speed: number, -- measured along the floor, see entrySpeed
	endedAt: number, -- when the last slide ended, -1 before one
	now: number,
}

-- How fast a slide goes this long after it began.
function Slide.speedAt(elapsed: number): number
	local slide = GameConfig.Slide
	local part = math.clamp(elapsed / slide.Duration, 0, 1)
	return slide.StartSpeed + (slide.EndSpeed - slide.StartSpeed) * part
end

function Slide.isOver(startedAt: number, now: number): boolean
	return now - startedAt >= GameConfig.Slide.Duration - SNAP
end

-- How much of the pause after a cancel has run, from 0 to 1.
function Slide.standShare(startedAt: number, now: number): number
	local time = GameConfig.Slide.StandUpTime
	return if time > 0 then math.clamp((now - startedAt) / time, 0, 1) else 1
end

function Slide.isStoodUp(startedAt: number, now: number): boolean
	return now - startedAt >= GameConfig.Slide.StandUpTime - SNAP
end

-- The yaw after dt seconds of steering from yaw towards wanted, the short way round.
function Slide.turn(yaw: number, wanted: number, dt: number): number
	local most = math.rad(GameConfig.Slide.SteerRate) * dt
	local apart = math.atan2(math.sin(wanted - yaw), math.cos(wanted - yaw))
	return yaw + math.clamp(apart, -most, most)
end

-- How fast a body moves along the floor, whose normal is given. Up or down a slope that is more than its
-- level speed. The rise comes from the slope and never from the body's own rise or fall, so that a
-- jump or a drop adds nothing. meant is how fast the body is made to walk, which the slope can't bring
-- it above. Without a slope this is the level speed.
function Slide.entrySpeed(velocity: Vector3, normal: Vector3, meant: number): number
	local level = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	if normal.Y <= 0 then
		return level
	end
	local rise = -(velocity.X * normal.X + velocity.Z * normal.Z) / normal.Y
	return math.max(level, math.min(Vector3.new(velocity.X, rise, velocity.Z).Magnitude, meant))
end

-- Whether a new press may start a slide. The cost is not looked at here.
function Slide.canStart(situation: Situation): boolean
	return situation.status == "Alive"
		and situation.role ~= "None"
		and not situation.held
		and not situation.holding
		and not situation.rooted
		and not situation.anchored
		and not situation.sliding
		and not situation.airborne
		and (situation.endedAt < 0 or situation.now >= situation.endedAt + GameConfig.Slide.Cooldown - SNAP)
		and situation.speed >= GameConfig.Slide.MinEntrySpeed
end

return Slide
