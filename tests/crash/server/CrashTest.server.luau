-- Test only, built by crash.project.json and never published. Drives real clients into walls and
-- into each other in the movement gym, and prints PASS and FAIL lines, judged by the server's own
-- record of each step and by what the players' screens showed. No key is needed.
--
-- The drops section checks hard falls. To run some sections only, set the CrashTestOnly attribute on
-- Workspace to their names before Play, as printed after ---, with commas between. The engine drops
-- an attribute set before Play that is longer than 50 characters.
--
-- A plain Play checks the walls. The rest needs a multiplayer test with 3 players:
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
-- With 2, only the checks that need a third player are skipped. Run it again with the inbound and
-- outbound minimum delay in Studio's NetworkSettings at 75 ms each, and set them back to 0 after.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local CrashBot = require(ReplicatedStorage:WaitForChild("CrashBot") :: ModuleScript) :: any
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local Crash = require(ReplicatedStorage.Shared.Movement.Crash)
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local Sprint = require(ReplicatedStorage.Shared.Movement.Sprint)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local NoiseService = require(Services:WaitForChild("NoiseService") :: ModuleScript) :: any
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local PureCrash = require(script.Parent:WaitForChild("PureCrash") :: ModuleScript) :: any

local FALL = GameConfig.Fall
local NORTH, SOUTH = Vector3.new(0, 0, -1), Vector3.new(0, 0, 1)
local EAST, WEST = Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0)
local LANE_X = 4.5 -- the gym's clear lane
local START_Z = 40
local WALL_Z = -12
local STAIR_X = -30
local BAR_X, BAR_Z = 19, -20 -- the gym's low gap

local passed, failed = 0, 0

local function say(text: string)
	print(`[CrashTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

HoldBot.start()
CrashBot.start()

local ask = Instance.new("RemoteFunction")
ask.Name = "CrashTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "CrashTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	if not table.find(readyPlayers, player) then
		table.insert(readyPlayers, player)
	end
end)

local noises: { { kind: string, player: Player, t: number, position: Vector3, counted: boolean } } = {}
-- Every call, also one that comes too soon after another to count. tests/noise checks which count.
NoiseService.observer = function(kind: string, position: Vector3, player: Player, counted: boolean)
	table.insert(noises, { kind = kind, player = player, t = time(), position = position, counted = counted })
end

local logs: { [Player]: { any } } = {}

local function characterOf(player: Player): (Model, Humanoid, BasePart)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		error(`{player.Name} has no body. Did they fall off the floor?`)
	end
	return character, humanoid, root
end

local function hasBody(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil
		and humanoid.Health > 0
		and character ~= nil
		and character:FindFirstChild("HumanoidRootPart") ~= nil
		and character:IsDescendantOf(Workspace)
end

-- The body each player had when the test last looked. Nobody may die or spawn again in this test.
local known: { [Player]: Model } = {}

-- Someone who died in one check comes back for the next, so that one fault doesn't fail everything after.
-- It is a fault all the same.
local function waitForBody(player: Player)
	local before = known[player]
	if hasBody(player) and (before == nil or player.Character == before) then
		known[player] = player.Character :: Model
		return
	end
	check(`{player.Name} keeps their body`, false, "it was lost since the last check began")
	local deadline = os.clock() + 15
	while true do
		if hasBody(player) then
			local _, _, root = characterOf(player)
			if not root.Anchored then
				known[player] = player.Character :: Model
				return
			end
		end
		if os.clock() > deadline then
			error(`{player.Name} didn't spawn again in 15 s`)
		end
		RunService.Heartbeat:Wait()
	end
end

-- A runner goes on until the test stops them, which takes longer with a slow connection. This stops
-- anyone who heads out over the edge of the floor, from any route. Only a check that says so in advance
-- may come that far.
local EDGE = 8 -- studs
local edgeExpected = false
RunService.Heartbeat:Connect(function()
	local floor = Workspace:FindFirstChild("Baseplate")
	if not floor or not floor:IsA("BasePart") then
		return
	end
	for _, player in Players:GetPlayers() do
		local way = player:GetAttribute("TestWalk")
		if typeof(way) ~= "Vector3" or not hasBody(player) then
			continue
		end
		local _, _, root = characterOf(player)
		local out = root.Position - floor.Position
		local overX = math.abs(out.X) > floor.Size.X / 2 - EDGE and out.X * way.X > 0
		local overZ = math.abs(out.Z) > floor.Size.Z / 2 - EDGE and out.Z * way.Z > 0
		if overX or overZ then
			player:SetAttribute("TestWalk", nil)
			local where = string.format("stopped at the edge, z %.1f", root.Position.Z)
			if edgeExpected then
				say(`NOTE {player.Name} {where}, as this check allows`)
			else
				check(`{player.Name} stays on the floor`, false, where)
			end
		end
	end
end)

local function zOf(player: Player): number
	local _, _, root = characterOf(player)
	return root.Position.Z
end

-- Runs once each step before the movement step, for a test that has to set up one exact step.
local beforeStep: (() -> ())? = nil
RunService:BindToAnimation(function()
	if beforeStep then
		beforeStep()
	end
end, Enum.StepFrequency.Hz60, 2998)

-- After the movement step and the crash check.
RunService:BindToAnimation(function()
	for player, log in logs do
		if not player.Character or not player.Character:FindFirstChild("HumanoidRootPart") then
			continue
		end
		local character, humanoid, root = characterOf(player)
		local velocity = root.AssemblyLinearVelocity
		local sink = root:FindFirstChild("WallRunSink") :: any
		local body = character:FindFirstChild(LowBody.BODY_NAME) :: BasePart?
		table.insert(log, {
			t = time(),
			down = Knockdown.isDown(character),
			by = Knockdown.cause(character),
			walk = humanoid.WalkSpeed,
			jump = humanoid.JumpHeight,
			gain = character:GetAttribute("SprintGain") or 0,
			speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
			position = root.Position,
			air = Sprint.inAir(humanoid:GetState()),
			state = humanoid:GetState().Name,
			sliding = character:GetAttribute("Sliding") == true,
			low = character:GetAttribute("SlideLow") == true,
			onWall = character:GetAttribute("WallRunning") == true,
			sink = sink ~= nil and sink.Enabled,
			fall = -velocity.Y,
			velocity = Vector3.new(velocity.X, 0, velocity.Z),
			radius = if body then body.Size.Z / 2 else GameConfig.Body.Diameter / 2,
			status = PlayerState.getStatus(player),
			counted = root:GetAttribute("FallTop"),
			lift = root:GetAttribute("FallLift"),
		})
	end
end, Enum.StepFrequency.Hz60, 3005)

local function solid(name: string, frame: CFrame, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = frame
	part.Parent = Workspace:FindFirstChild("Map")
	return part
end

-- A wall across the lane, turned this many degrees from head-on.
local function wallAt(degrees: number): Part
	local frame = CFrame.new(LANE_X, 5, WALL_Z) * CFrame.Angles(0, math.rad(degrees), 0)
	return solid("CrashTestWall", frame, Vector3.new(40, 10, 2))
end

type Partner = { name: string, fresh: boolean, since: number? }
type Knock = {
	player: Player,
	t: number,
	position: Vector3,
	by: string,
	partners: { Partner },
	upSince: number?, -- since standing up from the fall before, below 0 if still down
}

-- Every fall since the last record(), and who the server saw meet on that very step. When a pair last
-- crashed is kept here as well, apart from CrashService's own table, to judge that by.
local knocks: { Knock } = {}
local pairsAt: { [string]: number } = {}
local lastUntil: { [Player]: number } = {}

-- On the same step as the crash check and after it, so the positions and speeds are the ones it judged.
RunService:BindToAnimation(function()
	local now = time()
	local met: { [Player]: { Partner } } = {}
	local able: { { player: Player, body: any } } = {}
	for _, player in Players:GetPlayers() do
		met[player] = {}
		if hasBody(player) then
			local character, _, root = characterOf(player)
			if CrashState.canCrash(player, root, now) then
				table.insert(able, { player = player, body = CrashState.body(player, character, root, now) })
			end
		end
	end
	for index, one in able do
		for other = index + 1, #able do
			local two = able[other]
			if Crash.haveMet(one.body, two.body) then
				local key = Crash.pairKey(one.player.UserId, two.player.UserId)
				local last = pairsAt[key]
				local since = if last then now - last else nil
				local fresh = since == nil or since >= FALL.PairCooldown - 1e-6
				if fresh then
					pairsAt[key] = now
				end
				table.insert(met[one.player], { name = two.player.Name, fresh = fresh, since = since })
				table.insert(met[two.player], { name = one.player.Name, fresh = fresh, since = since })
			end
		end
	end
	for player, partners in met do
		if not hasBody(player) then
			continue
		end
		local character, _, root = characterOf(player)
		-- By the time it ends and not by whether they are down, so that a fall on the step on which the one
		-- before ended counts too.
		local untilTime, before = Knockdown.untilTime(character), lastUntil[player]
		if untilTime >= 0 and untilTime ~= before then
			lastUntil[player] = untilTime
			table.insert(knocks, {
				player = player,
				t = now,
				position = root.Position,
				by = Knockdown.cause(character),
				partners = partners,
				upSince = if before then now - before else nil,
			})
		end
	end
end, Enum.StepFrequency.Hz60, 3006)

-- Whether the rule allows a fall between Students: only after getting up from the one before, and only
-- with someone the player hadn't crashed with in the last 3 s.
local function isAllowed(knock: Knock): boolean
	if knock.by ~= "Student" or (knock.upSince ~= nil and knock.upSince < -1e-3) then
		return false
	end
	for _, partner in knock.partners do
		if partner.fresh then
			return true
		end
	end
	return false
end

-- Prints each fall since the last record(). Returns how many the rule doesn't allow, and each one's count.
local function sayKnocks(name: string, players: { Player }): (number, { number })
	local broken, counts = 0, table.create(#players, 0)
	local first = if knocks[1] then knocks[1].t else 0
	for _, knock in knocks do
		local at = table.find(players, knock.player)
		if at then
			counts[at] += 1
		end
		local ok = isAllowed(knock)
		broken += if ok then 0 else 1
		local with = {}
		for _, partner in knock.partners do
			local since = if partner.since
				then string.format("%.2f s after their last", partner.since)
				else "their first"
			table.insert(with, `{partner.name} ({since}{if partner.fresh then "" else ", too soon"})`)
		end
		say(
			string.format(
				"KNOCK %s: %s at %.2f s, x %.1f z %.1f, by %s, met %s%s%s",
				name,
				knock.player.Name,
				knock.t - first,
				knock.position.X,
				knock.position.Z,
				knock.by,
				if #with > 0 then table.concat(with, " and ") else "nobody",
				if knock.upSince then string.format(", %.2f s after getting up", knock.upSince) else "",
				if ok then "" else " (breaks the rule)"
			)
		)
	end
	return broken, counts
end

local function stand(player: Player, x: number, z: number, way: Vector3)
	local character, humanoid, root = characterOf(player)
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(CFrame.lookAlong(Vector3.new(x, root.Size.Y / 2 + humanoid.HipHeight + 0.1, z), way))
end

-- Waits for the player's view to face this way. A screen that is off, or a window that isn't drawn, never
-- turns it, and then nothing that follows would test anything: nobody sprints backwards.
local function waitForView(player: Player, way: Vector3)
	local wanted = math.atan2(-way.X, -way.Z)
	local deadline = os.clock() + 10
	while true do
		local yaw = Authority.viewYaw(player)
		if yaw and math.abs(math.atan2(math.sin(yaw - wanted), math.cos(yaw - wanted))) < math.rad(5) then
			return
		end
		if os.clock() > deadline then
			error(`INVALID RUN: {player.Name}'s view doesn't turn. Is the computer's screen on?`)
		end
		RunService.Heartbeat:Wait()
	end
end

-- Stands a player still, with a full stamina bar.
local function place(player: Player, role: string, x: number, z: number, way: Vector3)
	player:SetAttribute("TestWalk", nil)
	edgeExpected = false
	waitForBody(player)
	ask:InvokeClient(player, "sprint", false)
	ask:InvokeClient(player, "slide", false)
	ask:InvokeClient(player, "face", math.deg(math.atan2(-way.X, -way.Z)))
	PlayerState.setRole(player, "None")
	PlayerState.setStatus(player, "Alive")
	task.wait(0.2)
	PlayerState.setRole(player, role)
	-- Only a chase lets the Chaser run.
	characterOf(player):SetAttribute("SpottedChase", role == "Chaser")
	stand(player, x, z, way)
	waitForView(player, way)
end

local function go(player: Player, way: Vector3?, sprint: boolean)
	ask:InvokeClient(player, "sprint", sprint)
	player:SetAttribute("TestWalk", way)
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

local function isDown(player: Player): boolean
	return player.Character ~= nil and Knockdown.isDown(player.Character)
end

local function record(players: { Player })
	table.clear(noises)
	table.clear(knocks)
	for _, player in players do
		logs[player] = {}
	end
end

local function finish(players: { Player }): { { any } }
	local taken = {}
	for _, player in players do
		table.insert(taken, logs[player])
		logs[player] = nil
		go(player, nil, false)
		ask:InvokeClient(player, "slide", false)
	end
	return taken
end

local function topSpeed(log: { any }): number
	local most = 0
	for _, entry in log do
		most = math.max(most, entry.speed)
	end
	return most
end

local function fallsIn(log: { any }): number
	local count = 0
	for index = 2, #log do
		count += if log[index].down and not log[index - 1].down then 1 else 0
	end
	return count
end

-- How long the movement step held the first fall still, and the walking speed it then gave.
local function stillFor(log: { any }): (number, number)
	local first: any = nil
	for index = 2, #log do
		local entry = log[index]
		if not first and entry.down then
			first = entry
		elseif first and not entry.down and entry.walk > 0 then
			return entry.t - first.t, entry.walk
		end
	end
	return -1, -1
end

-- The top speed before the first fall, and before the push of the crash itself.
local function speedBefore(log: { any }): number
	local most = 0
	for index, entry in log do
		if entry.down then
			break
		end
		local later = log[index + 3]
		if later and not later.down then
			most = math.max(most, entry.speed)
		end
	end
	return most
end

local function countNoises(kind: string, player: Player?): number
	local count = 0
	for _, noise in noises do
		count += if noise.kind == kind and (not player or noise.player == player) then 1 else 0
	end
	return count
end

type Route = {
	role: string?,
	x: number?,
	z: number?,
	way: Vector3?,
	walk: boolean?,
	seconds: number,
	slideAt: number?, -- the z to press slide at
	jumpAt: number?, -- the z to jump at. It then goes on for 1.5 s at least
}

local function jump(player: Player)
	player:SetAttribute("TestJump", ((player:GetAttribute("TestJump") or 0) :: any) + 1)
end

-- One player runs at whatever is there.
local function run(player: Player, route: Route): { any }
	local way = route.way or NORTH
	place(player, route.role or "Student", route.x or LANE_X, route.z or START_Z, way)
	task.wait(FALL.SpawnProtection)
	record({ player })
	local began = os.clock()
	go(player, way, not route.walk)
	for _, press in { { route.slideAt, "slide" }, { route.jumpAt, "jump" } } do
		local at = press[1] :: number?
		if not at then
			continue
		end
		waitFor(6, function()
			return (zOf(player) - at) * way.Z >= 0
		end)
		if press[2] == "slide" then
			ask:InvokeClient(player, "slide", true)
		else
			jump(player)
		end
	end
	task.wait(math.max(if route.jumpAt then 1.5 else 0, route.seconds - (os.clock() - began)))
	return finish({ player })[1]
end

-- How many times a screen showed its player going down.
local function shownFalls(samples: { any }): number
	local count, before = 0, false
	for _, sample in samples do
		if sample.down and not before then
			count += 1
		end
		before = sample.down
	end
	return count
end

local function checkView(samples: { any })
	local began: any, ended: any = nil, nil
	local lowest, downBy, roll, off = math.huge, -1, 0, math.huge
	for _, sample in samples do
		if sample.down then
			began = began or sample
			lowest = math.min(lowest, sample.eye)
			roll = math.max(roll, math.abs(sample.roll))
			if downBy < 0 and sample.eye <= GameConfig.View.GroundEyeHeight + 0.15 then
				downBy = sample.clock - began.clock
			end
		elseif began and not ended then
			ended = sample
			off = math.abs(sample.eye - GameConfig.View.StandEyeHeight)
		end
	end
	check(
		"the view drops to 1.5 studs in 0.2 s",
		downBy >= 0 and downBy <= 0.25 and lowest > 1.35 and lowest < 1.6,
		string.format("%.2f s, lowest %.2f", downBy, lowest)
	)
	check(
		"AC4 the view is level when movement returns",
		ended ~= nil and off < 0.25,
		string.format("%.2f studs off, %.2f s shown", off, if ended then ended.clock - began.clock else -1)
	)
	check("the view never rolls", began ~= nil and roll < 0.1, string.format("%.3f degrees at most", roll))
	check("the screen shows one fall", shownFalls(samples) == 1, `{shownFalls(samples)} falls`)
end

local function straight(player: Player)
	local wall = wallAt(0)
	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	ask:InvokeClient(player, "record")
	record({ player })
	go(player, NORTH, true)
	local fell = waitFor(6, function()
		return isDown(player)
	end)
	-- Sprint stays held. A new slide press, and a look around.
	task.wait(0.4)
	ask:InvokeClient(player, "slide", true)
	ask:InvokeClient(player, "face", 90)
	task.wait(0.5)
	local _, _, root = characterOf(player)
	local turned = math.deg(math.atan2(-root.CFrame.RightVector.Z, root.CFrame.RightVector.X))
	ask:InvokeClient(player, "face", 0)
	task.wait(1.5)
	local log = finish({ player })[1]
	local shown = ask:InvokeClient(player, "samples")
	wall:Destroy()

	local still, walk = stillFor(log)
	check(
		"AC1 sprinting straight into a wall knocks down",
		fell and fallsIn(log) == 1 and log[#log].by == "Wall",
		string.format("%d falls, top speed %.1f, %d rollbacks", fallsIn(log), topSpeed(log), shown.rollbacks)
	)
	check(
		"AC4 movement returns after 1.45 to 1.55 s",
		still >= 1.45 and still <= 1.55,
		string.format("%.3f s on the simulation clock", still)
	)
	check(
		"movement starts from walking speed",
		walk >= GameConfig.Student.WalkSpeed and walk < GameConfig.Student.WalkSpeed + 0.5,
		string.format("%.2f", walk)
	)
	local slid, jumped, gain, moved, from = false, false, 0, 0, nil :: Vector3?
	for _, entry in log do
		slid = slid or entry.sliding
		-- The first entry is the step that fell, for a crash found after the movement step.
		if entry.down then
			local at = from or entry.position
			from = at
			jumped = jumped or entry.jump > 0
			gain = math.max(gain, entry.gain)
			moved = math.max(moved, (entry.position - at).Magnitude)
		end
	end
	check(
		"no moving, sprinting, sliding or jumping while down, with the keys held",
		not slid and not jumped and gain == 0 and moved < 1,
		string.format("moved %.2f, gain %.2f, slid %s, may jump %s", moved, gain, tostring(slid), tostring(jumped))
	)
	check("may look around while down", math.abs(turned - 90) < 3, string.format("body turned to %.0f", turned))
	check(
		"StudentCrash once, StayingDown every 1 s",
		countNoises("StudentCrash") == 1 and countNoises("StayingDown") == 1,
		`{countNoises("StudentCrash")} and {countNoises("StayingDown")}`
	)
	local crash, staying = noises[1], noises[2]
	check(
		"a real crash makes noises that count",
		crash ~= nil and crash.counted and staying ~= nil and staying.counted,
		`{#noises} noises`
	)
	check(
		"the noises are 1 s apart, at the Student",
		crash ~= nil
			and staying ~= nil
			and math.abs(staying.t - crash.t - GameConfig.Noise.StayingDownRepeat) < 0.1
			and (crash.position - (from or Vector3.zero)).Magnitude < 1,
		if staying then string.format("%.2f s", staying.t - crash.t) else "missing"
	)

	checkView(shown.samples)
	local shake, reduced = ask:InvokeClient(player, "shake", false), ask:InvokeClient(player, "shake", true)
	check(
		"the shake is at most 0.1 studs, and none with reduced motion",
		shake > 0.02 and shake <= GameConfig.View.ShakeMax and reduced == 0,
		string.format("%.3f and %.3f", shake, reduced)
	)
	check("a wall makes no bump sound", ask:InvokeClient(player, "bumps") == 0, "none")
end

local function judge(name: string, log: { any }, falls: number, more: boolean?, detail: string?)
	check(
		name,
		fallsIn(log) == falls and more ~= false,
		string.format("%d falls, top speed %.1f%s", fallsIn(log), topSpeed(log), detail or "")
	)
end

-- Whether a runner who jumped at the straight wall was fast and off the floor when they reached it, and
-- was stopped by it, so that a jump that never came, or went over the wall, can't pass for one.
local function metInAir(log: { any }): (boolean, string)
	local floor, highest = log[1].position.Y, -math.huge
	-- The front of the body this close to the wall's face.
	local reach = WALL_Z + 1 + GameConfig.Body.Diameter / 2 + 0.3
	for index, entry in log do
		highest = math.max(highest, entry.position.Y - floor)
		if entry.position.Z > reach or index == 1 then
			continue
		end
		local before, speeds, slowest = log[index - 1], {}, math.huge
		for step = index - 1, math.min(index + 4, #log) do
			table.insert(speeds, string.format("%.0f", log[step].speed))
			slowest = math.min(slowest, log[step].speed)
		end
		local up = entry.position.Y - floor
		return entry.air and up > 1 and before.speed > 22 and slowest < 12,
			string.format(
				", reached the wall %.1f studs up, in the air: %s, jumped to %.1f, speeds %s",
				up,
				tostring(entry.air),
				highest,
				table.concat(speeds, " ")
			)
	end
	return false, string.format(", never reached the wall: z %.1f, jumped to %.1f", log[#log].position.Z, highest)
end

local function angles(player: Player)
	for _, case in { { 45, 0 }, { -45, 0 }, { 34, 0 }, { 26, 1 }, { -26, 1 } } do
		local wall = wallAt(case[1])
		local log = run(player, { seconds = 3 })
		wall:Destroy()
		local name = `AC1 a wall at {case[1]} degrees {if case[2] == 1 then "knocks down" else "does not"}`
		judge(name, log, case[2], topSpeed(log) > 22)
	end

	local wall = wallAt(0)
	judge("walking into a wall does nothing", run(player, { walk = true, seconds = 4.5 }), 0)
	local log = run(player, { role = "Chaser", seconds = 3.5 })
	judge("the Chaser does not fall", log, 0, topSpeed(log) > 22)

	-- 9 studs before a wall too high to jump over: well off the floor when the body arrives.
	wall:Destroy()
	wall = solid("CrashTestWall", CFrame.new(LANE_X, 15, WALL_Z), Vector3.new(40, 30, 2))
	log = run(player, { jumpAt = WALL_Z + 1 + 9, seconds = 3.5 })
	local met, how = metInAir(log)
	judge("a wall met in the air does nothing", log, 0, met, how)
	wall:Destroy()
end

local function shapes(player: Player)
	-- Up the gym's stairs from the north, and down the ramp behind them.
	local log = run(player, { x = STAIR_X, z = -165, way = SOUTH, seconds = 3.2 })
	local highest = -math.huge
	for _, entry in log do
		highest = math.max(highest, entry.position.Y)
	end
	judge("sprinting up stairs does nothing", log, 0, highest > 9, string.format(", up to %.1f", highest))

	-- Two walls that meet in front of the runner, 45 degrees each.
	local turn = math.rad(45)
	local corner = CFrame.new(LANE_X, 5, WALL_Z)
	local left =
		solid("CrashTestLeft", corner * CFrame.Angles(0, turn, 0) * CFrame.new(-10, 0, 0), Vector3.new(24, 10, 1))
	local right =
		solid("CrashTestRight", corner * CFrame.Angles(0, -turn, 0) * CFrame.new(10, 0, 0), Vector3.new(24, 10, 1))
	log = run(player, { seconds = 3 })
	left:Destroy()
	right:Destroy()
	judge("an inside corner of two 45 degree walls does nothing", log, 0, topSpeed(log) > 22)

	-- A door 5 studs wide, met in the middle, brushing its frame, and head-on beside it.
	for _, case in
		{ { 0, 0, "through a door" }, { 1.8, 0, "brushing a door frame" }, { 4.5, 1, "into the wall beside a door" } }
	do
		local offset = case[1] :: number
		local pillars = {}
		for _, side in { -1, 1 } do
			local x = LANE_X + offset + side * 7.5
			table.insert(pillars, solid("CrashTestDoor", CFrame.new(x, 5, WALL_Z), Vector3.new(10, 10, 1)))
		end
		log = run(player, { seconds = 3 })
		for _, pillar in pillars do
			pillar:Destroy()
		end
		local last = log[#log].position.Z
		local through = last < WALL_Z - 2
		judge(
			`{case[3]} {if case[2] == 1 then "knocks down" else "does nothing"}`,
			log,
			case[2] :: number,
			through == (case[2] == 0),
			string.format(", ended at z %.1f", last)
		)
	end

	log = run(player, { x = BAR_X, seconds = 3.5 })
	judge("upright into the top of a low gap knocks down", log, 1)
	log = run(player, { x = BAR_X, slideAt = BAR_Z + 9, seconds = 3.5 })
	judge("sliding under a low gap does nothing", log, 0, log[#log].position.Z < BAR_Z)
end

-- The wall runs of KAN-52 beside crashes.
local function wallRuns(player: Player)
	local function runnable(frame: CFrame, size: Vector3): Part
		local part = solid("CrashTestRunnable", frame, size)
		part:AddTag("WallRunnable")
		return part
	end
	local function onWall(log: { any }): number
		local count = 0
		for _, entry in log do
			count += if entry.onWall then 1 else 0
		end
		return count
	end
	-- One on each side, so that another run could start after the first.
	local sides = {}
	for _, side in { -1, 1 } do
		table.insert(sides, runnable(CFrame.new(LANE_X + side * 2.6, 10, -60), Vector3.new(2, 20, 60)))
	end
	local log = run(player, { jumpAt = -26, seconds = 5.5 })
	judge("running along a wall is no crash", log, 0, onWall(log) > 20, `, {onWall(log)} steps on it`)

	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	record({ player })
	go(player, NORTH, true)
	waitFor(6, function()
		return zOf(player) < -26
	end)
	jump(player)
	local character = characterOf(player)
	local ran = waitFor(2, function()
		return character:GetAttribute("WallRunning") == true
	end)
	task.wait(0.3)
	-- As CrashService does when another Student is met.
	CrashState.knock(character, "Student", time())
	task.wait(0.5)
	local lean = ask:InvokeClient(player, "lean")
	task.wait(FALL.KnockdownTime)
	log = finish({ player })[1]
	for _, part in sides do
		part:Destroy()
	end
	local steps, still, fastest = 0, 0, 0
	for _, entry in log do
		if entry.down then
			steps += 1
			-- The first is the step the crash was found on. The run ends on the next.
			still += if steps > 1 and (entry.onWall or entry.sink) then 1 else 0
			fastest = math.max(fastest, entry.fall)
		end
	end
	check(
		"a fall ends a wall run, and none starts while down",
		ran and steps > 60 and still <= 1,
		`ran: {ran}, {still} of {steps} steps down still on a wall or held up`
	)
	check(
		"and full gravity is back",
		fastest > GameConfig.Wall.SinkSpeed + 4,
		string.format("fell at up to %.1f", fastest)
	)
	check("and the view's lean is gone", lean == 0, string.format("%.1f degrees after 0.5 s", lean))
	check("and the body stands up on the floor", not log[#log].low and not log[#log].air, `low: {log[#log].low}`)

	local wall = runnable(CFrame.new(LANE_X, 10, WALL_Z) * CFrame.Angles(0, math.rad(45), 0), Vector3.new(40, 20, 2))
	log = run(player, { jumpAt = WALL_Z + 11, seconds = 4 })
	wall:Destroy()
	judge("jumping at a runnable wall at 45 degrees is no crash", log, 0, nil, `, {onWall(log)} steps on it`)
	wall = runnable(CFrame.new(LANE_X, 10, WALL_Z), Vector3.new(40, 20, 2))
	log = run(player, { jumpAt = WALL_Z + 10, seconds = 4 })
	wall:Destroy()
	local met, how = metInAir(log)
	judge("jumping straight at a runnable wall is no crash", log, 0, met, how)
end

local function slides(player: Player)
	local wall = wallAt(0)
	local log = run(player, { slideAt = 2, seconds = 5.5 })
	wall:Destroy()
	local slid = false
	for _, entry in log do
		slid = slid or entry.sliding
	end
	judge("AC1 sliding into a wall knocks down", log, 1, slid, `, slid: {slid}`)
	check("stands up after it", not log[#log].low, `low: {log[#log].low}`)

	-- Into a wall under a ceiling too low to stand under, then out again.
	local lid = solid("CrashTestLid", CFrame.new(LANE_X, GameConfig.Slide.GapHeight + 1, -4), Vector3.new(10, 2, 14))
	wall = wallAt(0)
	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	ask:InvokeClient(player, "record")
	record({ player })
	go(player, NORTH, true)
	-- Early enough that it is low before the ceiling, which begins at z 3, with a slow connection too.
	waitFor(6, function()
		return zOf(player) < 12
	end)
	ask:InvokeClient(player, "slide", true)
	waitFor(3, function()
		return isDown(player)
	end)
	task.wait(FALL.KnockdownTime + 0.3)
	local lowUnder, zUnder = characterOf(player):GetAttribute("SlideLow") == true, zOf(player)
	ask:InvokeClient(player, "face", 180)
	go(player, SOUTH, false)
	task.wait(2)
	log = finish({ player })[1]
	local shown = ask:InvokeClient(player, "samples")
	lid:Destroy()
	wall:Destroy()
	local highest = -math.huge
	for _, sample in shown.samples do
		if sample.down then
			-- The view may still be on its way down in the first frames.
			highest = if highest == -math.huge then 0 else math.max(highest, sample.eye)
		end
	end
	judge(
		"a crash under a low ceiling stays low",
		log,
		1,
		lowUnder and zUnder < 3 and highest < GameConfig.Slide.GapHeight,
		string.format(", low %s at z %.1f, eye at most %.2f", tostring(lowUnder), zUnder, highest)
	)
	local last = log[#log]
	check(
		"and can walk out and stand",
		not last.low and last.position.Z > 5,
		string.format("low %s at z %.1f", tostring(last.low), last.position.Z)
	)
end

local function refusals(player: Player)
	local wall = wallAt(0)
	place(player, "Student", LANE_X, WALL_Z + 27, NORTH)
	task.wait(1)
	record({ player })
	-- As if the character had only just been set free.
	local _, _, body = characterOf(player)
	body:SetAttribute("CrashFreeSince", time())
	go(player, NORTH, true)
	task.wait(1.9)
	local log = finish({ player })[1]
	local reached = log[#log].position.Z
	judge(
		"nothing in the first 2 s after spawning",
		log,
		0,
		topSpeed(log) >= 22 and reached < WALL_Z + 3,
		string.format(", reached z %.1f", reached)
	)

	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	record({ player })
	go(player, NORTH, true)
	waitFor(6, function()
		return isDown(player)
	end)
	task.wait(0.3)
	PlayerState.setStatus(player, "Grabbed")
	task.wait(0.1)
	local after = isDown(player)
	task.wait(0.4)
	-- Let go while the knockdown would still have lasted.
	PlayerState.setStatus(player, "Alive")
	task.wait(0.1)
	local again = isDown(player)
	local _, humanoid = characterOf(player)
	local walk = humanoid.WalkSpeed
	task.wait(1)
	log = finish({ player })[1]
	wall:Destroy()
	judge(
		"a grab ends a knockdown for good",
		log,
		1,
		not after and not again and walk > 0 and countNoises("StayingDown") == 0,
		`, down after the grab: {after}, after she let go: {again}`
	)
end

-- Hard falls, from the gym's ledges and from blocks of its own.
local function drops(player: Player)
	local HARD = FALL.HardDropHeight
	local function putOn(x: number, z: number, top: number, way: Vector3)
		local character, humanoid, root = characterOf(player)
		root.AssemblyLinearVelocity = Vector3.zero
		local above = root.Size.Y / 2 + humanoid.HipHeight + 0.1
		character:PivotTo(CFrame.lookAlong(Vector3.new(x, top + above, z), way))
	end
	-- Walks off from this height. Returns the record, and whether the body started up there and came down.
	local function walkOff(role: string, x: number, z: number, top: number, way: Vector3, fresh: boolean?)
		place(player, role, LANE_X, START_Z, way)
		task.wait(FALL.SpawnProtection)
		putOn(x, z, top, way)
		task.wait(0.5)
		record({ player })
		if fresh then
			-- As if the character had only just been set free.
			local _, _, root = characterOf(player)
			root:SetAttribute("CrashFreeSince", time())
		end
		go(player, way, false)
		task.wait(1.3)
		go(player, nil, false)
		task.wait(0.4)
		local log = finish({ player })[1]
		return log, log[1].position.Y - log[#log].position.Y > top - 1
	end

	-- The gym's ledges, whose drop is to the east. Walked, as a jump adds 7.2.
	for _, case in { { 12, -25, 0 }, { 18, -45, 1 } } do
		local good, how = 0, {}
		for _ = 1, 5 do
			local log, fell = walkOff("Student", -57, case[2], case[1], EAST)
			local falls = fallsIn(log)
			local ok = fell
				and falls == case[3]
				and (case[3] == 0 or log[#log].by == "Fall")
				and countNoises("HardFall", player) == case[3]
				and countNoises("StudentCrash", player) == 0
			good += if ok then 1 else 0
			table.insert(how, `{falls}`)
		end
		check(
			`AC3 a {case[1]} drop {if case[3] == 1 then "knocks down" else "is safe"}`,
			good == 5,
			`{good} of 5, falls {table.concat(how, ", ")}`
		)
	end

	local block = solid("CrashTestBlock", CFrame.new(LANE_X, 8, -40), Vector3.new(8, 16, 8))
	local log, fell = walkOff("Student", LANE_X, -40, 16, NORTH)
	judge("a 16 drop knocks down", log, 1, fell and countNoises("HardFall", player) == 1, `, {HARD} is hard`)
	log, fell = walkOff("Chaser", LANE_X, -40, 16, NORTH)
	judge("the Chaser lands a 16 drop and does not fall", log, 0, fell and #noises == 0)
	block:Destroy()
	log, fell = walkOff("Chaser", -57, -45, 18, EAST)
	judge("the Chaser lands an 18 drop and does not fall", log, 0, fell and #noises == 0)
	log, fell = walkOff("Student", -57, -45, 18, EAST, true)
	judge("no hard fall in the 2 s after spawning", log, 0, fell)

	-- A wall right beside where the body comes down.
	local side = solid("CrashTestSide", CFrame.new(-48, 10, -45 + 2.4), Vector3.new(12, 20, 2))
	log, fell = walkOff("Student", -57, -45, 18, EAST)
	side:Destroy()
	judge("landing beside a wall from 18 knocks down", log, 1, fell and log[#log].by == "Fall")

	-- Up the ramp and down the stairs, and the other way.
	for _, case in { { "down the stairs", -70, NORTH }, { "up the stairs and down the ramp", -165, SOUTH } } do
		log = run(player, { x = STAIR_X, z = case[2], way = case[3], seconds = 3.2 })
		local highest = -math.huge
		for _, entry in log do
			highest = math.max(highest, entry.position.Y)
		end
		judge(`sprinting {case[1]} is no hard fall`, log, 0, highest > 9, string.format(", up to %.1f", highest))
	end

	-- The highest the feet really were and the highest that counted, both above the gym's floor, and
	-- the lift left out.
	local function peaks(log: { any }): (string, number)
		local _, humanoid, root = characterOf(player)
		local above = root.Size.Y / 2 + humanoid.HipHeight
		local real, counted, lift = -math.huge, -math.huge, 0
		for _, entry in log do
			real = math.max(real, entry.position.Y - above)
			counted = math.max(counted, entry.counted or -math.huge)
			lift = math.max(lift, entry.lift or 0)
		end
		return string.format(", real peak %.2f, counted %.2f, lift %.2f", real, counted, lift), real
	end

	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	record({ player })
	jump(player)
	task.wait(1.5)
	log = finish({ player })[1]
	local how, real = peaks(log)
	judge("a jump on the flat is safe", log, 0, real > 5 and not log[#log].air, how)

	place(player, "Student", LANE_X, START_Z, EAST)
	task.wait(FALL.SpawnProtection)
	putOn(-57, -25, 12, EAST)
	task.wait(0.5)
	record({ player })
	go(player, EAST, false)
	waitFor(2, function()
		local _, _, body = characterOf(player)
		return body.Position.X >= -56
	end)
	jump(player)
	task.wait(1.3)
	go(player, nil, false)
	task.wait(0.4)
	log = finish({ player })[1]
	how, real = peaks(log)
	judge("a jump off the 12 ledge knocks down", log, 1, real > 17 and log[#log].by == "Fall", how)

	-- A jump and a wall jump from the floor, which has to stay under the height. The second is pressed as
	-- the run starts, near the top of the jump, which is the highest that one wall jump can reach.
	for _, case in { { "a jump and one wall jump are safe", 0.15 }, { "and pressed as the run starts", 0 } } do
		local sides = {}
		for _, at in { -1, 1 } do
			local part = solid("CrashTestRunnable", CFrame.new(LANE_X + at * 7, 20, -60), Vector3.new(2, 40, 80))
			part:AddTag("WallRunnable")
			table.insert(sides, part)
		end
		-- One wall is 1.6 from the runner's line.
		place(player, "Student", LANE_X + 4.4, START_Z, NORTH)
		task.wait(FALL.SpawnProtection)
		record({ player })
		go(player, NORTH, true)
		waitFor(6, function()
			return zOf(player) < -26
		end)
		jump(player)
		local character, _, root = characterOf(player)
		local ran = waitFor(2, function()
			return character:GetAttribute("WallRunning") == true
		end)
		if case[2] > 0 then
			task.wait(case[2])
		end
		ask:InvokeClient(player, "jumpKey", true)
		local jumped = waitFor(1, function()
			return root:GetAttribute("WallJumps") == 1
		end)
		ask:InvokeClient(player, "jumpKey", false)
		-- Let go of forward, so that it doesn't run on along the far wall and lands.
		go(player, nil, false)
		task.wait(3)
		log = finish({ player })[1]
		for _, part in sides do
			part:Destroy()
		end
		how = peaks(log)
		judge(case[1], log, 0, ran and jumped and not log[#log].air, `{how}, ran {ran}, jumped {jumped}`)
	end

	-- A fall and a wall on the same step: the step on which a wall stops the body gets a high FallTop.
	local wall = wallAt(0)
	place(player, "Student", LANE_X, START_Z, NORTH)
	task.wait(FALL.SpawnProtection)
	record({ player })
	-- The speed of the last fast step, and how many steps ago it may still count.
	local fast, age, given = 0, 0, false
	beforeStep = function()
		local _, _, body = characterOf(player)
		local velocity = body.AssemblyLinearVelocity
		local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
		if age > 0 and not given and speed < fast * Crash.STOPPED_SHARE then
			given = true
			body:SetAttribute("FallTop", body.Position.Y + 20)
		end
		if speed >= FALL.CrashSpeed then
			fast, age = speed, 3
		else
			age -= 1
		end
	end
	go(player, NORTH, true)
	task.wait(3.5)
	beforeStep = nil
	log = finish({ player })[1]
	wall:Destroy()
	local cause = ""
	for _, entry in log do
		if entry.down then
			cause = entry.by
			break
		end
	end
	judge(
		"a fall and a wall on one step make one knockdown, the fall's",
		log,
		1,
		given and cause == "Fall" and countNoises("HardFall", player) == 1 and countNoises("StudentCrash", player) == 0,
		`, by {cause}, {countNoises("HardFall", player)} HardFall, {countNoises("StudentCrash", player)} StudentCrash`
	)
end

-- Two or more players start at these places at once.
-- edge says that a runner may get as far as the edge of the floor before this ends.
local function meet(starts: { any }, seconds: number, during: (() -> ())?, edge: boolean?): { { any } }
	local players = {}
	for _, start in starts do
		place(start.player, start.role or "Student", start.x or LANE_X, start.z, start.way)
		table.insert(players, start.player)
	end
	edgeExpected = edge == true
	task.wait(FALL.SpawnProtection)
	for _, start in starts do
		PlayerState.setStatus(start.player, start.status or "Alive")
	end
	record(players)
	for _, start in starts do
		task.spawn(go, start.player, if start.still then nil else start.way, start.sprint == true)
	end
	if during then
		during()
	end
	task.wait(seconds)
	return finish(players)
end

local function nearest(taken: { { any } }): number
	local least = math.huge
	for index = 1, math.min(#taken[1], #taken[2]) do
		least = math.min(least, (taken[1][index].position - taken[2][index].position).Magnitude)
	end
	return least
end

local function falls(taken: { { any } }): string
	local counts = {}
	for _, log in taken do
		table.insert(counts, tostring(fallsIn(log)))
	end
	return table.concat(counts, ", ")
end

local function bodies(player: Player, other: Player?, third: Player?)
	if not other then
		say("SKIPPED two Students: needs a multiplayer test with 3 players")
		return
	end
	if third then
		place(third, "Student", LANE_X + 40, START_Z, NORTH)
	end

	local standing = { player = other, z = 0, way = NORTH, still = true }
	local taken = meet({ { player = player, z = 10, way = NORTH }, standing }, 2)
	check(
		"AC2 walking into a friend does nothing",
		falls(taken) == "0, 0" and #noises == 0 and nearest(taken) < 3,
		string.format("met %.2f apart, top speed %.1f", nearest(taken), topSpeed(taken[1]))
	)

	local bumps = { ask:InvokeClient(player, "bumps"), ask:InvokeClient(other, "bumps") }
	local ahead = { player = player, z = 40, way = NORTH, sprint = true }
	local towards = { player = other, z = -40, way = SOUTH, sprint = true }
	taken = meet({ ahead, towards }, 6, function()
		ask:InvokeClient(player, "record")
		ask:InvokeClient(other, "record")
	end, true)
	local shown = { ask:InvokeClient(player, "samples"), ask:InvokeClient(other, "samples") }
	check(
		"AC3 two sprinting head-on crash once each",
		falls(taken) == "1, 1"
			and countNoises("StudentCrash", player) == 1
			and countNoises("StudentCrash", other) == 1
			and countNoises("StudentCrash") == 2,
		string.format(
			"%s falls, %d noises, top speeds %.1f and %.1f",
			falls(taken),
			countNoises("StudentCrash"),
			topSpeed(taken[1]),
			topSpeed(taken[2])
		)
	)
	local one, two = stillFor(taken[1]), stillFor(taken[2])
	check(
		"AC4 both can move after 1.45 to 1.55 s",
		one >= 1.45 and one <= 1.55 and two >= 1.45 and two <= 1.55,
		string.format("%.3f and %.3f s", one, two)
	)
	check(
		"prediction shows that crash once on each screen",
		shownFalls(shown[1].samples) == 1 and shownFalls(shown[2].samples) == 1,
		string.format(
			"%d and %d falls, %d and %d rollbacks",
			shownFalls(shown[1].samples),
			shownFalls(shown[2].samples),
			shown[1].rollbacks,
			shown[2].rollbacks
		)
	)
	check(
		"each hears one bump",
		ask:InvokeClient(player, "bumps") == bumps[1] + 1 and ask:InvokeClient(other, "bumps") == bumps[2] + 1,
		"on their own screens"
	)

	-- Who crashes: at least one has to be running or sliding, and they have to differ by 8.
	taken = meet({ { player = player, z = 12, way = NORTH }, { player = other, z = -12, way = SOUTH } }, 2.5)
	check(
		"two walking head-on do nothing",
		falls(taken) == "0, 0" and #noises == 0 and nearest(taken) < 3,
		string.format("%s falls, met %.2f apart", falls(taken), nearest(taken))
	)
	taken = meet({ ahead, standing }, 4)
	check("sprinting into someone standing, both fall", falls(taken) == "1, 1", `{falls(taken)} falls`)
	taken = meet({ ahead, { player = other, z = -25, way = SOUTH } }, 4)
	check(
		"sprinting into someone walking towards you, both fall",
		falls(taken) == "1, 1" and topSpeed(taken[2]) < 16,
		string.format("%s falls, the walker at up to %.1f", falls(taken), topSpeed(taken[2]))
	)
	taken = meet({ ahead, standing }, 3, function()
		waitFor(6, function()
			return zOf(player) < 11
		end)
		ask:InvokeClient(player, "slide", true)
	end)
	local slidInto = false
	for index = 2, #taken[1] do
		slidInto = slidInto or (taken[1][index].down and taken[1][index - 1].sliding)
	end
	check(
		"sliding into someone standing, both fall",
		falls(taken) == "1, 1" and slidInto,
		`{falls(taken)} falls, from a slide: {slidInto}`
	)
	taken = meet({ ahead, { player = other, z = 18, way = NORTH } }, 5)
	check(
		"sprinting into the back of someone walking, both fall",
		falls(taken) == "1, 1" and speedBefore(taken[1]) > 22 and speedBefore(taken[2]) < 15,
		string.format("%s falls, at up to %.1f and %.1f", falls(taken), speedBefore(taken[1]), speedBefore(taken[2]))
	)
	taken = meet({ ahead, { player = other, z = 18, way = NORTH } }, 2.5, function()
		waitFor(6, function()
			return zOf(player) - zOf(other) < 7
		end)
		ask:InvokeClient(player, "slide", true)
	end)
	slidInto = false
	for index = 2, #taken[1] do
		slidInto = slidInto or (taken[1][index].down and taken[1][index - 1].sliding)
	end
	check(
		"sliding into the back of someone walking, both fall",
		falls(taken) == "1, 1" and slidInto and speedBefore(taken[2]) < 15,
		string.format(
			"%s falls, from a slide: %s, at up to %.1f and %.1f before it",
			falls(taken),
			tostring(slidInto),
			speedBefore(taken[1]),
			speedBefore(taken[2])
		)
	)
	taken = meet({ { player = player, z = 6, way = NORTH, sprint = true }, standing }, 2)
	check(
		"early in a sprint into someone standing, both fall",
		falls(taken) == "1, 1" and topSpeed(taken[1]) < 18,
		string.format("%s falls, at up to %.1f", falls(taken), topSpeed(taken[1]))
	)

	-- Their middles this far apart to the side: bodies 2.4 wide pass each other, or only brush.
	for _, case in { { 2.5, "a close pass" }, { 2.2, "a light brush" } } do
		local aside = (case[1] :: number) / 2
		taken = meet({
			{ player = player, x = LANE_X - aside, z = 40, way = NORTH, sprint = true },
			{ player = other, x = LANE_X + aside, z = -40, way = SOUTH, sprint = true },
		}, 3.2)
		check(
			`{case[2]} at top speed does nothing`,
			falls(taken) == "0, 0"
				and nearest(taken) < 2.65
				and math.min(topSpeed(taken[1]), topSpeed(taken[2])) > 22
				and taken[1][#taken[1]].position.Z < taken[2][#taken[2]].position.Z,
			string.format("%s falls, passed %.2f apart", falls(taken), nearest(taken))
		)
	end
	taken = meet({
		{ player = player, x = LANE_X - 1.25, z = 40, way = NORTH, sprint = true },
		{ player = other, x = LANE_X + 1.25, z = 40, way = NORTH, sprint = true },
	}, 3)
	check(
		"two sprinting side by side do nothing",
		falls(taken) == "0, 0" and nearest(taken) < 2.65 and topSpeed(taken[2]) > 22,
		string.format("%s falls, %.2f apart", falls(taken), nearest(taken))
	)

	local running = {
		{ player = player, z = 12, way = NORTH, sprint = true },
		{ player = other, z = -12, way = SOUTH, sprint = true },
	}
	local early, crashedAt, again = "", 0, 0
	taken = meet(running, 1.5, function()
		waitFor(4, function()
			return isDown(player)
		end)
		crashedAt = time()
		waitFor(4, function()
			return not isDown(player) and not isDown(other)
		end)
		-- Apart, and into each other again before the 3 s are over.
		stand(player, LANE_X, 6, NORTH)
		stand(other, LANE_X, -6, SOUTH)
		again = time()
		waitFor(4, function()
			return time() - crashedAt > FALL.PairCooldown - 0.2
		end)
		early = falls({ logs[player], logs[other] })
		waitFor(4, function()
			return time() - crashedAt > FALL.PairCooldown + 0.1
		end)
		stand(player, LANE_X, 6, NORTH)
		stand(other, LANE_X, -6, SOUTH)
	end)
	-- That they ran into each other in those 3 s, hard enough for a crash.
	local touched, hardest = math.huge, 0
	for index = 1, math.min(#taken[1], #taken[2]) do
		local mine, theirs = taken[1][index], taken[2][index]
		if mine.t > again and mine.t < crashedAt + FALL.PairCooldown - 0.2 then
			touched = math.min(touched, (mine.position - theirs.position).Magnitude)
			if mine.gain > 0 or theirs.gain > 0 then
				hardest = math.max(hardest, mine.speed + theirs.speed)
			end
		end
	end
	check(
		"the same two don't crash again for 3 s, and then do",
		early == "1, 1" and falls(taken) == "2, 2" and touched < 2.6 and hardest > FALL.StudentCrashSpeed,
		string.format(
			"%s falls before 3 s, though they met %.2f apart at %.1f, %s after",
			early,
			touched,
			hardest,
			falls(taken)
		)
	)

	taken = meet({ ahead, { player = other, z = 0, way = NORTH, still = true, status = "Grabbed" } }, 3)
	PlayerState.setStatus(other, "Alive")
	check(
		"a held Student is never knocked down",
		falls(taken) == "0, 0" and nearest(taken) < 3 and topSpeed(taken[1]) > 22,
		string.format("met %.2f apart at up to %.1f", nearest(taken), topSpeed(taken[1]))
	)
	taken = meet({ ahead, { player = other, role = "Chaser", z = -40, way = SOUTH, sprint = true } }, 4, nil, true)
	check(
		"meeting the Chaser knocks nobody down",
		falls(taken) == "0, 0" and nearest(taken) < 3,
		string.format("met %.2f apart", nearest(taken))
	)

	if not third then
		say("SKIPPED three Students: needs a third player")
		return
	end
	local trio = { player, other, third }
	local three = { ahead, towards, { player = third, z = 44, way = NORTH, sprint = true } }
	-- Each stops at their first fall, so that nobody runs into anyone after getting up.
	meet(three, 2.5, function()
		local fallen: { [Player]: boolean } = {}
		waitFor(6, function()
			local all = true
			for _, each in trio do
				if not fallen[each] and isDown(each) then
					fallen[each] = true
					each:SetAttribute("TestWalk", nil)
				end
				all = all and fallen[each] == true
			end
			return all
		end)
	end)
	local broken, counts = sayKnocks("three who stop", trio)
	check(
		"three who meet at once each fall once",
		table.concat(counts, ", ") == "1, 1, 1" and broken == 0 and countNoises("StudentCrash") == 3,
		`{table.concat(counts, ", ")} falls, {broken} against the rule, {countNoises("StudentCrash")} noises`
	)
	-- Someone who has just got up can be knocked down again, but only by somebody else.
	meet(three, 4)
	broken, counts = sayKnocks("three who run on", trio)
	check(
		"three who run on fall again only after getting up, and with someone new",
		math.min(table.unpack(counts)) >= 1 and broken == 0 and countNoises("StudentCrash") == #knocks,
		`{table.concat(counts, ", ")} falls, {broken} against the rule, {countNoises("StudentCrash")} noises`
	)
end

type Fall = {
	index: number,
	cause: string,
	t: number,
	z: number,
	text: string,
	breaks: boolean,
	difference: number,
	angle: number,
}

-- Every fall of these two, worked out again from the record of the 3 steps before it. It breaks the
-- rule if nobody ran, or they differed by too little, or they didn't meet squarely enough.
local function fallsOf(taken: { { any } }): { Fall }
	local found: { Fall } = {}
	local first, second = taken[1], taken[2]
	for index = 5, math.min(#first, #second) do
		local one, two = first[index], second[index]
		local new = { one.down and not first[index - 1].down, two.down and not second[index - 1].down }
		for side, log in { first, second } do
			if new[side] and log[index].by == "Wall" then
				local fastest = 0
				for back = 1, 3 do
					fastest = math.max(fastest, log[index - back].speed)
				end
				table.insert(found, {
					index = index,
					cause = "Wall",
					t = log[index].t - log[1].t,
					z = log[index].position.Z,
					text = string.format("a wall met at %.1f", fastest),
					breaks = fastest < FALL.CrashSpeed - 0.1,
					difference = fastest,
					angle = 0,
				})
			end
		end
		if not ((new[1] and one.by == "Student") or (new[2] and two.by == "Student")) then
			continue
		end
		local apart = two.position - one.position
		local between = Vector3.new(apart.X, 0, apart.Z)
		local touching = one.radius + two.radius
		local best: Fall? = nil
		for back = 1, 3 do
			local a, b = first[index - back], second[index - back]
			-- What the movement step read is what the step before had left.
			local ran = false
			for _, pair in { { a, first[index - back - 1] }, { b, second[index - back - 1] } } do
				local left = pair[2]
				ran = ran or (pair[1].speed >= 7.9 and (left.gain > 0 or left.sliding or left.onWall))
			end
			local difference = a.velocity - b.velocity
			local size = difference.Magnitude
			local way = if size > 0.01 then difference.Unit else Vector3.zero
			local ahead = between:Dot(way)
			local aside = (between - way * ahead).Magnitude / touching
			local angle = if a.speed > 1 and b.speed > 1 then math.deg(a.velocity:Angle(b.velocity)) else 0
			local fits = ran
				and size >= FALL.StudentCrashSpeed - 0.1
				and ahead > 0
				and aside <= 0.87
				and between.Magnitude <= touching + 0.25
				and math.abs(apart.Y) <= 2.6
			if not best or (best.breaks and fits) then
				best = {
					index = index,
					cause = "Student",
					t = one.t - first[1].t,
					z = one.position.Z,
					text = string.format(
						"speeds %.1f and %.1f, %.0f degrees apart, so %.1f different, met %.0f%% to the side, %.2f apart, %.2f up or down",
						a.speed,
						b.speed,
						angle,
						size,
						aside * 100,
						between.Magnitude,
						math.abs(apart.Y)
					),
					breaks = not fits,
					difference = size,
					angle = angle,
				}
			end
		end
		table.insert(found, best :: Fall)
	end
	return found
end

-- Hits that aren't straight on.
local function askew(player: Player, other: Player?, third: Player?)
	if not other then
		say("SKIPPED hits from the side: needs a second player")
		return
	end
	if third then
		-- Out of the way of all that follows.
		place(third, "Student", LANE_X + 40, START_Z, NORTH)
	end
	-- The runner aims at where the walker will be, who crosses in front of them.
	local taken = meet(
		{
			{ player = player, x = LANE_X + 2, z = 30, way = NORTH, sprint = true },
			{ player = other, x = LANE_X - 20, z = 0, way = EAST },
		},
		1,
		function()
			waitFor(4, function()
				local _, _, mine = characterOf(player)
				local _, _, theirs = characterOf(other)
				local gap = theirs.Position - mine.Position
				local speed = math.max(mine.AssemblyLinearVelocity.Magnitude, GameConfig.Student.WalkSpeed)
				local goal = gap + theirs.AssemblyLinearVelocity * (gap.Magnitude / speed)
				local flat = Vector3.new(goal.X, 0, goal.Z)
				if flat.Magnitude > 0.1 then
					player:SetAttribute("TestWalk", flat.Unit)
				end
				return isDown(player)
			end)
		end
	)
	local fall = fallsOf(taken)[1]
	check(
		"a hit from the side, both fall",
		falls(taken) == "1, 1" and fall ~= nil and not fall.breaks and fall.angle > 45 and fall.angle < 135,
		`{falls(taken)} falls, {if fall then fall.text else string.format("met %.2f apart", nearest(taken))}`
	)
	-- 1.2 studs: half the width of a body.
	local aside = GameConfig.Body.Diameter / 4
	taken = meet({
		{ player = player, x = LANE_X - aside, z = 40, way = NORTH, sprint = true },
		{ player = other, x = LANE_X + aside, z = -40, way = SOUTH, sprint = true },
	}, 3.2)
	fall = fallsOf(taken)[1]
	check(
		"a hit half a body off centre, both fall",
		falls(taken) == "1, 1" and fall ~= nil and not fall.breaks,
		`{falls(taken)} falls, {if fall then fall.text else string.format("met %.2f apart", nearest(taken))}`
	)
end

-- Walks everyone to the gate, and straight on from there.
local function through(players: { Player }, gate: Vector3, way: Vector3)
	waitFor(4, function()
		local all = true
		for _, player in players do
			local _, _, root = characterOf(player)
			local left = Vector3.new(gate.X - root.Position.X, 0, gate.Z - root.Position.Z)
			local before = left:Dot(way) > 0.5
			player:SetAttribute("TestWalk", if before then left.Unit else way)
			all = all and not before
		end
		return all
	end)
end

-- What each of two was doing in the quarter of a second before they fell, and just after.
local function trace(taken: { { any } }, at: number)
	for number, log in taken do
		local steps = {}
		for index = math.max(1, at - 14), math.min(#log, at + 2), 2 do
			local entry = log[index]
			table.insert(
				steps,
				string.format(
					"z %.1f y %.1f speed %.0f gain %.2f %s%s",
					entry.position.Z,
					entry.position.Y,
					entry.speed,
					entry.gain,
					entry.state,
					if entry.down then " down" else ""
				)
			)
		end
		say(`TRACE runner {number}: {table.concat(steps, " | ")}`)
	end
end

-- Two friends who run away together. Whether their falls feel fair is for people to judge, so this
-- prints them all, and fails only on one that the rule doesn't allow. But the stairs brake nobody, so
-- there one just behind the other must not fall at all.
local function together(player: Player, other: Player?)
	if not other then
		say("SKIPPED two running together: needs a second player")
		return
	end
	local RUNS = 3
	-- x to the side of the middle and studs behind the start, for each of the two.
	local ways: { { any } } = {
		{ "side by side", { -1.25, 0 }, { 1.25, 0 } },
		{ "one just behind the other", { 0, 0 }, { 0.3, 3.5 } },
		{ "side by side, closing in on the middle", { -2.5, 0 }, { 2.5, 0 }, true },
		-- About 5 and 11 studs/s different: one well below the limit of 8, and one well above.
		{ "from a little to both sides", { -4, 0 }, { 4, 0 }, true },
		{ "from far to both sides", { -8, 0 }, { 8, 0 }, true, false, true },
		{ "the front one stops in the way", { 0, 0 }, { 0.3, 5 }, false, true },
	}
	local places: { { any } } = {
		-- The last is where the front one stops: in the door, and halfway up.
		{ "a doorway", Vector3.new(LANE_X, 0, WALL_Z + 1), 24, NORTH, WALL_Z + 1 },
		{ "stairs", Vector3.new(STAIR_X, 0, -127), -160, SOUTH, -121 },
	}
	for _, spot in places do
		local gate, startZ, way = spot[2] :: Vector3, spot[3] :: number, spot[4] :: Vector3
		local pillars = {}
		if way == NORTH then
			for _, side in { -1, 1 } do
				local frame = CFrame.new(LANE_X + side * 7.5, 5, WALL_Z)
				table.insert(pillars, solid("CrashTestDoor", frame, Vector3.new(10, 10, 1)))
			end
		end
		for _, case in ways do
			local name = `{spot[1]}, {case[1]}`
			local fell, broken, slowest = 0, 0, math.huge
			for number = 1, RUNS do
				local starts = {}
				for index, runner in { player, other } do
					local offset = case[index + 1] :: { number }
					table.insert(starts, {
						player = runner,
						x = gate.X + offset[1],
						z = startZ - way.Z * offset[2],
						way = way,
						sprint = true,
					})
				end
				local taken = meet(starts, 1, function()
					if case[4] then
						through({ player, other }, gate, way)
						return
					end
					waitFor(4, function()
						return (zOf(player) - (if case[5] then spot[5] :: number else gate.Z)) * way.Z >= 0
					end)
					if case[5] then
						go(player, nil, false)
					end
				end)
				local list = fallsOf(taken)
				fell += if #list > 0 then 1 else 0
				slowest = math.min(slowest, topSpeed(taken[1]), topSpeed(taken[2]))
				if number == 1 and list[1] then
					trace(taken, list[1].index)
				end
				for _, fall in list do
					broken += if fall.breaks then 1 else 0
					say(
						string.format(
							"FELL %s, run %d: after %.1f s at z %.1f, %s: %s%s",
							name,
							number,
							fall.t,
							fall.z,
							fall.cause,
							fall.text,
							if fall.breaks then " (breaks the rule)" else ""
						)
					)
				end
				if #list == 0 then
					say(string.format("no fall %s, run %d: closest %.2f apart", name, number, nearest(taken)))
				end
			end
			if way == SOUTH and case[1] == "one just behind the other" then
				check(`KAN-79 AC2 {name}: nobody falls`, fell == 0, string.format("fell in %d of %d runs", fell, RUNS))
			end
			check(
				`together, {name}: only falls that the rule allows`,
				-- Running into someone who has stopped, or at a wide angle, is always a crash.
				broken == 0 and slowest > 20 and (not (case[5] or case[6]) or fell == RUNS),
				string.format(
					"fell in %d of %d runs, %d against the rule, both sprinted at %.1f or more",
					fell,
					RUNS,
					broken,
					slowest
				)
			)
		end
		for _, pillar in pillars do
			pillar:Destroy()
		end
	end
end

-- A slide that starts on the stairs close behind a friend who sprints up them. It starts at 28, and they
-- have about 19.5 over the ground, so for a moment the two differ by just over the limit of 8. Whether
-- that should knock them down is for people to judge, so this prints it.
local function slideBehind(player: Player, other: Player?)
	if not other then
		say("SKIPPED a slide behind a sprinter: needs a second player")
		return
	end
	local RUNS = 3
	local FOOT, TOP = -128.6, -117.4 -- z, of the slope
	for _, gap in { 2.7, 3.2, 4 } do
		local fell, broken, slid = 0, 0, 0
		for number = 1, RUNS do
			local taken = meet(
				{
					{ player = player, x = STAIR_X, z = -160, way = SOUTH, sprint = true },
					{ player = other, x = STAIR_X, z = -160 - gap, way = SOUTH, sprint = true },
				},
				1.2,
				function()
					waitFor(4, function()
						return zOf(other) >= FOOT + 2
					end)
					ask:InvokeClient(other, "slide", true)
				end
			)
			ask:InvokeClient(other, "slide", false)
			local list = fallsOf(taken)
			fell += if #list > 0 then 1 else 0
			local start: number? = nil
			for index = 2, math.min(#taken[1], #taken[2]) do
				if taken[2][index].sliding and not taken[2][index - 1].sliding then
					start = index
					break
				end
			end
			local how = "never slid"
			if start then
				local front, back = taken[1][start], taken[2][start]
				local onSlope = back.position.Z > FOOT and back.position.Z < TOP
				slid += if onSlope then 1 else 0
				local most = 0
				for index = start, math.min(start + 60, #taken[1], #taken[2]) do
					if not taken[2][index].sliding then
						break
					end
					most = math.max(most, taken[2][index].speed - taken[1][index].speed)
				end
				how = string.format(
					"slid from z %.1f, %.2f behind, at %.1f against %.1f, at most %.1f faster",
					back.position.Z,
					front.position.Z - back.position.Z,
					back.speed,
					front.speed,
					most
				)
			end
			say(
				string.format(
					"REPORT a slide %.1f behind a sprinter on the stairs, run %d: %s, %s",
					gap,
					number,
					how,
					if #list > 0 then "FELL" else "no fall"
				)
			)
			for _, fall in list do
				broken += if fall.breaks then 1 else 0
				say(string.format("FELL at z %.1f, %s: %s", fall.z, fall.cause, fall.text))
			end
		end
		check(
			`KAN-79 a slide {gap} behind a sprinter on the stairs: only falls that the rule allows`,
			slid == RUNS and broken == 0,
			`fell in {fell} of {RUNS} runs, {broken} against the rule, {slid} slides began on the slope`
		)
	end
end

-- A swing that lands on the very step on which two Students meet. Just before that step the two are put
-- in touch, at the speeds they had, and the Chaser's swing is made old enough to catch.
local function sameStep(player: Player, other: Player?, chaser: Player?)
	if not other or not chaser then
		say("SKIPPED a grab and a crash on one step: needs a third player")
		return
	end
	local function attempt(swings: boolean): (number?, any, any)
		local metAt: number? = nil
		local taken = meet(
			{
				{ player = player, z = 32, way = NORTH, sprint = true },
				{ player = other, z = -32, way = SOUTH, sprint = true },
				{ player = chaser, role = "Chaser", x = LANE_X + 5, z = 0, way = WEST, still = true },
			},
			0.5,
			function()
				beforeStep = function()
					local _, _, one = characterOf(player)
					local _, _, two = characterOf(other)
					local fast = math.min(one.AssemblyLinearVelocity.Magnitude, two.AssemblyLinearVelocity.Magnitude)
					if metAt or fast < 20 or one.Position.Z - two.Position.Z > 14 then
						return
					end
					metAt = time()
					for _, root in { one, two } do
						local z = if root == one then 1.25 else -1.25
						root.CFrame = root.CFrame.Rotation + Vector3.new(LANE_X, root.Position.Y, z)
					end
					if swings then
						local character = characterOf(chaser)
						character:SetAttribute("GrabAim", math.atan2(-WEST.X, -WEST.Z))
						character:SetAttribute("GrabStartedAt", time() - GameConfig.Grab.WindUp - 0.01)
					end
				end
				waitFor(4, function()
					return metAt ~= nil
				end)
			end
		)
		beforeStep = nil
		-- Which ends the hold.
		PlayerState.setStatus(player, "Alive")
		PlayerState.setStatus(other, "Alive")
		task.wait(0.3)
		return metAt, taken[1], taken[2]
	end
	-- The number of steps after the meeting on which this first came true. -1 if it never did, or if the
	-- two never came close at a sprint, so that no meeting was set up.
	local function stepsUntil(log: { any }, from: number?, found: (any) -> boolean): number
		if from then
			for _, entry in log do
				if entry.t >= from - 1e-4 and found(entry) then
					return math.floor((entry.t - from) * 60 + 0.5)
				end
			end
		end
		return -1
	end
	local function isDownIn(entry: any): boolean
		return entry.down
	end
	local function isGrabbedIn(entry: any): boolean
		return entry.status == "Grabbed"
	end

	local at, one, two = attempt(false)
	local first, second = stepsUntil(one, at, isDownIn), stepsUntil(two, at, isDownIn)
	check(
		"with no grab, the two placed in touch fall on that very step",
		first == 0 and second == 0,
		`{first} and {second} steps later, set up: {at ~= nil}`
	)
	for number = 1, 3 do
		at, one, two = attempt(true)
		local mine, theirs = stepsUntil(one, at, isGrabbedIn), stepsUntil(two, at, isGrabbedIn)
		local caught = if mine >= 0 then one else two
		check(
			`a grab on the step of a crash wins, run {number}`,
			math.max(mine, theirs) == 0 and math.min(mine, theirs) == -1 and fallsIn(caught) == 0,
			`set up: {at ~= nil}, grabbed {math.max(mine, theirs)} steps later, {fallsIn(caught)} falls for them, `
				.. `{fallsIn(if caught == one then two else one)} for the other`
		)
	end
end

-- What the test's own bots leave on a character. The game never does.
local BOTS = { TestJumped = true }

-- What Roblox's own Animate script keeps on the root under Server Authority, from the copy that comes with
-- Studio (content/avatar/scripts/humanoidAnimateSAuth), with the longest strings it can write. The game
-- has no tools, whose Handle could name a state of any length.
local ANIMATE: { [string]: any } = {
	previousHumanoidState = Enum.HumanoidStateType.PlatformStanding,
	previousHumanoidSpeed = 0,
	pose = "PlatformStanding",
	currentAnimId = 0,
	currentAnimTimeRemaining = 0,
	queuedPose = "PlatformStanding",
	queuedAnimSpeed = 0,
	queuedTransitionTime = 0,
	currentlyPlayingEmote = false,
	lastEmoteFireValue = 0,
	previousToolState = "Slash",
	queuedToolAnimName = "toolslash",
	toolAnimationTimeRemaining = 0,
}

-- What an attribute costs, by the count that developers have worked out: the name, 6 bytes, and the value.
-- 12 for a Vector3 is theirs, and for an Enum only a guess.
local function costOf(name: string, value: any): number
	local size = if type(value) == "number"
		then 8
		elseif type(value) == "boolean" then 1
		elseif type(value) == "string" then 4 + #value
		else 12
	return #name + 6 + size
end

local function numbers(names: string, into: { [string]: any })
	for name in string.gmatch(names, "%a+") do
		into[name] = 0
	end
end

-- The engine caps all the attributes of one instance at 1024 bytes, and a write past that throws, which
-- stops the movement step. So the most that src ever puts on a character and on its root is put on live
-- ones, with the longest strings, and 20 bytes more must still fit. This runs last, when the players have
-- run, slid, crashed and been grabbed, so an attribute that src sets and these lists leave out is there to
-- be found. StandUp belongs to the slide cancel, and is counted here so that both changes fit together.
local function attributeRoom(...: Player)
	local onCharacter: { [string]: any } = {
		ClickOwner = "Ignored",
		ShiftOwner = "Ignored",
		StaminaRole = "Student",
		SlideBoxGroup = "Default",
		SpawnLook = Vector3.zero,
	}
	numbers(
		"ActionsDown ActionsHeld ActionsPressed HoldingSince GrabAim GrabStartedAt SlideStartedAt SlideEndedAt "
			.. "SlideYaw SprintGain WallRunStartedAt WallRunYaw WallRunSide Stamina StaminaRecoverTime "
			.. "StaminaRefusedAt ViewHeldFor SpawnRound StandUp",
		onCharacter
	)
	for name in string.gmatch("Sliding SlideLow WallRunning StaminaTired WallClosed ViewLeads SpottedChase", "%a+") do
		onCharacter[name] = false
	end
	for index = 1, 6 do
		onCharacter[`Look{index}`] = Vector3.zero
	end
	for index = 1, 3 do
		onCharacter[`WallUsed{index}`] = Vector3.zero
	end
	local onRoot: { [string]: any } = { KnockedBy = "Student", WallLaunch = Vector3.zero }
	numbers("KnockedUntil CrashFreeSince GrabReadyTime WallJumps WallLeftAt FallTop FallFloor FallLift", onRoot)

	for _, player in { ... } do
		waitForBody(player)
		local character, _, root = characterOf(player)
		for _, case in { { "character", character, onCharacter, {} }, { "root", root, onRoot, ANIMATE } } do
			local name, instance, worst = case[1] :: string, case[2] :: any, case[3] :: any
			local roblox = case[4] :: any
			-- Nothing from here to the end yields, so no step runs between the changes and their undoing.
			local before = instance:GetAttributes()
			local unknown = {}
			for each in before do
				if BOTS[each] then
					instance:SetAttribute(each, nil)
				elseif worst[each] == nil and roblox[each] == nil then
					table.insert(unknown, each)
				end
			end
			local put, problem = pcall(function()
				for _, list in { worst, roblox } do
					for each, value in list do
						instance:SetAttribute(each, value)
					end
				end
			end)
			local total, theirs = 0, 0
			for each, value in instance:GetAttributes() do
				total += costOf(each, value)
				theirs += if roblox[each] ~= nil then costOf(each, value) else 0
			end
			local parts = if theirs > 0 then `, {theirs} of them from Roblox's Animate` else ""
			-- Not in a build without the slide cancel, but counted, so that both changes fit together.
			if worst.StandUp ~= nil and before.StandUp == nil then
				parts ..= `, {costOf("StandUp", worst.StandUp)} of them for StandUp, which this build doesn't set`
			end
			-- 6 for its name and 14 for a number: 20.
			local spare = put and pcall(instance.SetAttribute, instance, "Probe6", 0)
			instance:SetAttribute("Probe6", nil)
			-- The shorter values go back first, so that there is always room.
			for each in instance:GetAttributes() do
				if before[each] == nil then
					instance:SetAttribute(each, nil)
				end
			end
			for each, value in before do
				instance:SetAttribute(each, value)
			end
			check(
				`the attributes on the {name} leave 20 bytes free at the worst, {player.Name}`,
				put and spare,
				if put then `{total} of 1024 bytes{parts}, 20 more accepted: {spare}` else `not all fit: {problem}`
			)
			check(
				`the test knows every attribute on the {name}, {player.Name}`,
				#unknown == 0,
				if #unknown == 0 then "none missing" else `neither src's nor Animate's: {table.concat(unknown, ", ")}`
			)
		end
	end
end

local function addBindings(player: Player)
	for _, contextName in { "StudentContext", "ChaserContext" } do
		local context = player:WaitForChild(contextName, 10) :: Instance
		for _, name in { "Sprint", "Slide", "Jump" } do
			local binding = Instance.new("InputBinding")
			binding.Name = "Test"
			binding.Type = Enum.InputBindingType.Scriptable
			binding.Parent = context:WaitForChild(name)
		end
	end
end

local function start()
	local only = Workspace:GetAttribute("CrashTestOnly")
	-- Whole names, with commas between, as some have spaces.
	local function wanted(name: string): boolean
		if type(only) ~= "string" or only == "" then
			return true
		end
		for word in string.gmatch(only, "[^,]+") do
			if string.match(word, "^%s*(.-)%s*$") == name then
				return true
			end
		end
		return false
	end
	if wanted("pure") then
		PureCrash(check)
	end
	waitFor(120, function()
		return #readyPlayers > 0
	end)
	waitFor(20, function()
		return #readyPlayers >= 3
	end)
	for _, player in readyPlayers do
		addBindings(player)
	end
	-- Noises are raised in a round only. The gym has no spawns for a real one.
	(ReplicatedStorage:WaitForChild("RoundState") :: Instance):SetAttribute("State", "Playing")
	task.wait(1)
	local sections: { { any } } = {
		{ "straight", straight },
		{ "angles", angles },
		{ "shapes", shapes },
		{ "wall runs", wallRuns },
		{ "slides", slides },
		{ "refusals", refusals },
		{ "drops", drops },
		{ "bodies", bodies },
		{ "askew", askew },
		{ "together", together },
		{ "a slide behind", slideBehind },
		{ "same step", sameStep },
		{ "attributes", attributeRoom },
	}
	for _, section in sections do
		if not wanted(section[1]) then
			continue
		end
		say(`--- {section[1]}`)
		-- One section's error must not stop the others.
		local ok, problem = xpcall(section[2], debug.traceback, table.unpack(readyPlayers, 1, 3))
		if not ok then
			check(`{section[1]} ran`, false, tostring(problem))
		end
		for _, player in readyPlayers do
			waitForBody(player)
		end
	end
end

local ok, err = xpcall(start :: any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE {passed} passed, {failed} failed`)
