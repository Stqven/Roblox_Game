-- Test only, built by noise.project.json and never published. Makes every kind of noise in a real round
-- with three clients and prints PASS or FAIL lines.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").GameConfig)
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local NoiseService = require(Services:WaitForChild("NoiseService") :: ModuleScript) :: any
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local STAND_OFF = 2.8 -- studs from a locker's point
-- From the ticket, not read from the config, so that a changed number shows.
local RADII = { TaskMistake = 70, StudentCrash = 50, StayingDown = 35, HardFall = 65 }
local KINDS = { "TaskMistake", "StudentCrash", "StayingDown", "HardFall" }
local HALL = Vector3.new(-20, 0, -38) -- a floor point in the hall
-- On the gymnasium's gallery, 16 up, and the clear air past its north edge.
local GALLERY = Vector3.new(-37, 16, 123)
local OFF_GALLERY = Vector3.new(-37, 16, 112)
local CLEAR = GameConfig.Noise.RepeatDelay + 0.2 -- s after which every kind may be made again

local passed, failed = 0, 0

local function say(text: string)
	print(`[NoiseTest] {text}`)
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

local function newRemote(className: string, name: string): any
	local remote = Instance.new(className :: any)
	remote.Name = name
	remote.Parent = ReplicatedStorage
	return remote
end
local ask = newRemote("RemoteFunction", "NoiseTestAsk") :: RemoteFunction
local clues = newRemote("RemoteFunction", "NoiseTestClues") :: RemoteFunction
local ready = newRemote("RemoteEvent", "NoiseTestReady") :: RemoteEvent
local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

type Made = {
	id: number,
	kind: string,
	position: Vector3,
	chaserPlace: Vector3,
	radius: number,
	player: Player,
	roundId: number,
	at: number,
}
type Call = { kind: string, player: Player, counted: boolean, at: number }

-- The first listener never comes back, and the second can be made to fail. The third must be told all
-- the same.
NoiseService.onEmitted(function()
	coroutine.yield()
end)
local failing, failures = false, 0
NoiseService.onEmitted(function()
	if failing then
		failures += 1
		error("[NoiseTest] this error is part of the test")
	end
end)
local made: { Made } = {}
NoiseService.onEmitted(function(noise: Made)
	table.insert(made, noise)
end)
local calls: { Call } = {}
NoiseService.observer = function(kind: string, _position: Vector3, player: Player, counted: boolean)
	table.insert(calls, { kind = kind, player = player, counted = counted, at = time() })
end

local chaser: Player
local one: Player
local two: Player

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
	if not waitFor(40, function()
		return RoundState.getState() == state
	end) then
		error(`Timed out waiting for {state}, state {RoundState.getState()}`)
	end
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

-- Holds a player still, with their feet on a floor point.
local function stand(player: Player, floor: Vector3)
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	root.Anchored = true
	(player.Character :: Model):PivotTo(CFrame.new(floor + Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)))
	task.wait(0.25)
end

local function clearLogs()
	table.clear(made)
	table.clear(calls)
	for _, player in Players:GetPlayers() do
		question(player, "clear")
	end
end

-- What one screen was told, once it was told of at least so many noises, or after 5 s.
local function heardBy(player: Player, wanted: number): { any }
	local list: { any } = {}
	waitFor(5, function()
		list = question(player, "heard")
		return #list >= wanted
	end)
	return list
end

local function kindsOf(list: { any }): string
	local names = {}
	for _, entry in list do
		table.insert(names, entry.kind)
	end
	return if #names > 0 then table.concat(names, ", ") else "none"
end

-- Tries every kind at a moment when none may count.
local function refusedNow(state: string)
	local before, counted = #made, 0
	for _, kind in KINDS do
		counted += if NoiseService:Emit(kind, HALL, one) then 1 else 0
	end
	local now = RoundState.getState()
	check(
		`AC3 nothing in {state}`,
		now == state and counted == 0 and #made == before,
		`state {now}, {counted} counted, {#made - before} passed on`
	)
end

type Entry = { id: number, folder: Folder, number: number }

local lockers: { [number]: BasePart } = {}
for _, part in CollectionService:GetTagged("Locker") do
	lockers[part:GetAttribute("Number") :: number] = part :: BasePart
end

local function begin(): { Entry }
	waitState("Waiting")
	PlayerState.setRole(chaser, "Chaser")
	PlayerState.setRole(one, "Student")
	PlayerState.setRole(two, "Student")
	-- Slow enough to look into both states.
	Workspace:SetAttribute("RoundSpeed", 20)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	refusedNow("Intermission")
	waitState("Preparing")
	Workspace:SetAttribute("RoundSpeed", 1)
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	refusedNow("Preparing")
	waitState("Playing")
	waitFor(30, function()
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if not character or character:GetAttribute("SpawnRound") ~= RoundState.getId() then
				return false
			end
		end
		return true
	end)
	task.wait(1)
	local entries: { Entry } = {}
	local numbers = clues:InvokeClient(one)
	for _, folder in (Workspace:WaitForChild("Tasks", 5) :: Folder):GetChildren() do
		if numbers[folder.Name] then
			table.insert(entries, {
				id = tonumber(folder.Name) :: number,
				folder = folder :: Folder,
				number = numbers[folder.Name],
			})
		end
	end
	if #entries < 1 then
		error("No item with a number")
	end
	return entries
end

local function finish()
	RoundService.endRound(RoundState.getId(), "Test")
	refusedNow("Results")
	Workspace:SetAttribute("RoundSpeed", 60)
	waitState("Waiting")
end

local function pickUp(player: Player, entry: Entry)
	local body = (entry.folder:FindFirstChild("Item") :: Instance):FindFirstChild("Body") :: BasePart
	stand(player, Vector3.new(body.Position.X + 3, 0, body.Position.Z))
	TaskService.tryHold(player, entry.id, body)
	task.wait(GameConfig.Tasks.PickupHold)
	TaskService.tryInteract(player, entry.id, body)
	if entry.folder:GetAttribute("Carrier") ~= player.UserId then
		error("The item was not picked up")
	end
end

-- A wrong locker for this item, and the floor point in front of it.
local function wrongLocker(entry: Entry): (BasePart, Vector3)
	for number, part in lockers do
		if number == entry.number then
			continue
		end
		for _, plate: any in CollectionService:GetTagged("LockerPlate") do
			local apart = (part.Position - plate.Position) * Vector3.new(1, 0, 1)
			if apart.Magnitude < 2 then
				return part, part.Position * Vector3.new(1, 0, 1) + apart.Unit * STAND_OFF
			end
		end
	end
	error("No wrong locker with a plate")
end

-- A whole wrong delivery through TaskService, by someone who already stands there.
local function mistake(player: Player, entry: Entry, part: BasePart)
	TaskService.tryHold(player, entry.id, part)
	task.wait(GameConfig.Tasks.LockerHold)
	TaskService.tryInteract(player, entry.id, part)
end

-- As CrashService does when two Students meet.
local function fall(player: Player)
	rootOf(player).Anchored = false
	task.wait(0.4)
	CrashState.knock(player.Character :: Model, "Student", time())
end

local function isAt(noise: Made?, kind: string, player: Player, near: number): boolean
	return noise ~= nil
		and noise.kind == kind
		and noise.player == player
		and noise.radius == (RADII :: any)[kind]
		and noise.roundId == RoundState.getId()
		and (noise.position - rootOf(player).Position).Magnitude < near
end

-- Whether a place that the Chaser's client was told is the noise's one place for her: not the Student's,
-- and at most 5 studs from it.
local function hidden(place: Vector3, noise: Made): boolean
	local off = (place - noise.position).Magnitude
	return (place - noise.chaserPlace).Magnitude < 0.001 and off > 1 and off <= 5.001
end

-- A real fall from the gallery: one HardFall, then StayingDown.
local function hardFall()
	stand(chaser, Vector3.new(OFF_GALLERY.X + 8, 0, OFF_GALLERY.Z))
	stand(one, GALLERY)
	local root = rootOf(one)
	local character = one.Character :: Model
	local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
	-- Free for longer than the protection after spawning, or no fall would count.
	root.Anchored = false
	task.wait(GameConfig.Fall.SpawnProtection + 0.5)
	clearLogs()
	local above = humanoid.HipHeight + root.Size.Y / 2
	character:PivotTo(CFrame.new(OFF_GALLERY + Vector3.new(0, above, 0)))
	local fell = waitFor(3, function()
		return Knockdown.isDown(character)
	end)
	waitFor(4, function()
		return not Knockdown.isDown(character)
	end)
	task.wait(0.5)
	check(
		"AC1 a hard fall: one HardFall, then StayingDown, and no StudentCrash",
		fell and #made == 2 and isAt(made[1], "HardFall", one, 3) and isAt(made[2], "StayingDown", one, 3),
		`fell {fell}, {kindsOf(made)}`
	)
	local told = heardBy(chaser, 2)
	check("the Chaser hears both", kindsOf(told) == "HardFall, StayingDown", kindsOf(told))
end

-- Criterion 1, with the real makers.
local function kinds(entry: Entry)
	pickUp(one, entry)
	local part, floor = wrongLocker(entry)
	stand(one, floor)
	stand(two, floor + Vector3.new(0, 200, 0))
	stand(chaser, floor + Vector3.new(8, 0, 0))
	clearLogs()
	mistake(one, entry, part)
	local told = heardBy(chaser, 1)
	check(
		"AC1 a wrong delivery: one TaskMistake, at the Student",
		#made == 1 and isAt(made[1], "TaskMistake", one, 1),
		`{#made} noises, {kindsOf(made)}`
	)
	check(
		"the Chaser near it hears it once, and is told a place near it and not the Student's",
		#told == 1 and told[1].kind == "TaskMistake" and hidden(told[1].position, made[1]),
		kindsOf(told)
	)
	local own = heardBy(one, 1)
	check(
		"the Student who made it hears it where it was",
		kindsOf(own) == "TaskMistake" and (own[1].position - made[1].position).Magnitude < 0.01,
		kindsOf(own)
	)

	stand(one, HALL)
	stand(chaser, HALL + Vector3.new(8, 0, 0))
	task.wait(CLEAR)
	clearLogs()
	fall(one)
	local fell = waitFor(1, function()
		return Knockdown.isDown(one.Character :: Model)
	end)
	waitFor(4, function()
		return not Knockdown.isDown(one.Character :: Model)
	end)
	task.wait(0.5)
	local gap = if made[2] then made[2].at - made[1].at else -1
	check(
		"AC1 a fall: one StudentCrash, then one StayingDown a second later, at the Student",
		fell and #made == 2 and isAt(made[1], "StudentCrash", one, 3) and isAt(made[2], "StayingDown", one, 3),
		`fell {fell}, {kindsOf(made)}`
	)
	check(
		"StayingDown comes every 1 s",
		math.abs(gap - GameConfig.Noise.StayingDownRepeat) <= 0.1,
		string.format("%.2f s", gap)
	)
	told = heardBy(chaser, 2)
	own = question(one, "heard")
	check(
		"the Chaser hears both, and the one who is down neither",
		kindsOf(told) == "StudentCrash, StayingDown" and #own == 0,
		`Chaser: {kindsOf(told)}. Student: {kindsOf(own)}`
	)

	-- Down again as soon as they stand, within 2 s of the first fall.
	task.wait(CLEAR)
	clearLogs()
	for _ = 1, 2 do
		CrashState.knock(one.Character :: Model, "Student", time())
		task.wait(0.2)
		waitFor(4, function()
			return not Knockdown.isDown(one.Character :: Model)
		end)
	end
	local falls: { Call } = {}
	for _, call in calls do
		if call.kind == "StudentCrash" then
			table.insert(falls, call)
		end
	end
	gap = if falls[2] then falls[2].at - falls[1].at else -1
	check(
		"a second fall within 2 s of the first makes no StudentCrash",
		#falls == 2 and falls[1].counted and not falls[2].counted and gap < 2,
		string.format("%d falls, %.2f s apart, %s", #falls, gap, kindsOf(made))
	)

	task.wait(CLEAR)
	hardFall()
end

-- Waits until so long after the last call that counted.
local function after(seconds: number, from: number)
	waitFor(10, function()
		return time() - from >= seconds
	end)
end

local function repeats(entry: Entry)
	local part, floor = wrongLocker(entry)
	stand(one, floor)
	task.wait(CLEAR)
	clearLogs()
	for _ = 1, 3 do
		mistake(one, entry, part)
		task.wait(0.05)
	end
	local first, second, third = calls[1], calls[2], calls[3]
	local ok = #calls == 3 and first.counted and not second.counted and third.counted
	local early = if second then second.at - first.at else -1
	local late = if third then third.at - first.at else -1
	check(
		"AC2 a second mistake within 2 s makes no noise, and one after it does",
		ok and early < 2 and late >= 2 and #made == 2,
		string.format("%d mistakes at 0, %.2f and %.2f s, %d noises", #calls, early, late, #made)
	)

	local at = rootOf(one).Position
	for kind, delay in { TaskMistake = 2, StudentCrash = 2, HardFall = 2, StayingDown = 1 } do
		task.wait(CLEAR)
		local from = time()
		local a = NoiseService:Emit(kind, at, one)
		after(delay * 0.7, from)
		local b = NoiseService:Emit(kind, at, one)
		after(delay + 0.02, from)
		local c = NoiseService:Emit(kind, at, one)
		check(
			`{kind} at most once in {delay} s`,
			a and not b and c,
			`at 0 {a}, at {delay * 0.7} s {b}, at {delay} s {c}`
		)
	end

	task.wait(CLEAR)
	clearLogs()
	failing, failures = true, 0
	local begun = os.clock()
	local a = NoiseService:Emit("TaskMistake", at, one)
	local b = NoiseService:Emit("TaskMistake", rootOf(two).Position, two)
	local c = NoiseService:Emit("StudentCrash", at, one)
	local took = os.clock() - begun
	failing = false
	check(
		"edge 1, noises of one moment are all passed on, by player and by kind",
		a and b and c and #made == 3 and made[1].id < made[2].id and made[2].id < made[3].id,
		`{a}, {b}, {c}, {#made} passed on`
	)
	check(
		"a listener that waits and one that fails hold up nobody",
		#made == 3 and failures == 3 and took < 0.1,
		string.format("%d failures, %.0f ms", failures, took * 1000)
	)
end

-- Loaded, and removed at its end and not by the limit of 8 s that NoiseEffects sets.
local function playedOut(sound: any): boolean
	return sound ~= nil
		and sound.length > 0
		and sound.lasted ~= nil
		and sound.lasted >= sound.length * 0.9
		and sound.lasted < 7.5
end

local function hearing()
	for _, kind in KINDS do
		local radius = (RADII :: any)[kind]
		stand(one, HALL)
		stand(chaser, HALL + Vector3.new(radius - 3, 0, 0))
		stand(two, HALL - Vector3.new(radius + 3, 0, 0))
		task.wait(CLEAR)
		clearLogs()
		NoiseService:Emit(kind, rootOf(one).Position, one)
		local near = heardBy(chaser, 1)
		task.wait(1)
		local far = question(two, "heard")
		check(
			`{kind} is heard inside {radius} studs and not outside`,
			kindsOf(near) == kind and #far == 0,
			`3 studs inside: {kindsOf(near)}, 3 outside: {kindsOf(far)}`
		)
		local sound = near[1] or {}
		check(
			`{kind} has a sound, there, that fades out at its radius`,
			sound.sound == true and sound.wired == true and sound.reach == radius and hidden(sound.at, made[1]),
			`sound {sound.sound}, wired {sound.wired}, silent from {sound.reach} studs`
		)
		waitFor(9, function()
			local entry = question(chaser, "heard")[1]
			sound = entry or sound
			return entry ~= nil and not entry.here
		end)
		check(
			`{kind}'s sound loads, plays to its end and is removed`,
			playedOut(sound),
			`{sound.length} s long, removed after {sound.lasted} s`
		)
	end

	stand(two, HALL + Vector3.new(5, 0, 0))
	for status, hears in { Grabbed = true, Spectating = false, Lobby = false } do
		task.wait(CLEAR)
		clearLogs()
		PlayerState.setStatus(two, status)
		NoiseService:Emit("TaskMistake", rootOf(one).Position, one)
		PlayerState.setStatus(two, "Alive")
		task.wait(1)
		local told = question(two, "heard")
		check(
			`a player who is {status} {if hears then "hears it" else "is not told"}`,
			(#told == 1) == hears,
			kindsOf(told)
		)
	end
end

-- Many noises at one point, as if each had another maker. She must hear all of them 1 stud inside the
-- radius and none 1 stud outside, wherever each was moved to.
local function places()
	Workspace:SetAttribute("NoiseDebug", false)
	stand(one, HALL)
	stand(two, HALL + Vector3.new(0, 200, 0))
	local maker = -1000000
	for _, inside in { true, false } do
		stand(chaser, HALL + Vector3.new(RADII.StayingDown, 0, 0))
		-- At her own height, so that the distance is exact.
		local ear = rootOf(chaser).Position
		local at = ear - Vector3.new(RADII.StayingDown + (if inside then -1 else 1), 0, 0)
		clearLogs()
		for _ = 1, 40 do
			maker -= 1
			NoiseService:Emit("StayingDown", at, { UserId = maker })
		end
		local told = heardBy(chaser, if inside then 40 else 1)
		if not inside then
			check("1 stud outside, the Chaser is told of none of 40", #made == 40 and #told == 0, `{#told} told`)
			continue
		end
		local good, least, most, spread = 0, math.huge, 0, 0
		local sum = Vector3.zero
		for index, entry in told do
			local noise = made[index]
			good += if noise and hidden(entry.position, noise) then 1 else 0
			local off = (entry.position - at).Magnitude
			least, most = math.min(least, off), math.max(most, off)
			sum += entry.position - at
			spread = math.max(spread, (entry.position - told[1].position).Magnitude)
		end
		check(
			"1 stud inside, she is told of all 40, never of the true place and never over 5 studs off",
			#made == 40 and #told == 40 and good == 40 and spread > 5,
			string.format(
				"%d told, %d right, %.2f to %.2f studs off, up to %.1f apart",
				#told,
				good,
				least,
				most,
				spread
			)
		)
		-- With no side favoured the average is about 0.6 studs, and over 2 once in 60,000 runs. Kept to one
		-- half of the circle it would be about 2.4.
		local mean = (sum / math.max(#told, 1)).Magnitude
		check(
			"the place she is told favours no side",
			#told == 40 and mean < 2,
			string.format("%.2f studs off on average", mean)
		)
	end
	Workspace:SetAttribute("NoiseDebug", true)
end

local function markers(): { Model }
	return (Workspace:FindFirstChild("NoiseDebug") :: Folder):GetChildren() :: any
end

local function debugView()
	Workspace:SetAttribute("NoiseDebug", true)
	for _, kind in KINDS do
		local radius = (RADII :: any)[kind]
		task.wait(4.5)
		local left = #markers()
		local at = rootOf(one).Position
		NoiseService:Emit(kind, at, one)
		task.wait(0.1)
		local drawn = markers()
		local model = drawn[1]
		local place = model and model:FindFirstChild("Place") :: BasePart?
		local reach = model and model:FindFirstChild("Reach") :: BasePart?
		local label = model and model:FindFirstChildWhichIsA("TextLabel", true)
		local text = if label then label.Text else ""
		check(
			`AC4 the debug view draws {kind}: place, kind and radius`,
			left == 0
				and #drawn == 1
				and place ~= nil
				and reach ~= nil
				and (place.Position - at).Magnitude < 0.01
				and (reach.Position - at).Magnitude < 0.01
				and math.abs(reach.Size.Y / 2 - radius) < 0.01
				and math.abs(reach.Size.Z / 2 - radius) < 0.01
				and math.abs(reach.CFrame.RightVector.Y) > 0.999
				and text == `{kind}, {radius} studs`
				and not place.CanQuery
				and not reach.CanQuery
				and not reach.CanCollide,
			`{#drawn} drawn, "{text}", {left} left from before`
		)
	end
	task.wait(4.5)
	Workspace:SetAttribute("NoiseDebug", false)
	local counted = NoiseService:Emit("TaskMistake", rootOf(one).Position, one)
	task.wait(0.1)
	check("and nothing while it is off", counted and #markers() == 0, `{#markers()} drawn`)
	Workspace:SetAttribute("NoiseDebug", true)
end

local function remotes()
	task.wait(CLEAR)
	clearLogs()
	local count = question(one, "attack", RoundState.getId())
	-- Again, as the first calls use up the limit of some remotes.
	task.wait(1.2)
	count += question(two, "attack", RoundState.getId())
	task.wait(1.5)
	local toClient = Remotes.list.NoiseMade ~= nil and Remotes.list.NoiseMade.fromClient == nil
	check(
		"edge 3, no remote makes a noise",
		count >= 10 and #calls == 0 and #made == 0 and toClient,
		`{count} calls from clients, {#calls} reached Emit, {#made} noises`
	)
end

-- Last, as it takes a player out.
local function leaver(entry: Entry)
	pickUp(two, entry)
	local part, floor = wrongLocker(entry)
	stand(two, floor)
	stand(chaser, floor + Vector3.new(8, 0, 0))
	task.wait(4.5)
	clearLogs()
	-- How long the drawing of their noise stays, however long they take to be gone.
	local folder = Workspace:FindFirstChild("NoiseDebug") :: Folder
	local drawnAt: { [Instance]: number } = {}
	local stayed = 0
	local added = folder.ChildAdded:Connect(function(model)
		drawnAt[model] = os.clock()
	end)
	local removed = folder.ChildRemoved:Connect(function(model)
		if string.find(model.Name, "TaskMistake") and drawnAt[model] then
			stayed = os.clock() - drawnAt[model]
		end
	end)
	mistake(two, entry, part)
	local at = rootOf(two).Position
	two:Kick("test")
	local left = waitFor(30, function()
		return two.Parent == nil
	end)
	-- One that was on its way when they left, as CrashService sends its noises after the step.
	local late = NoiseService:Emit("StudentCrash", at, two)
	check(
		"edge 2, a leaver's noises still count, where they were",
		left and #made == 2 and late and made[1].player == two and (made[1].position - at).Magnitude < 1,
		`left {left}, {kindsOf(made)}`
	)
	task.wait(0.1)
	local lateDrawn = false
	for _, model in markers() do
		lateDrawn = lateDrawn or string.find(model.Name, "StudentCrash") ~= nil
	end
	waitFor(6, function()
		return stayed > 0
	end)
	added:Disconnect()
	removed:Disconnect()
	check(
		"edge 2, the debug view draws both, for as long as any other",
		lateDrawn and stayed > 3.8,
		string.format("the first for %.1f s, the late one drawn: %s", stayed, tostring(lateDrawn))
	)
	local done: { any } = {}
	waitFor(12, function()
		done = question(chaser, "heard")
		return #done == 2 and not done[1].here and not done[2].here
	end)
	check(
		"edge 2, and its sound plays to the end for others",
		#done == 2 and playedOut(done[1]) and playedOut(done[2]),
		`{kindsOf(done)}, removed after {done[1] and done[1].lasted} and {done[2] and done[2].lasted} s`
	)
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	if
		not waitFor(180, function()
			local count = 0
			for _, player in Players:GetPlayers() do
				if readyPlayers[player] and player.Character then
					count += 1
				end
			end
			return count >= 3
		end)
	then
		error("Needs 3 clients")
	end
	local all = Players:GetPlayers()
	chaser, one, two = all[1], all[2], all[3]
	for _, player in all do
		-- Several test windows starting on one computer can lag by many seconds.
		local quick = 0
		waitFor(180, function()
			local asked = os.clock()
			question(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
	end

	refusedNow("Waiting")
	local entries = begin()
	local attributes = 0
	for _ in (one.Character :: Model):GetAttributes() do
		attributes += 1
	end
	kinds(entries[1])
	repeats(entries[1])
	for _ in (one.Character :: Model):GetAttributes() do
		attributes -= 1
	end
	check("no attribute is added to the character", attributes == 0, `{-attributes} more`)
	finish()
	entries = begin()
	hearing()
	places()
	finish()
	entries = begin()
	debugView()
	remotes()
	leaver(entries[1])
	finish()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE {passed} passed, {failed} failed`)
