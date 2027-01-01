-- Test only, built by sprint.project.json and never published. Drives real clients and prints PASS
-- and FAIL lines for the sprint. No key is needed.
--
-- A plain Play checks the build-up (AC1 to AC3) and its rules. A multiplayer test with 2 players
-- measures AC4 instead: first set the inbound and outbound minimum delay in Studio's NetworkSettings
-- to 75 ms each, and set them back to 0 afterwards.
--
-- In that test a plain block with none of the game's code moves beside the runner at top speed, for
-- comparison. When the watching computer itself freezes for 0.1 s or more, everything that moves on its
-- screen stops and skips a few frames later, the block as much as the runner. Such a run says nothing
-- about sprinting, so it is reported and run again, whether it was within the limit or not.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local PureSprint = require(script.Parent:WaitForChild("PureSprint") :: ModuleScript) :: any

-- A clear floor of its own, east of the gym, for everything but the gym's sprint lane.
local ARENA_X = 200
local LANE_X, LANE_Z = 0, 10
local RUNS = 5
-- Two of each route, unless the SprintTestRuns attribute on Workspace asks for more.
local AC4_RUNS = 12

local passed, failed = 0, 0

local function say(text: string)
	print(`[SprintTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local ask = Instance.new("RemoteFunction")
ask.Name = "SprintTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "SprintTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	if not table.find(readyPlayers, player) then
		table.insert(readyPlayers, player)
	end
end)

local joined: { [Player]: number } = {}
local logs: { [Player]: { any } } = {}

local function testBinding(action: Instance)
	local binding = Instance.new("InputBinding")
	binding.Name = "Test"
	binding.Type = Enum.InputBindingType.Scriptable
	binding.Parent = action
end

local function addInputs(player: Player)
	local context = Instance.new("InputContext")
	context.Name = SprintBot.CONTEXT
	local actions: { [string]: Enum.InputActionType } =
		{ BotMove = Enum.InputActionType.Direction2D, BotJump = Enum.InputActionType.Bool }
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

local function become(player: Player, role: string, status: string)
	PlayerState.setRole(player, role)
	PlayerState.setStatus(player, status)
	task.wait(0.5)
end

local function solid(name: string, position: Vector3, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = CFrame.new(position)
	part.Parent = Workspace:FindFirstChild("Map")
	return part
end

local function place(player: Player, x: number, z: number, yaw: number)
	ask:InvokeClient(player, "face", yaw)
	-- A change of role fills the stamina bar, so that no run starts short of it.
	local role = PlayerState.getRole(player)
	PlayerState.setRole(player, "None")
	task.wait(0.1)
	PlayerState.setRole(player, role)
	local character = player.Character :: Model
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	character:PivotTo(CFrame.new(x, root.Position.Y, z) * CFrame.Angles(0, math.rad(yaw), 0))
	task.wait(2)
end

-- One segment of a route. Forward and facing north, -Z, unless said otherwise.
local function at(seconds: number, changes: { [string]: any }?): { [string]: any }
	local segment: { [string]: any } = { at = seconds, yaw = 0, offset = 0, sprint = true }
	for key, value in changes or {} do
		segment[key] = value
	end
	if segment.offset == false then
		segment.offset = nil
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

-- Runs a route and returns the server's record of each step, and the client's own measurements.
local function run(player: Player, route: any, x: number?, z: number?): ({ any }, any)
	place(player, x or ARENA_X, z or 20, route.segments[1].yaw)
	local log = {}
	logs[player] = log
	local result = ask:InvokeClient(player, "drive", route)
	task.wait(0.5)
	logs[player] = nil
	return log, result
end

local function holding(record: any): boolean
	return Actions.has(record.actions, "Sprint")
end

local function firstHeld(log: { any }): number?
	for index, record in log do
		if holding(record) then
			return index
		end
	end
	return nil
end

-- The steps with the sprint key held. A log goes on after a route ends, and letting go of the key
-- there slows the player down like any other release.
local function sprintingPart(log: { any }): { any }
	local part = {}
	for _, record in log do
		if holding(record) then
			table.insert(part, record)
		end
	end
	return part
end

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

-- From the first step with the sprint key held: seconds to the speed, and studs covered in 1.5 s.
local function buildUp(log: { any }, top: number): (number, number)
	local first = firstHeld(log)
	if not first then
		return -1, -1
	end
	local seconds = -1
	for index = first, #log do
		if log[index].speed >= top - 0.1 then
			seconds = log[index].t - log[first].t
			break
		end
	end
	local finish = log[first + 90]
	return seconds, if finish then flat(finish.position - log[first].position).Magnitude else -1
end

local function average(values: { number }): number
	local total = 0
	for _, value in values do
		total += value
	end
	return total / math.max(#values, 1)
end

-- The first things to know: whether the engine lets us change the step sound, what the humanoid's
-- state reads as in a jump, and how far its speed trails WalkSpeed.
local function probe(player: Player)
	become(player, "Student", "Alive")
	local log, result = run(player, walkThenSprint(4, { at(3, { jump = true }), at(3.1) }))
	local states, order = {}, {}
	local walkTop, speedTop
	for _, record in log do
		if not states[record.state] then
			states[record.state] = true
			table.insert(order, record.state)
		end
		walkTop = walkTop or (if record.walk >= GameConfig.Student.SprintSpeed - 0.1 then record.t else nil)
		speedTop = speedTop or (if record.speed >= GameConfig.Student.SprintSpeed - 0.1 then record.t else nil)
	end
	say(`PROBE step sound: {result.step}, volume {result.stepBase} rising to {result.stepMax}`)
	say(`PROBE humanoid states seen in the step: {table.concat(order, ", ")}`)
	local lag = if walkTop and speedTop then string.format("%.3f s", speedTop - walkTop) else "top speed not reached"
	say(`PROBE speed trails WalkSpeed at the top by {lag}`)
end

local function measure(player: Player, name: string, standing: boolean, hold30: boolean): ({ number }, { number })
	local times, distances = {}, {}
	local target = if hold30 then 30 else 60
	for attempt = 1, RUNS * 2 do
		local route = walkThenSprint(3.5)
		route.hold30 = hold30
		if standing then
			route.segments[1].offset = nil
		end
		local log, result = run(player, route, LANE_X, LANE_Z)
		local seconds, distance = buildUp(log, GameConfig.Student.SprintSpeed)
		local line = string.format("%.3f s, %.2f studs, %.0f FPS", seconds, distance, result.fps)
		if math.abs(result.fps - target) > 3 then
			say(`{name} run {attempt} discarded: {line}`)
		else
			say(`{name} run {attempt}: {line}`)
			table.insert(times, seconds)
			table.insert(distances, distance)
		end
		if #times >= RUNS then
			break
		end
	end
	return times, distances
end

local function judge(name: string, values: { number }, low: number, high: number)
	local ok = #values >= RUNS
	for _, value in values do
		ok = ok and value >= low and value <= high
	end
	local worst = string.format("%.3f", average(values))
	check(name, ok, `{#values} runs, mean {worst}, wanted {low} to {high}`)
end

local function criteria(player: Player)
	become(player, "Student", "Alive")
	local times, distances = measure(player, "60 FPS", false, false)
	judge("AC1 seconds to top speed", times, 1.4, 1.6)
	judge("AC2 studs in the first 1.5 s", distances, 28, 29)
	local slowTimes, slowDistances = measure(player, "30 FPS", false, true)
	local pairsOfRuns: { [string]: { { number } } } =
		{ time = { times, slowTimes }, distance = { distances, slowDistances } }
	for label, pair in pairsOfRuns do
		local fast, slow = average(pair[1]), average(pair[2])
		local difference = math.abs(fast - slow) / fast * 100
		check(
			`AC3 {label} at 30 and 60 FPS`,
			#pair[1] >= RUNS and #pair[2] >= RUNS and difference < 5,
			string.format("%.3f and %.3f, %.1f%% apart", fast, slow, difference)
		)
	end
	local stillTimes, stillDistances = measure(player, "from standing", true, false)
	say(
		string.format(
			"REPORT from standing still: %.3f s to top speed, %.2f studs in 1.5 s",
			average(stillTimes),
			average(stillDistances)
		)
	)
end

-- The speed of one runner alone on the gym's stairs, up and down. A slope over their steps rises 1 stud
-- every 1.4, as the school's does, from z -128.6 to a landing at -117.4, and a ramp goes on from -116
-- to -100. Roblox applies a walking speed along the slope, so 24 becomes about 19.5 over the ground.
local function stairs(player: Player)
	become(player, "Student", "Alive")
	local RISE, FOOT, STEPS = 1.4, -127.2, 8 -- of the steps that are seen
	local LEAST = 19 -- studs/s over the ground
	for _, way in { { "up", 180, -165 }, { "down", 0, -65 } } do
		local name, yaw, from = way[1] :: string, way[2] :: number, way[3] :: number
		for attempt = 1, 3 do
			local route = { duration = 4, segments = { at(0, { yaw = yaw }) } }
			-- It stays after a fall, so it is cleared first. A build without crashes never sets it.
			local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
			root:SetAttribute("KnockedBy", "")
			local log = run(player, route, -28, from)
			local knockedBy = root:GetAttribute("KnockedBy")
			-- The lowest speed over each step, with one stretch as long before the foot and after the top.
			local lowest = table.create(STEPS + 2, math.huge)
			local least: any, slow, before, crossed = nil, 0, 0, false
			for _, record in log do
				local band = math.floor((record.position.Z - FOOT) / RISE) + 2
				if band >= 1 and band <= STEPS + 2 then
					lowest[band] = math.min(lowest[band], record.speed)
					least = if least and least.speed <= record.speed then least else record
					slow += if record.speed < 16 then 1 else 0
				elseif least then
					crossed = true
				else
					before = math.max(before, record.speed)
				end
			end
			local shown = {}
			for band = 1, STEPS + 2 do
				table.insert(shown, string.format("%.0f", lowest[band]))
			end
			check(
				`the run {name} the stairs crossed them`,
				crossed and before > 23.5,
				string.format("%.1f before", before)
			)
			if least and name == "up" then
				check(
					`KAN-79 the stairs don't brake a sprint up them, run {attempt}`,
					least.speed >= LEAST,
					string.format(
						"least %.1f over the ground at z %.1f, at least %d",
						least.speed,
						least.position.Z,
						LEAST
					)
				)
			end
			if least then
				say(
					string.format(
						"REPORT alone %s the stairs, run %d: lowest by step from the foot: %s. Least %.1f at z %.1f, "
							.. "height %.1f, gain %.2f, %s. %d steps of 1/60 s below 16. KnockedBy: %s",
						name,
						attempt,
						table.concat(shown, " "),
						least.speed,
						least.position.Z,
						least.position.Y,
						least.gain,
						tostring(least.state),
						slow,
						if knockedBy == "" then "nothing" else tostring(knockedBy)
					)
				)
			end
		end
	end
end

local function halvings(log: { any }): (number, number)
	local count, lowest = 0, 1
	local top = false
	for index = 2, #log do
		local before, gain = log[index - 1].gain, log[index].gain
		top = top or gain == 1
		if top then
			lowest = math.min(lowest, gain)
			if before > 0 and gain <= before * 0.6 then
				count += 1
			end
		end
	end
	return count, lowest
end

local function rules(player: Player)
	become(player, "Student", "Alive")
	local walk, top = GameConfig.Student.WalkSpeed, GameConfig.Student.SprintSpeed

	local log = run(player, walkThenSprint(4, { at(3, { sprint = false }) }))
	local released, walking
	for _, record in log do
		if released == nil and record.gain == 1 then
			released = false
		elseif released == false and not holding(record) then
			released = record.t
		end
		if released and not walking and record.walk == walk then
			walking = record.t
		end
	end
	local took = if released and walking then walking - released else -1
	check("release from the top", took >= 0 and took <= 0.3 + 0.001, string.format("walk speed after %.3f s", took))

	log = run(player, walkThenSprint(4, { at(3, { offset = 180 }) }))
	local drop
	for index = 2, #log do
		if log[index - 1].gain == 1 and log[index].gain < 1 then
			drop = log[index].walk
			break
		end
	end
	check("S during a sprint", drop == walk, `speed one step after top speed: {drop}`)

	local turns: { { any } } = {
		{ "110 degrees in 0.25 s", { yaw = 110, rate = 440 }, 1 },
		{ "90 degrees in 0.25 s", { yaw = 90, rate = 360 }, 0 },
		{ "110 degrees in 0.5 s", { yaw = 110, rate = 220 }, 0 },
		{ "180 degrees at once", { yaw = 180 }, 1 },
	}
	for _, case in turns do
		log = sprintingPart(run(player, walkThenSprint(4, { at(3, case[2]) })))
		local count, lowest = halvings(log)
		check(
			`turn of {case[1]}`,
			count == case[3] and lowest > 0,
			string.format("%d halvings, lowest gain %.2f", count, lowest)
		)
	end

	local character = player.Character :: Model
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	for _, yaw in { 37, 180, -90 } do
		run(player, walkThenSprint(2, { at(1.5, { yaw = yaw }) }))
		local look = root.CFrame.LookVector
		local wanted = Vector3.new(-math.sin(math.rad(yaw)), 0, -math.cos(math.rad(yaw)))
		local off = math.deg(look:Angle(wanted))
		check(`body faces the view after turning to {yaw}`, off < 1, string.format("%.2f degrees off", off))
	end
	-- A body pushed aside must turn back, and must not keep spinning.
	root.CFrame = root.CFrame * CFrame.Angles(0, math.rad(50), 0)
	task.wait(1)
	local spin = root.AssemblyAngularVelocity.Magnitude
	check("body stops spinning once it faces the view", spin < 0.05, string.format("%.3f radians a second", spin))
	local stock = (player :: any).InputContexts.CharacterContext.RotationAction :: InputAction
	check("Roblox's own turning is off", not stock.Enabled, `enabled: {stock.Enabled}`)

	log = run(player, walkThenSprint(4, { at(1.7, { jump = true }), at(1.8) }))
	local airGain, changed, airSteps, after = nil, 0, 0, false
	for _, record in log do
		if record.state == "Jumping" or record.state == "Freefall" then
			airSteps += 1
			airGain = airGain or record.gain
			changed = math.max(changed, math.abs(record.gain - airGain))
		elseif airGain and record.gain == 1 then
			after = true
		end
	end
	check(
		"jump during the build-up",
		airSteps > 5 and changed < 0.03 and airGain > 0 and airGain < 1 and after,
		string.format("%d steps in the air from gain %.2f, changed %.3f", airSteps, airGain or -1, changed)
	)

	local wall = solid("SprintTestWall", Vector3.new(ARENA_X, 5, -30), Vector3.new(40, 10, 2))
	-- The Chaser in a chase, because a Student falls down there, and that alone ends a sprint.
	become(player, "Chaser", "Alive")
	character:SetAttribute("SpottedChase", true)
	task.wait(1)
	log = sprintingPart(run(player, walkThenSprint(5)))
	character:SetAttribute("SpottedChase", false)
	become(player, "Student", "Alive")
	local last, most = log[#log] or { gain = -1, walk = 0 }, 0
	for _, record in log do
		most = math.max(most, record.gain)
	end
	check(
		"head-on wall",
		most > 0.9 and last.gain >= 0 and last.gain < 0.05 and last.walk < GameConfig.Chaser.WalkSpeed + 1,
		string.format("gain %.3f, after %.2f", last.gain, most)
	)
	wall:Destroy()

	wall = solid("SprintTestWall", Vector3.new(ARENA_X + 13, 5, -40), Vector3.new(2, 10, 140))
	task.wait(1)
	-- 30 degrees to the wall's face.
	local graze = { duration = 4.5, segments = { at(0, { yaw = -30, sprint = false }), at(1, { yaw = -30 }) } }
	log = sprintingPart(run(player, graze))
	last = log[#log] or { gain = -1, position = Vector3.zero }
	check(
		"30 degree graze along a wall",
		last.gain == 1 and last.position.X > ARENA_X + 9,
		string.format("gain %.2f at %.1f from the wall", last.gain, ARENA_X + 12 - last.position.X)
	)
	wall:Destroy()

	local grab = walkThenSprint(4)
	task.delay(2 + 2.5, function()
		PlayerState.setStatus(player, "Grabbed")
	end)
	log = run(player, grab)
	local found
	for index = 2, #log do
		if log[index].status == "Grabbed" and log[index - 1].status ~= "Grabbed" then
			found = { log[index - 1].gain, log[index].gain }
			break
		end
	end
	check(
		"Grabbed zeroes the gain on its first step",
		found ~= nil and found[1] > 0 and found[2] == 0,
		if found then `gain {found[1]} then {found[2]}` else "no grabbed step seen"
	)

	become(player, "Student", "Alive")
	local _, result = run(player, walkThenSprint(4))
	local add = GameConfig.View.FieldOfView + GameConfig.View.SprintViewAdd
	check("Student view widens", math.abs(result.fovMax - add) < 0.05, string.format("peak %.2f", result.fovMax))
	check(
		"Student view bobs, never above eye height",
		result.bobMin < -0.07 and result.bobMin >= -GameConfig.View.BobHeight - 0.02 and result.bobMax <= 0.02,
		string.format("from %.3f to %.3f studs", result.bobMin, result.bobMax)
	)
	local still = walkThenSprint(4)
	still.reduced = true
	_, result = run(player, still)
	check(
		"reduced motion",
		result.fovMax == GameConfig.View.FieldOfView and result.bobMin > -0.02,
		string.format("view %.2f, lowest bob %.3f", result.fovMax, result.bobMin)
	)

	become(player, "Chaser", "Alive")
	local chaser = player.Character :: Model
	chaser:SetAttribute("SpottedChase", true)
	local chaseLog, chaseResult = run(player, walkThenSprint(4))
	chaser:SetAttribute("SpottedChase", false)
	local seconds = buildUp(chaseLog, GameConfig.Chaser.ChaseSpeed)
	check("Chaser builds up to 27 in a chase", seconds >= 1.4 and seconds <= 1.6, string.format("%.3f s", seconds))
	check(
		"Chaser view never widens",
		chaseResult.fovMin == GameConfig.View.FieldOfView and chaseResult.fovMax == GameConfig.View.FieldOfView,
		string.format("%.2f to %.2f", chaseResult.fovMin, chaseResult.fovMax)
	)
	become(player, "Student", "Alive")
	say(`top speeds: Student {top}, Chaser {GameConfig.Chaser.ChaseSpeed}`)
end

-- Why the two sides first differ in a run, up to a step. OURS: our own values differ while the body
-- is still in the same place. ENGINE: the body parts first, or the client skipped or repeated a step.
local function cause(server: { any }, client: any, upTo: number): (string, string)
	local ours: { [number]: any }, predicted: { [number]: any } = {}, {}
	for _, record in server do
		ours[record.k] = record
	end
	local first, last = math.huge, 0
	for _, record in client.first do
		if predicted[record.k] then
			if record.k <= upTo then
				return "ENGINE", `the client repeated step {record.k}`
			end
		else
			predicted[record.k] = record
			first, last = math.min(first, record.k), math.max(last, record.k)
		end
	end
	for k = first, math.min(last, upTo) do
		local mine, theirs = predicted[k], ours[k]
		if not mine then
			return "ENGINE", `the client skipped step {k}`
		end
		if not theirs then
			continue
		end
		if (mine.position - theirs.position).Magnitude > 0.05 then
			return "ENGINE", `positions part at step {k} with every value the same`
		end
		for _, key in { "actions", "gain", "walk", "sharp", "blocked", "stamina", "tired" } do
			local a, b = mine[key], theirs[key]
			local differs = if type(a) == "number" then math.abs(a - b) > 1e-4 else a ~= b
			if differs then
				return "OURS", `{key} is {a} here and {b} on the server at step {k}`
			end
		end
	end
	return "UNKNOWN", "no difference found in the record"
end

-- Turning is what once made a runner stutter on other screens, and running at exactly 0 degrees hid
-- it, so the runs take these in turn. x is where to start from, to stay on the floor.
local ROUTES: { { name: string, x: number, yaw: number, turn: { [string]: any }? } } = {
	{ name = "straight at 0", x = ARENA_X, yaw = 0 },
	{ name = "straight at 90", x = ARENA_X + 50, yaw = 90 },
	{ name = "straight at 37", x = ARENA_X + 40, yaw = 37 },
	{ name = "turning 60 a second", x = ARENA_X, yaw = 0, turn = { yaw = 90, rate = 60 } },
	{ name = "turning 360 a second", x = ARENA_X, yaw = 0, turn = { yaw = 180, rate = 360 } },
	{ name = "180 at once", x = ARENA_X, yaw = 0, turn = { yaw = 180 } },
}
local FROZEN_SHARE = 0.05
local STALL = 0.1 -- seconds in one frame
local TRIES = 4

local block: Part
local blockSlide: LinearVelocity

local function makeBlock()
	block = Instance.new("Part")
	block.Name = "SprintTestBlock"
	block.Size = Vector3.new(2, 2, 2)
	block.CanCollide = false
	block.Anchored = true
	local attachment = Instance.new("Attachment")
	attachment.Parent = block
	blockSlide = Instance.new("LinearVelocity")
	blockSlide.Attachment0 = attachment
	blockSlide.MaxForce = math.huge
	blockSlide.VectorVelocity = Vector3.new(0, 0, -GameConfig.Student.SprintSpeed)
	blockSlide.Parent = block
	local upright = Instance.new("AlignOrientation")
	upright.Mode = Enum.OrientationAlignmentMode.OneAttachment
	upright.Attachment0 = attachment
	upright.RigidityEnabled = true
	upright.Parent = block
	block.Parent = Workspace
end

local function resetBlock()
	block.Anchored = true
	block.CFrame = CFrame.new(ARENA_X + 45, 6, 30)
end

local function route4(index: number): any
	local shape = ROUTES[(index - 1) % #ROUTES + 1]
	local route =
		{ duration = 4, segments = { at(0, { yaw = shape.yaw, sprint = false }), at(1, { yaw = shape.yaw }) } }
	if shape.turn then
		table.insert(route.segments, at(2.6, shape.turn))
	end
	return route
end

type Side = { counts: boolean, ok: boolean }

-- One run seen from both screens. For each screen, returns whether it counts, and whether it stayed
-- within its limit.
local function watched(
	runner: Player,
	watcher: Player,
	name: string,
	bypass: boolean,
	index: number
): { [string]: Side }
	local shape = ROUTES[(index - 1) % #ROUTES + 1]
	runner:SetAttribute("SprintTestBypass", bypass)
	resetBlock()
	place(runner, shape.x, 30, shape.yaw)
	local log = {}
	logs[runner] = log
	local seen: any = nil
	task.spawn(function()
		seen = ask:InvokeClient(watcher, "watch", runner.UserId, 4.5)
	end)
	block.Anchored = false
	local result = ask:InvokeClient(runner, "drive", route4(index))
	while not seen do
		task.wait(0.1)
	end
	task.wait(0.5)
	logs[runner] = nil
	runner:SetAttribute("SprintTestBypass", false)

	local sides: { [string]: Side } = {
		runner = { counts = result.fps >= 30, ok = result.jerk <= 0.2 },
		watcher = {
			counts = seen.fps >= 30 and seen.slowest < STALL,
			ok = seen.jump <= 1 and seen.moving > 0 and seen.frozen <= seen.moving * FROZEN_SHARE,
		},
	}
	local under = {}
	for who, side in sides do
		if not side.counts then
			local stalled = who == "watcher" and seen.fps >= 30
			table.insert(under, `{who} ({if stalled then "its own screen froze" else "under 30 FPS"})`)
		end
	end
	say(
		string.format(
			"%s, %s: runner view %.3f, watcher %.3f (raw %.3f, block %.3f), frozen %d of %d, FPS %.0f and %.0f, %d rollbacks%s",
			name,
			shape.name,
			result.jerk,
			seen.jump,
			seen.raw,
			seen.block,
			seen.frozen,
			seen.moving,
			result.fps,
			seen.fps,
			result.rollbacks,
			if #under == 0 then "" else `, NOT COUNTED for {table.concat(under, " and ")}`
		)
	)
	-- How long the server itself paused, at worst. It should step 60 times a second.
	local pause, pausedAt = 0, 0
	for step = 2, #log do
		local gap = log[step].clock - log[step - 1].clock
		if gap > pause then
			pause, pausedAt = gap, log[step].k
		end
	end
	say(
		string.format(
			"  server's longest pause %.0f ms at step %d, watcher's slowest frame %.0f ms",
			pause * 1000,
			pausedAt,
			seen.slowest * 1000
		)
	)
	local found: { [string]: { any } } = { runner = result.jerks, watcher = seen.jumps }
	for who, list in found do
		for _, jump in list do
			local label, why = cause(log, result, jump.k + 12)
			say(string.format("  %s jump %.3f at step %d: %s, %s", who, jump.size, jump.k, label, why))
			if jump.trail then
				say(`  studs/ms of the frames up to it: {jump.trail}`)
			end
		end
	end
	return sides
end

local function networked(runner: Player, watcher: Player)
	makeBlock()
	resetBlock()
	become(runner, "Student", "Alive")
	become(watcher, "Student", "Alive")
	place(watcher, ARENA_X + 30, 20, 0)
	local runs = (Workspace:GetAttribute("SprintTestRuns") or AC4_RUNS) :: number
	for _, player in { runner, watcher } do
		say(string.format("%s ping %.0f ms", player.Name, (ask:InvokeClient(player, "ping") :: number) * 1000))
	end

	for _, after in { 4, 40 } do
		-- Placing takes 2 s and the route walks for 1 s before it sprints.
		task.wait(math.max(0, joined[runner] + after - 3 - os.clock()))
		local since = os.clock() - joined[runner] + 3
		watched(runner, watcher, string.format("REPORT, not judged: start %.0f s after joining", since), false, 1)
	end

	-- Studio slows a window that is not in front to about 15 FPS, so each screen's runs are counted
	-- while the player in front has that part. Bring either player's window to the front, once.
	local totals = {}
	for _, who in { "watcher", "runner" } do
		local total = { build = { counted = 0, over = 0 }, constant = { counted = 0, over = 0 } }
		totals[who] = total
		local rates: { [Player]: number } = {}
		for _, player in { runner, watcher } do
			rates[player] = ask:InvokeClient(player, "fps")
		end
		local fastest = if who == "watcher" then watcher else runner
		local other = if who == "watcher" then runner else watcher
		if rates[other] > rates[fastest] then
			runner, watcher = watcher, runner
		end
		place(watcher, ARENA_X + 30, 20, 0)
		say(`counting the {who}'s screen; the runner is {runner.Name}`)
		for index = 1, runs do
			for _, kind in { "build", "constant" } do
				-- The same route again, so that every route is counted as often.
				for _ = 1, TRIES do
					local side = watched(runner, watcher, `{kind} run {index}`, kind == "constant", index)[who]
					if side.counts then
						total[kind].counted += 1
						total[kind].over += if side.ok then 0 else 1
						break
					end
				end
			end
		end
	end
	for who, limit in { runner = "own view within 0.2 studs", watcher = "runner jumps within 1 stud and never freezes" } do
		local build, constant = totals[who].build, totals[who].constant
		check(
			`AC4 {who}: {limit}`,
			build.counted >= runs and constant.counted >= runs and build.over + constant.over == 0,
			`{build.over} of {build.counted} build-up runs over, {constant.over} of {constant.counted} at constant speed`
		)
	end

	-- The labels must be able to say OURS.
	place(runner, ARENA_X, 30, 0)
	ask:InvokeClient(runner, "wrong", true)
	local log = {}
	logs[runner] = log
	local result = ask:InvokeClient(runner, "drive", route4(1))
	task.wait(0.5)
	logs[runner] = nil
	ask:InvokeClient(runner, "wrong", false)
	local label, why = cause(log, result, math.huge)
	check("a forced wrong gain is labelled OURS", label == "OURS", `{label}, {why}`)
end

local function start()
	PureSprint(check)
	SprintBot.start()
	local floor = solid("SprintTestFloor", Vector3.new(ARENA_X, -1, -70), Vector3.new(120, 2, 240))
	floor.Locked = true

	while #readyPlayers == 0 do
		task.wait(0.2)
	end
	-- A second player who is slow to join must still be there for the two-client measurement.
	local deadline = os.clock() + 8
	while #readyPlayers < 2 and os.clock() < deadline do
		task.wait(0.2)
	end
	local runner, watcher = readyPlayers[1], readyPlayers[2]
	for _, player in readyPlayers do
		addInputs(player)
	end
	task.wait(1)

	stairs(runner)
	if watcher then
		networked(runner, watcher)
	else
		probe(runner)
		criteria(runner)
		rules(runner)
		say("SKIPPED AC4: needs a multiplayer test with 2 players")
	end
end

local function onPlayerAdded(player: Player)
	joined[player] = os.clock()
end
Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

-- After the movement step.
RunService:BindToAnimation(function()
	for player, log in logs do
		local record = SprintBot.record(player)
		if record then
			table.insert(log, record)
		end
	end
end, Enum.StepFrequency.Hz60, 3001)

local ok, err = xpcall(start :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
