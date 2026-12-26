-- Test only, built by controls.project.json and never published. Presses actions through the test
-- bindings when the server asks, and types in a text box.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("ControlsTestAsk") :: RemoteFunction

local gui = Instance.new("ScreenGui")
gui.ResetOnSpawn = false
local box = Instance.new("TextBox")
box.Size = UDim2.fromOffset(200, 40)
box.Position = UDim2.fromScale(0.4, 0.8)
box.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")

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
	elseif question == "canAct" then
		return InputController.canAct()
	elseif question == "type" then
		-- A real text box, so that this goes through the same check as the chat.
		if value then
			box:CaptureFocus()
		else
			box:ReleaseFocus()
		end
		task.wait(0.4)
		return box:IsFocused()
	elseif question == "flicker" then
		-- Into the text box and out again within one step. setForced makes the controller look at once.
		box:CaptureFocus()
		InputController.setForced(false)
		local was = InputController.canAct()
		box:ReleaseFocus()
		InputController.setForced(false)
		task.wait(0.4)
		return { blocked = not was, canAct = InputController.canAct() }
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
