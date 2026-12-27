-- Test only, built by vision.project.json and never published. Holds the camera facing where the
-- server asks, and tells it where this client sees itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("VisionTestAsk") :: RemoteFunction

-- The camera is held at this yaw while set.
local held: number? = nil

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
	elseif question == "force" then
		-- Only one window can be in front, and the others count as blocked.
		InputController.setForced(value)
		task.wait(0.4)
	end
	return true
end

ask.OnClientInvoke = answer

RunService:BindToRenderStep("VisionTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("VisionTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
