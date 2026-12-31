-- Test only, built by slide.project.json and never published. Drives a real client and prints PASS
-- and FAIL lines for the slide, judged by the server's own record of each step, and by what the
-- client's screen showed for the view and the ring. No key is needed.
--
-- A plain Play checks everything. A multiplayer test with 2 players runs it too, and slides into the
-- second player's body instead of a stand-in. Run it again with the inbound and outbound minimum
-- delay in Studio's NetworkSettings at 75 ms each to see the prediction, and set them back to 0
-- afterwards. AC5 is for people: whether they can tell that a slide is about to end with sound off.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local SlideBot = require(ReplicatedStorage:WaitForChild("SlideTestShared").SlideBot)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local PureSlide = require(script.Parent:WaitForChild("PureSlide") :: ModuleScript) :: any
local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local SlideState = require(Movement:WaitForChild("SlideState") :: ModuleScript) :: any
local Sprint = require(Movement:WaitForChild("Sprint") :: ModuleScript) :: any

local SLIDE = GameConfig.Slide
local GAP = SLIDE.GapHeight
local LOW_EYE = GameConfig.View.SlideEyeHeight
local BODY_RADIUS = GameConfig.Body.Diameter / 2
local RUNS = 5
-- The gym's clear lane, on the Baseplate, and its low gap bar.
local LANE_X = 4.5 -- clear of the gym's spawn
local BAR_X = 19
local BAR_NEAR, BAR_FAR = -19, -21
local START_Z = 40

local passed, failed = 0, 0

local function say(text: string)
	print(`[SlideTest] {text}`)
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
ask.Name = "SlideTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "SlideTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	if not table.find(readyPlayers, player) then
		table.insert(readyPlayers, player)
	end
end)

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
		local found = player:WaitForChild(contextName, 10) :: Instance
		testBinding(found:FindFirstChild("Sprint") :: Instance)
		testBinding(found:FindFirstChild("Slide") :: Instance)
	end
end

-- Whether the server has this player's Shift as down.
local function shiftDown(player: Player): boolean
	for _, contextName in { "StudentContext", "ChaserContext" } do
		local context = player:FindFirstChild(contextName)
		local action = context and context:FindFirstChild("Slide")
		if action and action:IsA("InputAction") and action:GetState() == true then
			return true
		end
	end
	return false
end

local function record(player: Player): { [string]: any }?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	local velocity = root.AssemblyLinearVelocity
	local box = character:FindFirstChild("CollisionPart") :: BasePart?
	local body = character:FindFirstChild("BodyCollider") :: BasePart?
	local low = character:FindFirstChild("SlideCollider") :: BasePart?
	return {
		t = time(),
		sliding = character:GetAttribute("Sliding") == true,
		low = character:GetAttribute("SlideLow") == true,
		startedAt = character:GetAttribute("SlideStartedAt"),
		endedAt = character:GetAttribute("SlideEndedAt"),
		yaw = character:GetAttribute("SlideYaw"),
		speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
		walk = humanoid.WalkSpeed,
		jump = humanoid.JumpHeight,
		state = humanoid:GetState().Name,
		onFloor = humanoid.FloorMaterial ~= Enum.Material.Air,
		shift = shiftDown(player),
		fall = -velocity.Y,
		floor = SlideState.hasFloor(humanoid, root),
		inAir = Sprint.inAir(humanoid:GetState()),
		stamina = character:GetAttribute("Stamina"),
		tired = character:GetAttribute("StaminaTired") == true,
		refusedAt = character:GetAttribute("StaminaRefusedAt"),
		position = root.Position,
		box = box and box.CollisionGroup,
		boxSolid = box and box.CanCollide,
		bodySolid = body and body.CanCollide,
		lowSolid = low and low.CanCollide,
	}
end

local function solid(name: string, frame: CFrame, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = frame
	part.Parent = Workspace:FindFirstChild("Map")
	return part
end

-- A change of role fills the stamina bar and ends any slide.
local function place(player: Player, role: string, x: number, z: number, height: number?)
	ask:InvokeClient(player, "face", 0)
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
	character:PivotTo(CFrame.new(x, (height or 0) + above + 0.1, z))
	task.wait(1.5)
end

type Run = { log: { any }, samples: { any }, fps: number, rollbacks: number, timedOut: boolean }

-- Places the player and drives them through a route, recording both sides.
local function run(player: Player, route: any, options: { [string]: any }?): Run
	local set: { [string]: any } = options or {}
	place(player, set.role or "Student", set.x or LANE_X, set.z or START_Z, set.height)
	local log = {}
	logs[player] = log
	if set.during then
		task.spawn(set.during)
	end
	local result = ask:InvokeClient(player, "drive", route)
	task.wait(0.3)
	logs[player] = nil
	return {
		log = log,
		samples = result.samples,
		fps = result.fps,
		rollbacks = result.rollbacks,
		timedOut = result.timedOut,
	}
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

-- Sprints until the speed, presses and holds Shift until the slide ends, then carries on.
local function slideRoute(entry: number, after: { [string]: any }?, during: { [string]: any }?): { [string]: any }
	local held: { [string]: any } = { slide = true, ended = true }
	for key, value in during or {} do
		held[key] = value
	end
	return {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = entry }),
			phase(held),
			phase(after or { time = 0.6 }),
		},
	}
end

-- The first and last records of the first slide in a log: the step it began and the step it ended.
local function slideIn(log: { any }): (number?, number?)
	local first: number? = nil
	for index, entry in log do
		if entry.sliding and not first then
			first = index
		elseif first and not entry.sliding then
			return first, index
		end
	end
	return first, nil
end

local function slidesIn(log: { any }): number
	local count = 0
	for index = 2, #log do
		count += if log[index].sliding and not log[index - 1].sliding then 1 else 0
	end
	return count
end

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

local function measured(log: { any }): (number, number, number)
	local first, last = slideIn(log)
	if not first or not last then
		return -1, -1, -1
	end
	local entry = log[math.max(1, first - 1)].speed
	return log[last].endedAt - log[first].startedAt, flat(log[last].position - log[first].position).Magnitude, entry
end

local function lowestEye(samples: { any }): number
	local lowest = math.huge
	for _, sample in samples do
		if sample.eye then
			lowest = math.min(lowest, sample.eye.Y)
		end
	end
	return lowest
end

local function ac1And2(player: Player)
	local top = { Student = GameConfig.Student.SprintSpeed, Chaser = GameConfig.Chaser.ChaseSpeed }
	for _, role in { "Student", "Chaser" } do
		for _, fps in { 60, 30 } do
			for _, case in { { "near 22", SLIDE.MinEntrySpeed + 0.1 }, { "top speed", top[role] - 0.1 } } do
				local durations, distances, afters = {}, {}, {}
				local good, chaserHighest, studentHighest = 0, -math.huge, -math.huge
				local ringError, ringSeen, ringLeft = 0, 0, false
				local quiet, rolled, standing = true, 0, true
				for _ = 1, RUNS * 2 do
					local route = slideRoute(case[2])
					route.hold30 = fps == 30
					local result = run(player, route, { role = role })
					local duration, distance, entry = measured(result.log)
					local name = `{role}, {case[1]}, {fps} FPS`
					if math.abs(result.fps - fps) > 4 then
						say(string.format("%s run discarded at %.0f FPS", name, result.fps))
						continue
					end
					local first, last = slideIn(result.log)
					local lowest, highest = math.huge, -math.huge
					if first and last then
						for index = last, math.min(last + 5, #result.log) do
							lowest = math.min(lowest, result.log[index].speed)
							highest = math.max(highest, result.log[index].speed)
						end
					end
					say(
						string.format(
							"%s: entry %.2f, %.3f s, %.2f studs, %.2f to %.2f studs/s after, %d rollbacks",
							name,
							entry,
							duration,
							distance,
							lowest,
							highest,
							result.rollbacks
						)
					)
					table.insert(durations, duration)
					table.insert(distances, distance)
					table.insert(afters, lowest)
					rolled += result.rollbacks
					if lowest >= 23.5 and highest <= 25.5 then
						good += 1
					end

					-- What the screen showed: the ring against the time that was in fact left.
					local began, ended = false, nil :: number?
					for _, sample in result.samples do
						began = began or sample.sliding
						if began and not sample.sliding then
							ended = sample.t
							break
						end
					end
					-- The ring is drawn after these samples are taken, so a frame is judged once it
					-- has been up for two of them.
					local shown = 0
					for _, sample in result.samples do
						shown = if sample.ring then shown + 1 else 0
						if ended and shown >= 2 and sample.sliding and type(sample.fill) == "number" then
							local left = math.clamp((ended - sample.t) / SLIDE.Duration, 0, 1)
							ringError = math.max(ringError, math.abs(sample.fill - left))
							ringSeen += 1
						end
					end
					local after = 0
					for _, sample in result.samples do
						after = if sample.ring and not sample.sliding then after + 1 else 0
						ringLeft = ringLeft or after >= 2
						if sample.sliding and sample.stepVolume and sample.stepVolume > 0 then
							quiet = false
						end
						if sample.low and sample.chaserTop then
							chaserHighest = math.max(chaserHighest, sample.chaserTop)
						end
						if sample.down and sample.top and role == "Student" then
							studentHighest = math.max(studentHighest, sample.top)
						end
					end
					local final = result.log[#result.log]
					standing = standing
						and not final.low
						and final.bodySolid == true
						and final.lowSolid == false
						and final.box ~= "Lowered"
					if #durations >= RUNS then
						break
					end
				end

				local name = `{role}, {case[1]}, {fps} FPS`
				local function within(values: { number }, low: number, high: number): boolean
					local ok = #values >= RUNS
					for _, value in values do
						ok = ok and value >= low and value <= high
					end
					return ok
				end
				local function span(values: { number }): string
					if #values == 0 then
						return "no runs"
					end
					return string.format("%.3f to %.3f", math.min(table.unpack(values)), math.max(table.unpack(values)))
				end
				check(
					`AC1 {name} lasts 0.95 to 1.05 s`,
					within(durations, 0.95, 1.05),
					`{#durations} runs, {span(durations)} s`
				)
				check(
					`AC1 {name} covers 25 to 27 studs`,
					within(distances, 25, 27),
					`{#distances} runs, {span(distances)} studs`
				)
				check(
					`AC2 {name} speed 24 right after`,
					good >= RUNS,
					`{good} of {#durations} runs, lowest {span(afters)}`
				)
				check(
					`{name} ring empties with the time left`,
					ringSeen > 0 and ringError <= 0.1 and not ringLeft,
					string.format(
						"worst %.3f off over %d frames, left showing: %s",
						ringError,
						ringSeen,
						tostring(ringLeft)
					)
				)
				check(`{name} no steps while sliding`, quiet, `quiet: {quiet}`)
				check(`{name} stands up again with colliders back`, standing, `{standing}`)
				say(`REPORT {name}: {rolled} rollbacks in all`)
				if role == "Student" then
					check(
						`{name} drawn body clears the gap`,
						studentHighest > 0 and studentHighest < GAP,
						string.format("highest %.2f", studentHighest)
					)
				else
					check(
						`{name} Chaser's figure clears the gap`,
						chaserHighest > 0 and chaserHighest < GAP,
						string.format("highest %.2f", chaserHighest)
					)
				end
			end
		end
	end

	local result = run(player, slideRoute(23.5, { sprint = false, time = 0.8 }))
	local _, last = slideIn(result.log)
	local final = result.log[#result.log]
	check(
		"without sprint it is a walk after",
		last ~= nil and math.abs(final.walk - GameConfig.Student.WalkSpeed) < 0.01,
		string.format("walk speed %.2f", final.walk)
	)
end

local function refusals(player: Player)
	local function none(name: string, result: Run, flashed: boolean, detail: string?)
		local final = result.log[#result.log]
		local flash = type(final.refusedAt) == "number" and final.refusedAt >= 0
		check(
			name,
			not result.timedOut and slidesIn(result.log) == 0 and not final.sliding and flash == flashed,
			`{slidesIn(result.log)} slides, bar flashed: {flash}{detail or ""}`
		)
	end

	local walk = {
		phases = {
			phase({ sprint = false, time = 1 }),
			phase({ sprint = false, slide = true, time = 0.3 }),
		},
	}
	-- A new character each time, so that no earlier flash counts.
	local function fresh()
		player:LoadCharacterAsync()
		task.wait(3)
	end
	fresh()
	none("AC3 refused from a walk", run(player, walk), false)

	fresh()
	local air = {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.9 }),
			phase({ jump = true, air = true }),
			phase({ time = 0.05 }),
			phase({ slide = true, time = 0.15 }),
		},
	}
	local jumped = run(player, air)
	local airborne = false
	for _, entry in jumped.log do
		airborne = airborne or entry.state == "Freefall" or entry.state == "Jumping"
	end
	none("AC3 refused in the air", jumped, false, `, was airborne: {airborne}`)

	fresh()
	local press = {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, time = 0.3 }),
		},
	}
	player:SetAttribute("SlideTestStamina", 14)
	local short = run(player, press)
	player:SetAttribute("SlideTestStamina", nil)
	local least = math.huge
	for _, entry in short.log do
		if entry.speed > 1 then
			least = math.min(least, entry.stamina)
		end
	end
	none("AC3 refused at 14 stamina", short, true)
	check(
		"AC3 a refusal costs nothing",
		least >= 14 - GameConfig.Stamina.StudentDrain / 60 - 1e-3,
		string.format("lowest %.2f, the sprint's own drain only", least)
	)

	fresh()
	player:SetAttribute("SlideTestStamina", 15)
	local enough = run(player, press)
	player:SetAttribute("SlideTestStamina", nil)
	local first = slideIn(enough.log)
	check(
		"AC3 15 stamina is enough",
		first ~= nil and enough.log[first].stamina < 1,
		if first then string.format("%.2f left", enough.log[first].stamina) else "no slide"
	)

	fresh()
	player:SetAttribute("SlideTestStamina", 16)
	local tired = run(player, slideRoute(23.5))
	player:SetAttribute("SlideTestStamina", nil)
	local duration, distance = measured(tired.log)
	local _, ended = slideIn(tired.log)
	check(
		"tired mid-slide, it still finishes",
		duration >= 0.95 and ended ~= nil and tired.log[ended].tired,
		string.format("%.3f s, %.2f studs, tired at the end", duration, distance)
	)

	local plain = run(player, slideRoute(23.5, { sprint = false, move = false, time = 0.5 }, { sprint = false }))
	local begun, over = slideIn(plain.log)
	local cost = if begun and over then plain.log[begun - 1].stamina - plain.log[over].stamina else -1
	check(
		"without sprint held it costs 15",
		cost >= 14.9 and cost <= 15.5,
		string.format("%.2f in all, the drain of the step before aside", cost)
	)
end

local function chaining(player: Player)
	local held = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, time = 3 }),
		},
	})
	check("held Shift does not chain slides", slidesIn(held.log) == 1, `{slidesIn(held.log)} slides in 3 s`)

	-- The second press this long after the slide ended.
	for _, case in { { 0.4, 1 }, { 0.6, 2 } } do
		local result = run(player, {
			phases = {
				phase({ sprint = false, time = 0.3 }),
				phase({ speed = 23.5 }),
				phase({ slide = true, ended = true }),
				phase({ time = case[1] - 0.05 }),
				phase({ slide = true, time = 0.3 }),
			},
		})
		local _, last = slideIn(result.log)
		local pressed = -1
		if last then
			for _, sample in result.samples do
				if sample.phase == 5 then
					pressed = sample.t - result.log[last].endedAt
					break
				end
			end
		end
		check(
			`a press {case[1]} s after`,
			slidesIn(result.log) == case[2],
			string.format("%d slides, pressed %.3f s after", slidesIn(result.log), pressed)
		)
	end
end

local function gap(player: Player)
	-- The root this far north of the bar's face, when the body's front is this many studs short of it.
	for _, short in { 0.5, 1, 2, 3, 4 } do
		for _, fps in { 60, 30 } do
			local route = {
				hold30 = fps == 30,
				phases = {
					phase({ sprint = false, time = 0.3 }),
					phase({ z = BAR_NEAR + BODY_RADIUS + short }),
					phase({ slide = true, ended = true }),
					phase({ sprint = false, time = 1 }),
				},
			}
			local result = run(player, route, { x = BAR_X, z = 25 })
			local highest, frames = -math.huge, 0
			for _, sample in result.samples do
				local eye = sample.eye
				if eye and eye.Z < BAR_NEAR + 0.05 and eye.Z > BAR_FAR - 0.05 then
					highest = math.max(highest, eye.Y)
					frames += 1
				end
			end
			local first = slideIn(result.log)
			local distance = if first then result.log[first].position.Z - BODY_RADIUS - BAR_NEAR else -99
			local final = result.log[#result.log]
			check(
				`AC4 pressed {short} studs short at {fps} FPS`,
				first ~= nil and frames > 0 and highest < GAP and final.position.Z < BAR_FAR - BODY_RADIUS,
				string.format(
					"slid from %.2f short, eye at most %.2f over %d frames under the bar, ended at z %.1f",
					distance,
					highest,
					frames,
					final.position.Z
				)
			)
		end
	end
end

local function ceiling(player: Player)
	-- A tunnel too low to stand in, longer than the slide reaches.
	local lid = solid("SlideTestLid", CFrame.new(LANE_X, GAP + 1, -30), Vector3.new(10, 2, 60))
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = 4 }),
			phase({ slide = true, ended = true }),
			phase({ sprint = false, time = 0.5 }),
			phase({ sprint = false, jump = true, time = 0.3 }),
			phase({ sprint = false, time = 3.5 }),
		},
	})
	lid:Destroy()
	local _, last = slideIn(result.log)
	local under, lowUnder, highest = 0, true, -math.huge
	local bottom, top = math.huge, -math.huge
	for index = last or #result.log, #result.log do
		local entry = result.log[index]
		if entry.position.Z < -1 and entry.position.Z > -59 then
			under += 1
			lowUnder = lowUnder and entry.low and not entry.sliding and entry.jump == 0
			bottom, top = math.min(bottom, entry.position.Y), math.max(top, entry.position.Y)
		end
	end
	for _, sample in result.samples do
		local eye = sample.eye
		if eye and eye.Z < 0 and eye.Z > -60 then
			highest = math.max(highest, eye.Y)
		end
	end
	local final = result.log[#result.log]
	check(
		"under a ceiling it stays low",
		under > 30 and lowUnder and highest < GAP,
		string.format("%d steps under it, low all of them: %s, eye at most %.2f", under, tostring(lowUnder), highest)
	)
	-- The test's jump changes the humanoid's state by itself, so the height is what counts.
	check(
		"no jump while low",
		under > 30 and top - bottom < 0.5,
		string.format("root moved %.2f up and down", top - bottom)
	)
	check(
		"stands once clear",
		not final.low and final.bodySolid == true and final.box ~= "Lowered",
		string.format("low %s at z %.1f", tostring(final.low), final.position.Z)
	)
end

local function walls(player: Player)
	local wall = solid("SlideTestWall", CFrame.new(LANE_X, 5, -22), Vector3.new(20, 10, 2))
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = -11 }),
			phase({ slide = true, ended = true }),
			phase({ time = 0.5 }),
		},
		-- The Chaser never falls, so this is the wall alone.
	}, { role = "Chaser" })
	local duration = measured(result.log)
	local final = result.log[#result.log]
	check(
		"a wall ends the slide",
		duration > 0 and duration < 0.6 and not final.low,
		string.format("after %.3f s, standing: %s", duration, tostring(not final.low))
	)

	-- For a Student it is a crash as well, and the body stands up after that. Cleared, so that an earlier
	-- crash can't pass for this one.
	local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	root:SetAttribute("KnockedBy", "")
	result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = -11 }),
			phase({ slide = true, ended = true }),
			phase({ time = 2 }),
		},
	})
	wall:Destroy()
	duration = measured(result.log)
	final = result.log[#result.log]
	check(
		"a wall ends a Student's slide in a crash",
		duration > 0 and duration < 0.6 and root:GetAttribute("KnockedBy") == "Wall" and not final.low,
		string.format("after %.3f s, standing: %s", duration, tostring(not final.low))
	)

	-- A wall at 20 degrees to the way of the slide, met part way.
	local turn = CFrame.Angles(0, math.rad(20), 0)
	wall = solid("SlideTestGraze", CFrame.new(LANE_X, 5, -15) * turn * CFrame.new(1, 0, 0), Vector3.new(2, 10, 80))
	result = run(player, slideRoute(23.5))
	wall:Destroy()
	local first, last = slideIn(result.log)
	local moved = if first and last then result.log[last].position.X - result.log[first].position.X else 0
	duration = measured(result.log)
	check(
		"a glancing wall does not end it",
		duration >= 0.95 and math.abs(moved) > 1,
		string.format("%.3f s, pushed %.1f aside", duration, moved)
	)
end

local function ledge(player: Player)
	-- A step 4 studs high that ends part way through the slide.
	local top = solid("SlideTestLedge", CFrame.new(LANE_X, 2, 25), Vector3.new(10, 4, 50))
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = 8 }),
			phase({ slide = true, ended = true }),
			phase({ time = 0.6 }),
		},
	}, { z = 45, height = 4 })
	top:Destroy()
	local first, last = slideIn(result.log)
	local air, slowest, lowest = 0, math.huge, math.huge
	if first and last then
		for index = first, last - 1 do
			local entry = result.log[index]
			-- Not the humanoid's state, which reads Running for the first steps past an edge.
			if not entry.onFloor then
				air += 1
				slowest = math.min(slowest, entry.speed)
			end
		end
		for index = first, #result.log do
			lowest = math.min(lowest, result.log[index].position.Y)
		end
	end
	local duration = measured(result.log)
	local final = result.log[#result.log]
	local dropped = if first then result.log[first].position.Y - final.position.Y else 0
	check(
		"off a ledge it falls and keeps the speed",
		air > 5 and dropped > 3.5 and slowest > 22 and duration >= 0.95,
		string.format("%d steps off the floor, down %.2f, slowest %.2f, %.3f s", air, dropped, slowest, duration)
	)
	check(
		"lands on the floor and stands",
		final.position.Y - lowest < 1 and final.position.Y > 2 and not final.low,
		string.format("lowest root %.2f, final %.2f, %d rollbacks", lowest, final.position.Y, result.rollbacks)
	)
	check(
		"lowest eye over the ledge run",
		lowestEye(result.samples) > 1,
		string.format("%.2f", lowestEye(result.samples))
	)
end

-- Running off a high ledge, whose edge is at z 0 with the drop to the north. The humanoid reads
-- Running for the first steps past it, so that is where a press has to be refused.
local function offTheEdge(player: Player)
	local height = 8
	local top = solid("SlideTestEdge", CFrame.new(LANE_X, height / 2, 25), Vector3.new(10, height, 50))
	for _, role in { "Student", "Chaser" } do
		for _, at in { 1.5, -1.2, -1.6, -2, -2.4 } do
			local result = run(player, {
				phases = {
					phase({ sprint = false, time = 0.3 }),
					phase({ z = at }),
					phase({ slide = true, time = 0.4 }),
					phase({ time = 0.3 }),
				},
			}, { role = role, z = 45, height = height })
			local press: any, spent = nil, 0
			for index, entry in result.log do
				if entry.shift and not press then
					press = entry
				end
				if index > 1 then
					spent = math.max(spent, result.log[index - 1].stamina - entry.stamina)
				end
			end
			local found = if press
				then string.format(
					"%d slides, press at z %.2f, root %.2f, falling %.1f, %s, floor %s, %.2f spent at once, %d rollbacks",
					slidesIn(result.log),
					press.position.Z,
					press.position.Y,
					press.fall,
					press.state,
					tostring(press.onFloor),
					spent,
					result.rollbacks
				)
				else "the press never arrived"
			if at > 0 then
				check(
					`{role}: a press just before the edge is accepted`,
					press ~= nil and press.position.Z > 0 and slidesIn(result.log) == 1,
					found
				)
			else
				check(
					`{role}: a press at {at} past the edge is refused and costs nothing`,
					press ~= nil
						and press.position.Z < -0.9
						and press.position.Y > height
						and slidesIn(result.log) == 0
						and spent < 1,
					found
				)
			end
		end
	end
	top:Destroy()
end

-- Sprints over what the test has built, once without a press to see that the floor is never missed,
-- then with a press at each point. Climbing steps can cost speed for a moment, which is refused for
-- that alone, so each press waits for the speed to be back.
local function overFloor(player: Player, name: string, presses: { number }, from: number, to: number)
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = to }),
		},
	})
	local steps, missed, highest, slow = 0, 0, 0, 0
	for _, entry in result.log do
		if entry.position.Z <= from and entry.position.Z >= to and not entry.inAir then
			steps += 1
			missed += if entry.floor then 0 else 1
			highest = math.max(highest, entry.position.Y)
			slow += if entry.speed < GameConfig.Slide.MinEntrySpeed then 1 else 0
		end
	end
	check(
		`{name}: floor is found on every step the humanoid is not in the air`,
		steps > 30 and missed == 0,
		string.format("%d steps, %d missed, root up to %.2f", steps, missed, highest)
	)
	say(`REPORT {name}: {slow} of {steps} steps too slow to slide from`)
	for _, at in presses do
		result = run(player, {
			phases = {
				phase({ sprint = false, time = 0.3 }),
				phase({ z = at, speed = 23.5 }),
				phase({ slide = true, time = 0.4 }),
			},
		})
		local press: any = nil
		for _, entry in result.log do
			if entry.shift then
				press = entry
				break
			end
		end
		check(
			`{name}: a press at z {at} is accepted`,
			press ~= nil and slidesIn(result.log) == 1,
			if press
				then string.format(
					"%d slides, press at z %.2f, root %.2f, speed %.2f, %s, floor %s",
					slidesIn(result.log),
					press.position.Z,
					press.position.Y,
					press.speed,
					press.state,
					tostring(press.floor)
				)
				else "the press never arrived"
		)
	end
end

-- The step on which the press arrived, and the speed over the ground just before it. A slide begins on that
-- same step, so the press itself already has the slide's speed.
local function pressIn(log: { any }): (any, number)
	for index, entry in log do
		if entry.shift then
			return entry, if index > 1 then log[index - 1].speed else entry.speed
		end
	end
	return nil, -1
end

-- Presses all round the edge between the slope and a flat floor. Just past it the body still has its
-- speed over the slope, about 19.5, while the floor no longer counts as sloping, so for a moment a
-- press is refused. A short one is no fault. This measures how long it lasts.
local function edgePresses(player: Player, name: string, edge: number, presses: { number })
	local SHORT = 0.2 -- s, twice what is expected
	local first, last = math.huge, -math.huge
	local before, after, shown = 0, 0, {}
	for _, at in presses do
		local result = run(player, {
			phases = {
				phase({ sprint = false, time = 0.3 }),
				phase({ z = at }),
				phase({ slide = true, time = 0.3 }),
			},
		})
		local crossedAt: number? = nil
		local press, speed = pressIn(result.log)
		for _, entry in result.log do
			crossedAt = crossedAt or (if entry.position.Z < edge then entry.t else nil)
		end
		if not press or not crossedAt then
			table.insert(shown, "never pressed or never crossed")
			continue
		end
		local since = press.t - crossedAt
		before += if since < 0 then 1 else 0
		after += if since > 0 then 1 else 0
		local taken = slidesIn(result.log) > 0
		if not taken then
			first, last = math.min(first, since), math.max(last, since)
		end
		table.insert(
			shown,
			string.format(
				"%+.3f s z %.2f at %.1f %s",
				since,
				press.position.Z,
				speed,
				if taken then "slides" else "REFUSED"
			)
		)
	end
	local span = if last >= first then last - first + 1 / 60 else 0
	say(`REPORT presses near {name}, from when it was crossed: {table.concat(shown, " | ")}`)
	check(
		`KAN-79 {name} refuses a slide for {SHORT} s at most`,
		before > 0 and after > 0 and before + after >= #presses - 1 and span <= SHORT,
		string.format("%.3f s, with %d presses before it and %d after", span, before, after)
	)
end

-- A slope like the one over the gym's and the school's steps, up and down again. Then steps, and low
-- steps with seams between.
local function stairsAndSeams(player: Player)
	local built: { BasePart } = {}
	local function block(z0: number, z1: number, height: number)
		local size = Vector3.new(10, height, z0 - z1)
		table.insert(built, solid("SlideTestStep", CFrame.new(LANE_X, height / 2, (z0 + z1) / 2), size))
	end
	-- A wedge is high at its own +Z, so the way up is turned round.
	for _, frame in { CFrame.new(LANE_X, 4, 5.8) * CFrame.Angles(0, math.pi, 0), CFrame.new(LANE_X, 4, -31) } do
		local wedge = Instance.new("WedgePart")
		wedge.Name = "SlideTestSlope"
		wedge.Anchored = true
		wedge.Size = Vector3.new(10, 8, 11.2)
		wedge.CFrame = frame
		wedge.Parent = Workspace:FindFirstChild("Map")
		table.insert(built, wedge)
	end
	block(0.2, -25.4, 8)
	-- 4 and 0 were too slow for a slide on steps that braked, so they are pressed several times. These
	-- wait for speed. Those further down go by place.
	overFloor(player, "up and down a slope", { 6, 4, 4, 4, 0, 0, 0, -25 }, 12, -40)
	-- Pressed by place and not by speed, as waiting for a speed would put the press on a flat part.
	local under, tried = 0, 0
	for _, case: { any } in
		{
			{ "up", 9, 11.4, 0.2 },
			{ "up", 7, 11.4, 0.2 },
			{ "up", 4, 11.4, 0.2 },
			{ "up", 4, 11.4, 0.2 },
			{ "up", 4, 11.4, 0.2 },
			{ "up", 2, 11.4, 0.2 },
			{ "down", -29, -25.4, -36.6 },
			{ "down", -31, -25.4, -36.6 },
			{ "down", -33, -25.4, -36.6 },
		}
	do
		local at, from, to = case[2] :: number, case[3] :: number, case[4] :: number
		local slid = run(player, {
			phases = {
				phase({ sprint = false, time = 0.3 }),
				phase({ z = at }),
				phase({ slide = true, ended = true }),
				phase({ z = -42 }),
			},
		})
		local press, speed = pressIn(slid.log)
		local first = slideIn(slid.log)
		local began: any = if first then slid.log[first] else nil
		local final = slid.log[#slid.log]
		local function onSlope(entry: any): boolean
			return entry ~= nil and entry.position.Z < from and entry.position.Z > to
		end
		tried += 1
		under += if press and speed < SLIDE.MinEntrySpeed then 1 else 0
		check(
			`KAN-79 a press going {case[1]} the slope at z {at} slides there, and on over it`,
			onSlope(press) and onSlope(began) and slidesIn(slid.log) == 1 and not slid.timedOut and not final.sliding,
			string.format(
				"pressed at z %.2f at %.2f studs/s over the ground, %s, slide from z %.2f, %d slides, timed out %s",
				if press then press.position.Z else 0,
				speed,
				if press then press.state else "never pressed",
				if began then began.position.Z else 0,
				slidesIn(slid.log),
				tostring(slid.timedOut)
			)
		)
	end
	check(
		"KAN-79 those presses came too slow over the ground for a flat floor",
		under >= tried - 2,
		`{under} of {tried} below {SLIDE.MinEntrySpeed}, or this doesn't test the slope`
	)
	local walked = run(player, {
		phases = {
			phase({ sprint = false, z = 7 }),
			phase({ sprint = false, slide = true, time = 0.4 }),
		},
	})
	local pressed, atZ = false, 0
	for _, entry in walked.log do
		if entry.shift and not pressed then
			pressed, atZ = true, entry.position.Z
		end
	end
	check(
		"KAN-79 a walker can't slide on the slope",
		pressed and atZ < 11.4 and atZ > 0.2 and slidesIn(walked.log) == 0,
		string.format("pressed at z %.2f, %d slides", atZ, slidesIn(walked.log))
	)
	edgePresses(player, "the top edge going up", 0.2, { 2.2, 1.8, 1.4, 1, 0.6, 0.2, -0.2, -0.6, -1, -1.6 })
	edgePresses(
		player,
		"the foot going down",
		-36.6,
		{ -34.6, -35, -35.4, -35.8, -36.2, -36.6, -37, -37.4, -37.8, -38.4 }
	)
	for _, part in built do
		part:Destroy()
	end
	table.clear(built)

	-- Steps that collide, which neither stairs have any more. They brake a runner, so only the presses
	-- where the speed is back are tried.
	for index = 1, 8 do
		block(10 - 1.4 * (index - 1), 10 - 1.4 * index, index)
		block(-24 - 1.4 * (index - 1), -24 - 1.4 * index, 9 - index)
	end
	block(-1.2, -24, 8)
	overFloor(player, "up and down stairs", { 6, -25, -28, -31 }, 10, -36)
	for _, part in built do
		part:Destroy()
	end
	table.clear(built)
	for index, height in { 0.3, 0.6, 0.2, 0.8, 0.4, 1, 0.5, 0.3 } do
		-- 0.2 of a stud is left open after each.
		block(12 - 3 * (index - 1), 12 - 3 * (index - 1) - 2.8, height)
	end
	overFloor(player, "small steps and seams", { 8, 3, -2, -7 }, 12, -12)
	for _, part in built do
		part:Destroy()
	end
end

local function steering(player: Player)
	local route = {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, started = true }),
			phase({ slide = true, yaw = 90, ended = true }),
			phase({ time = 0.3 }),
		},
	}
	local result = run(player, route)
	local first, last = slideIn(result.log)
	local most, total = 0, 0
	if first and last then
		for index = first + 1, last - 1 do
			local change = result.log[index].yaw - result.log[index - 1].yaw
			change = math.deg(math.abs(math.atan2(math.sin(change), math.cos(change))))
			most = math.max(most, change)
			total += change
		end
	end
	check(
		"steers at most 45 degrees a second",
		most <= SLIDE.SteerRate / 60 + 0.01 and total > 35 and total <= SLIDE.SteerRate + 1,
		string.format("%.3f degrees in a step at most, %.1f in all", most, total)
	)
end

local function reducedMotion(player: Player)
	local route = slideRoute(23.5)
	route.reduced = true
	local result = run(player, route)
	local lowest = lowestEye(result.samples)
	check("reduced motion, the view still drops", math.abs(lowest - LOW_EYE) < 0.3, string.format("eye %.2f", lowest))
end

local function interrupted(player: Player)
	local function during(act: () -> ())
		return function()
			while not (player.Character and player.Character:GetAttribute("Sliding") == true) do
				task.wait()
			end
			task.wait(0.3)
			act()
		end
	end
	local route = {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, time = 2 }),
		},
	}
	local result = run(player, route, {
		during = during(function()
			PlayerState.setRole(player, "None")
		end),
	})
	local duration = measured(result.log)
	local final = result.log[#result.log]
	check(
		"a lost role ends the slide",
		duration > 0 and duration < 0.6 and not final.low and final.box ~= "Lowered",
		string.format("after %.3f s, low %s", duration, tostring(final.low))
	)

	result = run(player, route, {
		during = during(function()
			PlayerState.setStatus(player, "Grabbed")
		end),
	})
	duration = measured(result.log)
	check("a grab ends the slide", duration > 0 and duration < 0.6, string.format("after %.3f s", duration))

	local character: Model? = nil
	result = run(player, route, {
		during = during(function()
			character = player.Character;
			((character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0
		end),
	})
	local dead = character :: any
	check(
		"death ends the slide",
		dead ~= nil and dead:GetAttribute("Sliding") == false and dead:GetAttribute("SlideLow") == false,
		`sliding {dead and dead:GetAttribute("Sliding")}, low {dead and dead:GetAttribute("SlideLow")}`
	)
	local last = result.samples[#result.samples]
	check("the scrape stops at death", not last.sound, `playing: {last.sound}`)
	if player.Character == character then
		player:LoadCharacterAsync()
	end
	task.wait(3)
end

local function intoBody(player: Player, other: Player?)
	local standIn: Part? = nil
	local at = Vector3.new(LANE_X, 0, -18)
	if other then
		place(other, "Student", at.X, at.Z)
	else
		local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
		local height = root.Position.Y
		local part = solid("SlideTestBody", CFrame.identity, Vector3.new(2, 2.4, 2.4))
		part.Shape = Enum.PartType.Cylinder
		part.Size = Vector3.new(2, 2.4, 2.4)
		part.CFrame = CFrame.new(at.X, height, at.Z) * CFrame.Angles(0, 0, math.pi / 2)
		-- In the round bodies' group, and not the map's, so that no cast of the slide finds it.
		part.Parent = Workspace
		part.CollisionGroup = "BodyCollider"
		standIn = part
	end
	-- A real player is pushed along, so where they are is recorded at each step too.
	local theirs = {}
	if other then
		logs[other] = theirs
	end
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = -6 }),
			phase({ slide = true, time = 1.3 }),
		},
	})
	if other then
		logs[other] = nil
	end
	local positions: { [number]: Vector3 } = {}
	for _, entry in theirs do
		positions[entry.t] = entry.position
	end
	local closest, past = math.huge, false
	for _, entry in result.log do
		local where = if other then positions[entry.t] else (standIn :: Part).Position
		if entry.sliding and where then
			closest = math.min(closest, flat(entry.position - where).Magnitude)
			-- The slide goes north, towards -Z.
			past = past or entry.position.Z < where.Z
		end
	end
	if standIn then
		standIn:Destroy()
	end
	check(
		`a slide does not pass through {if other then "another player" else "a stand-in body"}`,
		slidesIn(result.log) == 1 and not past and closest > BODY_RADIUS * 2 - 0.4 and closest < 6,
		string.format("closest %.2f between the middles, got past: %s", closest, tostring(past))
	)
end

-- What the second player's screen draws of a slider of each role.
local function watched(player: Player, other: Player)
	for _, role in { "Student", "Chaser" } do
		place(other, "Student", LANE_X + 8, 0)
		local seen: any = nil
		task.spawn(function()
			-- Placing the slider takes under 2 s of this.
			seen = ask:InvokeClient(other, "watch", player.UserId)
		end)
		run(player, slideRoute(23.5), { role = role })
		while not seen do
			task.wait(0.1)
		end
		if role == "Student" then
			check(
				"another player sees the slide posed",
				seen.frames > 5 and seen.top < GAP and seen.ahead > 1,
				string.format("%d frames, highest %.2f, foot %.2f ahead", seen.frames, seen.top, seen.ahead)
			)
		else
			check(
				"another player sees the Chaser's figure clear the gap",
				seen.frames > 5 and seen.chaserTop > 0 and seen.chaserTop < GAP,
				string.format("%d frames, highest %.2f", seen.frames, seen.chaserTop)
			)
		end
	end
end

local function start()
	PureSlide(check)
	SprintBot.start()
	SlideBot.start()

	while #readyPlayers == 0 do
		task.wait(0.2)
	end
	local deadline = os.clock() + 8
	while #readyPlayers < #Players:GetPlayers() and os.clock() < deadline do
		task.wait(0.2)
	end
	local player, other = readyPlayers[1], readyPlayers[2]
	for _, each in readyPlayers do
		addInputs(each)
	end
	PlayerState.setStatus(player, "Alive")
	task.wait(1)

	local sections: { { any } } = {
		{ "AC1 and AC2", ac1And2 },
		{ "AC3", refusals },
		{ "chaining", chaining },
		{ "AC4", gap },
		{ "ceiling", ceiling },
		{ "walls", walls },
		{ "ledge", ledge },
		{ "off the edge", offTheEdge },
		{ "stairs and seams", stairsAndSeams },
		{ "steering", steering },
		{ "reduced motion", reducedMotion },
		{ "interruptions", interrupted },
		{
			"bodies",
			function(one: Player)
				intoBody(one, other)
			end,
		},
		{
			"watched",
			function(one: Player)
				if other then
					watched(one, other)
				else
					say("SKIPPED another player's view: needs a multiplayer test with 2 players")
				end
			end,
		},
	}
	-- To run some sections only, set SlideTestOnly on Workspace to their names.
	local only = Workspace:GetAttribute("SlideTestOnly")
	for _, section in sections do
		if type(only) == "string" and only ~= "" and not string.find(only, section[1], 1, true) then
			continue
		end
		say(`--- {section[1]}`)
		-- One section's error must not stop the others.
		local ok, problem = xpcall(section[2], debug.traceback, player)
		if not ok then
			check(`{section[1]} ran`, false, tostring(problem))
		end
		player:SetAttribute("SlideTestStamina", nil)
	end
	say("AC5 is for testers: with sound off, say when a slide is about to end")
end

-- After the movement step.
RunService:BindToAnimation(function()
	for player, log in logs do
		local entry = record(player)
		if entry then
			table.insert(log, entry)
		end
	end
end, Enum.StepFrequency.Hz60, 3001)

local ok, err = xpcall(start :: any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed`)
