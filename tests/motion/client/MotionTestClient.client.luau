-- Test only, built by motion.project.json and never published. Plays a made-up chase through BodyMotion,
-- 60 times a second, and prints PASS and FAIL lines. Then it checks that the player's own joints follow.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local client = script.Parent.Parent:WaitForChild("Client")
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
own()
say(`DONE: {passed} passed, {failed} failed`)
