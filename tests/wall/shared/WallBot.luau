-- Test only. Both sides run this. While a player has the WallTestStamina attribute and isn't running
-- a wall, their stamina is held at that value just before each movement step, and in a run at the
-- value of WallTestRunStamina, if they have it. After each step it
-- records the players it is told to, by the step's number, keeping the first it sees: on a client
-- that is the prediction, before any correction.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)
local Authority = require(ReplicatedStorage:WaitForChild("Shared").Movement.Authority)

local WallBot = {}

local logs: { [Player]: { [number]: { [string]: any } } } = {}

function WallBot.key(now: number): number
	return math.floor(now / Authority.STEP + 0.5)
end

-- How high the highest part of the character that collides reaches.
local function topOf(character: Model): number
	local top = -math.huge
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") and part.CanCollide then
			local frame, size = part.CFrame, part.Size
			local half = math.abs(frame.RightVector.Y) * size.X
				+ math.abs(frame.UpVector.Y) * size.Y
				+ math.abs(frame.LookVector.Y) * size.Z
			top = math.max(top, part.Position.Y + half / 2)
		end
	end
	return top
end

local function entry(player: Player): { [string]: any }?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return nil
	end
	local sink = root:FindFirstChild("WallRunSink") :: any
	local velocity = root.AssemblyLinearVelocity
	local used = 0
	for index = 1, 3 do
		local key = character:GetAttribute(`WallUsed{index}`)
		used += if typeof(key) == "Vector3" and key ~= Vector3.zero then 1 else 0
	end
	local head = character:FindFirstChild("Head")
	local pressed = character:GetAttribute("ActionsPressed")
	return {
		t = time(),
		jumps = root:GetAttribute("WallJumps") or 0,
		launch = root:GetAttribute("WallLaunch") or Vector3.zero,
		jumpPressed = type(pressed) == "number" and Actions.has(pressed, "Jump"),
		top = topOf(character),
		gain = character:GetAttribute("SprintGain") or 0,
		head = if head and head:IsA("BasePart") then head.Position.Y + head.Size.Y / 2 else nil,
		position = root.Position,
		speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
		fall = -velocity.Y,
		state = humanoid:GetState().Name,
		running = character:GetAttribute("WallRunning") == true,
		startedAt = character:GetAttribute("WallRunStartedAt"),
		side = character:GetAttribute("WallRunSide"),
		closed = character:GetAttribute("WallClosed") == true,
		used = used,
		stamina = character:GetAttribute("Stamina"),
		refusedAt = character:GetAttribute("StaminaRefusedAt"),
		walk = humanoid.WalkSpeed,
		sink = sink ~= nil and sink.Enabled,
		yaw = Authority.viewYaw(player),
		pitch = Authority.viewPitch(player),
		health = humanoid.Health,
	}
end

function WallBot.record(player: Player)
	logs[player] = {}
end

-- The records since record, in order, each with its step number.
function WallBot.take(player: Player): { { [string]: any } }
	local log = logs[player] or {}
	logs[player] = nil
	local list = {}
	for key, value in log do
		value.key = key
		table.insert(list, value)
	end
	table.sort(list, function(a, b)
		return a.key < b.key
	end)
	return list
end

function WallBot.start()
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			local character = player.Character
			local running = character ~= nil and character:GetAttribute("WallRunning") == true
			local value = player:GetAttribute(if running then "WallTestRunStamina" else "WallTestStamina")
			if character and type(value) == "number" then
				character:SetAttribute("Stamina", value)
				character:SetAttribute("StaminaTired", false)
			end
		end
	end, Enum.StepFrequency.Hz60, 2998)
	-- After the movement step.
	RunService:BindToAnimation(function()
		local key = WallBot.key(time())
		for player, log in logs do
			if not log[key] then
				log[key] = entry(player)
			end
		end
	end, Enum.StepFrequency.Hz60, 3002)
end

return WallBot
