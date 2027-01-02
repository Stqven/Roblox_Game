-- Test only, built by wall.project.json and never published. Drives a real client and prints PASS,
-- FAIL and SKIPPED lines for the wall run, judged by the server's own record of each step, and by
-- what the client predicted and showed. No key is needed.
--
-- The wall jump's sections are jump, jumpRules, ceiling, jumpInterrupts, jumpView and jumpPrediction.
--
-- A plain Play checks everything but the prediction. For that, set the inbound and outbound minimum
-- delay in Studio's NetworkSettings to 75 ms each, run it again, and set them back to 0 afterwards.
-- To run some sections only, set the WallTestOnly attribute on Workspace to their names before
-- Play, as printed after ---, with spaces or commas between. Whether the lean is comfortable, the
-- hand reads as touching, the steps sound sharper and the stripe is seen early is for people to
-- judge.
--
-- The engine drops a WallTestOnly longer than 50 characters at Play, and everything runs.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local WallBot = require(ReplicatedStorage:WaitForChild("WallTestShared").WallBot)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local PureWall = require(script.Parent:WaitForChild("PureWall") :: ModuleScript) :: any

local WALL = GameConfig.Wall
local TILT = GameConfig.View.WallTilt
local RUNS = 5
local FACE = 1.6 -- studs from the runner's line to a test wall's face
local DELAYED = 0.14 -- s, the round trip that shows the delay is set
local ROLES = { "Student", "Chaser" }
local SIDES = { 1, -1 }
local SIDE_NAMES = { [1] = "right", [-1] = "left" }
-- The gym's clear lane, where the test walls are built.
local START_Z, JUMP_Z, WALL_Z = 40, -26, -30
local FAR_X = 300
-- A floor of its own for the jumps, clear of the gym's walls, which a flight could run onto.
local JUMP_X = -300
local TRIES = 10
local PAIR_HALF = 6 -- studs from the middle to each of two walls 12 apart

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[WallTest] {text}`)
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
ask.Name = "WallTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "WallTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	if not table.find(readyPlayers, player) then
		table.insert(readyPlayers, player)
	end
end)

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
		local found = player:WaitForChild(contextName, 10) :: Instance
		for _, name in { "Sprint", "Slide", "Jump" } do
			testBinding(found:FindFirstChild(name) :: Instance)
		end
	end
end

local built: { Instance } = {}

local function solid(name: string, frame: CFrame, size: Vector3, tagged: boolean, class: string?): BasePart
	local part = Instance.new(class or "Part") :: BasePart
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = frame
	-- Before parenting, so that it arrives at a client already tagged.
	if tagged then
		part:AddTag("WallRunnable")
	end
	part.Parent = Workspace:FindFirstChild("Map")
	table.insert(built, part)
	return part
end

-- A wall on one side of the runner's line at x, from z0 north to z1.
local function wall(side: number, z0: number, z1: number, x: number?, name: string?): BasePart
	local centre = Vector3.new((x or 0) + side * (FACE + 1), 10, (z0 + z1) / 2)
	return solid(name or "WallTestWall", CFrame.new(centre), Vector3.new(2, 20, z0 - z1), true)
end

local function clear()
	for _, part in built do
		part:Destroy()
	end
	table.clear(built)
end

-- A change of role fills the stamina bar.
local function place(player: Player, role: string, x: number, z: number, height: number, yaw: number)
	ask:InvokeClient(player, "face", yaw)
	PlayerState.setRole(player, "None")
	PlayerState.setStatus(player, "Alive")
	task.wait(0.2)
	PlayerState.setRole(player, role)
	local character = player.Character :: Model
	-- Only a chase lets the Chaser run.
	character:SetAttribute("SpottedChase", role == "Chaser")
	local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	local above = root.Size.Y / 2 + humanoid.HipHeight
	character:PivotTo(CFrame.new(x, height + above + 0.1, z) * CFrame.Angles(0, math.rad(yaw), 0))
	task.wait(1.5)
end

type Result = {
	log: { any }, -- the server's
	client: { any },
	samples: { any },
	fps: number,
	rollbacks: number,
	steps: number,
	landings: number,
	loaded: boolean?,
	timedOut: boolean,
	phase: number,
}

local function run(player: Player, route: any, options: { [string]: any }?): Result
	local set: { [string]: any } = options or {}
	place(player, set.role or "Student", set.x or 0, set.z or START_Z, set.height or 0, route.yaw or 0)
	if set.wait then
		task.wait(set.wait)
	end
	WallBot.record(player)
	if set.during then
		task.spawn(set.during)
	end
	local result = ask:InvokeClient(player, "drive", route)
	task.wait(0.5)
	result.client = result.log
	result.log = WallBot.take(player)
	return result
end

local function phase(changes: { [string]: any }): { [string]: any }
	local made: { [string]: any } = { move = 0, sprint = true }
	for key, value in changes do
		made[key] = value
	end
	if made.move == false then
		made.move = nil
	end
	return made
end

-- Sprints to jumpZ, jumps, and goes on until the run is over. during changes what is held in the run.
local function jumpRoute(jumpZ: number, south: boolean?, during: { [string]: any }?): { [string]: any }
	local held: { [string]: any } = { ended = true, most = 3 }
	for key, value in during or {} do
		held[key] = value
	end
	return {
		yaw = if south then 180 else 0,
		phases = {
			phase({ z = jumpZ, south = south }),
			phase({ takeoff = true, time = 0.1 }),
			phase({ running = true, most = 1 }),
			phase(held),
			phase({ sprint = false, move = false, time = 0.6 }),
		},
	}
end

type Span = {
	first: any,
	last: any, -- the first step after it
	duration: number,
	drop: number,
	distance: number,
	steps: { any },
}

-- The runs in a log.
local function runs(log: { any }): { Span }
	local found: { Span } = {}
	local steps: { any } = {}
	for _, entry in log do
		if entry.running then
			table.insert(steps, entry)
		elseif #steps > 0 then
			local first = steps[1]
			local moved = entry.position - first.position
			table.insert(found, {
				first = first,
				last = entry,
				duration = entry.t - first.startedAt,
				drop = -moved.Y,
				distance = Vector3.new(moved.X, 0, moved.Z).Magnitude,
				steps = steps,
			})
			steps = {}
		end
	end
	return found
end

local function span(values: { number }): string
	if #values == 0 then
		return "no runs"
	end
	return string.format("%.3f to %.3f", math.min(table.unpack(values)), math.max(table.unpack(values)))
end

local function within(values: { number }, count: number, low: number, high: number): boolean
	local ok = #values >= count
	for _, value in values do
		ok = ok and value >= low and value <= high
	end
	return ok
end

-- How often the bar flashed during a log.
local function flashes(log: { any }): number
	local count = 0
	for index = 2, #log do
		count += if log[index].refusedAt ~= log[index - 1].refusedAt then 1 else 0
	end
	return count
end

local function lowestStamina(log: { any }): number
	local lowest = math.huge
	for _, entry in log do
		lowest = math.min(lowest, entry.stamina or math.huge)
	end
	return lowest
end

-- The most stamina lost in one step, which a run's cost would be.
local function largestSpend(log: { any }): number
	local most = 0
	for index = 2, #log do
		most = math.max(most, log[index - 1].stamina - log[index].stamina)
	end
	return most
end

local function gymWalls(player: Player)
	-- The pair walls, run southwards, which puts the east one on the left.
	for _, role in ROLES do
		for _, side in SIDES do
			local x = if side == 1 then -32 + FACE else -20 - FACE
			local good, durations = 0, {}
			for _ = 1, RUNS do
				local result = run(player, jumpRoute(-79, true), { role = role, x = x, z = -98 })
				local found = runs(result.log)
				if found[1] then
					table.insert(durations, found[1].duration)
					good += if found[1].first.side == side and found[1].duration >= 0.5 then 1 else 0
				end
			end
			check(
				`AC1 {role} runs the gym wall on the {SIDE_NAMES[side]}`,
				good == RUNS,
				`{good} of {RUNS}, {span(durations)} s`
			)
		end
	end

	-- Walls that aren't tagged.
	for _, role in ROLES do
		for _, side in SIDES do
			solid("WallTestBare", CFrame.new(side * (FACE + 1), 10, -60), Vector3.new(2, 20, 60), false)
			local route = {
				yaw = 0,
				phases = {
					phase({ z = JUMP_Z }),
					phase({ takeoff = true, time = 0.1 }),
					phase({ time = 1.2 }),
				},
			}
			local result = run(player, route, { role = role })
			check(
				`AC1 {role}: no run on an untagged wall on the {SIDE_NAMES[side]}`,
				#runs(result.log) == 0 and largestSpend(result.log) < 1 and flashes(result.log) == 0,
				`{#runs(result.log)} runs, {flashes(result.log)} flashes`
			)
			clear()
		end
	end

	-- Bodies beside the runner that are not part of the map, as other players are not.
	local bodies = {}
	for _, side in SIDES do
		for z = -28, -52, -3 do
			local body = Instance.new("Part")
			body.Name = "WallTestStandIn"
			body.Anchored = true
			body.Size = Vector3.new(1, 14, 2)
			body.CFrame = CFrame.new(side * 2.3, 7, z)
			body:AddTag("WallRunnable")
			body.Parent = Workspace
			table.insert(bodies, body)
		end
	end
	for _, role in ROLES do
		local result = run(player, jumpRoute(JUMP_Z), { role = role })
		check(
			`AC1 {role}: no run beside other bodies`,
			#runs(result.log) == 0,
			`{#runs(result.log)} runs, {#bodies} bodies tagged and outside the map`
		)
	end
	for _, body in bodies do
		body:Destroy()
	end

	-- The door frame, run northwards with the wall on the left. Its frame is between z -50 and -62.
	for _, role in ROLES do
		for _, case in { { "into the frame", -30 }, { "from a jump whose top is at it", -45 } } do
			local result = run(player, jumpRoute(case[2]), { role = role, x = -80 + FACE, z = -5 })
			local beyond, ran = 0, 0
			for _, entry in result.log do
				if entry.running then
					ran += 1
					beyond += if entry.position.Z < -50 and entry.position.Z > -62 then 1 else 0
				end
			end
			check(
				`AC1 {role}: a door frame {case[1]}`,
				beyond <= 2 and (case[2] ~= -30 or ran > 20),
				`{ran} running steps, {beyond} beside the frame or the opening`
			)
		end
	end
end

local function timing(player: Player)
	for _, role in ROLES do
		for _, side in SIDES do
			wall(side, WALL_Z, -90)
			for _, fps in { 60, 30 } do
				local durations, drops, distances, costs = {}, {}, {}, {}
				for _ = 1, RUNS * 2 do
					local route = jumpRoute(JUMP_Z)
					route.hold30 = fps == 30
					local result = run(player, route, { role = role })
					if math.abs(result.fps - fps) > 4 then
						say(string.format("%s run discarded at %.0f FPS", role, result.fps))
						continue
					end
					local found = runs(result.log)
					if #found == 1 then
						table.insert(durations, found[1].duration)
						table.insert(drops, found[1].drop)
						table.insert(distances, found[1].distance)
						table.insert(costs, found[1].first.stamina - found[1].last.stamina)
					else
						say(`{role}: {#found} runs, stopped at phase {result.phase}`)
					end
					if #durations >= RUNS then
						break
					end
				end
				local name = `{role}, {SIDE_NAMES[side]}, {fps} FPS`
				check(
					`AC2 {name} lasts 1.15 to 1.25 s`,
					within(durations, RUNS, 1.15, 1.25),
					`{#durations} runs, {span(durations)} s`
				)
				check(`AC2 {name} sinks 2.4 studs`, within(drops, RUNS, 2.2, 2.6), `{span(drops)} studs`)
				if role == "Student" then
					check(`AC2 {name} covers 27 to 31 studs`, within(distances, RUNS, 27, 31), `{span(distances)}`)
				else
					say(`REPORT AC2 {name} covers {span(distances)} studs`)
				end
				say(`REPORT {name}: stamina used during the run with sprint held {span(costs)}`)
			end
			clear()
		end
	end
end

local function walking(player: Player)
	local function walk(phases: { any }): { any }
		return { yaw = 0, phases = phases }
	end
	wall(1, -20, -90)
	for _, role in ROLES do
		local cases: { { any } } = {
			{ "a flat jump", {}, -22, 0, -36 },
			{ "off a ledge", {}, -25, 6, nil },
			{ "down a ramp then a jump", {}, -25, 4, -46 },
		}
		if role == "Chaser" then
			table.insert(cases, { "a quiet walk", { quiet = true }, -22, 0, -36 })
		end
		for _, case in cases do
			local props = {}
			-- The wall is 1.6 from the runner's line, so these are kept narrower.
			if case[1] == "off a ledge" then
				props = { solid("WallTestLedge", CFrame.new(0, 3, -30), Vector3.new(2.8, 6, 20), false) }
			elseif case[1] == "down a ramp then a jump" then
				props = {
					solid("WallTestTop", CFrame.new(0, 2, -25), Vector3.new(2.8, 4, 10), false),
					-- A wedge is high at its own +Z, here the south.
					solid("WallTestRamp", CFrame.new(0, 2, -37), Vector3.new(2.8, 4, 14), false, "WedgePart"),
				}
			end
			local started, spent, flashed, airborne = 0, 0, 0, 0
			for _ = 1, RUNS do
				local function held(changes: { [string]: any }): { [string]: any }
					changes.sprint = false
					changes.quiet = case[2].quiet
					return phase(changes)
				end
				local phases = if case[5]
					then {
						held({ z = case[5] }),
						held({ takeoff = true, time = 0.1 }),
						held({ time = 1.2 }),
					}
					else { held({ z = -52 }), held({ time = 0.5 }) }
				local result = run(player, walk(phases), { role = role, z = case[3], height = case[4] })
				started += #runs(result.log)
				spent += if lowestStamina(result.log) < GameConfig.Stamina.Max then 1 else 0
				flashed += flashes(result.log)
				for _, entry in result.log do
					if entry.state == "Freefall" and entry.fall >= 0 then
						airborne += 1
						break
					end
				end
			end
			check(
				`AC3 {role}: no run from {case[1]}`,
				started == 0 and spent == 0 and flashed == 0 and airborne == RUNS,
				`{started} runs, {spent} spent stamina, {flashed} flashes, fell in {airborne} of {RUNS}`
			)
			for _, part in props do
				part:Destroy()
			end
		end
	end
	clear()
end

local function stamina(player: Player)
	wall(1, WALL_Z, -90)
	player:SetAttribute("WallTestStamina", 9.9)
	local short = run(player, jumpRoute(JUMP_Z))
	local least = lowestStamina(short.log)
	check(
		"9.9 stamina is refused, once, and nothing is spent",
		#runs(short.log) == 0 and flashes(short.log) == 1 and least >= 9.9 - GameConfig.Stamina.StudentDrain / 60 - 1e-3,
		string.format("%d runs, %d flashes, lowest %.2f", #runs(short.log), flashes(short.log), least)
	)
	player:SetAttribute("WallTestStamina", WALL.RunCost)
	local enough = run(player, jumpRoute(JUMP_Z))
	local found = runs(enough.log)
	check(
		"10 stamina runs in full",
		#found == 1 and found[1].duration >= 1.15 and found[1].first.stamina < 0.5,
		if found[1]
			then string.format("%.3f s, %.2f left at the start", found[1].duration, found[1].first.stamina)
			else "no run"
	)
	player:SetAttribute("WallTestStamina", 100)
	for _, sprinting in { true, false } do
		local during = if sprinting then nil else { sprint = false }
		local result = run(player, jumpRoute(JUMP_Z, false, during))
		found = runs(result.log)
		-- The lowest in the run, as recovery begins a second after the cost and the run is longer.
		local left = -1
		if found[1] then
			left = math.huge
			for _, entry in result.log do
				if entry.running then
					left = math.min(left, entry.stamina)
				end
			end
		end
		local wanted = if sprinting then 100 - WALL.RunCost - 24 else 100 - WALL.RunCost
		check(
			`with sprint {if sprinting then "held it drains in the run" else "let go it does not"}`,
			found[1] ~= nil and math.abs(left - wanted) <= 1,
			string.format("%.2f left, wanted about %d", left, wanted)
		)
	end
	player:SetAttribute("WallTestStamina", nil)
	clear()
end

local function rules(player: Player)
	-- An inside corner, with a second tagged wall across the way.
	wall(1, WALL_Z, -90)
	solid("WallTestCross", CFrame.new(-2.2, 10, -52.5), Vector3.new(7.6, 20, 1), true)
	local result = run(player, jumpRoute(JUMP_Z))
	local found = runs(result.log)
	local final = result.log[#result.log]
	local at = if found[1] then found[1].last.position.Z else 0
	local closed = found[1] ~= nil and found[1].last.closed
	check(
		"an inside corner ends it until landing",
		#found == 1 and closed and at > -51 and at < -48 and not final.closed,
		string.format(
			"%d runs, ended at z %.2f, closed %s, open after landing %s",
			#found,
			at,
			tostring(closed),
			tostring(not final.closed)
		)
	)
	clear()

	-- One wall ends and another begins on the other side.
	wall(1, WALL_Z, -44)
	wall(-1, -44, -90)
	result = run(player, jumpRoute(JUMP_Z, false, { ended = false, time = 1.5 }))
	found = runs(result.log)
	check(
		"another wall may be run before landing",
		#found == 2 and found[1].first.side == 1 and found[2].first.side == -1 and found[2].first.used == 2,
		`{#found} runs`
	)
	clear()

	-- The same long wall, run again after landing.
	wall(1, WALL_Z, -150)
	local route = jumpRoute(JUMP_Z)
	route.phases = {
		route.phases[1],
		route.phases[2],
		route.phases[3],
		route.phases[4],
		phase({ time = 0.6 }),
		phase({ takeoff = true, time = 0.1 }),
		phase({ running = true, most = 1 }),
		phase({ time = 1.5 }),
	}
	-- Kept full between the runs, as the sprint and the first run use nearly all of it.
	player:SetAttribute("WallTestStamina", 100)
	result = run(player, route)
	player:SetAttribute("WallTestStamina", nil)
	found = runs(result.log)
	check("after landing the same wall may be run again", #found == 2 and found[2].first.used == 1, `{#found} runs`)
	clear()

	-- Three parts that meet are one wall.
	for index = 0, 2 do
		wall(1, WALL_Z - 20 * index, WALL_Z - 20 * (index + 1))
	end
	result = run(player, jumpRoute(JUMP_Z))
	found = runs(result.log)
	check(
		"three flush parts are one wall",
		#found == 1 and found[1].duration >= 1.15 and found[1].last.used <= 1,
		if found[1] then string.format("%d runs, %.3f s", #found, found[1].duration) else "no run"
	)
	clear()

	-- Leaning over the runner, its face 1.9 away at the top of a jump.
	for _, case in { { 14, 1 }, { 16, 0 } } do
		local lean = math.rad(case[1])
		local face = Vector3.new(1.9, 9, -60)
		local centre = face + Vector3.new(math.cos(lean), math.sin(lean), 0) * 0.5
		solid("WallTestLean", CFrame.new(centre) * CFrame.Angles(0, 0, lean), Vector3.new(1, 12, 60), true)
		result = run(player, jumpRoute(-34))
		found = runs(result.log)
		check(`a wall leaning {case[1]} degrees`, #found == case[2], `{#found} runs`)
		clear()
	end

	wall(1, WALL_Z, -90)
	local function one(name: string, during: any, low: number, high: number)
		local routed = jumpRoute(JUMP_Z)
		routed.phases = {
			routed.phases[1],
			routed.phases[2],
			routed.phases[3],
			phase({ time = 0.3 }),
			phase(during),
		}
		local outcome = run(player, routed)
		local spans = runs(outcome.log)
		check(
			name,
			#spans == 1 and spans[1].duration >= low and spans[1].duration <= high,
			if spans[1] then string.format("%d runs, %.3f s", #spans, spans[1].duration) else "no run"
		)
	end
	one("a jump press leaves the wall", { jump = true, time = 1 }, 0.25, 0.45)
	one("steering away leaves the wall", { move = 45, time = 1 }, 0.3, 0.7)
	one("letting go of forward ends it", { move = false, time = 1 }, 0.3, 0.7)

	local spaced = jumpRoute(JUMP_Z, false, { jump = true })
	spaced.phases[2].jump = true
	spaced.phases[3].jump = true
	result = run(player, spaced)
	found = runs(result.log)
	check(
		"Space held since the jump does not end it",
		#found == 1 and found[1].duration >= 1.15,
		if found[1] then string.format("%.3f s", found[1].duration) else "no run"
	)

	local count = 0
	for _ in (player.Character :: Model):GetAttributes() do
		count += 1
	end
	check("fewer than 60 attributes on the character", count < 60, `{count}`)
	clear()
end

-- Waits for the character that SpawnService loads Players.RespawnTime after a death. Loading one here
-- too would have that one replace it in the middle of a later check.
local function respawn(player: Player)
	local dead = player.Character
	local limit = os.clock() + Players.RespawnTime + 10
	while (player.Character == dead or not player.Character) and os.clock() < limit do
		task.wait()
	end
	if player.Character == dead then
		player:LoadCharacterAsync()
	end
	task.wait(3)
end

local function interrupts(player: Player)
	wall(1, WALL_Z, -150)
	local cases: { { any } } = {
		{
			"being grabbed",
			function()
				PlayerState.setStatus(player, "Grabbed")
			end,
		},
		{
			"losing the role",
			function()
				PlayerState.setRole(player, "None")
			end,
		},
		{
			"anchoring",
			function(root: BasePart)
				root.Anchored = true
			end,
		},
		{
			"death",
			function(_root: BasePart, humanoid: Humanoid)
				humanoid.Health = 0
			end,
		},
	}
	for _, case in cases do
		local ran, stopped = false, false
		run(player, jumpRoute(JUMP_Z), {
			during = function()
				local character = player.Character :: Model
				local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
				local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
				local limit = os.clock() + 15
				while character:GetAttribute("WallRunning") ~= true and os.clock() < limit do
					task.wait()
				end
				ran = character:GetAttribute("WallRunning") == true
				task.wait(0.3)
				case[2](root, humanoid)
				task.wait(0.2)
				stopped = character:GetAttribute("WallRunning") == false
				root.Anchored = false
			end,
		})
		check(`{case[1]} ends it`, ran and stopped, `ran {ran}, stopped {stopped}`)
		if case[1] == "death" then
			respawn(player)
		end
	end
	clear()
end

-- Seconds from the first running frame, or the first after it, until a test of the sample holds.
local function after(samples: { any }, ending: boolean, holds: (any) -> boolean): number
	local from: number? = nil
	local ran = false
	for index, entry in samples do
		if not from then
			if not ending and entry.running then
				from = samples[math.max(1, index - 1)].t
			elseif ending and ran and not entry.running then
				from = samples[index - 1].t
			end
			ran = ran or entry.running
		end
		if from and holds(entry) then
			return entry.t - from
		end
	end
	return -1
end

local function view(player: Player)
	for _, side in SIDES do
		wall(side, WALL_Z, -90)
		local result = run(player, jumpRoute(JUMP_Z))
		local most, apart = 0, 0
		for _, entry in result.samples do
			most = math.max(most, entry.lean * side)
			-- On the floor a sprint rolls the view too.
			if entry.running then
				apart = math.max(apart, math.abs(entry.roll - entry.lean))
			end
		end
		local reached = after(result.samples, false, function(entry)
			return entry.lean * side >= TILT - 0.2
		end)
		local levelled = after(result.samples, true, function(entry)
			return entry.lean == 0
		end)
		local name = `wall on the {SIDE_NAMES[side]}`
		check(
			`AC4 {name}: the view leans 6 degrees away`,
			math.abs(most - TILT) <= 0.2 and apart <= 0.3,
			string.format("%.2f at most, drawn %.2f off it", most, apart)
		)
		check(
			`AC4 {name}: leaned and levelled in 0.1 to 0.2 s`,
			reached >= 0.1 and reached <= 0.2 and levelled >= 0.1 and levelled <= 0.2,
			string.format("%.3f s and %.3f s", reached, levelled)
		)
		check(`{name}: wall steps sound`, result.steps >= 4 and result.steps <= 6, `{result.steps} steps`)

		local route = jumpRoute(JUMP_Z)
		route.reduced = true
		result = run(player, route)
		local leaned, rolled, frames = 0, 0, 0
		for _, entry in result.samples do
			leaned = math.max(leaned, math.abs(entry.lean))
			if entry.running then
				rolled = math.max(rolled, math.abs(entry.roll))
				frames += 1
			end
		end
		check(
			`AC4 {name}: no lean with reduced motion`,
			frames > 20 and leaned == 0 and rolled < 0.01,
			string.format("lean %.3f, roll %.4f over %d running frames", leaned, rolled, frames)
		)

		for _, pitch in { 60, -60 } do
			local tipped = jumpRoute(JUMP_Z)
			tipped.pitch = pitch
			result = run(player, tipped)
			local off, steps = 0, 0
			for _, entry in result.log do
				if entry.running and entry.yaw then
					off = math.max(off, math.abs(math.deg(math.atan2(math.sin(entry.yaw), math.cos(entry.yaw)))))
					steps += 1
				end
			end
			check(
				`{name}, pitch {pitch}: the server's view yaw holds`,
				steps > 30 and off <= 0.5,
				string.format("%.3f degrees off over %d steps", off, steps)
			)
		end
		clear()
	end
end

local function hands(player: Player)
	for _, role in ROLES do
		for _, side in SIDES do
			wall(side, WALL_Z, -90)
			local route = jumpRoute(JUMP_Z)
			route.plane = { point = Vector3.new(side * FACE, 0, 0), normal = Vector3.new(-side, 0, 0) }
			local result = run(player, route, { role = role })
			local worst, frames, since = 0, 0, nil :: number?
			for _, entry in result.samples do
				since = if entry.running then since or entry.t else nil
				-- After the body has headed in and the pose has settled.
				if since and entry.t - since > 0.3 and entry.hand then
					worst = math.max(worst, entry.hand)
					frames += 1
				end
			end
			check(
				`{role}: the {SIDE_NAMES[side]} hand is on the wall`,
				frames > 20 and worst <= 0.5,
				string.format("at worst %.2f from it over %d frames", worst, frames)
			)
			clear()
		end
	end
end

local function stripes(player: Player)
	place(player, "Student", 0, START_Z, 0, 0)
	local found = ask:InvokeClient(player, "stripes")
	local good = 0
	for _, entry in found do
		local ok = math.abs(entry[2] - GameConfig.View.StandEyeHeight) < 0.01 and entry[3] == true
		good += if ok then 1 else 0
		say(string.format("%s: stripe at %.2f", entry[1], entry[2]))
	end
	check("a stripe at eye height on every tagged gym part", #found == 7 and good == 7, `{good} of {#found}`)
end

-- The wall jump. Sides and faces are measured from a middle line, which is JUMP_X here.
local function jumpFloor()
	solid("WallTestFloor", CFrame.new(JUMP_X, -2, -80), Vector3.new(100, 4, 300), false)
end

-- A wall whose face is this far to one side of the middle line, from z0 north to z1.
local function faced(side: number, face: number, z0: number, z1: number, height: number?): BasePart
	local tall = height or 60
	local centre = Vector3.new(JUMP_X + side * (face + 1), tall / 2, (z0 + z1) / 2)
	return solid("WallTestWall", CFrame.new(centre), Vector3.new(2, tall, z0 - z1), true)
end

-- Where a runner's line is beside the wall on this side.
local function beside(side: number, face: number): number
	return JUMP_X + side * (face - FACE)
end

-- Sprints to jumpZ, jumps, holds the run for hold seconds and presses Space. Then the tail.
local function wallJumpRoute(jumpZ: number, south: boolean?, hold: number, tail: { any }?): { [string]: any }
	local phases = {
		phase({ z = jumpZ, south = south }),
		phase({ takeoff = true, time = 0.1 }),
		phase({ running = true, most = 1 }),
		phase({ time = hold }),
		phase({ jump = true, time = 0.1 }),
	}
	for _, each in tail or { phase({ time = 1.2 }) } do
		table.insert(phases, each)
	end
	return { yaw = if south then 180 else 0, phases = phases }
end

-- The steps on which a wall jump was made.
local function launchesIn(log: { any }): { number }
	local found = {}
	for index = 2, #log do
		if log[index].jumps > log[index - 1].jumps then
			table.insert(found, index)
		end
	end
	return found
end

local function runFrom(log: { any }, from: number): number?
	for index = from + 1, #log do
		if log[index].running then
			return index
		end
	end
	return nil
end

local function onFloor(entry: any): boolean
	return entry.state == "Running" or entry.state == "Landed" or entry.state == "RunningNoPhysics"
end

-- One try of a jump from the wall on a side: how much higher the run on the far wall began than the
-- jump did, or nil with no run there, and whether the body ended on the floor.
local function crossing(result: Result, side: number): (boolean, number?, boolean)
	local log = result.log
	local launch = launchesIn(log)[1]
	if not launch or log[launch - 1].side ~= side then
		return false, nil, false
	end
	local landed = onFloor(log[#log])
	local far = runFrom(log, launch)
	if not far or log[far].side ~= -side then
		return true, nil, landed
	end
	return true, log[far].position.Y - log[launch].position.Y, landed
end

local function jumps(player: Player)
	-- The gym's pair walls, 12 apart, run southwards.
	for _, role in ROLES do
		for _, side in SIDES do
			local x = if side == 1 then -32 + FACE else -20 - FACE
			local good, rises = 0, {}
			for _ = 1, TRIES do
				local result = run(player, wallJumpRoute(-79, true, 0.15), { role = role, x = x, z = -98 })
				local jumped, rise = crossing(result, side)
				if jumped and rise then
					table.insert(rises, rise)
					good += if rise >= -0.05 then 1 else 0
				end
			end
			check(
				`AC1 {role}, 12 apart, from the {SIDE_NAMES[side]}: arrives no lower`,
				good == TRIES,
				`{good} of {TRIES}, rose {span(rises)} studs`
			)
		end
	end

	-- 20 apart: lower, or on the floor. The gym's own hallway first, then two test walls.
	local function wide(name: string, role: string, side: number, route: any, options: { [string]: any })
		local good, crossed, rises = 0, 0, {}
		for _ = 1, TRIES do
			local result = run(player, route, options)
			local jumped, rise, landed = crossing(result, side)
			if jumped then
				if rise then
					crossed += 1
					table.insert(rises, rise)
					good += if rise < 0 then 1 else 0
				else
					good += if landed then 1 else 0
				end
			end
		end
		check(
			`AC1 {role}, {name}, from the {SIDE_NAMES[side]}: lower or on the floor`,
			good == TRIES,
			`{good} of {TRIES}, {crossed} reached the far wall, rose {span(rises)}`
		)
	end
	for _, role in ROLES do
		for _, side in SIDES do
			local x = if side == 1 then 31 + FACE else 51 - FACE
			local tail = { phase({ time = 1.5 }) }
			local route = wallJumpRoute(-154, true, 0.15, tail)
			wide("the 20 hallway", role, side, route, { role = role, x = x, z = -179 })
		end
	end
	jumpFloor()
	for _, role in ROLES do
		for _, side in SIDES do
			faced(side, 10, WALL_Z, -150)
			faced(-side, 10, WALL_Z, -150)
			local route = wallJumpRoute(JUMP_Z, false, 0.15, { phase({ time = 1.5 }) })
			wide("test walls", role, side, route, { role = role, x = beside(side, 10) })
			clear()
			jumpFloor()
		end
	end
	clear()
end

local function jumpRules(player: Player)
	player:SetAttribute("WallTestStamina", 100)
	local function press(): { [string]: any }
		return phase({ jump = true, time = 0.05 })
	end
	local function reach(): { [string]: any }
		return phase({ running = true, most = 1 })
	end
	local function held(): { [string]: any }
		return phase({ time = 0.15 })
	end

	for _, side in SIDES do
		local x = beside(side, PAIR_HALF)
		local name = `first wall on the {SIDE_NAMES[side]}`

		-- Wall A, then B across, then C on A's side, set back so that it counts as another wall.
		jumpFloor()
		faced(side, PAIR_HALF, WALL_Z, -52)
		faced(-side, PAIR_HALF, WALL_Z, -150)
		faced(side, PAIR_HALF + 1.5, -52, -150)
		local route = wallJumpRoute(
			JUMP_Z,
			false,
			0.15,
			{ reach(), held(), press(), reach(), held(), press(), phase({ time = 2 }) }
		)
		local result = run(player, route, { x = x })
		local found = runs(result.log)
		local third = found[3]
		local spent = if third then largestSpend(third.steps) else -1
		check(
			`AC2 a third jump is refused, {name}`,
			#found == 3
				and #launchesIn(result.log) == 2
				and third.duration >= 1.15
				and spent < 1
				and flashes(result.log) == 0,
			string.format(
				"%d runs, %d jumps, third run %.3f s, most spent in a step of it %.2f",
				#found,
				#launchesIn(result.log),
				if third then third.duration else -1,
				spent
			)
		)
		clear()

		-- A, B and back towards A.
		jumpFloor()
		faced(side, PAIR_HALF, WALL_Z, -150)
		faced(-side, PAIR_HALF, WALL_Z, -150)
		route = wallJumpRoute(
			JUMP_Z,
			false,
			0.15,
			{ reach(), held(), press(), phase({ time = 0.35 }), press(), phase({ time = 1.5 }) }
		)
		result = run(player, route, { x = x })
		found = runs(result.log)
		check(
			`AC2 no run on, or jump from, the same wall again, {name}`,
			#found == 2 and #launchesIn(result.log) == 2 and flashes(result.log) == 0,
			`{#found} runs, {#launchesIn(result.log)} jumps`
		)
		local last = result.log[#result.log]
		check(
			`landing clears the jumps and the flight, {name}`,
			onFloor(last) and last.jumps == 0 and last.launch == Vector3.zero and last.used == 0,
			`{last.state}, {last.jumps} jumps, {last.used} walls used`
		)

		-- Held from the press, through the arrival on the far wall.
		route = wallJumpRoute(JUMP_Z, false, 0.15, { phase({ jump = true, time = 1.2 }) })
		result = run(player, route, { x = x })
		found = runs(result.log)
		check(
			`Space held through a jump jumps once, {name}`,
			#found == 2 and #launchesIn(result.log) == 1,
			`{#found} runs, {#launchesIn(result.log)} jumps`
		)
		clear()
	end

	-- The grace time. The run ends with its wall, high up, as the runner came off a platform.
	jumpFloor()
	solid("WallTestLedge", CFrame.new(JUMP_X, 3, 8.5), Vector3.new(2.8, 6, 73), false)
	faced(1, FACE, WALL_Z, -44, 30)
	for _, case in { { "0.1 s after the run", 0.05, 0.05, 0.15, 1 }, { "0.2 s after it", 0.18, 0.17, 0.3, 0 } } do
		local phases = {
			phase({ z = JUMP_Z }),
			phase({ takeoff = true, time = 0.1 }),
			phase({ running = true, most = 1 }),
			phase({ ended = true, most = 2 }),
			phase({ time = case[2] }),
			press(),
			phase({ time = 1.2 }),
		}
		local gap, launched, spent, airborne = -1, -1, -1, false
		-- The press has to fall in its window to show anything.
		for _ = 1, 5 do
			local result = run(player, { yaw = 0, phases = phases }, { x = JUMP_X, height = 6 })
			local ended: number? = nil
			for index = 2, #result.log do
				local entry = result.log[index]
				if not ended and result.log[index - 1].running and not entry.running then
					ended = index
				end
				if ended and entry.jumpPressed then
					gap = entry.t - result.log[ended].t
					airborne = not onFloor(result.log[index - 1])
					spent = result.log[index - 1].stamina - entry.stamina
					break
				end
			end
			launched = #launchesIn(result.log)
			if gap >= case[3] and gap <= case[4] and airborne then
				break
			end
		end
		local jumped = case[5] == 1
		check(
			`a press {case[1]} {if jumped then "jumps" else "is refused"}`,
			gap >= case[3]
				and gap <= case[4]
				and airborne
				and launched == case[5]
				and (if jumped then spent >= WALL.JumpCost - 0.5 else spent < 1),
			string.format("%.3f s after, airborne %s, %d jumps, %.2f spent", gap, tostring(airborne), launched, spent)
		)
	end
	clear()

	jumpFloor()
	faced(1, FACE, WALL_Z, -90, 20)
	player:SetAttribute("WallTestRunStamina", 9.9)
	local result = run(player, wallJumpRoute(JUMP_Z, false, 0.3, { phase({ time = 1.5 }) }), { x = JUMP_X })
	player:SetAttribute("WallTestRunStamina", nil)
	local found = runs(result.log)
	check(
		"under 10 stamina the run goes on, and the bar flashes once",
		#found == 1 and found[1].duration >= 1.15 and #launchesIn(result.log) == 0 and flashes(result.log) == 1,
		string.format(
			"%d runs, %.3f s, %d jumps, %d flashes",
			#found,
			if found[1] then found[1].duration else -1,
			#launchesIn(result.log),
			flashes(result.log)
		)
	)
	player:SetAttribute("WallTestStamina", nil)
	clear()
end

local function ceiling(player: Player)
	local height = 14
	for _, role in ROLES do
		for _, side in SIDES do
			jumpFloor()
			faced(side, PAIR_HALF, WALL_Z, -90, height)
			faced(-side, PAIR_HALF, WALL_Z, -90, height)
			solid("WallTestCeiling", CFrame.new(JUMP_X, height + 1, -61), Vector3.new(20, 2, 66), false)
			local result = run(player, wallJumpRoute(JUMP_Z, false, 0.15), { role = role, x = beside(side, PAIR_HALF) })
			local top, head, highest = -math.huge, -math.huge, -math.huge
			for _, entry in result.log do
				top = math.max(top, entry.top)
				head = math.max(head, entry.head or -math.huge)
				highest = math.max(highest, entry.position.Y)
			end
			local last = result.log[#result.log]
			check(
				`{role}, from the {SIDE_NAMES[side]}: a 14 ceiling stops the rise`,
				#launchesIn(result.log) == 1
					and top <= height + 0.3
					and highest < height
					and onFloor(last)
					and last.position.Y < height / 2,
				string.format(
					"colliders up to %.2f, head %.2f, root %.2f, ended %s at %.2f",
					top,
					head,
					highest,
					last.state,
					last.position.Y
				)
			)
			clear()
		end
	end
end

local function jumpInterrupts(player: Player)
	jumpFloor()
	faced(1, FACE, WALL_Z, -90, 30)
	local cases: { { any } } = {
		{
			"being grabbed",
			function()
				PlayerState.setStatus(player, "Grabbed")
			end,
		},
		{
			"a knockdown",
			function()
				CrashState.knock(player.Character :: Model, "Student", time())
			end,
		},
		{
			"anchoring",
			function(root: BasePart)
				root.Anchored = true
			end,
		},
		{
			"death",
			function(_root: BasePart, humanoid: Humanoid)
				humanoid.Health = 0
			end,
		},
	}
	for _, case in cases do
		local flew, ended, detail = false, false, "no flight"
		run(player, wallJumpRoute(JUMP_Z, false, 0.15), {
			x = JUMP_X,
			during = function()
				local character = player.Character :: Model
				local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
				local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
				local function launch(): Vector3
					return (root:GetAttribute("WallLaunch") or Vector3.zero) :: any
				end
				local limit = os.clock() + 15
				while launch() == Vector3.zero and os.clock() < limit do
					task.wait()
				end
				local speed = launch().Magnitude
				flew = speed > 30
				task.wait(0.05)
				case[2](root, humanoid)
				task.wait(0.2)
				ended = launch() == Vector3.zero and (case[1] == "death" or humanoid.WalkSpeed < 30)
				detail = string.format("launched at %.1f, then walking %.1f", speed, humanoid.WalkSpeed)
				root.Anchored = false
			end,
		})
		check(`{case[1]} ends a flight`, flew and ended, detail)
		if case[1] == "death" then
			respawn(player)
		end
	end
	clear()
end

local function jumpView(player: Player)
	for _, role in ROLES do
		for _, side in SIDES do
			jumpFloor()
			faced(side, FACE, WALL_Z, -90, 30)
			local name = `{role}, from the {SIDE_NAMES[side]}`
			local options = { role = role, x = JUMP_X }
			local route = wallJumpRoute(JUMP_Z, false, 0.3, { phase({ time = 1.5 }) })
			local result = run(player, route, options)
			local levelled = after(result.samples, true, function(entry)
				return entry.lean == 0
			end)
			local gain, height = 0, -math.huge
			for _, entry in result.log do
				gain, height = math.max(gain, entry.gain), math.max(height, entry.position.Y)
			end
			check(
				`{name}: the lean is gone 0.2 s after a jump`,
				#launchesIn(result.log) == 1 and levelled >= 0 and levelled <= 0.2,
				string.format(
					"%.3f s, %d runs, %d launches, gain up to %.2f, root up to %.2f",
					levelled,
					#runs(result.log),
					#launchesIn(result.log),
					gain,
					height
				)
			)
			local launch = launchesIn(result.log)[1]
			local off, steps = 0, 0
			for index = launch or 1, #result.log do
				local entry = result.log[index]
				if launch and entry.yaw then
					off = math.max(off, math.abs(math.deg(math.atan2(math.sin(entry.yaw), math.cos(entry.yaw)))))
					steps += 1
				end
			end
			check(
				`{name}: the jump doesn't turn the view`,
				steps > 30 and off <= 0.5,
				string.format("%.3f degrees off over %d steps", off, steps)
			)
			local function dipOf(outcome: Result): number
				local most = 0
				for _, entry in outcome.samples do
					most = math.max(most, entry.dip)
				end
				return most
			end
			check(
				`{name}: the landing dips the view and sounds once`,
				dipOf(result) > 0.05 and result.landings == 1,
				string.format("%.3f studs, %d sounds", dipOf(result), result.landings)
			)
			route.reduced = true
			result = run(player, route, options)
			check(
				`{name}: no dip with reduced motion, and the sound stays`,
				dipOf(result) == 0 and result.landings == 1,
				string.format("%.3f studs, %d sounds", dipOf(result), result.landings)
			)
			clear()
		end
	end
end

local function roundTrip(player: Player): number
	local best = math.huge
	for _ = 1, 5 do
		local started = os.clock()
		ask:InvokeClient(player, "none")
		best = math.min(best, os.clock() - started)
	end
	return best
end

-- The worst distance between what the client predicted and what the server did, step by step.
local function apart(result: Result): (number, number)
	local mine = {}
	for _, entry in result.client do
		mine[entry.key] = entry
	end
	local worst, matched = 0, 0
	for _, entry in result.log do
		local predicted = mine[entry.key]
		if predicted then
			matched += 1
			worst = math.max(worst, (predicted.position - entry.position).Magnitude)
		end
	end
	return worst, matched
end

-- Where the two sides first came apart, for a failure to explain itself: what each had on that step.
local function parting(result: Result): string
	local mine = {}
	for _, entry in result.client do
		mine[entry.key] = entry
	end
	local launched = { result.log[launchesIn(result.log)[1] or 0], result.client[launchesIn(result.client)[1] or 0] }
	for _, entry in result.log do
		local predicted = mine[entry.key]
		if predicted and (predicted.position - entry.position).Magnitude > 0.05 then
			local function side(name: string, one: any, launch: any): string
				return string.format(
					"%s %s run %s jumps %d gain %.2f walk %.1f at %s, jumped %s",
					name,
					one.state,
					tostring(one.running),
					one.jumps,
					one.gain,
					one.walk,
					tostring(one.position),
					if launch then `{launch.key - entry.key} steps later` else "never"
				)
			end
			return `; parted: {side("server", entry, launched[1])}; {side("client", predicted, launched[2])}`
		end
	end
	return ""
end

-- The wall jump's part of the prediction checks. Needs the delay too.
local function jumpPrediction(player: Player)
	if roundTrip(player) < DELAYED then
		skip("jump corrections under 1 stud", "no delay: set 75 ms each way in NetworkSettings")
		return
	end
	for _, role in ROLES do
		for _, side in SIDES do
			jumpFloor()
			faced(side, PAIR_HALF, WALL_Z, -90)
			faced(-side, PAIR_HALF, WALL_Z, -90)
			local worst, fewest, same, rolled = 0, math.huge, 0, 0
			local why = ""
			for try = 1, TRIES do
				local route = wallJumpRoute(JUMP_Z, false, 0.15)
				local result = run(player, route, { role = role, x = beside(side, PAIR_HALF) })
				local distance, matched = apart(result)
				if distance >= 1 then
					why ..= `; try {try}{parting(result)}`
				end
				worst, fewest = math.max(worst, distance), math.min(fewest, matched)
				same += if #launchesIn(result.log) == 1 and #launchesIn(result.client) == 1 then 1 else 0
				rolled += result.rollbacks
			end
			check(
				`jump {role}, {SIDE_NAMES[side]}: corrections under 1 stud, one jump on both sides`,
				same == TRIES and fewest > 100 and worst < 1,
				string.format("%.3f studs at worst, %d of %d the same, %d rollbacks%s", worst, same, TRIES, rolled, why)
			)
			clear()
		end
	end

	jumpFloor()
	solid("WallTestLedge", CFrame.new(JUMP_X, 3, 8.5), Vector3.new(2.8, 6, 73), false)
	faced(1, FACE, WALL_Z, -44, 30)
	local server, client = 0, 0
	for _ = 1, RUNS do
		local phases = {
			phase({ z = JUMP_Z }),
			phase({ takeoff = true, time = 0.1 }),
			phase({ running = true, most = 1 }),
			phase({ ended = true, most = 2 }),
			phase({ time = 0.03 }),
			phase({ jump = true, time = 0.05 }),
			phase({ time = 1.2 }),
		}
		local result = run(player, { yaw = 0, phases = phases }, { x = JUMP_X, height = 6 })
		server += #launchesIn(result.log)
		client += #launchesIn(result.client)
	end
	check(
		"a grace time press is accepted on both sides",
		server == RUNS and client == RUNS,
		`server {server}, client {client}, of {RUNS}`
	)
	clear()
end

local function prediction(player: Player)
	local trip = roundTrip(player)
	say(string.format("round trip %.0f ms", trip * 1000))
	if trip < DELAYED then
		skip("AC4 server corrections under 1 stud", "no delay: set 75 ms each way in NetworkSettings")
		return
	end
	for _, role in ROLES do
		for _, side in SIDES do
			wall(side, WALL_Z, -90)
			local worst, fewest, ran, rolled = 0, math.huge, 0, 0
			for _ = 1, RUNS * 2 do
				local result = run(player, jumpRoute(JUMP_Z), { role = role })
				local distance, matched = apart(result)
				worst, fewest = math.max(worst, distance), math.min(fewest, matched)
				ran += if #runs(result.log) == 1 and #runs(result.client) >= 1 then 1 else 0
				rolled += result.rollbacks
			end
			check(
				`AC4 {role}, {SIDE_NAMES[side]}: corrections under 1 stud`,
				ran == RUNS * 2 and fewest > 100 and worst < 1,
				string.format("%.3f studs at worst, %d runs, %d rollbacks", worst, ran, rolled)
			)
			clear()
		end
	end

	-- A long floor of its own, with a wall far beyond what has streamed in at the start.
	solid("WallTestFloor", CFrame.new(FAR_X, -2, -850), Vector3.new(20, 4, 1800), false)
	wall(1, -1500, -1560, FAR_X, "WallTestFar")
	player:SetAttribute("WallTestStamina", 100)
	for _, start in { -1100, -1460 } do
		local route = jumpRoute(-1496)
		route.far = "WallTestFar"
		local result = run(player, route, { x = FAR_X, z = start, wait = 1 })
		local distance, matched = apart(result)
		local detail = string.format(
			"%.3f studs at worst over %d steps, %d server runs, loaded before the run: %s",
			distance,
			matched,
			#runs(result.log),
			tostring(result.loaded)
		)
		if start == -1100 then
			check(
				"AC4 sprinting in from 400 away",
				#runs(result.log) == 1 and distance < 1 and result.loaded == true,
				detail
			)
		else
			say(`REPORT placed 40 away: {detail}`)
		end
	end
	player:SetAttribute("WallTestStamina", nil)
	clear()
end

local sections: { { any } } = {
	{ "gym", gymWalls },
	{ "timing", timing },
	{ "walking", walking },
	{ "stamina", stamina },
	{ "rules", rules },
	{ "interrupts", interrupts },
	{ "view", view },
	{ "hands", hands },
	{ "stripes", stripes },
	{ "jump", jumps },
	{ "jumpRules", jumpRules },
	{ "ceiling", ceiling },
	{ "jumpInterrupts", jumpInterrupts },
	{ "jumpView", jumpView },
	{ "prediction", prediction },
	{ "jumpPrediction", jumpPrediction },
}

SprintBot.start()
WallBot.start()

local function main()
	while #readyPlayers == 0 do
		task.wait(0.5)
	end
	local player = readyPlayers[1]
	addInputs(player)
	PlayerState.setRole(player, "Student")
	PlayerState.setStatus(player, "Alive")
	task.wait(3)

	local only = Workspace:GetAttribute("WallTestOnly")
	-- Whole names, as "jump" begins others.
	local function wanted(name: string): boolean
		if type(only) ~= "string" or only == "" then
			return true
		end
		for word in string.gmatch(only, "%a+") do
			if word == name then
				return true
			end
		end
		return false
	end
	if wanted("pure") then
		say("--- pure")
		PureWall(check)
	end
	for _, section in sections do
		if wanted(section[1]) then
			say(`--- {section[1]}`)
			local ok, problem = pcall(section[2], player)
			if not ok then
				check(`section {section[1]} ran`, false, tostring(problem))
				clear()
				player:SetAttribute("WallTestStamina", nil)
				player:SetAttribute("WallTestRunStamina", nil)
			end
		end
	end
	say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
end

if #Players:GetPlayers() > 0 then
	say("waiting for the client")
end
main()
