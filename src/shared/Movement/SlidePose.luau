-- How a body lying low is posed: the hips down, the torso tipped back and the legs stretched ahead,
-- the way it slides. Only joint transforms are written, which neither move nor collide anything.
-- The server uses this one. What players see is posed by BodyAnimator on each client.
local Authority = require(script.Parent.Authority)
local LowBody = require(script.Parent.LowBody)

local SlidePose = {}

local DROP = 1.7 -- studs the hips come down
local LEAN = math.rad(50) -- the torso, back from upright
local LEGS = math.rad(80) -- the legs, up from hanging straight down

-- The joints of an R15 body: the part that holds each, its name and how it is turned. Root's also
-- turns with the slide.
local JOINTS: { { any } } = {
	{ "LowerTorso", "Root", CFrame.identity },
	{ "UpperTorso", "Waist", CFrame.Angles(LEAN, 0, 0) },
	{ "LeftUpperLeg", "LeftHip", CFrame.Angles(LEGS, 0, 0) },
	{ "RightUpperLeg", "RightHip", CFrame.Angles(LEGS, 0, 0) },
	{ "LeftLowerLeg", "LeftKnee", CFrame.identity },
	{ "RightLowerLeg", "RightKnee", CFrame.identity },
	{ "LeftFoot", "LeftAnkle", CFrame.identity },
	{ "RightFoot", "RightAnkle", CFrame.identity },
}

-- The characters this side has posed, so that they are put back once.
local posed: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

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

-- Poses a character that lies low, and puts it back once it no longer does.
function SlidePose.apply(character: Model)
	local low = LowBody.isLow(character)
	if not low and not posed[character] then
		return
	end
	posed[character] = if low then true else nil

	-- The legs point the way of the slide, however the body is turned.
	local turn = 0
	local root = character:FindFirstChild("HumanoidRootPart")
	local yaw = character:GetAttribute("SlideYaw")
	if root and root:IsA("BasePart") and type(yaw) == "number" and character:GetAttribute("Sliding") == true then
		local right = root.CFrame.RightVector
		turn = yaw - math.atan2(-right.Z, right.X)
	end

	for _, entry in JOINTS do
		local part = character:FindFirstChild(entry[1])
		local joint = part and jointOf(part, entry[2])
		if not joint then
			continue
		end
		local transform = CFrame.identity
		if low then
			transform = entry[3]
			if entry[2] == "Root" then
				transform = CFrame.new(0, -DROP, 0) * CFrame.Angles(0, turn, 0)
			end
		end
		joint.Transform = transform
	end
end

-- Call once, on the server.
function SlidePose.start()
	Authority.bindPose(function(player: Player)
		if player.Character then
			SlidePose.apply(player.Character)
		end
	end)
end

return SlidePose
