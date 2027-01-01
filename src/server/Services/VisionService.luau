-- Decides which Students the Chaser can see, GameConfig.Vision.ChecksPerSecond times a second. A
-- Student in unbroken sight for Vision.SpotTime raises Spotted, and LostSight when it breaks. Only
-- during Playing. It works from the server's own positions: no client says what it sees.
--
-- Studio only, ignored by the published game:
--   ForceVision on Workspace, "Tunnel", "Noise" or "Full", sets the Chaser's vision until cleared.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Sight = require(script.Parent.Parent.Sight)
local VisionRules = require(script.Parent.Parent.VisionRules)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Vision = require(ReplicatedStorage.Shared.Vision)

local VisionService = {}

local INTERVAL = 1 / GameConfig.Vision.ChecksPerSecond
-- Sums of frame times can fall a hair short of a whole number of seconds.
local SLACK = 1e-6
type Callback = (chaser: Player, student: Player) -> ()

-- Who is looking. Sight built up or held by one of these never passes to another.
export type Watch = { roundId: number, chaser: Player, character: Model, root: BasePart, humanoid: Humanoid }

type Record = {
	character: Model,
	-- The first check in Playing that found this character, for spawn protection.
	since: number,
	-- When the unbroken sight began.
	clearSince: number?,
	-- The Chaser who spotted them, while they are spotted.
	spotter: Player?,
}

local records: { [Player]: Record } = {}
local watching: Watch? = nil
local spottedCallbacks: { Callback } = {}
local lostCallbacks: { Callback } = {}
-- Players in PlayerRemoving are still listed in Players.
local leaving: { [Player]: boolean } = {}
-- Whose vision ForceVision set, so that clearing it returns them to Tunnel.
local forced: { [Player]: boolean } = {}
local rayParams: RaycastParams? = nil
local nextPass = 0
-- Time spent on checks between passes, counted with the next one.
local extraSeconds = 0

-- For tests: given the seconds each pass in Playing took, with the checks made since the last one.
VisionService.observer = nil :: ((seconds: number) -> ())?

-- Whether nothing solid is between two points. Every solid thing is assumed to be in Workspace.Map,
-- and glass to be in Map.Windows. With no map, nothing can be seen.
-- TEMPORARY: doors never close, so none is treated as solid or open here.
function VisionService.isClear(from: Vector3, to: Vector3): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local params = rayParams
	if not params then
		local created = RaycastParams.new()
		-- RespectCanCollide stays off: door jambs can be walked through and still block sight.
		created.IncludeInstances = { map }
		local windows = map:FindFirstChild("Windows")
		created.ExcludeInstances = if windows then { windows } else {}
		rayParams = created
		params = created
	end
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Whether a player is here and not on the way out.
function VisionService.present(player: Player): boolean
	return player.Parent == Players and not leaving[player]
end

-- The Chaser as a looker or a thing to see, or nil without one who is Alive with a living body.
function VisionService.findChaser(): Watch?
	for _, player in Players:GetPlayers() do
		if
			VisionService.present(player)
			and PlayerState.getRole(player) == "Chaser"
			and PlayerState.getStatus(player) == "Alive"
		then
			local character, root, humanoid = Sight.living(player)
			if character and root and humanoid then
				return {
					roundId = RoundState.getId(),
					chaser = player,
					character = character,
					root = root,
					humanoid = humanoid,
				}
			end
		end
	end
	return nil
end

local function raise(callbacks: { Callback }, chaser: Player, student: Player)
	for _, callback in callbacks do
		callback(chaser, student)
	end
end

-- Breaks a Student's sight, with LostSight if they had been spotted.
local function lose(student: Player, record: Record)
	record.clearSince = nil
	local spotter = record.spotter
	if spotter then
		record.spotter = nil
		raise(lostCallbacks, spotter, student)
	end
end

local function loseAll()
	for student, record in records do
		lose(student, record)
	end
end

-- Who is looking now, after ending what an earlier Chaser or round had seen.
local function sync(): Watch?
	local playing = RoundState.getState() == "Playing"
	local now = if playing then VisionService.findChaser() else nil
	local before = watching
	watching = now
	if
		before
		and (
			not now
			or now.roundId ~= before.roundId
			or now.chaser ~= before.chaser
			or now.character ~= before.character
		)
	then
		loseAll()
	end
	return now
end

local function sees(watch: Watch, student: Player, record: Record, now: number): boolean
	if
		not VisionService.present(student)
		or PlayerState.getRole(student) ~= "Student"
		or PlayerState.getStatus(student) ~= "Alive"
		or now < record.since + GameConfig.Vision.SpawnProtection - SLACK
	then
		return false
	end
	local character, root, humanoid = Sight.living(student)
	if not character or not root or not humanoid or character ~= record.character then
		return false
	end
	return VisionRules.canSee(
		watch.root.Position,
		watch.root.CFrame.LookVector,
		Sight.eye(watch.character, watch.humanoid, watch.root),
		Sight.target(character, humanoid, root),
		Vision.shape(PlayerState.getVision(watch.chaser)),
		VisionService.isClear
	)
end

-- Takes one look at a Student. Returns true if it is time to raise Spotted.
local function look(watch: Watch, student: Player, record: Record, now: number): boolean
	if not sees(watch, student, record, now) then
		lose(student, record)
		return false
	end
	local clearSince = record.clearSince or now
	record.clearSince = clearSince
	return not record.spotter and now - clearSince >= GameConfig.Vision.SpotTime - SLACK
end

local function spot(watch: Watch, student: Player, record: Record)
	record.spotter = watch.chaser
	raise(spottedCallbacks, watch.chaser, student)
end

-- Studio only: the ForceVision command.
local function applyForcedVision()
	if not RunService:IsStudio() then
		return
	end
	local value = Workspace:GetAttribute("ForceVision")
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) ~= "Chaser" then
			continue
		end
		if Vision.isState(value) then
			PlayerState.setVision(player, value :: any)
			forced[player] = true
		elseif value == nil and forced[player] then
			PlayerState.setVision(player, "Tunnel")
			forced[player] = nil
		end
	end
end

-- Keeps one record for each character in play, so that its spawn protection is counted once.
local function updateRecords(now: number)
	for student, record in records do
		if not VisionService.present(student) then
			lose(student, record)
			records[student] = nil
		end
	end
	for _, player in Players:GetPlayers() do
		if not VisionService.present(player) then
			continue
		end
		local character = Sight.living(player)
		local record = records[player]
		if character and (not record or record.character ~= character) then
			if record then
				lose(player, record)
			end
			records[player] = { character = character, since = now }
		end
	end
end

local function pass(now: number)
	applyForcedVision()
	local watch = sync()
	if RoundState.getState() ~= "Playing" then
		-- A new round starts afresh.
		loseAll()
		table.clear(records)
		return
	end
	updateRecords(now)
	if not watch then
		return
	end
	-- Every sight that has ended is reported before any new one.
	local due: { Player } = {}
	for student, record in records do
		if look(watch, student, record, now) then
			table.insert(due, student)
		end
	end
	for _, student in due do
		spot(watch, student, records[student])
	end
end

-- Looks again, between passes, at a Student whose SpotTime has just run out, so that Spotted doesn't
-- wait for the next pass.
local function recheck(now: number)
	for student, record in records do
		local clearSince = record.clearSince
		if record.spotter or not clearSince or now - clearSince < GameConfig.Vision.SpotTime - SLACK then
			continue
		end
		local watch = sync()
		-- sync may just have broken this sight.
		if watch and record.clearSince and look(watch, student, record, now) then
			spot(watch, student, record)
		end
	end
end

local function step()
	local now = time()
	local started = os.clock()
	if now + SLACK < nextPass then
		recheck(now)
		extraSeconds += os.clock() - started
		return
	end
	-- Fixed steps, so that late frames don't add up. Checks missed in a stall are skipped.
	nextPass += INTERVAL * (math.floor((now - nextPass + SLACK) / INTERVAL) + 1)
	local playing = RoundState.getState() == "Playing"
	pass(now)
	local observer = VisionService.observer
	if playing and observer then
		observer(os.clock() - started + extraSeconds)
	end
	extraSeconds = 0
end

-- Runs callback once when a Student has been seen for Vision.SpotTime. It must not yield.
function VisionService.onSpotted(callback: Callback)
	table.insert(spottedCallbacks, callback)
end

-- Runs callback once for each Spotted, when that sight breaks. It is given the Chaser who did the
-- spotting. It must not yield.
function VisionService.onLostSight(callback: Callback)
	table.insert(lostCallbacks, callback)
end

-- Studio only: whether ForceVision decides what this player sees.
function VisionService.isForced(player: Player): boolean
	return forced[player] == true
end

function VisionService.isSpotted(student: Player): boolean
	local record = records[student]
	return record ~= nil and record.spotter ~= nil
end

-- Only the Student is told, so that no one learns who else is seen.
local function tell(student: Player, spotted: boolean)
	if VisionService.present(student) then
		(Remotes.get("Spotted") :: RemoteEvent):FireClient(student, spotted)
	end
end

function VisionService.start()
	nextPass = time()
	VisionService.onSpotted(function(_chaser, student)
		tell(student, true)
	end)
	VisionService.onLostSight(function(_chaser, student)
		tell(student, false)
	end)
	RunService.PostSimulation:Connect(step)
	Players.PlayerRemoving:Connect(function(player)
		leaving[player] = true
		forced[player] = nil
		local record = records[player]
		if record then
			lose(player, record)
			records[player] = nil
		end
	end)
	-- Forgotten only once the player is out of Players, so that no check takes them up again.
	Players.ChildRemoved:Connect(function(child)
		leaving[child :: Player] = nil
	end)
end

return VisionService
