-- Test only, built by lobby.project.json and never published. Walks and turns this player, presses
-- keys through the test bindings and says what the lobby sign and the HUD show, as the server asks.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any

HoldBot.start()
-- This window may not be the one in front, which would block every action.
InputController.setForced(true)

local ask = ReplicatedStorage:WaitForChild("LobbyTestAsk") :: RemoteFunction
local ready = ReplicatedStorage:WaitForChild("LobbyTestReady") :: RemoteEvent

local held: number? = nil -- the yaw the camera is kept at

local function answer(question: string, value: any): any
	if question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
		held = nil
	elseif question == "press" then
		local action = player:WaitForChild(value[1]):WaitForChild(value[2])
		local key = action:WaitForChild("Test") :: InputBinding
		key:Fire(true)
		task.wait(0.1)
		key:Fire(false)
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "sign" then
		local sign = CollectionService:GetTagged("LobbySign")[1]
		local label = sign and sign:FindFirstChildWhichIsA("TextLabel", true)
		local top = (player:WaitForChild("PlayerGui") :: any):WaitForChild("HUD"):WaitForChild("Top")
		return { sign = if label then label.Text else nil, hud = top:WaitForChild("Status").Text }
	end
	return true
end

ask.OnClientInvoke = answer

RunService:BindToRenderStep("LobbyTest", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	if held and camera and camera.CameraType == Enum.CameraType.Custom then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
