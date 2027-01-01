-- The principal's model: how her bones are turned, in her own space, where the floor under her is the
-- origin and -Z is ahead. It knows nothing about players: ChaserLook tells it what to show.
--
-- She has two poses, mixed by `run`. One copies the limbs of the avatar she is drawn over. The other is
-- the chase run made in Blender, which goes by distance and not by time, so her feet don't skate.
local Frames = require(script.Parent.ChaseRunFrames)

local PrincipalFigure = {}

local TEMPLATE = script.Parent:WaitForChild("Principal") :: Model
local RUN_SPEED = 27 -- studs a second that the run was made for
PrincipalFigure.LOOP = RUN_SPEED * Frames.seconds -- studs that one loop covers

local DOWN = -Vector3.yAxis
local ANKLE = 0.35 -- studs above the floor
local LUNGE = 1.3 -- studs her hips may sink in a throw
local SINK, QUIET_SINK = 0.6, 1 -- studs they may sink in her steps, and in her sneak
PrincipalFigure.LEG = 3.25 -- studs, from her hip to her ankle
local LEG_ROOM = 0.42 -- from the middle of her leg to the cloth
-- How far to its side a leg pushes the cloth: fully, and then less and less.
local LEG_WIDE, LEG_FADE = 0.55, 0.7
-- In her sneak the knees come up high, so the cloth goes round them: from the middle of a leg to the
-- cloth, how it hangs with no leg near it, and the furthest it goes out, in studs and radians.
local ROUND, HANG, MOST = 0.7, 0.07, 1.75
local COLUMNS = 10 -- chains of bones round the skirt
-- Lying low: tipped back round her feet, raised so that her back is on the floor.
local LOW = CFrame.new(0, 0.9, -3) * CFrame.Angles(math.rad(82), 0, 0)
-- Her dress is widest beside her elbows, so an upper arm that hangs keeps this far out for each stud down.
local ARM_CLEAR = 0.52
local HANGING = 0.5 -- how far down it points, from 0 to 1, for all of that. A raised arm is left alone
-- An arm drawn in, beside a wall.
local TUCKED = Vector3.new(0.1, -1, -0.06).Unit

-- Where an arm points, and how much of the way there it goes, from 0 to 1.
export type Aimed = { UpperArm: Vector3, LowerArm: Vector3, Hand: Vector3, amount: number }
export type Pose = {
	run: number, -- 0 copies the avatar, 1 is the chase run
	distance: number, -- studs run so far
	mouth: number, -- 0 shut, 1 wide open
	low: boolean,
	lean: CFrame, -- the avatar's chest
	turn: CFrame, -- the avatar's head
	hips: CFrame?, -- how far her hips turn and move, for a throw
	limbs: { [string]: Vector3 }, -- by bone, the way the avatar's limb points
	quiet: number?, -- how much of her sneak is in it, from 0 to 1
	free: number?, -- how far her arms may go over her dress, from 0 to 1, as in a throw
	feet: { [string]: CFrame }?, -- by side, how the avatar's foot is turned, for the sneak
	reach: { [string]: Aimed }, -- by side
	hang: { [string]: Aimed }, -- the same, but a wall still draws the arm in
	tuck: { [string]: number }, -- by side, from 0 to 1
	-- How much of the run is left out, from 0 to 1, by chain: see chainOf.
	ease: { [string]: number },
}

type Joint = { bone: Bone, up: number, rest: CFrame, turns: { CFrame }, chain: string }
export type Figure = {
	model: Model,
	root: BasePart,
	joints: { Joint },
	index: { [string]: number },
	-- In her own space, as last posed. A caller may read these.
	world: { CFrame },
	skirt: { Vector3 }, -- the way out of each chain
}

local function numbers(text: string): { number }
	local list = {}
	for value in string.gmatch(text, "-?%d+") do
		table.insert(list, (tonumber(value) :: number) / 10000)
	end
	return list
end

local runTurns: { [string]: { CFrame } } = {}
for name, text in Frames.turns :: { [string]: string } do
	local turns = numbers(text)
	local moved = (Frames.moves :: { [string]: string })[name]
	local moves = moved and numbers(moved)
	local list = {}
	for frame = 0, Frames.frames - 1 do
		local t, m = frame * 4, frame * 3
		list[frame + 1] = CFrame.new(
			if moves then moves[m + 1] else 0,
			if moves then moves[m + 2] else 0,
			if moves then moves[m + 3] else 0,
			turns[t + 1],
			turns[t + 2],
			turns[t + 3],
			turns[t + 4]
		)
	end
	runTurns[name] = list
end

-- What a bone belongs to: Skirt0 to Skirt9, Hair0 to Hair5, LeftLeg, RightLeg, or nothing.
local function chainOf(name: string): string
	local side = string.match(name, "^(%a+)UpperLeg$") or string.match(name, "^(%a+)LowerLeg$")
	side = side or string.match(name, "^(%a+)Foot$")
	return if side then `{side}Leg` else string.match(name, "^%a+%d") or ""
end

function PrincipalFigure.new(parent: Instance): Figure
	local model = TEMPLATE:Clone()
	local root = model:FindFirstChild("RootPart") :: BasePart
	local joints: { Joint } = {}
	local index: { [string]: number } = {}
	local function add(bone: Bone, up: number)
		local at = #joints + 1
		joints[at] =
			{ bone = bone, up = up, rest = bone.CFrame, turns = runTurns[bone.Name], chain = chainOf(bone.Name) }
		index[bone.Name] = at
		for _, child in bone:GetChildren() do
			if child:IsA("Bone") then
				add(child, at)
			end
		end
	end
	add(root:FindFirstChild("Root") :: Bone, 0)
	local skirt = {}
	for column = 0, COLUMNS - 1 do
		local top = joints[index[`Skirt{column}A`]].rest.Position
		skirt[column + 1] = (top * Vector3.new(1, 0, 1)).Unit
	end
	-- The meshes follow her bones only while they are joined to the part that holds them.
	for _, mesh in model:GetChildren() do
		if mesh:IsA("MeshPart") then
			local joint = Instance.new("Motor6D")
			joint.C0 = root.CFrame:ToObjectSpace(mesh.CFrame)
			joint.Part0 = root
			joint.Part1 = mesh
			joint.Parent = mesh
		end
	end
	model.Parent = parent
	return { model = model, root = root, joints = joints, index = index, world = {}, skirt = skirt }
end

-- The shortest turn from one direction to another, or a share of it.
local function between(from: Vector3, to: Vector3, share: number): CFrame
	local axis = from:Cross(to)
	if axis.Magnitude < 1e-4 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis.Unit, from:Angle(to) * share)
end

local function runTurn(joint: Joint, distance: number): CFrame
	local at = (distance / PrincipalFigure.LOOP % 1) * Frames.frames
	local frame = math.floor(at)
	return joint.turns[frame % Frames.frames + 1]:Lerp(joint.turns[(frame + 1) % Frames.frames + 1], at - frame)
end

-- Poses her standing at `base`, on the floor and facing its LookVector.
function PrincipalFigure.pose(figure: Figure, base: CFrame, pose: Pose)
	local joints, index, world = figure.joints, figure.index, figure.world
	local turns: { CFrame } = table.create(#joints, CFrame.identity)

	-- Where a bone is, once those above it are placed.
	local function place(at: number)
		local joint = joints[at]
		local up = if joint.up > 0 then world[joint.up] else CFrame.identity
		world[at] = up * joint.rest * turns[at]
	end
	local function placeAll()
		for at in joints do
			place(at)
		end
	end
	-- Points a bone, which runs along its Y axis, a share of the way to a direction.
	local function aim(name: string, direction: Vector3, share: number)
		local at = index[name]
		place(at)
		local now = world[at]
		local wanted = between(now.UpVector, direction, share) * now.Rotation
		local joint = joints[at]
		turns[at] = CFrame.new(turns[at].Position) * (world[joint.up] * joint.rest).Rotation:Inverse() * wanted
		place(at)
	end

	-- As the avatar moves.
	local quiet = pose.quiet or 0
	local hips = pose.hips or CFrame.identity
	turns[index.Root] = hips
	turns[index.UpperTorso] = hips.Rotation:Inverse() * pose.lean
	turns[index.Head] = pose.lean:Inverse() * pose.turn
	placeAll()
	local lowest = math.huge
	for _, side in { "Left", "Right" } do
		for _, limb in { "UpperArm", "LowerArm", "UpperLeg", "LowerLeg" } do
			local name = side .. limb
			local direction = pose.limbs[name]
			if direction and limb == "UpperArm" then
				local sign = if side == "Left" then -1 else 1
				local hanging = math.clamp(-direction.Y / HANGING, 0, 1) * (1 - (pose.free or 0))
				local short = math.max(-direction.Y * ARM_CLEAR - direction.X * sign, 0)
				direction = (direction + Vector3.new(short * hanging * sign, 0, 0)).Unit
			end
			if direction then
				aim(name, direction, 1)
			end
		end
		place(index[side .. "Hand"])
		local foot = index[side .. "Foot"]
		local shin = world[index[side .. "LowerLeg"]]
		local height = shin.Position.Y + shin.UpVector.Y * joints[foot].rest.Position.Y
		lowest = math.min(lowest, height)
	end
	-- Her legs are longer than the avatar's, so she is lowered or raised until a foot is on the floor.
	local settle = math.clamp(ANKLE - lowest, if pose.hips then -LUNGE else -(SINK + (QUIET_SINK - SINK) * quiet), 0.6)
	turns[index.Root] = CFrame.new(0, settle, 0) * hips
	placeAll()
	for _, side in { "Left", "Right" } do
		local foot = side .. "Foot"
		local rest = (joints[index[side .. "UpperLeg"]].rest * joints[index[foot]].rest).UpVector
		-- Flat on the floor, and hanging as it lifts.
		local lift = (world[index[foot]].Position.Y - ANKLE) / 0.6
		aim(foot, rest, math.clamp(1 - lift, 0.3, 1))
		local turned = pose.feet and pose.feet[side]
		if turned and quiet > 0 then
			-- She sneaks on her toes.
			aim(foot, turned * rest, quiet)
		end
	end

	if pose.run > 0 then
		for at, joint in joints do
			local running = runTurn(joint, pose.distance)
			turns[at] = turns[at]:Lerp(running, pose.run * (1 - (pose.ease[joint.chain] or 0)))
		end
		placeAll()
	end

	-- The skirt keeps clear of her legs. The run has its own.
	if pose.run < 1 then
		for column, rested in figure.skirt do
			local out = hips.Rotation * rested
			local across = Vector3.new(-out.Z, 0, out.X)
			for _, half in { { "A", "LowerLeg" }, { "B", "Foot" } } do
				local name = `Skirt{column - 1}{half[1]}`
				place(index[name])
				local top = world[index[name]]
				local rest = top.UpVector
				local angle = math.atan2(rest:Dot(out), -rest.Y)
				local wanted, sneak = angle, HANG
				for _, side in { "Left", "Right" } do
					if quiet > 0 then
						local knee, ankle =
							world[index[side .. "LowerLeg"]].Position, world[index[side .. "Foot"]].Position
						for _, spot in if half[1] == "A" then { knee } else { knee:Lerp(ankle, 0.5), ankle } do
							local way = spot - top.Position
							local far = Vector2.new(way:Dot(out), way.Y).Magnitude
							local round = math.asin(math.min(ROUND / math.max(far, 0.01), 1))
							local clear = math.min(math.atan2(way:Dot(out), -way.Y) + round, MOST)
							local aside = math.max(0, math.abs((spot - hips.Position):Dot(across)) - LEG_WIDE)
								/ LEG_FADE
							sneak = math.max(sneak, HANG + (clear - HANG) * math.exp(-aside * aside))
						end
					end
					local joint = world[index[side .. half[2]]].Position
					local offset = joint - top.Position
					local aside = math.max(0, math.abs((joint - hips.Position):Dot(across)) - LEG_WIDE) / LEG_FADE
					local needed = math.atan2(offset:Dot(out) + LEG_ROOM, math.max(-offset.Y, 0.3))
					if needed > angle then
						wanted = math.max(wanted, angle + (needed - angle) * math.exp(-aside * aside))
					end
				end
				wanted += (sneak - wanted) * quiet
				if wanted > angle or quiet > 0 then
					aim(name, out * math.sin(wanted) + DOWN * math.cos(wanted), 1 - pose.run)
				end
			end
		end
	end

	for _, side in { "Left", "Right" } do
		local reach, tuck = pose.reach[side], pose.tuck[side] or 0
		local aimed = reach or pose.hang[side]
		local sign = if side == "Left" then -1 else 1
		for _, limb in { "UpperArm", "LowerArm", "Hand" } do
			local name = side .. limb
			if aimed then
				aim(name, (aimed :: any)[limb], aimed.amount)
			end
			if not reach and tuck > 0 then
				aim(name, TUCKED * Vector3.new(sign, 1, 1), tuck)
			end
		end
	end
	-- Her mouth is open in the run already, so the jaw goes only by `mouth`.
	turns[index.Jaw] = CFrame.new():Lerp(runTurn(joints[index.Jaw], pose.distance), pose.mouth)
	placeAll()

	for at, joint in joints do
		joint.bone.Transform = turns[at]
	end
	figure.root.CFrame = if pose.low then base * LOW else base
end

-- Darkens her head: 0 is as it is, 1 is black.
function PrincipalFigure.dim(figure: Figure, amount: number)
	for _, name in { "PrincipalHead", "PrincipalHair" } do
		local part = figure.model:FindFirstChild(name)
		local surface = part and part:FindFirstChildOfClass("SurfaceAppearance")
		if surface then
			surface.Color = Color3.new(1, 1, 1):Lerp(Color3.new(), amount)
		end
	end
	local glow = figure.model:FindFirstChild("PrincipalGlow")
	local lit = TEMPLATE:FindFirstChild("PrincipalGlow")
	if glow and glow:IsA("BasePart") and lit and lit:IsA("BasePart") then
		glow.Color = lit.Color:Lerp(Color3.new(), amount)
	end
end

return PrincipalFigure
