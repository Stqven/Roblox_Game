-- The local player's first-person view. It moves the camera's position and rolls it a little, but never
-- turns the way it looks, which the server reads as the way the player faces. Only GrabEffects limits
-- that turning, during the Chaser's swing. WallRunEffects adds the lean of a wall run. It also shows the player's own arms and legs,
-- without the head and torso, and turns off the Backpack and, during a round, the Reset button.
-- SprintFeel adds the bob and the wider view of a sprint. While the body lies low the view drops
-- with it, with reduced motion too. In the pause after a cancelled slide the view rises with the pause,
-- and is level as it ends.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local Slide = require(ReplicatedStorage.Shared.Movement.Slide)
local SlideState = require(ReplicatedStorage.Shared.Movement.SlideState)
local BodyAnimator = require(script.Parent.BodyAnimator)
local CrashView = require(script.Parent.Parent.CrashView)
local SprintFeel = require(script.Parent.Parent.SprintFeel)
local ViewGlide = require(script.Parent.Parent.ViewGlide)

local ViewController = {}

local WALL_GAP = 0.3 -- studs kept between the view and the map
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

-- For SpectateController: another player's body as that player sees it, and whole again.
ViewController.showAsOwn = showBody

function ViewController.showWhole(character: Model)
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			(instance :: any).LocalTransparencyModifier = 0
		end
	end
end

-- The height of the floor under the body, from its size and not from its animated head.
ViewController.floorHeight = LowBody.floorHeight

-- How high the eyes may be, from the low height up to the wanted one: below anything overhead, so
-- that the view never passes through the top of a gap on its way down or up.
local function underCeiling(floor: number, root: BasePart, height: number): number
	local low = GameConfig.View.SlideEyeHeight
	local map = Workspace:FindFirstChild("Map")
	if not map or height <= low then
		return height
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	local from = Vector3.new(root.Position.X, floor + low, root.Position.Z)
	local hit = Workspace:Spherecast(from, WALL_GAP, Vector3.new(0, height - low, 0), params)
	return if hit then low + hit.Distance else height
end
ViewController.underCeiling = underCeiling

-- Where the eyes are: a height above that floor, the same for every avatar. eased is that height on
-- its way between standing and lying low.
local function eyePosition(humanoid: Humanoid, root: BasePart, eased: number): Vector3
	local floor = ViewController.floorHeight(humanoid, root)
	local height = eased
	if height < GameConfig.View.StandEyeHeight then
		height = underCeiling(floor, root, height)
	end
	return Vector3.new(root.Position.X, floor + height, root.Position.Z)
end

local function easeHeight(height: number, wanted: number, delta: number): number
	local view = GameConfig.View
	local most = (view.StandEyeHeight - view.SlideEyeHeight) / view.EyeMoveTime * delta
	return height + math.clamp(wanted - height, -most, most)
end

-- The eye height on its way, and the pause after a cancelled slide that it is following, if any.
type Rise = { height: number, startedAt: number?, met: boolean }

local function newRise(): Rise
	return { height = GameConfig.View.StandEyeHeight, startedAt = nil, met = false }
end

-- In the pause the height goes by the pause's own clock, so that the view is level on the first step
-- after it. It eases until it first meets that, so that a very short slide doesn't make it jump.
local function stepRise(rise: Rise, character: Model, delta: number)
	local view = GameConfig.View
	local startedAt = SlideState.standUpStartedAt(character)
	if startedAt then
		if rise.startedAt ~= startedAt then
			rise.startedAt, rise.met = startedAt, false
		end
		local share = Slide.standShare(startedAt, time())
		local wanted = view.SlideEyeHeight + (view.StandEyeHeight - view.SlideEyeHeight) * share
		if not rise.met then
			rise.height = easeHeight(rise.height, wanted, delta)
			rise.met = math.abs(rise.height - wanted) < 1e-3
		else
			rise.height = wanted
		end
		return
	end
	local pause = rise.startedAt
	rise.startedAt = nil
	-- A pause that was cut short, by a grab for one, eases as anything else does.
	if pause and Slide.isStoodUp(pause, time()) and not LowBody.isLow(character) then
		rise.height = view.StandEyeHeight
	else
		rise.height = easeHeight(rise.height, LowBody.eyeHeight(character), delta)
	end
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
	bob: Vector2,
	roll: number,
	height: number,
	delta: number
)
	local eye = eyePosition(humanoid, root, height)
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

	local swing = camera.CFrame.RightVector * bob.X + Vector3.new(0, bob.Y, 0)
	-- The bob is added here, so that the glide never takes it for a movement of the body.
	local move = beforeWall(eye, eye + push + offset + swing) - camera.CFrame.Position
	camera.CFrame += move
	-- Moved together, so Roblox's camera still measures first-person distance.
	camera.Focus += move
	-- The server reads the way a player faces from the look vector, which no roll turns. Looking almost
	-- straight up or down it reads the right vector instead, which a roll would turn, so the roll fades out
	-- towards there. Roblox's camera starts from the look vector, so no roll adds up.
	camera.CFrame *= CFrame.Angles(0, 0, roll * math.max(0, 1 - 2 * math.abs(look.Y)))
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
	local rise = newRise()

	-- After Roblox's camera has placed the view.
	RunService:BindToRenderStep("FirstPersonView", Enum.RenderPriority.Camera.Value + 1, function(delta: number)
		local character = player.Character
		if character ~= lastCharacter then
			lastCharacter = character
			glide = ViewGlide.new()
			rise = newRise()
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
			local phase = BodyAnimator.phase(character)
			local bob, roll = SprintFeel.step(feel, player:GetAttribute("Role"), camera, humanoid, root, phase, delta)
			local act, elapsed = BodyAnimator.acting(character)
			if act == "Throw" then
				bob, roll = SprintFeel.throw(elapsed)
			end
			local fallen, shake = CrashView.step(character, humanoid, root, rise.height, delta)
			if fallen then
				-- A crash takes over from the pause.
				rise.height, rise.startedAt = fallen, nil
				bob, roll = shake, 0
			else
				stepRise(rise, character, delta)
			end
			moveCamera(camera, humanoid, root, glide, bob, roll, rise.height, delta)
		else
			SprintFeel.reset(feel)
		end
	end)
end

return ViewController
