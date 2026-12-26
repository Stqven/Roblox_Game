-- Where the first-person view sits after the server has corrected the body: it stays where it was
-- and follows by critically damped smoothing, no faster than View.GlideSpeed and by no more than
-- View.GlideStepMax in one frame. Only the numbers: it reads and moves nothing itself.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local ViewGlide = {}

local CORRECTION = 0.15 -- studs of movement in one frame that speed doesn't explain
-- The same while the view is still catching up. This much and one step of the glide can fall in one
-- frame, and together they must stay under 0.2 studs.
local CORRECTION_GLIDING = 0.03
local GLIDING = 0.02 -- studs of gap that count as still catching up
local TELEPORTED = 10 -- studs; further than this is a placement, which isn't smoothed

-- What the body did last frame.
export type Body = { position: Vector3, velocity: Vector3, simTime: number }
export type Glide = { offset: Vector3, velocity: Vector3, last: Body? }

function ViewGlide.new(): Glide
	return { offset = Vector3.zero, velocity = Vector3.zero, last = nil }
end

-- The part of the body's movement that its speed doesn't account for. Both the frame's length and
-- the simulation's time are tried, because the body moves in whole simulation steps.
local function unexplained(last: Body, body: Body, delta: number): Vector3
	local average = (body.velocity + last.velocity) / 2
	local byFrame = (body.position - last.position) - average * delta
	local bySteps = (body.position - last.position) - average * math.clamp(body.simTime - last.simTime, 0, 0.1)
	return if bySteps.Magnitude < byFrame.Magnitude then bySteps else byFrame
end

-- A critically damped spring towards no gap, solved for this frame, then capped.
local function close(glide: Glide, delta: number)
	local omega = 2 / GameConfig.View.GlideTime
	local decay = math.exp(-omega * delta)
	local pull = (glide.velocity + glide.offset * omega) * delta
	local velocity = (glide.velocity - pull * omega) * decay
	local step = (glide.offset + pull) * decay - glide.offset
	local limit = math.min(GameConfig.View.GlideSpeed * delta, GameConfig.View.GlideStepMax)
	if step.Magnitude > limit then
		step = step.Unit * limit
		velocity = step / delta
	end
	glide.offset += step
	glide.velocity = velocity
end

-- Takes this frame's body and returns how far the view should be from where the body puts it.
function ViewGlide.step(glide: Glide, body: Body, delta: number): Vector3
	local moved = if glide.last then unexplained(glide.last, body, delta) else Vector3.zero
	glide.last = body
	local allowed = if glide.offset.Magnitude > GLIDING then CORRECTION_GLIDING else CORRECTION
	if delta > 0 then
		close(glide, delta)
	end
	if moved.Magnitude >= TELEPORTED then
		glide.offset, glide.velocity = Vector3.zero, Vector3.zero
	elseif moved.Magnitude > allowed then
		-- A second correction adds to the gap, and the glide keeps the speed it already has.
		glide.offset -= moved
		if glide.offset.Magnitude >= TELEPORTED then
			glide.offset, glide.velocity = Vector3.zero, Vector3.zero
		end
	end
	return glide.offset
end

return ViewGlide
