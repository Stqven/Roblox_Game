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

-- Looks at a part until its prompt shows, as a player would before pressing. A slow window can take
-- seconds. Gives up if the prompt is switched off, or after 10 s.
local function aimAt(part: BasePart, far: boolean): ProximityPrompt?
	local prompt = part:WaitForChild("ProximityPrompt", 5)
	if not prompt or not prompt:IsA("ProximityPrompt") then
		return nil
	end
	-- A test window without focus has its prompts off.
	InputController.setForced(true)
	-- The way a changed client could: with the line of sight off, and with far set, from any distance.
	prompt.RequiresLineOfSight = false
	if far then
		prompt.MaxActivationDistance = 1000
	end
	aim = part.Position
	local deadline = os.clock() + 10
	while not shown[prompt] and prompt.Enabled and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	return prompt
end

-- Holds E through the engine until the prompt triggers here, or for 3 s.
local function press(part: BasePart, far: boolean): { found: boolean, shown: boolean, pressed: boolean }
	local prompt = aimAt(part, far)
	if not prompt then
		return { found = false, shown = false, pressed = false }
	end
	local wasShown = shown[prompt] == true
	local pressed = false
	local connection = prompt.Triggered:Connect(function()
		pressed = true
	end)
	prompt:InputHoldBegin()
	local deadline = os.clock() + 3
	while not pressed and wasShown and os.clock() < deadline do
		RunService.Heartbeat:Wait()
	end
	prompt:InputHoldEnd()
	task.wait(0.3)
	connection:Disconnect()
	InputController.setForced(false)
	return { found = true, shown = wasShown, pressed = pressed }
end

ask.OnClientInvoke = function(what: string, part: BasePart?, far: boolean?): any
	if what == "press" then
		return press(part :: BasePart, far == true)
	elseif what == "aim" then
		local prompt = aimAt(part :: BasePart, false)
		return prompt ~= nil and shown[prompt] == true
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
		-- As if this window were in front, so that only the role and status decide.
		InputController.setForced(true)
		task.wait(0.5)
		local result = { prompts = ProximityPromptService.Enabled, canAct = InputController.canAct() }
		InputController.setForced(false)
		return result
	elseif what == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
		return true
	end
	return false
end

local ready = ReplicatedStorage:WaitForChild("TaskTestReady") :: RemoteEvent
ready:FireServer()
