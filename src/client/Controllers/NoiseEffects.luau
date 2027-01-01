-- Plays the sound of a noise where it was made. The server tells only the players in range. The sound
-- belongs to the place and not to who made it, so it goes on if they leave. It decides nothing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Noise = require(ReplicatedStorage.Shared.Noise)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local NoiseEffects = {}

-- PLACEHOLDERS, see docs/assets.md. An empty id plays nothing.
local SOUNDS: { [string]: { id: string, volume: number } } = {
	TaskMistake = { id = "rbxassetid://9126003568", volume = 1 },
	StudentCrash = { id = "rbxassetid://9113524237", volume = 1 },
	StayingDown = { id = "rbxassetid://9119079222", volume = 0.8 },
	HardFall = { id = "rbxassetid://9113480917", volume = 1 },
}
local FULL_VOLUME_RADIUS = 6 -- studs
local LONGEST = 8 -- s, after which a sound that never ended is removed

-- For test places only: told of each noise that reaches this screen, with its sound if it has one.
NoiseEffects.observer = nil :: ((kind: string, position: Vector3, audio: AudioPlayer?) -> ())?

-- Loaded early, so that the first noise is heard in time.
local loaded: { [string]: AudioPlayer } = {}

local function load()
	for kind, sound in SOUNDS do
		if sound.id == "" then
			continue
		end
		local audio = Instance.new("AudioPlayer")
		audio.Name = kind
		audio.Asset = sound.id
		audio.Volume = sound.volume
		audio.Parent = script
		loaded[kind] = audio
	end
end

local function play(kind: Noise.Kind, position: Vector3): AudioPlayer?
	local original = loaded[kind]
	if not original then
		return nil
	end
	local source = Instance.new("Part")
	source.Name = "NoiseSource"
	source.Anchored = true
	source.CanCollide = false
	source.CanQuery = false
	source.CanTouch = false
	source.Transparency = 1
	source.Size = Vector3.one * 0.2
	source.Position = position

	local audio = original:Clone()
	audio.Parent = source
	local emitter = Instance.new("AudioEmitter")
	emitter:SetDistanceAttenuation({ [FULL_VOLUME_RADIUS] = 1, [Noise.radius(kind)] = 0 })
	emitter.Parent = source
	local wire = Instance.new("Wire")
	wire.SourceInstance = audio
	wire.TargetInstance = emitter
	wire.Parent = source
	source.Parent = Workspace

	audio.Ended:Once(function()
		source:Destroy()
	end)
	task.delay(LONGEST, source.Destroy, source)
	audio:Play()
	return audio
end

function NoiseEffects.start()
	load()
	local remote = Remotes.get("NoiseMade") :: RemoteEvent
	remote.OnClientEvent:Connect(function(kind: Noise.Kind, position: Vector3)
		local audio = play(kind, position)
		local observer = NoiseEffects.observer
		if observer then
			observer(kind, position, audio)
		end
	end)
end

return NoiseEffects
