-- The bump that the local player hears when another Student crashed into them, so that they know it
-- wasn't the Chaser. A wall makes no sound here. It decides nothing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)

local CrashEffects = {}

local SOUND = "rbxassetid://9113524237" -- see docs/assets.md. Empty plays nothing.
local VOLUME = 0.7

-- For test places only: how many bumps have been played.
CrashEffects.bumps = 0

local function newSound(parent: Instance): AudioPlayer?
	if SOUND == "" then
		return nil
	end
	local audio = Instance.new("AudioPlayer")
	audio.Name = "BumpSound"
	audio.Asset = SOUND
	audio.Volume = VOLUME
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = audio
	local wire = Instance.new("Wire")
	wire.SourceInstance = audio
	wire.TargetInstance = output
	wire.Parent = audio
	audio.Parent = parent
	return audio
end

function CrashEffects.start()
	local player = Players.LocalPlayer
	local sound = newSound(script)
	local heard = -1

	-- Looked at each frame, as a correction can change the attributes and change them back.
	RunService.PreRender:Connect(function()
		local character = player.Character
		local untilTime = if character then Knockdown.untilTime(character) else -1
		if not character or untilTime < 0 or untilTime == heard or character:GetAttribute("KnockedBy") ~= "Student" then
			return
		end
		heard = untilTime
		CrashEffects.bumps += 1
		if sound then
			sound.TimePosition = 0
			sound:Play()
		end
	end)
end

return CrashEffects
