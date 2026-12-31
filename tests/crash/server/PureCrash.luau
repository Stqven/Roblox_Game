-- Test only. Checks the rules of a crash with made-up inputs, so it needs no character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Crash = require(Movement:WaitForChild("Crash") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

type Check = (name: string, ok: boolean, detail: string) -> ()

-- Running north, towards -Z, at a wall turned this many degrees from head-on.
local function headOn(speed: number, degrees: number): boolean
	local angle = math.rad(degrees)
	return Crash.isHeadOn(Vector3.new(0, 0, -speed), Vector3.new(math.sin(angle), 0, math.cos(angle)))
end

return function(check: Check)
	check("pure a wall at 22 and at 24", headOn(22, 0) and headOn(24, 0), "crash")
	check("pure a wall at 21.9", not headOn(21.9, 0), "no crash")
	check("pure 30 degrees is a crash", headOn(24, 30) and headOn(24, -30), "both sides")
	check("pure 31 and 45 degrees are not", not headOn(24, 31) and not headOn(24, 45), "no crash")
	check("pure running away from a wall", not headOn(24, 180), "no crash")
	local before, normal = Vector3.new(0, 0, -24), Vector3.zAxis
	check(
		"pure only a wall that stopped the body",
		Crash.wasStopped(before, Vector3.zero, normal) and not Crash.wasStopped(before, before, normal),
		"by the speed left"
	)

	-- Whoever is faster than walking is running, unless told otherwise. By the newest step, the bodies
	-- have stopped each other and nobody runs.
	local function met(a: Vector3, b: Vector3, apart: Vector3?, running: boolean?): any
		local function body(position: Vector3, velocity: Vector3): any
			local ran = if running == nil then velocity.Magnitude > GameConfig.Student.WalkSpeed else running
			local stopped = { velocity = Vector3.zero, running = false, aloft = false }
			return {
				position = position,
				radius = 1.2,
				recent = { stopped, { velocity = velocity, running = ran, aloft = false } },
			}
		end
		local one, other = body(Vector3.zero, a), body(apart or Vector3.new(0, 0, -2.4), b)
		local there, back = Crash.haveMet(one, other), Crash.haveMet(other, one)
		if there ~= back then
			error("the order of the two matters")
		end
		return there
	end
	local north, south = Vector3.new(0, 0, -1), Vector3.new(0, 0, 1)
	check("pure two sprinting head-on", met(north * 24, south * 24), "crash")
	check("pure a sprint into someone standing", met(north * 24, Vector3.zero), "crash")
	check("pure a walk into someone standing", not met(north * 14, Vector3.zero), "no crash")
	check("pure two walking head-on", not met(north * 14, south * 14), "no crash, though they differ by 28")
	check("pure a sprint into someone walking towards it", met(north * 24, south * 14), "crash")
	check("pure a slide into someone standing", met(north * 28, Vector3.zero), "crash")
	check("pure as fast, but nobody runs or slides", not met(north * 24, south * 24, nil, false), "no crash")
	check("pure a sprint into someone walking away", not met(north * 24, north * 14), "no crash")
	check("pure two sprinting side by side", not met(north * 24, north * 24), "no crash")
	check("pure hit from the side", met(north * 24, Vector3.new(14, 0, 0)), "crash")
	check("pure moving apart", not met(south * 24, north * 24), "no crash")
	check("pure out of touch", not met(north * 24, south * 24, Vector3.new(0, 0, -3)), "no crash")
	check("pure a floor above", not met(north * 24, south * 24, Vector3.new(0, 10, -1)), "no crash")

	check("pure the pair, either way round", Crash.pairKey(5, 12) == Crash.pairKey(12, 5), Crash.pairKey(12, 5))
	check(
		"pure the pair waits 3 s",
		Crash.pairReady(nil, 0) and not Crash.pairReady(10, 12.9) and Crash.pairReady(10, 13),
		"at 0, 2.9 and 3 s"
	)
	check(
		"pure who can fall",
		Crash.canFall("Student", "Alive", false) == true
			and not Crash.canFall("Chaser", "Alive", false)
			and not Crash.canFall("None", "Alive", false)
			and not Crash.canFall("Student", "Grabbed", false)
			and not Crash.canFall("Student", "Lobby", false)
			and not Crash.canFall("Student", "Alive", true),
		"a Student who is Alive and free to move"
	)
	check(
		"pure the first 2 s are safe",
		Crash.isProtected(-1, 50) and Crash.isProtected(10, 11.9) and not Crash.isProtected(10, 12),
		"at 1.9 and 2 s"
	)

	local steps = 0
	while not Crash.isOver(GameConfig.Fall.KnockdownTime, steps / 60) and steps < 200 do
		steps += 1
	end
	check("pure a knockdown is 90 steps", steps == 90, `{steps} steps`)

	local view, time = GameConfig.View, GameConfig.Fall.KnockdownTime
	local function eye(since: number): number
		return Crash.eyeHeight(since, time - since, view.StandEyeHeight, view.StandEyeHeight)
	end
	check(
		"pure the view is down in 0.2 s and level at the end",
		math.abs(eye(0) - view.StandEyeHeight) < 1e-3
			and math.abs(eye(0.2) - 1.5) < 1e-3
			and math.abs(eye(1.29) - 1.5) < 1e-3
			and math.abs(eye(time) - view.StandEyeHeight) < 1e-3,
		string.format("%.2f, %.2f, %.2f, %.2f", eye(0), eye(0.2), eye(1.29), eye(time))
	)
end
