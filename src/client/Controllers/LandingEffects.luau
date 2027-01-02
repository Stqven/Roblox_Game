-- The thud of the local player's own landing, after more than a moment in the air. A wall run counts
-- as being in the air. It decides nothing and makes no game noise: someone knocked down by a hard fall
-- doesn't hear the noise of it, so this is what they hear.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Sprint = require(ReplicatedStorage.Shared.Movement.Sprint)

local LandingEffects = {}

-- PLACEHOLDER, see docs/assets.md: the wall step, lower. Empty plays nothing.
local SOUND = "rbxassetid://9114523161"
local VOLUME = 0.6
local PITCH = 0.75 -- times its speed, for a heavier step
-- TEMPORARY: every landing after this long, not only one from a wall jump or a fall.
local AFTER = 0.2 -- s in the air

-- For test places only: the landings sounded so far.
LandingEffects.landings = 0

local function newSound(parent: Instance): AudioPlayer?
	if SOUND == "" then
		return nil
	end
	local audio = Instance.new("AudioPlayer")
	audio.Name = "LandingSound"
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

function LandingEffects.start()
	local player = Players.LocalPlayer
	local sound = newSound(script)
	local last: Model? = nil
	local airFor = 0

	RunService.PreRender:Connect(function(delta: number)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local gone = not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") or root.Anchored
		if character ~= last or gone then
			last, airFor = character, 0
			return
		end
		if Sprint.inAir((humanoid :: Humanoid):GetState()) then
			airFor += delta
			return
		end
		if airFor > AFTER then
			LandingEffects.landings += 1
			if sound then
				sound.TimePosition = 0
				sound:Play()
			end
		end
		airFor = 0
	end)
end

return LandingEffects
