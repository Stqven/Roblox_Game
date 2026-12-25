-- The sound of the lamps, on this client only, with the Audio API: a hum from every working lamp and
-- a tick from a flickering one as it dips. A working lamp is a part holding a SurfaceLight named
-- Lamp; a dead one has none and is silent. Leave an id empty and that sound is simply left out.
local Workspace = game:GetService("Workspace")

-- The two places for audio ids. Both are from the Pro Sound Effects library on the Creator Store,
-- and each has a row in docs/assets.md.
local HUM_ASSET = "rbxassetid://9114245063" -- "Electric Hum 1 (SFX)"
local TICK_ASSET = "rbxassetid://9114247527" -- "Electricity Static 23 (SFX)", 0.4 s

-- Low, so that footsteps stay clearly louder. Players listen for them. Every lamp plays the same hum,
-- so it adds up: at these volumes the hum is about level with a tick, and below the tick's peaks.
local HUM_VOLUME = 0.02
local TICK_VOLUME = 0.2
-- Volume by distance in studs: silent from 30. A lamp is about 9 studs above a player's head.
local FALLOFF = { [0] = 1, [9] = 0.7, [15] = 0.35, [22] = 0.12, [30] = 0 }

local LampSound = {}

local function wire(source: Instance, target: Instance)
	local link = Instance.new("Wire")
	link.SourceInstance = source
	link.TargetInstance = target
	link.Parent = target
end

local function player(asset: string, volume: number, parent: Instance): AudioPlayer
	local audio = Instance.new("AudioPlayer")
	audio.Asset = asset
	audio.Volume = volume
	audio.Parent = parent
	return audio
end

-- Returns the function to call with a lamp's part when it dips.
function LampSound.start(map: Instance, listenerParent: Instance): (BasePart) -> ()
	local listener = Instance.new("AudioListener")
	listener.Parent = listenerParent
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = listenerParent
	wire(listener, output)

	-- One hum feeds every lamp, which keeps it cheap.
	local hum: AudioPlayer? = nil
	if HUM_ASSET ~= "" then
		local looped = player(HUM_ASSET, HUM_VOLUME, Workspace)
		looped.Looping = true
		hum = looped
	end

	local ticks: { [BasePart]: AudioPlayer } = {}
	for _, light in map:GetDescendants() do
		local lens = light.Parent
		if not (light:IsA("SurfaceLight") and light.Name == "Lamp" and lens and lens:IsA("BasePart")) then
			continue
		end
		local emitter = Instance.new("AudioEmitter")
		emitter:SetDistanceAttenuation(FALLOFF)
		emitter.Parent = lens
		if hum then
			wire(hum, emitter)
		end
		if TICK_ASSET ~= "" and lens:HasTag("SchoolKitFlicker") then
			local tick = player(TICK_ASSET, TICK_VOLUME, lens)
			wire(tick, emitter)
			ticks[lens] = tick
		end
	end
	if hum then
		hum:Play()
	end

	return function(lens: BasePart)
		local tick = ticks[lens]
		if tick then
			tick:Stop()
			tick.TimePosition = 0
			tick:Play()
		end
	end
end

return LampSound
