-- Test only, built by steps.project.json and never published. Presses keys through the test bindings,
-- and reports the Chaser's steps that this screen played and what they sounded like.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local ChaserSteps = require(controllers:WaitForChild("ChaserSteps") :: ModuleScript) :: any
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
HoldBot.start()

local ask = ReplicatedStorage:WaitForChild("StepsTestAsk") :: RemoteFunction

type Step = { kind: string, at: number, off: number, tone: number }
local steps: { Step } = {}
local engine = 0 -- the loudest the engine's own walking sound has been on the Chaser
local look: (() -> CFrame?)? = nil

local function rootOf(of: Player): BasePart?
	local character = of.Character
	return (character and character:FindFirstChild("HumanoidRootPart")) :: BasePart?
end

local function engineVolume(of: Player): number
	local root = rootOf(of)
	local sound = root and root:FindFirstChild("Running")
	return if sound then (sound :: any).Volume else 0
end

ChaserSteps.observer = function(of: Player, kind: string, place: Vector3)
	local root = rootOf(of)
	local speaker = Workspace:FindFirstChild("ChaserSteps")
	local tone = speaker and speaker:FindFirstChildOfClass("AudioEqualizer")
	table.insert(steps, {
		kind = kind,
		at = Workspace:GetServerTimeNow(),
		off = if root then ((root.Position - place) * Vector3.new(1, 0, 1)).Magnitude else math.huge,
		tone = if tone then tone.HighGain else 0,
	})
end

-- After ChaserSteps, which mutes it.
RunService:BindToRenderStep("StepsTestEngine", Enum.RenderPriority.Last.Value, function()
	for _, other in Players:GetPlayers() do
		if other:GetAttribute("Role") == "Chaser" then
			engine = math.max(engine, engineVolume(other))
		end
	end
end)
-- Between the camera and ChaserSteps.
RunService:BindToRenderStep("StepsTestLook", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	local frame = look and look()
	if camera and frame then
		camera.CFrame = frame
	end
end)

local function report(after: number): any
	local seen = { Walk = 0, Run = 0, Quiet = 0, after = 0, gap = math.huge, off = 0, last = "none", engine = engine }
	for index, step in steps do
		(seen :: any)[step.kind] += 1
		seen.last = step.kind
		seen.off = math.max(seen.off, step.off)
		if step.at > after then
			seen.after += 1
		end
		if index > 1 then
			seen.gap = math.min(seen.gap, step.at - steps[index - 1].at)
		end
	end
	return seen
end

-- An ear that stays beside the Chaser at this offset, facing south as she does. Returns the loudest it
-- heard on each side.
local function hear(offset: Vector3, chaser: Player, seconds: number): (number, number)
	local ear = Instance.new("Part")
	ear.Anchored = true
	ear.CanCollide = false
	ear.Transparency = 1
	local listener = Instance.new("AudioListener")
	listener.Parent = ear
	local splitter = Instance.new("AudioChannelSplitter")
	splitter.Layout = Enum.AudioChannelLayout.Stereo
	splitter.Parent = ear
	local function wire(from: Instance, to: Instance, pin: string?)
		local link = Instance.new("Wire")
		link.SourceInstance = from
		link.TargetInstance = to
		if pin then
			link.SourceName = pin
		end
		link.Parent = ear
	end
	wire(listener, splitter)
	local left, right = Instance.new("AudioAnalyzer"), Instance.new("AudioAnalyzer")
	left.Parent, right.Parent = ear, ear
	wire(splitter, left, "Left")
	wire(splitter, right, "Right")
	ear.Parent = Workspace

	local loudLeft, loudRight = 0, 0
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		local root = rootOf(chaser)
		if root then
			ear.CFrame = CFrame.lookAlong(root.Position + offset, Vector3.zAxis)
		end
		RunService.Heartbeat:Wait()
		loudLeft, loudRight = math.max(loudLeft, left.PeakLevel), math.max(loudRight, right.PeakLevel)
	end
	ear:Destroy()
	return loudLeft, loudRight
end

ask.OnClientInvoke = function(name: string, value: any): any
	if name == "where" then
		local root = rootOf(player)
		return if root then root.Position else nil
	elseif name == "frames" then
		for _ = 1, 5 do
			RunService.RenderStepped:Wait()
		end
	elseif name == "force" then
		InputController.setForced(true)
	elseif name == "key" then
		local action = player:WaitForChild(value[1]):WaitForChild(value[2])
		local binding = action:WaitForChild("Test") :: InputBinding
		binding:Fire(value[3])
		task.wait(0.2)
	elseif name == "tap" then
		local slide = player:WaitForChild("ChaserContext"):WaitForChild("Slide"):WaitForChild("Test") :: InputBinding
		local untilTime = os.clock() + value
		while os.clock() < untilTime do
			slide:Fire(true)
			task.wait(0.12)
			slide:Fire(false)
			task.wait(0.12)
		end
	elseif name == "sneak" then
		-- From sprint to Shift in one frame or two, at full speed.
		local context = player:WaitForChild("ChaserContext")
		local sprint = context:WaitForChild("Sprint"):WaitForChild("Test") :: InputBinding
		sprint:Fire(false)
		RunService.Heartbeat:Wait()
		RunService.Heartbeat:Wait()
		local slide = context:WaitForChild("Slide"):WaitForChild("Test") :: InputBinding
		slide:Fire(true)
	elseif name == "face" then
		look = function()
			local camera = Workspace.CurrentCamera
			return if camera then CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, value, 0) else nil
		end
	elseif name == "reset" then
		table.clear(steps)
		engine = 0
	elseif name == "steps" then
		return report(value)
	elseif name == "ownEngine" then
		return engineVolume(player)
	elseif name == "listen" then
		local left, right = hear(Vector3.new(-value[1], 0, 0), value[2], 1.4)
		return { peak = math.max(left, right) }
	elseif name == "side" then
		-- Facing south, west is on the right. So an ear to her west has her on its left.
		local left, right = hear(Vector3.new(if value[1] == "Left" then -15 else 15, 0, 0), value[2], 1.5)
		return { left = left, right = right }
	elseif name == "tone" then
		local behind, chaser = value[1], value[2]
		look = function()
			local camera, root = Workspace.CurrentCamera, rootOf(chaser)
			if not camera or not root then
				return nil
			end
			local from = camera.CFrame.Position
			local way = (root.Position - from) * Vector3.new(1, 0, 1)
			return CFrame.lookAlong(from, if behind then -way else way)
		end
		task.wait(0.3)
		table.clear(steps)
		task.wait(1.5)
		look = nil
		return if #steps > 0 then steps[#steps].tone else 0 / 0
	end
	return true
end

if not game:IsLoaded() then
	game.Loaded:Wait()
end
player:WaitForChild("PlayerGui");
(ReplicatedStorage:WaitForChild("StepsTestReady") :: RemoteEvent):FireServer()
