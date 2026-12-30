-- Holds the round data as attributes on ReplicatedStorage.RoundState, so late joiners can read it.
-- It only stores what it is told: it runs no loop or timers.
--
-- The Result attribute is the last round's result as one string, read with Shared.RoundResult. It is
-- empty from the start of a round until that round has one. The server also keeps each round's
-- result, in memory only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundResult = require(ReplicatedStorage.Shared.RoundResult)

local RoundState = {}

local folder = Instance.new("Folder")
folder.Name = "RoundState"

-- Only counts up, so an id is never reused in a server.
local lastId = 0
-- By round id.
local results: { [number]: RoundResult.Result } = {}

-- The states each state may change to. Changing to the current state is not allowed.
local allowed: { [string]: { string } } = {
	Waiting = { "Intermission" },
	Intermission = { "Preparing", "Waiting" },
	Preparing = { "Playing" },
	Playing = { "Results" },
	Results = { "Waiting" },
}

function RoundState.start()
	folder:SetAttribute("State", "Waiting")
	folder:SetAttribute("RoundId", 0)
	folder:SetAttribute("EndTime", 0)
	folder:SetAttribute("Result", "")
	folder:SetAttribute("PlayersNeeded", 0)
	folder:SetAttribute("StudentsLeft", 0)
	folder:SetAttribute("TasksDone", 0)
	folder:SetAttribute("TasksTotal", 0)
	folder.Parent = ReplicatedStorage
end

-- 0 means no round is open.
function RoundState.getId(): number
	return (folder:GetAttribute("RoundId") or 0) :: any
end

function RoundState.getState(): string
	return (folder:GetAttribute("State") or "") :: any
end

function RoundState.getEndTime(): number
	return (folder:GetAttribute("EndTime") or 0) :: any
end

-- How many more players a round needs. Only for showing.
function RoundState.setPlayersNeeded(count: number)
	folder:SetAttribute("PlayersNeeded", count)
end

-- How many Students are still in. Only for showing.
function RoundState.setStudentsLeft(count: number)
	folder:SetAttribute("StudentsLeft", count)
end

function RoundState.setTasks(done: number, total: number)
	folder:SetAttribute("TasksDone", done)
	folder:SetAttribute("TasksTotal", total)
end

-- Finished and total tasks. A total of 0 means there are none, never that all are done.
function RoundState.getTasks(): (number, number)
	return (folder:GetAttribute("TasksDone") or 0) :: any, (folder:GetAttribute("TasksTotal") or 0) :: any
end

function RoundState.openRound(): number
	lastId += 1
	folder:SetAttribute("Result", "")
	folder:SetAttribute("StudentsLeft", 0)
	RoundState.setTasks(0, 0)
	folder:SetAttribute("RoundId", lastId)
	return lastId
end

-- Returns false, and changes nothing, if that round already has a result.
function RoundState.closeRound(result: RoundResult.Result): boolean
	if results[result.roundId] then
		return false
	end
	-- Encoded before anything changes, so a failure can't leave a round half closed.
	local copy = table.clone(result)
	copy.reason = RoundResult.reason(copy.reason)
	local text = RoundResult.encode(copy)
	local stored = table.freeze(copy) :: any
	results[stored.roundId] = stored
	-- First, so messages for this round are refused from here on.
	folder:SetAttribute("RoundId", 0)
	folder:SetAttribute("Result", text)
	return true
end

-- nil for a round that has not ended.
function RoundState.getResult(roundId: number): RoundResult.Result?
	return results[roundId]
end

-- endTime is on the Workspace:GetServerTimeNow() clock, which clients share.
-- Returns false, and changes nothing, if the current state may not change to this one.
function RoundState.setState(state: string, endTime: number): boolean
	local current = RoundState.getState()
	local nextStates = allowed[current]
	if not nextStates or not table.find(nextStates, state) then
		warn(`Refused round state change from {current} to {state}`)
		return false
	end
	folder:SetAttribute("State", state)
	folder:SetAttribute("EndTime", endTime)
	return true
end

return RoundState
