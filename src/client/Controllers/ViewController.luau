-- The local player's first-person view. It moves the camera's position only, never its turning,
-- which the server reads as the way the player faces. Only GrabEffects limits the turning, during
-- the Chaser's swing. It also shows the player's own arms and legs,
-- without the head and torso, and turns off the Backpack and, during a round, the Reset button.
-- SprintFeel adds the bob and the wider view of a sprint.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local SprintFeel = require(script.Parent.Parent.SprintFeel)
local ViewGlide = require(script.Parent.Parent.ViewGlide)

local ViewController = {}

local WALL_GAP = 0.3 -- studs kept between the view and the map
local R6_LEG = 2 -- studs, the height of an R6 leg, which HipHeight leaves out
local RETRY = 0.5 -- s between tries to set the Reset button

-- Body parts the player doesn't see of themselves: from the eyes, a deep torso hides the legs. The
-- arms and legs stay. Others see the whole body, because this is set on the player's own client.
local HIDDEN_PARTS = { "Head", "UpperTorso", "LowerTorso", "Torso" }

-- Accessories that are worn on the legs, so they stay whatever they are fixed to.
local LEG_ACCESSORIES = {
	Enum.AccessoryType.Pants,
	Enum.AccessoryType.Shorts,
	Enum.AccessoryType.DressSkirt,
	Enum.AccessoryType.LeftShoe,
	Enum.AccessoryType.RightShoe,
}

-- Accessories worn on the head or torso.
local HIDDEN_ACCESSORIES = {
	Enum.AccessoryType.Hat,
	Enum.AccessoryType.Hair,
	Enum.AccessoryType.Face,
	Enum.AccessoryType.Neck,
	Enum.AccessoryType.Shoulder,
	Enum.AccessoryType.Eyebrow,
	Enum.AccessoryType.Eyelash,
	Enum.AccessoryType.Front,
	Enum.AccessoryType.Back,
	Enum.AccessoryType.Waist,
	Enum.AccessoryType.Shirt,
	Enum.AccessoryType.TShirt,
	Enum.AccessoryType.Sweater,
	Enum.AccessoryType.Jacket,
}

-- Whether an instance in the character belongs to the player's head or torso.
local function isHidden(character: Model, instance: Instance): boolean
	local current: Instance = instance
	while current.Parent and current.Parent ~= character do
		current = current.Parent
	end
	if table.find(HIDDEN_PARTS, current.Name) then
		return true
	end
	if not current:IsA("Accessory") or table.find(LEG_ACCESSORIES, current.AccessoryType) then
		return false
	end
	if table.find(HIDDEN_ACCESSORIES, current.AccessoryType) then
		return true
	end
	-- Older accessories have no type: go by the part they are fixed to.
	local handle = current:FindFirstChild("Handle")
	local attachment = handle and handle:FindFirstChildOfClass("Attachment")
	if not attachment then
		return false
	end
	for _, name in HIDDEN_PARTS do
		local part = character:FindFirstChild(name)
		if part and part:FindFirstChild(attachment.Name) then
			return true
		end
	end
	return false
end

-- Set every frame, because Roblox's own first person hides the whole body.
local function showBody(character: Model)
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			local part = instance :: any
			part.LocalTransparencyModifier = if isHidden(character, instance) then 1 else 0
		end
	end
end

-- The height of the floor under the body, from its size and not from its animated head.
function ViewController.floorHeight(humanoid: Humanoid, root: BasePart): number
	local hip = if humanoid.RigType == Enum.HumanoidRigType.R6 then R6_LEG else humanoid.HipHeight
	return root.Position.Y - root.Size.Y / 2 - hip
end

-- Where the eyes are: a fixed height above that floor, the same for every avatar.
local function eyePosition(humanoid: Humanoid, root: BasePart): Vector3
	local height = ViewController.floorHeight(humanoid, root) + GameConfig.View.StandEyeHeight
	return Vector3.new(root.Position.X, height, root.Position.Z)
end

-- The view, stopped short of any wall between it and the middle of the body.
local function beforeWall(eye: Vector3, view: Vector3): Vector3
	local map = Workspace:FindFirstChild("Map")
	local direction = view - eye
	if not map or direction.Magnitude < 0.01 then
		return view
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	local hit = Workspace:Spherecast(eye, WALL_GAP, direction, params)
	return if hit then eye + direction.Unit * hit.Distance else view
end

local function moveCamera(
	camera: Camera,
	humanoid: Humanoid,
	root: BasePart,
	glide: ViewGlide.Glide,
	bob: Vector3,
	delta: number
)
	local eye = eyePosition(humanoid, root)
	local offset = ViewGlide.step(glide, {
		position = root.Position,
		velocity = root.AssemblyLinearVelocity,
		simTime = time(),
	}, delta)

	-- Forward a little when looking down, so the view is over the chest and not inside it.
	local look = camera.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	local push = if flat.Magnitude > 0.001
		then flat.Unit * GameConfig.View.LookDownPush * math.max(0, -look.Y)
		else Vector3.zero

	-- The bob is added here, so that the glide never takes it for a movement of the body.
	local move = beforeWall(eye, eye + push + offset + bob) - camera.CFrame.Position
	camera.CFrame += move
	-- Moved together, so Roblox's camera still measures first-person distance.
	camera.Focus += move
end

local function keepResetButton(player: Player)
	local running = false
	local function apply()
		if running then
			return
		end
		running = true
		-- The button isn't ready to be set for a short while after joining.
		while true do
			local status = player:GetAttribute("Status")
			local allowed = status ~= "Alive" and status ~= "Grabbed"
			local ok = pcall(function()
				StarterGui:SetCore("ResetButtonCallback", allowed)
			end)
			if ok and status == player:GetAttribute("Status") then
				break
			end
			task.wait(RETRY)
		end
		running = false
	end
	player:GetAttributeChangedSignal("Status"):Connect(apply)
	task.spawn(apply)
end

function ViewController.start()
	local player = Players.LocalPlayer
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	keepResetButton(player)

	local glide = ViewGlide.new()
	local feel = SprintFeel.new()
	local lastCharacter: Model? = nil

	-- After Roblox's camera has placed the view.
	RunService:BindToRenderStep("FirstPersonView", Enum.RenderPriority.Camera.Value + 1, function(delta: number)
		local character = player.Character
		if character ~= lastCharacter then
			lastCharacter = character
			glide = ViewGlide.new()
			SprintFeel.reset(feel)
			feel = SprintFeel.new()
		end
		if not character then
			return
		end
		local camera = Workspace.CurrentCamera
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		showBody(character)
		if not camera or not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
			SprintFeel.reset(feel)
			return
		end
		-- A camera that something else is using, to spectate for example, is left alone.
		if camera.CameraType == Enum.CameraType.Custom and camera.CameraSubject == humanoid then
			local bob = SprintFeel.step(feel, player:GetAttribute("Role"), camera, humanoid, root, delta)
			moveCamera(camera, humanoid, root, glide, bob, delta)
		else
			SprintFeel.reset(feel)
		end
	end)
end

return ViewController
