-- Decides what each grab swing catches. The shared movement step starts swings; this reads them on
-- the server, just after that step, and publishes GrabReadyAt and GrabResult on the Chaser's Player.
-- No client says whom it hit or where anyone is.
--
-- A hit leaves the Student "Grabbed". HoldService decides what becomes of them.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GrabRules = require(script.Parent.Parent.GrabRules)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local Swing = require(ReplicatedStorage.Shared.Movement.Swing)

local GrabService = {}

type Open = { startedAt: number, roundId: number, checked: boolean }
type Memory = {
	character: Model?,
	-- The last GrabStartedAt read from that character.
	seen: number,
	-- Kept when the character is replaced, so that a new one can't swing sooner.
	lastStart: number,
	count: number,
	-- The swing still to be decided.
	swing: Open?,
}

local memories: { [Player]: Memory } = {}
local safe: { [Player]: { untilTime: number, roundId: number } } = {}
local hitCallbacks: { (chaser: Player, student: Player) -> () } = {}
-- GrabReadyAt values waiting to be written outside the simulation, which has no server clock.
local readyTimes: { [Player]: number } = {}

local function livingRoot(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

-- Whether no part of the map is between two points. With no map, nothing can be grabbed.
function GrabService.isClear(from: Vector3, to: Vector3): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Where the clear-line test meets a body that lies low, or nil for one that doesn't.
local function lowSight(player: Player, root: BasePart): Vector3?
	local character = player.Character :: Model
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or not LowBody.isLow(character) then
		return nil
	end
	local height = LowBody.floorHeight(humanoid, root) + GameConfig.View.SlideEyeHeight
	return Vector3.new(root.Position.X, height, root.Position.Z)
end

local function findTarget(chaser: Player, root: BasePart, now: number): Player?
	local candidates: { GrabRules.Candidate } = {}
	local byId: { [number]: Player } = {}
	for _, player in Players:GetPlayers() do
		if player == chaser or PlayerState.getRole(player) ~= "Student" or PlayerState.getStatus(player) ~= "Alive" then
			continue
		end
		local protection = safe[player]
		if protection and protection.roundId == RoundState.getId() and now < protection.untilTime then
			continue
		end
		local other = livingRoot(player)
		if other then
			byId[player.UserId] = player
			local sight = lowSight(player, other)
			table.insert(candidates, { id = player.UserId, position = other.Position, sight = sight })
		end
	end
	-- The swing's own aim: the body lags behind it.
	local aim = (chaser.Character :: Model):GetAttribute("GrabAim") :: any
	local look = Vector3.new(-math.sin(aim), 0, -math.cos(aim))
	local sight = lowSight(chaser, root)
	local chosen = GrabRules.choose(root.Position, look, candidates, GrabService.isClear, sight)
	return if chosen then byId[chosen.id] else nil
end

local function memoryOf(player: Player): Memory
	local memory = memories[player]
	if not memory then
		local created: Memory = { seen = -1, lastStart = -math.huge, count = 0 }
		memories[player] = created
		return created
	end
	return memory
end

-- Takes up a swing that the movement step has just started.
local function watch(player: Player, memory: Memory, now: number)
	local character = player.Character
	if character ~= memory.character then
		memory.character = character
		memory.seen = -1
		memory.swing = nil
	end
	local startedAt = character and character:GetAttribute("GrabStartedAt")
	if type(startedAt) ~= "number" or startedAt == memory.seen then
		return
	end
	memory.seen = startedAt
	memory.swing = nil
	-- The same sum as the movement step's, so this refuses only what a replaced character allowed.
	if startedAt < 0 or startedAt < memory.lastStart + GameConfig.Grab.Cooldown then
		return
	end
	memory.lastStart = startedAt
	memory.count += 1
	memory.swing = { startedAt = startedAt, roundId = RoundState.getId(), checked = false }
	readyTimes[player] = startedAt + GameConfig.Grab.Cooldown - now
end

local function decide(chaser: Player, memory: Memory, swing: Open, now: number)
	local root = livingRoot(chaser)
	if
		not root
		or RoundState.getState() ~= "Playing"
		or RoundState.getId() ~= swing.roundId
		or PlayerState.getRole(chaser) ~= "Chaser"
		or PlayerState.getStatus(chaser) ~= "Alive"
		or PlayerState.getHolding(chaser)
	then
		memory.swing = nil
		return
	end

	local phase = Swing.phase(swing.startedAt, now)
	-- A stall that skipped the whole active time still gets one look.
	if phase == "Active" or (phase == "Done" and not swing.checked) then
		swing.checked = true
		local student = findTarget(chaser, root, now)
		if student then
			memory.swing = nil
			PlayerState.setStatus(student, "Grabbed")
			PlayerState.setGrabResult(chaser, `{memory.count} Hit`)
			for _, callback in hitCallbacks do
				callback(chaser, student)
			end
			return
		end
	end
	if phase == "Done" then
		memory.swing = nil
		PlayerState.setGrabResult(chaser, `{memory.count} Miss`)
	end
end

local function step(_delta: number)
	local now = time()
	for _, player in Players:GetPlayers() do
		local memory = memoryOf(player)
		watch(player, memory, now)
		local swing = memory.swing
		if swing then
			decide(player, memory, swing, now)
		end
	end
end

-- Runs callback once for each grab that lands. It is called inside the simulation, so it must not
-- yield, and may do only what the simulation allows.
function GrabService.onHit(callback: (chaser: Player, student: Player) -> ())
	table.insert(hitCallbacks, callback)
end

-- The Student can't be grabbed before untilTime, on the clock of time(), for the rest of this round.
function GrabService.setSafe(student: Player, untilTime: number)
	safe[student] = { untilTime = untilTime, roundId = RoundState.getId() }
end

function GrabService.start()
	Authority.bindServer(step)
	RunService.PostSimulation:Connect(function()
		for player, remaining in readyTimes do
			PlayerState.setGrabReadyAt(player, Workspace:GetServerTimeNow() + remaining)
		end
		table.clear(readyTimes)
	end)
	Players.PlayerRemoving:Connect(function(player)
		memories[player] = nil
		safe[player] = nil
		readyTimes[player] = nil
	end)
end

return GrabService
