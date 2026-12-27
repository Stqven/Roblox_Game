-- Test only. Both sides run this: it moves and jumps each character from test-only input actions, so
-- that no key is needed, and can replace the built-up gain for a test's controls.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Authority = require(Movement:WaitForChild("Authority") :: ModuleScript) :: any
local Simulation = require(Movement:WaitForChild("Simulation") :: ModuleScript) :: any
local SprintState = require(Movement:WaitForChild("SprintState") :: ModuleScript) :: any

local SprintBot = {}

SprintBot.CONTEXT = "SprintBotContext"

-- What the step last decided for each player.
SprintBot.seen = {} :: { [Player]: { yaw: number, sharp: boolean, blocked: boolean } }

local function read(player: Player, name: string): any
	local context = player:FindFirstChild(SprintBot.CONTEXT)
	local action = context and context:FindFirstChild(name)
	return if action and action:IsA("InputAction") then action:GetState() else nil
end

function SprintBot.direction(player: Player): Vector3?
	local value = read(player, "BotMove")
	if typeof(value) ~= "Vector2" or not (value.Magnitude > 0.1 and value.Magnitude < 1.01) then
		return nil
	end
	return Vector3.new(value.X, 0, value.Y)
end

local function move(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or not character:IsDescendantOf(Workspace) then
		return
	end
	local direction = SprintBot.direction(player)
	-- Once more after it ends, so that the character stops.
	if direction or character:GetAttribute("SprintBotMoving") then
		humanoid:Move(direction or Vector3.zero)
		character:SetAttribute("SprintBotMoving", direction ~= nil)
	end
	local state = humanoid:GetState()
	if read(player, "BotJump") == true and state == Enum.HumanoidStateType.Running then
		humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
	end
end

function SprintBot.start()
	Simulation.directionOverride = SprintBot.direction
	SprintState.observer = function(player, decisions)
		SprintBot.seen[player] = decisions
	end
	-- "SprintTestBypass" takes the build-up away on both sides. "SprintTestWrong" is set by a client
	-- on itself alone, to force a difference between the two sides.
	SprintState.gainOverride = function(player: Player, running: boolean): number?
		if RunService:IsClient() and player:GetAttribute("SprintTestWrong") then
			return if running then 0.5 else 0
		end
		if player:GetAttribute("SprintTestBypass") then
			return if running then 1 else 0
		end
		return nil
	end
	-- Before the movement step.
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			move(player)
		end
	end, Enum.StepFrequency.Hz60, 2999)
end

-- For the stamina test: after the movement step, on both sides, calls trySpend when BotSpend goes
-- from 0 to a cost, sent in hundredths. The last cost is kept on the character, so that a replay calls
-- it again.
function SprintBot.startSpending(spent: (player: Player, cost: number, ok: boolean) -> ())
	local Stamina = require(Movement:WaitForChild("Stamina") :: ModuleScript) :: any
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			local character = player.Character
			local value = read(player, "BotSpend")
			if not character or type(value) ~= "number" then
				continue
			end
			local cost = math.round(value * 100)
			if character:GetAttribute("SprintBotSpend") == cost then
				continue
			end
			character:SetAttribute("SprintBotSpend", cost)
			if cost > 0 then
				spent(player, cost, Stamina.trySpend(character, cost))
			end
		end
	end, Enum.StepFrequency.Hz60, 3001)
end

-- One record of this step for a player's character, or nil without one.
function SprintBot.record(player: Player): { [string]: any }?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	local velocity = root.AssemblyLinearVelocity
	local seen = SprintBot.seen[player]
	return {
		k = math.floor(time() / Authority.STEP + 0.5),
		t = time(),
		clock = os.clock(),
		actions = character:GetAttribute("ActionsHeld") or 0,
		status = player:GetAttribute("Status"),
		gain = character:GetAttribute("SprintGain") or 0,
		walk = humanoid.WalkSpeed,
		speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
		state = humanoid:GetState().Name,
		yaw = if seen then seen.yaw else 0,
		sharp = seen ~= nil and seen.sharp,
		blocked = seen ~= nil and seen.blocked,
		stamina = character:GetAttribute("Stamina") or 0,
		tired = character:GetAttribute("StaminaTired") == true,
		position = root.Position,
	}
end

return SprintBot
