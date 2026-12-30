-- What the local player sees and hears of their own wall run: the view leans away from the wall, and
-- steps sound sharper than on the floor. It decides nothing. With reduced motion there is no lean.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ReducedMotion = require(script.Parent.Parent.ReducedMotion)

local WallRunEffects = {}

local SOUND = "rbxassetid://9114523161" -- see docs/assets.md. Empty plays nothing.
local VOLUME = 0.6
local PITCH = 1.3 -- times its speed, for a sharper step
local STRIDE = 7 -- studs between steps

-- For test places only: the lean now, in degrees, above 0 to the left, and the steps sounded so far.
WallRunEffects.lean = 0
WallRunEffects.steps = 0

local function newSound(parent: Instance): AudioPlayer?
	if SOUND == "" then
		return nil
	end
	local audio = Instance.new("AudioPlayer")
	audio.Name = "WallStepSound"
	audio.Asset = SOUND
	audio.Volume = VOLUME
	audio.PlaybackSpeed = PITCH
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = audio
	local wire = Instance.new("Wire")
	wire.SourceInstance = audio
	wire.TargetInstance = output
	wire.Parent = audio
	audio.Parent = parent
	return audio
end

function WallRunEffects.start()
	local player = Players.LocalPlayer
	local sound = newSound(script)
	local travelled = 0
	local last: Vector3? = nil

	-- After everything that reads the view's right vector, which the lean tips.
	RunService:BindToRenderStep("WallRunEffects", Enum.RenderPriority.Camera.Value + 3, function(delta: number)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local camera = Workspace.CurrentCamera
		local running = character ~= nil
			and humanoid ~= nil
			and humanoid.Health > 0
			and character:GetAttribute("WallRunning") == true
		-- A camera that something else is using is left alone.
		local ours = camera ~= nil and camera.CameraType == Enum.CameraType.Custom and camera.CameraSubject == humanoid

		-- A wall on the right tips the head to the left.
		local target = 0
		if running and ours and not ReducedMotion.isOn() then
			local side = ((character :: Model):GetAttribute("WallRunSide") or 0) :: any
			target = side * GameConfig.View.WallTilt
		end
		local most = GameConfig.View.WallTilt / GameConfig.View.WallTiltTime * delta
		local lean = WallRunEffects.lean
		lean += math.clamp(target - lean, -most, most)
		-- At once without the view, or with reduced motion.
		if not ours or ReducedMotion.isOn() then
			lean = 0
		end
		WallRunEffects.lean = lean
		if camera and lean ~= 0 then
			camera.CFrame *= CFrame.Angles(0, 0, math.rad(lean))
		end

		if not running or not root or not root:IsA("BasePart") then
			last, travelled = nil, 0
			return
		end
		local position = root.Position
		if last then
			travelled += Vector3.new(position.X - last.X, 0, position.Z - last.Z).Magnitude
		end
		-- A step as the run begins, and one each stride after.
		if not last or travelled >= STRIDE then
			travelled %= STRIDE
			WallRunEffects.steps += 1
			if sound then
				sound.TimePosition = 0
				sound:Play()
			end
		end
		last = position
	end)
end

return WallRunEffects
