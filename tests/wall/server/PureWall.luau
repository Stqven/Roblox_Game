-- Test only. Checks the wall run's rules with made-up inputs, so it needs no character.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local WallRun = require(Movement:WaitForChild("WallRun") :: ModuleScript) :: any
local Speed = require(Movement:WaitForChild("Speed") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

type Check = (name: string, ok: boolean, detail: string) -> ()

local function leaning(degrees: number): Vector3
	return Vector3.new(math.cos(math.rad(degrees)), math.sin(math.rad(degrees)), 0)
end

return function(check: Check)
	check(
		"pure upright up to 15 degrees of lean",
		WallRun.isUpright(leaning(0))
			and WallRun.isUpright(leaning(14))
			and WallRun.isUpright(leaning(-14))
			and not WallRun.isUpright(leaning(16))
			and not WallRun.isUpright(leaning(-16)),
		"14 yes, 16 no"
	)

	local normal = Vector3.new(-1, 0, 0)
	local north = WallRun.along(normal, Vector3.new(0.3, 0, -1))
	local south = WallRun.along(normal, Vector3.new(0.3, 0, 1))
	check(
		"pure along the wall goes the way of the look",
		north:Dot(-Vector3.zAxis) > 0.999 and south:Dot(Vector3.zAxis) > 0.999,
		`{north} and {south}`
	)

	local function can(changes: { [string]: any }): boolean
		local situation: { [string]: any } = {
			blocked = false,
			grounded = false,
			verticalSpeed = 0,
			closed = false,
			forward = true,
			commanded = 15,
			speed = 15,
		}
		for key, value in changes do
			situation[key] = value
		end
		return WallRun.canStart(situation)
	end
	check("pure may start at 15, falling or level", can({}) and can({ verticalSpeed = -10 }), "allowed")
	local refused: { [string]: { [string]: any } } = {
		["blocked"] = { blocked = true },
		["grounded"] = { grounded = true },
		["rising"] = { verticalSpeed = 1 },
		["closed"] = { closed = true },
		["not forward"] = { forward = false },
		["measured slow"] = { speed = 14.9 },
		["commanded 14 but measured 16"] = { commanded = 14, speed = 16 },
		["a walking Student"] = { commanded = Speed.current("Student", 0, false), speed = 16 },
		["a walking Chaser"] = { commanded = Speed.current("Chaser", 0, false), speed = 16 },
	}
	for name, changes in refused do
		check(`pure refused when {name}`, not can(changes), "refused")
	end

	check("pure over at 1.2 s", WallRun.isOver(0, 1.2) and not WallRun.isOver(0, 1.2 - 1 / 60), "72 steps")

	local key = WallRun.wallKey(normal, Vector3.new(5, 3, -10))
	local same = WallRun.wallKey(normal, Vector3.new(5, 9, -60))
	local back = WallRun.wallKey(-normal, Vector3.new(6, 3, -10))
	local beyond = WallRun.wallKey(normal, Vector3.new(6, 3, -10))
	check(
		"pure one plane is one wall",
		WallRun.sameWall(key, same)
			and not WallRun.sameWall(key, back)
			and not WallRun.sameWall(key, beyond)
			and not WallRun.sameWall(Vector3.zero, Vector3.zero),
		`{key}, {same}, {back}, {beyond}`
	)
	local turned = WallRun.wallKey(Vector3.new(0, 0, -1), Vector3.zero)
	local nearly = WallRun.wallKey(CFrame.Angles(0, math.rad(-5), 0) * Vector3.new(0, 0, -1), Vector3.zero)
	check("pure yaws either side of 0 are alike", WallRun.sameWall(turned, nearly), `{turned}, {nearly}`)

	local look, along = -Vector3.zAxis, -Vector3.zAxis
	local follow = WallRun.steer(look, look, along, normal, 1.3)
	local reach = WallRun.steer(look, look, along, normal, 2)
	local out = CFrame.Angles(0, math.rad(45), 0) * look
	local leave = WallRun.steer(out, look, along, normal, 1.3)
	local stop = WallRun.steer(Vector3.zero, look, along, normal, 1.3)
	check(
		"pure steering follows, heads in, leaves or stops",
		follow == along and reach:Dot(-normal) > 0.1 and leave == out and stop == Vector3.zero,
		`{follow}, {reach}, {leave}, {stop}`
	)

	local wall = GameConfig.Wall
	local sideways = WallRun.launch(normal, along, 24)
	check(
		"pure a launch goes away from the wall and on along it",
		sideways == Vector3.new(-wall.JumpAway, 0, -24),
		`{sideways}`
	)
	local fast = WallRun.launch(normal, along, 40)
	check(
		"pure a launch is held to the hard speed limit",
		math.abs(fast.Magnitude - GameConfig.Movement.HardSpeedCap) < 1e-3 and fast.Y == 0,
		string.format("%.2f", fast.Magnitude)
	)
	local worst = 0
	for degrees = 0, 355, 5 do
		local facing = CFrame.Angles(0, math.rad(degrees), 0) * Vector3.new(0, 0, -1)
		worst = math.max(worst, (WallRun.normalOf(WallRun.wallKey(facing, facing * 7)) - facing).Magnitude)
	end
	check("pure a key gives its normal back", worst < 0.01, string.format("%.4f off at worst", worst))
	check(
		"pure a flight has stopped below 30% of the speed away",
		not WallRun.hasStopped(Vector3.new(-9, 0, -30), normal)
			and WallRun.hasStopped(Vector3.new(-8, 0, -30), normal)
			and WallRun.hasStopped(Vector3.new(5, 0, 0), normal),
		"9 not, 8 and back yes"
	)

	local function jumps(changes: { [string]: any }): boolean
		local jump: { [string]: any } =
			{ blocked = false, grounded = false, running = true, leftAt = -1, jumps = 0, now = 10 }
		for key, value in changes do
			jump[key] = value
		end
		return WallRun.canJump(jump)
	end
	check("pure may jump from a run, twice", jumps({}) and jumps({ jumps = 1 }), "allowed")
	check(
		"pure no third jump, none blocked or on the floor",
		not jumps({ jumps = wall.MaxJumps }) and not jumps({ blocked = true }) and not jumps({ grounded = true }),
		"refused"
	)
	check(
		"pure the grace time is 0.15 s",
		jumps({ running = false, leftAt = 9.9 })
			and jumps({ running = false, leftAt = 10 - wall.JumpGrace })
			and not jumps({ running = false, leftAt = 9.83 })
			and not jumps({ running = false }),
		"0.1 and 0.15 yes, 0.17 and no run no"
	)
end
