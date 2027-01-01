-- What VisionService and SightingService both need to look from one character at another: whether it
-- is there to look, where its eyes are and what there is of it to see.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local VisionRules = require(script.Parent.VisionRules)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)

local Sight = {}

-- The player's character, root and humanoid, or nothing without a living body in the world.
function Sight.living(player: Player): (Model?, BasePart?, Humanoid?)
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil, nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil, nil
	end
	return character, root, humanoid
end

function Sight.eye(character: Model, humanoid: Humanoid, root: BasePart): Vector3
	local floor = LowBody.floorHeight(humanoid, root)
	return Vector3.new(root.Position.X, floor + LowBody.eyeHeight(character), root.Position.Z)
end

local function positionOf(character: Model, name: string): Vector3?
	local part = character:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part.Position else nil
end

function Sight.target(character: Model, humanoid: Humanoid, root: BasePart): VisionRules.Target
	local position = root.Position
	local target = {
		root = position,
		head = positionOf(character, "Head") or position,
		chest = positionOf(character, "UpperTorso") or positionOf(character, "Torso") or position,
	}
	-- A body lying low is looked for close to the floor, whatever its animation does.
	if LowBody.isLow(character) then
		local height = LowBody.floorHeight(humanoid, root) + GameConfig.View.SlideEyeHeight
		target.head = Vector3.new(position.X, height, position.Z)
		target.chest = target.head
	end
	return target
end

return Sight
