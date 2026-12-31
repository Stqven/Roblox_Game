-- Shows lost items to Students: writes each item's number and symbol above it, and shows the one the
-- local player carries at the lower right of their view, held in a hand. It is a picture only. The
-- number comes from TaskController's places, which the Chaser never gets, so her screen shows
-- blank cards. It reads the camera and never moves it.
-- It also keeps the prompts at the lockers from hiding the numbers on their plates.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TaskController = require(script.Parent.TaskController)
local HeldItemPlace = require(script.Parent.Parent.HeldItemPlace)
local PromptPlace = require(script.Parent.Parent.PromptPlace)
local LostItem = require(ReplicatedStorage.Shared.LostItem)
local TaskTypes = require(ReplicatedStorage.Shared.TaskTypes)

local LostItemView = {}

local INK = Color3.fromRGB(20, 20, 20)
local PAPER = Color3.fromRGB(245, 245, 240)
local LABEL_DISTANCE = 60 -- studs from which a label shows
-- Turns the item's front to the camera.
local FACING = CFrame.Angles(0, math.pi, 0)

type Held = { taskId: number, model: Model, scale: number }
local held: Held? = nil

local function newText(parent: Instance, clue: TaskTypes.Clue): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = "Number"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = PAPER
	label.BorderSizePixel = 0
	label.TextColor3 = INK
	label.TextScaled = true
	label.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
	-- As on the locker's plate.
	label.Text = `{clue.number} {clue.symbol}`
	label.Parent = parent
	return label
end

-- The label over an item in the world, readable from every side but not through walls.
local function addLabel(body: BasePart, clue: TaskTypes.Clue): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromScale(1.5, 0.6)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 1.1, 0)
	gui.MaxDistance = LABEL_DISTANCE
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	newText(gui, clue)
	gui.Parent = body
	return gui
end

local function labelItems(made: Instance, carried: number?)
	for _, place in TaskController.getPlaces() do
		local folder = place.clue and made:FindFirstChild(tostring(place.id))
		local model = folder and folder:FindFirstChild("Item")
		local body = model and model:FindFirstChild("Body")
		if not place.clue or not model or not body or not body:IsA("BasePart") then
			continue
		end
		local label = body:FindFirstChild("Label") :: BillboardGui?
		local shown = label or addLabel(body, place.clue)
		local mine = place.id == carried
		shown.Enabled = not mine
		-- The carrier sees the one in their view instead.
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = if mine then 1 else 0
			end
		end
	end
end

local function drop()
	if held then
		held.model:Destroy()
		held = nil
	end
end

local function handColour(character: Model): Color3
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	return if hand and hand:IsA("BasePart") then hand.Color else Color3.fromRGB(163, 162, 165)
end

local function newHeld(taskId: number, kind: string, clue: TaskTypes.Clue, character: Model): Held
	local model = LostItem.build(kind)
	model.Name = "HeldItem"
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(440, 248)
	gui.LightInfluence = 0
	newText(gui, clue)
	gui.Parent = model:FindFirstChild("Tag")

	-- Fingers over the lower corner, below the card, and an arm that goes down out of view. The model's
	-- front faces the camera, so its -X is on the right of the screen.
	local size = LostItem.SIZE
	local colour = handColour(character)
	local hand =
		LostItem.addPart(model, "Hand", Vector3.new(0.34, 0.36, 0.08), CFrame.new(-0.36, -0.38, -size.Z / 2 + 0.05))
	hand.Color = colour
	local arm = LostItem.addPart(model, "Arm", Vector3.new(0.34, 1, 0.3), CFrame.new(-0.36, -size.Y / 2 - 0.5, 0))
	arm.Color = colour
	return { taskId = taskId, model = model, scale = 1 }
end

local function clueOf(taskId: number): TaskTypes.Clue?
	for _, place in TaskController.getPlaces() do
		if place.id == taskId then
			return place.clue
		end
	end
	return nil
end

-- Whether the local player is looking through their own eyes.
local function inOwnView(player: Player, camera: Camera): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return player:GetAttribute("Role") == "Student"
		and player:GetAttribute("Status") == "Alive"
		and camera.CameraType == Enum.CameraType.Custom
		and humanoid ~= nil
		and camera.CameraSubject == humanoid
end

local function showHeld(made: Instance?, carried: number?)
	local player = Players.LocalPlayer
	local camera = Workspace.CurrentCamera
	local folder = made and carried and made:FindFirstChild(tostring(carried))
	local item = folder and folder:FindFirstChild("Item")
	local kind = item and item:GetAttribute("Kind")
	local clue = carried and clueOf(carried)
	if not camera or not carried or not clue or type(kind) ~= "string" or not inOwnView(player, camera) then
		drop()
		return
	end
	if held and held.taskId ~= carried then
		drop()
	end
	local current = held or newHeld(carried, kind, clue, player.Character :: Model)
	held = current

	local viewport = camera.ViewportSize
	local scale, offset = HeldItemPlace.get(viewport.X / math.max(viewport.Y, 1), camera.FieldOfView, camera.NearPlaneZ)
	-- Sprinting changes the field of view, and scaling is not free.
	if math.abs(scale - current.scale) > 0.002 * scale then
		current.scale = scale
		current.model:ScaleTo(scale)
	end
	current.model:PivotTo(camera.CFrame * CFrame.new(offset) * FACING)
	if current.model.Parent ~= camera then
		current.model.Parent = camera
	end
end

-- Keeps the lockers' prompts off their numbers. Set only when it changes, which is when the window does.
local function placePrompts()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local offset = PromptPlace.offset(camera.ViewportSize.Y)
	for _, prompt in CollectionService:GetTagged("TaskPrompt") do
		local part = prompt.Parent
		if prompt:IsA("ProximityPrompt") and part and part:HasTag("Locker") and prompt.UIOffset ~= offset then
			prompt.UIOffset = offset
		end
	end
end

local function update()
	placePrompts()
	local made = Workspace:FindFirstChild("Tasks")
	local carried = TaskController.getCarried()
	if made then
		labelItems(made, carried)
	end
	showHeld(made, carried)
end

function LostItemView.start()
	-- After everything that moves the camera, so that the item stays still in the view.
	RunService:BindToRenderStep("LostItemView", Enum.RenderPriority.Camera.Value + 4, update)
end

return LostItemView
