-- Test only, built by coins.project.json and never published. Checks that a leaving player's coins
-- are saved, with a stand-in for the data store: no real data is read or written.
--
-- The project turns on Deferred signals and has the engine destroy a player who leaves. This script
-- also destroys the leaderboard before the game's own leaving handler runs, which is the worst
-- order the two can happen in. Each player is then kicked.
--
-- With 1 player, a plain Play, only the save is checked. Run it as a multiplayer test with 2
-- players to also check that a failed load is never written over.
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")

local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local DataService = require(Services:WaitForChild("DataService") :: ModuleScript) :: any

local LOADED_COINS, LEAVING_COINS = 7, 42

local passed, failed = 0, 0

local function say(text: string)
	local line = `[CoinsTest] {text}`
	print(line)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

-- The first key read loads, and every later one fails to.
local records: { [string]: any } = {}
local writes: { [string]: number } = {}
local goodKey: string? = nil
local store = {}

function store.GetAsync(_self: any, key: string)
	task.wait()
	if goodKey and goodKey ~= key then
		error("stand-in load failure")
	end
	goodKey = key
	records[key] = records[key] or { coins = LOADED_COINS, other = "kept" }
	return table.clone(records[key])
end

function store.UpdateAsync(_self: any, key: string, change: (any) -> any)
	-- A real write yields too, and the player is gone by the time it finishes.
	task.wait(0.5)
	records[key] = change(records[key] and table.clone(records[key]))
	writes[key] = (writes[key] or 0) + 1
end

local function destroyLeaderboard(player: Player)
	local leaderstats = player:FindFirstChild("leaderstats")
	if leaderstats then
		leaderstats:Destroy()
	end
end

-- Connected on both sides of the service's handler, so that one of them runs before it whichever
-- order the engine uses.
Players.PlayerRemoving:Connect(destroyLeaderboard)
DataService.start(store)
Players.PlayerRemoving:Connect(destroyLeaderboard)

local function coinsOf(player: Player): IntValue?
	local leaderstats = player:FindFirstChild("leaderstats")
	local coins = leaderstats and leaderstats:FindFirstChild("Coins")
	return if coins and coins:IsA("IntValue") then coins else nil
end

local function waitFor(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		task.wait(0.1)
	end
	return true
end

local function keyFor(player: Player): string
	return "player_" .. player.UserId
end

local function run()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	waitFor(60, function()
		return #Players:GetPlayers() >= wanted
	end)
	-- A second player who is slow to join must still be there for the failed load check.
	task.wait(5)
	local all = Players:GetPlayers()
	for _, player in all do
		waitFor(30, function()
			return coinsOf(player) ~= nil
		end)
	end

	local good: Player?, bad: Player? = nil, nil
	for _, player in all do
		if keyFor(player) == goodKey then
			good = player
		else
			bad = player
		end
	end
	if not good then
		check("load", false, "no player was loaded from the stand-in")
		return
	end

	if bad then
		local key = keyFor(bad)
		local coins = coinsOf(bad)
		if coins then
			coins.Value = 99
		end
		bad:Kick("Coins test: this is expected")
		task.wait(3)
		check("failed load is never saved", writes[key] == nil, `{writes[key] or 0} writes`)
	else
		say("SKIPPED failed load is never saved: needs 2 players")
	end

	local key = keyFor(good)
	local coins = coinsOf(good)
	check("loaded value", coins ~= nil and coins.Value == LOADED_COINS, tostring(coins and coins.Value))
	if not coins then
		return
	end
	-- Changed and gone in the same frame.
	coins.Value = LEAVING_COINS
	good:Kick("Coins test: this is expected")
	waitFor(5, function()
		return writes[key] ~= nil
	end)
	local record = records[key]
	check("leaving coins are saved", record.coins == LEAVING_COINS, `saved {record.coins}, wanted {LEAVING_COINS}`)
	check(
		"saved format is unchanged",
		type(record.coins) == "number" and record.other == "kept",
		`other is {record.other}`
	)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
