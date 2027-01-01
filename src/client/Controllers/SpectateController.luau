-- What a caught player sees until the next round: the school through the eyes of a Student who is
-- still in, or from fixed room cameras. The server decides who is watched and says so in Watching on
-- the local Player. This only asks for another and draws it.
--
-- The view follows the Student's place, eye height and left-right turning, smoothed. It is kept level,
-- because which way others look up or down doesn't reach this client, and it takes no bob, tilt or shake.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local ChaserLook = require(script.Parent.ChaserLook)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)
local InputController = require(script.Parent.InputController)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local ReducedMotion = require(script.Parent.Parent.ReducedMotion)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local RoomCamera = require(script.Parent.Parent.RoomCamera)
local Spectating = require(ReplicatedStorage.Shared.Spectating)
local ThrowEffects = require(script.Parent.ThrowEffects)
local ViewController = require(script.Parent.ViewController)
local WallRunState = require(ReplicatedStorage.Shared.Movement.WallRunState)

local SpectateController = {}

local SETTLED = 3 -- time constants in the smoothing time, which closes 95% of a gap
-- The most the view trails the eyes, so that a runner's body never gets in front of it.
local MAX_BEHIND, MAX_ABOVE = 0.35, 0.8 -- studs along the floor, and up or down
-- A limb nearer the view than the first is hidden, and shown again past the second. The body is posed for
-- others to look at, so an arm or a knee can come where the player's own view would have none.
local LIMB_NEAR, LIMB_CLEAR = 0.6, 0.9 -- studs
-- How fast the view goes down with a slide or a fall, and up again: as fast as the Student's own view falls.
-- LowBody's height changes at once, and following that would be a jolt.
local HEIGHT_SPEED = (GameConfig.View.StandEyeHeight - GameConfig.View.GroundEyeHeight) / GameConfig.Fall.ViewTime -- studs/s
local TELEPORTED = 10 -- studs, further than this isn't smoothed
local ANSWER_TIME = 0.5 -- s a request counts as the current choice before the server's answer
local MISSING_TIME = 0.3 -- s the last view is kept while a body hasn't loaded here
local DIM = 0.92 -- how dark the Chaser's face goes in a hold, as in HoldView

-- TEMPORARY keys, until there is a settings screen for the room cameras.
local KEYS: { [string]: { Enum.KeyCode } } = {
	Previous = { Enum.KeyCode.Left, Enum.KeyCode.DPadLeft },
	RoomCamera = { Enum.KeyCode.V, Enum.KeyCode.DPadUp },
	Next = { Enum.KeyCode.Right, Enum.KeyCode.DPadRight },
}
local ORDER = { "Previous", "RoomCamera", "Next" }
local PANEL_TOP, PANEL_WIDTH = 0.7, 0.5 -- of the safe area
local NAME_LENGTH, BUTTON_LENGTH = 24, 13 -- how many times its text size each text is wide

local ARM = { "UpperArm", "LowerArm", "Hand" }

-- height is the eyes' height above the floor, on its way between standing and lying low.
type Eyes = { character: Model, position: Vector3, yaw: number, height: number }

local active = false
-- From being caught until the camera follows the player's next body.
local returning = false
-- Whether the player chose the room cameras, or nil until they choose.
local chosen: boolean? = nil
local eyes: Eyes? = nil
local room = RoomCamera.new()
local lastFrame: CFrame? = nil
local missingSince: number? = nil
-- The body whose head is hidden, and how its name was shown.
local worn: Model? = nil
local wornName: Enum.HumanoidDisplayDistanceType? = nil
-- Its limbs that are too near the view.
local near: { [BasePart]: boolean } = {}
-- What they carry for a task, while it is hidden.
local hiddenItem: Instance? = nil
-- The Chaser holding the watched Student, and since when.
local holder: Model? = nil
local heldSince = 0
local askedFor: number? = nil
local askedAt = -math.huge

-- Players who ask for less motion start on the fixed cameras.
local function isCalm(): boolean
	if chosen ~= nil then
		return chosen
	end
	return ReducedMotion.isOn()
end

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function showItem(item: Instance, shown: boolean)
	for _, instance in item:GetDescendants() do
		if instance:IsA("BasePart") then
			instance.LocalTransparencyModifier = if shown then 0 else 1
		elseif instance:IsA("BillboardGui") then
			instance.Enabled = shown
		end
	end
end

-- Leaves out what the watched Student carries, with the number over it. It is joined to their hand, which
-- can swing up into the view, and it isn't part of their body. They don't see it there themselves either.
-- Every frame, because LostItemView, which runs before this, shows it again.
local function hideItem(target: Player)
	local made = Workspace:FindFirstChild("Tasks")
	local carried: Instance? = nil
	for _, folder in if made then made:GetChildren() else {} do
		if folder:GetAttribute("Carrier") == target.UserId then
			carried = folder
		end
	end
	if hiddenItem and hiddenItem ~= carried then
		showItem(hiddenItem, true)
	end
	hiddenItem = carried
	if carried then
		showItem(carried, false)
	end
end

-- Shows a body whole again. A throw that is on show keeps its own hiding.
local function takeOff()
	local character = worn
	worn = nil
	table.clear(near)
	if hiddenItem then
		showItem(hiddenItem, true)
		hiddenItem = nil
	end
	if not character then
		return
	end
	if not ThrowEffects.hides(character) then
		ViewController.showWhole(character)
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and wornName then
		humanoid.DisplayDistanceType = wornName
	end
	wornName = nil
end

-- Hides the head and torso, with what is worn on them, on this screen only. Every frame, because parts
-- of an avatar can arrive late.
local function wear(character: Model, humanoid: Humanoid)
	if worn ~= character then
		takeOff()
		worn = character
		wornName = humanoid.DisplayDistanceType
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	ViewController.showAsOwn(character)
end

-- Hides what is left of the body where it would fill the view.
local function clearView(character: Model, eye: Vector3)
	for _, part in character:GetDescendants() do
		if not part:IsA("BasePart") or part.Transparency >= 1 then
			continue
		end
		local at = part.CFrame:PointToObjectSpace(eye)
		local half = part.Size / 2
		local apart = (at - at:Max(-half):Min(half)).Magnitude
		near[part] = if apart < (if near[part] then LIMB_CLEAR else LIMB_NEAR) then true else nil
		if near[part] then
			part.LocalTransparencyModifier = 1
		end
	end
end

-- In a wall run the wall-side arm is held straight out ahead, over the middle of the view. A watcher can't
-- look past it as the runner can, so the whole arm is left out, with anything worn on it. wear shows it
-- again on the next frame, and takeOff once they are no longer watched.
local function hideWallArm(character: Model, root: BasePart)
	local contact = WallRunState.contact(character, root)
	if not contact then
		return
	end
	-- The same side as WallRunPose.
	local side = if contact.normal:Dot(root.CFrame.RightVector) < 0 then "Right" else "Left"
	local arm: { BasePart } = {}
	for _, limb in ARM do
		local part = character:FindFirstChild(side .. limb)
		if part and part:IsA("BasePart") then
			near[part] = nil
			part.LocalTransparencyModifier = 1
			table.insert(arm, part)
		end
	end
	for _, child in character:GetChildren() do
		local handle = child:IsA("Accessory") and child:FindFirstChild("Handle")
		local attachment = handle and handle:FindFirstChildOfClass("Attachment")
		if not handle or not handle:IsA("BasePart") or not attachment then
			continue
		end
		for _, part in arm do
			if part:FindFirstChild(attachment.Name) then
				handle.LocalTransparencyModifier = 1
			end
		end
	end
end

-- Her face goes dark for a watcher as it does for the Student she holds.
local function dimHolder(target: Player?)
	local userId = target and target:GetAttribute("HeldBy")
	local chaser = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	local character = chaser and chaser.Character
	if holder ~= character then
		if holder then
			ChaserLook.setDim(holder, 0)
		end
		holder = character
		heldSince = os.clock()
	end
	if character then
		local dark = (os.clock() - heldSince - GameConfig.Finisher.FaceFullTime) / GameConfig.Finisher.DarkTime
		ChaserLook.setDim(character, math.clamp(dark, 0, 1) * DIM)
	end
end

-- The Student after the current one, or before if way is less than 0, by the rule the server uses too.
local function pick(current: number?, way: number): number?
	local ids = {}
	for _, other in Players:GetPlayers() do
		if
			other ~= Players.LocalPlayer
			and Spectating.canStart(other:GetAttribute("Role"), other:GetAttribute("Status"))
		then
			table.insert(ids, other.UserId)
		end
	end
	return Spectating.pick(ids, current, way)
end

-- The Student to show, or nil if there is none. A throw is left at once, without waiting for the server.
-- Until its word arrives, the one it is about to pick is shown, so that nothing else flashes up between.
local function watchedPlayer(): Player?
	local userId = Players.LocalPlayer:GetAttribute("Watching")
	local target = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	if
		not target
		or ThrowEffects.isShowing(target)
		or not Spectating.canKeep(
			target:GetAttribute("Role"),
			target:GetAttribute("Status"),
			target:GetAttribute("Thrown")
		)
	then
		if target then
			-- Their body is being thrown, so the view must not wait where their eyes were.
			lastFrame = nil
		end
		local id = pick(userId :: any, 1)
		return if id then Players:GetPlayerByUserId(id) else nil
	end
	return target
end

local function throughEyes(character: Model, humanoid: Humanoid, root: BasePart, delta: number): CFrame
	local floor = LowBody.floorHeight(humanoid, root)
	local wanted = LowBody.eyeHeight(character)
	local place = Vector3.new(root.Position.X, floor + wanted, root.Position.Z)
	local yaw = yawOf(root.CFrame)
	local state = eyes
	if not state or state.character ~= character or (state.position - place).Magnitude > TELEPORTED then
		state = { character = character, position = place, yaw = yaw, height = wanted }
		eyes = state
	end
	local now = state :: Eyes
	local most = HEIGHT_SPEED * delta
	now.height += math.clamp(wanted - now.height, -most, most)
	local goal = Vector3.new(place.X, floor + now.height, place.Z)
	local left = math.exp(-SETTLED * delta / GameConfig.Spectate.SmoothTime)
	local behind = (now.position - goal) * left
	local flat = Vector3.new(behind.X, 0, behind.Z)
	if flat.Magnitude > MAX_BEHIND then
		flat = flat.Unit * MAX_BEHIND
	end
	now.position = goal + flat + Vector3.new(0, math.clamp(behind.Y, -MAX_ABOVE, MAX_ABOVE), 0)
	now.yaw = yaw + math.atan2(math.sin(now.yaw - yaw), math.cos(now.yaw - yaw)) * left
	-- Never through the top of a low gap.
	local height = ViewController.underCeiling(floor, root, now.position.Y - floor)
	return CFrame.new(now.position.X, floor + height, now.position.Z) * CFrame.Angles(0, now.yaw, 0)
end

local function viewOf(target: Player?, delta: number): CFrame?
	local character = target and target.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not target then
		takeOff()
		eyes, room, missingSince = nil, RoomCamera.new(), nil
		return ThrowEffects.schoolCamera() or lastFrame
	end
	if
		not character
		or not character:IsDescendantOf(Workspace)
		or not humanoid
		or not root
		or not root:IsA("BasePart")
	then
		-- Not loaded here yet: the view waits where it is, but not for long.
		takeOff()
		eyes = nil
		local since = missingSince or os.clock()
		missingSince = since
		if lastFrame and os.clock() - since < MISSING_TIME then
			return lastFrame
		end
		return ThrowEffects.schoolCamera() or lastFrame
	end
	missingSince = nil
	if isCalm() then
		takeOff()
		eyes = nil
		return RoomCamera.step(room, character, root.Position, os.clock()) or lastFrame or ThrowEffects.schoolCamera()
	end
	room = RoomCamera.new()
	wear(character, humanoid)
	local frame = throughEyes(character, humanoid, root, delta)
	clearView(character, frame.Position)
	hideWallArm(character, root)
	hideItem(target)
	return frame
end

local function stop()
	active = false
	takeOff()
	dimHolder(nil)
	eyes, room, lastFrame, askedFor, missingSince = nil, RoomCamera.new(), nil, nil, nil
	local camera = Workspace.CurrentCamera
	if camera then
		-- ThrowEffects may keep its own view until the next character. followOwnBody does the rest.
		camera.CameraType = Enum.CameraType.Custom
	end
end

local function round(): Instance?
	return ReplicatedStorage:FindFirstChild("RoundState")
end

local function isPlaying(): boolean
	local state = round()
	return state ~= nil and state:GetAttribute("State") == "Playing"
end

local function ask(way: number)
	local player = Players.LocalPlayer
	local state = round()
	local current = player:GetAttribute("Watching") :: any
	if askedFor and os.clock() - askedAt < ANSWER_TIME then
		current = askedFor
	end
	local id = pick(current, way)
	if state and id and id ~= current then
		askedFor, askedAt = id, os.clock();
		(Remotes.get("Spectate") :: RemoteEvent):FireServer(state:GetAttribute("RoundId"), id)
	end
end

local function act(name: string)
	if not active then
		return
	end
	if name == "RoomCamera" then
		chosen = not isCalm()
	elseif isPlaying() then
		ask(if name == "Next" then 1 else -1)
	end
end

-- Kept out of the Player, unlike the game's other contexts. The engine sends the actions under a Player to
-- the server, which doesn't know one made here and reports an error on every step of a press.
local function newKeys()
	local context = Instance.new("InputContext")
	context.Name = "SpectateContext"
	for name, keys in KEYS do
		local action = Instance.new("InputAction")
		action.Name = name
		for _, key in keys do
			local binding = Instance.new("InputBinding")
			binding.Name = key.Name
			binding.KeyCode = key
			binding.Parent = action
		end
		action.Pressed:Connect(function()
			if not InputController.keysElsewhere() then
				act(name)
			end
		end)
		action.Parent = context
	end
	context.Parent = ReplicatedStorage
end

-- The name of whom is watched, with the three buttons under it. Returns what draws them each frame.
local function newPanel(parent: Instance): (target: Player?) -> ()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Spectate"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.Enabled = false

	local name = HudController.newLabel("Watching")
	name.AnchorPoint = Vector2.new(0.5, 0)
	name.Position = UDim2.fromScale(0.5, PANEL_TOP)
	name.Parent = gui

	local buttons: { [string]: TextButton } = {}
	for index, action in ORDER do
		local button = Instance.new("TextButton")
		button.Name = action
		button.AnchorPoint = Vector2.new(0.5, 0)
		button.BackgroundTransparency = 0.3
		button.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
		button.BorderSizePixel = 0
		button.TextColor3 = Color3.new(1, 1, 1)
		button.TextTruncate = Enum.TextTruncate.AtEnd
		button.Position = UDim2.fromScale(0.5 + (index - 2) * PANEL_WIDTH / 3, PANEL_TOP + 0.08)
		-- A game in first person locks the mouse. This frees it while the buttons show.
		button.Modal = true
		button.Activated:Connect(function()
			act(action)
		end)
		button.Parent = gui
		buttons[action] = button
	end
	newKeys()
	gui.Parent = parent

	return function(target: Player?)
		gui.Enabled = active
		if not active then
			return
		end
		local playing = isPlaying()
		local shown = if target then target.DisplayName else nil
		name.Visible = shown ~= nil or playing
		name.Text = if shown
			then (string.gsub(HudText.Watching, "{name}", function()
				return shown
			end))
			else HudText.NoOneToWatch

		local area = gui.AbsoluteSize
		local size = HudController.textSize(area.Y, area.X * PANEL_WIDTH, NAME_LENGTH)
		name.TextSize = size
		name.Size = UDim2.new(PANEL_WIDTH, 0, 0, HudController.lineHeight(size))
		local width = PANEL_WIDTH / 3 - 0.01
		local small = HudController.textSize(area.Y, area.X * width, BUTTON_LENGTH)
		local withKeys = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
		local texts: { [string]: string } = {
			Previous = HudText.WatchPrevious,
			RoomCamera = if isCalm() then HudText.WatchEyes else HudText.WatchRoom,
			Next = HudText.WatchNext,
		}
		for action, button in buttons do
			button.Visible = playing
			button.TextSize = small
			button.Size = UDim2.fromScale(width, 0.07)
			button.Text = if withKeys then `{texts[action]} ({KEYS[action][1].Name})` else texts[action]
		end
	end
end

-- Puts the camera on the local player's new body. In a test, the camera of players who had been
-- spectating wasn't on it 3 s after the server loaded it.
local function followOwnBody(character: Model?)
	local camera = Workspace.CurrentCamera
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if
		not camera
		or not character
		or not character:IsDescendantOf(Workspace)
		or not humanoid
		or humanoid.Health <= 0
		or camera.CameraType ~= Enum.CameraType.Custom
	then
		return
	end
	if camera.CameraSubject ~= humanoid then
		camera.CameraSubject = humanoid
	end
	returning = false
end

function SpectateController.start()
	local player = Players.LocalPlayer
	local draw = newPanel(player:WaitForChild("PlayerGui"))

	-- After ThrowEffects, whose view of the player's own throw is let finish first.
	RunService:BindToRenderStep("Spectate", Enum.RenderPriority.Camera.Value + 5, function(delta: number)
		local out = player:GetAttribute("Status") == "Spectating"
		returning = returning or out
		if not out or ThrowEffects.isShowing(player) then
			if active then
				stop()
				draw(nil)
			end
			if returning and not out then
				followOwnBody(player.Character)
			end
			return
		end
		active = true
		local target = watchedPlayer()
		dimHolder(target)
		local frame = viewOf(target, delta)
		local camera = Workspace.CurrentCamera
		if camera and frame then
			lastFrame = frame
			camera.CameraType = Enum.CameraType.Scriptable
			camera.CFrame = frame
			camera.Focus = frame * CFrame.new(0, 0, -5)
		end
		draw(target)
	end)
end

return SpectateController
