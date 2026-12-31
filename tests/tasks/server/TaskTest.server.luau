-- Test only, built by tasks.project.json and never published. Drives rounds through the real
-- services with a dummy task type and prints PASS, FAIL or SKIPPED lines. Run it as a multiplayer
-- test with 3 clients, and again with 6:
--   StudioTestService:ExecuteMultiplayerTestAsync(3, { name = "TaskTest", players = 3 })
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any
local Dummy = require(script.Parent:WaitForChild("DummyTask") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local NEAR = 3 -- studs from a task
local RACES = 20
local PER = GameConfig.Tasks.PerStudent

local args = StudioTestService:GetTestArgs()
local wanted = if type(args) == "table" then args.players else 3

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local warnings: { string } = {}
local printed: { string } = {}

local function say(text: string)
	local line = `[TaskTest] {text}`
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
	if kind == Enum.MessageType.MessageWarning then
		table.insert(warnings, message)
	elseif kind == Enum.MessageType.MessageOutput then
		table.insert(printed, message)
	end
end)

local function has(list: { string }, part: string): boolean
	for _, message in list do
		if string.find(message, part, 1, true) then
			return true
		end
	end
	return false
end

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
ask.Name = "TaskTestAsk"
ask.Parent = ReplicatedStorage
local readyEvent = Instance.new("RemoteEvent")
readyEvent.Name = "TaskTestReady"
readyEvent.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
readyEvent.OnServerEvent:Connect(function(player)
	ready[player] = true
end)

local chaser: Player
local students: { Player } = {}

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			error(`Timed out waiting for {what}, state {RoundState.getState()}`)
		end
		RunService.Heartbeat:Wait()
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

local function placed(player: Player): boolean
	local character = player.Character
	return character ~= nil and rootOf(player) ~= nil and character:GetAttribute("SpawnRound") == RoundState.getId()
end

-- Stands a character this far from a part, held still, and lets it replicate.
local function standAt(player: Player, part: BasePart, distance: number)
	local root = rootOf(player) :: BasePart
	root.Anchored = true
	(player.Character :: Model):PivotTo(CFrame.new(part.Position + Vector3.new(distance, 0, 0)))
	task.wait(0.15)
end

local function everyone(role: string)
	PlayerState.setRole(chaser, "Chaser")
	for _, student in students do
		PlayerState.setRole(student, role)
	end
end

-- Starts a round held in Playing. Returns its tasks, in id order. before runs during Preparing.
local function begin(before: (() -> ())?): { any }
	waitState("Waiting")
	table.clear(Dummy.made)
	table.clear(printed)
	table.clear(warnings)
	setSpeed(60)
	setMinPlayers(1)
	if before then
		-- Preparing runs at its real length, so there is time to act in it.
		waitState("Intermission")
		setSpeed(1)
	end
	waitState("Preparing")
	-- Takes effect when Playing begins.
	setSpeed(1)
	setMinPlayers(HELD)
	if before then
		before()
	end
	waitState("Playing")
	waitFor("every round character", 30, function()
		for _, player in Players:GetPlayers() do
			if PlayerState.getStatus(player) ~= "Spectating" and not placed(player) then
				return false
			end
		end
		return true
	end)
	task.wait(0.5)
	return table.clone(Dummy.made)
end

local function finish()
	setSpeed(60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

local function done(): number
	local count = RoundState.getTasks()
	return count
end

local function total(): number
	local _, count = RoundState.getTasks()
	return count
end

local function hold(player: Player, made: any): boolean
	return TaskService.tryHold(player, made.task.id, made.part)
end

local function trigger(player: Player, made: any): boolean
	return TaskService.tryInteract(player, made.task.id, made.part)
end

-- The whole interaction from beside the task. True if the trigger was accepted.
local function work(player: Player, made: any): boolean
	standAt(player, made.part, NEAR)
	if hold(player, made) then
		task.wait(Dummy.hold)
	end
	return trigger(player, made)
end

-- Lets go of E and waits until the task is freed.
local function letGo(player: Player, made: any)
	TaskService.endHold(player, made.task.id, made.part)
	task.wait(GameConfig.Tasks.HoldTolerance + 0.1)
end

-- Whether a player can take a task, giving it up again straight away.
local function canTake(player: Player, made: any): boolean
	standAt(player, made.part, NEAR)
	local took = hold(player, made)
	if took then
		letGo(player, made)
	end
	return took
end

local dummyType = Dummy.new("Dummy", "TaskSpot")

local function noTypes()
	everyone("Student")
	begin()
	local label = ask:InvokeClient(students[1], "label")
	check(
		"no types",
		total() == 0 and not Workspace:FindFirstChild("Tasks") and not label.visible and not has(warnings, "Tasks:"),
		`total {total()}, label shown {label.visible}`
	)
	finish()
end

local function scarce()
	local spot = Instance.new("Part")
	spot.Name = "ScarceSpot"
	spot.Anchored = true
	spot.CanCollide = false
	spot.Transparency = 1
	spot.CFrame = CFrame.new(-41, 4, -11)
	CollectionService:AddTag(spot, "TaskTestScarce")
	spot.Parent = Workspace
	TaskService.registerType(Dummy.new("Scarce", "TaskTestScarce"))
	begin()
	check(
		"too few spots",
		total() == 1 and has(warnings, `Tasks: wanted {#students * PER}, made 1`),
		`total {total()}, warnings {table.concat(warnings, " | ")}`
	)
	finish()
	spot:Destroy()
end

-- AC2, AC3 and the direct part of AC5, with no hold, so that only the rule under test refuses.
local function rules()
	Dummy.hold = 0
	everyone("Student")
	local early: boolean? = nil
	local tooEarly = -1
	local tasks = begin(function()
		waitFor("tasks and a character", 30, function()
			return #Dummy.made > 0 and placed(students[1])
		end)
		standAt(students[1], Dummy.made[1].part, NEAR)
		early = trigger(students[1], Dummy.made[1])
		-- A Student can still become the Chaser here, so nobody may have the places yet.
		tooEarly = ask:InvokeClient(students[1], "places").count
	end)
	check("refused in Preparing", early == false, `accepted {early}`)
	check("no places in Preparing", tooEarly == 0, `{tooEarly} places`)
	check("tasks per Student", total() == #students * PER and #tasks == total(), `{total()} for {#students} Students`)
	local mine = ask:InvokeClient(students[1], "places")
	local theirs = ask:InvokeClient(chaser, "places")
	check("places", mine.count == total() and theirs.most == 0, `Student {mine.count}, Chaser ever {theirs.most}`)

	local one, two = students[1], students[2]
	local cases = {
		{ "Chaser", chaser, "Chaser", "Alive" },
		{ "spectating Student", one, "Student", "Spectating" },
		{ "grabbed Student", one, "Student", "Grabbed" },
		{ "player with no role", one, "None", "Alive" },
	}
	for _, case in cases do
		local name, player = case[1] :: string, case[2] :: Player
		PlayerState.setRole(player, case[3])
		PlayerState.setStatus(player, case[4])
		standAt(player, tasks[1].part, NEAR)
		local accepted = trigger(player, tasks[1])
		check(`AC2 {name}`, not accepted and done() == 0, `accepted {accepted}, done {done()}`)
		PlayerState.setRole(player, if player == chaser then "Chaser" else "Student")
		PlayerState.setStatus(player, "Alive")
	end
	local control = work(one, tasks[1])
	check("AC2 control, an Alive Student", control and done() == 1, `accepted {control}, done {done()}`)

	standAt(one, tasks[2].part, NEAR)
	standAt(two, tasks[2].part, -NEAR)
	local first, second = trigger(one, tasks[2]), trigger(two, tasks[2])
	check("AC3 same step", first and not second and done() == 2, `{first} then {second}, done {done()}`)

	standAt(one, tasks[3].part, 100)
	local far = trigger(one, tasks[3])
	standAt(one, tasks[3].part, 5)
	local close = trigger(one, tasks[3])
	check("AC5 direct", not far and close and done() == 3, `100 studs {far}, 5 studs {close}, done {done()}`)
	finish()
	Dummy.hold = GameConfig.Tasks.PickupHold
end

local function states()
	everyone("Student")
	local tasks = begin()
	local one, two = students[1], students[2]
	local made = tasks[1]

	standAt(one, made.part, NEAR)
	local noHold = trigger(one, made)
	hold(one, made)
	local tooSoon = trigger(one, made)
	check("hold is required", not noHold and not tooSoon, `no hold {noHold}, too soon {tooSoon}`)

	-- Still holding.
	PlayerState.setStatus(one, "Grabbed")
	task.wait(0.1)
	check("grabbed during a hold", canTake(two, made), "another Student can take it")
	PlayerState.setStatus(one, "Alive")

	standAt(one, made.part, NEAR)
	hold(one, made)
	standAt(one, made.part, 40)
	check("walks off during a hold", canTake(two, made), "another Student can take it")

	standAt(one, made.part, NEAR)
	hold(one, made)
	task.wait(Dummy.hold + 0.5)
	standAt(two, made.part, NEAR)
	local early = hold(two, made)
	task.wait(GameConfig.Tasks.HoldGrace)
	check("a hold that never ends", not early and canTake(two, made), `another Student at first {early}`)

	local second = tasks[2]
	standAt(one, made.part, NEAR)
	hold(one, made)
	standAt(one, second.part, NEAR)
	TaskService.tryHold(one, second.task.id, second.part)
	standAt(one, made.part, NEAR)
	check("one hold at a time", canTake(two, made), "the first task is free")
	letGo(one, second)

	-- A step that puts something in the worker's hands.
	dummyType.carried = true
	Dummy.result = "Progress"
	work(one, made)
	Dummy.result = "Mistake"
	work(one, made)
	hold(one, made)
	letGo(one, made)
	standAt(one, made.part, 150)
	task.wait(GameConfig.Tasks.HoldGrace + 1)
	standAt(two, made.part, NEAR)
	local stolen = hold(two, made)
	standAt(one, second.part, NEAR)
	local both = hold(one, second)
	check(
		"carried: kept after a mistake, an early release and a walk",
		not stolen and made.task.data.steps == 1,
		`taken by another {stolen}, steps {made.task.data.steps}`
	)
	check("carried: no second task", not both, `accepted {both}`)
	Dummy.result = "Complete"
	local delivered = work(one, made)
	check("carried: finished by its carrier", delivered and done() == 1, `accepted {delivered}, done {done()}`)
	check("free to work again", canTake(one, second), "the same Student can take another")

	-- The rest uses a task that is not finished.
	made = tasks[3]
	Dummy.result = "Progress"
	local setups, cleanups = Dummy.calls.setup, Dummy.calls.cleanup
	local progressed = work(one, made)
	standAt(two, made.part, NEAR)
	local taken = hold(two, made)
	PlayerState.setStatus(one, "Grabbed")
	task.wait(0.1)
	check(
		"grabbed during Progress",
		progressed and not taken and Dummy.calls.setup == setups + 1 and Dummy.calls.cleanup == cleanups + 1,
		`others refused {not taken}, built again {Dummy.calls.setup - setups} times`
	)
	check("free again after Progress", canTake(two, made), "another Student can take it")
	PlayerState.setStatus(one, "Alive")
	dummyType.carried = false

	Dummy.result = "Progress"
	setups, cleanups = Dummy.calls.setup, Dummy.calls.cleanup
	work(one, made)
	hold(one, made)
	task.wait(0.1)
	letGo(one, made)
	standAt(two, made.part, NEAR)
	local carried = hold(two, made)
	check(
		"progress kept after an early release",
		carried and made.task.data.steps == 1 and Dummy.calls.setup == setups and Dummy.calls.cleanup == cleanups,
		`another Student carries on {carried}, steps {made.task.data.steps}`
	)
	PlayerState.setStatus(two, "Grabbed")
	task.wait(0.1)
	PlayerState.setStatus(two, "Alive")
	check(
		"progress reset after a grab",
		made.task.data.steps == nil and Dummy.calls.setup == setups + 1 and Dummy.calls.cleanup == cleanups + 1,
		`steps {made.task.data.steps}, built again {Dummy.calls.setup - setups} times`
	)
	work(one, made)
	hold(one, made)
	standAt(one, made.part, 40)
	check(
		"progress kept after walking off",
		canTake(two, made) and made.task.data.steps == 1,
		`steps {made.task.data.steps}`
	)
	-- Back to a new task for the checks below.
	standAt(one, made.part, NEAR)
	hold(one, made)
	PlayerState.setStatus(one, "Grabbed")
	task.wait(0.1)
	PlayerState.setStatus(one, "Alive")

	Dummy.result = "Mistake"
	local mistakes = Dummy.calls.mistake
	work(one, made)
	check(
		"mistake",
		Dummy.calls.mistake == mistakes + 1 and done() == 1 and canTake(two, made),
		`mistake hook {Dummy.calls.mistake - mistakes}, done {done()}`
	)

	Dummy.result = "Error"
	local accepted = work(one, made)
	check("failed interact", not accepted and done() == 1 and canTake(two, made), `accepted {accepted}`)
	Dummy.result = "Complete"

	PlayerState.setStatus(two, "Spectating")
	task.wait(0.2)
	if #students == 2 then
		check(
			"one Student left line",
			has(printed, `Tasks: one Student left with {total() - 1} to do`),
			table.concat(printed, " | ")
		)
	else
		skip("one Student left line", "run with 3 clients")
	end
	check("total after a catch", total() == #students * PER, `total {total()}`)
	PlayerState.setStatus(two, "Alive")

	local other = tasks[2]
	standAt(one, other.part, NEAR)
	hold(one, other)
	task.wait(0.2)
	TaskService.endHold(one, other.task.id, other.part)
	task.wait(0.15)
	local short = trigger(one, other)
	task.wait(0.2)
	hold(one, other)
	task.wait(Dummy.hold)
	TaskService.endHold(one, other.task.id, other.part)
	task.wait(GameConfig.Tasks.HoldTolerance + 0.1)
	local stale = trigger(one, other)
	hold(one, other)
	task.wait(Dummy.hold)
	TaskService.endHold(one, other.task.id, other.part)
	task.wait(0.1)
	local ordered = trigger(one, other)
	check("hold end before trigger", ordered and done() == 2, `accepted {ordered}, done {done()}`)
	check("hold end adds no time", not short and not stale, `short hold {short}, late trigger {stale}`)

	setSpeed(1)
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(0.2)
	standAt(one, made.part, NEAR)
	local late = hold(one, made) or trigger(one, made)
	check("refused in Results", not late and done() == 2, `accepted {late}`)
	setSpeed(60)
	waitState("Waiting")
end

-- AC1 and AC5 through real clients and the engine's prompts.
local function clients()
	everyone("Student")
	Dummy.secondPrompt = true
	local tasks = begin()
	Dummy.secondPrompt = false
	local one = students[1]

	local arrived = 0
	for _, made in tasks do
		local prompt = made.part:FindFirstChild("ProximityPrompt") :: ProximityPrompt
		prompt.Triggered:Connect(function()
			arrived += 1
		end)
	end

	standAt(one, tasks[1].part, NEAR)
	local count = ask:InvokeClient(one, "shown", tasks[1].part)
	check("two prompts 2 studs apart", count == 1, `{count} shown`)
	local mine, theirs = ask:InvokeClient(one, "enabled"), ask:InvokeClient(chaser, "enabled")
	check("prompts off for the Chaser", not theirs.prompts, `on {theirs.prompts}`)
	check("prompts on for a Student", mine.canAct and mine.prompts, `on {mine.prompts}, can act {mine.canAct}`)

	local pressed = ask:InvokeClient(one, "press", tasks[1].part)
	task.wait(1)
	check("AC1 client press", done() == 1, `prompt shown {pressed.shown}, triggers {arrived}, done {done()}`)
	for _, player in Players:GetPlayers() do
		local expected = `Tasks: 1 / {total()}`
		local label = ask:InvokeClient(player, "label")
		local deadline = os.clock() + 3
		while label.text ~= expected and os.clock() < deadline do
			task.wait(0.1)
			label = ask:InvokeClient(player, "label")
		end
		check(`AC1 {player.Name}`, label.visible and label.text == expected, `"{label.text}", shown {label.visible}`)
	end
	ask:InvokeClient(one, "press", tasks[1].part)
	task.wait(1)
	check("AC1 pressed again", done() == 1, `done {done()}`)

	local before = arrived
	standAt(one, tasks[2].part, 100)
	local far = ask:InvokeClient(one, "press", tasks[2].part, true)
	task.wait(1)
	check(
		"AC5 client from 100 studs",
		far.pressed and done() == 1,
		`prompt shown {far.shown}, pressed {far.pressed}, reached the server {arrived > before}, done {done()}`
	)
	standAt(one, tasks[2].part, 5)
	ask:InvokeClient(one, "press", tasks[2].part)
	task.wait(1)
	check("AC5 control from 5 studs", done() == 2, `done {done()}`)

	local ever = ask:InvokeClient(chaser, "places")
	check("Chaser gets no places", ever.most == 0, `most entries {ever.most}`)
	finish()
end

-- Runs something for the first two Students at once, and waits for both.
local function both(what: string, part: BasePart): { any }
	local answers, finished = {}, 0
	for index = 1, 2 do
		task.spawn(function()
			answers[index] = ask:InvokeClient(students[index], what, part)
			finished += 1
		end)
	end
	waitFor(`both to {what}`, 40, function()
		return finished == 2
	end)
	return answers
end

local function race()
	Dummy.hold = 0
	everyone("Student")
	local raced, wrong, close, void = 0, 0, 0, 0
	while raced < RACES and void < RACES do
		local tasks = begin()
		for _, made in tasks do
			local arrived = 0
			local prompt = made.part:FindFirstChild("ProximityPrompt") :: ProximityPrompt
			prompt.Triggered:Connect(function()
				arrived += 1
			end)
			standAt(students[1], made.part, NEAR)
			standAt(students[2], made.part, -NEAR)
			local before = done()
			both("aim", made.part)
			local answers = both("press", made.part)
			task.wait(0.5)
			if answers[1].pressed or answers[2].pressed then
				raced += 1
				close += if arrived == 2 then 1 else 0
				wrong += if done() == before + 1 then 0 else 1
			else
				-- Neither window showed the prompt in time, so nobody pressed.
				void += 1
				wrong += if done() == before then 0 else 1
			end
		end
		finish()
	end
	check(
		"AC3 two clients",
		wrong == 0 and raced >= RACES and close > 0,
		`{raced} races, {wrong} wrong counts, both triggers arrived in {close}, nobody pressed in {void} more`
	)
	Dummy.hold = GameConfig.Tasks.PickupHold
end

local function cleanups()
	everyone("Student")
	for _, way in { "fine", "error", "yield" } do
		Dummy.cleanupWay = way
		table.clear(Dummy.instances)
		begin()
		local made = #Dummy.instances
		finish()
		local left = 0
		for _, instance in Dummy.instances do
			if instance:IsDescendantOf(game) then
				left += 1
			end
		end
		for _, instance in Workspace:GetDescendants() do
			if instance:IsA("ProximityPrompt") then
				left += 1
			end
		end
		-- The empty list is sent as the cleanup runs, and a slow window can show it a moment later.
		local mine = ask:InvokeClient(students[1], "places")
		local deadline = os.clock() + 3
		while mine.count > 0 and os.clock() < deadline do
			task.wait(0.1)
			mine = ask:InvokeClient(students[1], "places")
		end
		check(
			`AC4 cleanup {way}`,
			made > 0 and left == 0 and mine.count == 0 and not Workspace:FindFirstChild("Tasks"),
			`{made} made, {left} left, client places {mine.count}`
		)
	end
	Dummy.cleanupWay = "fine"
end

local function manyStudents()
	if #students < 5 then
		skip("5 Students", "run with 6 clients")
		return
	end
	everyone("Student")
	begin()
	local five = total()
	PlayerState.setStatus(students[1], "Spectating")
	task.wait(0.2)
	check("5 Students", five == 5 * PER and total() == five, `{five}, then {total()} after a catch`)
	finish()
	everyone("None")
	PlayerState.setRole(students[1], "Student")
	PlayerState.setRole(students[2], "Student")
	begin()
	check("2 Students", total() == 2 * PER, `total {total()}`)
	finish()
end

-- The pause after a cancelled slide, set here as the movement step would. The step clears it for an
-- anchored body, so the body is left free, and the task is reached without falling in the time.
local function standingUp()
	everyone("Student")
	local tasks = begin()
	local one = students[1]
	local made = tasks[1]
	local character = one.Character :: Model
	local root = rootOf(one) :: BasePart

	-- Beside the task, and free to move.
	local function beside(part: BasePart)
		standAt(one, part, NEAR)
		root.Anchored = false
		task.wait(0.3)
	end
	-- For as long as the pause lasts, or longer if held on by a test.
	local function pause(long: number?)
		character:SetAttribute("StandUpStartedAt", time() + (long or 0))
		character:SetAttribute("StandingUp", true)
	end
	local function stop()
		character:SetAttribute("StandingUp", false)
	end

	beside(made.part)
	pause(10)
	local held = hold(one, made)
	-- With no hold, so that only the pause can refuse the trigger.
	local prompt = made.part:FindFirstChild("ProximityPrompt") :: ProximityPrompt
	prompt.HoldDuration = 0
	local triggered = trigger(one, made)
	prompt.HoldDuration = Dummy.hold
	check(
		"KAN-31 refused in the pause",
		not held and not triggered and done() == 0,
		`hold {held}, trigger {triggered}, done {done()}`
	)
	stop()

	beside(made.part)
	local under = hold(one, made)
	pause(10)
	task.wait(0.1)
	stop()
	task.wait(Dummy.hold)
	local late = trigger(one, made)
	check(
		"KAN-31 a hold under way is dropped",
		under and not late and done() == 0,
		`held {under}, then accepted {late}, done {done()}`
	)

	-- As the step runs it, it ends by itself.
	beside(made.part)
	pause()
	task.wait(GameConfig.Slide.StandUpTime + 0.2)
	local over = character:GetAttribute("StandingUp") == false
	local took = hold(one, made)
	task.wait(Dummy.hold)
	local after = trigger(one, made)
	check("KAN-31 accepted after the pause", over and took and after, `over {over}, hold {took}, trigger {after}`)

	beside(tasks[2].part)
	pause(10)
	task.wait(0.3)
	local off = ask:InvokeClient(one, "enabled")
	stop()
	task.wait(0.3)
	local on = ask:InvokeClient(one, "enabled")
	check(
		"KAN-31 the client's prompts are off in the pause",
		not off.prompts and on.prompts,
		`in it {off.prompts}, after {on.prompts}`
	)
	finish()
end

-- Last, as it kicks a player.
local function leaver()
	everyone("Student")
	local tasks = begin()
	local one, two = students[1], students[2]
	local function leave(player: Player)
		player:Kick("test")
		waitFor("the player to leave", 10, function()
			return player.Parent == nil
		end)
		task.wait(0.2)
	end
	dummyType.carried = true
	Dummy.result = "Progress"
	work(one, tasks[1])
	Dummy.result = "Complete"
	standAt(two, tasks[1].part, NEAR)
	local before = hold(two, tasks[1])
	leave(one)
	check("leaves while carrying", not before and canTake(two, tasks[1]), `another Student before {before}`)

	-- The Chaser's player stands in for a third Student.
	PlayerState.setRole(chaser, "Student")
	standAt(two, tasks[2].part, NEAR)
	local held = hold(two, tasks[2])
	leave(two)
	check("leaves during a hold", held and canTake(chaser, tasks[2]), `held {held}`)
	finish()
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	waitFor(`{wanted} clients`, 180, function()
		local count = 0
		for _, player in Players:GetPlayers() do
			if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
				count += 1
			end
		end
		return count >= wanted
	end)
	local all = Players:GetPlayers()
	if #all < 3 then
		error("Needs at least 3 clients")
	end
	chaser = all[1]
	students = { table.unpack(all, 2) }
	say(`{#all} clients`)
	-- Several test windows starting on one computer can lag by many seconds. Each must answer and draw
	-- 5 frames within a second, three times running.
	for _, player in all do
		local quick = 0
		waitFor(`{player.Name} to keep up`, 180, function()
			local asked = os.clock()
			ask:InvokeClient(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
	end

	noTypes()
	scarce()
	TaskService.registerType(dummyType)
	rules()
	states()
	clients()
	race()
	cleanups()
	manyStudents()
	standingUp()
	leaver()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if type(args) == "table" and args.name == "TaskTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
