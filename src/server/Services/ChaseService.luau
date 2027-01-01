-- Turns a sighting into a chase. While the Chaser sees a spotted Student, and for Chaser.ChaseMemory
-- after losing the last one, she has Full vision and may run. If a noise still has its effect after that,
-- she goes back to Noise vision, and otherwise to Tunnel.
--
-- SpottedChase, on her character, is true during a chase. The movement step reads it, and nothing
-- else lets her run, so it must stay true only for a sighting: a noise has its own, in HearingService.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HearingService = require(script.Parent.HearingService)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local VisionService = require(script.Parent.VisionService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local ChaseService = {}

-- Sums of frame times can fall a hair short of a whole number of seconds.
local SLACK = 1e-6

type Chase = {
	roundId: number,
	chaser: Player,
	character: Model,
	seen: { [Player]: boolean },
	-- On the clock of time(). nil while someone is in sight.
	endsAt: number?,
}

local current: Chase? = nil

local function setVision(chaser: Player, state: "Tunnel" | "Noise" | "Full")
	if not VisionService.isForced(chaser) then
		PlayerState.setVision(chaser, state)
	end
end

local function stop(chase: Chase)
	current = nil
	chase.character:SetAttribute("SpottedChase", false)
	setVision(chase.chaser, if HearingService.isActive(chase.chaser) then "Noise" else "Tunnel")
end

-- Whether she is still the same living Chaser, in the same body and round.
local function goesOn(chase: Chase): boolean
	local chaser = chase.chaser
	return RoundState.getState() == "Playing"
		and RoundState.getId() == chase.roundId
		and chaser.Parent == Players
		and chaser.Character == chase.character
		and PlayerState.getRole(chaser) == "Chaser"
		and PlayerState.getStatus(chaser) == "Alive"
end

local function onSpotted(chaser: Player, student: Player)
	local chase = current
	if chase and (chase.chaser ~= chaser or not goesOn(chase)) then
		stop(chase)
		chase = nil
	end
	if not chase then
		local character = chaser.Character
		if not character then
			return
		end
		chase = {
			roundId = RoundState.getId(),
			chaser = chaser,
			character = character,
			seen = {},
			endsAt = nil,
		} :: Chase
		current = chase
		character:SetAttribute("SpottedChase", true)
	end
	local now = chase :: Chase
	now.seen[student] = true
	now.endsAt = nil
	setVision(chaser, "Full")
end

local function onLostSight(chaser: Player, student: Player)
	local chase = current
	if not chase or chase.chaser ~= chaser then
		return
	end
	chase.seen[student] = nil
	if next(chase.seen) == nil then
		chase.endsAt = time() + GameConfig.Chaser.ChaseMemory
	end
end

local function step()
	local chase = current
	if not chase then
		return
	end
	local endsAt = chase.endsAt
	if not goesOn(chase) or (endsAt and time() >= endsAt - SLACK) then
		stop(chase)
	end
end

function ChaseService.start()
	VisionService.onSpotted(onSpotted)
	VisionService.onLostSight(onLostSight)
	RunService.PostSimulation:Connect(step)
end

return ChaseService
