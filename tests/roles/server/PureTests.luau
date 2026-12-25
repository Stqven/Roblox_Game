-- Test only. Checks the Chaser selection rules with made-up ids and seeded random numbers.
local ServerScriptService = game:GetService("ServerScriptService")

local Server = ServerScriptService:WaitForChild("Server")
local ChaserTurns = require(Server:WaitForChild("ChaserTurns") :: ModuleScript) :: any

local SEEDS = 2000
local SIX = { 11, 12, 13, 14, 15, 16 }

type Check = (name: string, ok: boolean, detail: string) -> ()

local function newTurns(seed: number): any
	local random = Random.new(seed)
	return ChaserTurns.new(function(min, max)
		return random:NextInteger(min, max)
	end)
end

local function joinAll(turns: any, ids: { number })
	local others = {}
	for _, id in ids do
		turns.join(id, others)
		table.insert(others, id)
	end
end

local function playRound(turns: any, ids: { number }, forced: { [number]: string }?): number?
	local chosen = turns.choose(ids, forced or {})
	if chosen then
		turns.record(chosen)
	end
	return chosen
end

local function sixRounds(check: Check)
	local good = 0
	local first: { [number]: number } = {}
	local twice = 0
	for seed = 1, SEEDS do
		local turns = newTurns(seed)
		joinAll(turns, SIX)
		local seen: { [number]: number } = {}
		local previous = nil
		local once = true
		for round = 1, 24 do
			local chosen = playRound(turns, SIX) :: number
			if chosen == previous then
				twice += 1
			end
			previous = chosen
			seen[chosen] = (seen[chosen] or 0) + 1
			if round == 1 then
				first[chosen] = (first[chosen] or 0) + 1
			end
			-- Every block of six rounds must use each player once.
			if round % 6 == 0 then
				for _, id in SIX do
					once = once and seen[id] == round / 6
				end
			end
		end
		if once then
			good += 1
		end
	end
	check("pure AC2 each once in six rounds", good == SEEDS, `{good} of {SEEDS} seeds, four blocks each`)
	check("pure never twice running", twice == 0, `{twice} repeats`)

	local least, most = math.huge, 0
	for _, id in SIX do
		least = math.min(least, first[id] or 0)
		most = math.max(most, first[id] or 0)
	end
	check("pure first pick is even", least > SEEDS / 8 and most < SEEDS / 4.5, `{least} to {most} of {SEEDS}`)
end

local function joiners(check: Check)
	local mid, full, rejoin, twoPlayers = 0, 0, 0, 0
	for seed = 1, SEEDS do
		-- Joins when two of three have had a turn: the lowest count is 0, so no head start.
		local turns = newTurns(seed)
		joinAll(turns, { 1, 2, 3 })
		local had = { [playRound(turns, { 1, 2, 3 }) :: number] = true }
		had[playRound(turns, { 1, 2, 3 }) :: number] = true
		turns.join(4, { 1, 2, 3 })
		local third = playRound(turns, { 1, 2, 3, 4 }) :: number
		local fourth = playRound(turns, { 1, 2, 3, 4 }) :: number
		if not had[third] and not had[fourth] and third ~= fourth then
			mid += 1
		end

		-- Joins after a full cycle: level with the others, not owed the turns they missed.
		turns = newTurns(seed)
		joinAll(turns, { 1, 2, 3 })
		for _ = 1, 6 do
			playRound(turns, { 1, 2, 3 })
		end
		turns.join(4, { 1, 2, 3 })
		local count = 0
		for _ = 1, 8 do
			if playRound(turns, { 1, 2, 3, 4 }) == 4 then
				count += 1
			end
		end
		if count == 2 then
			full += 1
		end

		-- Leaving and joining again keeps the count.
		turns = newTurns(seed)
		joinAll(turns, { 1, 2, 3 })
		local gone = playRound(turns, { 1, 2, 3 }) :: number
		local stayed = {}
		for _, id in { 1, 2, 3 } do
			if id ~= gone then
				table.insert(stayed, id)
			end
		end
		turns.join(gone, stayed)
		local second = playRound(turns, { 1, 2, 3 })
		local last = playRound(turns, { 1, 2, 3 })
		if second ~= gone and last ~= gone then
			rejoin += 1
		end

		turns = newTurns(seed)
		joinAll(turns, { 1, 2 })
		local a, b, c = playRound(turns, { 1, 2 }), playRound(turns, { 1, 2 }), playRound(turns, { 1, 2 })
		if a ~= b and a == c then
			twoPlayers += 1
		end
	end
	check("pure joiner mid-cycle", mid == SEEDS, `{mid} of {SEEDS}`)
	check("pure joiner after a cycle", full == SEEDS, `{full} of {SEEDS}`)
	check("pure rejoiner keeps their count", rejoin == SEEDS, `{rejoin} of {SEEDS}`)
	check("pure two players alternate", twoPlayers == SEEDS, `{twoPlayers} of {SEEDS}`)
end

local function forced(check: Check)
	local turns = newTurns(1)
	joinAll(turns, { 1, 2, 3 })
	local wanted = true
	for _ = 1, 5 do
		wanted = wanted and playRound(turns, { 1, 2, 3 }, { [2] = "Chaser" }) == 2
	end
	check("pure forced Chaser, every round", wanted, "player 2")
	local after = playRound(turns, { 1, 2, 3 })
	check("pure forced rounds count as turns", after ~= 2, `then {after}`)

	local avoided = true
	for _ = 1, 20 do
		avoided = avoided and playRound(turns, { 1, 2, 3 }, { [1] = "Student" }) ~= 1
	end
	check("pure forced Student", avoided, "player 1 never picked")
	local none = turns.choose({ 1, 2 }, { [1] = "Student", [2] = "Student" })
	check("pure all forced to Student", none == nil, `chose {none}`)
	check("pure no candidates", turns.choose({}, {}) == nil, "nobody")
	local one, two = playRound(turns, { 3 }), playRound(turns, { 3 })
	check("pure a lone player", one == 3 and two == 3, "twice")
end

return function(check: Check)
	sixRounds(check)
	joiners(check)
	forced(check)
end
