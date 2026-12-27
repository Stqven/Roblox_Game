-- Test only. Checks the stamina rules with made-up inputs, so it needs no character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Stamina = require(Movement:WaitForChild("Stamina") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

type Check = (name: string, ok: boolean, detail: string) -> ()

local STEP = 1 / 60

return function(check: Check)
	local settings = GameConfig.Stamina
	local full = { value = settings.Max, tired = false, recoverTime = 0 }

	-- Spends every step until tired. Returns the state and the number of steps.
	local function empty(role: string): (any, number)
		local state, steps = full, 0
		while not state.tired and steps < 2000 do
			steps += 1
			state = Stamina.next(state, role, true, steps * STEP, STEP)
		end
		return state, steps
	end

	local state, steps = empty("Student")
	check(
		"pure AC1 a full Student bar",
		steps * STEP >= 4.8 and steps * STEP <= 5.2 and state.value == 0,
		`{steps} steps, {steps * STEP} s, left {state.value}`
	)
	local _, chaserSteps = empty("Chaser")
	local wanted = math.ceil(settings.Max / settings.ChaserDrain / STEP)
	check("pure a full Chaser bar", chaserSteps == wanted, `{chaserSteps} steps, wanted {wanted}`)

	-- Then rests until full.
	local waited, restarted, restartValue = nil, nil, -1
	local k = steps
	while state.value < settings.Max and k < steps + 2000 do
		k += 1
		local before = state
		state = Stamina.next(state, "Student", false, k * STEP, STEP)
		if not waited and state.value > before.value then
			waited = k - steps
		end
		if before.tired and not state.tired then
			restarted, restartValue = k - steps, state.value
		end
	end
	local delay = math.floor(settings.RecoverDelay / STEP + 0.5)
	check("pure recovery waits", waited == delay, `starts {waited} steps after the last spending one, wanted {delay}`)
	local back = delay - 1 + math.ceil(settings.RestartMinimum / settings.RecoverRate / STEP - 1e-6)
	check(
		"pure AC2 restart at the minimum",
		restarted == back and restartValue == settings.RestartMinimum,
		`after {restarted} steps at {restartValue}, wanted {back}`
	)
	check("pure recovery stops at the top", state.value == settings.Max, `{state.value}`)

	local low = { value = 15, tired = false, recoverTime = 0 }
	local after, ok = Stamina.spend(low, 15.5, 10)
	check("pure a move that costs too much is refused", not ok and after.value == 15, `left {after.value}`)
	after, ok = Stamina.spend(low, 10, 10)
	check(
		"pure a move takes its cost and restarts the delay",
		ok == true and after.value == 5 and after.tired == false and after.recoverTime == 10 + settings.RecoverDelay,
		`left {after.value}, recovery at {after.recoverTime}`
	)
	after, ok = Stamina.spend(low, 15, 10)
	check(
		"pure a move may empty the bar",
		ok == true and after.value == 0 and after.tired == true,
		`left {after.value}`
	)
end
