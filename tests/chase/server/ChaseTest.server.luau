-- Test only, built by chase.project.json and never published. Prints PASS and FAIL lines for the chase
-- that starts when a Student is spotted. The Chaser stands still: the test decides which way her keys
-- point, and reads the speed the movement step gives her. Run it as a multiplayer test with 3 players.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Simulation = require(Shared:WaitForChild("Movement"):WaitForChild("Simulation") :: ModuleScript) :: any
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local VisionService = require(Services:WaitForChild("VisionService") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local STEP = 1 / 60
local ENDINGS = 6
local EAST = -math.pi / 2
local FORWARD = Vector3.new(1, 0, 0)
local CHASER = GameConfig.Chaser

local passed, failed = 0, 0

local function say(text: string)
	print(`[ChaseTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "ChaseTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "ChaseTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local directions: { [Player]: Vector3 } = {}
Simulation.directionOverride = function(player: Player): Vector3?
	return directions[player]
end

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function waitFor(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return true
end

local function waitState(state: string)
	if not waitFor(30, function()
		return RoundState.getState() == state
	end) then
		error(`Timed out waiting for {state}, state {RoundState.getState()}`)
	end
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function humanoidOf(player: Player): Humanoid
	return (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
end

-- What the server had after each movement step.
type Entry = { t: number, walk: number, gain: number, stamina: number, chasing: boolean, vision: string }

local watched: Player? = nil
local log: { Entry } = {}

RunService:BindToAnimation(function()
	local player = watched
	local character = player and player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if player and character and humanoid then
		table.insert(log, {
			t = time(),
			walk = humanoid.WalkSpeed,
			gain = (character:GetAttribute("SprintGain") or 0) :: any,
			stamina = (character:GetAttribute("Stamina") or -1) :: any,
			chasing = character:GetAttribute("SpottedChase") == true,
			vision = PlayerState.getVision(player),
		})
	end
end, Enum.StepFrequency.Hz60, 3001)

local spottedAt: { [Player]: number } = {}
local lostAt: { [Player]: number } = {}
VisionService.onSpotted(function(_, student: Player)
	spottedAt[student] = time()
end)
VisionService.onLostSight(function(_, student: Player)
	lostAt[student] = time()
end)

local function last(): Entry
	return log[#log]
end

-- The first step from index `from` on that passes the test.
local function first(from: number, test: (Entry) -> boolean): Entry?
	for index = from, #log do
		if test(log[index]) then
			return log[index]
		end
	end
	return nil
end

local function extremes(from: number): (number, number)
	local low, high = math.huge, -math.huge
	for index = from, #log do
		low, high = math.min(low, log[index].walk), math.max(high, log[index].walk)
	end
	return low, high
end

local function always(from: number, test: (Entry) -> boolean): boolean
	return #log >= from and first(from, function(entry)
		return not test(entry)
	end) == nil
end

local function inChase(entry: Entry): boolean
	return entry.chasing and entry.vision == "Full"
end

local function idle(entry: Entry): boolean
	return not entry.chasing and entry.vision == "Tunnel"
end

local function move(player: Player, x: number, z: number)
	local height = humanoidOf(player).HipHeight + rootOf(player).Size.Y / 2 + 0.1
	(player.Character :: Model):PivotTo(CFrame.new(x, height, z) * rootOf(player).CFrame.Rotation)
end

-- Places in and around the south hall. The Chaser stands at its west end and looks along it.
local function show(student: Player, second: boolean?)
	move(student, -12, if second then 43 else 40)
end

local function hide(student: Player, second: boolean?)
	move(student, if second then -36 else -30, 28)
end

local function refill(player: Player)
	local character = player.Character :: Model
	character:SetAttribute("StaminaTired", false)
	character:SetAttribute("Stamina", GameConfig.Stamina.Max)
end

local function keys(player: Player, values: { [string]: boolean })
	question(player, "fire", values)
	task.wait(0.4)
end

local function waitSpotted(student: Player): boolean
	return waitFor(3, function()
		return VisionService.isSpotted(student)
	end)
end

local function waitIdle(): boolean
	return waitFor(5, function()
		return idle(last())
	end)
end

-- Starts a round and leaves it Playing, past spawn protection, with nobody in sight.
local function begin(chaser: Player, students: { Player })
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	watched = chaser
	for index, student in students do
		hide(student, index == 2)
	end
	-- A new body keeps the way it was placed until the view is turned there, so place it this way too.
	(chaser.Character :: Model):SetAttribute("SpawnLook", Vector3.new(1, 0, 0))
	question(chaser, "face", EAST)
	move(chaser, -30, 40)
	local turned = waitFor(20, function()
		return rootOf(chaser).CFrame.LookVector:Dot(FORWARD) > 0.9999
	end)
	local settled = waitFor(20, function()
		local seen = question(chaser, "where")
		return seen ~= nil and (seen - rootOf(chaser).Position).Magnitude < 0.5
	end)
	task.wait(3)
	check("setup", turned and settled and waitIdle(), `turned {turned}, settled {settled}, vision {last().vision}`)
	directions[chaser] = FORWARD
	-- Her own client has to press the same way, or it predicts that she stands still.
	question(chaser, "press", FORWARD)
end

local function noSighting(chaser: Player)
	local from = #log + 1
	keys(chaser, { Sprint = true })
	task.wait(2.5)
	local low, high = extremes(from)
	check(
		"AC2 sprint without a sighting",
		low == CHASER.WalkSpeed and high == CHASER.WalkSpeed and always(from, idle),
		string.format("%.2f to %.2f studs/s", low, high)
	)

	from = #log + 1
	PlayerState.setVision(chaser, "Noise")
	task.wait(1)
	low, high = extremes(from)
	PlayerState.setVision(chaser, "Tunnel")
	check("a wider view from noise is no chase", high == CHASER.WalkSpeed and first(from, function(entry)
		return entry.chasing
	end) == nil, string.format("%.2f studs/s", high))

	from = #log + 1
	question(chaser, "cheat", true)
	task.wait(2)
	low, high = extremes(from)
	question(chaser, "cheat", false)
	check(
		"a client can't give itself a chase",
		high == CHASER.WalkSpeed and always(from, idle),
		string.format("%.2f studs/s", high)
	)
end

local function sighting(chaser: Player, student: Player)
	refill(chaser)
	local from = #log + 1
	show(student)
	waitSpotted(student)
	task.wait(2)
	local at = spottedAt[student] or math.huge
	local full = first(from, function(entry)
		return entry.vision == "Full"
	end)
	local chase = first(from, function(entry)
		return entry.chasing
	end)
	local faster = first(from, function(entry)
		return entry.walk > CHASER.WalkSpeed
	end)
	local function after(entry: Entry?): number
		return if entry then entry.t - at else -1
	end
	-- The step after Spotted is the first that can show it.
	local function atOnce(entry: Entry?): boolean
		return after(entry) >= 0 and after(entry) <= STEP * 1.5
	end
	check(
		"AC1 vision and running from the step after Spotted",
		atOnce(full) and atOnce(chase) and atOnce(faster),
		string.format("Full %.4f, SpottedChase %.4f, faster %.4f s", after(full), after(chase), after(faster))
	)
	local top = first(from, function(entry)
		return entry.walk == CHASER.ChaseSpeed
	end)
	check(
		"she builds up to 27 in 1.5 s",
		math.abs(after(top) - GameConfig.Student.SprintBuildTime) <= 0.05,
		string.format("%.3f s", after(top))
	)
	local seen = question(chaser, "state")
	check(
		"her own client agrees",
		seen.vision == "Full" and seen.chasing == true and seen.gain == 1,
		`{seen.vision}, {seen.chasing}, gain {seen.gain}`
	)
end

local function twoStudents(chaser: Player, student: Player, other: Player)
	refill(chaser)
	task.wait(1)
	local from = #log + 1
	task.wait(0.5)
	local low, high = extremes(from)
	show(other, true)
	local both = waitSpotted(other) and VisionService.isSpotted(student)
	from = #log + 1
	task.wait(1)
	local lowBoth, highBoth = extremes(from)
	check(
		"AC4 two Students, same speed",
		both and low == highBoth and high == lowBoth and highBoth == CHASER.ChaseSpeed,
		string.format("one %.2f to %.2f, two %.2f to %.2f", low, high, lowBoth, highBoth)
	)

	from = #log + 1
	hide(student)
	task.wait(CHASER.ChaseMemory + 1)
	check("losing one of two goes on", always(from, inChase) and lostAt[student] ~= nil, "4 s later")
end

-- Only the other Student is in sight when this starts.
local function stamina(chaser: Player, student: Player)
	-- From standing still, so that the bar is spent on one run.
	keys(chaser, { Sprint = false })
	task.wait(0.5)
	refill(chaser)
	local from = #log + 1
	keys(chaser, { Sprint = true })
	waitFor(12, function()
		return last().stamina == 0
	end)
	local start = first(from, function(entry)
		return entry.gain > 0
	end)
	local empty = first(from, function(entry)
		return entry.stamina == 0
	end)
	local lasted = if start and empty then empty.t - start.t else -1
	check("her stamina lasts about 7 s", math.abs(lasted - 100 / 14) < 0.1, string.format("%.2f s", lasted))
	local mark = #log + 1
	task.wait(0.4)
	local low = last().walk
	check(
		"at zero stamina she walks with Full vision",
		low == CHASER.WalkSpeed and always(mark, inChase),
		string.format("%.2f studs/s, %s", low, last().vision)
	)
	local before = last().stamina
	show(student)
	waitSpotted(student)
	check(
		"another sighting doesn't refill it",
		last().stamina - before < GameConfig.Stamina.RecoverRate,
		string.format("%.1f, then %.1f", before, last().stamina)
	)
end

local function endings(chaser: Player, student: Player, other: Player)
	hide(other, true)
	local shortest, longest = math.huge, 0
	local slowest, fastest = 0, math.huge
	local good = 0
	for trial = 1, ENDINGS do
		refill(chaser)
		show(student)
		waitSpotted(student)
		-- A different moment between two looks each time.
		task.wait(1.7 + trial * 0.1 / ENDINGS)
		refill(chaser)
		local from = #log + 1
		local hiddenAt = time()
		hide(student)
		waitFor(5, function()
			return idle(last())
		end)
		task.wait(0.6)
		local over = first(from, idle)
		local took = if over then over.t - hiddenAt else math.huge
		shortest, longest = math.min(shortest, took), math.max(longest, took)
		local still = over
			and first(from, function(entry)
				return entry.t >= over.t and entry.walk == CHASER.WalkSpeed
			end)
		local slowing = if over and still then still.t - over.t else math.huge
		slowest, fastest = math.max(slowest, slowing), math.min(fastest, slowing)
		if took >= CHASER.ChaseMemory and took <= CHASER.ChaseMemory + 0.2 then
			good += 1
		end
	end
	check(
		"AC3 it ends 3 s after the last sight",
		good == ENDINGS,
		string.format("%d of %d, %.3f to %.3f s", good, ENDINGS, shortest, longest)
	)
	check(
		"running slows to a walk over 0.3 s",
		math.abs(slowest - 0.3) <= 0.05 and math.abs(fastest - 0.3) <= 0.05,
		string.format("%.3f to %.3f s", fastest, slowest)
	)
end

local function seenAgain(student: Player)
	show(student)
	waitSpotted(student)
	hide(student)
	task.wait(2)
	local from = #log + 1
	show(student)
	waitSpotted(student)
	task.wait(CHASER.ChaseMemory + 0.5)
	check("seen again within 3 s, it goes on", always(from, inChase), "3.5 s later")
end

local function caught(student: Player, other: Player)
	-- The Student is still in sight.
	local at = time()
	local from = #log + 1
	PlayerState.setStatus(student, "Grabbed")
	waitIdle()
	local over = first(from, idle)
	local took = if over then over.t - at else math.huge
	check("a caught Student leaves the 3 s", took >= 3 and took <= 3.2, string.format("%.3f s", took))
	PlayerState.setStatus(student, "Alive")
	waitSpotted(student)
	show(other, true)
	waitSpotted(other)
	from = #log + 1
	PlayerState.setStatus(student, "Grabbed")
	task.wait(CHASER.ChaseMemory + 0.5)
	check("a caught Student, another in sight", always(from, inChase), "it goes on")
	hide(student)
	PlayerState.setStatus(student, "Alive")
	hide(other, true)
	waitIdle()
end

local function quiet(chaser: Player, student: Player)
	refill(chaser)
	keys(chaser, { Sprint = false })
	keys(chaser, { Slide = true })
	keys(chaser, { Sprint = true })
	show(student)
	local spotted = waitSpotted(student)
	task.wait(0.1)
	local from = #log + 1
	task.wait(1.5)
	local low, high = extremes(from)
	check(
		"Shift held since before a sighting stays quiet",
		spotted and low == CHASER.QuietSpeed and high == CHASER.QuietSpeed and always(from, inChase),
		string.format("%.2f to %.2f studs/s, %s", low, high, last().vision)
	)
	keys(chaser, { Slide = false })
	task.wait(1.5)
	check("letting go of Shift lets her run", last().walk == CHASER.ChaseSpeed, string.format("%.2f", last().walk))
	hide(student)
	waitIdle()
end

local function chaserChanges(chaser: Player, student: Player)
	show(student)
	local spotted = waitSpotted(student)
	local old = chaser.Character :: Model
	chaser:LoadCharacterAsync()
	hide(student)
	task.wait(0.3)
	local character = chaser.Character :: Model
	check(
		"a new body starts without a chase",
		spotted
			and character ~= old
			and character:GetAttribute("SpottedChase") ~= true
			and old:GetAttribute("SpottedChase") ~= true
			and PlayerState.getVision(chaser) == "Tunnel",
		`{character:GetAttribute("SpottedChase")}, {PlayerState.getVision(chaser)}`
	)
end

local function roundEnds(chaser: Player, students: { Player })
	local student = students[1]
	show(student)
	local spotted = waitSpotted(student)
	local during = PlayerState.getVision(chaser)
	local body = chaser.Character :: Model
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(0.2)
	check(
		"the round's end ends it at once",
		spotted
			and during == "Full"
			and body:GetAttribute("SpottedChase") == false
			and PlayerState.getVision(chaser) == "Tunnel",
		`{during}, then {PlayerState.getVision(chaser)} in {RoundState.getState()}`
	)
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")
end

-- Last, because the players are gone afterwards.
local function leavers(chaser: Player, student: Player, other: Player)
	show(student)
	waitSpotted(student)
	-- Until the log shows the chase.
	task.wait(0.5)
	local at = time()
	local from = #log + 1
	student:Destroy()
	waitIdle()
	local over = first(from, idle)
	local took = if over then over.t - at else math.huge
	check("a Student who leaves leaves the 3 s", took >= 3 and took <= 3.2, string.format("%.3f s", took))
	show(other)
	local spotted = waitSpotted(other)
	watched = nil
	chaser:Destroy()
	task.wait(1)
	check("the Chaser leaves", spotted and not VisionService.isSpotted(other), "no error, nobody spotted")
end

local function testBinding(action: Instance)
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = action
end

local function run()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	local players: { Player } = {}
	if
		not waitFor(180, function()
			table.clear(players)
			for player in readyPlayers do
				table.insert(players, player)
			end
			return #players >= wanted
		end)
	then
		error(`Timed out waiting for {wanted} clients, {#players} ready`)
	end
	assert(#players >= 3, "needs a multiplayer test with 3 players")
	-- Several test windows starting on one computer can lag by many seconds. Each must answer and draw
	-- 5 frames within a second, three times running.
	for _, player in players do
		local quick = 0
		if
			not waitFor(180, function()
				local asked = os.clock()
				question(player, "frames")
				quick = if os.clock() - asked < 1 then quick + 1 else 0
				return quick >= 3
			end)
		then
			error(`{player.Name} never kept up`)
		end
	end
	local chaser, student, other = players[1], players[2], players[3]
	local students = { student, other }
	for index, player in players do
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		question(player, "force", true)
	end
	local context = chaser:WaitForChild("ChaserContext", 10) :: Instance
	testBinding(context:FindFirstChild("Sprint") :: Instance)
	testBinding(context:FindFirstChild("Slide") :: Instance)
	task.wait(0.5)

	begin(chaser, students)
	noSighting(chaser)
	sighting(chaser, student)
	twoStudents(chaser, student, other)
	stamina(chaser, student)
	endings(chaser, student, other)
	seenAgain(student)
	caught(student, other)
	quiet(chaser, student)
	roundEnds(chaser, students)

	keys(chaser, { Sprint = false })
	begin(chaser, students)
	chaserChanges(chaser, student)
	RoundService.endRound(RoundState.getId(), "Test")
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")

	begin(chaser, students)
	leavers(chaser, student, other)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`{#Players:GetPlayers()} players left`)
say(`DONE: {passed} passed, {failed} failed`)
