-- The body while it lies low, as in a slide or after a crash. The root and HipHeight stay where they
-- are, and the colliders are swapped: the round body and the engine's avatar box stop colliding, and a
-- low round body, which BodyService adds, takes over. Heights are studs above the floor.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knockdown = require(script.Parent.Knockdown)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local LowBody = {}

LowBody.BODY_NAME = "BodyCollider"
LowBody.SLIDE_NAME = "SlideCollider"
LowBody.BOX_NAME = "CollisionPart" -- the engine's
LowBody.GROUP = "Lowered" -- meets nothing
-- The low body spans these, above steps and below the gap.
LowBody.BOTTOM = 1.4
LowBody.TOP = GameConfig.Slide.GapHeight - 0.2

local R6_LEG = 2 -- studs, the height of an R6 leg, which HipHeight leaves out

-- The height of the floor under the body, from its size and not from its animated head.
function LowBody.floorHeight(humanoid: Humanoid, root: BasePart): number
	local hip = if humanoid.RigType == Enum.HumanoidRigType.R6 then R6_LEG else humanoid.HipHeight
	return root.Position.Y - root.Size.Y / 2 - hip
end

-- A point in the middle of the low body, to cast from.
function LowBody.middle(humanoid: Humanoid, root: BasePart): Vector3
	local height = LowBody.floorHeight(humanoid, root) + (LowBody.BOTTOM + LowBody.TOP) / 2
	return Vector3.new(root.Position.X, height, root.Position.Z)
end

function LowBody.isLow(character: Model): boolean
	return character:GetAttribute("SlideLow") == true
end

-- How high above the floor the eyes are.
function LowBody.eyeHeight(character: Model): number
	if Knockdown.isDown(character) then
		return GameConfig.View.GroundEyeHeight
	end
	return if LowBody.isLow(character) then GameConfig.View.SlideEyeHeight else GameConfig.View.StandEyeHeight
end

local function collide(part: BasePart, on: boolean)
	if part.CanCollide ~= on then
		part.CanCollide = on
	end
end

-- Swaps the colliders. Does nothing without both round bodies, as the box alone is then all that
-- meets the map.
function LowBody.set(character: Model, low: boolean)
	local body = character:FindFirstChild(LowBody.BODY_NAME)
	local slide = character:FindFirstChild(LowBody.SLIDE_NAME)
	if not body or not slide or not body:IsA("BasePart") or not slide:IsA("BasePart") then
		return
	end
	collide(body, not low)
	collide(slide, low)

	local box = character:FindFirstChild(LowBody.BOX_NAME)
	if not box or not box:IsA("BasePart") then
		return
	end
	-- The box's own group, kept while it has ours.
	local own = character:GetAttribute("SlideBoxGroup")
	if box.CollisionGroup ~= LowBody.GROUP then
		own = box.CollisionGroup
		if character:GetAttribute("SlideBoxGroup") ~= own then
			character:SetAttribute("SlideBoxGroup", own)
		end
	end
	local group = if low then LowBody.GROUP else (own or "Default") :: any
	if box.CollisionGroup ~= group then
		box.CollisionGroup = group
	end
end

-- Whether there is room in the map to stand up from lying low.
function LowBody.canStand(humanoid: Humanoid, root: BasePart): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return true
	end
	local radius = GameConfig.Body.Diameter / 2 - 0.05
	local floor = LowBody.floorHeight(humanoid, root)
	-- From inside the low body, so that the cast doesn't start in what is overhead.
	local from = Vector3.new(root.Position.X, floor + LowBody.TOP - radius, root.Position.Z)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	params.RespectCanCollide = true
	local up = Vector3.new(0, GameConfig.Body.Height - LowBody.TOP, 0)
	return Workspace:Spherecast(from, radius, up, params) == nil
end

return LowBody
