-- Gives every character, of every role, the same height, one box that collides for the avatar, and
-- a round, upright, frictionless collision body around it, with a second, low one for lying low.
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
-- Every root also gets the constraint that holds a wall run up: see Movement.WallRunState.
--
-- To lie low, as in a slide, the movement step swaps the colliders: see Movement.LowBody. The low
-- body is in the round body's group, so it meets the same things. The engine's box does not lower,
-- so while low it is put in a group that meets nothing.
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local WallRunState = require(ReplicatedStorage.Shared.Movement.WallRunState)

local BodyService = {}

local COLLIDER_NAME = LowBody.BODY_NAME
local COLLIDER_GROUP = "BodyCollider"
local MAP_GROUP = "Map"
local THROWN_GROUP = "Thrown" -- the limp copies that clients make of a thrown Student
local WORN_GROUP = "ThrownLook" -- what those copies wear, which meets nothing
local SINK_FORCE = 20000 -- enough to hold up the heaviest avatar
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

-- A round, upright, frictionless part that only collides, welded to the root by the caller.
local function newCollider(name: string): Part
	local collider = Instance.new("Part")
	collider.Name = name
	collider.Shape = Enum.PartType.Cylinder
	collider.Transparency = 1
	collider.CastShadow = false
	collider.CanTouch = false
	collider.CanQuery = false
	collider.Massless = true
	collider.RootPriority = -127
	collider.CollisionGroup = COLLIDER_GROUP
	collider.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 1)
	return collider
end

local function weldTo(root: BasePart, collider: BasePart, offset: CFrame): Weld
	local weld = Instance.new("Weld")
	weld.Part0 = root
	weld.Part1 = collider
	weld.C0 = offset
	weld.Parent = collider
	return weld
end

local function addCollider(character: Model, root: BasePart)
	local collider = newCollider(COLLIDER_NAME)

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

	weldTo(root, collider, UPRIGHT)

	character.ChildAdded:Connect(watch)
	for _, child in character:GetChildren() do
		watch(child)
	end

	collider.Parent = character
end

-- The low body, at its own height above the floor. It starts off.
local function addSlideCollider(character: Model, root: BasePart, humanoid: Humanoid)
	local collider = newCollider(LowBody.SLIDE_NAME)
	collider.CanCollide = false
	collider.Size = Vector3.new(LowBody.TOP - LowBody.BOTTOM, GameConfig.Body.Diameter, GameConfig.Body.Diameter)
	local weld = weldTo(root, collider, UPRIGHT)

	local function fit()
		local middle = LowBody.middle(humanoid, root).Y - root.Position.Y
		weld.C0 = CFrame.new(0, middle, 0) * UPRIGHT
	end
	fit()
	collider.CFrame = root.CFrame * weld.C0
	root:GetPropertyChangedSignal("Size"):Connect(fit)
	humanoid:GetPropertyChangedSignal("HipHeight"):Connect(fit)

	collider.Parent = character
end

-- Holds the fall of a wall run to its sink speed. The movement step turns it on, on both sides.
local function addWallRunSink(root: BasePart)
	local attachment = Instance.new("Attachment")
	attachment.Name = "WallRunAttachment"
	attachment.Parent = root

	local sink = Instance.new("LinearVelocity")
	sink.Name = WallRunState.SINK_NAME
	sink.Attachment0 = attachment
	sink.RelativeTo = Enum.ActuatorRelativeTo.World
	-- Up and down only, so that the humanoid still steers across.
	sink.VelocityConstraintMode = Enum.VelocityConstraintMode.Line
	sink.LineDirection = Vector3.yAxis
	sink.LineVelocity = -GameConfig.Wall.SinkSpeed
	sink.ForceLimitsEnabled = true
	sink.MaxForce = SINK_FORCE
	sink.Enabled = false
	sink.Parent = root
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
	addWallRunSink(root)
	if humanoid and humanoid:IsA("Humanoid") then
		addSlideCollider(character, root, humanoid)
	end

	-- Death breaks the weld, and a loose collider would be left behind.
	if humanoid and humanoid:IsA("Humanoid") then
		local function remove()
			for _, name in { COLLIDER_NAME, LowBody.SLIDE_NAME } do
				local collider = character:FindFirstChild(name)
				if collider then
					collider:Destroy()
				end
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
	PhysicsService:RegisterCollisionGroup(LowBody.GROUP)
	for _, group in { "Default", COLLIDER_GROUP, MAP_GROUP, THROWN_GROUP, WORN_GROUP, LowBody.GROUP } do
		PhysicsService:CollisionGroupSetCollidable(LowBody.GROUP, group, false)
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
