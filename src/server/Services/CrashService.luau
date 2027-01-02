-- Decides when two Students crash into each other, from the server's own positions and speeds, and
-- raises the noise of every crash. The movement step finds crashes into walls and ends each
-- knockdown: see Movement.CrashState. No client says what it hit.
--
-- StudentCrash is raised once for each Student who crashes, or HardFall for one who lands too hard,
-- and then StayingDown every Noise.StayingDownRepeat while they are down (TEMPORARY after a hard
-- fall), through NoiseService and only during Playing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NoiseService = require(script.Parent.NoiseService)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Crash = require(ReplicatedStorage.Shared.Movement.Crash)
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)

local CrashService = {}

-- Sums of step times can fall a hair short of a whole number of seconds.
local SLACK = 1e-6

type Runner = { player: Player, character: Model, body: Crash.Body }
type Down = { character: Model, untilTime: number, nextNoise: number }
type Noise = { kind: NoiseService.Kind, position: Vector3, player: Player }

-- When each pair last crashed, by Crash.pairKey.
local pairTimes: { [string]: number } = {}
local downs: { [Player]: Down } = {}
-- Raised outside the simulation, where listeners may do what they like.
local waiting: { Noise } = {}

local function living(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return character, root
end

-- Everyone falls at the end, so that three Students who meet at once each fall once.
local function meet(now: number)
	local runners: { Runner } = {}
	for _, player in Players:GetPlayers() do
		local character, root = living(player)
		if character and root and CrashState.canCrash(player, root, now) then
			local body = CrashState.body(player, character, root, now)
			table.insert(runners, { player = player, character = character, body = body })
		end
	end
	local falling: { [Model]: boolean } = {}
	for index, one in runners do
		for other = index + 1, #runners do
			local two = runners[other]
			local key = Crash.pairKey(one.player.UserId, two.player.UserId)
			if Crash.pairReady(pairTimes[key], now) and Crash.haveMet(one.body, two.body) then
				pairTimes[key] = now
				falling[one.character] = true
				falling[two.character] = true
			end
		end
	end
	for character in falling do
		-- Someone already down doesn't fall again, or stay down longer.
		if not Knockdown.isDown(character) then
			CrashState.knock(character, "Student", now)
		end
	end
end

local function queue(kind: NoiseService.Kind, player: Player, root: BasePart)
	table.insert(waiting, { kind = kind, position = root.Position, player = player })
end

local function listen(player: Player, now: number)
	local character, root = living(player)
	if not character or not root or not Knockdown.isDown(character) or PlayerState.getStatus(player) ~= "Alive" then
		downs[player] = nil
		return
	end
	local untilTime = Knockdown.untilTime(character)
	local down = downs[player]
	if not down or down.character ~= character or down.untilTime ~= untilTime then
		local first = untilTime - GameConfig.Fall.KnockdownTime + GameConfig.Noise.StayingDownRepeat
		downs[player] = { character = character, untilTime = untilTime, nextNoise = first }
		queue(if Knockdown.cause(character) == "Fall" then "HardFall" else "StudentCrash", player, root)
	elseif now >= down.nextNoise - SLACK then
		down.nextNoise += GameConfig.Noise.StayingDownRepeat
		queue("StayingDown", player, root)
	end
end

local function step(_delta: number)
	local now = time()
	for key, at in pairTimes do
		if Crash.pairReady(at, now) then
			pairTimes[key] = nil
		end
	end
	meet(now)
	for _, player in Players:GetPlayers() do
		listen(player, now)
	end
end

local function raise()
	if #waiting == 0 then
		return
	end
	local noises = waiting
	waiting = {}
	if RoundState.getState() ~= "Playing" then
		return
	end
	for _, noise in noises do
		NoiseService:Emit(noise.kind, noise.position, noise.player)
	end
end

function CrashService.start()
	-- After the grabs, so that a Student caught on this step is held and doesn't fall.
	Authority.bindServer(step, true)
	RunService.PostSimulation:Connect(raise)
	Players.PlayerRemoving:Connect(function(player)
		downs[player] = nil
	end)
end

return CrashService
