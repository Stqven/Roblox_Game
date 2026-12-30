-- Test only, built by winner.project.json and never published. Ends rounds every way through the real
-- services, checks the stored result and what each client shows, and prints PASS, FAIL or SKIPPED
-- lines. Run it as a multiplayer test with 3 clients. The last checks kick players and add new ones.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, { name = "WinnerTest", players = 3 })
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local RoundResult = require(ReplicatedStorage.Shared.RoundResult)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any
local Dummy = require(script.Parent:WaitForChild("DummyTask") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local NEAR = 3 -- studs from a task

-- What the HUD must show, written apart from HudText, so a mistake there shows up.
local TASKS_DONE = "Students win: every task is done"
local ALL_CAUGHT = "Chaser wins: every Student was caught"
local TIME_UP = "Chaser wins: time ran out"
local CANCELLED = "No winner: too few players to go on"

local args = StudioTestService:GetTestArgs()
local wanted = if type(args) == "table" then args.players else 3

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local errors: { string } = {}

local function say(text: string)
	local line = `[WinnerTest] {text}`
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
setSpeed(60)

local ask = Instance.new("RemoteFunction")
ask.Name = "WinnerTestAsk"
ask.Parent = ReplicatedStorage
local report = Instance.new("RemoteEvent")
report.Name = "WinnerTestReport"
report.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
-- Every result each client has shown, by round id. Kept after they leave.
local shown: { [string]: { [number]: { [string]: boolean } } } = {}
report.OnServerEvent:Connect(function(player, kind: any, id: any, text: any)
	if kind == "ready" then
		ready[player] = true
	elseif kind == "shown" and type(id) == "number" and type(text) == "string" then
		local mine = shown[player.Name] or {}
		shown[player.Name] = mine
		mine[id] = mine[id] or {}
		mine[id][text] = true
	end
end)

local chaser: Player, one: Player, two: Player

-- Every round that was opened, and every result that was published for it.
local opened: { number } = {}
local published: { [number]: { [string]: boolean } } = {}
-- What each round should show, as "result | counts".
local expected: { [number]: string } = {}
-- Rounds the test ended itself, only to move on.
local unchecked: { [number]: boolean } = {}

local function watchRounds(round: Instance)
	round:GetAttributeChangedSignal("RoundId"):Connect(function()
		local id = RoundState.getId()
		if id > 0 and not table.find(opened, id) then
			table.insert(opened, id)
		end
	end)
	round:GetAttributeChangedSignal("Result"):Connect(function()
		local text = round:GetAttribute("Result")
		if type(text) ~= "string" or text == "" then
			return
		end
		local result = RoundResult.decode(text)
		if not result then
			check("result can be read", false, `"{text}"`)
			return
		end
		local id = result.roundId
		published[id] = published[id] or {}
		published[id][text] = true
	end)
end

local function roundFolder(): Instance
	return ReplicatedStorage:WaitForChild("RoundState")
end

local function within(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return true
end

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	if not within(seconds, condition) then
		error(`Timed out waiting for {what}, state {RoundState.getState()}`)
	end
end

local function waitState(state: string)
	waitFor(state, 40, function()
		return RoundState.getState() == state
	end)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function connected(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
			table.insert(list, player)
		end
	end
	return list
end

-- Several test windows on one computer can lag by many seconds. Each must answer and draw 5 frames
-- within a second, three times running.
local function keepUp(player: Player)
	local quick, asks, fastest = 0, 0, math.huge
	local deadline = os.clock() + 180
	while quick < 3 do
		local asked = os.clock()
		ask:InvokeClient(player, "frames")
		local took = os.clock() - asked
		quick = if took < 1 then quick + 1 else 0
		asks, fastest = asks + 1, math.min(fastest, took)
		if quick < 3 and os.clock() > deadline then
			error(`{player.Name} did not keep up: {asks} asks, fastest {string.format("%.2f", fastest)} s`)
		end
		RunService.Heartbeat:Wait()
	end
end

-- Stands a character beside a part, held still, and lets it replicate.
local function standAt(player: Player, part: BasePart)
	local root = rootOf(player) :: BasePart
	root.Anchored = true
	(player.Character :: Model):PivotTo(CFrame.new(part.Position + Vector3.new(NEAR, 0, 0)))
	task.wait(0.15)
end

-- Sets the roles and starts a round, left in Playing at normal speed. Anyone else has no role.
local function begin(chaserRole: string, oneRole: string, twoRole: string): (number, { any })
	waitState("Waiting")
	for _, player in Players:GetPlayers() do
		PlayerState.setRole(player, "None")
	end
	PlayerState.setRole(chaser, chaserRole)
	PlayerState.setRole(one, oneRole)
	PlayerState.setRole(two, twoRole)
	table.clear(Dummy.made)
	setSpeed(60)
	setMinPlayers(1)
	waitState("Preparing")
	-- Takes effect when Playing begins.
	setSpeed(1)
	setMinPlayers(HELD)
	waitState("Playing")
	local id = RoundState.getId()
	waitFor("every round character", 30, function()
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if
				PlayerState.getStatus(player) ~= "Spectating"
				and not (character and rootOf(player) and character:GetAttribute("SpawnRound") == id)
			then
				return false
			end
		end
		return true
	end)
	task.wait(0.5)
	return id, table.clone(Dummy.made)
end

local function finish()
	if RoundState.getState() == "Playing" then
		unchecked[RoundState.getId()] = true
		RoundService.endRound(RoundState.getId(), "Test")
	end
	setSpeed(60)
	roundFolder():SetAttribute("EndTime", 0)
	waitState("Waiting")
end

local function trigger(player: Player, made: any): boolean
	return TaskService.tryInteract(player, made.task.id, made.part)
end

local function work(player: Player, made: any): boolean
	standAt(player, made.part)
	return trigger(player, made)
end

-- A Student is grabbed and the catch counts, the way a throw ends.
local function catch(player: Player): boolean
	PlayerState.setStatus(player, "Grabbed")
	return RoundService.catchStudent(RoundState.getId(), player)
end

local function reset(player: Player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Health = 0
	waitFor(`{player.Name} to be out`, 10, function()
		return PlayerState.getStatus(player) == "Spectating"
	end)
end

local function leave(player: Player)
	player:Kick("test")
	waitFor(`{player.Name} to leave`, 20, function()
		return player.Parent == nil
	end)
	task.wait(0.2)
end

local function stillPlaying(name: string)
	task.wait(0.3)
	check(`{name}: still Playing`, RoundState.getState() == "Playing", `state {RoundState.getState()}`)
end

local function timeUp()
	roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow())
end

-- Checks the stored result, and what every client shows. Holds Results until finish.
local function expect(
	name: string,
	id: number,
	reason: string,
	winner: string,
	text: string,
	done: number,
	total: number,
	caught: number
)
	local ended = within(5, function()
		return RoundState.getState() == "Results"
	end)
	if ended then
		roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow() + 600)
	end
	local result = RoundState.getResult(id)
	check(
		`{name}: result`,
		ended
			and result ~= nil
			and result.roundId == id
			and result.reason == reason
			and result.winner == winner
			and result.tasksDone == done
			and result.tasksTotal == total
			and result.caught == caught,
		if result
			then `{result.reason}, winner "{result.winner}", tasks {result.tasksDone}/{result.tasksTotal}, caught {result.caught}`
			else `none, state {RoundState.getState()}`
	)
	local counts = `Tasks: {done} / {total}    Students caught: {caught}`
	expected[id] = `{text} | {counts}`
	for _, player in connected() do
		local seen: any
		within(5, function()
			seen = ask:InvokeClient(player, "screen")
			return seen.result == text and seen.counts == counts
		end)
		check(
			`{name}: {player.Name} shows`,
			seen.result == text and seen.counts == counts and seen.fits,
			`"{seen.result}", "{seen.counts}", fits {seen.fits}`
		)
	end
end

-- AC2: nothing that asks again changes the result.
local function onlyOnce(name: string, id: number)
	local before = roundFolder():GetAttribute("Result")
	local stored = RoundState.getResult(id)
	local ended = RoundService.endRound(id, "TimeUp")
	RoundService.checkRound(id)
	local closed = RoundState.closeRound({
		roundId = id,
		reason = "Again",
		winner = "Students",
		tasksDone = 9,
		tasksTotal = 9,
		caught = 9,
	})
	check(
		`AC2 {name}: asked again`,
		not ended
			and not closed
			and RoundState.getResult(id) == stored
			and roundFolder():GetAttribute("Result") == before,
		`endRound {ended}, closeRound {closed}, result {roundFolder():GetAttribute("Result")}`
	)
end

local function everyReason()
	local id, tasks = begin("Chaser", "Student", "Student")
	work(one, tasks[1])
	work(one, tasks[2])
	work(two, tasks[3])
	stillPlaying("AC1 TasksDone, one task left")
	work(two, tasks[4])
	expect("AC1 TasksDone", id, "TasksDone", "Students", TASKS_DONE, 4, 4, 0)
	onlyOnce("TasksDone", id)
	finish()

	id, tasks = begin("Chaser", "Student", "Student")
	work(one, tasks[1])
	local first = catch(one)
	stillPlaying("AC1 AllCaught, one Student left")
	local second = catch(two)
	check("AC1 AllCaught: both catches count", first and second, `{first}, {second}`)
	expect("AC1 AllCaught", id, "AllCaught", "Chaser", ALL_CAUGHT, 1, 4, 2)
	onlyOnce("AllCaught", id)
	finish()

	id, tasks = begin("Chaser", "Student", "Student")
	work(one, tasks[1])
	roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow() + 1)
	expect("AC1 TimeUp", id, "TimeUp", "Chaser", TIME_UP, 1, 4, 0)
	onlyOnce("TimeUp", id)
	finish()

	id = begin("Chaser", "Student", "Student")
	reset(chaser)
	expect("AC1 Cancelled, Chaser reset", id, "Cancelled", "", CANCELLED, 0, 4, 0)
	onlyOnce("Cancelled", id)
	finish()
end

-- AC4: a task finished once there is a result.
local function afterResult()
	Dummy.hold = GameConfig.Tasks.PickupHold
	local id, tasks = begin("Chaser", "Student", "Student")
	standAt(one, tasks[1].part)
	local control = TaskService.tryHold(one, tasks[1].task.id, tasks[1].part) == true
	task.wait(Dummy.hold)
	catch(two)
	PlayerState.setStatus(one, "Grabbed")
	RoundService.catchStudent(id, one)
	expect("AC4 setup", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 2)
	local before = roundFolder():GetAttribute("Result")
	-- As able as before the result, so that only the result refuses.
	PlayerState.setStatus(one, "Alive")
	local calls = Dummy.calls.interact
	local triggered = trigger(one, tasks[1])
	local held = TaskService.tryHold(one, tasks[1].task.id, tasks[1].part)
	task.wait(0.5)
	check(
		"AC4 task in Results",
		control
			and not triggered
			and not held
			and Dummy.calls.interact == calls
			and RoundState.getTasks() == 0
			and roundFolder():GetAttribute("Result") == before,
		`held before {control}, after: trigger {triggered}, hold {held}, done {RoundState.getTasks()}`
	)
	finish()
	Dummy.hold = 0
end

local function sameStep()
	local id, tasks = begin("Chaser", "Student", "Student")
	for index = 1, 3 do
		work(one, tasks[index])
	end
	standAt(one, tasks[4].part)
	PlayerState.setStatus(two, "Grabbed")
	local worked = trigger(one, tasks[4])
	local took = RoundService.catchStudent(id, two)
	check(
		"task then catch, same step",
		worked and not took and PlayerState.getStatus(two) == "Grabbed",
		`task {worked}, catch {took}, Student {PlayerState.getStatus(two)}`
	)
	expect("task then catch", id, "TasksDone", "Students", TASKS_DONE, 4, 4, 0)
	finish()

	id, tasks = begin("Chaser", "None", "Student")
	work(two, tasks[1])
	standAt(one, tasks[2].part)
	PlayerState.setStatus(two, "Grabbed")
	took = RoundService.catchStudent(id, two)
	-- A Student who could have done it, so that only the result refuses.
	PlayerState.setRole(one, "Student")
	worked = trigger(one, tasks[2])
	check("AC4 catch then task, same step", took and not worked, `catch {took}, task {worked}`)
	expect("catch then task", id, "AllCaught", "Chaser", ALL_CAUGHT, 1, 2, 1)
	finish()

	id, tasks = begin("Chaser", "Student", "Student")
	for index = 1, 3 do
		work(two, tasks[index])
	end
	standAt(two, tasks[4].part)
	took = catch(one)
	worked = trigger(two, tasks[4])
	check("a catch that leaves a Student, then the last task", took and worked, `catch {took}, task {worked}`)
	expect("last task after a catch", id, "TasksDone", "Students", TASKS_DONE, 4, 4, 1)
	finish()
end

local function endTime()
	local id, tasks = begin("Chaser", "Student", "Student")
	for index = 1, 3 do
		work(one, tasks[index])
	end
	standAt(one, tasks[4].part)
	roundFolder():SetAttribute("EndTime", Workspace:GetServerTimeNow() + 0.2)
	local worked = trigger(one, tasks[4])
	check("task just before EndTime", worked, `accepted {worked}`)
	expect("task just before EndTime", id, "TasksDone", "Students", TASKS_DONE, 4, 4, 0)
	finish()

	Dummy.hold = GameConfig.Tasks.PickupHold
	id, tasks = begin("Chaser", "Student", "Student")
	standAt(one, tasks[1].part)
	local control = TaskService.tryHold(one, tasks[1].task.id, tasks[1].part) == true
	task.wait(Dummy.hold)
	PlayerState.setStatus(two, "Grabbed")
	-- No frame passes until the checks are made, so the round has not ended yet.
	timeUp()
	worked = trigger(one, tasks[1])
	local held = TaskService.tryHold(one, tasks[1].task.id, tasks[1].part)
	local took = RoundService.catchStudent(id, two)
	local state = RoundState.getState()
	check(
		"AC4 after EndTime, before the round has ended",
		control and state == "Playing" and not worked and not held and not took,
		`state {state}, task {worked}, hold {held}, catch {took}`
	)
	expect("held at time up", id, "TimeUp", "Chaser", TIME_UP, 0, 4, 0)
	check("held at time up: not caught", PlayerState.getStatus(two) ~= "Spectating", PlayerState.getStatus(two))
	finish()
	Dummy.hold = 0
end

local function resets()
	local id = begin("Chaser", "Student", "Student")
	reset(one)
	stillPlaying("one Student reset")
	catch(two)
	expect("reset then catch", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 1)
	finish()

	id = begin("Chaser", "Student", "Student")
	catch(one)
	reset(two)
	expect("catch then reset", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 1)
	finish()

	id = begin("Chaser", "Student", "Student")
	reset(one)
	reset(two)
	expect("every Student reset", id, "Cancelled", "", CANCELLED, 0, 4, 0)
	finish()

	id = begin("Chaser", "Student", "Student")
	catch(one)
	reset(chaser)
	expect("Chaser reset after a catch", id, "Cancelled", "", CANCELLED, 0, 4, 1)
	finish()

	begin("Chaser", "Student", "Student")
	PlayerState.setRole(chaser, "None")
	stillPlaying("a change of role alone")
	finish()
end

local function missingSides()
	local cases = {
		{ "lone Chaser", "Chaser", "None", 0 },
		{ "all Students", "Student", "Student", 6 },
		{ "no roles", "None", "None", 0 },
	}
	for _, case in cases do
		local name, total = case[1] :: string, case[4] :: number
		local id = begin(case[2] :: string, case[3] :: string, case[3] :: string)
		stillPlaying(name)
		timeUp()
		expect(name, id, "TimeUp", "Chaser", TIME_UP, 0, total, 0)
		finish()
	end
end

-- Adds clients until three are in, and names them. False if Studio would not.
local function threeIn(): boolean
	while #connected() < 3 do
		local before = #connected()
		local ok, err = pcall(function()
			StudioTestService:AddPlayers(1)
		end)
		if not ok or not within(90, function()
			return #connected() > before
		end) then
			say(`could not add a player ({err})`)
			return false
		end
	end
	local all = connected()
	chaser, one, two = all[1], all[2], all[3]
	for _, player in all do
		keepUp(player)
	end
	return true
end

local function joinInResults()
	local id = begin("Chaser", "Student", "Student")
	catch(one)
	catch(two)
	expect("before a join", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 2)
	local before = roundFolder():GetAttribute("Result")
	local count = #connected()
	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	if ok and within(90, function()
		return #connected() > count
	end) then
		for _, player in connected() do
			keepUp(player)
		end
		expect("a join during Results", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 2)
		check(
			"AC2 a join during Results",
			roundFolder():GetAttribute("Result") == before,
			`result {roundFolder():GetAttribute("Result")}`
		)
	else
		skip("a join during Results", if ok then "no new client within 90 s" else `could not add a player ({err})`)
	end
	finish()
end

-- Last, as they kick players. Each case needs three, so new clients take the places of those gone.
-- Studio allows only so many, so the case that kicks two comes last.
local function leavers()
	local cases: { { any } } = {
		{
			"catch then leave",
			function(id: number)
				catch(one)
				leave(two)
				expect("catch then leave", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 1)
			end,
		},
		{
			"leave then catch",
			function(id: number)
				leave(one)
				stillPlaying("one Student left")
				catch(two)
				expect("leave then catch", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 1)
			end,
		},
		{
			"the caught Student leaves",
			function(id: number)
				catch(one)
				leave(one)
				stillPlaying("the caught Student left")
				catch(two)
				expect("the caught Student leaves", id, "AllCaught", "Chaser", ALL_CAUGHT, 0, 4, 2)
			end,
		},
		{
			"the Chaser leaves",
			function(id: number)
				catch(one)
				leave(chaser)
				expect("the Chaser leaves", id, "Cancelled", "", CANCELLED, 0, 4, 1)
			end,
		},
		{
			"every Student leaves",
			function(id: number)
				leave(one)
				leave(two)
				expect("every Student leaves", id, "Cancelled", "", CANCELLED, 0, 4, 0)
			end,
		},
	}
	for _, case in cases do
		if not threeIn() then
			skip(case[1], "needs three players")
			continue
		end
		local id = begin("Chaser", "Student", "Student")
		case[2](id)
		finish()
	end
end

-- AC2 over the whole run.
local function onePerRound()
	local wrong = {}
	for _, id in opened do
		local count = 0
		for _ in published[id] or {} do
			count += 1
		end
		if count ~= 1 or not RoundState.getResult(id) then
			table.insert(wrong, `round {id} published {count}`)
		end
	end
	for id in published do
		if not table.find(opened, id) then
			table.insert(wrong, `round {id} was never opened`)
		end
	end
	check(
		"AC2 one result for each round id",
		#opened > 0 and #wrong == 0,
		`{#opened} rounds {table.concat(wrong, ", ")}`
	)

	local seen, bad = 0, {}
	for name, rounds in shown do
		for id, texts in rounds do
			for text in texts do
				seen += 1
				if not unchecked[id] and text ~= expected[id] then
					table.insert(bad, `{name} round {id} "{text}"`)
				end
			end
		end
	end
	check("every result shown was right", seen > 0 and #bad == 0, `{seen} shown, wrong: {table.concat(bad, ", ")}`)
end

local function run()
	watchRounds(roundFolder())
	waitState("Waiting")
	waitFor(`{wanted} clients`, 180, function()
		return #connected() >= wanted
	end)
	if not threeIn() then
		error("Needs 3 clients")
	end
	say(`{#connected()} clients`)

	Dummy.hold = 0
	TaskService.registerType(Dummy.new("Dummy", "TaskSpot"))
	everyReason()
	afterResult()
	sameStep()
	endTime()
	resets()
	missingSides()
	joinInResults()
	leavers()
	onePerRound()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if type(args) == "table" and args.name == "WinnerTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
