-- Test only, built by body.project.json and never published. Answers the server's questions about
-- what this client sees, turns the camera when asked, and fails on any frame that shows the view
-- beyond a wall. That last check keeps running, so walk into walls and corners by hand too.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local ChaserLook = require(controllers:WaitForChild("ChaserLook") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("BodyTestAsk") :: RemoteFunction

-- The camera is held at this yaw and pitch while set.
local held: Vector2? = nil
local wallFrames = 0

local function mapParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	return params
end

local function rootOf(): BasePart?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function watchWalls()
	local camera, root = Workspace.CurrentCamera, rootOf()
	if not camera or not root then
		return
	end
	local view = camera.CFrame.Position
	local body = Vector3.new(root.Position.X, view.Y, root.Position.Z)
	-- Further apart than this the view is still catching up with a teleport.
	if (view - body).Magnitude > 4 then
		return
	end
	local hit = Workspace:Raycast(body, view - body, mapParams())
	if hit then
		wallFrames += 1
		if wallFrames <= 5 then
			warn(`[BodyTest] FAIL AC3: {hit.Instance.Name} is between the body and the view`)
		end
	end
end

local function visibility(character: Model, name: string): number
	local part = character:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part.LocalTransparencyModifier else -1
end

local COLUMNS, ROWS = 96, 54

-- What kind of thing a drawn part is, from its name. Her sleeves and hands are not the avatar's arms.
local function kindOf(part: Instance, worn: Instance?): string
	local name = part.Name
	if worn and part:IsDescendantOf(worn) then
		return if name == "Dress" or name == "Shoe" then name else "other"
	elseif string.find(name, "Foot") or string.find(name, "Leg") then
		return "legs"
	elseif string.find(name, "Torso") then
		return "torso"
	elseif string.find(name, "Arm") or string.find(name, "Hand") then
		return "arms"
	end
	return "other"
end

-- The share of the screen, in percent, that each kind of the player's own drawn parts covers: a ray
-- through each point of a grid, against only what is drawn.
local function onScreen(): { [string]: number }
	local camera = Workspace.CurrentCamera :: Camera
	local drawn: { Instance } = {}
	local worn = Workspace:FindFirstChild(`ChaserLook_{player.Name}`)
	local function add(root: Instance)
		for _, instance in root:GetDescendants() do
			if instance:IsA("BasePart") and instance.Transparency < 1 and instance.LocalTransparencyModifier < 1 then
				-- The temporary look takes no rays. Here, on a test client only, it has to.
				if root == worn then
					instance.CanQuery = true
				end
				table.insert(drawn, instance)
			end
		end
	end
	add(player.Character :: Model)
	if worn then
		add(worn)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = drawn
	local shares = { legs = 0, torso = 0, arms = 0, Dress = 0, Shoe = 0, other = 0 } :: { [string]: number }
	local size = camera.ViewportSize
	for column = 1, COLUMNS do
		for row = 1, ROWS do
			local ray = camera:ViewportPointToRay((column - 0.5) * size.X / COLUMNS, (row - 0.5) * size.Y / ROWS)
			local hit = Workspace:Raycast(ray.Origin, ray.Direction * 20, params)
			if hit then
				shares[kindOf(hit.Instance, worn)] += 100 / (COLUMNS * ROWS)
			end
		end
	end
	return shares
end

local function answer(question: string, value: any): any
	local camera = Workspace.CurrentCamera :: Camera
	if question == "look" then
		held = value
		task.wait(0.5)
		return true
	elseif question == "release" then
		held = nil
		return true
	elseif question == "turn" then
		held = Vector2.new(value, 0)
		-- Long enough to have stopped turning. The server reads the body while the view is held.
		local frames, start = 0, os.clock()
		while os.clock() - start < 0.5 do
			RunService.PreRender:Wait()
			frames += 1
		end
		return { yaw = value, fps = frames / (os.clock() - start) }
	elseif question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else Vector3.one * math.huge
	elseif question == "view" then
		local hit = Workspace:Raycast(camera.CFrame.Position, Vector3.new(0, -50, 0), mapParams())
		local character = player.Character :: Model
		return {
			mode = player.CameraMode.Name,
			maxZoom = player.CameraMaxZoomDistance,
			distance = (camera.CFrame.Position - camera.Focus.Position).Magnitude,
			eyeHeight = if hit then hit.Distance else -1,
			head = visibility(character, "Head"),
			torso = visibility(character, "UpperTorso"),
			foot = visibility(character, "LeftFoot"),
		}
	elseif question == "screen" then
		return onScreen()
	elseif question == "sees" then
		-- Another player's body, as this client draws it.
		local character = (Players:FindFirstChild(value) :: Player).Character
		return if character
			then { head = visibility(character, "Head"), torso = visibility(character, "UpperTorso") }
			else { head = -1, torso = -1 }
	elseif question == "walls" then
		return wallFrames
	elseif question == "chaser" then
		local character = player.Character :: Model
		local look = Workspace:FindFirstChild(`ChaserLook_{player.Name}`)
		return {
			parts = if look then #look:GetChildren() else 0,
			foot = visibility(character, "LeftFoot"),
		}
	end
	return nil
end

ask.OnClientInvoke = answer

-- Walks the character while the server asks, on this side of the prediction too.
RunService:BindToAnimation(function()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local walk = character and character:GetAttribute("TestWalk")
	if humanoid and typeof(walk) == "Vector3" then
		humanoid:Move(walk)
	end
end, Enum.StepFrequency.Hz60, 3100)

-- After the view has been placed.
RunService:BindToRenderStep("BodyTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	watchWalls()
	if held then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held.X, 0) * CFrame.Angles(held.Y, 0, 0)
	end
end)

local function standIn(model: Instance)
	if model:IsA("Model") and model.Name == "ChaserStandIn" then
		ChaserLook.add(model)
	end
end
Workspace.ChildAdded:Connect(standIn)
for _, child in Workspace:GetChildren() do
	standIn(child)
end

local ready = ReplicatedStorage:WaitForChild("BodyTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
