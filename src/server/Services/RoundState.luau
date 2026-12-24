-- Holds the round data as attributes on ReplicatedStorage.RoundState, so late joiners can read it.
-- It only stores what it is told: it runs no loop or timers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoundState = {}

local folder = Instance.new("Folder")
folder.Name = "RoundState"

-- Only counts up, so an id is never reused in a server.
local lastId = 0

function RoundState.start()
	folder:SetAttribute("State", "")
	folder:SetAttribute("RoundId", 0)
	folder:SetAttribute("EndTime", 0)
	folder:SetAttribute("Winner", "")
	folder:SetAttribute("Reason", "")
	folder.Parent = ReplicatedStorage
end

-- 0 means no round is open.
function RoundState.getId(): number
	return (folder:GetAttribute("RoundId") or 0) :: any
end

function RoundState.openRound(): number
	lastId += 1
	folder:SetAttribute("Winner", "")
	folder:SetAttribute("Reason", "")
	folder:SetAttribute("RoundId", lastId)
	return lastId
end

function RoundState.closeRound(winner: string, reason: string)
	-- First, so messages for this round are refused from here on.
	folder:SetAttribute("RoundId", 0)
	folder:SetAttribute("Winner", winner)
	folder:SetAttribute("Reason", reason)
end

-- endTime is on the Workspace:GetServerTimeNow() clock, which clients share.
function RoundState.setState(state: string, endTime: number)
	folder:SetAttribute("State", state)
	folder:SetAttribute("EndTime", endTime)
end

return RoundState
