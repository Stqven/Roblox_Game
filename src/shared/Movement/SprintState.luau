-- The part of the movement step that builds up speed. It runs inside the engine's simulation, so it
-- must not yield, and may write only what the simulation allows.
--
-- It leaves two kinds of attribute on the character: SprintGain, from 0 to 1, which other systems
-- may read, and SprintLook1 to SprintLook6, the view's last 0.3 s of yaws, three to each.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Authority = require(script.Parent.Authority)
local LowBody = require(script.Parent.LowBody)
local Speed = require(script.Parent.Speed)
local Sprint = require(script.Parent.Sprint)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local SprintState = {}

-- A wall stops the build-up when the body makes less than this share of its speed and the map is
-- this close ahead.
local BLOCKED_SHARE = 0.3
local WALL_RADIUS = 0.9 -- studs
local WALL_REACH = 0.7 -- studs

assert(
	math.floor(GameConfig.Movement.SharpTurnWindow / Authority.STEP + 0.5) == Sprint.SLOTS,
	"Movement.SharpTurnWindow no longer fits the look history"
)

export type Step = {
	role: PlayerTypes.Role,
	allowed: boolean,
	running: boolean,
	tired: boolean,
	quiet: boolean,
	sliding: boolean,
	low: boolean,
	sprintHeld: boolean,
	wallRunning: boolean,
	move: Vector3,
	look: Vector3,
}

-- For the sprint test place only: a gain to use instead of the built-up one, and a way to see the
-- decisions of each step.
SprintState.gainOverride = nil :: ((Player, boolean) -> number?)?
SprintState.observer = nil :: ((Player, { yaw: number, sharp: boolean, blocked: boolean }) -> ())?

local function set(character: Model, name: string, value: number | Vector3)
	if character:GetAttribute(name) ~= value then
		character:SetAttribute(name, value)
	end
end

local function readHistory(character: Model): { number }
	local history = table.create(Sprint.SLOTS, 0)
	for index = 1, Sprint.SLOTS / 3 do
		local yaws = (character:GetAttribute(`SprintLook{index}`) or Vector3.zero) :: any
		history[index * 3 - 2], history[index * 3 - 1], history[index * 3] = yaws.X, yaws.Y, yaws.Z
	end
	return history
end

local function writeHistory(character: Model, history: { number })
	for index = 1, Sprint.SLOTS / 3 do
		local yaws = Vector3.new(history[index * 3 - 2], history[index * 3 - 1], history[index * 3])
		set(character, `SprintLook{index}`, yaws)
	end
end

-- Both are needed: speed alone would stop a player turning round, and the cast alone would stop one
-- sliding along a wall. origin is where to cast from: the root, or the low body while it lies low.
function SprintState.isBlocked(origin: Vector3, root: BasePart, move: Vector3, speed: number): boolean
	local flat = Vector3.new(move.X, 0, move.Z)
	local map = Workspace:FindFirstChild("Map")
	if not map or flat.Magnitude < 0.1 or root.AssemblyLinearVelocity:Dot(flat.Unit) >= speed * BLOCKED_SHARE then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	return Workspace:Spherecast(origin, WALL_RADIUS, flat.Unit * WALL_REACH, params) ~= nil
end

-- Updates the character's gain. Returns how fast it should walk, and whether this step costs stamina.
function SprintState.step(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	step: Step
): (number, boolean)
	local gain = (character:GetAttribute("SprintGain") or 0) :: any
	local history = readHistory(character)
	-- From the direction the body was turned to, which is already checked.
	local yaw = Sprint.roundYaw(math.atan2(-step.look.X, -step.look.Z))
	local sharp = gain > 0 and Sprint.isSharpTurn(yaw, history)
	local origin = if step.low then LowBody.middle(humanoid, root) else root.Position
	local blocked = (gain > 0 or step.running or step.sliding)
		and SprintState.isBlocked(origin, root, step.move, Speed.current(step.role, gain, false))

	local new
	if step.sliding then
		-- Held at the slide's last speed, so that a sprint goes on from there.
		sharp = false
		new = Speed.gainFor(step.role, GameConfig.Slide.EndSpeed)
	else
		new = Sprint.nextGain(gain, {
			allowed = step.allowed,
			backing = Sprint.isBackingAway(step.move, step.look),
			blocked = blocked,
			sharp = sharp,
			-- A tired character slows down in the air too, but not on a wall, where a run is paid for.
			airborne = step.wallRunning or (Sprint.inAir(humanoid:GetState()) and not step.tired),
			running = step.running,
		}, Authority.STEP)
		local override = SprintState.gainOverride
		new = (override and override(player, step.running)) or new
	end

	if new > 0 then
		-- A new history after a turn, so that one turn costs speed once.
		if gain == 0 or sharp then
			table.clear(history)
			for index = 1, Sprint.SLOTS do
				history[index] = yaw
			end
		else
			history[Sprint.slot(time(), Authority.STEP)] = yaw
		end
	end
	set(character, "SprintGain", new)
	writeHistory(character, history)

	if SprintState.observer then
		SprintState.observer(player, { yaw = yaw, sharp = sharp, blocked = blocked })
	end
	local spending = not step.tired
		and not root.Anchored
		and Vector3.new(step.move.X, 0, step.move.Z).Magnitude >= 0.1
		and not blocked
		-- A slide or wall run drains only while the sprint key is held.
		and (if step.sliding or step.wallRunning then step.sprintHeld else step.running or new > 0)
	return Speed.current(step.role, new, step.quiet), spending
end

return SprintState
