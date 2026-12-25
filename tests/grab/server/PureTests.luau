-- Test only. Checks the swing and grab rules, with made-up positions on the real map.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Swing = require(Shared:WaitForChild("Movement"):WaitForChild("Swing") :: ModuleScript) :: any
local GameConfig = require(Shared:WaitForChild("GameConfig") :: ModuleScript) :: any
local Server = ServerScriptService:WaitForChild("Server")
local GrabRules = require(Server:WaitForChild("GrabRules") :: ModuleScript) :: any
local GrabService = require(Server:WaitForChild("Services"):WaitForChild("GrabService") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

local ROOT_HEIGHT = 3.2
-- East, along the hall.
local AHEAD = Vector3.new(1, 0, 0)

local function at(x: number, z: number): Vector3
	return Vector3.new(x, ROOT_HEIGHT, z)
end

-- A point this many degrees off straight ahead of origin.
local function off(origin: Vector3, degrees: number, distance: number): Vector3
	local angle = math.rad(degrees)
	return origin + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
end

local function swings(check: Check)
	local function situation(role: string, status: string, holding: boolean, playing: boolean)
		return { role = role, status = status, holding = holding, playing = playing }
	end
	local ready = situation("Chaser", "Alive", false, true)
	check("pure AC1 starts when ready", Swing.canStart(5, 5, ready), "at the ready time")
	check("pure AC1 not a moment before", not Swing.canStart(4.9999, 5, ready), "no tolerance")
	for name, refused in
		{
			Student = situation("Student", "Alive", false, true),
			Lobby = situation("Chaser", "Lobby", false, true),
			holding = situation("Chaser", "Alive", true, true),
			["not Playing"] = situation("Chaser", "Alive", false, false),
		}
	do
		check(`pure no swing while {name}`, not Swing.canStart(10, 0, refused), "refused")
	end
	local grab = GameConfig.Grab
	check(
		"pure phases",
		Swing.phase(-1, 10) == "Idle"
			and Swing.phase(10, 9) == "Idle"
			and Swing.phase(10, 10) == "WindUp"
			and Swing.phase(10, 10 + grab.WindUp - 0.01) == "WindUp"
			and Swing.phase(10, 10 + grab.WindUp + 0.01) == "Active"
			and Swing.phase(10, 10 + grab.WindUp + grab.ActiveTime + 0.01) == "Done",
		"Idle, WindUp, Active, Done"
	)
end

local function rules(check: Check)
	-- In the south hall, away from every wall.
	local origin = at(-30, 39)
	local function choose(candidates: { any }, look: Vector3?): number?
		local found = GrabRules.choose(origin, look or AHEAD, candidates, GrabService.isClear)
		return found and found.id
	end
	local function one(position: Vector3): boolean
		return choose({ { id = 1, position = position } }) == 1
	end
	check("pure AC2 7.9 studs", one(off(origin, 0, 7.9)), "caught")
	check("pure AC2 8.1 studs", not one(off(origin, 0, 8.1)), "out of reach")
	check("pure AC2 34 degrees", one(off(origin, 34, 5)) and one(off(origin, -34, 5)), "caught, both sides")
	check("pure AC2 36 degrees", not one(off(origin, 36, 5)) and not one(off(origin, -36, 5)), "missed")
	check("pure AC2 behind", not one(off(origin, 180, 3)), "missed")
	check("pure AC2 same spot", not one(origin), "no direction, so missed")
	check(
		"pure two in reach",
		choose({ { id = 1, position = off(origin, 0, 6) }, { id = 2, position = off(origin, 10, 4) } }) == 2,
		"the closest"
	)
	check("pure a tie", choose({
		{ id = 7, position = origin + Vector3.new(5, 0, 1) },
		{ id = 3, position = origin + Vector3.new(5, 0, -1) },
	}) == 3, "the lower id")

	local function across(from: Vector3, to: Vector3): boolean
		local candidates = { { id = 1, position = to } }
		return GrabRules.choose(from, (to - from).Unit, candidates, GrabService.isClear) ~= nil
	end
	check("pure AC2 through a window", not across(at(-32, 45.5), at(-32, 52.5)), "Window_SouthHallSouth_3")
	check("pure AC2 through a wall", not across(at(-18, 35), at(-18, 28)), "BlockSouth")
	check("pure over a table", across(at(-39, 54.5), at(-39, 60.5)), "Table_C1 does not block")
end

return function(check: Check)
	swings(check)
	rules(check)
end
