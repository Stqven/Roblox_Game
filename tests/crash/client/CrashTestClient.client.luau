-- Test only, built by crash.project.json and never published. Presses the keys the server asks for,
-- and records what this screen shows of a crash.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CrashBot = require(ReplicatedStorage:WaitForChild("CrashBot") :: ModuleScript) :: any
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Knockdown = require(Movement:WaitForChild("Knockdown") :: ModuleScript) :: any
local LowBody = require(Movement:WaitForChild("LowBody") :: ModuleScript) :: any

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local CrashView = require(client:WaitForChild("CrashView") :: ModuleScript) :: any
local ReducedMotion = require(client:WaitForChild("ReducedMotion") :: ModuleScript) :: any
local Controllers = client:WaitForChild("Controllers")
local CrashEffects = require(Controllers:WaitForChild("CrashEffects") :: ModuleScript) :: any
local InputController = require(Controllers:WaitForChild("InputController") :: ModuleScript) :: any
local WallRunEffects = require(Controllers:WaitForChild("WallRunEffects") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("CrashTestAsk") :: RemoteFunction

-- In degrees, once the server has asked for one.
local facing: number? = nil
local samples: { any }? = nil
local rollbacks = 0

HoldBot.start()
CrashBot.start()
-- This window may not be the one in front, which would block every action.
InputController.setForced(true)

local function press(name: string, on: boolean)
	for _, contextName in { "StudentContext", "ChaserContext" } do
		local context = player:FindFirstChild(contextName)
		local action = context and context:FindFirstChild(name)
		local binding = action and action:FindFirstChild("Test")
		if binding and binding:IsA("InputBinding") then
			binding:Fire(on)
		end
	end
end

local function largestShake(reduced: boolean): number
	ReducedMotion.setOverride(reduced)
	local most = 0
	for elapsed = 0, 1.5, 0.001 do
		most = math.max(most, CrashView.shake(elapsed).Magnitude)
	end
	ReducedMotion.setOverride(nil)
	return most
end

ask.OnClientInvoke = function(question: string, value: any): any
	if question == "face" then
		facing = value
	elseif question == "sprint" then
		press("Sprint", value)
	elseif question == "slide" then
		press("Slide", value)
	elseif question == "jumpKey" then
		press("Jump", value)
	elseif question == "shake" then
		return largestShake(value)
	elseif question == "bumps" then
		return CrashEffects.bumps
	elseif question == "lean" then
		return WallRunEffects.lean
	elseif question == "record" then
		samples = {}
		rollbacks = 0
	elseif question == "samples" then
		local taken = samples
		samples = nil
		return { samples = taken, rollbacks = rollbacks }
	end
	return true
end

pcall(function()
	RunService.Rollback:Connect(function()
		rollbacks += 1
	end)
end)

-- Just after the view has been placed.
RunService:BindToRenderStep("CrashTestSample", Enum.RenderPriority.Camera.Value + 2, function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local camera = Workspace.CurrentCamera
	if not samples or not camera or not character or not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	table.insert(samples, {
		t = time(),
		clock = os.clock(),
		down = Knockdown.isDown(character),
		eye = camera.CFrame.Position.Y - LowBody.floorHeight(humanoid, root),
		roll = math.deg(math.asin(math.clamp(camera.CFrame.RightVector.Y, -1, 1))),
	})
end)

RunService:BindToRenderStep("CrashTestFace", Enum.RenderPriority.Camera.Value + 4, function()
	local camera = Workspace.CurrentCamera
	if camera and facing then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, math.rad(facing), 0)
	end
end)

while not (player.Character and player:FindFirstChild("StudentContext")) do
	task.wait(0.2)
end
(ReplicatedStorage:WaitForChild("CrashTestReady") :: RemoteEvent):FireServer()
