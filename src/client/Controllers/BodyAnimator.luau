-- Moves every player's body with our own clips, instead of Roblox's standard ones. Each screen works it
-- out by itself from where the bodies are. Only joint transforms are written, which neither move nor
-- collide anything, so it can't affect movement, prediction, or what the server checks.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local BodyMotion = require(script.Parent.Parent.BodyMotion)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)
local Slide = require(ReplicatedStorage.Shared.Movement.Slide)
local SlideState = require(ReplicatedStorage.Shared.Movement.SlideState)
local WallRunPose = require(ReplicatedStorage.Shared.Movement.WallRunPose)

local BodyAnimator = {}

local JOINTS: { [string]: string } = {
	LowerTorso = "Root",
	UpperTorso = "Waist",
	Head = "Neck",
	LeftUpperArm = "LeftShoulder",
	LeftLowerArm = "LeftElbow",
	LeftHand = "LeftWrist",
	RightUpperArm = "RightShoulder",
	RightLowerArm = "RightElbow",
	RightHand = "RightWrist",
	LeftUpperLeg = "LeftHip",
	LeftLowerLeg = "LeftKnee",
	LeftFoot = "LeftAnkle",
	RightUpperLeg = "RightHip",
	RightLowerLeg = "RightKnee",
	RightFoot = "RightAnkle",
}
local HIP_HEIGHT = 1.8 -- studs, of the body the clips were made on
local BODY_HEIGHT = 5.6 -- studs, standing
local TIGHT_AHEAD = { 0, 0.05, 0.1, 0.15, 0.2 } -- s of travel to look for a low gap
local OFF_FLOOR = 0.6 -- studs under the feet that count as in the air
local MOVED = 90 -- studs a second. Faster than this it was placed there

type Body = {
	joints: { [string]: any },
	state: BodyMotion.State,
	at: Vector3?,
	time: number,
	act: string?, -- a grab, a throw or noticing a noise
	actAt: number,
	stride: number,
	pose: BodyMotion.Pose?,
	pause: number?, -- the start of the pause after a cancelled slide that it shows, on the step's clock
	pauseAt: number, -- when that began, by this screen
}
local bodies: { [Model]: Body } = setmetatable({}, { __mode = "k" }) :: any

local function findJoints(character: Model): { [string]: any }
	local joints = {}
	for partName, name in JOINTS do
		local part = character:FindFirstChild(partName)
		if not part then
			continue
		end
		for _, child in part:GetChildren() do
			-- A body can have both kinds, and then the constraint is the one in use.
			if child.Name == name and (child:IsA("AnimationConstraint") or child:IsA("Motor6D")) then
				if child:IsA("AnimationConstraint") or not joints[partName] then
					joints[partName] = child
				end
			end
		end
	end
	return joints
end

-- Whether every joint is still in use. An avatar that is still loading swaps its limbs.
local function isWhole(joints: { [string]: any }): boolean
	for part in JOINTS do
		local joint = joints[part]
		if not joint or not joint.Parent or not joint.Parent.Parent then
			return false
		end
	end
	return true
end

local function isGrounded(character: Model, humanoid: Humanoid, root: BasePart): boolean
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	local down = root.Size.Y / 2 + humanoid.HipHeight + OFF_FLOOR
	return Workspace:Raycast(root.Position, Vector3.new(0, -down, 0), params) ~= nil
end

-- Whether a standing body would meet the map here, or a moment further on.
local function isTight(humanoid: Humanoid, root: BasePart, velocity: Vector3): boolean
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	local middle = LowBody.middle(humanoid, root)
	local up = Vector3.new(0, LowBody.floorHeight(humanoid, root) + BODY_HEIGHT - middle.Y, 0)
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	for _, ahead in TIGHT_AHEAD do
		if Workspace:Raycast(middle + flat * ahead, up, params) then
			return true
		end
	end
	return false
end

local function slideTurn(character: Model, root: BasePart): number
	local yaw = character:GetAttribute("SlideYaw")
	if type(yaw) ~= "number" or character:GetAttribute("Sliding") ~= true then
		return 0
	end
	-- The legs point the way of the slide, however the body is turned.
	local right = root.CFrame.RightVector
	return yaw - math.atan2(-right.Z, right.X)
end

-- What the attributes on a player and their character say for BodyMotion: whether she does her quiet walk,
-- has spotted someone, and is too busy to show it. The server sets them, so every screen can see them.
-- Nobody sneaks with a Student in their hand: the hold has its own pose.
function BodyAnimator.read(player: Instance, character: Instance, acting: boolean): (boolean, boolean, boolean)
	local held = character:GetAttribute("ActionsHeld")
	local holding = player:GetAttribute("Holding") == true
	local quiet = type(held) == "number" and Actions.has(held, "Quiet") and not holding
	local chasing = character:GetAttribute("SpottedChase") == true
	return quiet, chasing, acting or holding or character:GetAttribute("WallRunning") == true
end

-- How far a body has got up from a cancelled slide, or nil if it isn't at it. Another player's pause
-- is counted from when this screen hears of it, because it hears late.
local function standingUp(character: Model, body: Body, own: boolean, now: number): number?
	local startedAt = SlideState.standUpStartedAt(character)
	if not startedAt then
		return nil
	end
	if own then
		return Slide.standShare(startedAt, now)
	end
	if body.pause ~= startedAt then
		body.pause, body.pauseAt = startedAt, now
	end
	return Slide.standShare(body.pauseAt, now)
end

local function update(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	if humanoid.RigType ~= Enum.HumanoidRigType.R15 or humanoid.Health <= 0 then
		return
	end
	local now = time()
	local known = bodies[character]
	local body: Body = known
		or { joints = {}, state = BodyMotion.new(), time = now, actAt = 0, stride = 1, pauseAt = 0 }
	bodies[character] = body
	if not isWhole(body.joints) then
		body.joints = findJoints(character)
	end

	-- After a correction the same moment runs again. It is posed again, but time doesn't pass twice.
	local delta = math.min(now - body.time, 0.1)
	if delta > 0 or not body.pose then
		local velocity = if body.at and delta > 0 then (root.Position - body.at) / delta else Vector3.zero
		if velocity.Magnitude > MOVED then
			velocity = Vector3.zero
		end
		body.at, body.time = root.Position, now
		local low = LowBody.isLow(character)
		local quiet, chasing, busy = BodyAnimator.read(player, character, body.act ~= nil)
		local made = BodyMotion.step(body.state, {
			velocity = root.CFrame:VectorToObjectSpace(velocity),
			low = low,
			tight = low and isTight(humanoid, root, velocity),
			slideTurn = slideTurn(character, root),
			grounded = isGrounded(character, humanoid, root),
			held = player:GetAttribute("Status") == "Grabbed",
			own = player == Players.LocalPlayer,
			standUp = standingUp(character, body, player == Players.LocalPlayer, now),
			hers = player:GetAttribute("Role") == "Chaser",
			quiet = quiet,
			chasing = chasing,
			busy = busy,
		}, math.max(delta, 0))
		if body.act then
			local sneak = BodyMotion.sneaking(body.state)
			if not BodyMotion.act(made, body.act, os.clock() - body.actAt, body.stride, sneak) then
				body.act = nil
			end
		end
		body.pose = made
	end
	local pose = body.pose :: BodyMotion.Pose
	for part, joint in body.joints do
		local turn = pose.turns[part]
		joint.Transform = if part == "LowerTorso" then turn + pose.hips * (humanoid.HipHeight / HIP_HEIGHT) else turn
	end
	-- Over the clips, which put the arm back once the run is over. A grab or a throw comes first.
	if not body.act then
		WallRunPose.apply(character)
	end
end

-- For other views of the same steps: from 0 to 1, where the left foot lands at 0 and the right at 0.5.
function BodyAnimator.phase(character: Model): number
	local body = bodies[character]
	return if body then body.state.phase else 0
end

-- How much of her sneak a body shows, from 0 to 1.
function BodyAnimator.sneaking(character: Model): number
	local body = bodies[character]
	return if body then BodyMotion.sneaking(body.state) else 0
end

-- For test places only: whether a body is reacting to someone she spotted.
function BodyAnimator.spotting(character: Model): boolean
	local body = bodies[character]
	return body ~= nil and BodyMotion.spotting(body.state)
end

-- Starts a grab or a throw on a body, or stops it with nil. stride, from 0 to 1, is how much room a
-- throw has for its step. "Notice" is ready for when she can hear a noise. Nothing starts it yet, and
-- it must not be started while acting returns something else, or in a wall run, whose hand it would lift.
function BodyAnimator.act(character: Model, name: string?, stride: number?)
	local body = bodies[character]
	if body then
		body.act, body.actAt, body.stride = name, os.clock(), stride or 1
	end
end

-- What a body is in the middle of, and for how many seconds.
function BodyAnimator.acting(character: Model): (string?, number)
	local body = bodies[character]
	if body and body.act then
		return body.act, os.clock() - body.actAt
	end
	return nil, 0
end

function BodyAnimator.start()
	Authority.bindPose(update)
end

return BodyAnimator
