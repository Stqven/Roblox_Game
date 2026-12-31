-- Decides when the Students' minimap shows the Chaser. While any Student has had her in unbroken
-- sight for Sighting.SpotTime, every Student is sent where she is. When no one has, they are told
-- when she was last seen and nothing about where she is now. Only during Playing. It works from the
-- server's positions and each Student's view: a client sends nothing for it.
--
-- She is looked for on every frame, so that her place is only sent from a frame in which a Student
-- sees her.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Sight = require(script.Parent.Parent.Sight)
local VisionRules = require(script.Parent.Parent.VisionRules)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local VisionService = require(script.Parent.VisionService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local SightingService = {}

local INTERVAL = 1 / GameConfig.Sighting.UpdatesPerSecond
-- Sums of frame times can fall a hair short of a whole number of seconds.
local SLACK = 1e-6
-- The cast, because the type checker takes a frozen table to be a different type.
local SHAPE = table.freeze({ angle = GameConfig.Sighting.FacingAngle, range = GameConfig.Sighting.Range }) :: any

-- A Student's unbroken sight of her, by the body that has had it.
type Sighted = { character: Model, since: number }

local sights: { [Player]: Sighted } = {}
-- Who the sights are of. They never pass to another round, Chaser or body.
local roundId = 0
local chaser: Player? = nil
local body: Model? = nil
-- The round in which Students were last sent her place.
local markedRound: number? = nil
local live = false
local lastSeenAt = 0
local nextSend = 0

-- To every Student, caught ones too. Never to the Chaser or to anyone without a role.
local function send(...: any)
	local remote = Remotes.get("Sighting") :: RemoteEvent
	for _, player in Players:GetPlayers() do
		if VisionService.present(player) and PlayerState.getRole(player) == "Student" then
			remote:FireClient(player, ...)
		end
	end
end

-- Where a Student looks. The view comes from their client, as the way their body faces does.
local function viewOf(player: Player, character: Model, root: BasePart): Vector3
	local yaw = Authority.viewYaw(player)
	-- A new body faces the way it was placed until the view has been turned there.
	local placed = typeof(character:GetAttribute("SpawnLook")) == "Vector3" and not character:GetAttribute("ViewLeads")
	-- NaN is the one value that does not equal itself.
	if placed or not yaw or yaw ~= yaw or math.abs(yaw) == math.huge then
		return root.CFrame.LookVector
	end
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- The Student's body if it sees her now.
local function seenBy(watch: VisionService.Watch, player: Player): Model?
	if
		not VisionService.present(player)
		or PlayerState.getRole(player) ~= "Student"
		or PlayerState.getStatus(player) ~= "Alive"
	then
		return nil
	end
	local character, root, humanoid = Sight.living(player)
	if not character or not root or not humanoid then
		return nil
	end
	local seen = VisionRules.canSee(
		root.Position,
		viewOf(player, character, root),
		Sight.eye(character, humanoid, root),
		Sight.target(watch.character, watch.humanoid, watch.root),
		SHAPE,
		VisionService.isClear
	)
	return if seen then character else nil
end

-- Forgets what was seen of an earlier round, Chaser or body.
local function sync(watch: VisionService.Watch?)
	local newRound = RoundState.getId()
	local newChaser = if watch then watch.chaser else nil
	local newBody = if watch then watch.character else nil
	if newRound == roundId and newChaser == chaser and newBody == body then
		return
	end
	roundId, chaser, body = newRound, newChaser, newBody
	table.clear(sights)
	live = false
	if markedRound == newRound and RoundState.getState() == "Playing" then
		markedRound = nil
		send(newRound, "Clear")
	end
end

local function step()
	local watch = if RoundState.getState() == "Playing" then VisionService.findChaser() else nil
	sync(watch)
	if not watch then
		return
	end

	local now = time()
	local spotted = false
	for _, player in Players:GetPlayers() do
		local character = seenBy(watch, player)
		if not character then
			sights[player] = nil
			continue
		end
		local sight = sights[player]
		if not sight or sight.character ~= character then
			sight = { character = character, since = now }
			sights[player] = sight
		end
		if now - sight.since >= GameConfig.Sighting.SpotTime - SLACK then
			spotted = true
		end
	end
	-- A player who is gone is not in the loop above.
	for player in sights do
		if not VisionService.present(player) then
			sights[player] = nil
		end
	end

	if not spotted then
		if live then
			live = false
			send(roundId, "Hidden", lastSeenAt)
		end
		return
	end
	lastSeenAt = Workspace:GetServerTimeNow()
	if live and now + SLACK < nextSend then
		return
	end
	-- Fixed steps, so that late frames don't add up. A new sighting is sent at once.
	nextSend = if live
		then nextSend + INTERVAL * (math.floor((now - nextSend + SLACK) / INTERVAL) + 1)
		else now + INTERVAL
	live = true
	markedRound = roundId
	local position = watch.root.Position
	send(roundId, "Seen", position.X, position.Z)
end

function SightingService.start()
	RunService.PostSimulation:Connect(step)
end

return SightingService
