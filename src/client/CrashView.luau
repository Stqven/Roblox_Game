-- What a Student sees of their own crash: the view drops to the floor, shakes a little, and is level
-- again when they can move. It never rolls, and they can still look around. With reduced motion it
-- drops without the shake. It moves no camera itself: ViewController does.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Crash = require(ReplicatedStorage.Shared.Movement.Crash)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local SprintFeel = require(script.Parent.SprintFeel)

local CrashView = {}

local SHAKE_TIME = 0.4 -- s
local SHAKE_SIDE, SHAKE_UP = 55, 71 -- radians/s

-- The crash being shown.
local shown: Model? = nil
local shownUntil = -1
local from = 0
local since = 0

-- How far the view shakes, to its right and up, this long after the crash. Never more than ShakeMax.
function CrashView.shake(elapsed: number): Vector2
	if SprintFeel.isReducedMotion() or elapsed >= SHAKE_TIME then
		return Vector2.zero
	end
	local size = GameConfig.View.ShakeMax * math.sqrt(0.5) * (1 - elapsed / SHAKE_TIME)
	return Vector2.new(math.sin(elapsed * SHAKE_SIDE), math.sin(elapsed * SHAKE_UP)) * size
end

-- Call once a frame. height is where the eyes are now. Returns where to put them and how far to
-- shake, or nil while the character isn't down.
function CrashView.step(
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	height: number,
	delta: number
): (number?, Vector2)
	local untilTime = Knockdown.untilTime(character)
	if untilTime < 0 then
		shown = nil
		return nil, Vector2.zero
	end
	if shown ~= character or shownUntil ~= untilTime then
		shown, shownUntil, from, since = character, untilTime, height, 0
	end
	since += delta
	local view = GameConfig.View
	local up = if LowBody.canStand(humanoid, root) then view.StandEyeHeight else view.SlideEyeHeight
	return Crash.eyeHeight(since, untilTime - time(), from, up), CrashView.shake(since)
end

return CrashView
