-- Test only. Checks the action and speed rules with made-up inputs, so it needs no key or
-- character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Movement = Shared:WaitForChild("Movement")
local Actions = require(Movement:WaitForChild("Actions") :: ModuleScript) :: any
local Speed = require(Movement:WaitForChild("Speed") :: ModuleScript) :: any
local GameConfig = require(Shared:WaitForChild("GameConfig") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

local function situation(role: string, status: string, holding: boolean?, running: boolean?, now: number?)
	return { role = role, status = status, holding = holding == true, running = running == true, now = now or 0 }
end

-- The names in a set, for messages.
local function names(set: number): string
	local found = {}
	for _, name in { "Sprint", "Slide", "Quiet", "Interact", "Grab", "Throw", "LetGo" } do
		if Actions.has(set, name) then
			table.insert(found, name)
		end
	end
	return "{" .. table.concat(found, " ") .. "}"
end

-- Runs a list of { inputs, situation } steps and counts how often each action was pressed.
local function play(steps: { { any } }): ({ [string]: number }, any)
	local state = Actions.initial()
	local presses: { [string]: number } = { Sprint = 0, Slide = 0, Quiet = 0, Interact = 0, Grab = 0, Throw = 0 }
	presses.LetGo = 0
	for _, step in steps do
		state = Actions.decode(state, step[1], step[2])
		for name in presses do
			if Actions.has(state.pressed, name) then
				presses[name] += 1
			end
		end
	end
	return presses, state
end

local function speeds(check: Check)
	local look = Vector3.new(0, 0, -1)
	local directions: { [string]: Vector3 } = {
		W = Vector3.new(0, 0, -1),
		S = Vector3.new(0, 0, 1),
		A = Vector3.new(-1, 0, 0),
		D = Vector3.new(1, 0, 0),
		WA = Vector3.new(-1, 0, -1).Unit,
		WD = Vector3.new(1, 0, -1).Unit,
		none = Vector3.zero,
	}
	local forward = { W = true, WA = true, WD = true }
	for name, move in directions do
		for _, role in { "Student", "Chaser" } do
			for _, chasing in { true, false } do
				local wanted = forward[name] == true and (role == "Student" or chasing)
				local got = Speed.isRunning(role, chasing, true, move, look)
				check(`pure AC1 {role} sprint with {name}, chasing {chasing}`, got == wanted, `running {got}`)
			end
		end
		check(`pure AC1 {name} without sprint`, not Speed.isRunning("Student", true, false, move, look), "walks")
	end
	local student, chaser = GameConfig.Student, GameConfig.Chaser
	for _, gain in { 0, 0.5, 1 } do
		local wantedStudent = student.WalkSpeed + gain * (student.SprintSpeed - student.WalkSpeed)
		local wantedChaser = chaser.WalkSpeed + gain * (chaser.ChaseSpeed - chaser.WalkSpeed)
		check(
			`pure speeds at gain {gain}`,
			Speed.current("Student", gain, false) == wantedStudent
				and Speed.current("Student", gain, true) == wantedStudent
				and Speed.current("Chaser", gain, false) == wantedChaser,
			"student and chaser"
		)
	end
	check(
		"pure quiet walk",
		Speed.current("Chaser", 0, true) == chaser.QuietSpeed and Speed.current("Chaser", 0.5, true) > chaser.WalkSpeed,
		"only with no gain"
	)
end

local function clicks(check: Check)
	local left, right = { Grab = true }, { Throw = true }
	local free = function(now: number)
		return situation("Chaser", "Alive", false, false, now)
	end
	local holding = function(now: number)
		return situation("Chaser", "Alive", true, false, now)
	end
	local function counted(name: string, grabs: number, throws: number, steps: { { any } })
		local presses = play(steps)
		check(
			`pure AC3 {name}`,
			presses.Grab == grabs and presses.Throw == throws,
			`{presses.Grab} grabs, {presses.Throw} throws`
		)
	end

	for _, seconds in { 0.1, 0.5, 2 } do
		counted(`left click held {seconds} s into holding`, 1, 0, {
			{ left, free(0) },
			{ left, holding(0.05) },
			{ left, holding(0.05 + seconds) },
			{ {}, holding(0.1 + seconds) },
		})
	end
	counted("left click while holding", 0, 0, { { {}, holding(0) }, { left, holding(1) }, { {}, holding(1.1) } })
	counted("left click held out of a hold", 0, 0, { { {}, holding(0) }, { left, holding(1) }, { left, free(1.1) } })
	counted("right click throws once", 0, 1, { { {}, holding(0) }, { right, holding(1) }, { right, holding(1.1) } })
	counted("right click too soon", 0, 0, { { {}, holding(0) }, { right, holding(0.1) }, { right, holding(1) } })
	counted("right click held since before the grab", 0, 0, {
		{ right, free(0) },
		{ right, holding(0.05) },
		{ right, holding(1) },
	})
	counted("right click without a Student", 0, 0, { { {}, free(0) }, { right, free(1) }, { {}, free(1.1) } })

	local g = { LetGo = true }
	check("pure G lets go once", play({ { {}, holding(0) }, { g, holding(1) }, { g, holding(1.1) } }).LetGo == 1, "1")
	check("pure G too soon", play({ { {}, holding(0) }, { g, holding(0.1) }, { g, holding(1) } }).LetGo == 0, "0")
	check("pure G without a Student", play({ { {}, free(0) }, { g, free(1) } }).LetGo == 0, "0")
end

local function shift(check: Check)
	local key = { Slide = true }
	local walking = situation("Chaser", "Alive")
	local running = situation("Chaser", "Alive", false, true)

	local presses, state = play({ { key, running }, { key, walking } })
	check(
		"pure Chaser Shift while running stays a slide",
		presses.Slide == 1 and presses.Quiet == 0 and names(state.held) == "{Slide}",
		names(state.held)
	)
	presses, state = play({ { key, walking } })
	check("pure Chaser Shift while walking is quiet", names(state.held) == "{Quiet}", names(state.held))
	check(
		"pure quiet walk goes on when sprint is pressed",
		Actions.staysQuiet(state, { Slide = true, Sprint = true }) and not Actions.staysQuiet(state, { Sprint = true }),
		names(state.held)
	)
	presses, state = play({ { key, situation("Student", "Alive") } })
	check("pure Student Shift slides", names(state.held) == "{Slide}", names(state.held))
	presses, state = play({ { key, walking }, { {}, walking } })
	check("pure AC2 one press and one release", presses.Quiet == 1 and state.held == 0, names(state.held))

	-- Letting go, which cancels a slide.
	local student = situation("Student", "Alive")
	local up, typing = {}, { Slide = true, Blocked = true }
	local _, down = play({ { key, student } })
	check("pure KAN-31 Shift coming up is a release", Actions.released(down, up), names(down.held))
	check("pure KAN-31 Shift held is no release", not Actions.released(down, key), "held")
	check("pure KAN-31 a block alone is no release", not Actions.released(down, typing), "blocked")
	check("pure KAN-31 coming up while blocked is no release", not Actions.released(down, { Blocked = true }), "up")
	local _, blocked = play({ { key, student }, { typing, student } })
	check("pure KAN-31 let go after a block is a release", Actions.released(blocked, up), blocked.shiftOwner)
	local _, gone = play({ { key, student }, { typing, student }, { { Blocked = true }, student } })
	check("pure KAN-31 no release once a block ends over it", not Actions.released(gone, up), "came up blocked")
end

local function off(check: Check)
	local everything = { Sprint = true, Slide = true, Interact = true, Grab = true, Throw = true, LetGo = true }
	for _, role in { "None", "Student", "Chaser" } do
		for _, status in { "Lobby", "Alive", "Grabbed", "Spectating" } do
			if role ~= "None" and status == "Alive" then
				continue
			end
			local presses, state = play({ { everything, situation(role, status, true, true, 1) } })
			local total = 0
			for _, count in presses do
				total += count
			end
			check(`pure AC4 off for {role} {status}`, total == 0 and state.held == 0, names(state.held))
		end
	end

	-- A key held from the lobby into the round is not a press.
	local presses = play({
		{ everything, situation("Student", "Lobby") },
		{ everything, situation("Student", "Alive") },
	})
	check("pure AC4 held into the round", presses.Interact == 0 and presses.Slide == 0, `{presses.Interact} presses`)

	-- Typing stops everything, and a key held through it is not a press afterwards.
	local typing = table.clone(everything)
	typing.Blocked = true
	local typed, during = play({ { typing, situation("Chaser", "Alive") } })
	local typedTotal = 0
	for _, count in typed do
		typedTotal += count
	end
	check("pure AC4 off while typing", typedTotal == 0 and during.held == 0, names(during.held))
	local after = play({
		{ typing, situation("Chaser", "Alive") },
		{ everything, situation("Chaser", "Alive") },
	})
	check("pure AC4 held through typing", after.Grab == 0 and after.Slide == 0 and after.Quiet == 0, "no presses")
end

return function(check: Check)
	speeds(check)
	clicks(check)
	shift(check)
	off(check)
end
