-- Test only, built by stamina.project.json and never published. Drives the local character along the
-- route the server asks for, reads the stamina bar, and can edit its own stamina as a cheat would.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").GameConfig)
local Sprint = require(ReplicatedStorage.Shared.Movement.Sprint)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)

local player = Players.LocalPlayer
local Controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(Controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("StaminaTestAsk") :: RemoteFunction

-- While a number, the view faces this yaw, in degrees.
local facing: number? = nil
local onFrame: ((delta: number) -> ())? = nil
local tampering = false
local writes = 0
-- The last step this client predicted.
local lastStep = 0

SprintBot.start()
SprintBot.startSpending(function() end)
-- This window may not be the one in front, which would turn the sprint off.
InputController.setForced(true)

local function fire(contextName: string, actionName: string, value: any)
	local context = player:FindFirstChild(contextName)
	local action = context and context:FindFirstChild(actionName)
	local binding = action and action:FindFirstChild("Test")
	if binding and binding:IsA("InputBinding") then
		binding:Fire(value)
	end
end

local function inputs(move: Vector2, sprint: boolean, jump: boolean)
	fire(SprintBot.CONTEXT, "BotMove", move)
	fire(SprintBot.CONTEXT, "BotJump", jump)
	for _, contextName in { "StudentContext", "ChaserContext" } do
		fire(contextName, "Sprint", sprint)
	end
end

local function guiPart(...: string): Instance?
	local found: Instance? = player:FindFirstChild("PlayerGui")
	for _, name in { "HUD", "StaminaSlot", ... } do
		found = found and found:FindFirstChild(name)
	end
	return found
end

-- What a cheat could do on its own computer.
local function tamper()
	local character = player.Character
	if not tampering or not character then
		return
	end
	character:SetAttribute("Stamina", GameConfig.Stamina.Max)
	character:SetAttribute("StaminaTired", false)
	character:SetAttribute("StaminaRecoverTime", 0)
	writes += 1
end

-- Apart from tamper, because the simulation may not write to the screen.
local function tamperBar()
	local fill = guiPart("Bar", "Fill")
	if tampering and fill and fill:IsA("Frame") then
		fill.Size = UDim2.fromScale(1, 1)
	end
end

-- route: duration, tamper, and segments of { at, sprint, stand, jumpBelow, tap, hop }. tap is { on,
-- off } in frames. hop jumps again and again, with the sprint key let go while in the air. jumpBelow
-- jumps once the stamina seen here is that low.
local function drive(route: any): any
	tampering, writes = route.tamper == true, 0
	local elapsed, frames, done = 0, 0, false
	local current, inSegment, grounded = nil, 0, 0

	onFrame = function(delta: number)
		elapsed += delta
		frames += 1
		local segment = route.segments[1]
		for _, each in route.segments do
			if each.at <= elapsed then
				segment = each
			end
		end
		if segment ~= current then
			current, inSegment = segment, 0
		end
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local airborne = humanoid ~= nil and Sprint.inAir(humanoid:GetState())
		grounded = if airborne then 0 else grounded + delta

		local sprint = segment.sprint == true
		local jump = false
		if segment.tap then
			sprint = inSegment % (segment.tap[1] + segment.tap[2]) < segment.tap[1]
		end
		if segment.hop then
			sprint = sprint and not airborne
			jump = grounded > 0.25
		end
		if segment.jumpBelow then
			local value = character and character:GetAttribute("Stamina")
			local tired = character ~= nil and character:GetAttribute("StaminaTired") == true
			jump = not tired and type(value) == "number" and value <= segment.jumpBelow
		end
		inSegment += 1
		inputs(if segment.stand then Vector2.zero else Vector2.new(0, -1), sprint, jump)
		done = elapsed >= route.duration
	end

	while not done do
		task.wait()
	end
	onFrame, tampering = nil, false
	inputs(Vector2.zero, false, false)
	return { fps = frames / elapsed, writes = writes }
end

-- What the bar shows in each frame, with the predicted step it shows and the moment.
local function sample(seconds: number): { any }
	local samples = {}
	local connection = RunService.PreAnimation:Connect(function()
		local bar = guiPart("Bar")
		local fill = bar and bar:FindFirstChild("Fill")
		if bar and fill and bar:IsA("Frame") and fill:IsA("Frame") and bar.Visible then
			local shown = fill.Size.X.Scale * GameConfig.Stamina.Max
			table.insert(samples, { shown = shown, k = lastStep, at = Workspace:GetServerTimeNow() })
		end
	end)
	task.wait(seconds)
	connection:Disconnect()
	return samples
end

-- How often the outline lights, and whether it ever brightens again during one pulse.
local function pulses(seconds: number): any
	local result = { count = 0, strobes = 0, longest = 0 }
	local last, began, fading = 1, 0, false
	local connection = RunService.PreAnimation:Connect(function()
		local bar = guiPart("Bar")
		local outline = bar and bar:FindFirstChildOfClass("UIStroke")
		if not outline then
			return
		end
		local now = outline.Transparency
		if last >= 1 and now < 1 then
			result.count += 1
			began, fading = os.clock(), false
		elseif now < 1 then
			if now > last then
				fading = true
			elseif fading and now < last then
				result.strobes += 1
			end
		elseif last < 1 then
			result.longest = math.max(result.longest, os.clock() - began)
		end
		last = now
	end)
	task.wait(seconds)
	connection:Disconnect()
	return result
end

local function barState(): any
	local bar = guiPart("Bar")
	if not bar or not bar:IsA("Frame") then
		return { found = false }
	end
	local fill = bar:FindFirstChild("Fill") :: Frame
	local screen = (Workspace.CurrentCamera :: Camera).ViewportSize
	return {
		found = true,
		visible = bar.Visible,
		shown = fill.Size.X.Scale * GameConfig.Stamina.Max,
		-- As a share of the screen's height.
		top = (bar.AbsolutePosition.Y + GuiService:GetGuiInset().Y) / screen.Y,
	}
end

ask.OnClientInvoke = function(question: string, value: any): any
	if question == "face" then
		facing = value
	elseif question == "drive" then
		return drive(value)
	elseif question == "sample" then
		return sample(value)
	elseif question == "pulses" then
		return pulses(value)
	elseif question == "spend" then
		fire(SprintBot.CONTEXT, "BotSpend", value / 100)
		task.wait(0.1)
		fire(SprintBot.CONTEXT, "BotSpend", 0)
	elseif question == "bar" then
		return barState()
	elseif question == "ping" then
		return player:GetNetworkPing()
	end
	return true
end

RunService:BindToRenderStep("StaminaTest", Enum.RenderPriority.Camera.Value + 3, function(delta: number)
	if onFrame then
		onFrame(delta)
	end
	tamper()
	tamperBar()
	local camera = Workspace.CurrentCamera
	if camera and facing then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, math.rad(facing), 0)
	end
end)

-- Before and after the movement step.
RunService:BindToAnimation(tamper, Enum.StepFrequency.Hz60, 2999)
RunService:BindToAnimation(function()
	tamper()
	if not RunService:IsResimulating() then
		lastStep = math.floor(time() * 60 + 0.5)
	end
end, Enum.StepFrequency.Hz60, 3002)

while not (player.Character and player:FindFirstChild("StudentContext")) do
	task.wait(0.2)
end
(ReplicatedStorage:WaitForChild("StaminaTestReady") :: RemoteEvent):FireServer()
