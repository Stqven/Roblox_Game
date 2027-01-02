-- The part of the movement step that crashes, and that falls hard. It runs inside the engine's
-- simulation, so it must not yield, and may write only what the simulation allows.
--
-- Both sides look for walls, so that a player's own screen shows that crash at once, and the server's
-- answer is the one that counts. A wall run and a crash can't both begin on one step: the run needs
-- no floor underneath, by the same test that a crash needs one. Only the server knows where two
-- players met: see CrashService.
--
-- It leaves these attributes on the character's root: KnockedUntil, read through Knockdown;
-- KnockedBy, "Wall", "Student" or "Fall", the last knockdown's cause, and "" before one;
-- CrashFreeSince, when the character was first free to move, -1 before that; and FallTop, the highest
-- the feet have been since leaving the floor, less FallLift. On the floor, or for someone who can't
-- fall, FallTop is a value far below any floor. FallFloor is the height of the floor last stood on, and
-- FallLift how far a jump's take-off lifted the feet above it, which doesn't count towards a fall.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Authority = require(script.Parent.Authority)
local Crash = require(script.Parent.Crash)
local Knockdown = require(script.Parent.Knockdown)
local LowBody = require(script.Parent.LowBody)
local SlideState = require(script.Parent.SlideState)
local Sprint = require(script.Parent.Sprint)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local CrashState = {}

export type Cause = "Wall" | "Student" | "Fall"

local RECENT = 3 -- steps. A wall or a body takes the speed within one or two
-- After a wrong prediction the client runs every step again since the server's last answer: about one
-- round trip and the server's input delay. Roblox gives no upper limit. 1 s is several times a slow
-- connection's 0.15 s. Beyond it a crash is only shown late, by the server's answer.
local REPLAY = 1 -- s
-- The replayed steps, the ones before the first of them, and the current one.
local SLOTS = math.ceil(REPLAY / Authority.STEP - 1e-6) + RECENT + 1
local TOUCH = 0.15 -- studs between the body and a wall that count as touching
-- What looks for a wall: narrow, so that the round body can still slip past a corner.
local PROBE_WIDTH = 0.6 -- studs
local PROBE_HEIGHT = 1.8 -- studs, a little less than the standing round body
local PROBE_LOW_HEIGHT = 1.6 -- studs, and less than the low one
local STEEPEST = 0.5 -- the most that a wall's normal may point up or down
local NO_FALL = -100000 -- what FallTop reads with no fall under way, and FallFloor with no floor
local FALL_SLACK = 1e-3 -- studs
-- TEMPORARY: in the humanoid's Jumping state the engine holds the take-off speed for about 3 steps
-- before gravity acts, so a jump rises about 9.7 studs and not Movement.JumpHeight. This lift is left
-- out of a hard fall, so that a jump counts as JumpHeight. It is never taken as more than this many
-- steps' worth.
local HELD_STEPS = 4

-- Each player's last few steps. Not in attributes: the two sides measure speeds a hair
-- apart, and the engine would correct the client on every step. When prediction runs a step again,
-- it writes that step's slot again.
type Memory = { character: Model, ticks: { number }, moments: { Crash.Moment } }
local memories: { [Player]: Memory } = {}

local function set(root: BasePart, name: string, value: number | string)
	if root:GetAttribute(name) ~= value then
		root:SetAttribute(name, value)
	end
end

local function tickOf(now: number): number
	return math.floor(now / Authority.STEP + 0.5)
end

local function remember(player: Player, character: Model, moment: Crash.Moment, now: number)
	local memory = memories[player]
	if not memory or memory.character ~= character then
		memory = {
			character = character,
			ticks = table.create(SLOTS, -1),
			moments = table.create(SLOTS, moment),
		}
		memories[player] = memory
	end
	local at = tickOf(now)
	memory.ticks[at % SLOTS + 1] = at
	memory.moments[at % SLOTS + 1] = moment
end

-- The steps before this one, the newest first.
local function recent(player: Player, character: Model, now: number): { Crash.Moment }
	local found = {}
	local memory = memories[player]
	if not memory or memory.character ~= character then
		return found
	end
	for back = 1, RECENT do
		local at = tickOf(now) - back
		if memory.ticks[at % SLOTS + 1] ~= at then
			break
		end
		table.insert(found, memory.moments[at % SLOTS + 1])
	end
	return found
end

-- Half the width of the round body, which is wider for an avatar that the rules couldn't fit.
local function radiusOf(character: Model): number
	local body = character:FindFirstChild(LowBody.BODY_NAME)
	return if body and body:IsA("BasePart") then body.Size.Z / 2 else GameConfig.Body.Diameter / 2
end

-- The normal of the wall that the body touches in this direction, if there is one.
local function wallAhead(character: Model, humanoid: Humanoid, root: BasePart, ahead: Vector3): Vector3?
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	params.RespectCanCollide = true

	local low = LowBody.isLow(character)
	local origin = if low then LowBody.middle(humanoid, root) else root.Position
	local size = Vector3.new(PROBE_WIDTH, if low then PROBE_LOW_HEIGHT else PROBE_HEIGHT, PROBE_WIDTH)
	local touching = radiusOf(character) + TOUCH
	local reach = touching / math.cos(math.rad(GameConfig.Fall.CrashAngle))
	local hit = Workspace:Blockcast(CFrame.lookAlong(origin, ahead), size, ahead * reach, params)
	if not hit or math.abs(hit.Normal.Y) > STEEPEST then
		return nil
	end
	local normal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z).Unit
	-- Straight to the wall, from the middle of the body: the probe meets it with a corner.
	local facing = math.clamp(-normal:Dot(ahead), 0, 1)
	local corner = PROBE_WIDTH / 2 * (facing + math.sqrt(1 - facing * facing))
	return if corner + hit.Distance * facing <= touching then normal else nil
end

local function hitWall(player: Player, character: Model, humanoid: Humanoid, root: BasePart, now: number): boolean
	local current = root.AssemblyLinearVelocity
	for _, moment in recent(player, character, now) do
		local before = moment.velocity
		-- A wall met in the air, or run along, is no crash, even if the body lands on this step.
		if
			moment.aloft
			or before.Magnitude < GameConfig.Fall.CrashSpeed
			or not Crash.mayHaveStopped(before, current)
		then
			continue
		end
		local normal = wallAhead(character, humanoid, root, before.Unit)
		if normal and Crash.isHeadOn(before, normal) and Crash.wasStopped(before, current, normal) then
			return not Sprint.inAir(humanoid:GetState()) and SlideState.hasFloor(humanoid, root)
		end
	end
	return false
end

-- Whether a crash could knock this character down now.
function CrashState.canCrash(player: Player, root: BasePart, now: number): boolean
	local role = (player:GetAttribute("Role") or "None") :: any
	local status = (player:GetAttribute("Status") or "Lobby") :: any
	local freeSince = root:GetAttribute("CrashFreeSince")
	return Crash.canFall(role, status, root.Anchored)
		and type(freeSince) == "number"
		and not Crash.isProtected(freeSince, now)
end

-- How a character met another in this step, for Crash.haveMet.
function CrashState.body(player: Player, character: Model, root: BasePart, now: number): Crash.Body
	return { position = root.Position, radius = radiusOf(character), recent = recent(player, character, now) }
end

function CrashState.knock(character: Model, cause: Cause, now: number)
	local root = Knockdown.rootOf(character)
	if root then
		set(root, "KnockedBy", cause)
		set(root, "KnockedUntil", now + GameConfig.Fall.KnockdownTime)
	end
end

local function rounded(value: number): number
	return math.floor(value * 10 + 0.5) / 10
end

local function clearFall(root: BasePart)
	set(root, "FallTop", NO_FALL)
	set(root, "FallFloor", NO_FALL)
	set(root, "FallLift", 0)
end

-- How far the jump under way has lifted the feet before gravity took hold.
local function liftOf(humanoid: Humanoid, root: BasePart, feet: number): number
	local lift = root:GetAttribute("FallLift") :: number
	local floor = root:GetAttribute("FallFloor") :: number
	if floor == NO_FALL or humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
		return lift
	end
	local takeoff = math.sqrt(2 * Workspace.Gravity * GameConfig.Movement.JumpHeight)
	-- Held while it still rises at that speed: less than half a step's worth of gravity off it. The
	-- state lasts longer, and a wall jump is slower.
	if root.AssemblyLinearVelocity.Y < takeoff - Workspace.Gravity * Authority.STEP / 2 then
		return lift
	end
	local most = takeoff * HELD_STEPS * Authority.STEP
	local risen = rounded(math.min(feet - floor, most))
	if risen > lift then
		set(root, "FallLift", risen)
		return risen
	end
	return lift
end

-- Follows the body while it is off the floor, and knocks it down if it lands from too high. A wall
-- run is not the floor, so the highest point carries on through one.
local function fall(player: Player, character: Model, humanoid: Humanoid, root: BasePart, now: number)
	-- Also the Chaser, the lobby, someone held or anchored, and the protection after spawning.
	if not CrashState.canCrash(player, root, now) then
		clearFall(root)
		return
	end
	local top = root:GetAttribute("FallTop") :: number
	local floor = SlideState.floorUnder(humanoid, root)
	if floor and not Sprint.inAir(humanoid:GetState()) then
		set(root, "FallFloor", rounded(floor.Position.Y))
		set(root, "FallLift", 0)
		if top == NO_FALL then
			return
		end
		set(root, "FallTop", NO_FALL)
		-- To the floor and not to the body, which dips as it lands.
		local height = top - floor.Position.Y
		if height >= GameConfig.Fall.HardDropHeight - FALL_SLACK and not Knockdown.isDown(character) then
			CrashState.knock(character, "Fall", now)
		end
		return
	end
	-- Rounded, and written only as it rises: the two sides measure a hair apart, and the engine would
	-- correct the client on every step.
	local feet = LowBody.floorHeight(humanoid, root)
	local counted = rounded(feet - liftOf(humanoid, root, feet))
	if counted > top then
		set(root, "FallTop", counted)
	end
end

-- Starts or ends a knockdown. Returns whether the character is down on this step.
function CrashState.step(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	now: number
): boolean
	if root:GetAttribute("KnockedUntil") == nil then
		set(root, "KnockedUntil", -1)
		set(root, "KnockedBy", "")
		set(root, "CrashFreeSince", -1)
		clearFall(root)
	end
	if root.Anchored then
		set(root, "CrashFreeSince", -1)
	elseif root:GetAttribute("CrashFreeSince") == -1 then
		set(root, "CrashFreeSince", now)
	end
	local velocity = root.AssemblyLinearVelocity
	local gain = character:GetAttribute("SprintGain")
	local onWall = character:GetAttribute("WallRunning") == true
	-- The attributes are still as the last step left them, so they belong to this velocity.
	remember(player, character, {
		velocity = Vector3.new(velocity.X, 0, velocity.Z),
		running = onWall or character:GetAttribute("Sliding") == true or (type(gain) == "number" and gain > 0),
		aloft = onWall or Sprint.inAir(humanoid:GetState()),
	}, now)

	-- Before the wall, so that a fall wins when both come on one step.
	fall(player, character, humanoid, root, now)
	if Knockdown.isDown(character) then
		-- A grab ends it too.
		if not Crash.canFall(role, status, root.Anchored) or Crash.isOver(Knockdown.untilTime(character), now) then
			set(root, "KnockedUntil", -1)
		end
	elseif CrashState.canCrash(player, root, now) and hitWall(player, character, humanoid, root, now) then
		CrashState.knock(character, "Wall", now)
	end
	return Knockdown.isDown(character)
end

-- For a character that has died.
function CrashState.drop(character: Model)
	local root = Knockdown.rootOf(character)
	if root and Knockdown.isDown(character) then
		set(root, "KnockedUntil", -1)
	end
	if root and root:GetAttribute("FallTop") ~= nil then
		clearFall(root)
	end
end

Players.PlayerRemoving:Connect(function(player)
	memories[player] = nil
end)

return CrashState
