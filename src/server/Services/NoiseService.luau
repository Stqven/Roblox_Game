-- The only way to make a noise that counts. Whatever makes one calls Emit, and whatever reacts to noise
-- listens with onEmitted. It also tells the players in range, whose screens play the sound.
--
-- The position is always the server's own. No client can reach this: NoiseMade only goes to clients.
-- This never tells the Chaser's client where a Student is, only a place near it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local Noise = require(ReplicatedStorage.Shared.Noise)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local NoiseService = {}

export type Kind = Noise.Kind
-- A noise that counts. id only goes up, so it tells apart two noises of the same moment. at is on the
-- clock of time(). The player may have left since.
--
-- position is where it really was, for deciding who is in range. chaserPlace is the only place that the
-- Chaser's client may be told. It is picked once, as two of them would give the real one away.
export type Made = {
	id: number,
	kind: Kind,
	position: Vector3,
	chaserPlace: Vector3,
	radius: number,
	player: Player,
	roundId: number,
	at: number,
}
type Callback = (noise: Made) -> ()

-- s that StayingDown may come early, as whoever makes it keeps the time and frames are uneven.
local BEAT_SLACK = 0.1

-- For test places only: told of every call to Emit, and whether it counted.
NoiseService.observer = nil :: ((kind: Kind, position: Vector3, player: Player, counted: boolean) -> ())?

local random = Random.new()
local callbacks: { Callback } = {}
local remote: RemoteEvent? = nil
local lastId = 0
-- When each player may make each kind again, by UserId and kind, as a player may have left already.
local readyAt: { [string]: number } = {}

local function mayRepeat(kind: Kind, player: Player, now: number): boolean
	for key, at in readyAt do
		if now >= at then
			readyAt[key] = nil
		end
	end
	local key = `{player.UserId} {kind}`
	if readyAt[key] then
		return false
	end
	readyAt[key] = now + Noise.delay(kind) - if kind == "StayingDown" then BEAT_SLACK else 0
	return true
end

-- Moved along the floor in any direction, by at most Noise.MarkerOffset and at least half of that.
local function near(position: Vector3): Vector3
	local most = GameConfig.Noise.MarkerOffset
	local angle, distance = random:NextNumber(0, 2 * math.pi), random:NextNumber(most / 2, most)
	return position + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
end

-- Players in the round, the Chaser too, who are close enough. Someone who is down hears no falls: their
-- own is felt, and CrashEffects tells them if it was another Student.
function NoiseService.hears(player: Player, noise: Made): boolean
	local status = PlayerState.getStatus(player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if
		(status ~= "Alive" and status ~= "Grabbed")
		or not character
		or not character:IsDescendantOf(Workspace)
		or not root
		or not root:IsA("BasePart")
	then
		return false
	end
	if noise.kind ~= "TaskMistake" and Knockdown.isDown(character) then
		return false
	end
	return (root.Position - noise.position).Magnitude <= noise.radius
end

-- Callbacks run at once, in the order they were added. Two noises of the same moment are both passed on.
function NoiseService.onEmitted(callback: Callback)
	table.insert(callbacks, callback)
end

-- Returns whether the noise counted. It doesn't outside Playing, or too soon after the same player's last
-- one of its kind.
function NoiseService:Emit(kind: Kind, position: Vector3, player: Player): boolean
	local now = time()
	local counted = RoundState.getState() == "Playing" and mayRepeat(kind, player, now)
	if counted then
		lastId += 1
		local noise: Made = table.freeze({
			id = lastId,
			kind = kind,
			position = position,
			chaserPlace = near(position),
			radius = Noise.radius(kind),
			player = player,
			roundId = RoundState.getId(),
			at = now,
		}) :: any
		for _, callback in callbacks do
			-- So that one that fails or waits can't hold up the others, or whoever made the noise.
			task.spawn(callback, noise)
		end
		local sender = remote
		for _, other in Players:GetPlayers() do
			if sender and NoiseService.hears(other, noise) then
				local isStudent = PlayerState.getRole(other) == "Student"
				sender:FireClient(other, kind, if isStudent then position else noise.chaserPlace)
			end
		end
	end
	local observer = NoiseService.observer
	if observer then
		observer(kind, position, player, counted)
	end
	return counted
end

function NoiseService.start()
	remote = Remotes.get("NoiseMade") :: RemoteEvent
end

return NoiseService
