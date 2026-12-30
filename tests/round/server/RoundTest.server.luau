-- Test only, built by test.project.json and never published. Drives rounds through the real
-- services and prints PASS or FAIL lines. Takes about five minutes.
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local RoundResult = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("RoundResult") :: ModuleScript) :: any

local TAG = "RoundTestItem"
local MARKER = "RoundTestMarker"
local HELD = 100 -- a minimum no test reaches, so no round starts

local lines: { string } = {}
local passed, failed = 0, 0
local warnings: { string } = {}
local errors: { string } = {}

local function say(text: string)
	local line = `[RoundTest] {text}`
	table.insert(lines, line)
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

LogService.MessageOut:Connect(function(message, kind)
	if kind == Enum.MessageType.MessageWarning then
		table.insert(warnings, message)
	elseif kind == Enum.MessageType.MessageError then
		table.insert(errors, message)
	end
end)

local function roundFolder(): Instance
	return ReplicatedStorage:WaitForChild("RoundState")
end

local function setMinPlayers(count: number)
	Workspace:SetAttribute("RoundMinPlayers", count)
end

-- Before anything yields, so no round starts until the test asks for one.
setMinPlayers(HELD)

local report = Instance.new("RemoteEvent")
report.Name = "RoundTestReport"
report.Parent = ReplicatedStorage

-- Leaver makes one of everything a round system could leave behind.
local parts: { Instance } = {}
local connections: { RBXScriptConnection } = {}
local threads: { thread } = {}
local skipCleanup = false
local roundsStarted = 0

local function removeLeftovers()
	for _, part in parts do
		part:Destroy()
	end
	for _, connection in connections do
		connection:Disconnect()
	end
	for _, thread in threads do
		if coroutine.status(thread) ~= "dead" then
			task.cancel(thread)
		end
	end
	table.clear(parts)
end

local function makePart(name: string)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CFrame = CFrame.new(0, 50, 0)
	CollectionService:AddTag(part, TAG)
	part.Parent = Workspace
	table.insert(parts, part)
end

RoundService.register("Leaver", function()
	roundsStarted += 1
	makePart("RoundTestItem")
	makePart(MARKER)
	table.insert(connections, RunService.Heartbeat:Connect(function() end))
	table.insert(
		threads,
		task.spawn(function()
			while true do
				task.wait()
			end
		end)
	)
end, function()
	if not skipCleanup then
		removeLeftovers()
	end
end)

local function raise()
	error("expected test error")
end

RoundService.register("Error", raise, raise)

local function hang()
	table.insert(threads, coroutine.running())
	coroutine.yield()
end

RoundService.register("Hang", hang, hang)

type Counts = {
	items: number,
	markers: number,
	connections: number,
	threads: number,
	workspace: number,
}

local function isInCharacter(instance: Instance): boolean
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and (instance == character or instance:IsDescendantOf(character)) then
			return true
		end
	end
	return false
end

local function count(): Counts
	local result = { items = 0, markers = 0, connections = 0, threads = 0, workspace = 0 }
	result.items = #CollectionService:GetTagged(TAG)
	for _, instance in Workspace:GetDescendants() do
		if instance.Name == MARKER then
			result.markers += 1
		end
		if not isInCharacter(instance) then
			result.workspace += 1
		end
	end
	for _, connection in connections do
		if connection.Connected then
			result.connections += 1
		end
	end
	for _, thread in threads do
		if coroutine.status(thread) ~= "dead" then
			result.threads += 1
		end
	end
	return result
end

local function describe(c: Counts): string
	return `items {c.items}, markers {c.markers}, connections {c.connections}, threads {c.threads}, `
		.. `workspace {c.workspace}`
end

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			error(`Timed out waiting for {what}, state {RoundState.getState()}`)
		end
		RunService.Heartbeat:Wait()
	end
end

local function waitState(state: string, seconds: number?)
	waitFor(state, seconds or 30, function()
		return RoundState.getState() == state
	end)
end

local function frames(number: number)
	for _ = 1, number do
		RunService.Heartbeat:Wait()
	end
end

-- Written apart from the table in RoundState, so a mistake there shows up.
local allowed: { [string]: { [string]: boolean } } = {
	Waiting = { Intermission = true },
	Intermission = { Preparing = true, Waiting = true },
	Preparing = { Playing = true },
	Playing = { Results = true },
	Results = { Waiting = true },
}
local names = { "Waiting", "Intermission", "Preparing", "Playing", "Results", "Bogus", "" }

local refusals: { string } = {}

-- Tries every change the current state must refuse.
local function tryRefused(state: string)
	local endTime = RoundState.getEndTime()
	local tried, good = 0, 0
	for _, name in names do
		if not allowed[state][name] then
			tried += 1
			local result = RoundState.setState(name, 123)
			if result == false and RoundState.getState() == state and RoundState.getEndTime() == endTime then
				good += 1
			end
			table.insert(refusals, `Refused round state change from {state} to {name}`)
		end
	end
	check("AC4 refused", good == tried, `{state}: {good} of {tried} disallowed changes refused`)
end

-- The string a result travels as. The attribute it goes in holds at most 50 characters.
local function resultText()
	local fields = { "roundId", "reason", "winner", "tasksDone", "tasksTotal", "caught" }
	local longest, wrong = "", {}
	for _, reason in { "TasksDone", "AllCaught", "TimeUp", "Cancelled", "Other", string.rep("a", 16) } do
		for _, winner in { "Students", "Chaser", "" } do
			local result = {
				roundId = 9999999999,
				reason = reason,
				winner = winner,
				tasksDone = 999,
				tasksTotal = 999,
				caught = 999,
			}
			local text = RoundResult.encode(result)
			if #text > #longest then
				longest = text
			end
			local back = RoundResult.decode(text)
			for _, field in fields do
				if not back or back[field] ~= (result :: any)[field] then
					table.insert(wrong, `{text} lost {field}`)
					break
				end
			end
		end
	end
	check(
		"result round trip",
		#wrong == 0,
		if #wrong == 0 then "every reason and winner" else table.concat(wrong, ", ")
	)
	local written = pcall(function()
		roundFolder():SetAttribute("RoundTestResult", longest)
	end)
	roundFolder():SetAttribute("RoundTestResult", nil)
	check("result fits an attribute", #longest <= 50 and written, `{#longest} characters, written {written}: {longest}`)

	local bad = {
		"",
		"1|TimeUp|Chaser|0|0",
		"1|TimeUp|Chaser|0|0|0|0",
		"1.5|TimeUp|Chaser|0|0|0",
		"1|TimeUp|Chaser|x|0|0",
		"1|TimeUp|Chaser|0|-1|0",
		"1|TimeUp|Chaser|0|0|",
		"1|TimeUp|Chaser|0|0|1e3",
		"1||Chaser|0|0|0",
		"1|TimeUp|Nobody|0|0|0",
		'{"roundId":1}',
	}
	local taken = {}
	for _, text in bad do
		if RoundResult.decode(text) ~= nil then
			table.insert(taken, `"{text}"`)
		end
	end
	if RoundResult.decode(nil) ~= nil or RoundResult.decode(5) ~= nil then
		table.insert(taken, "not a string")
	end
	check("bad results refused", #taken == 0, `taken: {table.concat(taken, ", ")}`)
end

-- With the id taken away, as between rounds, nothing may end the round or store a result.
local function idZero(id: number)
	roundFolder():SetAttribute("RoundId", 0)
	local ended = RoundService.endRound(0, "Zero")
	RoundService.checkRound(0)
	local state = RoundState.getState()
	roundFolder():SetAttribute("RoundId", id)
	check(
		"round id 0",
		ended == false and state == "Playing" and RoundState.getResult(0) == nil,
		`ended {ended}, state {state}`
	)
end

-- A reason that can't be sent must not stop the round or the ones after it.
local function badReason()
	setMinPlayers(1)
	waitState("Playing")
	setMinPlayers(HELD)
	local id = RoundState.getId()
	local ended = RoundService.endRound(id, string.rep("a|", 40))
	local result = RoundState.getResult(id)
	local sent = RoundResult.decode(roundFolder():GetAttribute("Result"))
	check(
		"reason that can't be sent",
		ended == true and result ~= nil and result.reason == "Other" and sent ~= nil and sent.reason == "Other",
		`ended {ended}, result {roundFolder():GetAttribute("Result")}`
	)
	waitState("Waiting")
end

local function refusedRounds()
	tryRefused("Waiting")
	setMinPlayers(1)
	waitState("Intermission")
	tryRefused("Intermission")
	waitState("Preparing")
	tryRefused("Preparing")
	waitState("Playing")
	tryRefused("Playing")

	local id = RoundState.getId()
	idZero(id)
	local first = RoundService.endRound(id, "First")
	local second = RoundService.endRound(id, "Second")
	local result = RoundState.getResult(id)
	local reason = result and result.reason
	check(
		"end once",
		first == true and second == false and reason == "First",
		`first {first}, second {second}, reason {reason}`
	)
	tryRefused("Results")

	frames(2)
	local logged = 0
	for _, line in refusals do
		if table.find(warnings, line) then
			logged += 1
		end
	end
	check("AC4 logged", logged == #refusals, `{logged} of {#refusals} refusals logged`)
	return id
end

local function allCaughtRound(oldId: number, player: Player)
	-- Waiting can pass within one frame, so this waits for the next round itself.
	waitFor("the next round", 30, function()
		return RoundState.getState() == "Playing" and RoundState.getId() ~= oldId
	end)
	local id = RoundState.getId()
	local old = RoundService.endRound(oldId, "Old")
	check("old id", old == false and RoundState.getState() == "Playing", `id {oldId} in round {id}: {old}`)

	PlayerState.setRole(player, "Student")
	PlayerState.setStatus(player, "Grabbed")
	frames(5)
	check("Grabbed is not out", RoundState.getState() == "Playing", `state {RoundState.getState()}`)

	local took = RoundService.catchStudent(id, player)
	waitState("Results", 1)
	local result = RoundState.getResult(id)
	check(
		"all caught",
		took == true
			and result ~= nil
			and result.reason == "AllCaught"
			and result.winner == "Chaser"
			and result.caught == 1,
		`caught {took}, result {roundFolder():GetAttribute("Result")}`
	)

	PlayerState.setRole(player, "None")
	PlayerState.setStatus(player, "Lobby")
end

-- Runs until the given round has been played, then holds in Waiting.
local function playUntil(round: number)
	setMinPlayers(1)
	waitFor(`round {round}`, 120, function()
		return roundsStarted >= round
	end)
	setMinPlayers(HELD)
	waitState("Waiting")
end

local function leakRounds(before: Counts)
	playUntil(9)
	-- The id of the last round to be played, so that its result can be read.
	local lastId = 0
	local connection = roundFolder():GetAttributeChangedSignal("RoundId"):Connect(function()
		lastId = math.max(lastId, RoundState.getId())
	end)
	playUntil(10)
	connection:Disconnect()
	local after = count()
	say(`before round 1: {describe(before)}`)
	say(`after round 10: {describe(after)}`)
	local same = after.items == before.items
		and after.markers == before.markers
		and after.connections == before.connections
		and after.threads == before.threads
		and after.workspace == before.workspace
	check("AC2", same and roundsStarted == 10, `{roundsStarted} rounds`)
	local result = RoundState.getResult(lastId)
	check(
		"time up",
		result ~= nil and result.reason == "TimeUp" and result.winner == "Chaser" and result.caught == 0,
		`round {lastId}, result {roundFolder():GetAttribute("Result")}`
	)

	-- Proves the counting would notice a leak.
	skipCleanup = true
	playUntil(11)
	local leaked = count()
	say(`round 11 without cleanup: {describe(leaked)}`)
	check(
		"leak is seen",
		leaked.items > after.items
			and leaked.markers > after.markers
			and leaked.connections > after.connections
			and leaked.threads > after.threads
			and leaked.workspace > after.workspace,
		"every count rose"
	)
	skipCleanup = false
	removeLeftovers()
	frames(2)
	say(`leftovers removed: {describe(count())}`)
end

local function tooFewPlayers()
	setMinPlayers(1)
	waitState("Intermission")
	local rounds = roundsStarted
	setMinPlayers(HELD)
	waitState("Waiting", 1)
	frames(30)
	check(
		"too few players",
		RoundState.getState() == "Waiting" and roundsStarted == rounds and RoundState.getId() == 0,
		`state {RoundState.getState()}, rounds started {roundsStarted - rounds}`
	)
end

local function joinMidRound()
	local joinedAt: { [Player]: number } = {}
	local answered = false
	local added = Players.PlayerAdded:Connect(function(player)
		joinedAt[player] = os.clock()
	end)
	report.OnServerEvent:Connect(function(player, state: any, text: any, sinceScript: any)
		local joined = joinedAt[player]
		if not joined or answered then
			return
		end
		answered = true
		local sinceJoin = os.clock() - joined
		local remaining = math.ceil(RoundState.getEndTime() - Workspace:GetServerTimeNow())
		local minutes, seconds = string.match(tostring(text), "^(%d+):(%d%d)$")
		local shown = if minutes then (tonumber(minutes) :: number) * 60 + (tonumber(seconds) :: number) else -1
		check(
			"AC3 state",
			state == "Playing" and RoundState.getState() == "Playing" and shown >= 0,
			`client state {state}, label "{text}"`
		)
		check("AC3 time", math.abs(shown - remaining) <= 1, `label {shown} s, server {remaining} s`)
		check(
			"AC3 within 2 s",
			sinceJoin <= 2,
			string.format(
				"%.2f s after PlayerAdded, %.2f s after the client script started",
				sinceJoin,
				sinceScript :: number
			)
		)
	end)

	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	if not ok then
		say(`AC3 SKIPPED: could not add a player ({err})`)
	else
		local deadline = os.clock() + 60
		while not answered and os.clock() < deadline do
			task.wait(0.2)
		end
		if not answered then
			check("AC3", false, "no report from a joining client within 60 s")
		end
	end
	added:Disconnect()
end

local function realRound()
	setMinPlayers(1)
	waitState("Preparing")
	-- Only Playing and what follows run at real speed.
	Workspace:SetAttribute("RoundSpeed", 1)

	local folder = roundFolder()
	local startServer, startClock, endServer, endClock = 0, 0, 0, 0
	local connection = folder:GetAttributeChangedSignal("State"):Connect(function()
		local state = folder:GetAttribute("State")
		if state == "Playing" then
			startServer, startClock = Workspace:GetServerTimeNow(), os.clock()
		elseif state == "Results" then
			endServer, endClock = Workspace:GetServerTimeNow(), os.clock()
		end
	end)
	waitState("Playing")
	setMinPlayers(1)
	say("real 180 s round started")
	local id = RoundState.getId()
	task.delay(60, joinMidRound)
	waitState("Results", 200)
	frames(2)
	connection:Disconnect()

	local elapsed = endServer - startServer
	check(
		"AC1",
		math.abs(elapsed - 180) <= 0.25,
		string.format("Playing lasted %.3f s by server time, %.3f s by os.clock", elapsed, endClock - startClock)
	)
	local result = RoundState.getResult(id)
	check(
		"real round ending",
		result ~= nil and result.reason == "TimeUp" and result.winner == "Chaser" and result.caught == 0,
		`round {id}, result {folder:GetAttribute("Result")}`
	)
	setMinPlayers(HELD)
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	waitFor("a player", 120, function()
		local player = Players:GetPlayers()[1]
		return player ~= nil and player.Presence == Enum.PlayerPresence.Connected and player.Character ~= nil
	end)
	task.wait(2) -- for the character to finish loading
	local player = Players:GetPlayers()[1]
	local before = count()

	resultText()
	local firstId = refusedRounds()
	allCaughtRound(firstId, player)
	leakRounds(before)
	badReason()
	tooFewPlayers()
	realRound()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`DONE: {passed} passed, {failed} failed`)

-- Ends the session only when the test was launched for this.
if StudioTestService:GetTestArgs() == "RoundTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
