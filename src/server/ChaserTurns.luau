-- Who is the Chaser. Pure rules over numeric ids: no services and no Players. RoleService feeds it
-- UserIds. The counts live in server memory and end with the server.
local ChaserTurns = {}

export type Forced = "Chaser" | "Student"

export type Turns = {
	join: (id: number, otherIds: { number }) -> (),
	choose: (candidates: { number }, forced: { [number]: Forced }) -> number?,
	record: (id: number) -> (),
}

-- nextInteger gives a whole number from min to max, both included, so a test can seed it.
function ChaserTurns.new(nextInteger: (min: number, max: number) -> number): Turns
	-- Kept after a player leaves, so leaving and rejoining gains nothing.
	local counts: { [number]: number } = {}
	local last: number? = nil

	-- A player who joins late starts level with whoever has had the fewest turns, not ahead of them.
	local function join(id: number, otherIds: { number })
		local lowest: number? = nil
		for _, other in otherIds do
			local count = counts[other]
			if other ~= id and count and (not lowest or count < lowest) then
				lowest = count
			end
		end
		counts[id] = math.max(counts[id] or 0, lowest or 0)
	end

	-- Returns nil only if there is no candidate who may be the Chaser.
	local function choose(candidates: { number }, forced: { [number]: Forced }): number?
		local pool = {}
		for _, id in candidates do
			if forced[id] ~= "Student" then
				table.insert(pool, id)
			end
		end

		local wanted = {}
		for _, id in pool do
			if forced[id] == "Chaser" then
				table.insert(wanted, id)
			end
		end
		if #wanted > 0 then
			pool = wanted
		end

		-- Nobody is the Chaser twice running while someone else can be.
		local index = if last then table.find(pool, last) else nil
		if index and #pool > 1 then
			table.remove(pool, index)
		end

		local fewest = math.huge
		local due = {}
		for _, id in pool do
			local count = counts[id] or 0
			if count < fewest then
				fewest = count
				due = { id }
			elseif count == fewest then
				table.insert(due, id)
			end
		end
		if #due == 0 then
			return nil
		end
		return due[nextInteger(1, #due)]
	end

	-- Counts one turn.
	local function record(id: number)
		counts[id] = (counts[id] or 0) + 1
		last = id
	end

	return { join = join, choose = choose, record = record }
end

return ChaserTurns
