-- Test only, built by slide.project.json and never published. Drives a real client and prints PASS
-- and FAIL lines for the slide, judged by the server's own record of each step, and by what the
-- client's screen showed for the view and the ring. No key is needed.
--
-- A plain Play checks everything. A multiplayer test with 2 players runs it too, and slides into the
-- second player's body instead of a stand-in. Run it again with the inbound and outbound minimum
-- delay in Studio's NetworkSettings at 75 ms each to see the prediction, and set them back to 0
-- afterwards. AC5 is for people: whether they can tell that a slide is about to end with sound off.
--
-- The sections starting with "cancel" are for letting go of Shift mid-slide and the pause after it.
-- Their AC numbers are that ticket's (KAN-31), where AC5, telling a cancel from a finished slide without
-- being told, is for people too.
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
local CrashState = require(Movement:WaitForChild("CrashState") :: ModuleScript) :: any
local Knockdown = require(Movement:WaitForChild("Knockdown") :: ModuleScript) :: any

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
		testBinding(found:FindFirstChild("Jump") :: Instance)
	end
	local gate = player:WaitForChild("GateContext", 10) :: Instance
	testBinding(gate:FindFirstChild("Blocked") :: Instance)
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

local function isBlocked(player: Player): boolean
	local context = player:FindFirstChild("GateContext")
	local action = context and context:FindFirstChild("Blocked")
	return action ~= nil and action:IsA("InputAction") and action:GetState() == true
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
		blocked = isBlocked(player),
		status = PlayerState.getStatus(player),
		standing = SlideState.isStandingUp(character),
		pending = SlideState.isWaitingToStand(character),
		standAt = SlideState.standUpStartedAt(character),
		down = Knockdown.isDown(character),
		gain = character:GetAttribute("SprintGain"),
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
	-- Held to the end, as letting go sooner would cancel the slide.
	press.phases[3] = phase({ slide = true, time = 1.2 })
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
				-- Held past the end, as letting go sooner would cancel the second slide.
				phase({ slide = true, time = 1.2 }),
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
					phase({ slide = true, time = 1.2 }),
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
				phase({ slide = true, time = 1.2 }),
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

-- Letting go of Shift mid-slide, and the pause after it.

local STAND = SLIDE.StandUpTime
local STAND_EYE = GameConfig.View.StandEyeHeight

-- Sprints, slides, lets go this long into the slide, then runs the phases given.
local function cancelRoute(at: number, after: { { [string]: any } }): { [string]: any }
	local phases = {
		phase({ sprint = false, time = 0.3 }),
		phase({ speed = 23.5 }),
		phase({ slide = true, slidFor = at }),
	}
	for _, each in after do
		table.insert(phases, each)
	end
	return { phases = phases }
end

type Pause = {
	first: number, -- the record of its first step
	over: number, -- the first record after it
	length: number, -- s, by the server's own record, -1 if it was still on when the log ended
	moved: number, -- studs, the furthest from where it began
	quiet: boolean, -- all through it: no walk, no jump, no slide, not low and no build-up
}

local function pausesIn(log: { any }): { Pause }
	local pauses = {}
	for index, entry in log do
		if not entry.standing or (index > 1 and log[index - 1].standing) then
			continue
		end
		local over, moved, quiet = index, 0, true
		while log[over] and log[over].standing do
			local each = log[over]
			moved = math.max(moved, flat(each.position - entry.position).Magnitude)
			quiet = quiet
				and each.walk == 0
				and each.jump == 0
				and not each.sliding
				and not each.low
				and (each.gain or 0) == 0
			over += 1
		end
		local length = if log[over] then log[over].t - entry.standAt else -1
		table.insert(pauses, { first = index, over = over, length = length, moved = moved, quiet = quiet })
	end
	return pauses
end

local function neverPaused(log: { any }): boolean
	for _, entry in log do
		if entry.standing or entry.pending then
			return false
		end
	end
	return true
end

-- One pause of the right length, after one slide.
local function onePause(log: { any }): (boolean, string)
	local pauses = pausesIn(log)
	local pause = pauses[1]
	local ok = #pauses == 1 and slidesIn(log) == 1 and pause.length >= 0.35 and pause.length <= 0.45
	local detail =
		string.format("%d slides, %d pauses, %.3f s", slidesIn(log), #pauses, if pause then pause.length else -1)
	return ok, detail
end

-- How often stamina dropped by more than a drain could in one step.
local function charges(log: { any }): number
	local count = 0
	for index = 2, #log do
		count += if log[index - 1].stamina - log[index].stamina > 5 then 1 else 0
	end
	return count
end

-- How far the root rose, from this record on.
local function rise(log: { any }, from: number, to: number?): number
	local start, highest = log[from].position.Y, 0
	for index = from, to or #log do
		highest = math.max(highest, log[index].position.Y - start)
	end
	return highest
end

local function cancels(player: Player)
	for _, at in { 0.1, 0.5, 0.9 } do
		local lengths, good, worstMoved, quiet = {}, 0, 0, true
		local detail = {}
		for _ = 1, RUNS do
			local result = run(player, cancelRoute(at, { phase({ time = 1 }) }))
			local ok, found = onePause(result.log)
			local pause = pausesIn(result.log)[1]
			local released = measured(result.log)
			if pause then
				worstMoved = math.max(worstMoved, pause.moved)
				quiet = quiet and pause.quiet
				table.insert(lengths, string.format("%.3f", pause.length))
			end
			good += if ok and math.abs(released - at) <= 0.1 then 1 else 0
			table.insert(detail, string.format("let go at %.3f: %s, %d rollbacks", released, found, result.rollbacks))
		end
		say(`REPORT cancel at {at}: {table.concat(detail, "; ")}`)
		check(
			`cancel AC1 letting go at {at} s gives one pause of 0.35 to 0.45 s`,
			good == RUNS,
			`{good} of {RUNS}, pauses {table.concat(lengths, " ")}`
		)
		check(
			`cancel AC1 letting go at {at} s, the pause stops the body`,
			worstMoved < 0.5 and quiet,
			string.format("moved %.2f at most, no walk, jump or build-up: %s", worstMoved, tostring(quiet))
		)
	end

	-- A full slide, let go of just after its end and 0.3 s later.
	for _, later in { 0, 0.3 } do
		local paused, bars, short, worstRise = 0, 0, 0, 0
		for _ = 1, RUNS do
			local route = slideRoute(23.5, phase({ time = 1 }))
			if later > 0 then
				table.insert(route.phases, 4, phase({ slide = true, time = later }))
			end
			local result = run(player, route)
			local barShown, ended, level = false, nil :: number?, nil :: number?
			local began = false
			for _, sample in result.samples do
				barShown = barShown or sample.bar
				began = began or sample.sliding
				if began and not sample.sliding then
					ended = ended or sample.t
					-- The sprint goes on from a full slide, and its bob moves the view.
					local near = 0.05 + GameConfig.View.BobHeight
					if not level and sample.eyeHeight and math.abs(sample.eyeHeight - STAND_EYE) <= near then
						level = sample.t
					end
				end
			end
			local took = if ended and level then level - ended else 99
			worstRise = math.max(worstRise, took)
			local duration = measured(result.log)
			paused += if neverPaused(result.log) then 0 else 1
			bars += if barShown then 1 else 0
			short += if duration >= 0.95 then 0 else 1
		end
		check(
			`cancel AC2 a full slide let go {later} s after its end has no pause`,
			paused == 0 and bars == 0 and short == 0,
			`of {RUNS} runs, {paused} paused, {bars} showed the bar, {short} were cut short`
		)
		check(
			`cancel a full slide let go {later} s after its end, the view rises quickly`,
			worstRise <= 0.15,
			string.format("level %.3f s after at most", worstRise)
		)
	end

	-- Keys held through the pause, with and without sprint.
	for _, sprint in { false, true } do
		local result = run(player, cancelRoute(0.5, { phase({ sprint = sprint, time = 1.6 }) }))
		local log = result.log
		local pause = pausesIn(log)[1]
		local name = if sprint then "W and sprint" else "W"
		if not pause or not log[pause.over + 60] then
			check(`cancel AC4 {name} held through the pause`, false, "no whole pause")
			continue
		end
		local first, after = log[pause.over], log[pause.over + 1]
		local moved = flat(after.position - first.position).Magnitude
		local later = log[pause.over + 60]
		local walk = GameConfig.Student.WalkSpeed
		local speeds = if sprint
			then first.walk >= walk - 0.01 and first.walk < walk + 1.5 and later.walk > walk + 4
			else math.abs(first.walk - walk) < 0.01 and math.abs(later.walk - walk) < 0.01
		check(
			`cancel AC4 {name} held through the pause works on the first step after it`,
			speeds and moved > 0.01,
			string.format(
				"walk %.2f, then %.2f a second on, moved %.3f by the next step",
				first.walk,
				later.walk,
				moved
			)
		)
		if sprint then
			local least, start = math.huge, log[pause.first].stamina
			for index = pause.first, pause.over - 1 do
				least = math.min(least, log[index].stamina)
			end
			check(
				"cancel sprint held in the pause drains nothing",
				least >= start - 1e-3,
				string.format("%.2f at its start, %.2f at least", start, least)
			)
			-- What the cancel cost against sprinting on at the slide's last speed.
			local _, last = slideIn(log)
			if last and log[last + 90] then
				local covered = flat(log[last + 90].position - log[last].position).Magnitude
				say(
					string.format(
						"REPORT cancel: %.1f studs short of sprinting on, over 1.5 s",
						SLIDE.EndSpeed * 1.5 - covered
					)
				)
			end
		end
	end

	-- A tap: a slide of a step or two, and then the whole pause.
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, time = 0.04 }),
			phase({ time = 1 }),
		},
	})
	local ok, found = onePause(result.log)
	local jumpiest, last = 0, nil :: any
	for _, sample in result.samples do
		if last and sample.eyeHeight and last.eyeHeight then
			-- Beyond what the view's own easing covers in this long.
			local most = (STAND_EYE - LOW_EYE) / GameConfig.View.EyeMoveTime * (sample.t - last.t)
			jumpiest = math.max(jumpiest, math.abs(sample.eyeHeight - last.eyeHeight) - most)
		end
		last = sample
	end
	local duration = measured(result.log)
	check(
		"cancel a tap of Shift gives a whole pause and no jump of the view",
		ok and duration < 0.15 and jumpiest <= 0.1,
		string.format("slid %.3f s, %s, view %.2f over its pace", duration, found, jumpiest)
	)

	result = run(player, cancelRoute(0.3, { phase({ time = 1.2 }) }), { role = "Chaser" })
	duration = measured(result.log)
	check(
		"cancel the Chaser letting go slides on, with no pause",
		duration >= 0.95 and duration <= 1.05 and neverPaused(result.log),
		string.format("%.3f s", duration)
	)
end

local function cancelPresses(player: Player)
	for _, sprint in { false, true } do
		-- Shift down and up again every 0.05 s, from the release until well after the pause.
		local after = {}
		for index = 1, 12 do
			table.insert(after, phase({ sprint = sprint, slide = index % 2 == 0, time = 0.05 }))
		end
		table.insert(after, phase({ sprint = sprint, time = 0.5 }))
		local result = run(player, cancelRoute(0.3, after))
		local ok, found = onePause(result.log)
		local flashed = result.log[#result.log].refusedAt ~= result.log[1].refusedAt
		check(
			`cancel AC3 Shift pressed again and again, sprint {sprint}`,
			ok and charges(result.log) == 1 and not flashed,
			`{found}, charged {charges(result.log)} times, bar flashed: {flashed}`
		)
	end

	local result = run(player, cancelRoute(0.3, { phase({ time = 0.1 }), phase({ slide = true, time = 2.5 }) }))
	local ok, found = onePause(result.log)
	check("cancel AC3 Shift held out of the pause starts no slide", ok, found)

	result = run(
		player,
		cancelRoute(0.3, { phase({ time = 0.1 }), phase({ jump = true, time = 0.1 }), phase({ time = 1 }) })
	)
	local pause = pausesIn(result.log)[1]
	local high = if pause then rise(result.log, pause.first) else 99
	check(
		"cancel Space tapped in the pause causes no jump, then or after",
		high < 0.5,
		string.format("root rose %.2f", high)
	)

	result = run(player, cancelRoute(0.3, { phase({ sprint = false, jump = true, time = 1 }) }))
	pause = pausesIn(result.log)[1]
	high = if pause then rise(result.log, pause.first, pause.over - 1) else 99
	check("cancel Space held does not jump in the pause", high < 0.5, string.format("root rose %.2f", high))
	say(
		string.format(
			"REPORT cancel: with Space held on, the root rose %.2f after the pause",
			if pause then rise(result.log, pause.over) else -1
		)
	)

	result = run(
		player,
		cancelRoute(0.3, { phase({ time = 0.8 }), phase({ jump = true, time = 0.2 }), phase({ time = 0.8 }) })
	)
	pause = pausesIn(result.log)[1]
	high = if pause then rise(result.log, pause.over) else -1
	check("cancel a new press of Space after the pause jumps", high > 2, string.format("root rose %.2f", high))
end

local function cancelWaits(player: Player)
	-- Let go under a lid that ends 26 studs on.
	local lid = solid("SlideTestLid", CFrame.new(LANE_X, GAP + 1, -15), Vector3.new(10, 2, 30))
	local result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = 4 }),
			phase({ slide = true, slidFor = 0.4 }),
			phase({ jump = true, time = 0.2 }),
			phase({ slide = true, time = 0.3 }),
			phase({ z = -38 }),
			phase({ time = 1 }),
		},
	})
	lid:Destroy()
	local log = result.log
	local _, last = slideIn(log)
	local pause = pausesIn(log)[1]
	if last and pause then
		local waited, held, fastest, highest = 0, true, 0, rise(log, last, pause.first)
		for index = last, pause.first - 1 do
			local entry = log[index]
			waited += 1
			held = held and entry.pending and entry.low and not entry.sliding and entry.jump == 0
			-- After the slide's speed has worn off.
			if index >= last + 12 then
				fastest = math.max(fastest, entry.speed)
			end
		end
		local ok, found = onePause(log)
		check(
			"cancel under a ceiling it waits, crawling",
			waited > 30 and held and fastest <= GameConfig.Student.WalkSpeed + 0.5 and highest < 0.5,
			string.format(
				"%d steps, low and no jump: %s, %.2f studs/s at most, rose %.2f",
				waited,
				tostring(held),
				fastest,
				highest
			)
		)
		check(
			"cancel under a ceiling, one pause once there is room",
			ok and log[pause.first].position.Z < -30,
			string.format("%s, begun at z %.1f", found, log[pause.first].position.Z)
		)
	else
		check("cancel under a ceiling it waits, crawling", false, "no slide or no pause")
	end
	local barred = false
	for _, sample in result.samples do
		barred = barred or (sample.bar and sample.low)
	end
	check("cancel no bar while waiting", not barred, `shown while low: {barred}`)

	-- Let go just past a ledge 6 studs high.
	local top = solid("SlideTestLedge", CFrame.new(LANE_X, 3, 25), Vector3.new(10, 6, 50))
	result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ z = 8 }),
			phase({ slide = true, z = -2.5 }),
			phase({ time = 1.2 }),
		},
	}, { z = 45, height = 6 })
	top:Destroy()
	log = result.log
	local _, ended = slideIn(log)
	pause = pausesIn(log)[1]
	local ok, found = onePause(log)
	local airborne = ended ~= nil and not log[ended].floor
	local landed = pause ~= nil and log[pause.first].floor
	check(
		"cancel let go in the air, the pause comes on landing",
		ok and airborne and landed and ended ~= nil and pause.first > ended,
		string.format(
			"%s, in the air at the release: %s, floor at its start: %s",
			found,
			tostring(airborne),
			tostring(landed)
		)
	)
end

-- While a player is in this, a release is made to fall on the step where the slide's time runs out.
local tied: Player? = nil

local function cancelInterruptions(player: Player)
	local function duringPause(act: () -> ())
		return function()
			while not (player.Character and SlideState.isStandingUp(player.Character)) do
				task.wait()
			end
			task.wait(0.1)
			act()
		end
	end
	local route = cancelRoute(0.3, { phase({ time = 1.2 }) })

	-- True if the pause was on just before this record, and off from it on.
	local function overAt(log: { any }, from: number?): boolean
		if not from or from < 2 or not log[from - 1].standing then
			return false
		end
		for index = from, #log do
			if log[index].standing or log[index].pending then
				return false
			end
		end
		return true
	end

	local result = run(player, route, {
		during = duringPause(function()
			PlayerState.setStatus(player, "Grabbed")
		end),
	})
	local grabbed: number? = nil
	for index, entry in result.log do
		if entry.status == "Grabbed" then
			grabbed = index
			break
		end
	end
	check("cancel a grab in the pause ends it at once", overAt(result.log, grabbed), `grabbed at record {grabbed}`)

	result = run(player, route, {
		during = duringPause(function()
			PlayerState.setRole(player, "None")
		end),
	})
	local pause = pausesIn(result.log)[1]
	check(
		"cancel a lost role ends the pause",
		pause ~= nil and pause.length > 0 and pause.length < 0.3,
		string.format("after %.3f s", if pause then pause.length else -1)
	)

	-- A crash in the pause, as the server's own part of it would do.
	result = run(player, cancelRoute(0.3, { phase({ time = 2.5 }) }), {
		during = duringPause(function()
			CrashState.knock(player.Character, "Student", time())
		end),
	})
	local downed: number? = nil
	for index, entry in result.log do
		if entry.down then
			downed = index
			break
		end
	end
	local last = result.log[#result.log]
	check(
		"cancel a crash in the pause takes over, with no pause after it",
		overAt(result.log, downed) and not last.down and not last.low and last.walk > 0,
		`down at record {downed}, at the end down {last.down}, low {last.low}, WalkSpeed {last.walk}`
	)

	local character: Model? = nil
	result = run(player, route, {
		during = duringPause(function()
			character = player.Character;
			((character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0
		end),
	})
	local dead = character :: any
	check(
		"cancel death ends the pause",
		dead ~= nil and dead:GetAttribute("StandUp") == -1,
		`StandUp {dead and dead:GetAttribute("StandUp")}`
	)
	if player.Character == character then
		player:LoadCharacterAsync()
	end
	task.wait(3)

	-- Shift comes up while keys are going elsewhere. Short, or the input controller puts its own value back.
	result = run(player, {
		phases = {
			phase({ sprint = false, time = 0.3 }),
			phase({ speed = 23.5 }),
			phase({ slide = true, slidFor = 0.3 }),
			phase({ slide = true, blocked = true, time = 0.03 }),
			phase({ blocked = true, time = 0.03 }),
			phase({ time = 1.2 }),
		},
	})
	local covered = false
	for index = 2, #result.log do
		if result.log[index - 1].shift and not result.log[index].shift then
			covered = result.log[index].blocked
			break
		end
	end
	local duration = measured(result.log)
	check(
		"cancel Shift let go while blocked is no cancel",
		covered and duration >= 0.95 and neverPaused(result.log),
		string.format("blocked at the release: %s, slid %.3f s", tostring(covered), duration)
	)

	tied = player
	result = run(player, cancelRoute(0.5, { phase({ time = 1 }) }))
	tied = nil
	local first, last = slideIn(result.log)
	local forced = first ~= nil and last ~= nil and result.log[last].startedAt ~= result.log[first].startedAt
	duration = measured(result.log)
	check(
		"cancel release and the slide's end on one step is a finished slide",
		forced and duration < 0.8 and neverPaused(result.log),
		string.format("tie made: %s, let go %.3f s in", tostring(forced), duration)
	)
end

-- Let go on a slope like the one over the stairs, going up and going down.
local function cancelSlope(player: Player)
	local built: { BasePart } = {}
	for _, frame in { CFrame.new(LANE_X, 4, 5.8) * CFrame.Angles(0, math.pi, 0), CFrame.new(LANE_X, 4, -31) } do
		local wedge = Instance.new("WedgePart")
		wedge.Name = "SlideTestSlope"
		wedge.Anchored = true
		wedge.Size = Vector3.new(10, 8, 11.2)
		wedge.CFrame = frame
		wedge.Parent = Workspace:FindFirstChild("Map")
		table.insert(built, wedge)
	end
	table.insert(built, solid("SlideTestStep", CFrame.new(LANE_X, 4, -12.6), Vector3.new(10, 8, 25.6)))
	for _, case: { any } in { { "up", 11, 11.4, 0.2 }, { "down", -27, -25.4, -36.6 } } do
		local from, to = case[3] :: number, case[4] :: number
		local log = run(player, {
			phases = {
				phase({ sprint = false, time = 0.3 }),
				phase({ z = case[2] }),
				phase({ slide = true, slidFor = 0.15 }),
				phase({ time = 0.8 }),
			},
		}).log
		local pause = pausesIn(log)[1]
		local ok, found = onePause(log)
		local at = if pause then log[pause.first].position.Z else 0
		-- The body settles on the slope, from below going up and from above going down. A hop is a rise
		-- that comes down again.
		local hop = math.huge
		if pause then
			local lowest = pause.first
			for index = pause.first, pause.over - 1 do
				lowest = if log[index].position.Y < log[lowest].position.Y then index else lowest
			end
			hop = rise(log, lowest, pause.over - 1) - (log[pause.over - 1].position.Y - log[lowest].position.Y)
		end
		check(
			`cancel going {case[1]} a slope stops there for one pause, without a hop`,
			ok and at < from and at > to and pause.moved < 0.5 and hop < 0.1 and pause.quiet,
			string.format(
				"%s, at z %.2f, moved %.2f, came down %.2f after rising",
				found,
				at,
				if pause then pause.moved else -1,
				hop
			)
		)
	end
	for _, part in built do
		part:Destroy()
	end
end

-- What the screen showed: the view rising with the pause and level after it, and the bar.
local function cancelView(player: Player)
	for _, case in { { 0.1, false }, { 0.5, false }, { 0.9, false }, { 0.5, true } } do
		local at, reduced = case[1] :: number, case[2] :: boolean
		local route = cancelRoute(at, { phase({ time = 1 }) })
		route.reduced = reduced
		local result = run(player, route)
		local samples = result.samples
		local first: number?, over: number? = nil, nil
		for index, sample in samples do
			if sample.standing and not first then
				first = index
			elseif first and not sample.standing then
				over = index
				break
			end
		end
		local name = `cancel at {at}{if reduced then ", reduced motion" else ""}`
		if not first or not over then
			check(`{name}: the view is level in the first frame after the pause`, false, "no whole pause seen")
			continue
		end
		local lowest, highest, jumpiest, fell = math.huge, -math.huge, 0, 0
		local off, barless, met = 0, 0, false
		for index = first, over - 1 do
			local sample, before = samples[index], samples[index - 1]
			local height = sample.eyeHeight
			lowest, highest = math.min(lowest, height), math.max(highest, height)
			local most = (STAND_EYE - LOW_EYE) / GameConfig.View.EyeMoveTime * (sample.t - before.t)
			jumpiest = math.max(jumpiest, math.abs(height - before.eyeHeight) - most)
			-- Once on the pause's own line, the view only rises. The tolerances are the last of the bob.
			local line = LOW_EYE + (STAND_EYE - LOW_EYE) * math.clamp((sample.t - sample.standAt) / STAND, 0, 1)
			if met then
				fell = math.max(fell, before.eyeHeight - height)
			end
			met = met or math.abs(height - line) <= 0.15
			-- The bar is drawn after these samples are taken, so it is judged a frame late.
			if index >= first + 2 then
				if not sample.bar or type(sample.barFill) ~= "number" then
					barless += 1
				else
					local share = math.clamp((before.t - sample.standAt) / STAND, 0, 1)
					off = math.max(off, math.abs(sample.barFill - share))
				end
			end
		end
		local level = samples[over].eyeHeight
		check(
			`{name}: the view is level in the first frame after the pause`,
			math.abs(level - STAND_EYE) <= 0.05,
			string.format("%.3f above the floor", level)
		)
		check(
			`{name}: the view rises with the pause, with no jump`,
			met and highest <= STAND_EYE + 0.05 and fell <= 0.15 and jumpiest <= 0.1 and (at < 0.5 or lowest < 3),
			string.format("%.2f to %.2f, fell %.2f at most, %.2f over its pace", lowest, highest, fell, jumpiest)
		)
		local left = false
		for index = over + 2, #samples do
			left = left or samples[index].bar
		end
		check(
			`{name}: the bar fills with the pause and goes`,
			barless == 0 and off <= 0.1 and not left,
			string.format("%.3f off at most, %d frames without it, left showing: %s", off, barless, tostring(left))
		)
		say(`REPORT {name}: {result.rollbacks} rollbacks`)
	end
end

-- The engine caps all the attributes of one instance at 1024 bytes, and a write past that throws, which
-- stops the movement step. So the most the game ever puts on a character is put on the live one: every
-- attribute that src sets, with its longest string. Anything else the character already has stays on it,
-- except what the test's bot adds.
local function attributeRoom(player: Player)
	place(player, "Student", LANE_X, START_Z)
	local character = player.Character :: Model
	local worst: { [string]: any } = {
		ClickOwner = "Ignored",
		ShiftOwner = "Ignored",
		StaminaRole = "Student",
		SlideBoxGroup = "Default",
		SpawnLook = Vector3.zero,
		ViewHeldFor = 0,
		ViewLeads = true,
		SpawnRound = 1,
		SpottedChase = true,
		StandUp = 0,
	}
	for name in
		string.gmatch(
			"ActionsDown ActionsHeld ActionsPressed HoldingSince GrabAim GrabStartedAt "
				.. "SlideStartedAt SlideEndedAt SlideYaw SprintGain WallRunStartedAt WallRunYaw WallRunSide "
				.. "Stamina StaminaRecoverTime StaminaRefusedAt",
			"%a+"
		)
	do
		worst[name] = 0
	end
	for name in string.gmatch("Sliding SlideLow WallRunning StaminaTired WallClosed", "%a+") do
		worst[name] = false
	end
	for index = 1, 6 do
		worst[`Look{index}`] = Vector3.zero
	end
	for index = 1, 3 do
		worst[`WallUsed{index}`] = Vector3.zero
	end

	-- Nothing from here to the end yields, so no step runs between the changes and their undoing.
	local before = character:GetAttributes()
	-- The test's own bot leaves these, and the game never does.
	for name in before do
		if string.find(name, "SprintBot", 1, true) then
			character:SetAttribute(name, nil)
		end
	end
	local put, problem = pcall(function()
		for name, value in worst do
			character:SetAttribute(name, value)
		end
	end)
	-- A number costs its name's length and 14 bytes, so this one costs 20.
	local spare = put and pcall(character.SetAttribute, character, "Probe6", 0)
	-- The engine's own count of each: the name, 6 bytes, and the value.
	local total = 0
	for name, value in character:GetAttributes() do
		local size = if type(value) == "number"
			then 8
			elseif type(value) == "boolean" then 1
			elseif type(value) == "string" then 4 + #value
			else 12
		total += if name == "Probe6" then 0 else #name + 6 + size
	end
	character:SetAttribute("Probe6", nil)
	-- The shorter values go back first, so that there is always room.
	for name in character:GetAttributes() do
		if before[name] == nil then
			character:SetAttribute(name, nil)
		end
	end
	for name, value in before do
		character:SetAttribute(name, value)
	end
	check(
		"cancel the attributes of a character leave 20 bytes free at the worst",
		put and spare,
		if put then `{total} of 1024 bytes, 20 more accepted: {spare}` else `not all fit: {problem}`
	)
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
		{ "cancel", cancels },
		{ "cancel presses", cancelPresses },
		{ "cancel waits", cancelWaits },
		{ "cancel interruptions", cancelInterruptions },
		{ "cancel slope", cancelSlope },
		{ "cancel view", cancelView },
		{ "attributes", attributeRoom },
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
	-- To run some sections only, set SlideTestOnly on Workspace to their names, in 50 characters at
	-- most: Play drops a longer one.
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

-- Before the movement step: moves the slide's start back, so that its time is up as Shift comes up.
RunService:BindToAnimation(function()
	local character = tied and tied.Character
	if character and character:GetAttribute("Sliding") == true and not shiftDown(tied :: Player) then
		character:SetAttribute("SlideStartedAt", time() - SLIDE.Duration)
	end
end, Enum.StepFrequency.Hz60, 2999)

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
