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
			local wanted = forward[name] == true and (role == "Student" or GameConfig.Debug.FreeChaserSprint)
			local got = Speed.isRunning(role, true, move, look)
			check(`pure AC1 {role} sprint with {name}`, got == wanted, `running {got}`)
		end
		check(`pure AC1 {name} without sprint`, not Speed.isRunning("Student", false, move, look), "walks")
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
	local click = { Grab = true, Throw = true }
	local free = function(now: number)
		return situation("Chaser", "Alive", false, false, now)
	end
	local holding = function(now: number)
		return situation("Chaser", "Alive", true, false, now)
	end

	for _, seconds in { 0.1, 0.5, 2 } do
		local presses = play({
			{ click, free(0) },
			{ click, holding(0.05) },
			{ click, holding(0.05 + seconds) },
			{ {}, holding(0.1 + seconds) },
		})
		check(
			`pure AC3 one click held {seconds} s into holding`,
			presses.Grab == 1 and presses.Throw == 0,
			`{presses.Grab} grabs, {presses.Throw} throws`
		)
	end
	local presses = play({ { {}, holding(0) }, { click, holding(1) }, { click, holding(1.1) } })
	check("pure AC3 next click throws", presses.Throw == 1 and presses.Grab == 0, `{presses.Throw} throws`)
	presses = play({ { {}, holding(0) }, { click, holding(0.1) }, { click, holding(1) } })
	check("pure AC3 too soon after holding", presses.Throw == 0 and presses.Grab == 0, `{presses.Throw} throws`)
	presses = play({ { {}, holding(0) }, { click, holding(1) }, { click, free(1.1) } })
	check("pure AC3 throw never becomes a grab", presses.Grab == 0, `{presses.Grab} grabs`)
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
	presses, state = play({ { key, walking }, { key, running }, { key, walking } })
	check("pure starting to run ends quiet walk", state.held == 0 and presses.Slide == 0, names(state.held))
	presses, state = play({ { key, situation("Student", "Alive") } })
	check("pure Student Shift slides", names(state.held) == "{Slide}", names(state.held))
	presses, state = play({ { key, walking }, { {}, walking } })
	check("pure AC2 one press and one release", presses.Quiet == 1 and state.held == 0, names(state.held))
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
			local open = Actions.openContexts(role, status, true, false, false, false)
			check(
				`pure AC4 off for {role} {status}`,
				total == 0 and state.held == 0 and not (open.StudentContext or open.ChaserContext or open.HoldContext),
				names(state.held)
			)
		end
	end

	-- A key held from the lobby into the round is not a press.
	local presses = play({
		{ everything, situation("Student", "Lobby") },
		{ everything, situation("Student", "Alive") },
	})
	check("pure AC4 held into the round", presses.Interact == 0 and presses.Slide == 0, `{presses.Interact} presses`)

	local typing = Actions.openContexts("Chaser", "Alive", true, true, false, true)
	check(
		"pure AC4 off while typing",
		not (typing.StudentContext or typing.ChaserContext or typing.HoldContext),
		"contexts off"
	)
	local waits = Actions.openContexts("Chaser", "Alive", true, false, true, false)
	local stays = Actions.openContexts("Chaser", "Alive", true, false, true, true)
	check("pure AC3 holding context waits for the button", not waits.HoldContext and stays.HoldContext, "gate")
end

return function(check: Check)
	speeds(check)
	clicks(check)
	shift(check)
	off(check)
end
