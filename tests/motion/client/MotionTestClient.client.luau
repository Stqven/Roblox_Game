-- Test only, built by motion.project.json and never published. Plays a made-up chase through BodyMotion,
-- 60 times a second, and prints PASS and FAIL lines. Then it checks that the player's own joints follow.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local GameConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").GameConfig)
local client = script.Parent.Parent:WaitForChild("Client")
local SprintFeel = require(client:WaitForChild("SprintFeel") :: ModuleScript) :: any
local GrabEffects = require(client:WaitForChild("Controllers"):WaitForChild("GrabEffects") :: ModuleScript) :: any
local BodyMotion = require(client:WaitForChild("BodyMotion") :: ModuleScript) :: any

local STEP = 1 / 60
local passed, failed = 0, 0

local function say(text: string)
	print(`[MotionTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

type Part = { name: string, seconds: number, from: Vector3, to: Vector3, low: boolean?, air: boolean? }
local AHEAD = Vector3.new(0, 0, -1)
local STORY: { Part } = {
	{ name = "standing", seconds = 1, from = Vector3.zero, to = Vector3.zero },
	{ name = "starting", seconds = 0.2, from = Vector3.zero, to = AHEAD * 14 },
	{ name = "jogging", seconds = 1, from = AHEAD * 14, to = AHEAD * 14 },
	{ name = "building up", seconds = 1.5, from = AHEAD * 14, to = AHEAD * 24 },
	{ name = "sprinting", seconds = 1, from = AHEAD * 24, to = AHEAD * 24 },
	{ name = "sliding", seconds = 1, from = AHEAD * 28, to = AHEAD * 24, low = true },
	{ name = "running on", seconds = 0.8, from = AHEAD * 24, to = AHEAD * 24 },
	{ name = "jumping", seconds = 0.35, from = AHEAD * 24 + Vector3.yAxis * 40, to = AHEAD * 24, air = true },
	{ name = "falling", seconds = 0.35, from = AHEAD * 24, to = AHEAD * 24 - Vector3.yAxis * 40, air = true },
	{ name = "landing", seconds = 0.8, from = AHEAD * 24, to = AHEAD * 24 },
	{ name = "slowing", seconds = 0.3, from = AHEAD * 24, to = AHEAD * 14 },
	{ name = "to the side", seconds = 0.8, from = AHEAD * 14, to = Vector3.xAxis * 14 },
	{ name = "backwards", seconds = 1, from = Vector3.xAxis * 14, to = AHEAD * -14 },
	{ name = "stopping", seconds = 0.6, from = AHEAD * -14, to = Vector3.zero },
}

local function story()
	local state = BodyMotion.new()
	local last: any = nil
	local lastPhase, steps = 0, 0
	for _, part in STORY do
		local worst, which = 0, ""
		local count = math.round(part.seconds / STEP)
		for index = 1, count do
			local pose = BodyMotion.step(state, {
				velocity = part.from:Lerp(part.to, index / count),
				low = part.low == true,
				tight = false,
				slideTurn = 0,
				grounded = not part.air,
				held = false,
				own = false,
			}, STEP)
			if last then
				for name, turn in pose.turns do
					local _, angle = (last.turns[name]:Inverse() * turn):ToAxisAngle()
					angle = math.deg(math.abs(angle))
					if angle > worst then
						worst, which = angle, name
					end
				end
			end
			last = pose
			if part.name == "jogging" then
				steps += ((state.phase - lastPhase) % 1) * 2
			end
			lastPhase = state.phase
		end
		check(`{part.name} is smooth`, worst < 30, string.format("%.1f degrees a frame at most, %s", worst, which))
		if part.name == "sliding" then
			check("the slide is low", last.hips.Y < -1.5, string.format("hips %.2f", last.hips.Y))
		elseif part.name == "standing" then
			check("standing is still", last.hips.Y > -0.2, string.format("hips %.2f", last.hips.Y))
		end
	end
	check("a jog takes 3 to 4 steps a second", steps > 3 and steps < 4, string.format("%.1f", steps))
end

-- A grab and a throw over a standing body, and a slow walk.
local function acts()
	for name, length in { Grab = 0.9, Throw = 1.3 } do
		local state = BodyMotion.new()
		local input = {
			velocity = Vector3.zero,
			low = false,
			tight = false,
			slideTurn = 0,
			grounded = true,
			held = false,
			own = false,
		}
		local before = BodyMotion.step(state, input, STEP)
		local out, twist, over = 0, 0, false
		local back, ahead, legs = 0, 0, 0
		for index = 0, math.ceil(length / STEP) do
			local elapsed = index * STEP
			local pose = BodyMotion.step(state, input, STEP)
			over = not BodyMotion.act(pose, name, elapsed)
			local chest = pose.turns.UpperTorso
			local _, yaw = chest:ToOrientation()
			twist = math.max(twist, math.deg(math.abs(yaw)))
			if name == "Grab" and math.abs(elapsed - GameConfig.Grab.WindUp) < STEP / 2 then
				-- The way the forearm points, as the grab begins to count.
				local arm = chest * pose.turns.RightUpperArm * pose.turns.RightLowerArm
				out = (-arm.UpVector).Z
			end
			if name == "Throw" then
				back, ahead = math.max(back, pose.hips.Z), math.min(ahead, pose.hips.Z)
				local _, bend = pose.turns.LeftUpperLeg:ToAxisAngle()
				legs = math.max(legs, math.deg(math.abs(bend)))
				if math.abs(elapsed - BodyMotion.THROW_RELEASE) < STEP / 2 then
					local arm = pose.turns.LowerTorso * chest * pose.turns.RightUpperArm * pose.turns.RightLowerArm
					out = (-arm.UpVector).Y
				end
			end
			before = pose
		end
		check(`a {name} winds the chest`, twist > 20, string.format("%.0f degrees", twist))
		check(`a {name} ends`, over and before ~= nil, `{over}`)
		if name == "Throw" then
			check(
				"a throw uses the legs and hips",
				back > 0.25 and ahead < -0.5 and legs > 40,
				string.format("hips %.2f back and %.2f ahead, thigh %.0f degrees", back, -ahead, legs)
			)
			check("a throw lets go over the shoulder", out > 0.2, string.format("arm %.2f up", out))
			local still = BodyMotion.step(state, input, STEP)
			local hips = still.hips
			BodyMotion.act(still, name, BodyMotion.THROW_RELEASE, 0)
			check("with no room there is no step", still.hips == hips, tostring(still.hips))
		end
		if name == "Grab" then
			check("the arm is out when the grab counts", out < -0.85, string.format("%.2f of the way ahead", -out))
		end
	end
	local swing = { begunAt = 0 }
	local windUp = GameConfig.Grab.WindUp
	local early = GrabEffects.armPose(swing, windUp - 0.1)
	local before = GrabEffects.armPose(swing, windUp - STEP)
	local counts = GrabEffects.armPose(swing, windUp)
	check(
		"on her own screen the arm is out as the grab counts, not before",
		early == 0 and before < 1 and counts == 1,
		string.format("0.1 s before %.2f, a step before %.2f, then %.2f", early, before, counts)
	)
	local least, most = 0, 0
	for elapsed = 0, 1.4, STEP do
		local move, roll = SprintFeel.throw(elapsed)
		least, most = math.min(least, move.Y), math.max(most, math.deg(math.abs(roll)))
	end
	SprintFeel.setReducedMotion(true)
	local calm, level = SprintFeel.throw(0.6)
	SprintFeel.setReducedMotion(false)
	check(
		"her view follows her throw, and not with reduced motion",
		least < -0.3 and least > -0.6 and most < 4 and calm == Vector2.zero and level == 0,
		string.format("%.2f studs, %.1f degrees", least, most)
	)
	local state, phases = BodyMotion.new(), 0
	for index = 1, 180 do
		local last = state.phase
		BodyMotion.step(state, {
			velocity = Vector3.new(0, 0, -7),
			low = false,
			tight = false,
			slideTurn = 0,
			grounded = true,
			held = false,
			own = false,
		}, STEP)
		if index > 60 then
			phases += (state.phase - last) % 1
		end
	end
	check("a walk at 7 takes 3 to 4 steps a second", phases > 3 and phases < 4, string.format("%.1f", phases))
end

-- The view of a Student at full speed, from the numbers SprintFeel gives for each moment.
local function view()
	local body = Instance.new("Model")
	body:SetAttribute("SprintGain", 1)
	local flying = false
	local humanoid = {
		Parent = body,
		GetState = function()
			return if flying then Enum.HumanoidStateType.Freefall else Enum.HumanoidStateType.Running
		end,
	}
	local root, camera = Instance.new("Part"), Instance.new("Camera")
	local feel = SprintFeel.new()
	local loop = 12.2 / 24 -- s for two steps
	local clock = 0
	local function step(): (Vector2, number)
		clock += STEP
		return SprintFeel.step(feel, "Student", camera, humanoid, root, clock / loop % 1, STEP)
	end
	for _ = 1, 120 do
		step()
	end
	local down, side, tilt, wrong, lowestAt = 0, 0, 0, 0, 0
	for _ = 1, 60 do
		local move, roll = step()
		if -move.Y > down then
			down, lowestAt = -move.Y, clock / loop % 0.5 * loop
		end
		side, tilt = math.max(side, math.abs(move.X)), math.max(tilt, math.deg(math.abs(roll)))
		for pitch = -80, 80, 5 do
			local turned = CFrame.Angles(math.rad(pitch), 0, 0)
			local fade = math.max(0, 1 - 2 * math.abs(turned.LookVector.Y))
			local right = (turned * CFrame.Angles(0, 0, roll * fade)).RightVector
			wrong = math.max(wrong, math.deg(math.abs(math.atan2(-right.Z, right.X))))
		end
	end
	check(
		"the view swings",
		down > 0.09 and down <= 0.1 and side > 0.05 and side < 0.07 and tilt < 0.7,
		string.format("down %.3f, side %.3f studs, roll %.2f degrees", down, side, tilt)
	)
	check(
		"the view is lowest as a foot lands",
		math.min(lowestAt, loop / 2 - lowestAt) < 0.05,
		string.format("%.3f s after", lowestAt)
	)
	check("the roll doesn't turn the player", wrong < 0.5, string.format("%.3f degrees at most", wrong))

	body:SetAttribute("SprintGain", 0)
	flying = true
	for _ = 1, 60 do
		step()
	end
	flying = false
	local dip = 0
	for _ = 1, 30 do
		dip = math.max(dip, -step().Y)
	end
	check("a landing dips the view", dip > 0.06 and dip <= 0.1 and step().Y > -0.01, string.format("%.3f studs", dip))

	SprintFeel.setReducedMotion(true)
	body:SetAttribute("SprintGain", 1)
	local most = 0
	for index = 1, 120 do
		flying = index < 60
		local move, roll = step()
		most = math.max(most, move.Magnitude, math.abs(roll))
	end
	SprintFeel.setReducedMotion(false)
	check("reduced motion keeps the view still", most == 0 and camera.FieldOfView < 70.5, string.format("%.3f", most))
end

local function own()
	-- The round gives everyone a new body now and then, so find one that has settled.
	local character: any = nil
	repeat
		character = Players.LocalPlayer.Character or Players.LocalPlayer.CharacterAdded:Wait()
		task.wait(1)
	until character.Parent and character == Players.LocalPlayer.Character and Players.LocalPlayer:HasAppearanceLoaded()
	-- Standing still, every joint stays within the little that breathing moves it.
	local idle = BodyMotion.sample("Idle", 0)
	local worst, which, count = 0, "", 0
	for _ = 1, 30 do
		RunService.PreRender:Wait()
		for part, turn in idle.turns do
			for _, joint in character[part]:GetChildren() do
				if joint:IsA("AnimationConstraint") then
					local _, angle = ((joint :: any).Transform:Inverse() * turn):ToAxisAngle()
					angle = math.deg(math.abs(angle))
					if angle > worst then
						worst, which = angle, part
					end
					count += 1
				end
			end
		end
	end
	check(
		"all 15 of the player's joints follow the clip",
		count == 30 * 15 and worst < 6,
		string.format("off by %.2f degrees at most, %s, %d readings", worst, which, count)
	)
end

story()
acts()
view()
own()
say(`DONE: {passed} passed, {failed} failed`)
