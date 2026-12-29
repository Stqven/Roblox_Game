-- The result of a round, as the server publishes it and each client reads it. It travels as one
-- string, so that a client never sees half a result.
local HttpService = game:GetService("HttpService")

local RoundResult = {}

export type Result = {
	roundId: number,
	reason: string,
	winner: string, -- "Students", "Chaser", or "" for nobody
	tasksDone: number,
	tasksTotal: number,
	caught: number, -- Students caught, including any who have left since
}

function RoundResult.encode(result: Result): string
	return HttpService:JSONEncode(result)
end

-- nil for an empty string, or for anything that is not a result.
function RoundResult.decode(text: unknown): Result?
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local ok, value = pcall(function(): any
		return HttpService:JSONDecode(text)
	end)
	if
		not ok
		or type(value) ~= "table"
		or type(value.roundId) ~= "number"
		or type(value.reason) ~= "string"
		or type(value.winner) ~= "string"
		or type(value.tasksDone) ~= "number"
		or type(value.tasksTotal) ~= "number"
		or type(value.caught) ~= "number"
	then
		return nil
	end
	return value :: any
end

return RoundResult
