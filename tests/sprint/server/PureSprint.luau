-- Test only. Checks the build-up rules with made-up inputs, so it needs no character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Speed = require(Movement:WaitForChild("Speed") :: ModuleScript) :: any
local Sprint = require(Movement:WaitForChild("Sprint") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

type Check = (name: string, ok: boolean, detail: string) -> ()

local STEP = 1 / 60

-- One step with everything normal except what is given.
local function step(gain: number, changes: { [string]: boolean }?): number
	local situation: { [string]: boolean } =
		{ allowed = true, backing = false, blocked = false, sharp = false, airborne = false, running = true }
	for key, value in changes or {} do
		situation[key] = value
	end
	return Sprint.nextGain(gain, situation, STEP)
end

return function(check: Check)
	local gain, distance, steps = 0, 0, 0
	while gain < 1 and steps < 200 do
		gain = step(gain)
		steps += 1
		distance += Speed.current("Student", gain, false) * STEP
	end
	check("pure AC1 steps to top speed", steps == 90, `{steps} steps, {steps * STEP} s`)
	check("pure AC2 distance in 1.5 s", distance >= 28 and distance <= 29, string.format("%.2f studs", distance))

	gain, steps = 1, 0
	while gain > 0 and steps < 200 do
		gain = step(gain, { running = false })
		steps += 1
	end
	check("pure release from the top", steps == 18, `{steps} steps`)

	check("pure in the air", step(0.5, { airborne = true }) == 0.5, "kept")
	check("pure landing", step(0.5) > 0.5, "continues")
	check(
		"pure turn in the air",
		step(0.8, { airborne = true, sharp = true }) == 0.8 * GameConfig.Movement.SharpTurnKeep,
		"halves"
	)
	for _, reason in { "backing", "blocked" } do
		check(`pure {reason} zeroes`, step(1, { [reason] = true }) == 0, "gain 0")
	end
	check("pure not allowed zeroes", step(1, { allowed = false }) == 0, "gain 0")

	local look = Vector3.new(0, 0, -1)
	check("pure S is backing away", Sprint.isBackingAway(-look, look), "yes")
	check("pure A is not", not Sprint.isBackingAway(Vector3.new(-1, 0, 0), look), "no")

	check("pure 180 and -180 are one yaw", Sprint.roundYaw(math.pi) == Sprint.roundYaw(-math.pi), "same")
	local worst = 0
	for degrees = -360, 360, 0.1 do
		local difference = Sprint.roundYaw(math.rad(degrees)) - math.rad(degrees)
		worst = math.max(worst, math.abs(math.atan2(math.sin(difference), math.cos(difference))))
	end
	check("pure rounding a yaw", worst <= math.rad(0.251), string.format("%.3f degrees off", math.deg(worst)))

	-- A turn at a steady rate, against the 0.3 s of history, counted as the step does it.
	local function turns(degrees: number, seconds: number): number
		local history = table.create(Sprint.SLOTS, 0)
		local halvings, count = 0, math.floor(seconds / STEP + 0.5)
		for index = 1, count + Sprint.SLOTS do
			local yaw = Sprint.roundYaw(math.rad(degrees) * math.min(index / count, 1))
			if Sprint.isSharpTurn(yaw, history) then
				halvings += 1
				history = table.create(Sprint.SLOTS, yaw)
			else
				history[Sprint.slot(index * STEP, STEP)] = yaw
			end
		end
		return halvings
	end
	for _, case in { { 110, 0.25, 1 }, { 90, 0.25, 0 }, { 110, 0.5, 0 }, { 180, STEP, 1 }, { -110, 0.25, 1 } } do
		local halvings = turns(case[1], case[2])
		check(`pure {case[1]} degrees in {string.format("%.2f", case[2])} s`, halvings == case[3], `{halvings}`)
	end
end
