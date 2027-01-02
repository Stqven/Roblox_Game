-- The part of the movement step that runs along a wall and jumps off it. It runs inside the engine's
-- simulation, so it must not yield, and may write only what the simulation allows.
--
-- It leaves these attributes on the character for other systems to read: WallRunning;
-- WallRunStartedAt, on the clock of time(), -1 before there is one; WallRunYaw, the way the run goes;
-- WallRunSide, 1 with the wall on the right, -1 on the left, 0 with no run; WallUsed1 to WallUsed3,
-- the walls used since landing, zero where free; and WallClosed, no more runs until landing.
--
-- And these on the character's root, as the engine caps all the attributes of one instance at 1024
-- bytes: WallJumps, since landing; WallLeftAt, when a run last ended off the floor, on the clock of
-- time(), -1 for none; and WallLaunch, the level velocity of a wall jump's flight, zero when not in one.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Authority = require(script.Parent.Authority)
local SlideState = require(script.Parent.SlideState)
local Speed = require(script.Parent.Speed)
local Sprint = require(script.Parent.Sprint)
local Stamina = require(script.Parent.Stamina)
local WallFinder = require(script.Parent.WallFinder)
local WallRun = require(script.Parent.WallRun)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local WallRunState = {}

local SLOTS = 3 -- walls remembered until landing
local AHEAD = GameConfig.Body.Diameter / 2 + 0.9 -- studs, how far ahead an inside corner is seen

export type Step = {
	role: PlayerTypes.Role,
	allowed: boolean,
	held: boolean,
	holding: boolean,
	rooted: boolean,
	sliding: boolean,
	low: boolean,
	quiet: boolean,
	jumpPressed: boolean, -- a jump press began this step
	move: Vector3,
	look: Vector3,
	now: number,
}

export type Contact = { side: number, distance: number, normal: Vector3, position: Vector3 }

local function set(instance: Instance, name: string, value: number | boolean | Vector3)
	if instance:GetAttribute(name) ~= value then
		instance:SetAttribute(name, value)
	end
end

local function get(instance: Instance, name: string, default: number): number
	local value = instance:GetAttribute(name)
	return if type(value) == "number" then value else default
end

local function launchOf(root: Instance): Vector3
	local value = root:GetAttribute("WallLaunch")
	return if typeof(value) == "Vector3" then value else Vector3.zero
end

local function prepare(character: Model, root: BasePart)
	if root:GetAttribute("WallJumps") == nil then
		set(root, "WallJumps", 0)
		set(root, "WallLeftAt", -1)
		set(root, "WallLaunch", Vector3.zero)
	end
	if character:GetAttribute("WallRunning") == nil then
		set(character, "WallRunning", false)
		set(character, "WallRunStartedAt", -1)
		set(character, "WallRunYaw", 0)
		set(character, "WallRunSide", 0)
		for index = 1, SLOTS do
			set(character, `WallUsed{index}`, Vector3.zero)
		end
		set(character, "WallClosed", false)
	end
end

local function direction(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- The level direction to the right of one facing along yaw.
local function rightOf(yaw: number): Vector3
	return Vector3.new(math.cos(yaw), 0, -math.sin(yaw))
end

-- The fall speed is written on every step of a run, and not held by a constraint: the server's old
-- Enabled = true reached a client one round trip late, and pulled it down just after a wall jump.
-- Gravity acts in each of the engine's 4 parts of a step, so without its share the body would sink faster.
local SUBSTEPS = 4
local function sink(root: BasePart)
	local lost = Workspace.Gravity * Authority.STEP * (SUBSTEPS + 1) / (2 * SUBSTEPS)
	local velocity = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(velocity.X, lost - GameConfig.Wall.SinkSpeed, velocity.Z)
end

-- Every way a run ends comes through here.
local function finish(character: Model)
	set(character, "WallRunning", false)
	set(character, "WallRunSide", 0)
end

-- The wall being run along, from a fresh ray, or nil with no run or no wall there.
function WallRunState.contact(character: Model, root: BasePart): Contact?
	local side = get(character, "WallRunSide", 0)
	if character:GetAttribute("WallRunning") ~= true or side == 0 then
		return nil
	end
	local towards = rightOf(get(character, "WallRunYaw", 0)) * side
	local wall = WallFinder.find(root.Position, towards, GameConfig.Wall.DetectRange)
	if not wall or not wall.runnable then
		return nil
	end
	return { side = side, distance = wall.distance, normal = wall.normal, position = wall.position }
end

local function isUsed(character: Model, key: Vector3): boolean
	for index = 1, SLOTS do
		if WallRun.sameWall((character:GetAttribute(`WallUsed{index}`) or Vector3.zero) :: any, key) then
			return true
		end
	end
	return false
end

-- The wall of the run under way: the last one written.
local function current(character: Model): Vector3
	for index = SLOTS, 1, -1 do
		local key = (character:GetAttribute(`WallUsed{index}`) or Vector3.zero) :: any
		if key ~= Vector3.zero then
			return key
		end
	end
	return Vector3.zero
end

-- Writes the wall in a free slot. False if there is none.
local function record(character: Model, key: Vector3): boolean
	for index = 1, SLOTS do
		if character:GetAttribute(`WallUsed{index}`) == Vector3.zero then
			set(character, `WallUsed{index}`, key)
			return true
		end
	end
	return false
end

-- The nearer of the runnable walls to the right and left of the view, the right one on a tie.
local function beside(root: BasePart, look: Vector3): WallFinder.Wall?
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.1 then
		return nil
	end
	local right = flat.Unit:Cross(Vector3.yAxis)
	local best: WallFinder.Wall? = nil
	for _, towards in { right, -right } do
		local wall = WallFinder.find(root.Position, towards, GameConfig.Wall.DetectRange)
		if wall and wall.runnable and (not best or wall.distance < best.distance - 1e-3) then
			best = wall
		end
	end
	return best
end

local function start(character: Model, root: BasePart, step: Step)
	local wall = beside(root, step.look)
	if not wall then
		return
	end
	local along = WallRun.along(wall.normal, step.look)
	local velocity = root.AssemblyLinearVelocity
	local key = WallRun.wallKey(wall.normal, wall.position)
	-- The wall was found, so only the speed along it is left to judge.
	if velocity:Dot(along) < GameConfig.Wall.MinSpeed or isUsed(character, key) then
		return
	end
	-- Written before paying, so that a want of stamina flashes the bar once a wall and not every step.
	if not record(character, key) or not Stamina.trySpend(character, GameConfig.Wall.RunCost) then
		return
	end
	local yaw = Sprint.roundYaw(math.atan2(-along.X, -along.Z))
	set(character, "WallRunning", true)
	set(character, "WallRunStartedAt", step.now)
	set(character, "WallRunYaw", yaw)
	set(character, "WallRunSide", if rightOf(yaw):Dot(wall.normal) < 0 then 1 else -1)
	set(root, "WallLaunch", Vector3.zero)
	set(root, "WallLeftAt", -1)
end

-- Launches off the wall of the run under way, or of the one just left. The cost is already paid.
local function jump(character: Model, root: BasePart, step: Step)
	finish(character)
	local normal = WallRun.normalOf(current(character))
	local along = WallRun.along(normal, direction(get(character, "WallRunYaw", 0)))
	-- The measured speed differs a hair between the two sides, and that would correct the client on
	-- every step of the flight. So it is the speed asked for, or else rounded.
	local measured = root.AssemblyLinearVelocity:Dot(along)
	local commanded = Speed.current(step.role, get(character, "SprintGain", 0), step.quiet)
	local forward = if math.abs(measured - commanded) <= 1
		then commanded
		else math.floor(math.max(measured, 0) * 2 + 0.5) / 2
	local launch = WallRun.launch(normal, along, forward)
	root.AssemblyLinearVelocity = Vector3.new(launch.X, GameConfig.Wall.JumpUp, launch.Z)
	set(root, "WallLaunch", launch)
	set(root, "WallLeftAt", -1)
	set(root, "WallJumps", get(root, "WallJumps", 0) + 1)
end

-- Whether the run under way has to end on this step. Also returns the wall it goes on along.
local function ends(
	character: Model,
	root: BasePart,
	step: Step,
	blocked: boolean,
	grounded: boolean
): (boolean, Contact?)
	if blocked or grounded then
		return true, nil
	end
	if WallRun.isOver(get(character, "WallRunStartedAt", -1), step.now) then
		return true, nil
	end
	local contact = WallRunState.contact(character, root)
	if not contact then
		return true, nil
	end
	-- The same wall, not merely another one in its place.
	if not WallRun.sameWall(current(character), WallRun.wallKey(contact.normal, contact.position)) then
		return true, nil
	end
	local ahead = direction(get(character, "WallRunYaw", 0))
	local corner = WallFinder.find(root.Position, ahead, AHEAD)
	if corner and WallRun.isUpright(corner.normal) then
		set(character, "WallClosed", true)
		return true, nil
	end
	return WallRun.isTooSlow(root.AssemblyLinearVelocity:Dot(ahead)), contact
end

-- Starts, steers or ends the wall run, and jumps off it. Returns whether it is running, and the speed
-- a wall jump's flight is held at, or nil when not in one.
function WallRunState.step(character: Model, humanoid: Humanoid, root: BasePart, step: Step): (boolean, number?)
	prepare(character, root)
	-- The floor cast as well, as the state reads Running for the first steps past an edge.
	local grounded = not Sprint.inAir(humanoid:GetState()) and SlideState.hasFloor(humanoid, root)
	if grounded then
		for index = 1, SLOTS do
			set(character, `WallUsed{index}`, Vector3.zero)
		end
		set(character, "WallClosed", false)
		set(root, "WallJumps", 0)
	end

	local blocked = not step.allowed
		or step.held
		or step.holding
		or step.rooted
		or root.Anchored
		or step.sliding
		or step.low
	if grounded or blocked then
		set(root, "WallLeftAt", -1)
		set(root, "WallLaunch", Vector3.zero)
	end
	if
		launchOf(root) ~= Vector3.zero
		and WallRun.hasStopped(root.AssemblyLinearVelocity, WallRun.normalOf(current(character)))
	then
		set(root, "WallLaunch", Vector3.zero)
	end

	local running = character:GetAttribute("WallRunning") == true
	local contact: Contact? = nil
	-- A refused press leaves nothing behind, and the stamina is spent last, so that only a want of it
	-- flashes the bar.
	if
		step.jumpPressed
		and WallRun.canJump({
			blocked = blocked,
			grounded = grounded,
			running = running,
			leftAt = get(root, "WallLeftAt", -1),
			jumps = get(root, "WallJumps", 0),
			now = step.now,
		})
		and Stamina.trySpend(character, GameConfig.Wall.JumpCost)
	then
		jump(character, root, step)
		running = false
	elseif running then
		local over
		over, contact = ends(character, root, step, blocked, grounded)
		if over then
			finish(character)
			running = false
			if not blocked and not grounded then
				set(root, "WallLeftAt", step.now)
			end
		end
	elseif
		WallRun.canStart({
			blocked = blocked,
			grounded = grounded,
			verticalSpeed = root.AssemblyLinearVelocity.Y,
			closed = character:GetAttribute("WallClosed") == true,
			forward = WallRun.isHoldingForward(step.move, step.look),
			commanded = Speed.current(step.role, get(character, "SprintGain", 0), step.quiet),
			-- Judged in start, once the wall is known.
			speed = math.huge,
		})
	then
		start(character, root, step)
		running = character:GetAttribute("WallRunning") == true
		contact = WallRunState.contact(character, root)
	end

	if running and contact then
		local along = direction(get(character, "WallRunYaw", 0))
		humanoid:Move(WallRun.steer(step.move, step.look, along, contact.normal, contact.distance))
	end
	-- In a flight the way walked is the launch's, or the humanoid would pull the body back to its
	-- ordinary speed. TEMPORARY: so there is no steering until it ends.
	local flySpeed: number? = nil
	local launch = launchOf(root)
	if launch ~= Vector3.zero then
		humanoid:Move(launch.Unit)
		flySpeed = launch.Magnitude
	end
	if running then
		sink(root)
	end
	return running, flySpeed
end

-- For a character that has died: ends any run or flight.
function WallRunState.drop(character: Model)
	if character:GetAttribute("WallRunning") == true then
		finish(character)
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	if root:GetAttribute("WallJumps") ~= nil then
		set(root, "WallJumps", 0)
		set(root, "WallLeftAt", -1)
		set(root, "WallLaunch", Vector3.zero)
	end
end

return WallRunState
