-- Test only. Checks the sight rules with made-up positions, and the rays on the real map.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig") :: ModuleScript) :: any
local Vision = require(Shared:WaitForChild("Vision") :: ModuleScript) :: any
local Server = ServerScriptService:WaitForChild("Server")
local VisionRules = require(Server:WaitForChild("VisionRules") :: ModuleScript) :: any
local VisionService = require(Server:WaitForChild("Services"):WaitForChild("VisionService") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

local EAST = Vector3.new(1, 0, 0)

local function at(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

-- A point this many degrees off east of origin.
local function off(origin: Vector3, degrees: number, distance: number): Vector3
	local angle = math.rad(degrees)
	return origin + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
end

return function(check: Check)
	local config = GameConfig.Vision
	for state, wanted in
		{
			Tunnel = { config.TunnelAngle, config.TunnelRange },
			Noise = { config.NoiseAngle, config.NoiseRange },
			Full = { config.FullAngle, config.FullRange },
		}
	do
		local shape = Vision.shape(state)
		check(
			`pure shape of {state}`,
			Vision.isState(state) and shape.angle == wanted[1] and shape.range == wanted[2],
			`{shape.angle} degrees, {shape.range} studs`
		)
	end
	check(
		"pure not states",
		not Vision.isState("tunnel") and not Vision.isState(nil) and not Vision.isState(1),
		"refused"
	)

	local origin = at(0, 3, 0)
	local function inView(state: string, target: Vector3, look: Vector3?): boolean
		return VisionRules.inView(origin, look or EAST, target, Vision.shape(state))
	end
	for _, case in { { "Tunnel", 24, 26 }, { "Noise", 36, 39 }, { "Full", 48, 52 } } do
		local state, inside, outside = case[1] :: string, case[2] :: number, case[3] :: number
		check(
			`pure AC1 {state} {inside} degrees`,
			inView(state, off(origin, inside, 20)) and inView(state, off(origin, -inside, 20)),
			"seen, both sides"
		)
		check(
			`pure AC1 {state} {outside} degrees`,
			not inView(state, off(origin, outside, 20)) and not inView(state, off(origin, -outside, 20)),
			"not seen, both sides"
		)
	end
	for _, case in { { "Tunnel", 59, 61 }, { "Noise", 59, 61 }, { "Full", 89, 91 } } do
		local state, near, far = case[1] :: string, case[2] :: number, case[3] :: number
		check(
			`pure AC2 {state} range`,
			inView(state, off(origin, 0, near)) and not inView(state, off(origin, 0, far)),
			`{near} studs seen, {far} not`
		)
	end
	check("pure behind", not inView("Full", off(origin, 180, 5)), "not seen")
	check("pure same spot", not inView("Full", origin), "no direction, so not seen")
	check("pure straight above", not inView("Full", origin + at(0, 5, 0)), "no flat direction")
	check("pure no facing", not inView("Full", off(origin, 0, 5), Vector3.zero), "not seen")
	check(
		"pure not numbers",
		not inView("Full", at(0 / 0, 3, 0)) and not inView("Full", off(origin, 0, 5), at(0 / 0, 0, 0)),
		"not seen"
	)
	check("pure height is not an angle", inView("Tunnel", off(origin, 0, 10) + at(0, 9, 0)), "seen")

	local target = { root = off(origin, 0, 10), head = at(10, 5, 0), chest = at(10, 4, 0) }
	local function canSee(clear: { Vector3 }, where: Vector3?): (boolean, number)
		local asked = 0
		local seen = VisionRules.canSee(
			origin,
			EAST,
			at(0, 4.5, 0),
			{
				root = where or target.root,
				head = target.head,
				chest = target.chest,
			},
			Vision.shape("Tunnel"),
			function(_from: Vector3, to: Vector3): boolean
				asked += 1
				return table.find(clear, to) ~= nil
			end
		)
		return seen, asked
	end
	check("pure head only", (canSee({ target.head })), "seen")
	check("pure chest only", (canSee({ target.chest })), "seen")
	check("pure neither", not (canSee({})), "not seen")
	local seen, asked = canSee({ target.head }, off(origin, 90, 10))
	check("pure no ray out of view", not seen and asked == 0, `{asked} rays`)

	-- On the school map.
	local function clear(from: Vector3, to: Vector3): boolean
		return VisionService.isClear(from, to)
	end
	check("pure AC2 through a wall", not clear(at(-18, 4.5, 38), at(-18, 4.5, 24)), "BlockSouth")
	check("pure through a window", clear(at(-32, 4.5, 42), at(-32, 4.5, 58)), "Window_SouthHallSouth_3")
	check("pure along the south hall", clear(at(-65, 4.5, 40), at(26, 4.5, 40)), "91 studs")
end
