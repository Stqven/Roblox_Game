-- Test only, built by slide.project.json and never published. Drives the local character through the
-- phases the server asks for, and records what this screen shows each frame.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LowBody = require(Shared:WaitForChild("Movement").LowBody)
local Sprint = require(Shared:WaitForChild("Movement").Sprint)
local SlideState = require(Shared:WaitForChild("Movement").SlideState)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local SlideBot = require(ReplicatedStorage:WaitForChild("SlideTestShared").SlideBot)

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local SprintFeel = require(client:WaitForChild("SprintFeel") :: ModuleScript) :: any
local Controllers = client:WaitForChild("Controllers")
local InputController = require(Controllers:WaitForChild("InputController") :: ModuleScript) :: any
local SlideEffects = require(Controllers:WaitForChild("SlideEffects") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("SlideTestAsk") :: RemoteFunction

local SLOW_FRAME = 1 / 30
local TIMEOUT = 20 -- s

-- While a number, the view faces this yaw, in degrees.
local facing: number? = nil
local onFrame: ((delta: number) -> ())? = nil
local holdSlow = false
local lowAt: number? = nil
local rollbacks = 0

SprintBot.start()
SlideBot.start()
-- This window may not be the one in front, which would block every action.
InputController.setForced(true)

local function fire(contextName: string, actionName: string, value: any)
	local context = player:FindFirstChild(contextName)
	local action = context and context:FindFirstChild(actionName)
	local binding = action and action:FindFirstChild("Test")
	if binding and binding:IsA("InputBinding") then
		binding:Fire(value)
	end
end

-- Fired only as it changes, as the game's own input controller fires the same action.
local gateShut = false

local function inputs(move: Vector2, sprint: boolean, slide: boolean, jump: boolean, blocked: boolean)
	fire(SprintBot.CONTEXT, "BotMove", move)
	fire(SprintBot.CONTEXT, "BotJump", jump)
	if blocked ~= gateShut then
		gateShut = blocked
		fire("GateContext", "Blocked", blocked)
	end
	for _, contextName in { "StudentContext", "ChaserContext" } do
		fire(contextName, "Sprint", sprint)
		fire(contextName, "Slide", slide)
		fire(contextName, "Jump", jump)
	end
end

-- The highest point of a part, whichever way it is turned.
local function topOf(part: BasePart): number
	local frame, size = part.CFrame, part.Size
	local reach = math.abs(frame.RightVector.Y) * size.X
		+ math.abs(frame.UpVector.Y) * size.Y
		+ math.abs(frame.LookVector.Y) * size.Z
	return frame.Position.Y + reach / 2
end

-- The highest drawn point of the character, leaving out what can't be seen by others and the colliders.
local function bodyTop(character: Model): number
	local top = -math.huge
	for _, name in
		{
			"Head",
			"UpperTorso",
			"LowerTorso",
			"LeftUpperLeg",
			"RightUpperLeg",
			"LeftLowerLeg",
			"RightLowerLeg",
			"LeftFoot",
			"RightFoot",
		}
	do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			top = math.max(top, topOf(part))
		end
	end
	return top
end

local function chaserTop(character: Model): number?
	local folder = Workspace:FindFirstChild(`ChaserLook_{character.Name}`)
	if not folder then
		return nil
	end
	local top = -math.huge
	for _, part in folder:GetDescendants() do
		if part:IsA("BasePart") then
			top = math.max(top, topOf(part))
		end
	end
	return top
end

local function hudOf(name: string): Instance?
	local gui = player:FindFirstChild("PlayerGui")
	local centre = gui and gui:FindFirstChild("HUDCentre")
	return centre and centre:FindFirstChild(name)
end

local function sample(): { [string]: any }
	local character = player.Character
	local camera = Workspace.CurrentCamera
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local ring = hudOf("SlideRing") :: any
	local bar = hudOf("StandUpBar") :: any
	local result: { [string]: any } = {
		t = time(),
		sliding = character ~= nil and character:GetAttribute("Sliding") == true,
		low = character ~= nil and character:GetAttribute("SlideLow") == true,
		ring = ring ~= nil and ring.Visible,
		fill = ring and ring:GetAttribute("Fill"),
		sound = SlideEffects.playing,
		standing = character ~= nil and SlideState.isStandingUp(character),
		standAt = character and SlideState.standUpStartedAt(character),
		bar = bar ~= nil and bar.Visible,
		barFill = bar and bar:GetAttribute("Fill"),
	}
	if camera then
		result.eye = camera.CFrame.Position
	end
	if character and root and root:IsA("BasePart") then
		result.root = root.Position
		result.top = bodyTop(character)
		-- In the open the body takes 0.2 s to come down. Under anything it has to be down at once.
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		lowAt = if result.low then lowAt or time() else nil
		if camera and humanoid then
			result.eyeHeight = camera.CFrame.Position.Y - LowBody.floorHeight(humanoid, root)
		end
		result.down = lowAt ~= nil
			and humanoid ~= nil
			and (time() - lowAt >= 0.2 or not LowBody.canStand(humanoid, root))
		result.chaserTop = chaserTop(character)
		local steps = root:FindFirstChild("Running") :: any
		if steps and (steps:IsA("Sound") or steps:IsA("AudioPlayer")) then
			result.stepVolume = steps.Volume
		end
	end
	return result
end

local function met(phase: any, inPhase: number, seenSliding: boolean): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	if phase.slidFor then
		local startedAt = character:GetAttribute("SlideStartedAt") :: any
		return seenSliding and (character:GetAttribute("Sliding") ~= true or time() - startedAt >= phase.slidFor)
	elseif phase.speed then
		-- With z as well, both have to hold.
		local past = phase.z == nil or root.Position.Z <= phase.z
		return past and Vector3.new(velocity.X, 0, velocity.Z).Magnitude >= phase.speed
	elseif phase.z then
		return root.Position.Z <= phase.z
	elseif phase.air then
		return Sprint.inAir(humanoid:GetState())
	elseif phase.started then
		return character:GetAttribute("Sliding") == true
	elseif phase.ended then
		return seenSliding and character:GetAttribute("Sliding") ~= true
	end
	return inPhase >= phase.time
end

-- route: yaw, hold30, reduced, and phases. Each phase holds move (degrees from straight ahead, or
-- nil to stand), sprint, slide, jump, blocked and yaw until its condition is met: time, speed, z, air,
-- started, slidFor (that long into the slide, or its end) or ended.
local function drive(route: any): any
	SprintFeel.setReducedMotion(route.reduced == true)
	holdSlow = route.hold30 == true
	local index, inPhase, elapsed, frames, done = 1, 0, 0, 0, false
	local seenSliding, timedOut = false, false
	local samples = {}
	local yaw = route.yaw or 0
	local rollbacksBefore = rollbacks

	onFrame = function(delta: number)
		elapsed += delta
		inPhase += delta
		frames += 1
		local record = sample()
		record.phase = index
		table.insert(samples, record)
		seenSliding = seenSliding or record.sliding

		local phase = route.phases[index]
		if phase and frames > 1 and met(phase, inPhase, seenSliding) then
			index += 1
			inPhase = 0
			phase = route.phases[index]
		end
		if not phase or elapsed > TIMEOUT then
			timedOut = phase ~= nil
			done = true
			return
		end
		yaw = phase.yaw or yaw
		facing = yaw
		local move = Vector2.zero
		if phase.move then
			local angle = math.rad(yaw + phase.move)
			move = Vector2.new(-math.sin(angle), -math.cos(angle))
		end
		inputs(move, phase.sprint == true, phase.slide == true, phase.jump == true, phase.blocked == true)
	end

	while not done do
		task.wait()
	end
	onFrame, holdSlow = nil, false
	inputs(Vector2.zero, false, false, false, false)
	SprintFeel.setReducedMotion(false)
	return {
		samples = samples,
		fps = frames / elapsed,
		timedOut = timedOut,
		phase = index,
		rollbacks = rollbacks - rollbacksBefore,
	}
end

-- How this screen draws another player while their body lies low.
local function watch(userId: number, seconds: number): any
	local result = { frames = 0, top = -math.huge, ahead = math.huge, chaserTop = -math.huge }
	local other = Players:GetPlayerByUserId(userId)
	local elapsed, low, lowSince = 0, 0, 0
	while elapsed < seconds do
		elapsed += RunService.RenderStepped:Wait()
		local character = other and other.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local foot = character and character:FindFirstChild("LeftFoot")
		if not character or not humanoid or not root or not root:IsA("BasePart") then
			continue
		end
		-- The first frames may be drawn before the pose. In the open the body takes 0.2 s to come down.
		-- Under anything it has to be down at once.
		low = if character:GetAttribute("SlideLow") == true then low + 1 else 0
		if low == 1 then
			lowSince = time()
		end
		local early = low < 3 or (time() - lowSince < 0.2 and LowBody.canStand(humanoid, root))
		if early or not foot or not foot:IsA("BasePart") then
			continue
		end
		local floor = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
		result.frames += 1
		result.top = math.max(result.top, bodyTop(character) - floor)
		result.ahead = math.min(result.ahead, -root.CFrame:PointToObjectSpace(foot.Position).Z)
		result.chaserTop = math.max(result.chaserTop, (chaserTop(character) or -math.huge) - floor)
	end
	return result
end

ask.OnClientInvoke = function(question: string, value: any): any
	if question == "face" then
		facing = value
	elseif question == "drive" then
		return drive(value)
	elseif question == "watch" then
		return watch(value, 6)
	end
	return true
end

-- Holds the frame rate at 30 by waiting out the rest of each frame.
local frameStart = os.clock()
RunService:BindToRenderStep("SlideTestSlow", Enum.RenderPriority.First.Value, function()
	local now = os.clock()
	while holdSlow and now - frameStart < SLOW_FRAME do
		now = os.clock()
	end
	frameStart = now
end)

-- After the view has been placed and the Chaser's look drawn.
RunService:BindToRenderStep("SlideTest", Enum.RenderPriority.Camera.Value + 4, function(delta: number)
	if onFrame then
		onFrame(delta)
	end
	local camera = Workspace.CurrentCamera
	if camera and facing then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, math.rad(facing), 0)
	end
end)

pcall(function()
	RunService.Rollback:Connect(function()
		rollbacks += 1
	end)
end)

while not (player.Character and player:FindFirstChild("StudentContext")) do
	task.wait(0.2)
end
(ReplicatedStorage:WaitForChild("SlideTestReady") :: RemoteEvent):FireServer()
