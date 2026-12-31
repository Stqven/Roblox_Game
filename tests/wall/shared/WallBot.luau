-- Test only. Both sides run this. While a player has the WallTestStamina attribute and isn't running
-- a wall, their stamina is held at that value just before each movement step. After each step it
-- records the players it is told to, by the step's number, keeping the first it sees: on a client
-- that is the prediction, before any correction.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Authority = require(ReplicatedStorage:WaitForChild("Shared").Movement.Authority)

local WallBot = {}

local logs: { [Player]: { [number]: { [string]: any } } } = {}

function WallBot.key(now: number): number
	return math.floor(now / Authority.STEP + 0.5)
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
	return {
		t = time(),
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
			local value = player:GetAttribute("WallTestStamina")
			if character and type(value) == "number" and character:GetAttribute("WallRunning") ~= true then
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
