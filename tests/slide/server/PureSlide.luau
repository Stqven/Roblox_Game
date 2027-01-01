-- Test only. Checks the slide's rules with made-up inputs, so it needs no character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Slide = require(Movement:WaitForChild("Slide") :: ModuleScript) :: any
local Speed = require(Movement:WaitForChild("Speed") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local GrabRules = require(ServerScriptService:WaitForChild("Server"):WaitForChild("GrabRules") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

local STEP = 1 / 60

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-4
end

return function(check: Check)
	local first, middle, last = Slide.speedAt(0), Slide.speedAt(0.5), Slide.speedAt(2)
	check("pure speed eases 28 to 24", first == 28 and middle == 26 and last == 24, `{first}, {middle}, {last}`)

	local distance, steps = 0, 0
	while not Slide.isOver(0, steps * STEP) and steps < 200 do
		distance += Slide.speedAt(steps * STEP) * STEP
		steps += 1
	end
	check("pure a slide is 60 steps", steps == 60, `{steps} steps`)
	check("pure it covers about 26 studs", distance >= 25 and distance <= 27, string.format("%.2f studs", distance))

	steps = 0
	while not Slide.isStoodUp(0, steps * STEP) and steps < 200 do
		steps += 1
	end
	check("pure the pause after a cancel is 24 steps", steps == 24, `{steps} steps`)
	local none, half, full = Slide.standShare(0, 0), Slide.standShare(0, 0.2), Slide.standShare(0, 1)
	check("pure its share goes from 0 to 1", none == 0 and near(half, 0.5) and full == 1, `{none}, {half}, {full}`)

	local turned = math.deg(Slide.turn(0, math.rad(90), 1))
	check("pure steering turns at most 45 a second", near(turned, 45), `{turned} degrees`)
	turned = math.deg(Slide.turn(math.rad(350), math.rad(10), 1))
	check("pure steering goes the short way round", near(turned, 370), `{turned} degrees`)

	local function can(changes: { [string]: any }): boolean
		local situation: { [string]: any } = {
			role = "Student",
			status = "Alive",
			held = false,
			holding = false,
			rooted = false,
			anchored = false,
			sliding = false,
			airborne = false,
			speed = 22,
			endedAt = -1,
			now = 10,
		}
		for key, value in changes do
			situation[key] = value
		end
		return Slide.canStart(situation)
	end
	check("pure may start at 22", can({}) and can({ role = "Chaser" }), "Student and Chaser")
	local refused: { [string]: { [string]: any } } = {
		["slow"] = { speed = 21.9 },
		["in the air"] = { airborne = true },
		["held"] = { held = true },
		["holding"] = { holding = true },
		["rooted"] = { rooted = true },
		["anchored"] = { anchored = true },
		["sliding"] = { sliding = true },
		["no role"] = { role = "None" },
		["spectating"] = { status = "Spectating" },
		["0.4 s after the last"] = { endedAt = 9.6 },
	}
	for name, changes in refused do
		check(`pure refused when {name}`, not can(changes), "refused")
	end
	-- The slope over the stairs rises 1 stud every 1.4 towards +Z.
	local flat, slope = Vector3.yAxis, Vector3.new(0, 1.4, -1).Unit
	local level = 24 * slope.Y
	local function entry(z: number, y: number, normal: Vector3, meant: number): number
		return Slide.entrySpeed(Vector3.new(0, y, z), normal, meant)
	end
	check(
		"pure a sprint up or down the stairs counts in full",
		near(entry(level, 0, slope, 24), 24) and near(entry(-level, 0, slope, 24), 24),
		string.format("%.2f over the ground, %.2f along the slope", level, entry(level, 0, slope, 24))
	)
	check(
		"pure across a slope is level",
		near(Slide.entrySpeed(Vector3.new(20, 0, 0), slope, 24), 20),
		`{Slide.entrySpeed(Vector3.new(20, 0, 0), slope, 24)}`
	)
	local same = true
	for speed = 0, 40, 0.7 do
		local velocity = Vector3.new(speed * 0.6, -speed, speed * 0.8)
		same = same and Slide.entrySpeed(velocity, flat, 24) == Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	end
	check("pure on a flat floor it is exactly the level speed", same, "whatever the walking speed or the fall")
	check(
		"pure rising and falling add nothing",
		entry(15, 50, flat, 24) == 15
			and entry(15, -50, flat, 24) == 15
			and entry(15, -50, slope, 24) == entry(15, 0, slope, 24),
		"level and on the slope"
	)
	check(
		"pure a slope adds nothing above the walking speed",
		near(entry(20, 0, slope, 21), 21) and near(entry(23, 0, slope, 21), 23) and near(entry(14, 0, slope, 14), 14),
		"so stepping onto one starts no slide too early"
	)
	check("pure may start 0.5 s after the last", can({ endedAt = 9.5 }), "allowed")

	local student = Speed.current("Student", Speed.gainFor("Student", GameConfig.Slide.EndSpeed), false)
	local chaser = Speed.current("Chaser", Speed.gainFor("Chaser", GameConfig.Slide.EndSpeed), false)
	check("pure the gain for 24", near(student, 24) and near(chaser, 24), `{student} and {chaser}`)

	local lines: { { from: Vector3, to: Vector3 } } = {}
	local function clear(from: Vector3, to: Vector3): boolean
		table.insert(lines, { from = from, to = to })
		return true
	end
	local low = Vector3.new(0, 2, -5)
	local candidates = { { id = 1, position = Vector3.new(0, 3, -5), sight = low } }
	GrabRules.choose(Vector3.new(0, 3, 0), -Vector3.zAxis, candidates, clear, Vector3.new(0, 2, 0))
	GrabRules.choose(Vector3.new(0, 3, 0), -Vector3.zAxis, { { id = 1, position = Vector3.new(0, 3, -5) } }, clear)
	check(
		"pure grab line goes to a low body's own point",
		lines[1].from.Y == 2 and lines[1].to == low and lines[2].from.Y == 4.5 and lines[2].to.Y == 4.5,
		`{lines[1].from.Y} to {lines[1].to.Y}, else {lines[2].from.Y} to {lines[2].to.Y}`
	)
end
