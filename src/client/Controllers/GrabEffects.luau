-- Shows and sounds the Chaser's grab, from attributes only: the swing from GrabStartedAt on her
-- character, which her own client predicts, and the outcome from GrabResult on her Player. A miss
-- and a hit have different sounds, for a Student who can't see her. It also limits how fast her own
-- view turns during a swing, so that the middle of the screen matches her body. It decides nothing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BodyAnimator = require(script.Parent.BodyAnimator)
local ChaserLook = require(script.Parent.ChaserLook)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local GrabEffects = {}

export type Effect = "WindUp" | "Hit" | "Miss"

-- See docs/assets.md. An empty id plays nothing.
local SOUNDS: { [string]: string } = {
	WindUp = "rbxassetid://9113819701",
	Hit = "rbxassetid://9113534863",
	Miss = "rbxassetid://9120972321",
}
local FULL_VOLUME_RADIUS = 4 -- studs
-- A value this much later is a new swing and this much earlier is one that was undone. Smaller
-- changes are the server correcting the same swing.
local SAME_SWING = GameConfig.Grab.Cooldown / 2
-- s after the swing that the arm waits for its outcome.
local OUTCOME_WAIT = 0.6
local STRIKE = 0.08 -- s the arm takes to shoot out, at the end of the wind-up
-- s from a hit, or before the end of a hold, until the arms start to drop.
local ARMS_DROP_AFTER = 0.5

-- For test places only: told of each effect as it plays.
GrabEffects.observer = nil :: ((Player, Effect) -> ())?

type Speaker = { part: BasePart, players: { [string]: AudioPlayer } }
type Swinging = { begunAt: number, outcome: string?, outcomeAt: number }
type Watched = {
	character: Model?,
	startedAt: number,
	result: any,
	swing: Swinging?,
	speaker: Speaker?,
}

local watched: { [Player]: Watched } = {}
-- The local view's yaw at the last frame of a swing, or nil.
local heldYaw: number? = nil

local function newSpeaker(): Speaker
	local part = Instance.new("Part")
	part.Name = "GrabSpeaker"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.one

	local emitter = Instance.new("AudioEmitter")
	emitter:SetDistanceAttenuation({ [FULL_VOLUME_RADIUS] = 1, [GameConfig.Grab.WarningRadius] = 0 })
	emitter.Parent = part

	local players = {}
	for name, id in SOUNDS do
		if id == "" then
			continue
		end
		local audio = Instance.new("AudioPlayer")
		audio.Name = name
		audio.Asset = id
		audio.Parent = part
		local wire = Instance.new("Wire")
		wire.SourceInstance = audio
		wire.TargetInstance = emitter
		wire.Parent = part
		players[name] = audio
	end
	part.Parent = Workspace
	return { part = part, players = players }
end

local function play(player: Player, record: Watched, effect: Effect)
	local speaker = record.speaker
	local audio = speaker and speaker.players[effect]
	if audio then
		audio.TimePosition = 0
		audio:Play()
	end
	local observer = GrabEffects.observer
	if observer then
		observer(player, effect)
	end
end

-- Where the reaching arm is now: how far out and how far in. nil once the swing is over. A grab reaches
-- with one arm, and one that lands closes its hand on the Student.
function GrabEffects.armPose(swing: Swinging, now: number): (number?, number)
	local outcome = swing.outcome
	if outcome == "Hit" then
		-- The arm stays out, then lets down.
		local since = now - swing.outcomeAt
		return if since < 1 then math.min(1, (1 - since) * 5) else nil, 1
	elseif outcome == "Miss" then
		-- The arm sweeps across and drops.
		local since = now - swing.outcomeAt
		return if since < 0.55 then math.min(1, (0.55 - since) / 0.3) else nil, math.min(since / 0.25, 1) * 3
	end
	local elapsed = now - swing.begunAt
	if elapsed < GameConfig.Grab.WindUp then
		-- The body clip draws the arm back first. Then it shoots out, and is there as the grab begins to count.
		local strike = GameConfig.Grab.WindUp - STRIKE
		return math.max(0, elapsed - strike) / STRIKE, -2
	end
	local active = math.min((elapsed - GameConfig.Grab.WindUp) / GameConfig.Grab.ActiveTime, 1)
	local waiting = elapsed < GameConfig.Grab.WindUp + GameConfig.Grab.ActiveTime + OUTCOME_WAIT
	return if waiting then 1 else nil, -2 * (1 - active)
end

local function cancel(record: Watched)
	record.swing = nil
	local windUp = record.speaker and record.speaker.players.WindUp
	if windUp then
		windUp:Stop()
	end
	if record.character then
		BodyAnimator.act(record.character, nil)
		ChaserLook.setReach(record.character, 0, 0, false)
	end
end

local function update(player: Player, now: number)
	local record = watched[player]
	if not record then
		-- What is already there when a player is first seen happened before, so it isn't shown.
		record = { startedAt = -1, result = player:GetAttribute("GrabResult") } :: Watched
		watched[player] = record
	end
	local speaker = record.speaker
	if not speaker and player:GetAttribute("Role") == "Chaser" then
		-- Made early, so that the sounds have loaded by the first swing.
		speaker = newSpeaker()
		record.speaker = speaker
	end

	local character = player.Character
	if character and not character:IsDescendantOf(Workspace) then
		character = nil
	end
	local startedAt = character and character:GetAttribute("GrabStartedAt")
	if character ~= record.character then
		cancel(record)
		record.character = character
		record.startedAt = if type(startedAt) == "number" then startedAt else -1
	end
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if speaker and root and root:IsA("BasePart") then
		speaker.part.CFrame = root.CFrame
	end

	if type(startedAt) == "number" then
		if startedAt >= 0 and startedAt > record.startedAt + SAME_SWING then
			record.swing = { begunAt = now, outcomeAt = 0 }
			play(player, record, "WindUp")
			if character then
				BodyAnimator.act(character, "Grab")
			end
		elseif startedAt < record.startedAt - SAME_SWING then
			-- The server did not accept the swing this client predicted.
			cancel(record)
		end
		record.startedAt = startedAt
	end

	local result = player:GetAttribute("GrabResult")
	if result ~= record.result then
		record.result = result
		local outcome = type(result) == "string" and string.match(result, "%a+$")
		if outcome == "Hit" or outcome == "Miss" then
			-- An outcome with no swing on show counts as long begun, so it never limits the view.
			local swing: Swinging = record.swing or { begunAt = -math.huge, outcome = nil, outcomeAt = 0 }
			swing.outcome = outcome
			swing.outcomeAt = now
			record.swing = swing
			-- So that the wind-up's tail doesn't cover the difference between the two.
			local windUp = record.speaker and record.speaker.players.WindUp
			if windUp then
				windUp:Stop()
			end
			play(player, record, outcome :: Effect)
		end
	end

	local swing = record.swing
	if swing and swing.outcome == "Hit" and type(player:GetAttribute("HoldUntil")) == "number" then
		-- Her arm stays out for as long as she holds the Student.
		swing.outcomeAt = now - ARMS_DROP_AFTER
	end
	if swing and character then
		local amount, close = GrabEffects.armPose(swing, now)
		if amount then
			ChaserLook.setReach(character, amount, close, swing.outcome == "Hit")
		else
			record.swing = nil
			ChaserLook.setReach(character, 0, 0, false)
		end
	end
end

-- Roblox's camera turns on from where it was left, so turning it back here limits it.
local function limitTurn(now: number, delta: number)
	local record = watched[Players.LocalPlayer]
	local swing = record and record.swing
	local camera = Workspace.CurrentCamera
	local swingTime = GameConfig.Grab.WindUp + GameConfig.Grab.ActiveTime
	if not camera or not swing or now - swing.begunAt >= swingTime then
		heldYaw = nil
		return
	end
	local right = camera.CFrame.RightVector
	local yaw = math.atan2(-right.Z, right.X)
	local last = heldYaw
	if last then
		local turn = math.atan2(math.sin(yaw - last), math.cos(yaw - last))
		local most = math.rad(GameConfig.Grab.TurnLimit) * delta
		local allowed = math.clamp(turn, -most, most)
		if allowed ~= turn then
			local position = camera.CFrame.Position
			local back = CFrame.new(position) * CFrame.Angles(0, allowed - turn, 0) * CFrame.new(-position)
			camera.CFrame = back * camera.CFrame
			camera.Focus = back * camera.Focus
			yaw = last + allowed
		end
	end
	heldYaw = yaw
end

function GrabEffects.start()
	Players.PlayerRemoving:Connect(function(player)
		local record = watched[player]
		if record then
			cancel(record)
			if record.speaker then
				record.speaker.part:Destroy()
			end
			watched[player] = nil
		end
	end)
	-- After Roblox's camera has turned the view.
	RunService:BindToRenderStep("GrabEffects", Enum.RenderPriority.Camera.Value + 1, function(delta: number)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			update(player, now)
		end
		limitTurn(now, delta)
	end)
end

return GrabEffects
