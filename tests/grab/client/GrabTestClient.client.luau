-- Test only, built by grab.project.json and never published. Presses grab and sprint through the
-- test bindings, holds the camera facing where the server asks, and records the grab effects.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local GrabEffects = require(controllers:WaitForChild("GrabEffects") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("GrabTestAsk") :: RemoteFunction

-- The camera is held at this yaw while set.
local held: number? = nil
-- The yaw to hold as soon as this client's own next swing starts.
local nextHeld: number? = nil
local lastStart: any = nil
local effects: { string } = {}
GrabEffects.observer = function(_chaser: Player, effect: string)
	table.insert(effects, effect)
end

local function binding(contextName: string, actionName: string): InputBinding
	local context = player:WaitForChild(contextName)
	return context:WaitForChild(actionName):WaitForChild("Test") :: InputBinding
end

local function press()
	local grab = binding("ChaserContext", "Grab")
	grab:Fire(true)
	task.wait(0.1)
	grab:Fire(false)
end

-- Fires 50 presses and releases a second. Returns how many presses went.
local function spam(seconds: number): number
	local grab = binding("ChaserContext", "Grab")
	local started = os.clock()
	local fired, presses = 0, 0
	while os.clock() - started < seconds do
		local due = math.floor((os.clock() - started) * 100)
		while fired < due do
			fired += 1
			grab:Fire(fired % 2 == 1)
			presses += fired % 2
		end
		RunService.Heartbeat:Wait()
	end
	grab:Fire(false)
	return presses
end

local function yaw(): number
	local right = (Workspace.CurrentCamera :: Camera).CFrame.RightVector
	return math.atan2(-right.Z, right.X)
end

-- Turns the camera once, just after a swing starts, and returns how far it got in 0.1 s.
local function flick(turn: number): number?
	held = nil
	local character = player.Character :: Model
	local last = character:GetAttribute("GrabStartedAt")
	task.spawn(press)
	local deadline = os.clock() + 3
	while character:GetAttribute("GrabStartedAt") == last do
		if os.clock() > deadline then
			return nil
		end
		RunService.PreRender:Wait()
	end
	task.wait(0.03)
	local from = yaw()
	local camera = Workspace.CurrentCamera :: Camera
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, from + turn * 0.99, 0)
	task.wait(0.1)
	local to = yaw()
	return math.deg(math.abs(math.atan2(math.sin(to - from), math.cos(to - from))))
end

local function answer(question: string, value: any): any
	if question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "faceInSwing" then
		lastStart = player.Character and player.Character:GetAttribute("GrabStartedAt")
		nextHeld = value
	elseif question == "press" then
		press()
	elseif question == "spam" then
		return spam(value)
	elseif question == "flick" then
		return flick(value)
	elseif question == "sprint" then
		binding("StudentContext", "Sprint"):Fire(value)
	elseif question == "force" then
		InputController.setForced(value)
		task.wait(0.4)
	elseif question == "effects" then
		task.wait(0.3)
		local seen = table.clone(effects)
		table.clear(effects)
		return seen
	end
	return true
end

ask.OnClientInvoke = answer

-- After GrabEffects, so that a held camera is not slowed: the server's limit is tested by itself.
RunService:BindToRenderStep("GrabTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if nextHeld and player.Character and player.Character:GetAttribute("GrabStartedAt") ~= lastStart then
		held, nextHeld = nextHeld, nil
	end
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("GrabTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
