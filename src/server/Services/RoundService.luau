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
-- also check that RoundState.getState() is "Playing", or call isOpen.
--
-- checkRound decides who has won. Whatever may decide it calls that, and endRound stores the one
-- result of the round.
--
-- A system that holds something for a player calls onLeave, so that it is put right before a winner
-- is decided without them.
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
type LeaveStep = { name: string, run: (player: Player) -> () }

-- By reason. Nobody wins for any other.
local WINNERS: { [string]: string } = {
	TasksDone = "Students",
	AllCaught = "Chaser",
	TimeUp = "Chaser",
}

local systems: { System } = {}
local beforePlaying: ((roundId: number, last: boolean) -> boolean)? = nil
local leaveSteps: { LeaveStep } = {}
-- Everyone here who has not left. A leaver is out of it before their Player is gone.
local known: { [Player]: boolean } = {}
-- This round so far. A side that never existed can't be lost.
local hadStudents = false
local chaser: Player? = nil -- the last one seen still in
local caught = 0 -- Students caught, including any who have left since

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
		if known[player] and player.Presence == Enum.PlayerPresence.Connected then
			table.insert(present, player)
		end
	end
	return present
end

local function enoughPlayers(): boolean
	return #presentPlayers() >= minPlayers()
end

-- Notes who is taking part, and counts the Students still in.
local function look(): number
	local students = 0
	for _, player in presentPlayers() do
		local role = PlayerState.getRole(player)
		local out = PlayerState.getStatus(player) == "Spectating"
		if role == "Student" then
			hadStudents = true
			if not out then
				students += 1
			end
		elseif role == "Chaser" and not out then
			chaser = player
		end
	end
	return students
end

-- Left, or died or reset. A change of role alone is not a loss.
local function chaserLost(): boolean
	return chaser ~= nil and (not known[chaser] or PlayerState.getStatus(chaser) == "Spectating")
end

-- Runs the leave steps for a player who has left, once. It must never yield.
local function settle(player: Player)
	if not known[player] then
		return
	end
	known[player] = nil
	for _, step in leaveSteps do
		local ok, err = xpcall(step.run :: (Player) -> ...any, debug.traceback, player)
		if not ok then
			warn(`Leave step {step.name} failed: {err}`)
		end
	end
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
-- request counts. Id 0 names no round. It must never yield.
function RoundService.endRound(roundId: number, reason: string): boolean
	if RoundState.getState() ~= "Playing" or roundId == 0 or roundId ~= RoundState.getId() then
		return false
	end
	local done, total = RoundState.getTasks()
	local stored = RoundState.closeRound({
		roundId = roundId,
		reason = reason,
		winner = WINNERS[reason] or "",
		tasksDone = done,
		tasksTotal = total,
		caught = caught,
	})
	if not stored then
		return false
	end
	enter("Results", GameConfig.Round.Results)
	return true
end

-- Whether this round is being played and still has time.
function RoundService.isOpen(roundId: number): boolean
	return RoundState.getState() == "Playing" and roundId == RoundState.getId() and not timeIsUp()
end

-- Ends the round if it is decided. Called after whatever may decide it, and on each frame of Playing
-- for what nothing announces. The first match below wins. It must never yield.
function RoundService.checkRound(roundId: number)
	-- A player can be gone before PlayerRemoving is heard.
	for player in known do
		if player.Parent ~= Players then
			settle(player)
		end
	end
	if RoundState.getState() ~= "Playing" or roundId == 0 or roundId ~= RoundState.getId() then
		return
	end
	local students = look()
	RoundState.setStudentsLeft(students)
	local done, total = RoundState.getTasks()
	local noneIn = hadStudents and students == 0
	if total > 0 and done >= total then
		RoundService.endRound(roundId, "TasksDone")
	elseif noneIn and caught > 0 then
		RoundService.endRound(roundId, "AllCaught")
	elseif timeIsUp() then
		RoundService.endRound(roundId, "TimeUp")
	elseif noneIn or chaserLost() then
		RoundService.endRound(roundId, "Cancelled")
	end
end

-- Takes a grabbed Student out of the round, which may end it. Returns whether it did: not once the
-- round or its time is over, and only the first time. It must never yield.
function RoundService.catchStudent(roundId: number, student: Player): boolean
	if
		not RoundService.isOpen(roundId)
		or PlayerState.getRole(student) ~= "Student"
		or PlayerState.getStatus(student) ~= "Grabbed"
	then
		return false
	end
	PlayerState.setStatus(student, "Spectating")
	caught += 1
	RoundService.checkRound(roundId)
	return true
end

-- Steps run in the order they were added, once for each player who leaves, in any state. A step must
-- not yield, and an error in one doesn't stop the rest.
function RoundService.onLeave(name: string, step: (player: Player) -> ())
	table.insert(leaveSteps, { name = name, run = step })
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
	hadStudents, chaser, caught = false, nil, 0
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
	-- The systems have set the roles by now, so a side lost before Playing is still known.
	look()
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

	enter("Playing", GameConfig.Round.Duration)
	-- A frame first, so that whatever waits for Playing sees it before the round can end.
	while RoundState.getState() == "Playing" do
		RunService.Heartbeat:Wait()
		RoundService.checkRound(roundId)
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
	Players.PlayerAdded:Connect(function(player)
		known[player] = true
	end)
	for _, player in Players:GetPlayers() do
		known[player] = true
	end
	Players.PlayerRemoving:Connect(function(player)
		settle(player)
		RoundService.checkRound(RoundState.getId())
	end)
	task.spawn(run)
end

return RoundService
