-- Gives every character, of every role, the same height, one box that collides for the avatar, and
-- a round, upright, frictionless collision body around it.
-- A character otherwise collides as a box, and a wall corner that meets its flat front stops it
-- dead. A round body is pushed sideways instead. It doesn't help when the middle of the body is
-- already past the corner, so the map still slopes the piers beside doors.
--
-- The round body is wider than what else collides, so it meets the map first and that is left
-- alone. With the engine's box in use it has one width for everyone. If the avatar rules could not
-- be applied, it is fitted around the body parts instead.
-- It collides with Workspace.Map and other colliders only: raycasts and spatial queries in the
-- Default group pass through it and find the character's own parts. Anything solid that a player
-- should slide around has to be in Workspace.Map.
--
-- To lie low, for example in a slide, call BodyService.setSolid(character, false), and pass true
-- once the character can stand again. It doesn't cover the engine's box, which lowers with the
-- body and may not clear Slide.GapHeight: the slide must deal with that.
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local BodyService = {}

local COLLIDER_NAME = "BodyCollider"
local COLLIDER_GROUP = "BodyCollider"
local MAP_GROUP = "Map"
local THROWN_GROUP = "Thrown" -- the limp copies that clients make of a thrown Student
local WORN_GROUP = "ThrownLook" -- what those copies wear, which meets nothing
-- The parts of an R6 or R15 character that can collide.
local BODY_PARTS = { "HumanoidRootPart", "UpperTorso", "LowerTorso", "Torso", "Head" }

-- A cylinder's axis is its X axis, so this stands it upright.
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)

-- While the engine's box collides for the avatar, everyone has the same width. Otherwise wide
-- enough to go around every body part, so large avatars don't stick out of it.
local function widthFor(character: Model): number
	local width = GameConfig.Body.Diameter
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.UsesAvatarCollider then
		return width
	end
	for _, name in BODY_PARTS do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			local across = Vector2.new(part.Size.X, part.Size.Z).Magnitude
			width = math.max(width, across + GameConfig.Body.Clearance)
		end
	end
	return width
end

local function addCollider(character: Model, root: BasePart)
	local collider = Instance.new("Part")
	collider.Name = COLLIDER_NAME
	collider.Shape = Enum.PartType.Cylinder
	collider.Transparency = 1
	collider.CastShadow = false
	collider.CanTouch = false
	collider.CanQuery = false
	collider.Massless = true
	collider.RootPriority = -127
	collider.CollisionGroup = COLLIDER_GROUP
	collider.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 1)

	-- As tall as the root part, so standing, stepping and ducking under things don't change.
	local function fit()
		local width = widthFor(character)
		collider.Size = Vector3.new(root.Size.Y, width, width)
	end

	local function watch(child: Instance)
		if child:IsA("BasePart") and table.find(BODY_PARTS, child.Name) then
			child:GetPropertyChangedSignal("Size"):Connect(fit)
			fit()
		end
	end

	fit()
	collider.CFrame = root.CFrame * UPRIGHT

	local weld = Instance.new("Weld")
	weld.Part0 = root
	weld.Part1 = collider
	weld.C0 = UPRIGHT
	weld.Parent = collider

	character.ChildAdded:Connect(watch)
	for _, child in character:GetChildren() do
		watch(child)
	end

	collider.Parent = character
end

local function avatarRules()
	local body = GameConfig.Body
	return {
		AvatarRules = {
			AvatarBodyRules = {
				ScaleMode = Enum.AvatarSettingsScaleMode.CustomScale,
				CustomWorldHeight = NumberRange.new(body.Height),
			},
			AvatarCollisionRules = {
				CollisionMode = Enum.AvatarSettingsCollisionMode.SingleCollider,
				SingleColliderSize = Vector3.new(body.BoxWidth, body.BoxHeight, body.BoxDepth),
			},
		},
	}
end

-- Yields. Tries twice, then leaves the avatar as it is, which widthFor allows for.
local function applyRules(player: Player, character: Model, humanoid: Humanoid)
	-- Rules applied before the avatar has arrived would be overwritten by it.
	local deadline = os.clock() + GameConfig.Spawn.LoadTimeout
	while not player:HasAppearanceLoaded() and os.clock() < deadline do
		task.wait()
	end

	local problem
	for _ = 1, 2 do
		if not character.Parent then
			return
		end
		local ok, err = pcall(function()
			humanoid:ApplyAvatarRulesAsync(avatarRules())
		end)
		if ok then
			return
		end
		problem = err
		task.wait(1)
	end
	warn(`Could not apply the avatar rules to {character.Name}: {problem}`)
end

local function onCharacterAdded(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", GameConfig.Spawn.LoadTimeout)
	if not root or not root:IsA("BasePart") then
		if character.Parent then
			warn(`{character.Name} has no HumanoidRootPart, so it has no round collision body`)
		end
		return
	end
	local humanoid = character:WaitForChild("Humanoid", GameConfig.Spawn.LoadTimeout)
	if humanoid and humanoid:IsA("Humanoid") then
		applyRules(player, character, humanoid)
	end
	if not character.Parent or character:FindFirstChild(COLLIDER_NAME) then
		return
	end

	addCollider(character, root)

	-- Death breaks the weld, and a loose collider would be left behind.
	if humanoid and humanoid:IsA("Humanoid") then
		local function remove()
			local collider = character:FindFirstChild(COLLIDER_NAME)
			if collider then
				collider:Destroy()
			end
		end
		humanoid.Died:Connect(remove)
		if humanoid.Health <= 0 then
			remove()
		end
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

local function joinMapGroup(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = MAP_GROUP
	end
end

-- Turns a character's round body off or back on. Does nothing if it has none.
function BodyService.setSolid(character: Model, solid: boolean)
	local collider = character:FindFirstChild(COLLIDER_NAME)
	if collider and collider:IsA("BasePart") then
		collider.CanCollide = solid
	end
end

function BodyService.start()
	PhysicsService:RegisterCollisionGroup(COLLIDER_GROUP)
	PhysicsService:RegisterCollisionGroup(MAP_GROUP)
	PhysicsService:CollisionGroupSetCollidable(COLLIDER_GROUP, "Default", false)
	PhysicsService:RegisterCollisionGroup(THROWN_GROUP)
	PhysicsService:CollisionGroupSetCollidable(THROWN_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(THROWN_GROUP, COLLIDER_GROUP, false)
	PhysicsService:RegisterCollisionGroup(WORN_GROUP)
	for _, group in { "Default", COLLIDER_GROUP, MAP_GROUP, THROWN_GROUP, WORN_GROUP } do
		PhysicsService:CollisionGroupSetCollidable(WORN_GROUP, group, false)
	end

	local map = Workspace:FindFirstChild("Map")
	if map then
		map.DescendantAdded:Connect(joinMapGroup)
		for _, instance in map:GetDescendants() do
			joinMapGroup(instance)
		end
	else
		warn("There is no Workspace.Map, so round collision bodies will not collide with anything")
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return BodyService
