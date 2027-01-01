-- Test only, built by hear.project.json and never published. Prints PASS and FAIL lines for what a noise
-- does to the Chaser. She stands still: the test decides which way her keys point, reads the speed the
-- movement step gives her, and asks her screen what it was sent and shows. Run it as a multiplayer test
-- with 2 players.
--   StudioTestService:ExecuteMultiplayerTestAsync(2, 2)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.GameConfig)
local Speed = require(Shared.Movement.Speed) :: any
local Simulation = require(Shared:WaitForChild("Movement"):WaitForChild("Simulation") :: ModuleScript) :: any
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local HearingService = require(Services:WaitForChild("HearingService") :: ModuleScript) :: any
local NoiseService = require(Services:WaitForChild("NoiseService") :: ModuleScript) :: any
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local VisionService = require(Services:WaitForChild("VisionService") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local STEP = 1 / 60
local EFFECT = 4 -- s, from the ticket and not read from the config, so that a changed number shows
local FAST, WALK, QUIET = 16, 10, 7 -- studs/s, likewise
local RADII = { TaskMistake = 70, StudentCrash = 50, StayingDown = 35, HardFall = 65 }
local EAST = -math.pi / 2
local FORWARD = Vector3.new(1, 0, 0)

local passed, failed = 0, 0

local function say(text: string)
	print(`[HearTest] {text}`)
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
ask.Name = "HearTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "HearTestReady"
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
	check("setup", turned and settled and idle(last()), `turned {turned}, settled {settled}, vision {last().vision}`)
	directions[chaser] = FORWARD
	-- Her own client has to press the same way, or it predicts that she stands still.
	question(chaser, "press", FORWARD)
end

type Made = { position: Vector3, chaserPlace: Vector3, at: number, kind: string }
local made: { Made } = {}
NoiseService.onEmitted(function(noise: Made)
	table.insert(made, noise)
end)

-- Each noise has another maker, so that none is refused for coming too soon.
local maker = -1000000
local function noise(chaser: Player, kind: string, offset: Vector3): Made
	maker -= 1
	assert(NoiseService:Emit(kind, rootOf(chaser).Position + offset, { UserId = maker }), "the noise didn't count")
	return made[#made]
end

local function noiseUntil(player: Player): number
	return (rootOf(player):GetAttribute("NoiseUntil") or 0) :: any
end

local function waitCalm(chaser: Player)
	waitFor(EFFECT + 4, function()
		return idle(last()) and not HearingService.isActive(chaser)
	end)
	task.wait(0.4)
end

local function drawn(entry: Entry): boolean
	return not entry.chasing and entry.vision == "Noise"
end

-- The step at which the log goes back to Tunnel, as seconds after `at`.
local function tunnelAfter(from: number, at: number): number
	local over = first(from, function(entry)
		return entry.t > at + 0.1 and entry.vision == "Tunnel"
	end)
	return if over then over.t - at else math.huge
end

local function situation(changes: { [string]: any }): any
	local all: any = {
		role = "Chaser",
		allowed = true,
		chasing = false,
		holding = false,
		quiet = false,
		sliding = false,
		low = false,
		wallRunning = false,
		noiseUntil = 10,
		now = 9.9,
	}
	for name, value in changes do
		all[name] = value
	end
	return all
end

local function rules(chaser: Player)
	local wrong = {}
	if not Speed.isDrawnByNoise(situation({})) then
		table.insert(wrong, "nothing in the way")
	end
	for name, value in
		{
			role = "Student",
			allowed = false,
			chasing = true,
			holding = true,
			quiet = true,
			sliding = true,
			low = true,
			wallRunning = true,
			now = 10,
		} :: { [string]: any }
	do
		if Speed.isDrawnByNoise(situation({ [name] = value })) then
			table.insert(wrong, name)
		end
	end
	check("a hold, chase, slide, wall run and quiet walk go first", #wrong == 0, table.concat(wrong, ", "))
	local sums = question(chaser, "sums")
	check(
		"where the mark and arrow go, on four screens",
		#sums.problems == 0,
		`{sums.count} cases, {#sums.problems} wrong. {table.concat(sums.problems, "; ", 1, math.min(3, #sums.problems))}`
	)
end

local function range(chaser: Player)
	for kind, radius in RADII do
		question(chaser, "watch")
		local before = noiseUntil(chaser)
		local from = #log + 1
		noise(chaser, kind, Vector3.new(0, 0, radius + 1))
		task.wait(0.7)
		local seen = question(chaser, "seen")
		local _, high = extremes(from)
		check(
			`AC1 {kind} 1 stud outside {radius} changes nothing`,
			always(from, idle)
				and high == WALK
				and noiseUntil(chaser) == before
				and #question(chaser, "sent") == 0
				and not seen.vision
				and not seen.mark
				and seen.fastest <= WALK,
			string.format("%.2f studs/s, %s", high, last().vision)
		)
		from = #log + 1
		question(chaser, "watch")
		local sentAt = Workspace:GetServerTimeNow()
		local one = noise(chaser, kind, Vector3.new(0, 0, radius - 1))
		task.wait(0.7)
		seen = question(chaser, "seen")
		local wide, fast = first(from, drawn), first(from, function(entry)
			return entry.walk == FAST
		end)
		local function after(entry: Entry?): number
			return if entry then entry.t - one.at else math.huge
		end
		check(
			`AC2 {kind} 1 stud inside, the server changes view and speed within 0.3 s`,
			after(wide) <= 0.3 and after(fast) <= 0.3,
			string.format("view %.3f, speed %.3f s", after(wide), after(fast))
		)
		local function screen(at: number?): number
			return if at then at - sentAt else math.huge
		end
		check(
			"AC2 and so does her own screen",
			screen(seen.vision) <= 0.3
				and screen(seen.speed) <= 0.3
				and screen(seen.maskBegan) <= 0.3
				and screen(seen.mark) <= 0.3,
			string.format(
				"view %.3f, speed %.3f, mark %.3f, opening starts %.3f and is open %.3f s",
				screen(seen.vision),
				screen(seen.speed),
				screen(seen.mark),
				screen(seen.maskBegan),
				screen(seen.maskDone)
			)
		)
		waitCalm(chaser)
	end
end

local function restart(chaser: Player)
	refill(chaser)
	keys(chaser, { Sprint = true })
	question(chaser, "watch")
	local from = #log + 1
	local one = noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(2)
	local two = noise(chaser, "HardFall", Vector3.new(0, 0, -20))
	waitCalm(chaser)
	local took = tunnelAfter(from, two.at)
	local slow = first(from, function(entry)
		return entry.t > two.at + 0.1 and entry.walk == WALK
	end)
	local _, high = extremes(from)
	local seen = question(chaser, "seen")
	check(
		"AC3 a second noise starts the 4 s again",
		math.abs(took - EFFECT) <= STEP * 2
			and slow ~= nil
			and math.abs(slow.t - two.at - EFFECT) <= STEP * 2
			and two.at - one.at > 1.9,
		string.format("view back after %.3f s, speed after %.3f s", took, if slow then slow.t - two.at else -1)
	)
	check(
		"AC3 and adds no speed, on both sides",
		high == FAST and seen.fastest == FAST,
		string.format("%.2f, her screen %.2f studs/s", high, seen.fastest)
	)
	check(
		"no run builds up and no stamina goes, with sprint held",
		always(from, function(entry)
			return entry.gain == 0 and entry.stamina == GameConfig.Stamina.Max
		end),
		string.format("gain %.2f, stamina %.1f", last().gain, last().stamina)
	)
	check(
		"the mark goes too",
		seen.markGone ~= nil and seen.places == 2 and not question(chaser, "mark").enabled,
		`{seen.places} places`
	)
	keys(chaser, { Sprint = false })
end

local function shift(chaser: Player)
	keys(chaser, { Slide = true })
	question(chaser, "watch")
	local from = #log + 1
	local one = noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(1)
	local low, high = extremes(from)
	local seen = question(chaser, "seen")
	check(
		"Shift held: the mark and the wider view, and still quiet",
		low == QUIET and high == QUIET and drawn(last()) and seen.mark ~= nil,
		string.format("%.2f to %.2f studs/s, %s", low, high, last().vision)
	)
	local mark = #log + 1
	question(chaser, "fire", { Slide = false })
	task.wait(0.5)
	check("letting go gives her the speed", last().walk == FAST, string.format("%.2f", last().walk))
	keys(chaser, { Slide = true })
	local again = last().walk
	keys(chaser, { Slide = false })
	waitCalm(chaser)
	check(
		"Shift again is quiet again, and the 4 s still count from the noise",
		again == QUIET and math.abs(tunnelAfter(mark, one.at) - EFFECT) <= STEP * 2,
		string.format("%.2f studs/s, over after %.3f s", again, tunnelAfter(mark, one.at))
	)
end

local function chase(chaser: Player, student: Player)
	-- A chase takes over from a noise, and outlasts it.
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.5)
	show(student)
	local spotted = waitSpotted(student)
	task.wait(0.1)
	local from = #log + 1
	task.wait(EFFECT + 0.3)
	check(
		"Full wins over a noise, and stays when that ends",
		spotted and always(from, inChase),
		`{last().vision}, {last().walk} studs/s`
	)
	-- In a chase it only adds the mark.
	question(chaser, "watch")
	from = #log + 1
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.7)
	local _, high = extremes(from)
	check(
		"a noise in a chase only adds the mark",
		always(from, inChase) and high == WALK and question(chaser, "seen").mark ~= nil,
		string.format("%s, %.2f studs/s", last().vision, high)
	)
	-- The chase ends first.
	hide(student)
	task.wait(1.5)
	from = #log + 1
	local one = noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	waitCalm(chaser)
	local back = first(from, function(entry)
		return not entry.chasing
	end)
	local between = back
		and first(from, function(entry)
				return entry.t >= back.t and entry.t < one.at + EFFECT - STEP * 2 and not drawn(entry)
			end)
			== nil
	check(
		"when a chase ends, a noise still going gives Noise and not Tunnel, then Tunnel",
		back ~= nil
			and back.vision == "Noise"
			and back.walk == FAST
			and between == true
			and math.abs(tunnelAfter(from, one.at) - EFFECT) <= STEP * 2,
		`{if back then `{back.vision}, {back.walk} studs/s, {string.format("%.2f", back.t - one.at)} s in` else "never"}`
	)
	-- A noise that ends just as a chase starts, a little before, with or after it.
	local good, notes, nearest = 0, {}, math.huge
	for _, lead in { 0.12, 0.17, 0.2, 0.22, 0.27 } do
		from = #log + 1
		one = noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
		waitFor(EFFECT + 1, function()
			return time() >= one.at + EFFECT - lead
		end)
		show(student)
		waitSpotted(student)
		task.wait(0.5)
		local full = first(from, inChase)
		local dropped = full and first(from, function(entry)
			return entry.t > full.t and not inChase(entry)
		end)
		good += if full and not dropped then 1 else 0
		nearest = math.min(nearest, if full then math.abs(full.t - one.at - EFFECT) else math.huge)
		table.insert(notes, if full then string.format("%+.3f", full.t - one.at - EFFECT) else "never")
		hide(student)
		waitCalm(chaser)
	end
	check(
		"a noise that ends just as a chase starts: Full wins",
		good == 5 and nearest < 0.1,
		`{good} of 5, the chase {table.concat(notes, ", ")} s from the end`
	)
end

local function holds(chaser: Player)
	PlayerState.setHolding(chaser, true)
	task.wait(0.2)
	local from = #log + 1
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.7)
	local _, high = extremes(from)
	check(
		"with a Student in her hand, no speed",
		high == WALK and drawn(last()),
		string.format("%.2f studs/s, %s", high, last().vision)
	)
	PlayerState.setRootedUntil(chaser, time() + 1)
	PlayerState.setHolding(chaser, false)
	task.wait(0.2)
	from = #log + 1
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.6)
	_, high = extremes(from)
	check("in the head start she stands still", high == 0, string.format("%.2f studs/s", high))
	task.wait(0.5)
	check("and has the speed once it is over", last().walk == FAST, string.format("%.2f studs/s", last().walk))
	waitCalm(chaser)
end

local function two(chaser: Player)
	for _, nearFirst in { true, false } do
		question(chaser, "watch")
		local near, far = Vector3.new(0, 0, 8), Vector3.new(0, 0, -45)
		local a = noise(chaser, "TaskMistake", if nearFirst then near else far)
		local b = noise(chaser, "TaskMistake", if nearFirst then far else near)
		local closer = if nearFirst then a else b
		task.wait(0.6)
		local sent, mark = question(chaser, "sent"), question(chaser, "mark")
		check(
			`two noises in one step, the closer {if nearFirst then "first" else "second"}: the closer one is marked`,
			a.at == b.at
				and #sent == 2
				and mark.place ~= nil
				and (mark.place - closer.chaserPlace).Magnitude < 0.01
				and last().walk == FAST,
			`{#sent} sent, {last().walk} studs/s`
		)
		waitCalm(chaser)
	end
end

local function message(chaser: Player, student: Player)
	local bad, least, most = 0, math.huge, 0
	question(chaser, "watch")
	move(student, -30, 28)
	local from = #made + 1
	for index = 1, 20 do
		local at = rootOf(student).Position
		noise(chaser, if index % 2 == 0 then "StudentCrash" else "TaskMistake", at - rootOf(chaser).Position)
		task.wait(0.05)
	end
	task.wait(0.5)
	local sent = question(chaser, "sent")
	for index, values in sent do
		local real = made[from + index - 1]
		local clean = #values == 2
			and type(values[1]) == "string"
			and RADII[values[1]] ~= nil
			and typeof(values[2]) == "Vector3"
		local off = if clean then (values[2] - real.position).Magnitude else 0
		least, most = math.min(least, off), math.max(most, off)
		bad += if clean and off > 1 and off <= 5.001 then 0 else 1
	end
	check(
		"AC4 she is sent a kind and a place near it, and no position or name of a Student",
		#sent == 20 and bad == 0,
		string.format("%d sent, %d wrong, %.2f to %.2f studs off", #sent, bad, least, most)
	)
	local named = {}
	for name, value in rootOf(chaser):GetAttributes() do
		if string.find(name, "Noise") then
			table.insert(named, `{name} {typeof(value)}`)
		end
	end
	check("AC4 what the noise leaves on her body is one time", #named == 1, table.concat(named, ", "))
	check("a Student's own body gets none", rootOf(student):GetAttribute("NoiseUntil") == nil, "no NoiseUntil")

	local before = question(chaser, "mark").place
	hide(student, true)
	task.wait(1)
	local after = question(chaser, "mark").place
	check("the mark doesn't follow the Student", before ~= nil and before == after, tostring(after))
	waitCalm(chaser)
end

-- Real noises and her real camera. Facing east, +Z is on her right.
local function pointing(chaser: Player)
	local cases: { { any } } = {
		{ "ahead", Vector3.new(30, 0, 0), "Ring", 0, false },
		{ "right", Vector3.new(8, 0, 27), "Arrow", 1, false },
		{ "left", Vector3.new(8, 0, -27), "Arrow", -1, false },
		{ "behind on the right", Vector3.new(-30, 0, 20), "Arrow", 1, true },
		{ "behind on the left", Vector3.new(-30, 0, -20), "Arrow", -1, true },
	}
	for _, case in cases do
		noise(chaser, "TaskMistake", case[2])
		task.wait(0.5)
		local mark = question(chaser, "mark")
		local shown = mark.shown
		local side = if shown and shown.shape == "Arrow" then (if shown.x > mark.width / 2 then 1 else -1) else 0
		check(
			`a noise {case[1]} is {if case[3] == "Ring" then "a ring" else "an arrow to that side"}`,
			mark.enabled
				and mark.above
				and shown ~= nil
				and shown.shape == case[3]
				and side == case[4]
				and shown.double == case[5],
			if shown then `{shown.shape}, side {side}, double {shown.double}, over the mask {mark.above}` else "nothing"
		)
	end
	waitCalm(chaser)
	for _, reduced in { false, true } do
		question(chaser, "reduce", reduced)
		question(chaser, "watch")
		noise(chaser, "TaskMistake", Vector3.new(30, 0, 0))
		task.wait(1.2)
		local ripple, mark = question(chaser, "seen").ripple, question(chaser, "mark")
		check(
			if reduced then "reduced motion: the ring alone" else "the ring has a ripple",
			mark.enabled and (ripple > 0) ~= reduced,
			string.format("ripple at most %.2f", ripple)
		)
	end
	question(chaser, "reduce", nil)
	waitCalm(chaser)
end

local function newBody(chaser: Player)
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.3)
	local during = PlayerState.getVision(chaser)
	chaser:LoadCharacterAsync()
	task.wait(0.5)
	check(
		"a new body starts without it",
		during == "Noise"
			and PlayerState.getVision(chaser) == "Tunnel"
			and noiseUntil(chaser) == 0
			and not question(chaser, "mark").enabled,
		`{during}, then {PlayerState.getVision(chaser)}`
	)
end

local function roundEnds(chaser: Player)
	noise(chaser, "TaskMistake", Vector3.new(0, 0, 20))
	task.wait(0.3)
	local during = last()
	RoundService.endRound(RoundState.getId(), "Test")
	task.wait(0.3)
	check(
		"the round's end ends it at once",
		drawn(during)
			and during.walk == FAST
			and PlayerState.getVision(chaser) == "Tunnel"
			and last().walk ~= FAST
			and noiseUntil(chaser) == 0
			and not question(chaser, "mark").enabled,
		`{during.vision}, then {PlayerState.getVision(chaser)} and {last().walk} studs/s in {RoundState.getState()}`
	)
	local from = #log + 1
	maker -= 1
	local counted = NoiseService:Emit("TaskMistake", rootOf(chaser).Position, { UserId = maker })
	task.wait(0.3)
	check("and none starts after it", not counted and always(from, idle), last().vision)
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")
end

local function testBinding(action: Instance)
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = action
end

local function run()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 2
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
	assert(#players >= 2, "needs a multiplayer test with 2 players")
	-- Each window must answer and draw 5 frames within a second, three times running.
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
	local chaser, student = players[1], players[2]
	local students = {}
	for index, player in players do
		PlayerState.setRole(player, if index == 1 then "Chaser" else "Student")
		question(player, "force", true)
		if index > 1 then
			table.insert(students, player)
		end
	end
	local context = chaser:WaitForChild("ChaserContext", 10) :: Instance
	testBinding(context:FindFirstChild("Sprint") :: Instance)
	testBinding(context:FindFirstChild("Slide") :: Instance)
	task.wait(0.5)

	rules(chaser)
	-- Two rounds, as all of it doesn't fit in the time of one.
	begin(chaser, students)
	range(chaser)
	restart(chaser)
	shift(chaser)
	holds(chaser)
	two(chaser)
	roundEnds(chaser)

	begin(chaser, students)
	chase(chaser, student)
	message(chaser, student)
	pointing(chaser)
	newBody(chaser)
	RoundService.endRound(RoundState.getId(), "Test")
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
