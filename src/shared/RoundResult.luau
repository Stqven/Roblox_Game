-- The result of a round, as the server publishes it and each client reads it. It travels as one
-- string, so that a client never sees half a result:
--   roundId|reason|winner|tasksDone|tasksTotal|caught
-- A string attribute that replicates holds at most MAX_LENGTH characters, and writing a longer one
-- throws.
local RoundResult = {}

export type Result = {
	roundId: number,
	reason: string, -- letters only, at most MAX_REASON
	winner: string, -- "Students", "Chaser", or "" for nobody
	tasksDone: number,
	tasksTotal: number,
	caught: number, -- Students caught, including any who have left since
}

RoundResult.MAX_LENGTH = 50
local MAX_REASON = 16

-- The reason as it can be sent, or "Other" for one that can't be.
function RoundResult.reason(reason: string): string
	if #reason <= MAX_REASON and string.match(reason, "^%a+$") then
		return reason
	end
	return "Other"
end

function RoundResult.encode(result: Result): string
	return string.format(
		"%d|%s|%s|%d|%d|%d",
		result.roundId,
		RoundResult.reason(result.reason),
		result.winner,
		result.tasksDone,
		result.tasksTotal,
		result.caught
	)
end

local function whole(text: string): number?
	return if string.match(text, "^%d+$") then tonumber(text) else nil
end

-- nil for an empty string, or for anything that is not a result.
function RoundResult.decode(text: unknown): Result?
	if type(text) ~= "string" then
		return nil
	end
	local fields = string.split(text, "|")
	if #fields ~= 6 then
		return nil
	end
	local reason, winner = fields[2], fields[3]
	local roundId, done, total, caught = whole(fields[1]), whole(fields[4]), whole(fields[5]), whole(fields[6])
	if
		not (roundId and done and total and caught)
		or RoundResult.reason(reason) ~= reason
		or (winner ~= "" and winner ~= "Students" and winner ~= "Chaser")
	then
		return nil
	end
	return {
		roundId = roundId,
		reason = reason,
		winner = winner,
		tasksDone = done,
		tasksTotal = total,
		caught = caught,
	}
end

return RoundResult
