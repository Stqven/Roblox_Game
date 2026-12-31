-- Test only, built by spectate.project.json and never published. Presses keys, sends bad requests as a
-- cheating client would, and reports what this screen shows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local SpottedView = require(controllers:WaitForChild("SpottedView") :: ModuleScript) :: any
local Shared = ReplicatedStorage:WaitForChild("Shared")
local LowBody = require(Shared:WaitForChild("Movement"):WaitForChild("LowBody") :: ModuleScript) :: any
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any

HoldBot.start()
InputController.setForced(true)

local ask = ReplicatedStorage:WaitForChild("SpectateTestAsk") :: RemoteFunction
local gui = player:WaitForChild("PlayerGui") :: any
local held: number? = nil -- the yaw the camera is kept at

local function characterOf(userId: any): Model?
	local other = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	return other and other.Character
end

local function eyeOf(character: Model): Vector3?
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return nil
	end
	local floor = LowBody.floorHeight(humanoid, root)
	return Vector3.new(root.Position.X, floor + LowBody.eyeHeight(character), root.Position.Z)
end

-- What still shows of a head, and of anything worn that isn't on the legs.
local function headShows(character: Model): { string }
	local shows = {}
	for _, instance in character:GetDescendants() do
		if not instance:IsA("BasePart") or instance.Transparency >= 1 or instance.LocalTransparencyModifier >= 1 then
			continue
		end
		local accessory = instance:FindFirstAncestorOfClass("Accessory")
		if instance.Name == "Head" or (accessory and string.find(accessory.Name, "Test")) then
			table.insert(shows, instance:GetFullName())
		end
	end
	return shows
end

local function degrees(cosine: number): number
	return math.deg(math.acos(math.clamp(cosine, -1, 1)))
end

-- The view over some seconds, against the body with that id: the farthest from its eyes, the most tilt,
-- how far the view itself moved and turned, and how often the head showed.
local function sample(userId: number, seconds: number): any
	local camera = Workspace.CurrentCamera :: Camera
	local first = camera.CFrame
	local out = { away = 0, tilt = 0, moved = 0, turned = 0, off = 0, shown = 0, frames = 0 }
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		RunService.PostSimulation:Wait()
		local character = characterOf(userId)
		local eye = character and eyeOf(character)
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not character or not eye or not root then
			continue
		end
		local frame = camera.CFrame
		out.frames += 1
		out.away = math.max(out.away, (frame.Position - eye).Magnitude)
		out.tilt = math.max(out.tilt, degrees(frame.UpVector.Y))
		out.moved = math.max(out.moved, (frame.Position - first.Position).Magnitude)
		out.turned = math.max(out.turned, degrees(frame.LookVector:Dot(first.LookVector)))
		out.shown = math.max(out.shown, #headShows(character))
		out.off = degrees(frame.LookVector:Dot((root.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit))
	end
	return out
end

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
	elseif question == "press" then
		local context = player:FindFirstChild(value[1]) or gui:WaitForChild("Spectate"):WaitForChild(value[1])
		local action = context:WaitForChild(value[2])
		local key = action:FindFirstChild("Test") :: InputBinding?
		if not key then
			key = Instance.new("InputBinding")
			local made = key :: InputBinding
			made.Name = "Test"
			made.Type = Enum.InputBindingType.Scriptable
			made.Parent = action
			task.wait(0.1)
		end
		(key :: InputBinding):Fire(true)
		task.wait(0.1);
		(key :: InputBinding):Fire(false)
	elseif question == "ask" then
		local remote = (ReplicatedStorage :: any).RemoteEvents.Spectate :: RemoteEvent
		for _, arguments in value do
			remote:FireServer(table.unpack(arguments))
		end
	elseif question == "watches" then
		-- Until this screen shows that Student, or nobody.
		local wanted = value or nil
		local untilTime = os.clock() + 3
		while os.clock() < untilTime do
			RunService.PreRender:Wait()
			local camera = Workspace.CurrentCamera :: Camera
			local character = characterOf(wanted)
			local eye = character and eyeOf(character)
			if player:GetAttribute("Watching") == wanted and camera.CameraType == Enum.CameraType.Scriptable then
				if wanted == nil or (eye and (camera.CFrame.Position - eye).Magnitude < 1.5) then
					return true
				end
			end
		end
		return false
	elseif question == "sample" then
		return sample(value[1], value[2])
	elseif question == "head" then
		local character = characterOf(value)
		return if character then #headShows(character) else -1
	elseif question == "parts" then
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
		params.MaxParts = 0
		return #Workspace:GetPartBoundsInRadius(value[1], value[2], params)
	elseif question == "pitch" then
		-- Whether another player's view reaches this client at all.
		local other = Players:GetPlayerByUserId(value) :: Player
		local ok, state = pcall(function()
			return (other :: any):GetCameraState()
		end)
		local frame = ok and type(state) == "table" and state.CFrame
		return if typeof(frame) == "CFrame"
			then `pitch {math.deg(math.asin(frame.LookVector.Y))}`
			else `nothing usable: {state}`
	elseif question == "pitchTo" then
		held = nil
		local camera = Workspace.CurrentCamera :: Camera
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(math.rad(value), 0, 0)
	elseif question == "view" then
		local camera = Workspace.CurrentCamera :: Camera
		local panel = gui:WaitForChild("Spectate")
		local top = gui:WaitForChild("HUD"):WaitForChild("Top")
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		return {
			type = camera.CameraType.Name,
			mine = humanoid ~= nil and camera.CameraSubject == humanoid,
			position = camera.CFrame.Position,
			panel = panel.Enabled,
			name = panel.Watching.Text,
			buttons = panel.Next.Visible,
			timer = top.Status.Visible and top.Status.Text or "",
			result = top.Result.Visible and top.Result.Text or "",
			spotted = SpottedView.amount,
			mouse = UserInputService.MouseBehavior.Name,
			acts = InputController.canAct(),
		}
	end
	return true
end

ask.OnClientInvoke = answer

RunService:BindToRenderStep("SpectateTest", Enum.RenderPriority.Camera.Value + 1, function()
	local camera = Workspace.CurrentCamera
	if held and camera and camera.CameraType == Enum.CameraType.Custom then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("SpectateTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
