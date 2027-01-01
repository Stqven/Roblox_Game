-- One movement step for one character, run by both sides from the same code. It runs inside the
-- engine's simulation, so it must not yield, and may write only what the simulation allows.
--
-- It leaves attributes on the character for other systems to read: ActionsHeld and ActionsPressed,
-- sets made by Actions and read with Actions.has. A press is set for one step only, so a system that
-- acts on one must run in the simulation too. SprintState adds the build-up of speed.
-- GrabStartedAt and GrabReadyTime, on the clock of time(), are the Chaser's last swing and when the
-- next may start. -1 and 0 before there is one. GrabAim is the yaw that swing points to. The body
-- follows it, but physics slows the body's turning, so what a swing catches is judged by GrabAim.
-- GrabReadyTime is on the root, as the engine caps all the attributes of one instance at 1024 bytes.
-- SlideState adds the slide, and while it lasts, the speed and direction are its own.
-- CrashState adds crashes. A Student who is down can only look round.
-- WallRunState adds the wall run, and while it lasts, the way walked follows the wall.
-- Stamina adds its own attributes, and a tired character can't run.
-- The step only reads SpottedChase and the root's NoiseUntil. ChaseService and HearingService set them on
-- the server.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Actions = require(script.Parent.Actions)
local Authority = require(script.Parent.Authority)
local CrashState = require(script.Parent.CrashState)
local SlideState = require(script.Parent.SlideState)
local Speed = require(script.Parent.Speed)
local SprintState = require(script.Parent.SprintState)
local Stamina = require(script.Parent.Stamina)
local Swing = require(script.Parent.Swing)
local WallRunState = require(script.Parent.WallRunState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local Simulation = {}

-- For the controls test place only: the direction to treat a player as moving in, so that a test
-- needs no movement keys.
Simulation.directionOverride = nil :: ((Player) -> Vector3?)?

local TURN_TOLERANCE = 0.001 -- radians
local REACHED = math.rad(10) -- this close, the view has been turned to where the body was placed

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

-- The shortest way round from b to a.
local function between(a: number, b: number): number
	return math.atan2(math.sin(a - b), math.cos(a - b))
end

local function apart(a: number, b: number): number
	return math.abs(between(a, b))
end

-- A new character keeps the way it was placed until its player's view has been turned there, so the
-- old view can't turn the body, or a camera that starts from the body. Returns the yaw to hold, or
-- nil once the view leads. It stops waiting once the player has been free to move for
-- Spawn.FaceHoldTime, so a client can't hold its body still for ever. Just after joining, the view
-- can take longer than that to arrive, which is why the time held in Preparing doesn't count.
-- Kept in attributes, so that prediction can roll it back.
local function spawnYaw(character: Model, root: BasePart, viewYaw: number?, delta: number): number?
	local look = character:GetAttribute("SpawnLook")
	if typeof(look) ~= "Vector3" or character:GetAttribute("ViewLeads") then
		return nil
	end
	local yaw = math.atan2(-look.X, -look.Z)
	local held = character:GetAttribute("ViewHeldFor")
	local time = (if type(held) == "number" then held else 0) + (if root.Anchored then 0 else delta)
	if (viewYaw and apart(viewYaw, yaw) <= REACHED) or time >= GameConfig.Spawn.FaceHoldTime then
		character:SetAttribute("ViewLeads", true)
		return nil
	end
	character:SetAttribute("ViewHeldFor", time)
	return yaw
end

-- Spins the body so that it faces yaw at the end of this step. Writing the CFrame instead would look
-- like a teleport on every other screen: the runner freezes and skips for as long as it is written.
local function turnTo(root: BasePart, yaw: number)
	local turn = between(yaw, yawOf(root.CFrame))
	if root.Anchored then
		-- Physics doesn't move it.
		if math.abs(turn) > TURN_TOLERANCE then
			root.CFrame = CFrame.new(root.CFrame.Position) * CFrame.Angles(0, yaw, 0)
		end
		return
	end
	local spin = if math.abs(turn) > TURN_TOLERANCE then turn / Authority.STEP else 0
	local current = root.AssemblyAngularVelocity
	if current.Y ~= spin then
		root.AssemblyAngularVelocity = Vector3.new(current.X, spin, current.Z)
	end
end

-- Turns the body to where the view faces, so that the server agrees about where a player looks.
-- With an aim, a swing's last yaw, it goes from there by at most maxTurn radians instead. Returns the
-- direction the body is turned to.
-- Roblox's own turning is switched off by InputService.
local function face(
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	delta: number,
	aim: number?,
	maxTurn: number
): Vector3
	humanoid.AutoRotate = false
	local viewYaw = Authority.viewYaw(player)
	local yaw = spawnYaw(character, root, viewYaw, delta) or viewYaw
	-- NaN is the one value that does not equal itself.
	if not yaw or yaw ~= yaw or math.abs(yaw) == math.huge then
		if aim then
			-- A view that goes missing in a swing doesn't free the aim.
			turnTo(root, aim)
			return Vector3.new(-math.sin(aim), 0, -math.cos(aim))
		end
		return root.CFrame.LookVector
	end
	if aim then
		yaw = aim + math.clamp(between(yaw, aim), -maxTurn, maxTurn)
	end
	turnTo(root, yaw)
	return Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
end

-- Which actions' keys are down, from every context under the player.
local function readInputs(player: Player): { [string]: boolean }
	local inputs: { [string]: boolean } = {}
	for contextName, actions in Actions.contexts do
		local context = player:FindFirstChild(contextName)
		if not context then
			continue
		end
		for name in actions do
			local action = context:FindFirstChild(name)
			if action and action:IsA("InputAction") and action:GetState() == true then
				inputs[name] = true
			end
		end
	end
	return inputs
end

-- Every attribute is created on the first step, and none ever changes its type.
local function read(character: Model, inputs: { [string]: boolean }): Actions.State
	local initial = Actions.initial(inputs)
	return {
		down = (character:GetAttribute("ActionsDown") or initial.down) :: any,
		held = (character:GetAttribute("ActionsHeld") or initial.held) :: any,
		pressed = (character:GetAttribute("ActionsPressed") or initial.pressed) :: any,
		clickOwner = (character:GetAttribute("ClickOwner") or initial.clickOwner) :: any,
		shiftOwner = (character:GetAttribute("ShiftOwner") or initial.shiftOwner) :: any,
		holdingSince = (character:GetAttribute("HoldingSince") or initial.holdingSince) :: any,
	}
end

local function set(instance: Model | BasePart, name: string, value: string | number)
	if instance:GetAttribute(name) ~= value then
		instance:SetAttribute(name, value)
	end
end

local function write(character: Model, state: Actions.State)
	set(character, "ActionsDown", state.down)
	set(character, "ActionsHeld", state.held)
	set(character, "ActionsPressed", state.pressed)
	set(character, "ClickOwner", state.clickOwner)
	set(character, "ShiftOwner", state.shiftOwner)
	set(character, "HoldingSince", state.holdingSince)
end

local function step(player: Player, delta: number)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid and humanoid.Health <= 0 then
		CrashState.drop(character)
		SlideState.drop(character, time())
		WallRunState.drop(character)
		return
	end
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end

	local now = time()
	local grabStartedAt = (character:GetAttribute("GrabStartedAt") or -1) :: any
	local grabReadyTime = (root:GetAttribute("GrabReadyTime") or 0) :: any
	-- A swing can't be spun round: its aim turns slowly until it is over.
	local swinging = Swing.isSwinging(grabStartedAt, now)
	local aim = (character:GetAttribute("GrabAim") or 0) :: any
	local maxTurn = math.rad(GameConfig.Grab.TurnLimit) * delta
	-- Read here and never from the client, so a modified client gains nothing.
	local role = (player:GetAttribute("Role") or "None") :: any
	local status = (player:GetAttribute("Status") or "Lobby") :: any
	local holding = player:GetAttribute("Holding") == true
	-- A held Student is carried: they neither turn nor walk by themselves.
	local held = status == "Grabbed"
	local look
	if held then
		humanoid.AutoRotate = false
		look = root.CFrame.LookVector
	else
		look = face(player, character, humanoid, root, delta, if swinging then aim else nil, maxTurn)
	end

	local down = CrashState.step(player, character, humanoid, root, role, status, now)
	local allowed = Actions.allowed(role, status) and not down
	Stamina.prepare(character, role)
	local tired = Stamina.isTired(character)
	local inputs = readInputs(player)
	inputs.Blocked = inputs.Blocked or down
	local override = Simulation.directionOverride
	local move = (override and override(player)) or humanoid.MoveDirection
	-- For a moment after letting go, and while throwing, the Chaser can only look round.
	local rooted = now < ((player:GetAttribute("RootedUntil") or 0) :: any)
	-- Nobody runs with a Student in their hands.
	local old = read(character, inputs)
	local chasing = character:GetAttribute("SpottedChase") == true
	local running = allowed
		and not Actions.staysQuiet(old, inputs)
		and not holding
		and not rooted
		and not tired
		and not inputs.Blocked
		and Speed.isRunning(role, chasing, inputs.Sprint == true, move, look)

	local state = Actions.decode(old, inputs, {
		role = role,
		status = status,
		holding = holding,
		running = running,
		now = now,
	})
	write(character, state)

	-- A refused press is forgotten, and doesn't put the next swing off.
	local round = ReplicatedStorage:FindFirstChild("RoundState")
	if
		Actions.has(state.pressed, "Grab")
		and Swing.canStart(now, grabReadyTime, {
			role = role,
			status = status,
			holding = holding,
			playing = round ~= nil and round:GetAttribute("State") == "Playing",
		})
	then
		grabStartedAt = now
		grabReadyTime = now + GameConfig.Grab.Cooldown
		swinging = true
	end
	if swinging then
		aim = math.atan2(-look.X, -look.Z)
	end
	set(character, "GrabAim", aim)
	set(character, "GrabStartedAt", grabStartedAt)
	set(root, "GrabReadyTime", grabReadyTime)

	-- Before the sprint, which it holds, and for a held Student too, so that a grab ends a slide.
	local sliding, low, slideSpeed = SlideState.step(character, humanoid, root, {
		role = role,
		status = status,
		allowed = allowed,
		held = held,
		holding = holding,
		rooted = rooted,
		pressed = Actions.has(state.pressed, "Slide"),
		down = down,
		move = move,
		now = now,
	})

	local wallRunning = WallRunState.step(character, humanoid, root, {
		role = role,
		allowed = allowed,
		held = held,
		holding = holding,
		rooted = rooted,
		sliding = sliding,
		low = low,
		quiet = Actions.has(state.held, "Quiet"),
		jumpPressed = Actions.has(state.pressed, "Jump"),
		move = move,
		look = look,
		now = now,
	})

	local speed, spending = SprintState.step(player, character, humanoid, root, {
		role = role,
		allowed = allowed,
		running = running,
		tired = tired,
		quiet = Actions.has(state.held, "Quiet"),
		sliding = sliding,
		low = low,
		sprintHeld = Actions.has(state.held, "Sprint"),
		wallRunning = wallRunning,
		move = move,
		look = look,
	})
	-- After the sprint, so that a noise changes neither its build-up nor the stamina. She may still be
	-- slowing down from a run that was faster.
	if
		Speed.isDrawnByNoise({
			role = role,
			allowed = allowed,
			chasing = chasing,
			holding = holding,
			quiet = Actions.has(state.held, "Quiet"),
			sliding = sliding,
			low = low,
			wallRunning = wallRunning,
			noiseUntil = (root:GetAttribute("NoiseUntil") or 0) :: any,
			now = now,
		})
	then
		speed = math.max(speed, GameConfig.Chaser.NoiseSpeed)
	end
	-- Outside a round walking stays on, but jumping doesn't.
	humanoid.WalkSpeed = if held or rooted or down then 0 elseif sliding then slideSpeed else speed
	Stamina.step(character, role, spending, now, Authority.STEP)
	humanoid.JumpHeight = if allowed
			and not holding
			and not rooted
			and not low
		then GameConfig.Movement.JumpHeight
		else 0
end

-- Call once on the server and once on each client.
function Simulation.start()
	Authority.bind(step)
end

return Simulation
