-- Test only, built by run.project.json and never published. Checks how the Chaser's model looks on this
-- screen: first on a stand-in that it moves itself, then on the real Chaser. The server prints it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)
local Simulation = require(ReplicatedStorage.Shared.Movement:WaitForChild("Simulation") :: ModuleScript) :: any

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local controllers = client:WaitForChild("Controllers")
local BodyAnimator = require(controllers:WaitForChild("BodyAnimator") :: ModuleScript) :: any
local BodyMotion = require(client:WaitForChild("BodyMotion") :: ModuleScript) :: any
local ChaserLook = require(controllers:WaitForChild("ChaserLook") :: ModuleScript) :: any
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local PrincipalFigure = require(client:WaitForChild("PrincipalFigure") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("RunTestAsk") :: RemoteFunction

local SPEED = 27 -- studs a second
local BODY = 1.2 -- studs, half the width of her collision body
local WALL = 1 -- studs, a thin wall
-- How far past its last bone each thing reaches, in studs.
local TIPS = { Skirt = 1.05, Hair = 0.9, Hand = 0.75, Foot = 0.75 }

type Result = { name: string, ok: boolean, detail: string }

local held: number? = nil
local pressing: Vector3? = nil
Simulation.directionOverride = function(who: Player): Vector3?
	return if who == player then pressing else nil
end

local function fire(values: { [string]: boolean })
	local context = player:FindFirstChild("ChaserContext") :: Instance
	for name, value in values do
		assert(Actions.contexts.ChaserContext[name], name)
		local binding = (context:FindFirstChild(name) :: Instance):FindFirstChild("Test") :: any
		binding:Fire(value)
	end
end

local function tipOf(name: string): number
	if string.match(name, "^Skirt%dB$") then
		return TIPS.Skirt
	elseif string.match(name, "^Hair%dC$") then
		return TIPS.Hair
	end
	return TIPS[string.match(name, "Hand$") or string.match(name, "Foot$") or ""] or 0
end

-- The stand-in, moved by hand. `each` sees every frame after it is drawn.
local dummy: Model
local base = CFrame.new()
local height = 0
local velocity = Vector3.zero
local each: ((shown: any, delta: number) -> ())? = nil

local function drive(seconds: number, reader: ((shown: any, delta: number) -> ())?)
	each = reader
	local over = os.clock() + seconds
	while os.clock() < over do
		RunService.PreRender:Wait()
	end
	each = nil
end

local function startDummy()
	local original = Workspace:WaitForChild("RunStandIn", 20) :: Model
	dummy = original:Clone()
	dummy.Name = "RunDummy"
	dummy.Parent = Workspace
	local root = dummy:FindFirstChild("HumanoidRootPart") :: BasePart
	height = root.Position.Y
	base = CFrame.new(root.Position.X, 0, root.Position.Z)
	ChaserLook.add(dummy)
	RunService:BindToRenderStep("RunTestMove", Enum.RenderPriority.Camera.Value + 1, function(delta)
		base += velocity * delta
		root.CFrame = base + Vector3.new(0, height, 0)
	end)
	RunService:BindToRenderStep("RunTestRead", Enum.RenderPriority.Camera.Value + 3, function(delta)
		local shown = ChaserLook.shown(dummy)
		if each and shown then
			each(shown, delta)
		end
	end)
	task.wait(0.5)
end

local function set(chasing: boolean, gain: number)
	dummy:SetAttribute("SpottedChase", chasing)
	dummy:SetAttribute("SprintGain", gain)
end

-- Runs flat out in a chase until the run is all there.
local function sprint(way: Vector3)
	velocity = way * SPEED
	set(true, 0.5)
	drive(0.1)
	set(true, 1)
	drive(0.5)
end

-- The furthest that any part of her reached in a direction, over a loop of the run.
local function reached(way: Vector3): (number, number, string)
	local far, least, which = 0, 1, ""
	drive(PrincipalFigure.LOOP / SPEED, function(shown)
		least = math.min(least, shown.run)
		for at, joint in shown.figure.joints do
			local tip = shown.figure.world[at] * Vector3.new(0, tipOf(joint.bone.Name), 0)
			local out = base:VectorToWorldSpace(tip):Dot(way)
			if out > far then
				far, which = out, joint.bone.Name
			end
		end
	end)
	return far, least, which
end

local function figureChecks(): { Result }
	local results: { Result } = {}
	local function check(name: string, ok: boolean, detail: string)
		table.insert(results, { name = name, ok = ok, detail = detail })
	end
	startDummy()

	local solid, parts = 0, 0
	for _, part in (Workspace:FindFirstChild("ChaserLook_RunDummy") :: Instance):GetDescendants() do
		if part:IsA("BasePart") then
			parts += 1
			if part.CanCollide or part.CanTouch or part.CanQuery then
				solid += 1
			end
		end
	end
	check("AC3 her model touches nothing", solid == 0 and parts == 5, `{parts} parts, {solid} solid`)

	local ahead = Vector3.new(0, 0, -1)
	local most, mouth = 0, 0
	local function peak(shown: any)
		most, mouth = math.max(most, shown.run), math.max(mouth, shown.mouth)
	end
	velocity = ahead * SPEED
	set(false, 1)
	drive(1, peak)
	check("AC2 no run and mouth shut without a chase", most == 0 and mouth == 0, `run {most}, mouth {mouth}`)

	most = 0
	velocity = ahead * 14
	set(true, 0)
	drive(0.5, peak)
	check("walking in a chase: mouth open, no run", most == 0 and mouth == 1, `run {most}, mouth {mouth}`)

	-- Feet on the floor stay where they are, all through the loop.
	sprint(ahead)
	local figure = PrincipalFigure.new(Workspace)
	local worst, down = 0, 0
	local before: { [string]: number? } = {}
	local STEP = 0.1 -- studs
	for distance = 0, PrincipalFigure.LOOP, STEP do
		PrincipalFigure.pose(figure, CFrame.new(150, 0, 150), {
			run = 1,
			distance = distance,
			mouth = 1,
			low = false,
			lean = CFrame.new(),
			turn = CFrame.new(),
			limbs = {},
			reach = {},
			hang = {},
			tuck = {},
			ease = {},
		})
		for _, side in { "Left", "Right" } do
			local foot = figure.world[figure.index[`{side}Foot`]].Position
			-- Down flat. As it lands and leaves, the ankle is higher and does move.
			local at = if foot.Y < 0.355 then foot.Z - distance else nil
			local last = before[side]
			if at and last then
				down += STEP
				worst = math.max(worst, math.abs(at - last) / STEP)
			end
			before[side] = at
		end
	end
	figure.model:Destroy()
	check(
		"feet on the floor don't skate",
		down > 3 and worst < 0.1,
		string.format(
			"slip %.3f of the distance at most, down for %.1f of %.0f studs",
			worst,
			down,
			PrincipalFigure.LOOP
		)
	)

	-- Another sighting sets the same attribute again.
	local distance, jump = nil :: number?, 0
	local function smooth(shown: any, delta: number)
		if distance then
			local step = (shown.distance - distance) % PrincipalFigure.LOOP
			jump = math.max(jump, math.abs(step - SPEED * delta))
		end
		distance = shown.distance
	end
	drive(0.3, smooth)
	set(true, 1)
	drive(0.3, smooth)
	check("another sighting doesn't restart it", jump < 0.1, string.format("off by %.3f studs", jump))

	-- The grab's reach.
	ChaserLook.setReach(dummy, 1, 0, false)
	local least = 1
	drive(1, function(shown)
		local world, index = shown.figure.world, shown.figure.index
		local arm = world[index.RightHand].Position - world[index.RightUpperArm].Position
		least = math.min(least, arm.Unit:Dot(Vector3.new(0, -0.45, -1).Unit))
	end)
	ChaserLook.setReach(dummy, 0, 0, false)
	check(
		"AC5 the reach shows during the run",
		least > 0.95,
		string.format("within %.0f deg", math.deg(math.acos(least)))
	)

	-- Stopped by a wall, with sprint still held.
	velocity = Vector3.zero
	local clock, stopped = os.clock(), nil :: number?
	drive(1, function(shown)
		if shown.run == 0 and not stopped then
			stopped = os.clock() - clock
		end
	end)
	check("stopped by a wall, she stands", stopped ~= nil and stopped < 0.6, string.format("%.2f s", stopped or -1))

	-- The end of a chase, slowing over 0.3 s.
	sprint(ahead)
	clock, stopped = os.clock(), nil
	local rose, last = false, 1
	for step = 9, 0, -1 do
		set(false, step / 10)
		velocity = ahead * (14 + 13 * step / 10)
		drive(0.03, function(shown)
			rose = rose or shown.run > last
			last = shown.run
			if shown.run == 0 and not stopped then
				stopped = os.clock() - clock
			end
		end)
	end
	drive(0.3, function(shown)
		if shown.run == 0 and not stopped then
			stopped = os.clock() - clock
		end
	end)
	check(
		"it blends out over 0.3 s",
		stopped ~= nil and math.abs(stopped - 0.3) < 0.06 and not rose,
		string.format("%.2f s", stopped or -1)
	)

	-- Along walls. Without one, she reaches further than one is thick.
	local home = base
	for name, way in { left = -Vector3.xAxis, right = Vector3.xAxis, behind = Vector3.zAxis, front = ahead } do
		local along = if way.X ~= 0 then ahead else Vector3.xAxis
		base = home
		sprint(along)
		local open = reached(way)
		base = home
		local wall = Instance.new("Part")
		wall.Anchored = true
		wall.Size = Vector3.new(if way.X ~= 0 then WALL else 400, 12, if way.X ~= 0 then 400 else WALL)
		wall.Position = home.Position + way * (BODY + WALL / 2) + Vector3.new(0, 6, 0)
		wall.Parent = Workspace:FindFirstChild("Map")
		drive(0.3)
		local far, run, which = reached(way)
		wall:Destroy()
		check(
			`AC6 a wall {name}`,
			far < BODY + WALL and run == 1,
			string.format(
				"%s reaches %.2f of %.2f studs, %.2f with no wall, run %.2f",
				which,
				far,
				BODY + WALL,
				open,
				run
			)
		)
	end
	velocity = Vector3.zero
	set(false, 0)
	return results
end

-- The movement step only works out her speed, so walk her too.
RunService:BindToAnimation(function()
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and pressing then
		humanoid:Move(pressing)
	end
end, Enum.StepFrequency.Hz60, 3100)

-- What this screen shows of the real Chaser, every frame.
type Frame = {
	t: number,
	run: number,
	mouth: number,
	chasing: boolean,
	sneak: number,
	spotting: boolean,
	wall: boolean,
}
local frames: { Frame } = {}
RunService:BindToRenderStep("RunTestWatch", Enum.RenderPriority.Camera.Value + 4, function()
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local shown = other ~= player and character and ChaserLook.shown(character)
		if character and shown then
			table.insert(frames, {
				t = Workspace:GetServerTimeNow(),
				run = shown.run,
				mouth = shown.mouth,
				chasing = character:GetAttribute("SpottedChase") == true,
				sneak = BodyAnimator.sneaking(character),
				spotting = BodyAnimator.spotting(character),
				wall = character:GetAttribute("WallRunning") == true,
			})
		end
	end
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ARM_JOINTS: { [string]: string } = {
	LeftUpperArm = "LeftShoulder",
	LeftLowerArm = "LeftElbow",
	RightUpperArm = "RightShoulder",
	RightLowerArm = "RightElbow",
}

local function jointOf(character: Model, part: string, name: string): any
	local found: any = nil
	for _, child in (character:FindFirstChild(part) :: Instance):GetChildren() do
		if child.Name == name and (child:IsA("AnimationConstraint") or child:IsA("Motor6D")) then
			if child:IsA("AnimationConstraint") or not found then
				found = child
			end
		end
	end
	return found
end

local function between(a: CFrame, b: CFrame): number
	local _, angle = (a:Inverse() * b):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- Swings the real Chaser's arm on this screen only, while she sneaks. BodyAnimator starts it and writes the
-- joints. They are compared with the grab's blend from a whole sneak, and with the quick one from a walk,
-- at the same moment, so the frame rate doesn't matter. Also what her model is asked to show.
local function swing(): { [string]: any }
	local character: Model? = nil
	for _, other in Players:GetPlayers() do
		if other ~= player and other.Character then
			character = other.Character
		end
	end
	assert(character, "no Chaser")
	local act, draw = BodyMotion.act, PrincipalFigure.pose
	local latest: { turns: { [string]: CFrame }, elapsed: number, stride: number? }? = nil
	local seen = { frames = 0, off = 0, quick = 0, sneak = 1, drawn = 0, model = 1 }

	BodyMotion.act = function(pose: any, name: string, elapsed: number, stride: number?, sneak: number?): boolean
		if name == "Grab" then
			latest = { turns = table.clone(pose.turns), elapsed = elapsed, stride = stride }
		end
		return act(pose, name, elapsed, stride, sneak)
	end
	PrincipalFigure.pose = function(figure: any, at: CFrame, pose: any)
		local shown = ChaserLook.shown(character)
		if shown and shown.figure == figure then
			local whole = pose.feet and pose.feet.Left and pose.feet.Right
			seen.drawn += 1
			seen.model = math.min(seen.model, if whole then pose.quiet or 0 else 0)
		end
		return draw(figure, at, pose)
	end
	local ok, problem = pcall(function()
		for _ = 1, 4 do
			BodyAnimator.act(character, "Grab")
			local over = os.clock() + 1
			while os.clock() < over do
				RunService.PreRender:Wait()
				local now = latest
				latest = nil
				-- Where the two blends differ.
				if not now or now.elapsed <= 0.02 or now.elapsed >= 0.1 then
					continue
				end
				local slow, fast = { turns = table.clone(now.turns) }, { turns = table.clone(now.turns) }
				act(slow, "Grab", now.elapsed, now.stride, 1)
				act(fast, "Grab", now.elapsed, now.stride, 0)
				seen.frames += 1
				seen.sneak = math.min(seen.sneak, BodyAnimator.sneaking(character))
				for part, name in ARM_JOINTS do
					local turn = jointOf(character :: Model, part, name).Transform
					seen.off = math.max(seen.off, between(slow.turns[part], turn))
					seen.quick = math.max(seen.quick, between(slow.turns[part], fast.turns[part]))
				end
			end
			if seen.frames >= 6 then
				break
			end
		end
	end)
	BodyMotion.act, PrincipalFigure.pose = act, draw
	BodyAnimator.act(character, nil)
	assert(ok, problem)
	return seen
end

ask.OnClientInvoke = function(question: string, value: any): any
	if question == "figure" then
		return figureChecks()
	elseif question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "press" then
		pressing = value.way
		fire({ Sprint = value.sprint, Slide = value.quiet == true })
		return Workspace:GetServerTimeNow()
	elseif question == "swing" then
		return swing()
	elseif question == "wall" then
		-- On this screen only: the server leaves the attribute alone while it stays false there.
		for _, other in Players:GetPlayers() do
			if other ~= player and other.Character then
				other.Character:SetAttribute("WallRunning", value)
			end
		end
	elseif question == "frames" then
		local seen = frames
		frames = {}
		return seen
	elseif question == "force" then
		-- Only one window can be in front, and the others count as blocked.
		InputController.setForced(value)
		task.wait(0.4)
	end
	return true
end

local ready = ReplicatedStorage:WaitForChild("RunTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
