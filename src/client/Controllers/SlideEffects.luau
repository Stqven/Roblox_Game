-- The sound of the local player's own slide: a scrape while it lasts. It decides nothing.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local SlideEffects = {}

local SOUND = "rbxassetid://9119197753" -- see docs/assets.md. Empty plays nothing.
local VOLUME = 0.6

-- For test places only: whether the scrape should be heard now.
SlideEffects.playing = false

local function newSound(parent: Instance): AudioPlayer?
	if SOUND == "" then
		return nil
	end
	local audio = Instance.new("AudioPlayer")
	audio.Name = "SlideSound"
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

function SlideEffects.start()
	local player = Players.LocalPlayer
	local sound = newSound(script)

	-- Looked at each frame, as a correction can change the attribute and change it back.
	RunService.PreRender:Connect(function()
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local sliding = character ~= nil
			and humanoid ~= nil
			and humanoid.Health > 0
			and character:GetAttribute("Sliding") == true
		if sliding == SlideEffects.playing then
			return
		end
		SlideEffects.playing = sliding
		if not sound then
			return
		end
		if sliding then
			sound.TimePosition = 0
			sound:Play()
		else
			sound:Stop()
		end
	end)
end

return SlideEffects
