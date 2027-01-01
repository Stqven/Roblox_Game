-- The Chaser's look, drawn on each client over her hidden avatar. Everyone else sees the principal's
-- model, which copies the avatar's animated R15 joints and turns to her wild run in a chase: see
-- PrincipalFigure. In her own view she sees her dress, arms, legs and shoes, made of simple parts, as
-- her eyes are inside the model.
--
-- In a wall run her wall-side hand is on the wall, in both.
--
-- Everything is anchored and touches nothing, so it can't affect movement or prediction. Her hit shape,
-- eye height and the points used for sight checks stay the avatar's. The run shows only while
-- SpottedChase is true, and changes nothing but how she looks.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local WallRunState = require(ReplicatedStorage.Shared.Movement.WallRunState)
local BodyAnimator = require(script.Parent.BodyAnimator)
local PrincipalFigure = require(script.Parent.Parent.PrincipalFigure)
local ViewController = require(script.Parent.ViewController)

local ChaserLook = {}

local rgb = Color3.fromRGB
local SKIN, DRESS, SLEEVE, SHOE = rgb(170, 161, 151), rgb(14, 13, 16), rgb(95, 48, 63), rgb(9, 9, 11)
local STOCKING = rgb(74, 66, 66)

-- Her own view, in studs. The shoulders are lower than the model's, just under her eyes, so that whole
-- arms can be seen without the upper ones filling the view.
local WAIST, SHOULDER = 2.6, Vector3.new(1, 1.3, 0.1) -- the shoulder is from the waist
local ARM_LENGTH = 1.15 -- each of the upper arm and forearm
local PALM_LENGTH, PALM_IN = 0.46, 0.12 -- the palm goes a little way into the cuff
-- Each finger: how far to her right it starts, how far down the palm, its length, and how it is spread
-- and curled, in degrees. The last one is the thumb. This is the right hand, and the left is mirrored.
local FINGERS = {
	{ -0.1, 0.15, 0.31, -5, 14 },
	{ -0.035, 0.18, 0.36, -1, 12 },
	{ 0.035, 0.17, 0.34, 3, 15 },
	{ 0.1, 0.13, 0.27, 8, 20 },
	{ -0.12, -0.04, 0.27, -38, 10 },
}
local KNEE = Vector3.new(0.42, 1.75, -0.45) -- inside the skirt
local LOW_HIP = Vector3.new(0.35, 0.75, -0.5) -- the same, lying low
local ANKLE = Vector3.new(0, 0.12, 0.3) -- from the middle of the shoe
local REACH_DOWN = 0.12 -- so that the hands are in view while they reach
-- Down and in to the front of a held Student's shirt, for each stud ahead, in her own view.
local HOLD_DOWN, HOLD_IN, HOLD_NEARER = 0.2, 0.24, 0.45 -- the last is studs her own shoulder comes forward
-- The same on her model, in her own space. Her arms are longer, so the elbow bends, and the hand lies flat
-- on the shirt at Finisher.HoldGap instead of going into it.
local MODEL_HOLD = {
	UpperArm = Vector3.new(0.12, -1.39, -1.2).Unit,
	LowerArm = Vector3.new(-0.44, -0.69, -1.65).Unit,
	Hand = Vector3.new(-0.1, -0.9, -0.3).Unit,
}
-- Her free arm in a hold, clear of the wide skirt. For the right arm, and the left is mirrored.
local HANG = {
	UpperArm = Vector3.new(0.34, -1, -0.06).Unit,
	LowerArm = Vector3.new(0.2, -1, -0.12).Unit,
	Hand = Vector3.new(0.1, -1, -0.1).Unit,
}
local THROW_TAKES = 0.12 -- s for the throw to take over the arm
local THROW_FREES = 8 -- shares a second, for her arms to leave her sides in a throw and to come back
local THROW_CROSSES = 1.05 -- s into the throw until her arms go back to her sides, clear of her dress
local GRIP = 0.4 -- studs from her wrist to the middle of her palm
local FINGER_REACH = 0.64 -- studs from her wrist to her fingertips, in her own view
local WALL_DROP = 0.2 -- how far down her arm points in a wall run
local ARM_OUT = 0.1 -- keeps her arms clear of the dress
local AVATAR_LEG, AVATAR_HIP = 1.67, 1.8 -- studs from hip to ankle, and HipHeight, of the clips' body
local STRIDE = 1.4 -- her feet reach further than the avatar's
local OWN_SHOE_AHEAD = -1.45 -- the shoe tips reach past the hem
-- Lying low: tipped back round her feet and moved forward, so that she clears Slide.GapHeight.
local LOW_TILT = math.rad(70)
local LOW_AHEAD = 3 -- studs

-- Bottom, top, half width and half depth of each rounded slice of the skirt. Her view is inside
-- anything higher.
local SLICES = {
	{ 0.42, 1.05, 1.3, 1.02 },
	{ 1.05, 1.7, 1.2, 0.96 },
	{ 1.7, 2.4, 1.15, 0.95 },
	{ 2.4, 3.3, 1.04, 0.8 },
	{ 3.3, 3.8, 0.9, 0.5 },
}

-- The chase run.
local RUN_IN, RUN_OUT = 0.15, 0.3 -- s
local MOUTH_TIME = 0.3 -- s
local MOVING = 5 -- studs a second. Slower, as against a wall, she stands.
local TURN_UP = 120 -- studs a second. Faster than this she was moved, and didn't run.
-- Beside a wall, what would go through it is drawn in at once, and let out slowly.
local DRAW_STEP, LET_OUT = 0.25, 3 -- a share, and shares a second
local WALL_ROOM = 0.2 -- studs
-- The end of each thing that can reach a wall: its last bone, and how far past it the tip is.
local HAND, HEM, LOCK, TOE = 0.75, 1.05, 0.9, 0.75 -- studs

type Limb = {
	side: number,
	prefix: string,
	upper: BasePart,
	fore: BasePart,
	hand: BasePart,
	fingers: { BasePart },
	leg: BasePart,
	shoe: BasePart,
	-- Round joints, so that no gap opens where two parts meet at an angle.
	shoulder: BasePart,
	elbow: BasePart,
	ankle: BasePart,
}
type Own = { slices: { BasePart }, limbs: { Limb } }
type Look = {
	folder: Folder,
	-- One of the two: her own view, or what everyone else sees.
	own: Own?,
	figure: PrincipalFigure.Figure?,
	nameShown: Enum.HumanoidDisplayDistanceType?,
	-- The chase run, as shown so far.
	run: number,
	rising: boolean,
	gain: number,
	distance: number,
	at: Vector3?,
	speed: number,
	mouth: number,
	tuck: { [string]: number },
	hang: number,
	free: number,
	ease: { [string]: number },
	dim: number,
}

local looks: { [Model]: Look } = {}
-- Characters that wear the look without being a player's, for the test place.
local standIns: { [Model]: boolean } = {}
-- How dark a character's head is, from 0 to 1.
local dims: { [Model]: number } = {}
-- How far a character's right arm is reaching out, how far in, and whether it holds someone.
local reaches: { [Model]: { amount: number, close: number, holding: boolean } } = {}

local function part(parent: Instance, name: string, size: Vector3, colour: Color3, round: boolean): BasePart
	local made = Instance.new("Part")
	made.Name = name
	made.Anchored = true
	made.CanCollide = false
	made.CanTouch = false
	made.CanQuery = false
	made.Size = size
	made.Color = colour
	made.Material = Enum.Material.SmoothPlastic
	if round then
		Instance.new("CylinderMesh").Parent = made
	else
		local shape = Instance.new("SpecialMesh")
		shape.MeshType = Enum.MeshType.Sphere
		shape.Parent = made
	end
	made.Parent = parent
	return made
end

local function buildOwn(folder: Folder): Own
	local slices = {}
	for index, slice in SLICES do
		local size = Vector3.new(slice[3] * 2, slice[2] - slice[1], slice[4] * 2)
		slices[index] = part(folder, "Dress", size, DRESS, true)
	end
	local limbs = {}
	for index, prefix in { "Left", "Right" } do
		local fingers = {}
		for at, finger in FINGERS do
			fingers[at] = part(folder, "Hand", Vector3.new(0.085, finger[3], 0.085), SKIN, false)
		end
		limbs[index] = {
			side = if index == 1 then -1 else 1,
			prefix = prefix,
			upper = part(folder, "Arm", Vector3.new(0.36, ARM_LENGTH, 0.36), SLEEVE, true),
			fore = part(folder, "Arm", Vector3.new(0.3, ARM_LENGTH, 0.3), SLEEVE, true),
			hand = part(folder, "Hand", Vector3.new(0.3, PALM_LENGTH, 0.15), SKIN, false),
			fingers = fingers,
			leg = part(folder, "Leg", Vector3.new(0.3, 1, 0.3), STOCKING, true),
			shoulder = part(folder, "Arm", Vector3.one * 0.46, SLEEVE, false),
			elbow = part(folder, "Arm", Vector3.one * 0.36, SLEEVE, false),
			ankle = part(folder, "Leg", Vector3.one * 0.34, STOCKING, false),
			shoe = part(folder, "Shoe", Vector3.new(0.52, 0.38, 1.02), SHOE, false),
		}
	end
	return { slices = slices, limbs = limbs }
end

local function build(character: Model, own: boolean): Look
	local folder = Instance.new("Folder")
	folder.Name = `ChaserLook_{character.Name}`
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local look: Look = {
		folder = folder,
		own = if own then buildOwn(folder) else nil,
		figure = if own then nil else PrincipalFigure.new(folder),
		nameShown = humanoid and humanoid.DisplayDistanceType,
		run = 0,
		rising = false,
		gain = 0,
		distance = 0,
		at = nil,
		speed = 0,
		mouth = 0,
		tuck = { Left = 0, Right = 0 },
		hang = 0,
		free = 0,
		ease = {},
		dim = 0,
	}
	folder.Parent = Workspace
	return look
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

-- Which way an upper arm and a forearm point, in the world. Held a little out from the dress.
local function armDirections(character: Model, base: CFrame, side: string): (Vector3, Vector3)
	local out = base.RightVector * (if side == "Left" then -ARM_OUT else ARM_OUT)
	local upper = (direction(character, `{side}UpperArm`, `{side}LowerArm`) + out).Unit
	local fore = (direction(character, `{side}LowerArm`, `{side}Hand`) + out / 2).Unit
	return upper, fore
end

-- Which way an arm reaches for a grab or a hold, in the world, or nil if it doesn't. Only the right one
-- does: she needs no more to hold someone.
local function reachOf(
	character: Model,
	base: CFrame,
	side: string,
	down: number,
	holdDown: number,
	holdIn: number
): (Vector3?, number)
	local reach = reaches[character]
	if not reach or side ~= "Right" then
		return nil, 0
	end
	local amount = reach.amount
	-- The throw has the whole arm from its clip.
	local act, elapsed = BodyAnimator.acting(character)
	if act == "Throw" then
		amount *= 1 - math.min(elapsed / THROW_TAKES, 1)
		if amount <= 0 then
			return nil, 0
		end
	end
	local inward = -base.RightVector * (if reach.holding then holdIn else reach.close * 0.15)
	return (base.LookVector - Vector3.yAxis * (if reach.holding then holdDown else down) + inward).Unit, amount
end

-- How far her free arm hangs down, from 0 to 1: only in a hold, and not in the throw.
local function hangs(character: Model): number
	local reach = reaches[character]
	return if reach and reach.holding and BodyAnimator.acting(character) ~= "Throw" then reach.amount else 0
end

-- A frame halfway along a limb, with its Y axis running back up it and its X axis to her right.
local function along(from: Vector3, to: Vector3, right: Vector3): CFrame
	local up = (from - to).Unit
	local side = right - up * right:Dot(up)
	if side.Magnitude < 0.05 then
		side = up:Cross(Vector3.yAxis)
	end
	return CFrame.fromMatrix((from + to) / 2, side.Unit, up)
end

-- Which arm is on the wall in a wall run, or nil. A grab or a hold comes before the wall.
local function wallArm(character: Model, base: CFrame, wall: WallRunState.Contact?): string?
	if not wall then
		return nil
	end
	local side = if wall.normal:Dot(base.RightVector) < 0 then "Right" else "Left"
	if side == "Right" and (reaches[character] or BodyAnimator.acting(character)) then
		return nil
	end
	return side
end

-- The way a straight arm of this length points from the shoulder, so that its tip ends on the wall,
-- ahead.
local function ontoWall(character: Model, shoulder: Vector3, wall: WallRunState.Contact, length: number): Vector3
	local yaw = (character:GetAttribute("WallRunYaw") or 0) :: any
	local ahead = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
	local gap = (shoulder - wall.position):Dot(wall.normal)
	local towards = math.clamp(gap / length, -0.9, 0.9)
	local flat = (ahead - wall.normal * ahead:Dot(wall.normal)) * Vector3.new(1, 0, 1)
	local forward = math.sqrt(math.max(0, 1 - towards * towards - WALL_DROP * WALL_DROP))
	return (flat.Unit * forward - wall.normal * towards - Vector3.yAxis * WALL_DROP).Unit
end

local function poseOwn(
	character: Model,
	own: Own,
	base: CFrame,
	floor: number,
	low: boolean,
	wall: WallRunState.Contact?
)
	local parts: { BasePart }, frames: { CFrame } = {}, {}
	local function place(made: BasePart, frame: CFrame)
		table.insert(parts, made)
		table.insert(frames, frame)
	end

	for index, slice in SLICES do
		local made = own.slices[index]
		place(made, base * CFrame.new(0, (slice[1] + slice[2]) / 2, 0))
		-- Lying low, the whole skirt would be round her own eyes.
		made.LocalTransparencyModifier = if low then 1 else 0
	end

	local torso = character:FindFirstChild("UpperTorso")
	local lean = if not low and torso and torso:IsA("BasePart") then torso.CFrame.Rotation else base.Rotation
	local waist = base * Vector3.new(0, WAIST, 0)
	local onWall = wallArm(character, base, wall)
	for _, limb in own.limbs do
		local prefix = limb.prefix
		local shoulder = waist + lean * (SHOULDER * Vector3.new(limb.side, 1, 1))
		local upper, fore = armDirections(character, base, prefix)
		-- Arms held out would stick up from a body tipped back.
		if low then
			upper = (-Vector3.yAxis + base.RightVector * limb.side * ARM_OUT / 2).Unit
			fore = -Vector3.yAxis
		end
		if wall and prefix == onWall then
			upper = ontoWall(character, shoulder, wall, ARM_LENGTH * 2 + FINGER_REACH)
			fore = upper
		end
		local ahead, amount = reachOf(character, base, prefix, REACH_DOWN, HOLD_DOWN, HOLD_IN)
		if prefix == "Left" then
			local share = hangs(character)
			local mirror = Vector3.new(-1, 1, 1)
			upper = upper:Lerp(base:VectorToWorldSpace(HANG.UpperArm * mirror), share).Unit
			fore = fore:Lerp(base:VectorToWorldSpace(HANG.LowerArm * mirror), share).Unit
		end
		if ahead then
			if reaches[character].holding then
				shoulder += base.LookVector * HOLD_NEARER * amount
			end
			upper = upper:Lerp(ahead, amount).Unit
			fore = fore:Lerp(ahead, amount).Unit
		end
		local elbow = shoulder + upper * ARM_LENGTH
		local wrist = elbow + fore * ARM_LENGTH
		place(limb.upper, along(shoulder, elbow, base.RightVector))
		place(limb.fore, along(elbow, wrist, base.RightVector))
		local palm = along(wrist - fore * PALM_IN, wrist + fore * (PALM_LENGTH - PALM_IN), base.RightVector)
		place(limb.hand, palm)
		for at, finger in FINGERS do
			-- Down the finger from its knuckle.
			local knuckle = palm * CFrame.new(finger[1] * limb.side, -finger[2], 0)
			local bend = CFrame.Angles(math.rad(-finger[5]), 0, math.rad(finger[4] * limb.side))
			place(limb.fingers[at], knuckle * bend * CFrame.new(0, -finger[3] / 2, 0))
		end
		place(limb.shoulder, CFrame.new(shoulder))
		place(limb.elbow, CFrame.new(elbow))

		local foot = character:FindFirstChild(`{prefix}Foot`)
		local at = Vector3.new(limb.side * 0.5, 0, 0)
		local lift = 0
		if not low and foot and foot:IsA("BasePart") then
			at = base:PointToObjectSpace(foot.Position)
			lift = math.max(0, foot.Position.Y - foot.Size.Y / 2 - floor)
		end
		-- Lying low, her shoes stay flat on the floor, out in front of the tipped skirt.
		local shoeAt = if low then -LOW_AHEAD - 0.22 else at.Z * STRIDE * 0.3 + OWN_SHOE_AHEAD
		local shoe = base * CFrame.new(at.X, lift + 0.19, shoeAt)
		local ankle = shoe * ANKLE
		local top = base * ((if low then LOW_HIP else KNEE) * Vector3.new(limb.side, 1, 1))
		limb.leg.Size = Vector3.new(limb.leg.Size.X, (top - ankle).Magnitude, limb.leg.Size.Z)
		place(limb.shoe, shoe)
		place(limb.leg, along(top, ankle, base.RightVector))
		place(limb.ankle, CFrame.new(ankle))
	end

	if low then
		local tip = base * CFrame.new(0, 0, -LOW_AHEAD) * CFrame.Angles(LOW_TILT, 0, 0) * base:Inverse()
		for index, frame in frames do
			-- Her legs are already where they belong.
			if parts[index].Name ~= "Shoe" and parts[index].Name ~= "Leg" then
				frames[index] = tip * frame
			end
		end
	end
	Workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

local function approach(from: number, to: number, step: number): number
	return if from < to then math.min(from + step, to) else math.max(from - step, to)
end

-- Follows the chase: how much of the run is showing, how far through it she is, and her mouth.
local function follow(character: Model, look: Look, root: BasePart, low: boolean, delta: number)
	local chasing = character:GetAttribute("SpottedChase") == true
	local gain = character:GetAttribute("SprintGain")
	local now = if type(gain) == "number" then gain else 0
	if now ~= look.gain then
		look.rising = now > look.gain
		look.gain = now
	end

	local at = root.Position * Vector3.new(1, 0, 1)
	local moved = (at - (look.at or at)).Magnitude
	look.at = at
	if delta > 0 and moved / delta < TURN_UP then
		-- Positions arrive in steps of the simulation, so her speed is smoothed over a few of them.
		look.speed += (moved / delta - look.speed) * math.min(1, delta / 0.08)
		look.distance = (look.distance + moved) % PrincipalFigure.LOOP
	end

	-- A gain that falls is a run that has ended.
	local running = chasing and now > 0 and (look.rising or now == 1) and look.speed > MOVING and not low
	look.run = approach(look.run, if running then 1 else 0, delta / (if running then RUN_IN else RUN_OUT))

	local player = Players:GetPlayerFromCharacter(character)
	local holding = player ~= nil and player:GetAttribute("Holding") == true
	look.mouth = approach(look.mouth, if chasing and not holding then 1 else 0, delta / MOUTH_TIME)
end

type End = { chain: string, bone: string, tip: number }
local ends: { End } = {}
for column = 0, 9 do
	table.insert(ends, { chain = `Skirt{column}`, bone = `Skirt{column}B`, tip = HEM })
end
for lock = 0, 5 do
	table.insert(ends, { chain = `Hair{lock}`, bone = `Hair{lock}C`, tip = LOCK })
end
for _, side in { "Left", "Right" } do
	table.insert(ends, { chain = `{side}Leg`, bone = `{side}Foot`, tip = TOE })
end

-- Whether there is a wall between the middle of her body and a point in her own space.
local function meetsWall(base: CFrame, spot: Vector3, params: RaycastParams): boolean
	local from = Vector3.new(0, spot.Y, 0)
	local way = spot - from
	if way.Magnitude < 0.1 then
		return false
	end
	return Workspace:Raycast(base * from, base.Rotation * (way + way.Unit * WALL_ROOM), params) ~= nil
end

-- Draws in, by one step, each arm, lock, leg and part of the skirt that would go through a wall as last
-- posed. Returns whether anything changed. An arm that reaches for a grab is left as it is.
local function drawIn(
	look: Look,
	figure: PrincipalFigure.Figure,
	pose: PrincipalFigure.Pose,
	base: CFrame,
	params: RaycastParams
): boolean
	local index, world = figure.index, figure.world
	local changed = false
	for _, side in { "Left", "Right" } do
		if not pose.reach[side] and look.tuck[side] < 1 then
			local elbow, wrist = world[index[side .. "LowerArm"]], world[index[side .. "Hand"]]
			if
				meetsWall(base, elbow.Position, params)
				or meetsWall(base, wrist.Position, params)
				or meetsWall(base, wrist * Vector3.new(0, HAND, 0), params)
			then
				look.tuck[side] = math.min(1, look.tuck[side] + DRAW_STEP)
				changed = true
			end
		end
	end
	if pose.run > 0 then
		for _, last in ends do
			local eased = look.ease[last.chain] or 0
			if eased < 1 and meetsWall(base, world[index[last.bone]] * Vector3.new(0, last.tip, 0), params) then
				look.ease[last.chain] = math.min(1, eased + DRAW_STEP)
				changed = true
			end
		end
	end
	return changed
end

local function poseFigure(
	character: Model,
	look: Look,
	figure: PrincipalFigure.Figure,
	base: CFrame,
	low: boolean,
	wall: WallRunState.Contact?,
	delta: number
)
	local function turnOf(name: string): CFrame
		local avatar = character:FindFirstChild(name)
		return if avatar and avatar:IsA("BasePart")
			then base.Rotation:ToObjectSpace(avatar.CFrame.Rotation)
			else CFrame.identity
	end
	local pose: PrincipalFigure.Pose = {
		run = look.run,
		distance = look.distance,
		mouth = look.mouth,
		low = low,
		lean = CFrame.identity,
		turn = CFrame.identity,
		limbs = {},
		reach = {},
		hang = {},
		tuck = { Left = 0.4, Right = 0.4 },
		ease = look.ease,
	}
	-- Lying low, the whole figure is tipped, so her avatar's posed body isn't followed as well.
	if low then
		pose.run = 0
		PrincipalFigure.pose(figure, base, pose)
		return
	end

	pose.lean, pose.turn = turnOf("UpperTorso"), turnOf("Head")
	local quiet = BodyAnimator.sneaking(character)
	local feet: { [string]: CFrame } = {}
	pose.quiet, pose.feet = quiet, feet
	local act, elapsed = BodyAnimator.acting(character)
	local throwing = act == "Throw"
	look.free = approach(look.free, if throwing and elapsed < THROW_CROSSES then 1 else 0, THROW_FREES * delta)
	pose.free = look.free
	local pelvis = character:FindFirstChild("LowerTorso")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if throwing and pelvis and pelvis:IsA("BasePart") and humanoid then
		-- Her longer legs take a longer step, and her hips go as much further, so that a planted foot stays.
		local longer = PrincipalFigure.LEG / (AVATAR_LEG * humanoid.HipHeight / AVATAR_HIP)
		local moved = base:PointToObjectSpace(pelvis.Position) * Vector3.new(longer, 0, longer)
		pose.hips = turnOf("LowerTorso") + moved
	end
	local map = Workspace:FindFirstChild("Map")
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = if map then { map } else {}
	for _, side in { "Left", "Right" } do
		local upper, fore = armDirections(character, base, side)
		local limbs = pose.limbs
		limbs[side .. "UpperArm"] = base:VectorToObjectSpace(upper)
		limbs[side .. "LowerArm"] = base:VectorToObjectSpace(fore)
		limbs[side .. "UpperLeg"] = base:VectorToObjectSpace(direction(character, `{side}UpperLeg`, `{side}LowerLeg`))
		limbs[side .. "LowerLeg"] = base:VectorToObjectSpace(direction(character, `{side}LowerLeg`, `{side}Foot`))
		local ahead, amount = reachOf(character, base, side, 0.45, 0, 0)
		if ahead then
			local straight = base:VectorToObjectSpace(ahead)
			local aims = if reaches[character].holding
				then MODEL_HOLD
				else { UpperArm = straight, LowerArm = straight, Hand = straight }
			pose.reach[side] = { UpperArm = aims.UpperArm, LowerArm = aims.LowerArm, Hand = aims.Hand, amount = amount }
		end
		look.tuck[side] = approach(look.tuck[side], 0, LET_OUT * delta)
		-- Her sneak is made for her own legs, so there each joint counts and not the middles of the limbs.
		if quiet > 0 then
			for _, limb in { "UpperLeg", "LowerLeg" } do
				local name = side .. limb
				limbs[name] = limbs[name]:Lerp(-turnOf(name).UpVector, quiet).Unit
			end
			feet[side] = turnOf(side .. "Foot")
		end
	end
	-- While she holds someone, her free arm hangs at her side.
	look.hang = approach(look.hang, hangs(character), LET_OUT * delta)
	if look.hang > 0 then
		local mirror = Vector3.new(-1, 1, 1)
		pose.hang.Left = {
			UpperArm = HANG.UpperArm * mirror,
			LowerArm = HANG.LowerArm * mirror,
			Hand = HANG.Hand * mirror,
			amount = look.hang,
		}
	end
	for chain, share in look.ease do
		look.ease[chain] = approach(share, 0, LET_OUT * delta)
	end
	pose.tuck = look.tuck
	PrincipalFigure.pose(figure, base, pose)

	-- Posed first, to find her shoulder. As a reach, the arm is over the chase run and isn't drawn in
	-- from the wall.
	local onWall = wallArm(character, base, wall)
	if wall and onWall then
		local index, joints = figure.index, figure.joints
		local shoulder = base * figure.world[index[onWall .. "UpperArm"]].Position
		local length = joints[index[onWall .. "LowerArm"]].rest.Position.Magnitude
			+ joints[index[onWall .. "Hand"]].rest.Position.Magnitude
			+ HAND
		local aimed = base:VectorToObjectSpace(ontoWall(character, shoulder, wall, length))
		pose.reach[onWall] = { UpperArm = aimed, LowerArm = aimed, Hand = aimed, amount = 1 }
		PrincipalFigure.pose(figure, base, pose)
	end

	while map and drawIn(look, figure, pose, base, params) do
		PrincipalFigure.pose(figure, base, pose)
	end
end

local function pose(character: Model, look: Look, delta: number)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	local low = LowBody.isLow(character)
	local floor = ViewController.floorHeight(humanoid, root)
	local base = CFrame.new(root.Position.X, floor, root.Position.Z) * root.CFrame.Rotation
	local wall = if low then nil else WallRunState.contact(character, root)
	if look.own then
		poseOwn(character, look.own, base, floor, low, wall)
	end
	if look.figure then
		follow(character, look, root, low, delta)
		poseFigure(character, look, look.figure, base, low, wall, delta)
		local dim = dims[character] or 0
		if dim ~= look.dim then
			look.dim = dim
			PrincipalFigure.dim(look.figure, dim)
		end
	end
	hideAvatar(character, true)
end

local function update(delta: number)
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
		local look = looks[character] or build(character, own)
		looks[character] = look
		pose(character, look, delta)
	end
end

-- Reaches her right arm forward: amount from 0, as it is, to 1, straight out. close brings the hand in:
-- 0 is straight ahead of its shoulder, 1 is her middle, more is past it and less than 0 is outward.
-- holding puts it on the front of a held Student's shirt instead.
function ChaserLook.setReach(character: Model, amount: number, close: number, holding: boolean)
	reaches[character] = if amount > 0 then { amount = math.min(amount, 1), close = close, holding = holding } else nil
end

-- Where the palm of her right hand is on this screen, as last drawn.
function ChaserLook.palm(character: Model): Vector3?
	local look = looks[character]
	if look and look.figure then
		local figure = look.figure
		local hand = figure.world[figure.index.RightHand]
		return if hand then figure.root.CFrame * hand * Vector3.new(0, GRIP, 0) else nil
	elseif look and look.own then
		return look.own.limbs[2].hand.Position
	end
	return nil
end

-- Darkens her head on this screen: 0 is as it is, 1 is black.
function ChaserLook.setDim(character: Model, amount: number)
	dims[character] = if amount > 0 then math.min(amount, 1) else nil
end

-- Puts the look on a character that is no player's.
function ChaserLook.add(character: Model)
	standIns[character] = true
end

-- For test places only: what this screen shows of a character's figure.
function ChaserLook.shown(character: Model): { run: number, distance: number, mouth: number, figure: any }?
	local look = looks[character]
	return if look then { run = look.run, distance = look.distance, mouth = look.mouth, figure = look.figure } else nil
end

function ChaserLook.start()
	-- After the view, which shows the local body again every frame.
	RunService:BindToRenderStep("ChaserLook", Enum.RenderPriority.Camera.Value + 2, update)
end

return ChaserLook
