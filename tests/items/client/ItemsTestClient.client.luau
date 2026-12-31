-- Test only, built by items.project.json and never published. Presses prompts through the engine and
-- reports which prompts, labels and carried item this screen shows.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local Remotes = require(ReplicatedStorage:WaitForChild("Shared").Remotes)

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local InputController =
	require(client:WaitForChild("Controllers"):WaitForChild("InputController") :: ModuleScript) :: any

HoldBot.start()

local clues: { [number]: any } = {}
local everTold = false
(Remotes.get("TaskPlaces") :: RemoteEvent).OnClientEvent:Connect(function(_roundId: number, list: { any })
	table.clear(clues)
	for _, place in list do
		clues[place.id] = { clue = place.clue, position = place.position, state = place.state }
		everTold = everTold or place.clue ~= nil
	end
end)

-- While set, the view is kept on this point, as prompts are only shown on screen.
local aim: Vector3? = nil
RunService:BindToRenderStep("ItemsTest", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	if aim and camera then
		camera.CFrame = CFrame.lookAt(camera.CFrame.Position, aim)
	end
end)

local shownNow: { [ProximityPrompt]: boolean } = {}
ProximityPromptService.PromptShown:Connect(function(prompt)
	shownNow[prompt] = true
end)
ProximityPromptService.PromptHidden:Connect(function(prompt)
	shownNow[prompt] = nil
end)

-- What stands between the view and a point, other than the player's own body.
local function between(point: Vector3): string
	local camera = Workspace.CurrentCamera :: Camera
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local from = camera.CFrame.Position
	local hit = Workspace:Raycast(from, point - from, params)
	return if hit then hit.Instance:GetFullName() else "nothing"
end

local function promptOf(part: Instance, taskId: number): ProximityPrompt?
	for _, child in part:GetChildren() do
		if child:IsA("ProximityPrompt") and child:GetAttribute("TaskId") == taskId then
			return child
		end
	end
	return nil
end

-- Holds E on a task's prompt through the engine. force switches it on first, as a changed client could.
local function press(value: any): any
	local part, taskId, force = value[1] :: BasePart, value[2] :: number, value[3] == true
	InputController.setForced(true)
	aim = part.Position
	local prompt: ProximityPrompt? = nil
	local deadline = os.clock() + 8
	repeat
		RunService.PreRender:Wait()
		prompt = promptOf(part, taskId)
	until prompt or os.clock() > deadline
	local found = prompt
	if not found then
		aim = nil
		InputController.setForced(false)
		return { found = false, shown = false, pressed = false, detail = "found false" }
	end
	-- As a player would, only once it is on the screen. A forced one may never be.
	local shownBy = os.clock() + (if force then 0.4 else 8)
	while not shownNow[found] and os.clock() < shownBy do
		RunService.Heartbeat:Wait()
	end
	local shown = shownNow[found] == true
	local enabled, blocker = found.Enabled, between(part.Position)
	local away = ((Workspace.CurrentCamera :: Camera).CFrame.Position - part.Position).Magnitude
	local pressed = false
	local connection = found.Triggered:Connect(function()
		pressed = true
	end)
	local keep = if force
		then RunService.Heartbeat:Connect(function()
			found.Enabled = true
		end)
		else nil
	if force then
		found.Enabled = true
		task.wait(0.2)
	end
	found:InputHoldBegin()
	local untilTime = os.clock() + found.HoldDuration + 2
	while not pressed and os.clock() < untilTime do
		RunService.Heartbeat:Wait()
	end
	found:InputHoldEnd()
	task.wait(0.3)
	connection:Disconnect()
	if keep then
		keep:Disconnect()
	end
	aim = nil
	InputController.setForced(false)
	return {
		found = true,
		shown = shown,
		pressed = pressed,
		detail = string.format(
			"found true, enabled %s, shown %s, pressed %s, %.1f studs away, in the way: %s",
			tostring(enabled),
			tostring(shown),
			tostring(pressed),
			away,
			blocker
		),
	}
end

-- The prompts this screen may show at the lockers, by the task they are for.
local function lockerPrompts(): { [string]: number }
	local on: { [string]: number } = {}
	for _, instance in Workspace:GetDescendants() do
		if instance:IsA("ProximityPrompt") and instance.Enabled and instance:GetAttribute("OnlyFor") then
			local key = tostring(instance:GetAttribute("TaskId"))
			on[key] = (on[key] or 0) + 1
		end
	end
	return on
end

-- The part of the screen the carried item takes, with everything but what is off the screen. In
-- fractions from the top left.
local function heldBounds(): any
	local camera = Workspace.CurrentCamera :: Camera
	local model = camera:FindFirstChild("HeldItem")
	if not model then
		return nil
	end
	local left: number, right: number, top: number, bottom: number = math.huge, -math.huge, math.huge, -math.huge
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		for x = -1, 1, 2 do
			for y = -1, 1, 2 do
				for z = -1, 1, 2 do
					local corner = part.CFrame * (part.Size / 2 * Vector3.new(x, y, z))
					local at = camera:WorldToViewportPoint(corner)
					left, right = math.min(left, at.X), math.max(right, at.X)
					top, bottom = math.min(top, at.Y), math.max(bottom, at.Y)
				end
			end
		end
	end
	local screen = camera.ViewportSize
	left, right = math.clamp(left / screen.X, 0, 1), math.clamp(right / screen.X, 0, 1)
	top, bottom = math.clamp(top / screen.Y, 0, 1), math.clamp(bottom / screen.Y, 0, 1)
	local label = model:FindFirstChild("Number", true) :: TextLabel?
	local tag = model:FindFirstChild("Tag") :: BasePart?
	local digits = 0
	if label and tag then
		local up = camera:WorldToViewportPoint(tag.CFrame * Vector3.new(0, tag.Size.Y / 2, -tag.Size.Z / 2)).Y
		local down = camera:WorldToViewportPoint(tag.CFrame * Vector3.new(0, -tag.Size.Y / 2, -tag.Size.Z / 2)).Y
		digits = math.abs(down - up) / screen.Y * label.TextBounds.Y / math.max(label.AbsoluteSize.Y, 1)
	end
	return {
		left = left,
		right = right,
		top = top,
		bottom = bottom,
		area = (right - left) * (bottom - top),
		text = label and label.Text,
		digits = digits,
	}
end

-- The most room it takes, and how far it moves on the screen, over some seconds.
local function watchHeld(seconds: number): any
	local all: any = nil
	local frames, missing, moved = 0, 0, 0
	local first: any = nil
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		RunService.PreSimulation:Wait()
		local now = heldBounds()
		frames += 1
		if not now then
			missing += 1
			continue
		end
		first = first or now
		moved = math.max(moved, math.abs(now.right - first.right), math.abs(now.bottom - first.bottom))
		if not all then
			all = now
		else
			all.left, all.top = math.min(all.left, now.left), math.min(all.top, now.top)
			all.area, all.digits = math.max(all.area, now.area), math.min(all.digits, now.digits)
			all.text = if all.text == now.text then now.text else "changed"
		end
	end
	return { all = all, frames = frames, missing = missing, moved = moved }
end

local function answer(question: string, value: any): any
	if question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	elseif question == "clues" then
		local list = {}
		for id, place in clues do
			list[tostring(id)] = place
		end
		return { list = list, ever = everTold }
	elseif question == "press" then
		return press(value)
	elseif question == "lockers" then
		task.wait(0.3)
		return lockerPrompts()
	elseif question == "watch" then
		return watchHeld(value)
	elseif question == "label" then
		-- The label over a task's item, as this screen shows it.
		local made = Workspace:FindFirstChild("Tasks")
		local folder = made and made:FindFirstChild(tostring(value))
		local label = folder and folder:FindFirstChild("Number", true)
		return if label and label:IsA("TextLabel") then label.Text else nil
	elseif question == "hold" then
		InputController.setForced(value[3])
		local binding = player:WaitForChild(value[1]):WaitForChild(value[2]):WaitForChild("Test") :: InputBinding
		binding:Fire(value[3])
	elseif question == "aim" then
		aim = value
	end
	return true
end

local ask = ReplicatedStorage:WaitForChild("ItemsTestAsk") :: RemoteFunction
ask.OnClientInvoke = answer

local ready = ReplicatedStorage:WaitForChild("ItemsTestReady") :: RemoteEvent
ready:FireServer()
