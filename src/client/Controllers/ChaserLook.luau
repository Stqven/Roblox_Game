-- TEMPORARY look for the Chaser until the real model replaces it: a tall figure in a long black
-- dress, drawn on each client over her hidden avatar and following its animated R15 joints. The
-- parts are anchored and touch nothing, so they can't affect movement or prediction. Her hit shape
-- and eye height stay the same as everyone's. While her body lies low the figure leans back, and in a
-- wall run her wall-side hand is on the wall.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local WallRunState = require(ReplicatedStorage.Shared.Movement.WallRunState)
local ViewController = require(script.Parent.ViewController)

local ChaserLook = {}

local rgb = Color3.fromRGB
local SKIN, SHADOW, LIP = rgb(206, 196, 190), rgb(112, 92, 98), rgb(92, 60, 66)
local HAIR, HAIR_DARK = rgb(226, 216, 184), rgb(186, 172, 138)
local DRESS, SHOE = rgb(14, 13, 16), rgb(9, 9, 11)
local EYE = rgb(255, 224, 96)

-- In studs. She stands about 7.7 tall.
local WAIST = 4.85 -- above this the dress leans with her torso
local SHOULDER_SIDE, SHOULDER_HEIGHT = 0.55, 5.8
local ARM_LENGTH = 1.85 -- each of the upper arm and forearm
local ARM_OUT = 0.3 -- keeps her arms clear of the dress
local HAND_LENGTH = 0.8
local WALL_DROP = 0.2 -- how far down her arm points in a wall run
local NECK_HEIGHT = 6.25
local HEAD_UP = 0.7 -- head centre above the neck
local STRIDE = 1.4 -- her feet reach further than the avatar's
local OWN_VIEW_TOP = 3.3 -- her own view is inside anything higher, so she doesn't see it
local OWN_SHOE_AHEAD = -1.75 -- in her own view the shoe tips reach past the hem
-- Lying low: tipped back round her feet and moved forward, so that she clears Slide.GapHeight.
local LOW_TILT = math.rad(70)
local LOW_AHEAD = 3 -- studs

-- Bottom, top, half width and half depth of each rounded slice of the dress.
local SLICES = {
	{ 0.42, 1.05, 1.42, 1.2 },
	{ 1.05, 1.7, 1.27, 1.06 },
	{ 1.7, 2.4, 1.15, 0.95 },
	{ 2.4, 3.3, 1.04, 0.85 },
	{ 3.3, 4.15, 0.89, 0.73 },
	{ 4.15, 4.85, 0.62, 0.5 },
	{ 4.85, 5.3, 0.5, 0.38 },
	{ 5.3, 5.75, 0.6, 0.4 },
	{ 5.75, 5.96, 0.6, 0.32 },
	{ 5.96, 6.13, 0.3, 0.22 },
}

-- Size, colour and place of each part of her head, from its centre. -Z is the face.
local HEAD: { { any } } = {
	{ Vector3.new(1.02, 1.36, 1.1), SKIN, Vector3.zero },
	{ Vector3.new(0.27, 0.17, 0.12), SHADOW, Vector3.new(-0.21, 0.08, -0.47) },
	{ Vector3.new(0.27, 0.17, 0.12), SHADOW, Vector3.new(0.21, 0.08, -0.47) },
	{ Vector3.new(0.09, 0.07, 0.08), EYE, Vector3.new(-0.21, 0.08, -0.525), Enum.Material.Neon },
	{ Vector3.new(0.09, 0.07, 0.08), EYE, Vector3.new(0.21, 0.08, -0.525), Enum.Material.Neon },
	{ Vector3.new(0.3, 0.05, 0.08), HAIR_DARK, Vector3.new(-0.22, 0.22, -0.5) },
	{ Vector3.new(0.3, 0.05, 0.08), HAIR_DARK, Vector3.new(0.22, 0.22, -0.5) },
	{ Vector3.new(0.17, 0.42, 0.22), SKIN, Vector3.new(0, -0.06, -0.54) },
	{ Vector3.new(0.42, 0.045, 0.07), LIP, Vector3.new(0, -0.36, -0.49) },
	{ Vector3.new(1.14, 0.7, 1.12), HAIR, Vector3.new(0, 0.42, 0.08) },
	{ Vector3.new(1.06, 1.1, 0.7), HAIR, Vector3.new(0, 0.1, 0.3) },
	{ Vector3.new(0.3, 0.9, 0.7), HAIR, Vector3.new(-0.43, 0.2, 0.12) },
	{ Vector3.new(0.3, 0.9, 0.7), HAIR, Vector3.new(0.43, 0.2, 0.12) },
	{ Vector3.new(0.66, 0.5, 0.62), HAIR, Vector3.new(0, 0.82, 0.24) }, -- bun
}

type Arm = { side: number, prefix: string, upper: BasePart, fore: BasePart, hand: BasePart, shoe: BasePart }
type Look = {
	folder: Folder,
	slices: { BasePart },
	head: { BasePart },
	neck: BasePart,
	limbs: { Arm },
	nameShown: Enum.HumanoidDisplayDistanceType?,
}

local looks: { [Model]: Look } = {}
-- Characters that wear the look without being a player's, for the test place.
local standIns: { [Model]: boolean } = {}
-- How dark a character's head is, from 0 to 1.
local dims: { [Model]: number } = {}
-- How far a character is reaching out for a grab, how far in, and with both arms or only the right.
local reaches: { [Model]: { amount: number, close: number, both: boolean } } = {}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	colour: Color3,
	mesh: string?,
	material: any
): BasePart
	local made = Instance.new("Part")
	made.Name = name
	made.Anchored = true
	made.CanCollide = false
	made.CanTouch = false
	made.CanQuery = false
	made.Size = size
	made.Color = colour
	made.Material = material or Enum.Material.SmoothPlastic
	if mesh == "Ball" then
		local shape = Instance.new("SpecialMesh")
		shape.MeshType = Enum.MeshType.Sphere
		shape.Parent = made
	elseif mesh == "Round" then
		local shape = Instance.new("CylinderMesh")
		shape.Parent = made
	end
	made.Parent = parent
	return made
end

local function build(character: Model): Look
	local folder = Instance.new("Folder")
	folder.Name = `ChaserLook_{character.Name}`

	local slices = {}
	for index, slice in SLICES do
		local size = Vector3.new(slice[3] * 2, slice[2] - slice[1], slice[4] * 2)
		slices[index] = part(folder, "Dress", size, DRESS, "Round", nil)
	end
	local head = {}
	for index, entry in HEAD do
		head[index] = part(folder, "Head", entry[1], entry[2], "Ball", entry[4])
	end
	local neck = part(folder, "Neck", Vector3.new(0.34, 0.5, 0.34), SKIN, "Round", nil)

	local limbs = {}
	for index, prefix in { "Left", "Right" } do
		limbs[index] = {
			side = if index == 1 then -1 else 1,
			prefix = prefix,
			upper = part(folder, "Arm", Vector3.new(0.34, ARM_LENGTH, 0.34), DRESS, "Round", nil),
			fore = part(folder, "Arm", Vector3.new(0.27, ARM_LENGTH, 0.27), DRESS, "Round", nil),
			hand = part(folder, "Hand", Vector3.new(0.27, 0.8, 0.14), SKIN, "Ball", nil),
			shoe = part(folder, "Shoe", Vector3.new(0.52, 0.38, 1.02), SHOE, "Ball", nil),
		}
	end

	folder.Parent = Workspace
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return {
		folder = folder,
		slices = slices,
		head = head,
		neck = neck,
		limbs = limbs,
		nameShown = humanoid and humanoid.DisplayDistanceType,
	}
end

-- Hides or shows the avatar under the look, on this client only.
local function hideAvatar(character: Model, hidden: boolean)
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			(instance :: any).LocalTransparencyModifier = if hidden then 1 else 0
		end
	end
end

local function remove(character: Model, look: Look)
	look.folder:Destroy()
	looks[character] = nil
	reaches[character] = nil
	dims[character] = nil
	hideAvatar(character, false)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and look.nameShown then
		humanoid.DisplayDistanceType = look.nameShown
	end
end

-- The direction from one body part to another, or straight down if either is missing.
local function direction(character: Model, from: string, to: string): Vector3
	local a, b = character:FindFirstChild(from), character:FindFirstChild(to)
	if a and b and a:IsA("BasePart") and b:IsA("BasePart") and (b.Position - a.Position).Magnitude > 0.01 then
		return (b.Position - a.Position).Unit
	end
	return -Vector3.yAxis
end

-- A frame halfway along a limb, with its Y axis running along it.
local function along(from: Vector3, to: Vector3, facing: Vector3): CFrame
	local up = (from - to).Unit
	local right = facing:Cross(up)
	if right.Magnitude < 0.05 then
		right = Vector3.new(1, 0, 0):Cross(up):Cross(up)
	end
	return CFrame.fromMatrix((from + to) / 2, right.Unit, up)
end

-- The way a straight arm points from the shoulder, so that the tip of the hand ends on the wall,
-- ahead.
local function ontoWall(shoulder: Vector3, wall: WallRunState.Contact, ahead: Vector3): Vector3
	local length = ARM_LENGTH * 2 + HAND_LENGTH
	local gap = (shoulder - wall.position):Dot(wall.normal)
	local towards = math.clamp(gap / length, -0.9, 0.9)
	local flat = (ahead - wall.normal * ahead:Dot(wall.normal)) * Vector3.new(1, 0, 1)
	local forward = math.sqrt(math.max(0, 1 - towards * towards - WALL_DROP * WALL_DROP))
	return (flat.Unit * forward - wall.normal * towards - Vector3.yAxis * WALL_DROP).Unit
end

local function pose(character: Model, look: Look, own: boolean)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	-- Lying low, the whole figure is tipped, so her avatar's posed torso, head and legs aren't followed
	-- as well.
	local low = LowBody.isLow(character)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local function place(made: BasePart, frame: CFrame, aboveOwnView: boolean)
		table.insert(parts, made)
		table.insert(frames, frame)
		made.LocalTransparencyModifier = if own and aboveOwnView then 1 else 0
	end

	local floor = ViewController.floorHeight(humanoid, root)
	local base = CFrame.new(root.Position.X, floor, root.Position.Z) * root.CFrame.Rotation

	local torso = character:FindFirstChild("UpperTorso")
	local lean = if not low
			and torso
			and torso:IsA("BasePart")
		then root.CFrame.Rotation:ToObjectSpace(torso.CFrame.Rotation)
		else CFrame.identity
	local body = base * CFrame.new(0, WAIST, 0) * lean * CFrame.new(0, -WAIST, 0)

	for index, slice in SLICES do
		local from = if slice[1] >= WAIST then body else base
		-- Lying low, the whole dress would be round her own eyes.
		local frame = from * CFrame.new(0, (slice[1] + slice[2]) / 2, 0)
		place(look.slices[index], frame, low or slice[2] > OWN_VIEW_TOP)
	end

	local neck = body * Vector3.new(0, NECK_HEIGHT, 0)
	local avatarHead = character:FindFirstChild("Head")
	local turn = if not low
			and avatarHead
			and avatarHead:IsA("BasePart")
		then avatarHead.CFrame.Rotation
		else root.CFrame.Rotation
	local head = CFrame.new(neck) * turn * CFrame.new(0, HEAD_UP, -0.05)
	for index, entry in HEAD do
		place(look.head[index], head * CFrame.new(entry[3]), true)
		local colour = (entry[2] :: Color3):Lerp(Color3.new(), dims[character] or 0)
		if look.head[index].Color ~= colour then
			look.head[index].Color = colour
		end
	end
	place(look.neck, CFrame.new(neck) * turn * CFrame.new(0, 0.1, 0), true)

	local reach = reaches[character]
	local wall = if low then nil else WallRunState.contact(character, root)
	local wallSide = if wall and wall.normal:Dot(base.RightVector) < 0 then 1 else -1
	for _, limb in look.limbs do
		local prefix = limb.prefix
		local out = base.RightVector * limb.side * ARM_OUT
		local shoulder = body * Vector3.new(limb.side * SHOULDER_SIDE, SHOULDER_HEIGHT, 0)
		local upper = (direction(character, `{prefix}UpperArm`, `{prefix}LowerArm`) + out).Unit
		local fore = (direction(character, `{prefix}LowerArm`, `{prefix}Hand`) + out / 2).Unit
		-- Arms held out would stick up from a body tipped back.
		if low then
			upper = (-Vector3.yAxis + out / 2).Unit
			fore = -Vector3.yAxis
		end
		if wall and limb.side == wallSide then
			local yaw = (character:GetAttribute("WallRunYaw") or 0) :: any
			local ahead = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
			upper = ontoWall(shoulder, wall, ahead)
			fore = upper
		end
		-- A grab's reach comes before the wall.
		if reach and (reach.both or limb.side == 1) then
			local inward = base.RightVector * -limb.side * reach.close * 0.15
			local ahead = (base.LookVector - Vector3.yAxis * 0.45 + inward).Unit
			upper = upper:Lerp(ahead, reach.amount).Unit
			fore = fore:Lerp(ahead, reach.amount).Unit
		end
		local elbow = shoulder + upper * ARM_LENGTH
		local wrist = elbow + fore * ARM_LENGTH
		place(limb.upper, along(shoulder, elbow, base.LookVector), true)
		place(limb.fore, along(elbow, wrist, base.LookVector), false)
		place(limb.hand, along(wrist, wrist + fore * HAND_LENGTH, base.LookVector), false)

		local foot = character:FindFirstChild(`{prefix}Foot`)
		local at = Vector3.new(limb.side * 0.5, 0, 0)
		local lift = 0
		if not low and foot and foot:IsA("BasePart") then
			at = base:PointToObjectSpace(foot.Position)
			lift = math.max(0, foot.Position.Y - foot.Size.Y / 2 - floor)
		end
		-- Lying low, her shoes stay flat on the floor, out in front of the tipped dress.
		local ahead = if low
			then -LOW_AHEAD - 0.22
			elseif own then at.Z * STRIDE * 0.3 + OWN_SHOE_AHEAD
			else at.Z * STRIDE - 0.22
		place(limb.shoe, base * CFrame.new(at.X, lift + 0.19, ahead), false)
	end

	if low then
		local tip = base * CFrame.new(0, 0, -LOW_AHEAD) * CFrame.Angles(LOW_TILT, 0, 0) * base:Inverse()
		for index, frame in frames do
			if parts[index].Name ~= "Shoe" then
				frames[index] = tip * frame
			end
		end
	end

	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
	hideAvatar(character, true)
end

local function update()
	local wearing: { [Model]: boolean } = {}
	for character in standIns do
		if character:IsDescendantOf(Workspace) then
			wearing[character] = false
		else
			standIns[character] = nil
		end
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character and character:IsDescendantOf(Workspace) and player:GetAttribute("Role") == "Chaser" then
			wearing[character] = player == Players.LocalPlayer
		end
	end

	for character, look in looks do
		if wearing[character] == nil then
			remove(character, look)
		end
	end
	for character, own in wearing do
		local look = looks[character] or build(character)
		looks[character] = look
		pose(character, look, own)
	end
end

-- Reaches her right arm, or both, forward: amount from 0, as they are, to 1, straight out. close
-- brings a hand in: 0 is straight ahead of its shoulder, 1 is her middle, more is past it and less
-- than 0 is outward.
function ChaserLook.setReach(character: Model, amount: number, close: number, both: boolean)
	reaches[character] = if amount > 0 then { amount = math.min(amount, 1), close = close, both = both } else nil
end

-- Darkens her head on this screen: 0 is as it is, 1 is black.
function ChaserLook.setDim(character: Model, amount: number)
	dims[character] = if amount > 0 then math.min(amount, 1) else nil
end

-- Puts the look on a character that is no player's.
function ChaserLook.add(character: Model)
	standIns[character] = true
end

function ChaserLook.start()
	-- After the view, which shows the local body again every frame.
	RunService:BindToRenderStep("ChaserLook", Enum.RenderPriority.Camera.Value + 2, update)
end

return ChaserLook
