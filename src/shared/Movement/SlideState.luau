-- The part of the movement step that slides. It runs inside the engine's simulation, so it must not
-- yield, and may write only what the simulation allows.
--
-- It leaves these attributes on the character for other systems to read: Sliding; SlideStartedAt and
-- SlideEndedAt, on the clock of time(), -1 before there is one; SlideYaw, the way the slide goes; and
-- SlideLow, the body lying low, which lasts longer than Sliding under something too low to stand in.
-- A Student who has crashed lies low too.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Authority = require(script.Parent.Authority)
local LowBody = require(script.Parent.LowBody)
local Slide = require(script.Parent.Slide)
local Speed = require(script.Parent.Speed)
local Sprint = require(script.Parent.Sprint)
local SprintState = require(script.Parent.SprintState)
local Stamina = require(script.Parent.Stamina)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local SlideState = {}

-- How far under standing height floor still counts: a step down of 1 stud does, a ledge doesn't.
local FLOOR_REACH = 1.5 -- studs

export type Step = {
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	allowed: boolean,
	held: boolean,
	holding: boolean,
	rooted: boolean,
	pressed: boolean, -- a slide press began this step
	down: boolean, -- knocked down by a crash
	move: Vector3,
	now: number,
}

local function set(character: Model, name: string, value: number | boolean)
	if character:GetAttribute(name) ~= value then
		character:SetAttribute(name, value)
	end
end

local function get(character: Model, name: string, default: number): number
	local value = character:GetAttribute(name)
	return if type(value) == "number" then value else default
end

local function prepare(character: Model)
	if character:GetAttribute("Sliding") == nil then
		set(character, "Sliding", false)
		set(character, "SlideStartedAt", -1)
		set(character, "SlideEndedAt", -1)
		set(character, "SlideYaw", 0)
		set(character, "SlideLow", false)
	end
end

-- Every way a slide ends comes through here. The body stands up later, when there is room.
local function finish(character: Model, now: number)
	set(character, "Sliding", false)
	set(character, "SlideEndedAt", now)
end

-- The floor under the body, or nil without one. The humanoid's state reads Running for the first steps past
-- an edge. A cast reads only where the body and the world are, so a replayed step agrees.
local function floorUnder(humanoid: Humanoid, root: BasePart): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { root.Parent :: Instance }
	params.RespectCanCollide = true
	local size = Vector3.new(root.Size.X, 0.2, root.Size.Z)
	local down = root.Position.Y - LowBody.floorHeight(humanoid, root) + FLOOR_REACH
	local frame = CFrame.new(root.Position) * root.CFrame.Rotation
	return Workspace:Blockcast(frame, size, -Vector3.yAxis * down, params)
end

function SlideState.hasFloor(humanoid: Humanoid, root: BasePart): boolean
	return floorUnder(humanoid, root) ~= nil
end

local function direction(yaw: number): Vector3
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

local function yawOf(vector: Vector3): number
	return math.atan2(-vector.X, -vector.Z)
end

local function start(character: Model, root: BasePart, now: number)
	local velocity = root.AssemblyLinearVelocity
	local yaw = Sprint.roundYaw(yawOf(velocity))
	set(character, "Sliding", true)
	set(character, "SlideStartedAt", now)
	set(character, "SlideYaw", yaw)
	local speed = direction(yaw) * GameConfig.Slide.StartSpeed
	root.AssemblyLinearVelocity = Vector3.new(speed.X, velocity.Y, speed.Z)
end

-- Whether the slide under way has to end on this step.
local function ends(character: Model, humanoid: Humanoid, root: BasePart, step: Step): boolean
	if not step.allowed or step.held or step.holding or step.rooted or root.Anchored then
		return true
	end
	local startedAt = get(character, "SlideStartedAt", -1)
	if Slide.isOver(startedAt, step.now) then
		return true
	end
	-- A wall, judged by how the last step's speed was met.
	local speed = Slide.speedAt(step.now - startedAt - Authority.STEP)
	local ahead = direction(get(character, "SlideYaw", 0))
	return SprintState.isBlocked(LowBody.middle(humanoid, root), root, ahead, speed)
end

-- Starts, steers or ends the slide, and lowers or raises the body. Returns whether it is sliding,
-- whether the body is low, and how fast a slide goes on this step.
function SlideState.step(character: Model, humanoid: Humanoid, root: BasePart, step: Step): (boolean, boolean, number)
	prepare(character)
	local sliding = character:GetAttribute("Sliding") == true
	local began = false
	if sliding then
		if ends(character, humanoid, root, step) then
			finish(character, step.now)
			sliding = false
		end
	elseif step.pressed then
		local floor = floorUnder(humanoid, root)
		-- As the last step left it, like the velocity.
		local walking = Speed.current(step.role, get(character, "SprintGain", 0), false)
		local can = Slide.canStart({
			role = step.role,
			status = step.status,
			held = step.held,
			holding = step.holding,
			rooted = step.rooted,
			anchored = root.Anchored,
			sliding = sliding,
			airborne = Sprint.inAir(humanoid:GetState()) or floor == nil,
			speed = Slide.entrySpeed(
				root.AssemblyLinearVelocity,
				if floor then floor.Normal else Vector3.yAxis,
				walking
			),
			endedAt = get(character, "SlideEndedAt", -1),
			now = step.now,
		})
		-- Spent last, so that only a want of stamina flashes the bar.
		if can and Stamina.trySpend(character, GameConfig.Slide.StaminaCost) then
			start(character, root, step.now)
			sliding, began = true, true
		end
	end

	local speed = 0
	if sliding then
		local yaw = get(character, "SlideYaw", 0)
		if not began and Vector3.new(step.move.X, 0, step.move.Z).Magnitude >= 0.1 then
			yaw = Slide.turn(yaw, Sprint.roundYaw(yawOf(step.move)), Authority.STEP)
			set(character, "SlideYaw", yaw)
		end
		humanoid:Move(direction(yaw))
		speed = Slide.speedAt(step.now - get(character, "SlideStartedAt", step.now))
	end

	local low = sliding or step.down or (LowBody.isLow(character) and not LowBody.canStand(humanoid, root))
	set(character, "SlideLow", low)
	LowBody.set(character, low)
	return sliding, low, speed
end

-- For a character that has died: ends any slide and puts the body back.
function SlideState.drop(character: Model, now: number)
	if character:GetAttribute("Sliding") == true then
		finish(character, now)
	end
	if LowBody.isLow(character) then
		set(character, "SlideLow", false)
		LowBody.set(character, false)
	end
end

return SlideState
