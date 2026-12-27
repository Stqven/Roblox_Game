-- Runs the rounds: Waiting, Intermission, Preparing, Playing, Results, and back to Waiting.
--
-- A system that makes things for a round calls register with a start and a cleanup function. Both
-- get the round id. Start runs when Preparing begins and cleanup runs after Results. A system must
-- stop its own threads and connections in cleanup.
--
-- Preparing lasts at least Round.Preparing. A system registered with holdsPlaying also holds it
-- there while its start runs, up to Spawn.LoadTimeout real seconds from the start of Preparing.
--
-- The round id is already open during Preparing, so a handler that may only act during play must
-- also check that RoundState.getState() is "Playing".
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local RoundService = {}

-- A cleanup that hangs must not stop the next round. Never sped up.
local CLEANUP_LIMIT = 2 -- s

type Callback = (roundId: number) -> ()
type System = { name: string, start: Callback, cleanup: Callback, holdsPlaying: boolean }
type Running = { system: System, thread: thread }

local systems: { System } = {}
local beforePlaying: ((roundId: number, last: boolean) -> boolean)? = nil
-- Whether anyone has been a Student during this round's Playing state.
local hadStudents = false

-- Test settings on Workspace. The published game ignores them.
local function studioSetting(name: string): number?
	if not RunService:IsStudio() then
		return nil
	end
	local value = Workspace:GetAttribute(name)
	return if type(value) == "number" then value else nil
end

-- How many times faster than normal the timed states run.
local function speed(): number
	local value = studioSetting("RoundSpeed")
	return if value and value >= 1 and value <= 100 then value else 1
end

local function minPlayers(): number
	local value = studioSetting("RoundMinPlayers")
	if value and value >= 1 and value < math.huge and value % 1 == 0 then
		return value
	end
	return GameConfig.Round.MinPlayers
end

-- Players who are still loading don't count.
local function presentPlayers(): { Player }
	local present = {}
	for _, player in Players:GetPlayers() do
		if player.Presence == Enum.PlayerPresence.Connected then
			table.insert(present, player)
		end
	end
	return present
end

local function enoughPlayers(): boolean
	return #presentPlayers() >= minPlayers()
end

-- Counts the Students still in, and everyone still in.
local function countIn(): (number, number)
	local students, everyone = 0, 0
	for _, player in presentPlayers() do
		local out = PlayerState.getStatus(player) == "Spectating"
		if PlayerState.getRole(player) == "Student" then
			hadStudents = true
			if not out then
				students += 1
			end
		end
		if not out then
			everyone += 1
		end
	end
	return students, everyone
end

local function enter(state: string, seconds: number)
	RoundState.setState(state, Workspace:GetServerTimeNow() + seconds / speed())
end

local function timeIsUp(): boolean
	return Workspace:GetServerTimeNow() >= RoundState.getEndTime()
end

local function waitForTime()
	while not timeIsUp() do
		RunService.Heartbeat:Wait()
	end
end

-- The only way a round ends. Returns false if this round is not being played, so only the first
-- request counts. It must never yield.
function RoundService.endRound(roundId: number, reason: string): boolean
	if RoundState.getState() ~= "Playing" or roundId ~= RoundState.getId() then
		return false
	end
	local students, everyone = countIn()
	-- TEMPORARY: with no Students at all, everyone still in counts as a survivor.
	local survivors = if hadStudents then students else everyone
	RoundState.closeRound("", reason, survivors)
	enter("Results", GameConfig.Round.Results)
	return true
end

-- Takes a grabbed Student out of the round. Returns whether it did: not once the round or its time is
-- over, and only the first time. It must never yield.
function RoundService.catchStudent(roundId: number, student: Player): boolean
	if
		RoundState.getState() ~= "Playing"
		or roundId ~= RoundState.getId()
		or timeIsUp()
		or PlayerState.getRole(student) ~= "Student"
		or PlayerState.getStatus(student) ~= "Grabbed"
	then
		return false
	end
	PlayerState.setStatus(student, "Spectating")
	return true
end

-- A system registered during a round joins from the next one.
function RoundService.register(name: string, start: Callback, cleanup: Callback, holdsPlaying: boolean?)
	for _, system in systems do
		if system.name == name then
			error(`Round system {name} is already registered`)
		end
	end
	table.insert(systems, { name = name, start = start, cleanup = cleanup, holdsPlaying = holdsPlaying == true })
end

-- Sets the one callback run as the last thing before Playing begins. It returns whether Playing may
-- begin; if not, it is asked again on the next frame. When last is true, Playing begins whatever it
-- returns. It must not yield, so nothing can change between it and Playing.
function RoundService.setBeforePlaying(callback: (roundId: number, last: boolean) -> boolean)
	beforePlaying = callback
end

-- Runs on its own thread, so an error or a yield can't hold up the round.
local function launch(system: System, stage: string, callback: Callback, roundId: number): Running
	local thread = task.spawn(function()
		-- The cast is for the type checker, which needs a second result to hold the error.
		local ok, err = xpcall(callback :: (number) -> ...any, debug.traceback, roundId)
		if not ok then
			warn(`Round system {system.name} failed in {stage}: {err}`)
		end
	end)
	return { system = system, thread = thread }
end

local function cancelUnfinished(running: { Running }, stage: string)
	for _, entry in running do
		if coroutine.status(entry.thread) ~= "dead" then
			warn(`Round system {entry.system.name} never finished {stage}`)
			pcall(task.cancel, entry.thread)
		end
	end
end

local function allFinished(running: { Running }): boolean
	for _, entry in running do
		if coroutine.status(entry.thread) ~= "dead" then
			return false
		end
	end
	return true
end

local function playRound()
	local inRound = table.clone(systems)
	local roundId = RoundState.openRound()
	enter("Preparing", GameConfig.Round.Preparing)

	-- Real seconds, so speeding up the states doesn't shorten it.
	local holdDeadline = os.clock() + GameConfig.Spawn.LoadTimeout
	local starts, holding = {}, {}
	for _, system in inRound do
		local running = launch(system, "start", system.start, roundId)
		table.insert(starts, running)
		if system.holdsPlaying then
			table.insert(holding, running)
		end
	end
	waitForTime()
	while not allFinished(holding) and os.clock() < holdDeadline do
		RunService.Heartbeat:Wait()
	end

	local check = beforePlaying
	while check do
		local last = os.clock() >= holdDeadline
		local ok, result = xpcall(check :: (number, boolean) -> ...any, debug.traceback, roundId, last)
		if not ok then
			warn(`The check before Playing failed: {result}`)
		end
		if last or not ok or result then
			break
		end
		RunService.Heartbeat:Wait()
	end

	hadStudents = false
	enter("Playing", GameConfig.Round.Duration)
	while RoundState.getState() == "Playing" do
		local students = countIn()
		RoundState.setStudentsLeft(students)
		if hadStudents and students == 0 then
			RoundService.endRound(roundId, "AllOut")
		elseif timeIsUp() then
			RoundService.endRound(roundId, "TimeUp")
		else
			RunService.Heartbeat:Wait()
		end
	end
	waitForTime()

	cancelUnfinished(starts, "start")
	-- Reverse order, so a system is cleaned up before the ones it was built on.
	local cleanups = {}
	for index = #inRound, 1, -1 do
		local system = inRound[index]
		table.insert(cleanups, launch(system, "cleanup", system.cleanup, roundId))
	end
	local deadline = os.clock() + CLEANUP_LIMIT
	while not allFinished(cleanups) and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	cancelUnfinished(cleanups, "cleanup")
end

local function run()
	while true do
		while not enoughPlayers() do
			RoundState.setPlayersNeeded(math.max(0, minPlayers() - #presentPlayers()))
			RunService.Heartbeat:Wait()
		end
		RoundState.setPlayersNeeded(0)
		enter("Intermission", GameConfig.Round.Intermission)
		while enoughPlayers() and not timeIsUp() do
			RunService.Heartbeat:Wait()
		end
		if enoughPlayers() then
			playRound()
		end
		RoundState.setState("Waiting", 0)
	end
end

function RoundService.start()
	task.spawn(run)
end

return RoundService
