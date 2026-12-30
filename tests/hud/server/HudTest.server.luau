-- Test only, built by hud.project.json and never published. Drives rounds through the real services,
-- asks each client what its HUD shows and prints PASS, FAIL or SKIPPED lines. Takes about a minute.
-- The layout checks run at the screen size the session has, so run it once for each size. The
-- two-client checks need a multiplayer test session; a plain Play skips them.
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

local HELD = 100 -- a minimum no test reaches, so no round starts
local CLOCK = "^%d+:%d%d$"
-- This place has no task types.
local NONE_CAUGHT = "Tasks: 0 / 0    Students caught: 0"
local ONE_CAUGHT = "Tasks: 0 / 0    Students caught: 1"
-- The longest result a full round can give: two tasks for each of five Students.
local WIDEST_COUNTS = "Tasks: 10 / 10    Students caught: 5"

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local errors: { string } = {}

local function say(text: string)
	local line = `[HudTest] {text}`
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

local function skip(name: string, why: string)
	skipped += 1
	say(`SKIPPED {name}: {why}`)
end

LogService.MessageOut:Connect(function(message, kind)
	if kind == Enum.MessageType.MessageError then
		table.insert(errors, message)
	end
end)

local function setMinPlayers(count: number)
	Workspace:SetAttribute("RoundMinPlayers", count)
end

local function setSpeed(speed: number)
	Workspace:SetAttribute("RoundSpeed", speed)
end

-- Before anything yields, so no round starts until the test asks for one.
setMinPlayers(HELD)
setSpeed(1)

local report = Instance.new("RemoteEvent")
report.Name = "HudTestReport"
report.Parent = ReplicatedStorage
local ask = Instance.new("RemoteFunction")
ask.Name = "HudTestAsk"
ask.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
-- When each client's status label first showed each text, in ms. Only filled while measuring.
local clocks: { [Player]: { [string]: number } }? = nil

report.OnServerEvent:Connect(function(player, kind: any, text: any, ms: any)
	if kind == "ready" then
		ready[player] = true
	elseif clocks and kind == "clock" and type(text) == "string" and string.match(text, CLOCK) then
		local seen = clocks[player] or {}
		clocks[player] = seen
		seen[text] = seen[text] or ms
	end
end)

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

local function snapshot(player: Player, what: string?): any
	return ask:InvokeClient(player, what or "text")
end

-- Waits up to 2 s for the client's HUD to show every wanted value. A value starting with ^ is a
-- pattern.
local function expect(name: string, player: Player, wanted: { [string]: any })
	local deadline = os.clock() + 2
	local seen, wrong
	repeat
		task.wait(0.1)
		seen = snapshot(player)
		wrong = {}
		for key, value in wanted do
			local actual = seen[key]
			local ok = actual == value
			if type(value) == "string" and string.sub(value, 1, 1) == "^" then
				ok = string.match(actual, value) ~= nil
			end
			if not ok then
				table.insert(wrong, `{key} is "{actual}", wanted "{value}"`)
			end
		end
	until #wrong == 0 or os.clock() > deadline
	local details = {}
	for key in wanted do
		table.insert(details, `{key} "{seen[key]}"`)
	end
	table.sort(details)
	check(name, #wrong == 0, table.concat(if #wrong == 0 then details else wrong, ", "))
end

local function become(player: Player, role: string, status: string)
	PlayerState.setRole(player, role)
	PlayerState.setStatus(player, status)
end

-- The way a real catch goes, so that it is counted.
local function catch(player: Player)
	become(player, "Student", "Grabbed")
	RoundService.catchStudent(RoundState.getId(), player)
end

-- Each kind of player in the current state. statusText is what the Status row must show.
local function roles(player: Player, state: string, statusText: string, result: string, counts: string)
	local inRound = state == "Playing" or state == "Results"
	local none = if inRound then "No role this round" else "No role yet"
	-- With nobody else in the round, a caught Student ends Playing, so that one comes last.
	local cases = {
		{ "Chaser", "Chaser", "Alive", "Chaser" },
		{ "None", "None", "Lobby", none },
		{ "Student", "Student", "Alive", "Student" },
		{ "caught Student", "Student", "Spectating", "Student (caught)" },
	}
	for _, case in cases do
		if state == "Playing" and case[1] == "caught Student" then
			continue
		end
		become(player, case[2], case[3])
		expect(`AC1 {state} {case[1]}`, player, {
			status = statusText,
			role = case[4],
			students = if state == "Playing" and case[2] == "Chaser" then "Students left: 0" else "",
			result = result,
			counts = counts,
		})
	end
end

local function layoutCheck(name: string, player: Player)
	task.wait(0.2)
	local seen = snapshot(player, "layout")
	check(`AC3 {name} at {seen.screen}`, seen.problems == "", `{seen.problems} [{seen.sizes}]`)
end

-- Starts a round and leaves it at the start of Playing, running at real speed.
local function startPlaying(minimum: number)
	setMinPlayers(HELD)
	waitState("Waiting")
	setSpeed(60)
	setMinPlayers(minimum)
	waitState("Preparing")
	-- Takes effect when Playing begins.
	setSpeed(1)
	setMinPlayers(HELD)
	waitState("Playing")
end

local function waiting(player: Player)
	setMinPlayers(HELD)
	expect("AC1 Waiting status", player, { status = `Waiting for {HELD - 1} more players` })
	roles(player, "Waiting", `Waiting for {HELD - 1} more players`, "", "")
	layoutCheck("Waiting", player)
	setMinPlayers(2)
	expect("one more player", player, { status = "Waiting for 1 more player" })
	become(player, "None", "Lobby")
end

local function firstRound(player: Player)
	setMinPlayers(1)
	waitState("Intermission")
	roles(player, "Intermission", "^Next round in %d+:%d%d$", "", "")
	become(player, "None", "Lobby")
	waitState("Preparing", 30)
	roles(player, "Preparing", "^Get ready %d+:%d%d$", "", "")
	become(player, "None", "Lobby")
	waitState("Playing")
	setMinPlayers(HELD)
	-- Before anyone has been a Student, so the round can't end while these run.
	become(player, "Chaser", "Alive")
	layoutCheck("Playing Chaser", player)
	local past = snapshot(player, "pastEndTime")
	check("edge past EndTime", past == "0:00", `shows "{past}"`)

	roles(player, "Playing", CLOCK, "", "")
	catch(player)
	waitState("Results", 2)
	roles(player, "Results", "Round over", "Chaser wins: every Student was caught", ONE_CAUGHT)
	layoutCheck("Results AllCaught", player)
	become(player, "None", "Lobby")
end

local function otherEndings(player: Player)
	setMinPlayers(HELD)
	waitState("Waiting")
	setSpeed(60)
	setMinPlayers(1)
	waitState("Preparing")
	become(player, "Student", "Alive")
	setMinPlayers(HELD)
	waitState("Playing")
	setSpeed(1) -- for Results, which begins when the 3 s of Playing end
	waitState("Results")
	expect("AC1 TimeUp", player, { result = "Chaser wins: time ran out", counts = NONE_CAUGHT, role = "Student" })

	local cases = { { "Cancelled", "No winner: too few players to go on" }, { "Unheard", "The round ended" } }
	for _, case in cases do
		startPlaying(1)
		RoundService.endRound(RoundState.getId(), case[1])
		expect(
			`AC1 {case[1]}`,
			player,
			{ status = "Round over", result = case[2], counts = NONE_CAUGHT, students = "" }
		)
		layoutCheck(`Results {case[1]}`, player)
	end
	become(player, "None", "Lobby")
end

-- Every result line, each with the widest counts line. A round here has no tasks and one Student, so
-- the string is written in place of the server's own, with Results held open.
local function widestLines(player: Player)
	startPlaying(1)
	local id = RoundState.getId()
	RoundService.endRound(id, "Unheard")
	local round = ReplicatedStorage:WaitForChild("RoundState")
	round:SetAttribute("EndTime", Workspace:GetServerTimeNow() + 600)
	local cases = {
		{ "TasksDone", "Students win: every task is done" },
		{ "AllCaught", "Chaser wins: every Student was caught" },
		{ "TimeUp", "Chaser wins: time ran out" },
		{ "Cancelled", "No winner: too few players to go on" },
		{ "Other", "The round ended" },
	}
	for _, case in cases do
		local text = RoundResult.encode({
			roundId = id,
			reason = case[1],
			winner = "",
			tasksDone = 10,
			tasksTotal = 10,
			caught = 5,
		})
		round:SetAttribute("Result", text)
		expect(`widest {case[1]}`, player, { result = case[2], counts = WIDEST_COUNTS })
		layoutCheck(`widest {case[1]}`, player)
	end
	round:SetAttribute("EndTime", Workspace:GetServerTimeNow())
end

local function respawns(player: Player)
	for number = 1, 3 do
		local old = player.Character
		player:LoadCharacterAsync()
		waitFor("a new character", 20, function()
			return player.Character ~= nil and player.Character ~= old
		end)
		task.wait(0.5)
		local reason = if number % 2 == 1 then "Chaser" else "Student"
		become(player, reason, "Alive")
		expect(`AC4 respawn {number}`, player, {
			copies = "HUD 1, HUDCentre 1, Coins 1",
			role = reason,
			coins = "^Coins: %d+$",
		})
	end
	become(player, "None", "Lobby")
end

local function barChecks(player: Player)
	local function grab()
		player:SetAttribute("GrabReadyAt", Workspace:GetServerTimeNow() + 1)
	end
	become(player, "Chaser", "Alive")
	grab()
	task.wait(0.3)
	local first = snapshot(player)
	task.wait(0.3)
	local second = snapshot(player)
	check(
		"grab bar drains",
		first.bar and second.bar and first.fill < 1 and second.fill < first.fill and second.fill > 0,
		string.format("%.2f full, then %.2f", first.fill, second.fill)
	)
	check(
		"grab bar is bottom left",
		first.barAcross < 0.3 and first.barDown > 0.85,
		string.format("%.2f across, %.2f down", first.barAcross, first.barDown)
	)
	expect("grab bar hides after the cooldown", player, { bar = false })
	become(player, "Student", "Alive")
	grab()
	task.wait(0.3)
	check("no grab bar for a Student", not snapshot(player).bar, "hidden")
	become(player, "Chaser", "Alive")
	player:SetAttribute("GrabReadyAt", "soon")
	task.wait(0.3)
	check("no grab bar without a number", not snapshot(player).bar, "hidden")
	player:SetAttribute("GrabReadyAt", nil)
end

local function twoClients(player: Player)
	startPlaying(1)
	become(player, "Student", "Alive")
	local joiner: Player? = nil
	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	if ok then
		local deadline = os.clock() + 60
		while not joiner and os.clock() < deadline do
			task.wait(0.2)
			for _, other in Players:GetPlayers() do
				if other ~= player and ready[other] then
					joiner = other
				end
			end
		end
	end
	if not joiner then
		local why = if ok then "no second client within 60 s" else `could not add a player ({err})`
		skip("AC1 late joiner", why)
		skip("AC1 Students left: 1", why)
		skip("AC2", why)
	else
		local other = joiner :: Player
		expect("AC1 late joiner", other, {
			status = CLOCK,
			role = "No role this round",
			students = "",
			result = "",
			counts = "",
		})

		local measured: { [Player]: { [string]: number } } = {}
		clocks = measured
		task.wait(24)
		clocks = nil
		local a, b = measured[player] or {}, measured[other] or {}
		-- The joiner's first text may be part of a second, so the earliest one is dropped.
		local earliest, earliestMs = nil, math.huge
		for text, ms in b do
			if ms < earliestMs then
				earliest, earliestMs = text, ms
			end
		end
		if earliest then
			b[earliest] = nil
		end
		local count, worst = 0, 0
		for text, ms in a do
			if b[text] then
				count += 1
				worst = math.max(worst, math.abs(ms - b[text]))
			end
		end
		check("AC2", count >= 20 and worst < 500, `{count} clock changes, largest gap {worst} ms`)

		become(other, "Student", "Alive")
		become(player, "Chaser", "Alive")
		expect("AC1 Students left: 1", player, { role = "Chaser", students = "Students left: 1" })
		expect("AC1 other Student", other, { role = "Student", students = "" })
		become(other, "Student", "Grabbed")
		expect("AC1 Grabbed Student", other, { role = "Student" })
		catch(other)
		waitState("Results", 2)
		local caughtText = "Chaser wins: every Student was caught"
		expect("AC1 caught joiner", other, { role = "Student (caught)", result = caughtText, counts = ONE_CAUGHT })
		expect("AC1 same result", player, { role = "Chaser", result = caughtText, counts = ONE_CAUGHT })
	end
	RoundService.endRound(RoundState.getId(), "Done")
end

local function screenChecks(player: Player)
	local seen = snapshot(player, "layout")
	for _, size in { { 1280, 720 }, { 1920, 1080 }, { 667, 375 } } do
		if math.abs(seen.width - size[1]) > 40 or math.abs(seen.height - size[2]) > 60 then
			skip(`AC3 {size[1]}x{size[2]}`, `this session's screen is {seen.screen}`)
		end
	end
	local dot = snapshot(player, "dot")
	check(
		"dot at screen centre",
		dot.visible and dot.off <= 1 and dot.size >= 4 and dot.size <= 8,
		string.format("%.2f px off centre, %d px wide", dot.off, dot.size)
	)
	local long = snapshot(player, "longName")
	check(
		"edge long name is cut",
		long.text <= long.box + 1,
		`text {long.text} px in a box of {long.box} px, fits {long.fits}`
	)
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	waitFor("a client", 120, function()
		local player = Players:GetPlayers()[1]
		return player ~= nil and ready[player] and player.Character ~= nil
	end)
	task.wait(1)
	local player = Players:GetPlayers()[1]

	-- Stays open and full for every layout check.
	snapshot(player, "fillChat")
	screenChecks(player)
	waiting(player)
	firstRound(player)
	otherEndings(player)
	widestLines(player)
	barChecks(player)
	respawns(player)
	twoClients(player)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if StudioTestService:GetTestArgs() == "HudTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
