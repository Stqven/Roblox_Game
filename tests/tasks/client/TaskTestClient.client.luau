-- Test only, built by tasks.project.json and never published. Presses prompts and says what this
-- client sees when the server asks.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared").Remotes)

local player = Players.LocalPlayer
local ask = ReplicatedStorage:WaitForChild("TaskTestAsk") :: RemoteFunction
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local places: { any } = {}
local most = 0
(Remotes.get("TaskPlaces") :: RemoteEvent).OnClientEvent:Connect(function(_roundId: number, list: { any })
	places = list
	most = math.max(most, #list)
end)

local shown: { [ProximityPrompt]: boolean } = {}
ProximityPromptService.PromptShown:Connect(function(prompt)
	shown[prompt] = true
end)
ProximityPromptService.PromptHidden:Connect(function(prompt)
	shown[prompt] = nil
end)

-- While set, the view is kept on this point, as prompts are only shown on screen.
local aim: Vector3? = nil
RunService:BindToRenderStep("TaskTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if aim and camera then
		camera.CFrame = CFrame.lookAt(camera.CFrame.Position, aim)
	end
end)

-- Presses E through the engine, the way a changed client could: with the line of sight off, and with
-- far set, from any distance.
local function press(part: BasePart, far: boolean): { found: boolean, shown: boolean }
	local prompt = part:WaitForChild("ProximityPrompt", 5)
	if not prompt or not prompt:IsA("ProximityPrompt") then
		return { found = false, shown = false }
	end
	-- A test window without focus has its prompts off.
	InputController.setForced(true)
	prompt.RequiresLineOfSight = false
	if far then
		prompt.MaxActivationDistance = 1000
	end
	aim = part.Position
	task.wait(1)
	local wasShown = shown[prompt] == true
	prompt:InputHoldBegin()
	task.wait(prompt.HoldDuration + 0.3)
	prompt:InputHoldEnd()
	InputController.setForced(false)
	return { found = true, shown = wasShown }
end

ask.OnClientInvoke = function(what: string, part: BasePart?, far: boolean?): any
	if what == "press" then
		return press(part :: BasePart, far == true)
	elseif what == "label" then
		local hud = player:WaitForChild("PlayerGui"):WaitForChild("HUD")
		local label = hud:WaitForChild("TasksSlot"):WaitForChild("Tasks") :: TextLabel
		return { text = label.Text, visible = label.Visible }
	elseif what == "places" then
		return { count = #places, most = most }
	elseif what == "shown" then
		InputController.setForced(true)
		aim = (part :: BasePart).Position
		task.wait(1.5)
		local count = 0
		for _ in shown do
			count += 1
		end
		InputController.setForced(false)
		return count
	elseif what == "enabled" then
		task.wait(0.5)
		local context = player:FindFirstChild("StudentContext") :: InputContext?
		return { prompts = ProximityPromptService.Enabled, context = context ~= nil and context.Enabled }
	end
	return false
end

local ready = ReplicatedStorage:WaitForChild("TaskTestReady") :: RemoteEvent
ready:FireServer()
