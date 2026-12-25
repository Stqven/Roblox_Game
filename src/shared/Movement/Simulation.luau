-- One movement step for one character, run by both sides from the same code. It runs inside the
-- engine's simulation, so it must not yield, and may write only what the simulation allows.
local Workspace = game:GetService("Workspace")

local GameConfig = require(script.Parent.Parent.GameConfig)
local Authority = require(script.Parent.Authority)

local Simulation = {}

local TURN_TOLERANCE = 0.001 -- radians
local REACHED = math.rad(10) -- this close, the view has been turned to where the body was placed

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function apart(a: number, b: number): number
	return math.abs(math.atan2(math.sin(a - b), math.cos(a - b)))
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

-- Turns the body to where the view faces, so that the server agrees about where a player looks.
local function face(player: Player, character: Model, humanoid: Humanoid, root: BasePart, delta: number)
	humanoid.AutoRotate = false
	local viewYaw = Authority.viewYaw(player)
	local yaw = spawnYaw(character, root, viewYaw, delta) or viewYaw
	-- NaN is the one value that does not equal itself.
	if not yaw or yaw ~= yaw or math.abs(yaw) == math.huge then
		return
	end
	if apart(yaw, yawOf(root.CFrame)) > TURN_TOLERANCE then
		root.CFrame = CFrame.new(root.CFrame.Position) * CFrame.Angles(0, yaw, 0)
	end
end

local function step(player: Player, delta: number)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end

	face(player, character, humanoid, root, delta)
end

-- Call once on the server and once on each client.
function Simulation.start()
	Authority.bind(step)
end

return Simulation
