-- One movement step for one character, run by both sides from the same code. It runs inside the
-- engine's simulation, so it must not yield, and may write only what the simulation allows.
local Workspace = game:GetService("Workspace")

local Authority = require(script.Parent.Authority)

local Simulation = {}

local TURN_TOLERANCE = 0.001 -- radians

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

-- Turns the body to where the view faces, so that the server agrees about where a player looks.
local function face(player: Player, humanoid: Humanoid, root: BasePart)
	humanoid.AutoRotate = false
	local yaw = Authority.viewYaw(player)
	-- NaN is the one value that does not equal itself.
	if not yaw or yaw ~= yaw or math.abs(yaw) == math.huge then
		return
	end
	local difference = yaw - yawOf(root.CFrame)
	if math.abs(math.atan2(math.sin(difference), math.cos(difference))) > TURN_TOLERANCE then
		root.CFrame = CFrame.new(root.CFrame.Position) * CFrame.Angles(0, yaw, 0)
	end
end

local function step(player: Player, _delta: number)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end

	face(player, humanoid, root)
end

-- Call once on the server and once on each client.
function Simulation.start()
	Authority.bind(step)
end

return Simulation
