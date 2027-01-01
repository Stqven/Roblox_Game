-- What a noise does to the Chaser. For Noise.EffectTime after the last one in range she has Noise vision
-- and walks at Chaser.NoiseSpeed, with no key and no stamina. Another noise starts the time again and
-- adds nothing. NoiseService tells her client the place to mark.
--
-- NoiseUntil, on her HumanoidRootPart and on the clock of time(), is when it ends. The movement step
-- reads it on both sides, so her own screen predicts the end, and decides what the speed gives way to.
-- Students can read it too. It says no more than her cone, which they all see, except in a chase: there only
-- this shows that she heard something. It never says what or where.
--
-- A chase comes first: SpottedChase keeps Full vision and its own speeds, and ChaseService asks here what
-- to go back to. The time runs on meanwhile.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NoiseService = require(script.Parent.NoiseService)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local VisionService = require(script.Parent.VisionService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local HearingService = {}

-- Sums of frame times can fall a hair short of a whole number of seconds.
local SLACK = 1e-6

type Effect = {
	roundId: number,
	chaser: Player,
	character: Model,
	root: BasePart,
	-- On the clock of time().
	endsAt: number,
}

local current: Effect? = nil

-- Whether she is still the same living Chaser, in the same body and round.
local function goesOn(effect: Effect): boolean
	local chaser = effect.chaser
	return RoundState.getState() == "Playing"
		and RoundState.getId() == effect.roundId
		and chaser.Parent == Players
		and chaser.Character == effect.character
		and PlayerState.getRole(chaser) == "Chaser"
		and PlayerState.getStatus(chaser) == "Alive"
end

-- Full is left alone: it belongs to ChaseService.
local function setVision(effect: Effect, state: "Tunnel" | "Noise")
	if effect.character:GetAttribute("SpottedChase") ~= true and not VisionService.isForced(effect.chaser) then
		PlayerState.setVision(effect.chaser, state)
	end
end

-- Ends it before its time. One that runs out keeps its NoiseUntil, which has passed on both sides.
local function cut(effect: Effect)
	effect.root:SetAttribute("NoiseUntil", 0)
end

local function onEmitted(noise: NoiseService.Made)
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) ~= "Chaser" or not NoiseService.hears(player, noise) then
			continue
		end
		local character = player.Character :: Model
		local effect: Effect = {
			roundId = noise.roundId,
			chaser = player,
			character = character,
			root = character:FindFirstChild("HumanoidRootPart") :: BasePart,
			endsAt = noise.at + GameConfig.Noise.EffectTime,
		}
		if not goesOn(effect) then
			continue
		end
		local old = current
		if old and old.root ~= effect.root then
			cut(old)
		end
		current = effect
		effect.root:SetAttribute("NoiseUntil", effect.endsAt)
		setVision(effect, "Noise")
	end
end

local function step()
	local effect = current
	if not effect then
		return
	end
	local valid = goesOn(effect)
	if valid and time() < effect.endsAt - SLACK then
		return
	end
	current = nil
	if not valid then
		cut(effect)
	end
	setVision(effect, "Tunnel")
end

-- Whether a noise still has its effect on this player, in a chase too.
function HearingService.isActive(chaser: Player): boolean
	local effect = current
	return effect ~= nil and effect.chaser == chaser and goesOn(effect) and time() < effect.endsAt - SLACK
end

function HearingService.start()
	NoiseService.onEmitted(onEmitted)
	RunService.PostSimulation:Connect(step)
end

return HearingService
