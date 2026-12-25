-- Test only, built by controls.project.json and never published. Presses actions through the test
-- bindings when the server asks, and says which contexts are on.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("ControlsTestAsk") :: RemoteFunction

-- While set, the view faces -Z, which is the direction the test calls forward.
local facing = true

local function fire(values: { [string]: boolean })
	for contextName, actions in Actions.contexts do
		local context = player:FindFirstChild(contextName)
		if not context then
			continue
		end
		for name, value in values do
			local action = actions[name] and context:FindFirstChild(name)
			local binding = action and action:FindFirstChild("Test")
			if binding and binding:IsA("InputBinding") then
				binding:Fire(value)
			end
		end
	end
end

local function answer(question: string, value: any): any
	if question == "fire" then
		fire(value)
		task.wait(0.4)
	elseif question == "force" then
		InputController.setForced(value)
		task.wait(0.4)
	elseif question == "release" then
		facing = false
	elseif question == "contexts" then
		local on = {}
		for name in Actions.contexts do
			local context = player:FindFirstChild(name)
			on[name] = context ~= nil and context:IsA("InputContext") and context.Enabled
		end
		return on
	end
	return true
end

ask.OnClientInvoke = answer

RunService:BindToRenderStep("ControlsTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if facing and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position)
	end
end)

local ready = ReplicatedStorage:WaitForChild("ControlsTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
