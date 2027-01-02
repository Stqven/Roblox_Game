-- What a Student feels of their own speed: the view swings with their steps, widens, and the steps get
-- louder, all from the built-up gain. The view goes down as each foot lands and leans over that foot,
-- which draws a figure eight. A landing dips it, and the Chaser's too, unless the player wants less
-- motion. A slide has no bob and no steps. It moves no camera itself, and changes nothing
-- that the server reads.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Sprint = require(ReplicatedStorage.Shared.Movement.Sprint)
local ReducedMotion = require(script.Parent.ReducedMotion)

local SprintFeel = {}

local LOWEST = 0.04 -- of a loop of two steps after a foot lands, where the view is lowest
local LAND_DIP, LAND_TIME, LAND_AFTER = 0.08, 0.15, 0.2 -- studs, s, and s in the air before it counts
-- The throw: s, studs to the right, studs up, and degrees of roll.
local THROW_VIEW = {
	{ 0, 0, 0, 0 },
	{ 0.34, 0.15, -0.12, -2.5 },
	{ 0.58, -0.08, -0.3, 2 },
	{ 0.78, -0.12, -0.45, 3 },
	{ 1.3, 0, 0, 0 },
}
local SETTLE = 0.1 -- s, for the swing to come and go

export type Feel = {
	smooth: number, -- the gain, eased so that a sudden loss doesn't snap the view
	ground: number, -- 1 while running on the floor, 0 in the air or a slide, eased
	airFor: number, -- s
	landFor: number, -- s since the last landing
	role: unknown,
	camera: Camera?, -- the camera last widened
	steps: Instance?, -- the walking sound, and the loudness it had
	stepVolume: number,
}

local reducedMotion = false

-- For test places only: how far the last step's landing dip took the view down, in studs.
SprintFeel.dip = 0

-- No swing, no dip and no widening. The steps stay. For a setting that doesn't exist yet.
function SprintFeel.setReducedMotion(on: boolean)
	reducedMotion = on
end

function SprintFeel.new(): Feel
	return {
		smooth = 0,
		ground = 0,
		airFor = 0,
		landFor = math.huge,
		role = nil,
		camera = nil,
		steps = nil,
		stepVolume = 0,
	}
end

-- Scales the character's own walking sound, whichever kind of audio object it is.
local function setStepLoudness(feel: Feel, root: BasePart, scale: number)
	local steps = root:FindFirstChild("Running")
	if not steps or not (steps:IsA("Sound") or steps:IsA("AudioPlayer")) then
		return
	end
	local sound = steps :: any
	if feel.steps ~= (steps :: Instance) then
		feel.steps, feel.stepVolume = steps, sound.Volume
	end
	sound.Volume = feel.stepVolume * scale
end

-- Puts the view and the steps back, for when this view is no longer in use.
function SprintFeel.reset(feel: Feel)
	feel.smooth, feel.ground, feel.airFor, feel.landFor = 0, 0, 0, math.huge
	if feel.camera then
		feel.camera.FieldOfView = GameConfig.View.FieldOfView
		feel.camera = nil
	end
	if feel.steps then
		(feel.steps :: any).Volume = feel.stepVolume
	end
end

-- Sets this frame's width of view and step loudness. Returns how far to move the view, to its right
-- and up, and how far to roll it, in radians. phase is where the body is in its steps: the left foot
-- lands at 0 and the right one at 0.5.
function SprintFeel.step(
	feel: Feel,
	role: unknown,
	camera: Camera,
	humanoid: Humanoid,
	root: BasePart,
	phase: number,
	delta: number
): (Vector2, number)
	if role ~= feel.role then
		feel.role = role
		SprintFeel.reset(feel)
	end
	local character = humanoid.Parent
	local gain = if role == "Student" and character then character:GetAttribute("SprintGain") else 0
	local target = if type(gain) == "number" then gain else 0
	feel.smooth += (target - feel.smooth) * (1 - math.exp(-delta / GameConfig.View.EyeMoveTime))

	local motion = if reducedMotion then 0 else feel.smooth
	camera.FieldOfView = GameConfig.View.FieldOfView + GameConfig.View.SprintViewAdd * motion
	feel.camera = camera
	local sliding = character ~= nil and character:GetAttribute("Sliding") == true
	local loudness = 1 + (GameConfig.Sound.SprintStepVolume - 1) * feel.smooth
	setStepLoudness(feel, root, if sliding then 0 else loudness)

	local flying = Sprint.inAir(humanoid:GetState())
	if flying and not sliding then
		feel.airFor += delta
	else
		if feel.airFor > LAND_AFTER and not sliding then
			feel.landFor = 0
		end
		feel.airFor = 0
	end
	feel.landFor += delta
	local step = delta / SETTLE
	feel.ground = math.clamp(feel.ground + (if flying or sliding then -step else step), 0, 1)
	SprintFeel.dip = 0
	if reducedMotion then
		return Vector2.zero, 0
	end
	local dip = 0
	if feel.landFor < LAND_TIME and not ReducedMotion.isOn() then
		dip = LAND_DIP * math.sin(math.pi * feel.landFor / LAND_TIME)
	end
	if role == "Chaser" or role == "Student" then
		SprintFeel.dip = dip
	end
	if role == "Chaser" then
		return Vector2.new(0, -dip), 0
	elseif role ~= "Student" then
		return Vector2.zero, 0
	end

	local view = GameConfig.View
	local swing = motion * feel.ground
	local down = view.BobHeight * swing * (1 + math.cos(4 * math.pi * (phase - LOWEST))) / 2
	down += dip
	local side = -math.cos(2 * math.pi * (phase - LOWEST))
	-- Downwards only, so the view never rises above eye height, and never further than one bob.
	return Vector2.new(view.SwayWidth * swing * side, -math.min(down, view.BobHeight)),
		-math.rad(view.SwayRoll) * swing * side
end

-- What the Chaser feels of her own throw: the view sinks back with the draw, drops through with the
-- step, and comes up again. How far to move it and to roll it, as step does, this many seconds in.
function SprintFeel.throw(elapsed: number): (Vector2, number)
	if reducedMotion then
		return Vector2.zero, 0
	end
	local last = THROW_VIEW[1]
	for _, key in THROW_VIEW do
		if elapsed < key[1] then
			local u = math.clamp((elapsed - last[1]) / (key[1] - last[1]), 0, 1)
			u = u * u * (3 - 2 * u)
			local side, up, roll =
				last[2] + (key[2] - last[2]) * u, last[3] + (key[3] - last[3]) * u, last[4] + (key[4] - last[4]) * u
			return Vector2.new(side, up), math.rad(roll)
		end
		last = key
	end
	return Vector2.zero, 0
end

return SprintFeel
