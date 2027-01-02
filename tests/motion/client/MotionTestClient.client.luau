-- Test only, built by motion.project.json and never published. Plays a made-up chase through BodyMotion,
-- 60 times a second, and prints PASS and FAIL lines. Then it checks that the player's own joints follow.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local GameConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").GameConfig)
local client = script.Parent.Parent:WaitForChild("Client")
local SprintFeel = require(client:WaitForChild("SprintFeel") :: ModuleScript) :: any
local ReducedMotion = require(client:WaitForChild("ReducedMotion") :: ModuleScript) :: any
local GrabEffects = require(client:WaitForChild("Controllers"):WaitForChild("GrabEffects") :: ModuleScript) :: any
local Actions = require(game:GetService("ReplicatedStorage").Shared.Movement.Actions)
local BodyAnimator = require(client:WaitForChild("Controllers"):WaitForChild("BodyAnimator") :: ModuleScript) :: any
local BodyMotion = require(client:WaitForChild("BodyMotion") :: ModuleScript) :: any
local PrincipalFigure = require(client:WaitForChild("PrincipalFigure") :: ModuleScript) :: any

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

-- A slide cancelled part way, the pause in which she stands up, and standing: as others see it and as
-- she does.
local function standingUp()
	local time = GameConfig.Slide.StandUpTime
	for _, own in { false, true } do
		local state = BodyMotion.new()
		local last: any = nil
		local worst, which = 0, ""
		-- from and to are the shares of getting up, or nil when not at it.
		local speed = 0
		local function go(seconds: number, target: number, low: boolean, from: number?, to: number?): any
			local count = math.round(seconds / STEP)
			local before = speed
			speed = target
			for index = 0, count - 1 do
				local pose = BodyMotion.step(state, {
					-- A run is built up as in the story above. A slide and a cancel change the speed at once.
					velocity = AHEAD
						* (if low or from then target else before + (target - before) * (index + 1) / count),
					low = low,
					tight = false,
					slideTurn = 0,
					grounded = true,
					held = false,
					own = own,
					standUp = if from and to then from + (to - from) * index / count else nil,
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
			end
			return last
		end
		local who = if own then "on her own screen" else "as others see it"
		go(0.2, 14, false)
		go(1.5, 24, false)
		go(0.5, 26, true)
		local low = go(time * 0.3, 0, false, 0, 0.3)
		local hips = low.hips.Y
		go(time * 0.7, 0, false, 0.3, 1)
		local stood = go(0.6, 0, false)
		check(
			`standing up from a slide is smooth, {who}`,
			worst < 30 and hips < -0.9 and stood.hips.Y > -0.2,
			string.format("%.1f degrees a frame at most, %s, hips %.2f then %.2f", worst, which, hips, stood.hips.Y)
		)
	end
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

local function inputOf(speed: number, more: { [string]: any }?): any
	local input: { [string]: any } = {
		velocity = AHEAD * speed,
		low = false,
		tight = false,
		slideTurn = 0,
		grounded = true,
		held = false,
		own = false,
		quiet = false,
		chasing = false,
		busy = false,
	}
	for name, value in more or {} do
		input[name] = value
	end
	return input
end

-- The most any part is turned between two poses, in degrees.
local function apart(a: any, b: any): (number, string)
	local worst, which = 0, ""
	for name, turn in b.turns do
		local _, angle = (a.turns[name]:Inverse() * turn):ToAxisAngle()
		angle = math.deg(math.abs(angle))
		if angle > worst then
			worst, which = angle, name
		end
	end
	return worst, which
end

-- What PrincipalFigure needs to show a pose of the clips, as ChaserLook would ask for it.
local function figurePose(pose: any, quiet: number, run: number): any
	local limbs, feet = {}, {}
	local chest = pose.turns.LowerTorso * pose.turns.UpperTorso
	for _, side in { "Left", "Right" } do
		local thigh = pose.turns.LowerTorso * pose.turns[side .. "UpperLeg"]
		local shin = thigh * pose.turns[side .. "LowerLeg"]
		local arm = chest * pose.turns[side .. "UpperArm"]
		limbs[side .. "UpperLeg"], limbs[side .. "LowerLeg"] = -thigh.UpVector, -shin.UpVector
		limbs[side .. "UpperArm"] = -arm.UpVector
		limbs[side .. "LowerArm"] = -(arm * pose.turns[side .. "LowerArm"]).UpVector
		feet[side] = (shin * pose.turns[side .. "Foot"]).Rotation
	end
	return {
		run = run,
		distance = 0,
		mouth = 0,
		low = false,
		lean = chest,
		turn = chest * pose.turns.Head,
		limbs = limbs,
		quiet = quiet,
		feet = feet,
		reach = {},
		hang = {},
		tuck = {},
		ease = {},
	}
end

-- Her arms on her own model, which are far longer than an avatar's: beside her dress and never crossed.
local function arms()
	local figure = PrincipalFigure.new(workspace)
	local index, world = figure.index, figure.world
	for _, case in
		{
			{ "standing", 0, false },
			{ "in her walk", GameConfig.Chaser.WalkSpeed, false },
			{ "towards a noise", GameConfig.Chaser.NoiseSpeed, false },
			{ "in the sneak", GameConfig.Chaser.QuietSpeed, true },
		} :: { any }
	do
		local name, speed, quiet = case[1], case[2], case[3]
		local state = BodyMotion.new()
		local hand, elbow = math.huge, math.huge
		for frame = 1, 180 do
			local pose = BodyMotion.step(state, inputOf(speed, { quiet = quiet, hers = true }), STEP)
			if frame > 60 then
				PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), figurePose(pose, BodyMotion.sneaking(state), 0))
				for side, sign in { Left = -1, Right = 1 } do
					local wrist = world[index[side .. "Hand"]]
					local tip = wrist * Vector3.new(0, 0.7, 0)
					hand = math.min(hand, wrist.Position.X * sign, tip.X * sign)
					elbow = math.min(elbow, world[index[side .. "LowerArm"]].Position.X * sign)
				end
			end
		end
		check(
			`{name}, her hands stay on their own sides and her elbows clear of her dress`,
			hand > 0.7 and elbow > 1.2,
			string.format("hands %.2f and elbows %.2f studs from her middle at least", hand, elbow)
		)
	end
	-- Students keep the swing of their own jog, and she doesn't use it.
	local function fromJog(hers: boolean?): number
		local state = BodyMotion.new()
		local most = 0
		for frame = 1, 180 do
			local pose = BodyMotion.step(state, inputOf(GameConfig.Student.WalkSpeed, { hers = hers }), STEP)
			if frame > 60 then
				local jog = BodyMotion.sample("Jog", state.phase)
				for _, part in { "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm" } do
					local _, angle = (jog.turns[part]:Inverse() * pose.turns[part]):ToAxisAngle()
					most = math.max(most, math.deg(math.abs(angle)))
				end
			end
		end
		return most
	end
	local theirs, own = fromJog(nil), fromJog(true)
	check(
		"Students keep the arms of their own jog, and the Chaser has hers",
		theirs < 0.5 and own > 10,
		string.format("%.2f and %.1f degrees from the jog at most", theirs, own)
	)
	-- The rule for her dress moves only an arm that hangs, and not in a throw.
	local thrown = BodyMotion.sample("Idle", 0)
	BodyMotion.act(thrown, "Throw", 0.75)
	local function moved(free: number): number
		local asked = figurePose(thrown, 0, 0)
		asked.free = free
		PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), asked)
		return math.deg(world[index.RightUpperArm].UpVector:Angle(asked.limbs.RightUpperArm))
	end
	check(
		"her arm follows through across her body in a throw",
		moved(1) < 1 and moved(0) > 20,
		string.format("%.1f degrees off in a throw, and %.1f if it wasn't let go", moved(1), moved(0))
	)
	local raised = figurePose(BodyMotion.sample("Idle", 0), 0, 0)
	raised.limbs.RightUpperArm = Vector3.new(-0.5, 0.2, -1).Unit
	PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), raised)
	local lifted = math.deg(world[index.RightUpperArm].UpVector:Angle(raised.limbs.RightUpperArm))
	check("a raised arm is left alone", lifted < 1, string.format("%.1f degrees", lifted))

	-- On her own screen her walk keeps its arms, or her hands would be out of sight.
	local mine, other = BodyMotion.new(), BodyMotion.new()
	local differ = 0
	for _ = 1, 120 do
		local walk = { own = true, hers = true }
		local a = BodyMotion.step(mine, inputOf(GameConfig.Chaser.WalkSpeed, walk), STEP)
		local b = BodyMotion.step(other, inputOf(GameConfig.Chaser.WalkSpeed, { own = true }), STEP)
		differ = math.max(differ, (apart(a, b)))
	end
	check("her own view of her walk is as it was", differ < 0.5, string.format("%.2f degrees apart at most", differ))
	figure.model:Destroy()
end

-- Her sneak: from her walk into it and out again, and then on her own model.
local function sneak()
	local walkSpeed, quietSpeed = GameConfig.Chaser.WalkSpeed, GameConfig.Chaser.QuietSpeed
	local state = BodyMotion.new()
	local last: any, worst, which = nil, 0, ""
	local function go(seconds: number, speed: number, quiet: boolean): (any, number)
		local steps = 0
		for _ = 1, math.round(seconds / STEP) do
			local before = state.phase
			local pose = BodyMotion.step(state, inputOf(speed, { quiet = quiet, hers = true }), STEP)
			steps += ((state.phase - before) % 1) * 2
			if last then
				local angle, part = apart(last, pose)
				if angle > worst then
					worst, which = angle, `{part}, going to {speed}{if quiet then " in the sneak" else ""}`
				end
			end
			last = pose
		end
		return last, steps / seconds
	end
	go(1, walkSpeed, false)
	local walking, walkSteps = go(2, walkSpeed, false)
	local chest = walking.turns.UpperTorso.LookVector.Y
	go(0.5, quietSpeed, true)
	check(
		"Shift takes her all the way into the sneak",
		BodyMotion.sneaking(state) == 1,
		tostring(BodyMotion.sneaking(state))
	)
	local sneaking, quietSteps = go(2, quietSpeed, true)
	check(
		"the sneak is lower, bent further forward and slower than her walk",
		sneaking.turns.UpperTorso.LookVector.Y < chest - 0.2 and quietSteps < walkSteps - 0.5,
		string.format("%.1f steps a second, and %.1f in her walk", quietSteps, walkSteps)
	)
	go(0.6, 0, true)
	go(0.4, quietSpeed, true)
	go(1, walkSpeed, false)
	check("the sneak ends", BodyMotion.sneaking(state) == 0, tostring(BodyMotion.sneaking(state)))
	check(
		"into and out of the sneak is smooth",
		worst < 30,
		string.format("%.1f degrees a frame at most, %s", worst, which)
	)
	go(0.2, GameConfig.Chaser.ChaseSpeed, true)
	check("she doesn't sneak at a run", BodyMotion.sneaking(state) == 0, tostring(BodyMotion.sneaking(state)))

	-- On her model, which has longer legs, at the speed of the quiet walk.
	state = BodyMotion.new()
	local input = inputOf(quietSpeed, { quiet = true, hers = true })
	for _ = 1, 60 do
		BodyMotion.step(state, input, STEP)
	end
	local figure = PrincipalFigure.new(workspace)
	local index, world = figure.index, figure.world
	local before: { [string]: Vector3 } = {}
	local slip, readings, tipped, through, hem = 0, 0, 0, math.huge, math.huge
	for _ = 1, 120 do
		local shown = figurePose(BodyMotion.step(state, input, STEP), 1, 0)
		PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), shown)
		local flattest = math.huge
		for side, late in { Left = 0, Right = 0.5 } do
			local at = world[index[side .. "Foot"]].Position
			local phase = (state.phase + late) % 1
			if math.abs(at.Y - 0.35) < 0.05 then
				-- Its ankle is as low as when she stands. How far is the foot from flat?
				flattest = math.min(flattest, math.deg(math.abs(math.asin(shown.feet[side].LookVector.Y))))
			end
			if phase > 0.11 and phase < 0.5 then
				if before[side] then
					slip = math.max(slip, math.abs((at.Z - before[side].Z) / STEP - quietSpeed))
					readings += 1
				end
				before[side] = at
			else
				before[side] = nil :: any
			end
			-- How far each knee is inside the cloth of the chain nearest to it.
			local knee = world[index[side .. "LowerLeg"]].Position
			for column in figure.skirt do
				local top = world[index[`Skirt{column - 1}A`]]
				local out = figure.skirt[column]
				local across = math.abs(knee:Dot(Vector3.new(-out.Z, 0, out.X)))
				if across < 0.55 and knee:Dot(out) > 0 then
					local cloth = Vector2.new(top.UpVector:Dot(out), top.UpVector.Y)
					local way = knee - top.Position
					through = math.min(through, cloth.X * -way.Y + cloth.Y * way:Dot(out))
				end
			end
		end
		tipped = math.max(tipped, flattest)
		for column in figure.skirt do
			local low = world[index[`Skirt{column - 1}B`]] * Vector3.new(0, 1, 0)
			hem = math.min(hem, low.Y)
		end
	end
	check(
		"her planted foot stays where it is on the floor",
		readings > 60 and slip < quietSpeed * 0.15,
		string.format("off by %.2f studs a second at most, %d readings", slip, readings)
	)
	check(
		"one of her feet is always flat on the floor",
		tipped < 6,
		string.format("tipped %.1f degrees at most", tipped)
	)
	check("her knees stay inside her skirt", through > 0.25, string.format("%.2f studs inside at least", through))
	check("her skirt stays off the floor", hem > 0, string.format("%.2f studs above it at least", hem))

	-- The chase run covers whatever the clips do.
	local function bones(pose: any): { CFrame }
		PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), pose)
		return table.clone(world)
	end
	local plain = BodyMotion.sample("Idle", 0)
	local spotting = BodyMotion.sample("Idle", 0)
	BodyMotion.act(spotting, "Spot", 0.3)
	local a, b = bones(figurePose(plain, 0, 1)), bones(figurePose(spotting, 0, 1))
	local far = 0
	for at, bone in a do
		far = math.max(far, (bone.Position - b[at].Position).Magnitude)
	end
	check("spotting someone never shows through her run", far < 0.01, string.format("%.3f studs at most", far))
	figure.model:Destroy()
end

local NOISE = 0.1 -- degrees that rounding may put between two equal turns

-- Spotting a Student, and noticing a noise.
local function reacts()
	local upper = { UpperTorso = true, Head = true }
	for _, side in { "Left", "Right" } do
		for _, limb in { "UpperArm", "LowerArm", "Hand" } do
			upper[side .. limb] = true
		end
	end
	-- Two bodies side by side, where only the second sees someone after a second.
	local function compare(more: { [string]: any }, first: boolean?): (number, number, number, number)
		local one, two = BodyMotion.new(), BodyMotion.new()
		local arms, legs, lasts, rough = 0, 0, 0, 0
		local last: any = nil
		for index = 1, 180 do
			local sees = first or index > 60
			local a = BodyMotion.step(one, inputOf(10), STEP)
			local input = inputOf(10, more)
			input.chasing = sees
			local b = BodyMotion.step(two, input, STEP)
			local moved = 0
			for name, turn in b.turns do
				local _, angle = (a.turns[name]:Inverse() * turn):ToAxisAngle()
				angle = math.deg(math.abs(angle))
				if upper[name] then
					moved = math.max(moved, angle)
				else
					legs = math.max(legs, angle, (a.hips - b.hips).Magnitude)
				end
			end
			arms = math.max(arms, moved)
			if moved > 0.5 then
				lasts += STEP
			end
			if last then
				rough = math.max(rough, (apart(last, b)))
			end
			last = b
		end
		return arms, legs, lasts, rough
	end
	-- Two bodies that do the same differ only by rounding. The limits below are just above that.
	local sameArms, sameLegs = 0, 0
	local first, second = BodyMotion.new(), BodyMotion.new()
	for _ = 1, 180 do
		local a, b = BodyMotion.step(first, inputOf(10), STEP), BodyMotion.step(second, inputOf(10), STEP)
		for name, turn in b.turns do
			local _, angle = (a.turns[name]:Inverse() * turn):ToAxisAngle()
			angle = math.deg(math.abs(angle))
			if upper[name] then
				sameArms = math.max(sameArms, angle)
			else
				sameLegs = math.max(sameLegs, angle)
			end
		end
	end
	check(
		"two equal poses measure as equal",
		sameArms < NOISE and sameLegs < NOISE,
		string.format("%.3f and %.3f degrees of rounding", sameArms, sameLegs)
	)
	local arms, legs, lasts, rough = compare({})
	check(
		"she reacts to a Student she spots, once and shortly",
		arms > 30 and lasts > 0.4 and lasts <= 0.75 and rough < 30,
		string.format("%.0f degrees, for %.2f s, %.1f degrees a frame", arms, lasts, rough)
	)
	check("and her steps go on", legs < NOISE, string.format("%.3f degrees apart at most", legs))
	local busy, already = compare({ busy = true }), compare({}, true)
	check("not in a grab or a hold", busy < NOISE, string.format("%.2f degrees", busy))
	-- In her own view the arms are held lower, which isn't a reaction, so both are her own there.
	local mine, other = BodyMotion.new(), BodyMotion.new()
	local own = 0
	for index = 1, 120 do
		local a = BodyMotion.step(mine, inputOf(10, { own = true }), STEP)
		local b = BodyMotion.step(other, inputOf(10, { own = true, chasing = index > 30 }), STEP)
		own = math.max(own, (apart(a, b)))
	end
	check("not on her own screen", own < NOISE, string.format("%.2f degrees", own))
	check(
		"not for a chase that was on before she came into view",
		already < NOISE,
		string.format("%.2f degrees", already)
	)

	-- A grab that starts in the middle of it.
	local grabbing = BodyMotion.new()
	for index = 1, 40 do
		BodyMotion.step(grabbing, inputOf(0, { chasing = index > 30 }), STEP)
	end
	local over, clip = 0, BodyMotion.sample("Grab", GameConfig.Grab.WindUp / 0.9)
	for index = 0, math.round(GameConfig.Grab.WindUp / STEP) do
		local pose = BodyMotion.step(grabbing, inputOf(0, { chasing = true, busy = true }), STEP)
		BodyMotion.act(pose, "Grab", index * STEP, nil, BodyMotion.sneaking(grabbing))
		if index * STEP > 0.19 then
			for name in upper do
				local _, angle = (clip.turns[name]:Inverse() * pose.turns[name]):ToAxisAngle()
				over = math.max(over, math.deg(math.abs(angle)))
			end
		end
	end
	check("a grab takes over from it", over < 3, string.format("%.1f degrees from the grab as it counts", over))

	-- From her sneak, where her arms are far from where each of these begins. At every point of a step.
	local windUp = GameConfig.Grab.WindUp
	-- With letGo, Shift comes up as it begins.
	local function from(name: string, speed: number, quiet: boolean, letGo: boolean?): (number, string, number, { any })
		local jump, which, strike = 0, "", 0
		local counts = {}
		for start = 0, 9 do
			local body = BodyMotion.new()
			body.phase = start / 10
			local spots = name == "Spot"
			local before: any = nil
			for _ = 1, 60 do
				before = BodyMotion.step(body, inputOf(speed, { quiet = quiet, hers = true }), STEP)
			end
			for index = 0, 60 do
				local goes = if letGo then GameConfig.Chaser.WalkSpeed else speed
				local input = inputOf(goes, { quiet = quiet and not letGo, chasing = spots, busy = not spots })
				local pose = BodyMotion.step(body, input, STEP)
				local elapsed = index * STEP
				if not spots then
					BodyMotion.act(pose, name, elapsed, nil, BodyMotion.sneaking(body))
				end
				local angle, part = apart(before, pose)
				-- The arm shoots out in a grab from 0.12 s until it counts, as quickly from her walk.
				if name == "Grab" and elapsed > 0.12 + STEP / 2 and elapsed < windUp + STEP * 1.5 then
					strike = math.max(strike, angle)
				elseif angle > jump then
					jump, which = angle, `{part} at {math.round(elapsed * 1000)} ms`
				end
				if name == "Grab" and math.abs(elapsed - windUp) < STEP / 2 then
					table.insert(counts, pose)
				end
				before = pose
			end
		end
		return jump, which, strike, counts
	end
	for name, does in { Spot = "spotting someone", Notice = "noticing a noise", Grab = "a grab's wind-up" } do
		for _, letGo in { false, true } do
			local angle, which = from(name, GameConfig.Chaser.QuietSpeed, true, letGo)
			check(
				`from the sneak, {does} is smooth{if letGo then ", letting go of Shift" else ""}`,
				angle < 30,
				string.format("%.1f degrees a frame at most, %s", angle, which)
			)
		end
	end
	local _, _, strike, counts = from("Grab", GameConfig.Chaser.QuietSpeed, true)
	local _, _, walkStrike, walkCounts = from("Grab", GameConfig.Chaser.WalkSpeed, false)
	check(
		"a grab from the sneak strikes no quicker than from her walk",
		strike < walkStrike + NOISE,
		string.format("%.1f degrees a frame, and %.1f from her walk", strike, walkStrike)
	)
	local off = 0
	for index, pose in counts do
		for name in upper do
			local _, turned = (walkCounts[index].turns[name]:Inverse() * pose.turns[name]):ToAxisAngle()
			off = math.max(off, math.deg(math.abs(turned)))
		end
	end
	check(
		"and her arms are in the same place as it counts",
		#counts == 10 and off < NOISE,
		string.format("%.3f degrees apart, %d grabs", off, #counts)
	)

	-- Noticing a noise. Nothing in the game starts it yet.
	local state = BodyMotion.new()
	local last: any = BodyMotion.step(state, inputOf(0), STEP)
	local left, right, jump, leg, ended = 0, 0, 0, 0, false
	for index = 0, math.ceil(1.2 / STEP) do
		local pose = BodyMotion.step(state, inputOf(0), STEP)
		local steps = BodyMotion.sample("Idle", state.clock / 4)
		ended = not BodyMotion.act(pose, "Notice", index * STEP)
		local look = (pose.turns.UpperTorso * pose.turns.Head).LookVector
		local yaw = math.deg(math.atan2(-look.X, -look.Z))
		left, right = math.max(left, yaw), math.min(right, yaw)
		jump = math.max(jump, (apart(last, pose)))
		for name, turn in steps.turns do
			if not upper[name] then
				local _, angle = (turn:Inverse() * pose.turns[name]):ToAxisAngle()
				leg = math.max(leg, math.deg(math.abs(angle)))
			end
		end
		last = pose
	end
	check(
		"noticing a noise turns her head both ways, smoothly, and ends",
		left > 25 and right < -25 and jump < 25 and leg < 0.5 and ended,
		string.format("%.0f and %.0f degrees, %.1f a frame, legs %.2f", left, -right, jump, leg)
	)
end

-- What the attributes on a player and their character do to the body.
local function wiring()
	local someone, character = Instance.new("Configuration"), Instance.new("Configuration")
	local quietKeys = 0
	for bit = 0, 6 do
		if Actions.has(2 ^ bit, "Quiet") then
			quietKeys = 2 ^ bit
		end
	end
	local function shows(changes: { [string]: any }, holding: boolean, acting: boolean): (boolean, boolean)
		character:SetAttribute("ActionsHeld", 0)
		character:SetAttribute("SpottedChase", false)
		character:SetAttribute("WallRunning", false)
		someone:SetAttribute("Holding", holding)
		local body = BodyMotion.new()
		local function go(steps: number)
			for _ = 1, steps do
				local quiet, chasing, busy = BodyAnimator.read(someone, character, acting)
				BodyMotion.step(body, inputOf(7, { quiet = quiet, chasing = chasing, busy = busy }), STEP)
			end
		end
		go(30)
		for name, value in changes do
			character:SetAttribute(name, value)
		end
		go(20)
		return BodyMotion.sneaking(body) == 1, BodyMotion.spotting(body)
	end
	local sneaks, spots = shows({ ActionsHeld = quietKeys }, false, false)
	check("the quiet walk starts the sneak", quietKeys > 0 and sneaks and not spots, `{sneaks}, {spots}`)
	sneaks = shows({ ActionsHeld = quietKeys }, true, false)
	check("not with a Student in her hand", not sneaks, `{sneaks}`)
	sneaks, spots = shows({ SpottedChase = true }, false, false)
	check("a chase starts the reaction", spots and not sneaks, `{spots}, {sneaks}`)
	local _, wall = shows({ SpottedChase = true, WallRunning = true }, false, false)
	local _, hold = shows({ SpottedChase = true }, true, false)
	local _, act = shows({ SpottedChase = true }, false, true)
	check("not in a wall run, a hold or a grab", not (wall or hold or act), `{wall}, {hold}, {act}`)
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

	-- The landing's dip follows the system's setting, which this machine may have on.
	ReducedMotion.setOverride(false)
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

	local hers = SprintFeel.new()
	local function herLanding(): number
		local most = 0
		for index = 1, 90 do
			flying = index <= 60
			local move = SprintFeel.step(hers, "Chaser", camera, humanoid, root, 0, STEP)
			most = math.max(most, -move.Y)
		end
		return most
	end
	local hersDip = herLanding()
	ReducedMotion.setOverride(true)
	local calmDip = herLanding()
	ReducedMotion.setOverride(nil)
	check(
		"a landing dips the Chaser's view, and not with reduced motion",
		hersDip > 0.06 and hersDip <= 0.1 and calmDip == 0,
		string.format("%.3f and %.3f studs", hersDip, calmDip)
	)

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
standingUp()
acts()
sneak()
arms()
reacts()
wiring()
view()
own()
say(`DONE: {passed} passed, {failed} failed`)
