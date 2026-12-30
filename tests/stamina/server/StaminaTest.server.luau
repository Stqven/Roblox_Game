-- Test only, built by stamina.project.json and never published. Drives a real client and prints PASS,
-- FAIL and SKIPPED lines for stamina. It judges the server's own values. No key is needed.
--
-- A plain Play checks everything but AC4, which needs the delay: set the inbound and outbound minimum
-- delay in Studio's NetworkSettings to 75 ms each, run it again, and set them back to 0 afterwards.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Authority = require(ReplicatedStorage:WaitForChild("Shared").Movement.Authority)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local PureStamina = require(script.Parent:WaitForChild("PureStamina") :: ModuleScript) :: any

local STEP = Authority.STEP
local MAX = GameConfig.Stamina.Max
local RESTART = GameConfig.Stamina.RestartMinimum
local WALK = GameConfig.Student.WalkSpeed
-- A clear floor of its own, east of the gym.
local ARENA_X = 200
local START_Z = 30
local RUNS = 5
-- s, the round trip that shows the delay is set
local DELAYED = 0.14

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[StaminaTest] {text}`)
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

local ask = Instance.new("RemoteFunction")
ask.Name = "StaminaTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "StaminaTestReady"
ready.Parent = ReplicatedStorage

local readyPlayer: Player? = nil
ready.OnServerEvent:Connect(function(player)
	readyPlayer = readyPlayer or player
end)

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function testBinding(action: Instance)
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = action
end

local function addInputs(player: Player)
	local context = Instance.new("InputContext")
	context.Name = SprintBot.CONTEXT
	local actions: { [string]: Enum.InputActionType } = {
		BotMove = Enum.InputActionType.Direction2D,
		BotJump = Enum.InputActionType.Bool,
		BotSpend = Enum.InputActionType.Direction1D,
	}
	for name, kind in actions do
		local action = Instance.new("InputAction")
		action.Name = name
		action.Type = kind
		testBinding(action)
		action.Parent = context
	end
	context.Parent = player
	for _, contextName in { "StudentContext", "ChaserContext" } do
		local sprint = (player:WaitForChild(contextName, 10) :: Instance):FindFirstChild("Sprint")
		testBinding(sprint :: Instance)
	end
end

local function attribute(player: Player, name: string): any
	local character = player.Character
	return character and character:GetAttribute(name)
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function become(player: Player, role: string, status: string)
	PlayerState.setRole(player, role)
	PlayerState.setStatus(player, status)
	task.wait(0.5)
end

-- A change of role fills the bar.
local function refill(player: Player, role: string?)
	PlayerState.setRole(player, "None")
	task.wait(0.1)
	PlayerState.setRole(player, role or "Student")
end

local function solid(name: string, position: Vector3, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Locked = true
	part.Size = size
	part.CFrame = CFrame.new(position)
	part.Parent = Workspace:FindFirstChild("Map")
	return part
end

local function place(player: Player, role: string?)
	question(player, "face", 0)
	refill(player, role)
	local root = rootOf(player)
	local character = player.Character :: Model
	character:PivotTo(CFrame.new(ARENA_X, root.Position.Y, START_Z))
	task.wait(2)
end

local logs: { [Player]: { any } } = {}
local spends: { { cost: number, ok: boolean } } = {}

-- One segment of a route: moving forward with the sprint key held, unless said otherwise.
local function at(seconds: number, changes: { [string]: any }?): { [string]: any }
	local segment: { [string]: any } = { at = seconds, sprint = true }
	for key, value in changes or {} do
		segment[key] = value
	end
	return segment
end

-- Walking for a second, then sprinting.
local function walkThenSprint(seconds: number, extra: { any }?): { [string]: any }
	local segments = { at(0, { sprint = false }), at(1) }
	for _, segment in extra or {} do
		table.insert(segments, segment)
	end
	return { duration = seconds, segments = segments }
end

-- Drives a route from a full bar, and returns the server's record of each step.
local function run(player: Player, route: any, role: string?): ({ any }, any)
	place(player, role)
	local log = {}
	logs[player] = log
	local result = question(player, "drive", route)
	task.wait(0.5)
	logs[player] = nil
	return log, result
end

local function holding(record: any): boolean
	-- Sprint is the first bit of ActionsHeld.
	return bit32.band(record.actions, 1) ~= 0
end

local function indexOf(log: { any }, from: number, test: (any) -> boolean): number?
	for index = from, #log do
		if test(log[index]) then
			return index
		end
	end
	return nil
end

-- From the first step with the key held to the step the bar empties: the seconds that passed, and
-- the seconds of them spent above walk speed.
local function sprinted(log: { any }): (number?, number?, number?)
	local first = indexOf(log, 1, holding)
	local tired = first and indexOf(log, first, function(record)
		return record.tired
	end)
	if not first or not tired then
		return nil, nil, nil
	end
	local fast = 0
	for index = first, tired do
		fast += if log[index].walk > WALK + 0.01 then 1 else 0
	end
	return log[tired].t - log[first].t + STEP, fast * STEP, tired
end

-- AC2, from the step the bar empties: no speed up and no drain until the minimum, which it reaches.
local function judgeLocked(name: string, log: { any }, resumes: boolean)
	local _, _, tired = sprinted(log)
	if not tired then
		check(name, false, "the bar never emptied")
		return
	end
	local restart = indexOf(log, tired + 1, function(record)
		return not record.tired
	end)
	if not restart then
		check(name, false, "never got back")
		return
	end
	local problems = {}
	for index = tired + 1, restart - 1 do
		local before, now = log[index - 1], log[index]
		if now.walk > before.walk + 1e-6 or (index > tired + 19 and now.walk > WALK + 0.01) then
			table.insert(problems, `speed {now.walk} at {now.stamina} points`)
			break
		end
		if now.stamina < before.stamina - 1e-6 then
			table.insert(problems, `drained while tired, to {now.stamina}`)
			break
		end
	end
	local value = log[restart].stamina
	if value < RESTART - 1e-6 then
		table.insert(problems, `restarted at {value}`)
	end
	local again = indexOf(log, restart + 1, function(record)
		return record.walk > WALK + 0.01
	end)
	if resumes and not again then
		table.insert(problems, "a held key did not sprint again")
	end
	check(
		name,
		#problems == 0,
		if #problems > 0
			then table.concat(problems, ", ")
			else string.format("empty for %.2f s, back at %.2f points", (restart - tired) * STEP, value)
	)
end

local function judgeSeconds(name: string, log: { any }, low: number)
	local passedTime, fast = sprinted(log)
	local first = indexOf(log, 1, holding)
	local start = if first then log[math.max(first - 1, 1)].stamina else -1
	check(
		name,
		passedTime ~= nil
			and fast ~= nil
			and start == MAX
			and fast >= low
			and passedTime >= low
			and fast <= 5.2
			and passedTime <= 5.2,
		string.format("from %.1f points, %.3f s, %.3f s above walk speed", start, passedTime or -1, fast or -1)
	)
end

local function ac1(player: Player)
	for index = 1, RUNS do
		judgeSeconds(`AC1 full bar, run {index}`, (run(player, walkThenSprint(7))), 4.8)
	end
	judgeSeconds("AC1 hopping, key let go in the air", (run(player, walkThenSprint(8, { at(1.5, { hop = true }) }))), 0)
	local taps = walkThenSprint(8, { at(1.1, { tap = { 5, 1 } }) })
	judgeSeconds("AC1 key let go one frame in six", (run(player, taps)), 0)
end

local function ac2(player: Player)
	judgeLocked("AC2 key held through empty", (run(player, walkThenSprint(11))), true)
	local taps = walkThenSprint(12, { at(4.5, { tap = { 12, 12 } }) })
	judgeLocked("AC2 key tapped through empty", (run(player, taps)), false)

	local log = run(player, walkThenSprint(11, { at(2, { jumpBelow = 4 }), at(7.5) }))
	local _, _, tired = sprinted(log)
	local function airborne(record: any): boolean
		return record.state == "Jumping" or record.state == "Freefall"
	end
	if not tired or not airborne(log[tired]) then
		skip("AC2 empty in mid-air", "the bar did not empty during a jump")
		return
	end
	local after = log[math.min(tired + 12, #log)]
	check(
		"AC2 slows in the air once empty",
		airborne(after) and after.gain < log[tired].gain,
		string.format("gain %.2f then %.2f, %s", log[tired].gain, after.gain, after.state)
	)
	judgeLocked("AC2 empty in mid-air", log, true)
end

local function ac3(player: Player)
	local route = walkThenSprint(11)
	route.tamper = true
	local log, result = run(player, route)
	if result.writes < 100 then
		skip("AC3 edited on the client", `only {result.writes} edits were made`)
		return
	end
	say(`AC3: the client edited its own values {result.writes} times`)
	judgeSeconds("AC3 edited on the client, sprint time", log, 4.8)
	judgeLocked("AC3 edited on the client, still locked out", log, false)
end

local function roundTrip(player: Player): number
	local best = math.huge
	for _ = 1, 5 do
		local began = os.clock()
		question(player, "ping")
		best = math.min(best, os.clock() - began)
	end
	return best
end

-- Watches the bar while body runs, and compares it with the server at the same step and at the same
-- moment. Returns the worst of each, the matches, and the longest time 5 points or more apart.
local function compare(player: Player, seconds: number, body: () -> ()): (number, number, number, number, number)
	local samples: any = nil
	local log = {}
	logs[player] = log
	task.spawn(function()
		samples = question(player, "sample", seconds)
	end)
	body()
	while not samples do
		task.wait(0.1)
	end
	task.wait(0.5)
	logs[player] = nil

	local byStep = {}
	for _, record in log do
		byStep[record.k] = record
	end
	local sameStep, sameMoment, matched, apart = 0, 0, 0, 0
	local lowest = MAX
	local index, since = 1, nil
	for _, seen in samples do
		while index < #log and log[index + 1].at <= seen.at do
			index += 1
		end
		local before, after = log[index], log[index + 1]
		local record = byStep[seen.k]
		if not record or not before or not after or seen.at < before.at then
			continue
		end
		matched += 1
		local share = math.clamp((seen.at - before.at) / math.max(after.at - before.at, 1e-6), 0, 1)
		local value = before.stamina + (after.stamina - before.stamina) * share
		lowest = math.min(lowest, value)
		sameStep = math.max(sameStep, math.abs(seen.shown - record.stamina))
		sameMoment = math.max(sameMoment, math.abs(seen.shown - value))
		if math.abs(seen.shown - value) >= 5 then
			since = since or seen.at
			apart = math.max(apart, seen.at - since)
		else
			since = nil
		end
	end
	say(string.format("compared %d frames, lowest server value %.1f", matched, lowest))
	return sameStep, sameMoment, matched, lowest, apart
end

local function ac4(player: Player)
	local trip = roundTrip(player)
	say(string.format("round trip %.0f ms, ping %.0f ms", trip * 1000, question(player, "ping") * 1000))
	if trip < DELAYED then
		skip("AC4 bar against the server", "no delay: set 75 ms each way in NetworkSettings")
		return
	end
	place(player)
	-- Empties the bar, rests, and sprints again.
	local route = walkThenSprint(14, { at(7.5, { sprint = false }), at(12) })
	local sameStep, sameMoment, matched, lowest = compare(player, 15, function()
		question(player, "drive", route)
	end)
	local enough = matched >= 200 and lowest <= 5
	check("AC4 same step", enough and sameStep < 5, string.format("%.2f points at worst, %d frames", sameStep, matched))
	check("AC4 same moment", enough and sameMoment < 5, string.format("%.2f points at worst", sameMoment))

	-- The server alone decides a role, so the client hears of it late. Not judged.
	place(player)
	question(player, "drive", walkThenSprint(4))
	local _, worst, _, _, apart = compare(player, 2, function()
		task.wait(0.5)
		refill(player)
	end)
	say(string.format("REPORT role change: %.1f points at worst, 5 or more apart for %.3f s", worst, apart))
end

local function steady(name: string, player: Player, log: { any })
	local value = attribute(player, "Stamina")
	local lowest = MAX
	local held = 0
	for _, record in log do
		if holding(record) then
			held += 1
			lowest = math.min(lowest, record.stamina)
		end
	end
	check(name, held > 100 and lowest == MAX, `lowest {lowest} over {held} held steps, now {value}`)
end

local function edges(player: Player)
	local standing = { duration = 3, segments = { at(0, { stand = true }) } }
	steady("standing still with sprint held", player, (run(player, standing)))

	local wall = solid("StaminaTestWall", Vector3.new(ARENA_X, 5, START_Z - 6), Vector3.new(40, 10, 2))
	steady("pushing a wall with sprint held", player, (run(player, walkThenSprint(4))))
	wall:Destroy()

	-- Recovery, after letting go.
	local log = run(player, walkThenSprint(7, { at(3, { sprint = false }) }))
	local last, first
	for index = 2, #log do
		if log[index].stamina < log[index - 1].stamina then
			last = index
		elseif last and not first and log[index].stamina > log[index - 1].stamina then
			first = index
		end
	end
	local waited = if last and first then log[first].t - log[last].t else -1
	local later = first and log[first + 60]
	local rate = if later then later.stamina - log[first :: number].stamina else -1
	check(
		"recovery after 1 s, at 15 a second",
		math.abs(waited - GameConfig.Stamina.RecoverDelay) < STEP * 1.5
			and math.abs(rate - GameConfig.Stamina.RecoverRate) < 0.3,
		string.format("starts after %.3f s, %.2f points in the next second", waited, rate)
	)

	-- Only a chase lets her run.
	local chaser = player.Character :: Model
	chaser:SetAttribute("SpottedChase", true)
	log = run(player, walkThenSprint(4), "Chaser")
	local from = indexOf(log, 1, holding)
	local to = from and log[from + 120]
	local drain = if from and to then (log[from].stamina - to.stamina) / 2 else -1
	check(
		"Chaser drain",
		math.abs(drain - GameConfig.Stamina.ChaserDrain) < 0.3,
		string.format("%.2f points a second", drain)
	)

	become(player, "Student", "Alive")
	local types: { [string]: string } = {
		Stamina = "number",
		StaminaTired = "boolean",
		StaminaRecoverTime = "number",
		StaminaRefusedAt = "number",
		StaminaRole = "string",
	}
	local wrong = {}
	for name, wanted in types do
		if type(attribute(player, name)) ~= wanted then
			table.insert(wrong, `{name} is {type(attribute(player, name))}`)
		end
	end
	check("the five attributes", #wrong == 0, table.concat(wrong, ", "))

	-- A role change fills an empty bar and ends the lock.
	for _, role in { "Chaser", "Student" } do
		run(player, walkThenSprint(7), if role == "Chaser" then "Student" else "Chaser")
		local before, tired = attribute(player, "Stamina"), attribute(player, "StaminaTired")
		PlayerState.setRole(player, role)
		task.wait(0.1)
		check(
			`a change to {role} fills the bar`,
			before < MAX and attribute(player, "Stamina") == MAX and attribute(player, "StaminaTired") == false,
			string.format("from %.1f, tired %s", before, tostring(tired))
		)
	end
	chaser:SetAttribute("SpottedChase", false)
end

-- Spends a move's cost on both sides, and returns the server's values around it.
local function spend(player: Player, cost: number): (boolean?, number, number, number)
	table.clear(spends)
	local before = attribute(player, "Stamina")
	local refusedAt = attribute(player, "StaminaRefusedAt")
	question(player, "spend", cost)
	task.wait(0.1)
	local made = spends[1]
	local changed = attribute(player, "StaminaRefusedAt") - refusedAt
	return if #spends == 1 then made.ok else nil, before, attribute(player, "Stamina"), changed
end

local function moves(player: Player)
	place(player)
	become(player, "Student", "Alive")
	local ok, before, after = spend(player, 90)
	check("a move takes its cost", ok == true and math.abs(before - after - 90) < 1e-6, `{ok}, {before} to {after}`)
	local seen: any = nil
	task.spawn(function()
		seen = question(player, "pulses", 2)
	end)
	task.wait(0.1)
	local refused, low, left, changed = spend(player, 15)
	check(
		"a move that costs too much is refused",
		refused == false and low == left and changed > 0,
		`{refused}, {low} to {left}`
	)
	while not seen do
		task.wait(0.1)
	end
	check(
		"the bar flashes once, without strobing",
		seen.count == 1 and seen.strobes == 0 and seen.longest > 0 and seen.longest < 0.8,
		string.format("%d pulses, %d strobes, %.2f s", seen.count, seen.strobes, seen.longest)
	)
end

local function bar(player: Player)
	become(player, "None", "Lobby")
	local state = question(player, "bar")
	check("no bar without a role", state.found and not state.visible, `found {state.found}`)
	become(player, "Student", "Alive")
	state = question(player, "bar")
	check("a full bar in a round", state.visible and state.shown == MAX, `visible {state.visible}, {state.shown}`)
	check(
		"the bar is below the middle third",
		state.top >= 2 / 3,
		string.format("starts %.2f of the way down", state.top)
	)
end

-- What a round start does to a character: a new one, held in place, while its player holds sprint.
local function roundStart(player: Player)
	become(player, "Student", "Alive")
	local result: any = nil
	task.spawn(function()
		result = question(player, "drive", { duration = 7, segments = { at(0) } })
	end)
	task.wait(1)
	player:LoadCharacterAsync()
	while not (player.Character and player.Character:FindFirstChild("HumanoidRootPart")) do
		task.wait()
	end
	local root = rootOf(player)
	root.Anchored = true
	-- Long enough to recover from any step taken before it was held.
	task.wait(2.5)
	local value = attribute(player, "Stamina")
	check("a new character held in place keeps a full bar", value == MAX, `{value}`)
	root.CFrame = CFrame.new(ARENA_X, root.Position.Y, START_Z)
	root.Anchored = false
	task.wait(1)
	value = attribute(player, "Stamina")
	check("and drains once free", value < MAX and value > MAX - 30, string.format("%.1f after 1 s", value))
	while not result do
		task.wait(0.1)
	end
	local state = question(player, "bar")
	check(
		"the bar follows the new character",
		state.visible and math.abs(state.shown - attribute(player, "Stamina")) < 5,
		string.format("shows %.1f, server %.1f", state.shown, attribute(player, "Stamina"))
	)
end

local function start()
	PureStamina(check)
	SprintBot.start()
	SprintBot.startSpending(function(_, cost, ok)
		table.insert(spends, { cost = cost, ok = ok })
	end)
	solid("StaminaTestFloor", Vector3.new(ARENA_X, -1, -250), Vector3.new(120, 2, 600))

	while not readyPlayer do
		task.wait(0.2)
	end
	local player = readyPlayer :: Player
	addInputs(player)
	become(player, "Student", "Alive")

	bar(player)
	ac1(player)
	ac2(player)
	ac3(player)
	ac4(player)
	edges(player)
	moves(player)
	roundStart(player)
end

-- After the movement step and the test's spending.
RunService:BindToAnimation(function()
	for player, log in logs do
		local record = SprintBot.record(player)
		if record then
			record.at = Workspace:GetServerTimeNow()
			table.insert(log, record)
		end
	end
end, Enum.StepFrequency.Hz60, 3002)

local ok, err = xpcall(start :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
