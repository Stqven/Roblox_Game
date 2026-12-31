-- The part of the movement step that runs along a wall. It runs inside the engine's simulation, so
-- it must not yield, and may write only what the simulation allows.
--
-- It leaves these attributes on the character for other systems to read: WallRunning;
-- WallRunStartedAt, on the clock of time(), -1 before there is one; WallRunYaw, the way the run goes;
-- WallRunSide, 1 with the wall on the right, -1 on the left, 0 with no run; WallUsed1 to WallUsed3,
-- the walls used since landing, zero where free; and WallClosed, no more runs until landing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SlideState = require(script.Parent.SlideState)
local Speed = require(script.Parent.Speed)
local Sprint = require(script.Parent.Sprint)
local Stamina = require(script.Parent.Stamina)
local WallFinder = require(script.Parent.WallFinder)
local WallRun = require(script.Parent.WallRun)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local WallRunState = {}

-- The constraint BodyService puts on the root, which holds the fall to the sink speed.
WallRunState.SINK_NAME = "WallRunSink"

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

local function set(character: Model, name: string, value: number | boolean | Vector3)
	if character:GetAttribute(name) ~= value then
		character:SetAttribute(name, value)
	end
end

local function get(character: Model, name: string, default: number): number
	local value = character:GetAttribute(name)
	return if type(value) == "number" then value else default
end

local function prepare(character: Model)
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

local function sinkOf(root: Instance): LinearVelocity?
	local sink = root:FindFirstChild(WallRunState.SINK_NAME)
	return if sink and sink:IsA("LinearVelocity") then sink else nil
end

local function hold(sink: LinearVelocity, on: boolean)
	if sink.Enabled ~= on then
		sink.Enabled = on
	end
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
end

-- Whether the run under way has to end on this step. Also returns the wall it goes on along.
local function ends(
	character: Model,
	root: BasePart,
	step: Step,
	blocked: boolean,
	grounded: boolean
): (boolean, Contact?)
	if blocked or step.jumpPressed or grounded then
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

-- Starts, steers or ends the wall run. Returns whether it is running.
function WallRunState.step(character: Model, humanoid: Humanoid, root: BasePart, step: Step): boolean
	prepare(character)
	local sink = sinkOf(root)
	if not sink then
		return false
	end
	-- The floor cast as well, as the state reads Running for the first steps past an edge.
	local grounded = not Sprint.inAir(humanoid:GetState()) and SlideState.hasFloor(humanoid, root)
	if grounded then
		for index = 1, SLOTS do
			set(character, `WallUsed{index}`, Vector3.zero)
		end
		set(character, "WallClosed", false)
	end

	local blocked = not step.allowed
		or step.held
		or step.holding
		or step.rooted
		or root.Anchored
		or step.sliding
		or step.low
	local running = character:GetAttribute("WallRunning") == true
	local contact: Contact? = nil
	if running then
		local over
		over, contact = ends(character, root, step, blocked, grounded)
		if over then
			finish(character)
			running = false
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
	hold(sink, running)
	return running
end

-- For a character that has died: ends any run.
function WallRunState.drop(character: Model)
	if character:GetAttribute("WallRunning") == true then
		finish(character)
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local sink = root and sinkOf(root)
	if sink then
		hold(sink, false)
	end
end

return WallRunState
