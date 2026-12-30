-- Test only, built by hold.project.json and never published. Presses keys through the test bindings,
-- tries to break free as a cheating Student would, and reports what this screen shows.
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local ThrowEffects = require(controllers:WaitForChild("ThrowEffects") :: ModuleScript) :: any

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
HoldBot.start()

local ask = ReplicatedStorage:WaitForChild("HoldTestAsk") :: RemoteFunction

local stages: { string } = {}
ThrowEffects.observer = function(_student: Player, stage: string)
	table.insert(stages, stage)
	-- Nothing of the thrown body may push a player.
	local body = Workspace:FindFirstChild("ThrownStudent")
	for _, part in if body then body:GetDescendants() else {} do
		if
			part:IsA("BasePart")
			and part.CanCollide
			and PhysicsService:CollisionGroupsAreCollidable(part.CollisionGroup, "Default")
		then
			table.insert(stages, `{part.Name} meets players`)
		end
	end
end

local held: number? = nil -- the yaw the camera is kept at
local pitch = 0
local cheating = false

local function binding(contextName: string, actionName: string): InputBinding
	return player:WaitForChild(contextName):WaitForChild(actionName):WaitForChild("Test") :: InputBinding
end

local function press(value: any)
	local key = binding(value[1], value[2])
	key:Fire(true)
	task.wait(0.1)
	key:Fire(false)
end

local function spam(value: any)
	local key = binding(value[1], value[2])
	local untilTime = os.clock() + value[3]
	while os.clock() < untilTime do
		key:Fire(true)
		RunService.Heartbeat:Wait()
		key:Fire(false)
		RunService.Heartbeat:Wait()
	end
	key:Fire(false)
end

-- Everything a changed client could try on its own copy of the world.
local function cheat(seconds: number)
	cheating = true
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and root and root:IsA("BasePart") and humanoid then
			for _, context in { "StudentContext", "ChaserContext", "HoldContext" } do
				for _, action in (player:WaitForChild(context) :: Instance):GetChildren() do
					local test = action:FindFirstChild("Test")
					if test then
						(test :: InputBinding):Fire(math.random() < 0.5)
					end
				end
			end
			humanoid.PlatformStand = false
			humanoid.WalkSpeed = 60
			humanoid.Jump = true
			humanoid:Move(Vector3.new(1, 0, 0))
			root.CFrame += Vector3.new(3, 0, 0)
			root.AssemblyLinearVelocity = Vector3.new(50, 40, 0)
			local weld = root:FindFirstChild("Hold")
			if weld then
				(weld :: any).Enabled = false
			end
			player:SetAttribute("Status", "Alive")
		end
		RunService.Heartbeat:Wait()
	end
	cheating = false
	for _, context in { "StudentContext", "ChaserContext", "HoldContext" } do
		for _, action in (player:WaitForChild(context) :: Instance):GetChildren() do
			local test = action:FindFirstChild("Test")
			if test then
				(test :: InputBinding):Fire(false)
			end
		end
	end
end

local function rootOf(who: Player): BasePart?
	local root = who.Character and who.Character:FindFirstChild("HumanoidRootPart")
	return root :: BasePart?
end

local function copies(): number
	local count = 0
	for _, child in Workspace:GetChildren() do
		if child.Name == "ThrownStudent" or child.Name == "Square" then
			count += 1
		end
	end
	return count
end

local function answer(question: string, value: any): any
	if question == "where" then
		local root = rootOf(player)
		return if root then root.Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "pitch" then
		pitch = value
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "press" then
		press(value)
	elseif question == "spam" then
		spam(value)
	elseif question == "cheat" then
		cheat(value)
	elseif question == "hold" then
		binding(value[1], value[2]):Fire(value[3])
	elseif question == "force" then
		InputController.setForced(value)
		task.wait(0.4)
	elseif question == "stages" then
		local seen = table.clone(stages)
		table.clear(stages)
		return seen
	elseif question == "view" then
		local camera = Workspace.CurrentCamera :: Camera
		local label = (player:WaitForChild("PlayerGui") :: any):FindFirstChild("Hold", true)
		local other = Players:GetPlayerByUserId(value or 0)
		local look = other and Workspace:FindFirstChild(`ChaserLook_{other.Name}`)
		local head = look and look:FindFirstChild("PrincipalHead", true)
		local surface = head and head:FindFirstChildOfClass("SurfaceAppearance")
		return {
			type = camera.CameraType.Name,
			frame = camera.CFrame,
			copies = copies(),
			hint = label ~= nil and label.Visible,
			hintText = label and label.Text,
			head = if surface then surface.Color else nil,
		}
	elseif question == "gap" then
		-- How far apart two bodies are on this screen, over a second.
		local first, second = Players:GetPlayerByUserId(value[1]), Players:GetPlayerByUserId(value[2])
		local least, most = math.huge, 0
		local untilTime = os.clock() + 1
		while first and second and os.clock() < untilTime do
			local a, b = rootOf(first), rootOf(second)
			if a and b then
				local apart = (a.Position - b.Position).Magnitude
				least, most = math.min(least, apart), math.max(most, apart)
			end
			RunService.PreRender:Wait()
		end
		return { least, most }
	end
	return true
end

ask.OnClientInvoke = answer

-- Before HoldView, as a player's own mouse would be.
RunService:BindToRenderStep("HoldTest", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	if held and camera and not cheating and camera.CameraType == Enum.CameraType.Custom then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0) * CFrame.Angles(pitch, 0, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("HoldTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
