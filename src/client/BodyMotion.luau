-- How a body moves: which clips play, how much of each, and how they mix. Only the numbers: it reads and
-- moves nothing itself. BodyAnimator feeds it and puts the result on a character's joints.
--
-- Steps go by the distance covered and not by time, so that the feet don't skate.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Clips = require(ReplicatedStorage.Shared.Movement.BodyClips) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local BodyMotion = {}

local JOG, SPRINT = GameConfig.Student.WalkSpeed, GameConfig.Student.SprintSpeed
local WALK = 7 -- studs a second, up to which it only walks
local STILL, MOVING = 0.5, 4 -- studs a second, from standing to steps
local SMALLEST_STEP = 0.6 -- the share of a whole step at the slowest walk
local SMOOTH = 0.07 -- s, for the speed and the way she moves
local SLIDE_IN, SLIDE_OUT = 0.13, 0.16 -- s
local SLIDE_DUCK = 0.03 -- s, the way down with something low overhead
local DUCKED = 0.25 -- s into the slide clip, where the body is all the way down
-- s into and out of getting up from a cancelled slide. In is no shorter: the left arm turns most of the way
-- round from the slide to the floor, and would snap.
local STAND_IN, STAND_OUT = 0.14, 0.1
local AIR_IN, AIR_OUT = 0.1, 0.1 -- s
local REAL_JUMP = 0.2 -- s in the air. A shorter one is a kerb and has no landing
local QUIET_IN, QUIET_TOP = 0.2, 12 -- s to sink into her sneak, and studs a second it is too fast for
local HIPS_TURN = 0.7 -- the share of a sideways step that the hips turn to
-- In your own view the arms pump lower and further ahead, or the hands would fill the screen.
local OWN_UPPER, OWN_ELBOW = CFrame.Angles(math.rad(-30), 0, 0), CFrame.Angles(math.rad(-52), 0, 0)
-- And the arms reach higher in the push off the floor, or the hands would be under the screen.
local OWN_PUSH = math.rad(30)
local OWN_PUSH_UNTIL, OWN_PUSH_GONE = 0.35, 0.65 -- shares of getting up
-- Her sneak holds its hands wide for her own model. In your own view they come in and up, to stay in sight.
local OWN_SNEAK_IN, OWN_SNEAK_BEND = math.rad(35), math.rad(32)
local ARMS = { "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand" }
local MOST_TURN = math.rad(65)
local TURN_RATE = math.rad(600) -- a second, for the hips

export type Pose = { hips: Vector3, turns: { [string]: CFrame } }
export type Input = {
	velocity: Vector3, -- in the body's own space
	low: boolean,
	tight: boolean, -- something overhead or just ahead is too low to stand under
	slideTurn: number, -- radians from the way the body faces to the way it slides
	grounded: boolean,
	held: boolean,
	own: boolean, -- the body of the player at this screen
	hers: boolean?, -- the Chaser's body, whose long arms have a swing of their own
	quiet: boolean?, -- the Chaser's quiet walk
	chasing: boolean?, -- she has spotted someone
	busy: boolean?, -- in a grab, a throw or a wall run, or holding someone
	standUp: number?, -- how far she has got up from a cancelled slide, from 0 to 1, or nil if not at it
}
export type State = {
	clock: number,
	phase: number, -- from 0 to 1. The left foot lands at 0 and the right one at 0.5
	velocity: Vector3,
	turn: number, -- radians the hips are turned from the way the body faces
	backwards: boolean,
	slide: number,
	slideFor: number,
	air: number,
	airFor: number,
	rising: boolean,
	stand: number, -- how much of getting up there is
	standShare: number, -- how far it last got, to fade out from
	standFrom: Pose?, -- the pose it began from
	standTaken: number, -- how far it has gone from that pose into the clip
	last: Pose?, -- the pose of the step before
	landFor: number,
	landing: number,
	quiet: number, -- how much of the sneak there is
	creep: number, -- how much of her steps show over standing still, as the sneak eases it
	chasing: boolean?, -- as last seen, or nil before that
	spotFor: number, -- s since she spotted someone
}

type Clip = { frames: number, length: number, loops: boolean, hips: { Vector3 }, turns: { [string]: { CFrame } } }

local function numbers(text: string): { number }
	local list = {}
	for value in string.gmatch(text, "-?%d+") do
		table.insert(list, (tonumber(value) :: number) / 10000)
	end
	return list
end

local clips: { [string]: Clip } = {}
for name, data in Clips do
	local hips, turns = {}, {}
	local moved = numbers(data.hips)
	for frame = 0, data.frames - 1 do
		hips[frame + 1] = Vector3.new(moved[frame * 3 + 1], moved[frame * 3 + 2], moved[frame * 3 + 3])
	end
	for part, text in data.turns do
		local values, list = numbers(text), {}
		for frame = 0, data.frames - 1 do
			local at = frame * 4
			list[frame + 1] = CFrame.new(0, 0, 0, values[at + 1], values[at + 2], values[at + 3], values[at + 4])
		end
		turns[part] = list
	end
	clips[name] = { frames = data.frames, length = data.length, loops = data.loops, hips = hips, turns = turns }
end

-- A clip at a moment from 0 to 1.
function BodyMotion.sample(name: string, at: number): Pose
	local clip = clips[name]
	local spot = if clip.loops then (at % 1) * clip.frames else math.clamp(at, 0, 1) * (clip.frames - 1)
	local frame = math.floor(spot)
	local share = spot - frame
	local a = frame % clip.frames + 1
	local b = if clip.loops then (frame + 1) % clip.frames + 1 else math.min(frame + 2, clip.frames)
	local turns = {}
	for part, list in clip.turns do
		turns[part] = list[a]:Lerp(list[b], share)
	end
	return { hips = clip.hips[a]:Lerp(clip.hips[b], share), turns = turns }
end

local function mix(a: Pose, b: Pose, share: number): Pose
	if share <= 0 then
		return a
	elseif share >= 1 then
		return b
	end
	local turns = {}
	for part, turn in a.turns do
		turns[part] = turn:Lerp(b.turns[part], share)
	end
	return { hips = a.hips:Lerp(b.hips, share), turns = turns }
end

local function smooth(share: number): number
	local t = math.clamp(share, 0, 1)
	return t * t * (3 - 2 * t)
end

local function approach(from: number, to: number, step: number): number
	return if from < to then math.min(from + step, to) else math.max(from - step, to)
end

function BodyMotion.new(): State
	return {
		clock = 0,
		phase = 0,
		velocity = Vector3.zero,
		turn = 0,
		backwards = false,
		slide = 0,
		slideFor = 0,
		air = 0,
		airFor = 0,
		rising = false,
		stand = 0,
		standShare = 0,
		standFrom = nil,
		standTaken = 0,
		last = nil,
		landFor = math.huge,
		landing = 0,
		quiet = 0,
		creep = 0,
		chasing = nil,
		spotFor = math.huge,
	}
end

-- Steps on the floor, from standing still to a sprint, in any direction.
local function steps(state: State, own: boolean, hers: boolean, delta: number): Pose
	local flat = Vector3.new(state.velocity.X, 0, state.velocity.Z)
	local speed = flat.Magnitude
	local moving = smooth((speed - STILL) / (MOVING - STILL))
	local brisk = math.clamp((speed - WALK) / (JOG - WALK), 0, 1)
	local fast = math.clamp((speed - JOG) / (SPRINT - JOG), 0, 1)
	-- Below a whole walk the steps are shorter.
	local size = math.clamp(speed / WALK, SMALLEST_STEP, 1)

	-- The hips turn to the way it goes, and backwards the steps run in reverse.
	local turn = if speed > STILL then math.atan2(-flat.X, -flat.Z) else 0
	-- It takes a little more to change over than to stay, so that it can't flicker between the two.
	state.backwards = math.abs(turn) > math.rad(if state.backwards then 80 else 100)
	if state.backwards then
		turn -= math.sign(turn) * math.pi
	end
	local way = if state.backwards then -1 else 1
	state.turn = approach(state.turn, math.clamp(turn * HIPS_TURN, -MOST_TURN, MOST_TURN) * moving, TURN_RATE * delta)
	turn = state.turn

	local walk, jog, sprint = clips.Walk.length, clips.Jog.length, clips.Sprint.length
	local loop = walk + (jog - walk) * brisk + (sprint - jog) * fast
	local quiet = smooth(state.quiet)
	loop = (loop + (clips.Quiet.length - loop) * quiet) * size
	state.phase = (state.phase + way * speed * delta / loop) % 1

	local idle = BodyMotion.sample("Idle", state.clock / clips.Idle.length)
	local share = moving * (0.35 + 0.65 * (size - SMALLEST_STEP) / (1 - SMALLEST_STEP))
	-- Her arms are far from hanging in the sneak, so she sinks into it and gets up again no faster than this.
	state.creep = approach(state.creep, share, delta / QUIET_IN)
	share += (state.creep - share) * quiet
	if share <= 0 then
		return idle
	end
	local pose = if fast > 0
		then mix(BodyMotion.sample("Jog", state.phase), BodyMotion.sample("Sprint", state.phase), fast)
		else mix(BodyMotion.sample("Walk", state.phase), BodyMotion.sample("Jog", state.phase), brisk)
	-- On her own screen the wide swing would be out of sight, so there she keeps the other one.
	if hers and not own and fast < 1 then
		local arms = BodyMotion.sample("Prowl", state.phase).turns
		for _, part in ARMS do
			pose.turns[part] = pose.turns[part]:Lerp(arms[part], 1 - fast)
		end
	end
	if quiet > 0 then
		pose = mix(pose, BodyMotion.sample("Quiet", state.phase), quiet)
	end
	if own then
		for side, sign in { Left = -1, Right = 1 } :: { [string]: number } do
			pose.turns[side .. "UpperArm"] *= OWN_UPPER
			local inward = CFrame.Angles(0, OWN_SNEAK_IN * sign * quiet, 0)
			local bend = OWN_ELBOW * CFrame.Angles(OWN_SNEAK_BEND * quiet, 0, 0)
			pose.turns[side .. "LowerArm"] = inward * pose.turns[side .. "LowerArm"] * bend
		end
	end
	pose = mix(idle, pose, share)
	if turn ~= 0 then
		local turned = CFrame.Angles(0, turn, 0)
		pose.turns.LowerTorso = turned * pose.turns.LowerTorso
		-- The chest and the eyes stay on what is ahead.
		pose.turns.UpperTorso = turned:Inverse() * pose.turns.UpperTorso
	end
	return pose
end

-- Takes what the body does now and returns how to pose it.
function BodyMotion.step(state: State, input: Input, delta: number): Pose
	state.clock += delta
	state.velocity = state.velocity:Lerp(input.velocity, 1 - math.exp(-delta / SMOOTH))
	local sneaks = input.quiet == true and state.velocity.Magnitude < QUIET_TOP
	state.quiet = approach(state.quiet, if sneaks then 1 else 0, delta / QUIET_IN)
	local pose = steps(state, input.own, input.hers == true, delta)

	-- She spots someone: once, as a chase begins, and only with her chest and arms, so her steps go on.
	-- A grab, a throw, a hold or a wall run goes first. Not on her own screen, where her arms would fill the view.
	state.spotFor += delta
	if input.chasing and state.chasing == false and not (input.busy or input.low or input.own) then
		state.spotFor = 0
	end
	state.chasing = input.chasing == true
	BodyMotion.act(pose, "Spot", state.spotFor, nil, smooth(state.quiet))

	-- In the air.
	local flying = not input.grounded and not input.low and not input.held
	if flying then
		if state.airFor == 0 then
			state.rising = input.velocity.Y > 1
		end
		state.airFor += delta
	else
		if state.airFor > REAL_JUMP and input.grounded and not input.low then
			state.landFor = 0
			-- A run carries on through it.
			state.landing = 1 - 0.55 * math.clamp(input.velocity.Magnitude / SPRINT, 0, 1)
		end
		state.airFor = 0
	end
	state.air = approach(state.air, if flying then 1 else 0, delta / (if flying then AIR_IN else AIR_OUT))
	if state.air > 0 then
		local fall = BodyMotion.sample("Fall", state.clock / clips.Fall.length)
		local since = state.airFor / clips.Jump.length
		local flight = if state.rising and flying
			then mix(BodyMotion.sample("Jump", since), fall, smooth((since - 0.8) / 0.8))
			else fall
		pose = mix(pose, flight, smooth(state.air))
	end
	if state.landFor < clips.Land.length then
		local at = state.landFor / clips.Land.length
		pose = mix(pose, BodyMotion.sample("Land", at), state.landing * smooth(at / 0.2) * smooth((1 - at) / 0.4))
		state.landFor += delta
	end

	-- Getting up from a cancelled slide, with a push off the floor. It goes straight there, at an even pace,
	-- from the pose on screen as it began. Fading the slide out over it instead would swing limbs that are
	-- nearly half a turn apart one way and then the other.
	if input.standUp then
		if state.stand < 1 then
			state.standFrom, state.standTaken, state.stand = state.last or pose, 0, 1
			-- The slide is in that pose already.
			state.slide = 0
		end
		state.standShare = input.standUp
	else
		state.stand = approach(state.stand, 0, delta / STAND_OUT)
	end
	if state.stand > 0 then
		local up = BodyMotion.sample("StandUp", state.standShare)
		if input.own then
			local share = smooth((OWN_PUSH_GONE - state.standShare) / (OWN_PUSH_GONE - OWN_PUSH_UNTIL))
			local reach = CFrame.Angles(OWN_PUSH * share, 0, 0)
			up.turns.LeftUpperArm *= reach
			up.turns.RightUpperArm *= reach
		end
		state.standTaken = approach(state.standTaken, 1, delta / STAND_IN)
		pose = mix(pose, mix(state.standFrom :: Pose, up, state.standTaken), smooth(state.stand))
	end

	-- Held: hanging from her hand.
	if input.held then
		pose = BodyMotion.sample("Fall", state.clock / clips.Fall.length / 1.5)
	end

	-- A slide.
	if input.low then
		state.slideFor = if state.slide == 0 then 0 else state.slideFor + delta
	end
	local down = if input.tight then SLIDE_DUCK else SLIDE_IN
	if input.low and input.tight then
		state.slideFor = math.max(state.slideFor, DUCKED)
	end
	state.slide = approach(state.slide, if input.low then 1 else 0, delta / (if input.low then down else SLIDE_OUT))
	if state.slide > 0 then
		local low = BodyMotion.sample("Slide", state.slideFor / clips.Slide.length)
		low.turns.LowerTorso = CFrame.Angles(0, input.slideTurn, 0) * low.turns.LowerTorso
		pose = mix(pose, low, smooth(state.slide))
	end
	state.last = pose
	return pose
end

-- How much of a body's steps are her sneak, from 0 to 1.
function BodyMotion.sneaking(state: State): number
	return smooth(state.quiet)
end

-- Whether a body is reacting to someone it spotted.
function BodyMotion.spotting(state: State): boolean
	return state.spotFor < clips.Spot.length
end

local ACT_IN, ACT_OUT = 0.05, 0.25 -- s
-- s, from her sneak, where her arms are far from where these begin. A grab has to be all there before its
-- arm shoots out, at 0.12 s.
local SNEAK_IN: { [string]: number } = { Grab = 0.12, Spot = 0.15, Notice = 0.15 }
BodyMotion.THROW_RELEASE = 0.55 -- s into the throw, where the hand lets go. See tools/body/clips.py
local LOWER = {
	"LowerTorso",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}
local UPPER = {
	"UpperTorso",
	"Head",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
}

-- Puts a clip that isn't steps, this many seconds in, over a pose. Each takes the chest and arms, and the
-- legs carry on. Only a throw takes the whole body. stride, from 0 to 1, is how much of its step there is
-- room for. sneak, from 0 to 1, is how much of the pose is her sneak. Returns false once it is over.
function BodyMotion.act(pose: Pose, name: string, elapsed: number, stride: number?, sneak: number?): boolean
	local length = clips[name].length
	if elapsed < 0 or elapsed >= length then
		return false
	end
	local over = BodyMotion.sample(name, elapsed / length)
	local rise = ACT_IN + ((SNEAK_IN[name] or ACT_IN) - ACT_IN) * (sneak or 0)
	local share = math.min(smooth(elapsed / rise), smooth((length - elapsed) / ACT_OUT))
	for _, part in UPPER do
		pose.turns[part] = pose.turns[part]:Lerp(over.turns[part], share)
	end
	if name == "Throw" then
		local step = share * (stride or 1)
		for _, part in LOWER do
			pose.turns[part] = pose.turns[part]:Lerp(over.turns[part], step)
		end
		pose.hips = pose.hips:Lerp(over.hips, step)
	end
	return true
end

return BodyMotion
