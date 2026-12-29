-- The sound of the Chaser's footsteps, so that Students hear where she is. Each client makes its own,
-- one for each stretch she has moved on that screen. Walking and running carry a set distance. Sneaking
-- makes no sound for others, and a soft one for her.
--
-- Her steps replace the engine's own walking sound, which is muted on her body. Everyone else keeps it.
-- The engine's camera listener is what hears them, so left and right follow the view, also for someone
-- who is watching another player.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Speed = require(ReplicatedStorage.Shared.Movement.Speed)

local ChaserSteps = {}

export type Kind = "Walk" | "Run" | "Quiet"

-- Free sound effects from the Creator Store. See docs/assets.md. Never the same one twice running.
local SOUNDS: { string } = {
	"rbxassetid://9114523161",
	"rbxassetid://9114523345",
	"rbxassetid://9114523358",
	"rbxassetid://9114523636",
	"rbxassetid://9114523612",
}

local FULL_VOLUME_RADIUS = 6 -- studs
local JUMPED = 5 -- studs in a frame. More is a move by the server and not a stride
local STOPPED = 1 -- studs/s
local SPEED_TIME = 0.1 -- s her speed is averaged over
local FLOOR_REACH = 1.5 -- studs below her feet that still count as standing
-- Between her walk and her slowest run.
local RUN_FROM = (GameConfig.Chaser.WalkSpeed + GameConfig.Chaser.NoiseSpeed) / 2

-- For test places only: told of each step as it plays.
ChaserSteps.observer = nil :: ((Player, Kind, Vector3) -> ())?

type Speaker = { part: BasePart, emitter: AudioEmitter, tone: AudioEqualizer, sounds: { AudioPlayer }, last: number }
type Watched = {
	character: Model,
	at: Vector3,
	travelled: number, -- studs since the last step, walking or running
	sneaked: number, -- the same while quiet
	speed: number,
	muted: Instance, -- the engine's walking sound and the loudness it had, or the character until there is one
	volume: number,
}

local speaker: Speaker? = nil
local watched: { [Player]: Watched } = {}

local function wire(from: Instance, to: Instance)
	local link = Instance.new("Wire")
	link.SourceInstance = from
	link.TargetInstance = to
	link.Parent = from
end

local function newSpeaker(): Speaker
	local part = Instance.new("Part")
	part.Name = "ChaserSteps"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.one

	local emitter = Instance.new("AudioEmitter")
	emitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.Linear
	emitter.Parent = part
	local tone = Instance.new("AudioEqualizer")
	tone.Parent = part
	wire(tone, emitter)

	local sounds = {}
	for _, id in SOUNDS do
		local audio = Instance.new("AudioPlayer")
		audio.Asset = id
		audio.Parent = part
		wire(audio, tone)
		table.insert(sounds, audio)
	end
	part.Parent = Workspace
	return { part = part, emitter = emitter, tone = tone, sounds = sounds, last = 0 }
end

-- The floor under her feet, or nil while she is in the air.
local function floorBelow(character: Model, root: BasePart): Vector3?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local ground = { Workspace:FindFirstChild("Map"), Workspace:FindFirstChild("Baseplate") }
	if not humanoid then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = ground :: any
	local reach = root.Size.Y / 2 + humanoid.HipHeight + FLOOR_REACH
	local hit = Workspace:Raycast(root.Position, Vector3.new(0, -reach, 0), params)
	return if hit then hit.Position else nil
end

local function play(player: Player, kind: Kind, place: Vector3)
	local config = GameConfig.Sound
	local own = player == Players.LocalPlayer
	local made = speaker or newSpeaker()
	speaker = made

	local count = #made.sounds
	if count > 0 then
		local pick = if made.last == 0 then math.random(count) else (made.last - 1 + math.random(count - 1)) % count + 1
		made.last = pick
		made.part.Position = place
		local radius = if kind == "Run" then config.RunRadius else config.WalkRadius
		made.emitter.DistanceAttenuationBounds = NumberRange.new(FULL_VOLUME_RADIUS, radius)

		-- Duller the further behind the listener it is, so that front and back sound different.
		local behind = 0
		local camera = Workspace.CurrentCamera
		if camera and not own then
			local offset = camera.CFrame:PointToObjectSpace(place)
			behind = if offset.Magnitude > 0.1 then math.max(offset.Z / offset.Magnitude, 0) else 0
		end
		made.tone.HighGain = -config.StepBehindCut * behind

		local audio = made.sounds[pick]
		audio.Volume = if kind == "Quiet"
			then config.OwnQuietStepVolume
			elseif own then config.OwnStepVolume
			else config.StepVolume
		audio.PlaybackSpeed = 0.94 + 0.12 * math.random()
		audio.TimePosition = 0
		audio:Play()
	end
	local observer = ChaserSteps.observer
	if observer then
		observer(player, kind, place)
	end
end

local function strideOf(kind: Kind): number
	local config = GameConfig.Sound
	return if kind == "Run" then config.RunStride elseif kind == "Quiet" then config.QuietStride else config.WalkStride
end

local function forget(player: Player)
	local record = watched[player]
	if record and record.muted ~= record.character then
		(record.muted :: any).Volume = record.volume
	end
	watched[player] = nil
end

-- Set every frame, because the engine may make the sound again.
local function mute(record: Watched, root: BasePart)
	local steps = root:FindFirstChild("Running")
	if not steps or not (steps:IsA("Sound") or steps:IsA("AudioPlayer")) then
		return
	end
	if record.muted ~= (steps :: Instance) then
		record.muted, record.volume = steps, (steps :: any).Volume
	end
	(steps :: any).Volume = 0
end

local function follow(player: Player, delta: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if player:GetAttribute("Role") ~= "Chaser" or not character or not root or not root:IsA("BasePart") then
		forget(player)
		return
	end
	local known = watched[player]
	local record: Watched
	if known and known.character == character then
		record = known
	else
		forget(player)
		record = {
			character = character,
			at = root.Position,
			travelled = 0,
			sneaked = 0,
			speed = 0,
			muted = character :: Instance,
			volume = 0,
		}
		watched[player] = record
	end
	mute(record, root)

	local moved = (root.Position - record.at) * Vector3.new(1, 0, 1)
	record.at = root.Position
	if delta <= 0 or moved.Magnitude > JUMPED then
		return
	end
	record.speed += (moved.Magnitude / delta - record.speed) * (1 - math.exp(-delta / SPEED_TIME))
	local held = character:GetAttribute("ActionsHeld")
	local quiet = type(held) == "number" and Actions.has(held, "Quiet")
	local gain = character:GetAttribute("SprintGain")
	-- From the replicated state and not the speed seen here, which jumps about when a screen stutters.
	local fast = type(gain) == "number" and Speed.current("Chaser", gain, false) >= RUN_FROM
	local kind: Kind = if quiet then "Quiet" elseif fast then "Run" else "Walk"
	local stride = strideOf(kind)
	-- Sneaking is counted apart, so tapping Shift can't use up the distance she moved loudly.
	local count = if quiet then "sneaked" else "travelled"
	if record.speed < STOPPED then
		-- The first step after standing still comes early.
		(record :: any)[count] = math.max((record :: any)[count], stride / 2)
		return
	end
	local travelled = (record :: any)[count] + moved.Magnitude
	if travelled < stride then
		(record :: any)[count] = travelled
		return
	end
	(record :: any)[count] = math.min(travelled - stride, stride / 2)
	if quiet and player ~= Players.LocalPlayer then
		return
	end
	local floor = floorBelow(character, root)
	if floor then
		play(player, kind, floor)
	end
end

function ChaserSteps.start()
	-- Now, so the sounds have loaded before her first step.
	speaker = newSpeaker()
	Players.PlayerRemoving:Connect(forget)
	-- After the camera, whose place decides how a step sounds.
	RunService:BindToRenderStep("ChaserSteps", Enum.RenderPriority.Camera.Value + 2, function(delta: number)
		for _, player in Players:GetPlayers() do
			follow(player, delta)
		end
	end)
end

return ChaserSteps
