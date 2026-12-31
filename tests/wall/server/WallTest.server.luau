-- Test only, built by wall.project.json and never published. Drives a real client and prints PASS,
-- FAIL and SKIPPED lines for the wall run, judged by the server's own record of each step, and by
-- what the client predicted and showed. No key is needed.
--
-- A plain Play checks everything but the prediction. For that, set the inbound and outbound minimum
-- delay in Studio's NetworkSettings to 75 ms each, run it again, and set them back to 0 afterwards.
-- To run some sections only, set the WallTestOnly attribute on Workspace to their names before Play,
-- as printed after ---. Whether the lean is comfortable, the hand reads as touching, the steps sound
-- sharper and the stripe is seen early is for people to judge.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local WallBot = require(ReplicatedStorage:WaitForChild("WallTestShared").WallBot)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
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

	-- The hallway walls, which aren't tagged.
	for _, role in ROLES do
		for _, side in SIDES do
			local x = if side == 1 then 14 + FACE else 30 - FACE
			local route = {
				yaw = 180,
				phases = {
					phase({ z = -145, south = true }),
					phase({ takeoff = true, time = 0.1 }),
					phase({ time = 1.2 }),
				},
			}
			local result = run(player, route, { role = role, x = x, z = -175 })
			check(
				`AC1 {role}: no run on an untagged wall on the {SIDE_NAMES[side]}`,
				#runs(result.log) == 0 and largestSpend(result.log) < 1 and flashes(result.log) == 0,
				`{#runs(result.log)} runs, {flashes(result.log)} flashes`
			)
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
	one("a jump press ends it, for good", { jump = true, time = 1 }, 0.25, 0.45)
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
				local sink = root:FindFirstChild("WallRunSink") :: any
				stopped = character:GetAttribute("WallRunning") == false and (sink == nil or sink.Enabled == false)
				root.Anchored = false
			end,
		})
		check(`{case[1]} ends it and leaves the sink off`, ran and stopped, `ran {ran}, stopped {stopped}`)
		if case[1] == "death" then
			player:LoadCharacterAsync()
			task.wait(3)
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
	check("a stripe at eye height on every tagged gym part", #found == 4 and good == 4, `{good} of {#found}`)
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
	{ "prediction", prediction },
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
	local function wanted(name: string): boolean
		return type(only) ~= "string" or only == "" or string.find(only, name, 1, true) ~= nil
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
			end
		end
	end
	say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
end

if #Players:GetPlayers() > 0 then
	say("waiting for the client")
end
main()
