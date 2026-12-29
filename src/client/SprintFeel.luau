-- What a Student feels of their own speed: a small bob, a wider view and louder steps, all from the
-- built-up gain. A slide has no bob and no steps. It moves no camera itself, and changes nothing
-- that the server reads.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Sprint = require(ReplicatedStorage.Shared.Movement.Sprint)

local SprintFeel = {}

local STRIDE = 7 -- studs of travel for one bob

export type Feel = {
	smooth: number, -- the gain, eased so that a sudden loss doesn't snap the view
	phase: number,
	role: unknown,
	camera: Camera?, -- the camera last widened
	steps: Instance?, -- the walking sound, and the loudness it had
	stepVolume: number,
}

local reducedMotion = false

-- No bob and no widening. The steps stay. For a setting that doesn't exist yet.
function SprintFeel.setReducedMotion(on: boolean)
	reducedMotion = on
end

function SprintFeel.new(): Feel
	return { smooth = 0, phase = 0, role = nil, camera = nil, steps = nil, stepVolume = 0 }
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
	feel.smooth, feel.phase = 0, 0
	if feel.camera then
		feel.camera.FieldOfView = GameConfig.View.FieldOfView
		feel.camera = nil
	end
	if feel.steps then
		(feel.steps :: any).Volume = feel.stepVolume
	end
end

-- Sets this frame's width of view and step loudness, and returns how far to bob the view.
function SprintFeel.step(
	feel: Feel,
	role: unknown,
	camera: Camera,
	humanoid: Humanoid,
	root: BasePart,
	delta: number
): Vector3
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
	if sliding then
		return Vector3.zero
	end

	if not Sprint.inAir(humanoid:GetState()) then
		local velocity = root.AssemblyLinearVelocity
		feel.phase = (feel.phase + Vector3.new(velocity.X, 0, velocity.Z).Magnitude * delta / STRIDE) % 1
	end
	-- Downwards only, so the view never rises above eye height.
	return Vector3.new(0, -GameConfig.View.BobHeight * motion * (1 - math.cos(2 * math.pi * feel.phase)) / 2, 0)
end

return SprintFeel
