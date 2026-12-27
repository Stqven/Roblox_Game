-- A limp copy of a Student, on this client only. An unseen body of simple shapes is joined so that it
-- only bends the way a body does, and the avatar's own parts are worn over it. It is a picture: the
-- real character takes no part in it, so nothing here can decide a catch.
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Ragdoll = {}

local FLOOR_SIZE = Vector3.new(80, 2, 80)

export type Ragdoll = { model: Model, parts: { [string]: Part }, middle: Vector3 }

local GROUP = "Thrown" -- registered by BodyService: it meets the map and itself, and no character
local WORN_GROUP = "ThrownLook" -- also from BodyService. It meets nothing
local BACK_ROOM = 0.7 -- studs from the wall to the middle of the chest
local FOOT_SLIP = 25 -- studs/s^2 for the whole body, on each foot
local JOINED = 2.9 -- studs up from the floor, about the middle of the body

type Spec = { any }

-- Name, size and centre while standing. The floor is zero and -Z is forwards.
local PARTS: { Spec } = {
	{ "LowerTorso", Vector3.new(1.1, 0.5, 0.65), Vector3.new(0, 2.45, 0) },
	{ "UpperTorso", Vector3.new(1.3, 1.3, 0.7), Vector3.new(0, 3.35, 0) },
	{ "Head", Vector3.new(1.05, 1.1, 1.05), Vector3.new(0, 4.6, 0) },
	{ "LeftUpperArm", Vector3.new(0.38, 0.95, 0.38), Vector3.new(-0.86, 3.42, 0) },
	{ "LeftLowerArm", Vector3.new(0.34, 1.05, 0.34), Vector3.new(-0.86, 2.4, 0) },
	{ "RightUpperArm", Vector3.new(0.38, 0.95, 0.38), Vector3.new(0.86, 3.42, 0) },
	{ "RightLowerArm", Vector3.new(0.34, 1.05, 0.34), Vector3.new(0.86, 2.4, 0) },
	{ "LeftUpperLeg", Vector3.new(0.48, 1.1, 0.48), Vector3.new(-0.3, 1.66, 0) },
	{ "LeftLowerLeg", Vector3.new(0.44, 1.1, 0.44), Vector3.new(-0.3, 0.56, 0) },
	{ "RightUpperLeg", Vector3.new(0.48, 1.1, 0.48), Vector3.new(0.3, 1.66, 0) },
	{ "RightLowerLeg", Vector3.new(0.44, 1.1, 0.44), Vector3.new(0.3, 0.56, 0) },
}

-- Ball joints: parent, child, joint point, the middle of the cone the child may point into, the way
-- the child points standing, half angle of the cone and twist either way, in degrees.
local UP, DOWN = Vector3.yAxis, -Vector3.yAxis
local BALLS: { Spec } = {
	{ "LowerTorso", "UpperTorso", Vector3.new(0, 2.7, 0), Vector3.new(0, 1, -0.2), UP, 25, 20 },
	{ "UpperTorso", "Head", Vector3.new(0, 4.02, 0), Vector3.new(0, 1, -0.1), UP, 30, 35 },
	{ "UpperTorso", "LeftUpperArm", Vector3.new(-0.82, 3.88, 0), Vector3.new(-0.6, -0.6, -0.55), DOWN, 80, 60 },
	{ "UpperTorso", "RightUpperArm", Vector3.new(0.82, 3.88, 0), Vector3.new(0.6, -0.6, -0.55), DOWN, 80, 60 },
	{ "LowerTorso", "LeftUpperLeg", Vector3.new(-0.3, 2.22, 0), Vector3.new(-0.1, -0.6, -0.8), DOWN, 55, 25 },
	{ "LowerTorso", "RightUpperLeg", Vector3.new(0.3, 2.22, 0), Vector3.new(0.1, -0.6, -0.8), DOWN, 55, 25 },
}

-- Elbows and knees: parent, child, joint point and the middle of the bend in degrees. Positive
-- swings the lower limb forwards. Each may turn BEND either side of the middle, so from straight to
-- bent and never past straight.
local BEND = 70
local HINGES: { Spec } = {
	{ "LeftUpperArm", "LeftLowerArm", Vector3.new(-0.86, 2.93, 0), 70 },
	{ "RightUpperArm", "RightLowerArm", Vector3.new(0.86, 2.93, 0), 70 },
	{ "LeftUpperLeg", "LeftLowerLeg", Vector3.new(-0.3, 1.11, 0), -70 },
	{ "RightUpperLeg", "RightLowerLeg", Vector3.new(0.3, 1.11, 0), -70 },
}

-- Which simple shape wears each avatar part, and how far below its middle.
local WORN: { [string]: { any } } = {
	LeftHand = { "LeftLowerArm", 0.62 },
	RightHand = { "RightLowerArm", 0.62 },
	LeftFoot = { "LeftLowerLeg", 0.5 },
	RightFoot = { "RightLowerLeg", 0.5 },
	-- The bodies of older avatars.
	Torso = { "UpperTorso", 0.3 },
	["Left Arm"] = { "LeftUpperArm", 0.5 },
	["Right Arm"] = { "RightUpperArm", 0.5 },
	["Left Leg"] = { "LeftUpperLeg", 0.5 },
	["Right Leg"] = { "RightUpperLeg", 0.5 },
}

-- A frame whose X axis, the one a constraint turns about or points its cone along, is axis.
local function axisFrame(position: Vector3, axis: Vector3, reference: Vector3): CFrame
	local x = axis.Unit
	local y = reference - x * reference:Dot(x)
	if y.Magnitude < 0.05 then
		y = Vector3.zAxis - x * x.Z
	end
	return CFrame.fromMatrix(position, x, y.Unit)
end

local function attach(part: BasePart, world: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.CFrame = part.CFrame:ToObjectSpace(world)
	attachment.Parent = part
	return attachment
end

local function ignore(a: BasePart, b: BasePart)
	local rule = Instance.new("NoCollisionConstraint")
	rule.Part0, rule.Part1 = a, b
	rule.Parent = a
end

-- Only this client has the body, so there is nothing to predict. With prediction on, every correction
-- from the server would put it back to where it was a moment ago.
local function leaveOut(model: Model)
	for _, instance in model:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Constraint") then
			RunService:SetPredictionMode(instance, Enum.PredictionMode.Off)
		end
	end
end

-- Dresses the simple body in copies of the avatar's parts.
local function dress(model: Model, parts: { [string]: Part }, character: Model)
	character.Archivable = true
	local copy = character:Clone()
	character.Archivable = false
	for _, instance in copy:GetDescendants() do
		if
			instance:IsA("BaseScript")
			or instance:IsA("JointInstance")
			or instance:IsA("Constraint")
			or instance:IsA("AudioPlayer")
			or instance:IsA("AudioEmitter")
			or instance:IsA("Sound")
		then
			instance:Destroy()
		end
	end

	local bodies: { [string]: BasePart } = {}
	local function wear(part: BasePart, on: BasePart, offset: CFrame)
		part.Anchored = false
		part.Massless = true
		-- The Humanoid turns the torso's collisions back on, so the group is what keeps it from
		-- pushing players.
		part.CanCollide = false
		part.CollisionGroup = WORN_GROUP
		part.CanTouch = false
		part.CanQuery = false
		part.CFrame = on.CFrame * offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = on, part
		weld.Parent = part
	end
	for _, child in copy:GetChildren() do
		if not child:IsA("BasePart") then
			continue
		end
		local worn = WORN[child.Name]
		local on = parts[if worn then worn[1] else child.Name]
		if on then
			bodies[child.Name] = child
			wear(child, on, CFrame.new(0, if worn then -worn[2] else 0, 0))
		else
			child:Destroy()
		end
	end
	for _, child in copy:GetChildren() do
		local handle = if child:IsA("Accessory") then child:FindFirstChild("Handle") else nil
		if not handle or not handle:IsA("BasePart") then
			continue
		end
		-- An accessory sits where its attachment meets the one of the same name on the body.
		local own = handle:FindFirstChildOfClass("Attachment")
		for _, body in bodies do
			local match = own and body:FindFirstChild(own.Name)
			if own and match and match:IsA("Attachment") then
				wear(handle, body, match.CFrame * own.CFrame:Inverse())
				break
			end
		end
	end
	-- Kept because clothes and skin colours need it. It must not try to stand up.
	local humanoid = copy:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.EvaluateStateMachine = false
		humanoid.RequiresNeck = false
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	copy.Name = "Worn"
	copy.Parent = model
end

-- stand is on the floor under the Student, turned the way they face.
function Ragdoll.new(character: Model, stand: CFrame): Ragdoll
	local model = Instance.new("Model")
	model.Name = "ThrownStudent"
	local parts: { [string]: Part } = {}
	for _, spec in PARTS do
		local part = Instance.new("Part")
		part.Name = spec[1]
		part.Size = spec[2]
		part.CFrame = stand * CFrame.new(spec[3])
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.CollisionGroup = GROUP
		-- No bounce, so a throw ends where it hits.
		part.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0.6, 0, 1, 100)
		part.Parent = model
		parts[spec[1]] = part
	end
	-- A floor of its own, because no other floor meets the group.
	local floor = Instance.new("Part")
	floor.Name = "Floor"
	floor.Size = FLOOR_SIZE
	floor.CFrame = CFrame.new(stand.Position - Vector3.new(0, FLOOR_SIZE.Y / 2, 0))
	floor.Transparency = 1
	floor.Anchored = true
	floor.CanQuery = false
	floor.CanTouch = false
	floor.CollisionGroup = GROUP
	floor.Parent = model
	dress(model, parts, character)
	model.Parent = Workspace
	leaveOut(model)
	return { model = model, parts = parts, middle = Vector3.new(0, JOINED, 0) }
end

-- Held still, before the throw.
function Ragdoll.pose(ragdoll: Ragdoll, stand: CFrame)
	for _, spec in PARTS do
		ragdoll.parts[spec[1]].CFrame = stand * CFrame.new(spec[3])
	end
end

-- Joins the parts where they stand now and lets them go, turning as one body at spin.
function Ragdoll.throw(ragdoll: Ragdoll, stand: CFrame, velocity: Vector3, spin: Vector3)
	Ragdoll.pose(ragdoll, stand)
	local parts = ragdoll.parts
	local right = stand.RightVector

	for _, spec in BALLS do
		local from, to = parts[spec[1]], parts[spec[2]]
		local at = stand * spec[3]
		local cone = stand:VectorToWorldSpace(spec[4])
		local limb = stand:VectorToWorldSpace(spec[5])
		local joint = Instance.new("BallSocketConstraint")
		joint.Attachment0 = attach(from, axisFrame(at, cone, right))
		joint.Attachment1 = attach(to, axisFrame(at, limb, right))
		joint.LimitsEnabled = true
		joint.UpperAngle = spec[6]
		joint.TwistLimitsEnabled = true
		joint.TwistLowerAngle = -spec[7]
		joint.TwistUpperAngle = spec[7]
		joint.MaxFrictionTorque = 8
		joint.Parent = from
		ignore(from, to)
	end
	for _, spec in HINGES do
		local from, to = parts[spec[1]], parts[spec[2]]
		local rest = axisFrame(stand * spec[3], right, stand.UpVector)
		local joint = Instance.new("HingeConstraint")
		-- The limits are centred on the upper limb's frame, turned to the middle of the bend,
		-- so they don't depend on which way the engine counts the angle.
		joint.Attachment0 = attach(from, rest * CFrame.Angles(math.rad(spec[4]), 0, 0))
		joint.Attachment1 = attach(to, rest)
		joint.LimitsEnabled = true
		joint.LowerAngle = -BEND
		joint.UpperAngle = BEND
		joint.Parent = from
		ignore(from, to)
	end
	for _, side in { "Left", "Right" } do
		ignore(parts.LowerTorso, parts[side .. "UpperArm"])
		ignore(parts.UpperTorso, parts[side .. "UpperLeg"])
	end
	leaveOut(ragdoll.model)
	local middle = stand * ragdoll.middle
	for _, part in parts do
		part.CanCollide = true
		part.Anchored = false
	end
	for _, part in parts do
		part.AssemblyLinearVelocity = velocity + spin:Cross(part.Position - middle)
		part.AssemblyAngularVelocity = spin
	end
end

-- Takes most of the speed out of the body when it lands.
function Ragdoll.settle(ragdoll: Ragdoll, keep: number)
	for _, part in ragdoll.parts do
		part.AssemblyLinearVelocity *= keep
		part.AssemblyAngularVelocity *= keep
	end
end

-- It has hit a wall back first, travelling along aim. Its speed goes, its legs kick out and it is
-- eased down the wall to sit against it, its torso held loosely upright.
function Ragdoll.slump(ragdoll: Ragdoll, aim: Vector3)
	local parts = ragdoll.parts
	local mass = 0
	for name, part in parts do
		mass += part:GetMass()
		part.AssemblyAngularVelocity *= 0.15
		if string.find(name, "Leg") then
			-- Up a little too, so that the feet leave the floor and it can't stay standing.
			part.AssemblyLinearVelocity = aim * (if string.find(name, "Lower") then -18 else -9) + Vector3.new(0, 6, 0)
		else
			local falling = math.min(part.AssemblyLinearVelocity.Y, 0)
			part.AssemblyLinearVelocity = Vector3.new(aim.X * 3, falling * 0.3, aim.Z * 3)
		end
	end

	local facing = CFrame.lookAt(Vector3.zero, -aim)
	-- Radians of lean. Positive leans towards the wall.
	local leans: { Spec } = { { "LowerTorso", 0.25 }, { "UpperTorso", -0.05 } }
	for _, spec in leans do
		local name, lean = spec[1], spec[2]
		local upright = Instance.new("Attachment")
		upright.Parent = parts[name]
		local align = Instance.new("AlignOrientation")
		align.Mode = Enum.OrientationAlignmentMode.OneAttachment
		align.Attachment0 = upright
		align.CFrame = facing * CFrame.Angles(lean, 0, 0)
		align.MaxTorque = 500
		align.Responsiveness = 25
		align.Parent = parts[name]
	end
	-- Its feet slip out from under it, or it would stay standing against the wall.
	for _, name in { "LeftLowerLeg", "RightLowerLeg" } do
		local leg = parts[name]
		leg.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 100)
		local foot = Instance.new("Attachment")
		foot.Position = Vector3.new(0, -leg.Size.Y / 2, 0)
		foot.Parent = leg
		local slip = Instance.new("VectorForce")
		slip.Name = "Slip"
		slip.Attachment0 = foot
		slip.RelativeTo = Enum.ActuatorRelativeTo.World
		slip.Force = -aim * mass * FOOT_SLIP
		slip.Parent = leg
	end
	local against = Instance.new("Attachment")
	against.Parent = parts.UpperTorso
	local push = Instance.new("VectorForce")
	push.Attachment0 = against
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.ApplyAtCenterOfMass = true
	push.Force = aim * mass * 25
	push.Parent = parts.UpperTorso
	leaveOut(ragdoll.model)
end

-- Keeps its back near the wall, which is gap studs ahead of its chest, while the feet slip.
function Ragdoll.lean(ragdoll: Ragdoll, aim: Vector3, gap: number)
	local speed = math.clamp((gap - BACK_ROOM) * 12, -4, 10)
	for _, name in { "UpperTorso", "LowerTorso" } do
		local part = ragdoll.parts[name]
		local now = part.AssemblyLinearVelocity
		part.AssemblyLinearVelocity = now + aim * (speed - now:Dot(aim))
	end
end

-- Once it is down, its feet stop slipping, or it would slide away from the wall.
function Ragdoll.sit(ragdoll: Ragdoll)
	for _, name in { "LeftLowerLeg", "RightLowerLeg" } do
		local leg = ragdoll.parts[name]
		local slip = leg:FindFirstChild("Slip")
		if slip then
			slip:Destroy()
			leg.CustomPhysicalProperties = PhysicalProperties.new(0.7, 1, 0, 100, 100)
		end
	end
end

-- Moves the whole body, and takes out its speed the other way.
function Ragdoll.shift(ragdoll: Ragdoll, by: Vector3)
	local normal = by.Unit
	for _, part in ragdoll.parts do
		part.CFrame += by
		part.AssemblyLinearVelocity -= normal * math.min(part.AssemblyLinearVelocity:Dot(normal), 0)
	end
end

return Ragdoll
