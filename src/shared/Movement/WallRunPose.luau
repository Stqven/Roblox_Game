-- How the wall-side arm is posed in a wall run: straight from the shoulder, with the hand on the wall
-- a little ahead. Only joint transforms are written, which neither move nor collide anything.
local Authority = require(script.Parent.Authority)
local WallRunState = require(script.Parent.WallRunState)

local WallRunPose = {}

local HAND_GAP = 0.2 -- studs from the wall to the middle of the hand

-- The characters this side has posed, with the arm it posed, so that they are put back once.
local posed: { [Model]: string } = setmetatable({}, { __mode = "k" }) :: any

local function jointOf(part: Instance, name: string): any
	local found: Instance? = nil
	for _, child in part:GetChildren() do
		if child.Name == name then
			if child:IsA("AnimationConstraint") then
				return child
			elseif child:IsA("Motor6D") then
				found = child
			end
		end
	end
	return found
end

local function part(character: Model, name: string): BasePart?
	local found = character:FindFirstChild(name)
	return if found and found:IsA("BasePart") then found else nil
end

local function attachment(of: BasePart, name: string): Attachment?
	local found = of:FindFirstChild(name .. "RigAttachment")
	return if found and found:IsA("Attachment") then found else nil
end

-- The joints of one R15 arm, or nothing if one is missing.
local function joints(character: Model, side: string): { any }?
	local upper = part(character, side .. "UpperArm")
	local lower = part(character, side .. "LowerArm")
	local hand = part(character, side .. "Hand")
	if not upper or not lower or not hand then
		return nil
	end
	local shoulder = jointOf(upper, side .. "Shoulder")
	local elbow = jointOf(lower, side .. "Elbow")
	local wrist = jointOf(hand, side .. "Wrist")
	return if shoulder and elbow and wrist then { shoulder, elbow, wrist } else nil
end

local function restore(character: Model, side: string)
	for _, joint in joints(character, side) or {} do
		joint.Transform = CFrame.identity
	end
end

-- Aims one straight arm so that the hand ends on the wall's plane.
local function aim(character: Model, side: string, contact: WallRunState.Contact, ahead: Vector3)
	local found = joints(character, side)
	local torso = part(character, "UpperTorso")
	local upper = part(character, side .. "UpperArm")
	local lower = part(character, side .. "LowerArm")
	local hand = part(character, side .. "Hand")
	if not found or not torso or not upper or not lower or not hand then
		return
	end
	local shoulderTorso = attachment(torso, side .. "Shoulder")
	local shoulderArm = attachment(upper, side .. "Shoulder")
	local elbowUpper = attachment(upper, side .. "Elbow")
	local elbowLower = attachment(lower, side .. "Elbow")
	local wristLower = attachment(lower, side .. "Wrist")
	local wristHand = attachment(hand, side .. "Wrist")
	if not shoulderTorso or not shoulderArm or not elbowUpper or not elbowLower or not wristLower or not wristHand then
		return
	end

	-- From the shoulder to the middle of the hand, with the arm straight, in the upper arm's axes.
	local rest = (elbowUpper.Position - shoulderArm.Position)
		+ (wristLower.Position - elbowLower.Position)
		- wristHand.Position
	local frame = torso.CFrame * shoulderTorso.CFrame
	local normal = contact.normal
	local gap = (frame.Position - contact.position):Dot(normal) - HAND_GAP
	local towards = math.clamp(gap / rest.Magnitude, -1, 1)
	local forward = ahead - normal * ahead:Dot(normal)
	local wanted = -normal * towards + forward.Unit * math.sqrt(1 - towards * towards)

	local from = shoulderArm.CFrame.Rotation:Inverse() * rest
	local to = frame.Rotation:Inverse() * wanted
	found[1].Transform = CFrame.fromRotationBetweenVectors(from.Unit, to.Unit)
	found[2].Transform = CFrame.identity
	found[3].Transform = CFrame.identity
end

-- Poses a character that runs along a wall, and puts the arm back once it no longer does.
function WallRunPose.apply(character: Model)
	local root = part(character, "HumanoidRootPart")
	local contact = root and WallRunState.contact(character, root)
	local side: string? = nil
	if root and contact then
		side = if contact.normal:Dot(root.CFrame.RightVector) < 0 then "Right" else "Left"
	end
	local before = posed[character]
	if before and before ~= side then
		restore(character, before)
		posed[character] = nil
	end
	if not side or not contact then
		return
	end
	local yaw = character:GetAttribute("WallRunYaw")
	if type(yaw) == "number" then
		posed[character] = side
		aim(character, side, contact, Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)))
	end
end

-- Call once on the server and once on each client.
function WallRunPose.start()
	Authority.bindPose(function(player: Player)
		if player.Character then
			WallRunPose.apply(player.Character)
		end
	end)
end

return WallRunPose
