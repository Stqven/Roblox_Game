-- Test only, built by wall.project.json and never published. Drives the local character through the
-- phases the server asks for, and records what it predicts and what this screen shows. No key is
-- needed.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)
local WallBot = require(ReplicatedStorage:WaitForChild("WallTestShared").WallBot)

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local SprintFeel = require(client:WaitForChild("SprintFeel") :: ModuleScript) :: any
local ReducedMotion = require(client:WaitForChild("ReducedMotion") :: ModuleScript) :: any
local Controllers = client:WaitForChild("Controllers")
local InputController = require(Controllers:WaitForChild("InputController") :: ModuleScript) :: any
local WallRunEffects = require(Controllers:WaitForChild("WallRunEffects") :: ModuleScript) :: any
local LandingEffects = require(Controllers:WaitForChild("LandingEffects") :: ModuleScript) :: any
local ChaserLook = require(Controllers:WaitForChild("ChaserLook") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("WallTestAsk") :: RemoteFunction

local SLOW_FRAME = 1 / 30
local TIMEOUT = 30 -- s

-- While set, the view faces this way, in degrees.
local facing: number? = nil
local pitched = 0
local onFrame: ((delta: number) -> ())? = nil
local holdSlow = false
local rollbacks = 0

SprintBot.start()
WallBot.start()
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

local function inputs(move: Vector2, phase: any)
	fire(SprintBot.CONTEXT, "BotMove", move)
	fire(SprintBot.CONTEXT, "BotJump", phase.takeoff == true)
	for _, contextName in { "StudentContext", "ChaserContext" } do
		fire(contextName, "Sprint", phase.sprint == true)
		fire(contextName, "Slide", phase.quiet == true)
		fire(contextName, "Jump", phase.jump == true)
	end
end

-- The nearest drawn hand to the plane, in studs from it: the avatar's own, or the Chaser's figure's.
local function handGap(character: Model, plane: any): number?
	local hands: { BasePart } = {}
	local folder = Workspace:FindFirstChild(`ChaserLook_{character.Name}`)
	if folder then
		for _, part in folder:GetChildren() do
			if part.Name == "Hand" and part:IsA("BasePart") then
				table.insert(hands, part)
			end
		end
	else
		for _, name in { "LeftHand", "RightHand" } do
			local part = character:FindFirstChild(name)
			if part and part:IsA("BasePart") then
				table.insert(hands, part)
			end
		end
	end
	local best: number? = nil
	for _, hand in hands do
		local gap = math.abs((hand.Position - plane.point):Dot(plane.normal))
		if not best or gap < best then
			best = gap
		end
	end
	return best
end

local function sample(plane: any): { [string]: any }
	local character = player.Character
	local camera = Workspace.CurrentCamera
	local result: { [string]: any } = {
		t = time(),
		running = character ~= nil and character:GetAttribute("WallRunning") == true,
		lean = WallRunEffects.lean,
		steps = WallRunEffects.steps,
		dip = SprintFeel.dip,
	}
	if camera then
		-- The roll actually drawn, with the view level.
		result.roll = math.deg(math.asin(math.clamp(camera.CFrame.RightVector.Y, -1, 1)))
	end
	if character and plane and result.running then
		result.hand = handGap(character, plane)
	end
	return result
end

local function met(phase: any, inPhase: number, seenRunning: boolean): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not root or not root:IsA("BasePart") then
		return false
	end
	if phase.most and inPhase >= phase.most then
		return true
	end
	if phase.z then
		-- Past z in the way of travel.
		return if phase.south then root.Position.Z >= phase.z else root.Position.Z <= phase.z
	elseif phase.running then
		return character:GetAttribute("WallRunning") == true and inPhase >= (phase.after or 0)
	elseif phase.ended then
		return seenRunning and character:GetAttribute("WallRunning") ~= true
	end
	return inPhase >= phase.time
end

local function findWall(name: string): boolean
	local map = Workspace:FindFirstChild("Map")
	return map ~= nil and map:FindFirstChild(name) ~= nil
end

-- route: yaw, pitch, hold30, reduced, plane, far (a wall that should have loaded) and phases. Each
-- phase holds move (degrees from straight ahead, or nil to stand), sprint, takeoff (the humanoid
-- jumps), jump (the Jump action), quiet and yaw until its condition is met: time, z, running or
-- ended, or until most seconds have passed.
local function drive(route: any): any
	ReducedMotion.setOverride(route.reduced == true)
	holdSlow = route.hold30 == true
	pitched = route.pitch or 0
	local index, inPhase, elapsed, frames, done = 1, 0, 0, 0, false
	local seenRunning, timedOut = false, false
	local loadedBefore: boolean? = nil
	local samples = {}
	local yaw = route.yaw or 0
	local rollbacksBefore = rollbacks
	local stepsBefore = WallRunEffects.steps
	local landingsBefore = LandingEffects.landings
	WallBot.record(player)

	onFrame = function(delta: number)
		elapsed += delta
		inPhase += delta
		frames += 1
		local record = sample(route.plane)
		table.insert(samples, record)
		seenRunning = seenRunning or record.running
		if route.far and record.running and loadedBefore == nil then
			loadedBefore = false
		end
		if route.far and not seenRunning and findWall(route.far) then
			loadedBefore = true
		end

		local phase = route.phases[index]
		if phase and frames > 1 and met(phase, inPhase, seenRunning) then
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
		inputs(move, phase)
	end

	while not done do
		task.wait()
	end
	onFrame, holdSlow = nil, false
	inputs(Vector2.zero, {})
	ReducedMotion.setOverride(nil)
	pitched = 0
	return {
		samples = samples,
		log = WallBot.take(player),
		fps = frames / elapsed,
		timedOut = timedOut,
		phase = index,
		rollbacks = rollbacks - rollbacksBefore,
		steps = WallRunEffects.steps - stepsBefore,
		landings = LandingEffects.landings - landingsBefore,
		loaded = loadedBefore,
	}
end

-- Each tagged part's name and the height of its stripe above its bottom, or -1 without one.
local function stripes(): { { any } }
	local folder = Workspace:FindFirstChild("WallStripes")
	local found = {}
	for _, wall in CollectionService:GetTagged("WallRunnable") do
		if not wall:IsA("BasePart") or not wall.Name:match("^TestGym_") then
			continue
		end
		local stripe = folder and folder:FindFirstChild(wall.Name) :: any
		local height = if stripe then stripe.Position.Y - (wall.Position.Y - wall.Size.Y / 2) else -1
		local proud = stripe ~= nil and stripe.Size.X > wall.Size.X and not stripe.CanQuery
		table.insert(found, { wall.Name, height, proud })
	end
	return found
end

ask.OnClientInvoke = function(question: string, value: any): any
	if question == "face" then
		facing = value
	elseif question == "drive" then
		return drive(value)
	elseif question == "stripes" then
		return stripes()
	elseif question == "standIn" then
		ChaserLook.add(value)
	elseif question == "gap" then
		return handGap(value.character, value.plane)
	end
	return true
end

-- Holds the frame rate at 30 by waiting out the rest of each frame.
local frameStart = os.clock()
RunService:BindToRenderStep("WallTestSlow", Enum.RenderPriority.First.Value, function()
	local now = os.clock()
	while holdSlow and now - frameStart < SLOW_FRAME do
		now = os.clock()
	end
	frameStart = now
end)

-- The view is turned before the lean is added at + 3, and looked at after it.
RunService:BindToRenderStep("WallTestFace", Enum.RenderPriority.Camera.Value + 2, function()
	local camera = Workspace.CurrentCamera
	if camera and facing then
		camera.CFrame = CFrame.new(camera.CFrame.Position)
			* CFrame.Angles(0, math.rad(facing), 0)
			* CFrame.Angles(math.rad(pitched), 0, 0)
	end
end)
RunService:BindToRenderStep("WallTest", Enum.RenderPriority.Camera.Value + 5, function(delta: number)
	if onFrame then
		onFrame(delta)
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
(ReplicatedStorage:WaitForChild("WallTestReady") :: RemoteEvent):FireServer()
