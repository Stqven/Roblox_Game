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
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintBot") :: ModuleScript) :: any
local WallBot = require(ReplicatedStorage:WaitForChild("WallBot") :: ModuleScript) :: any
local WallRunEffects = require(controllers:WaitForChild("WallRunEffects") :: ModuleScript) :: any
local ReducedMotion = require(controllers.Parent:WaitForChild("ReducedMotion") :: ModuleScript) :: any

-- HoldBot last, as both say which way a character walks.
SprintBot.start()
WallBot.start()
HoldBot.start()
InputController.setForced(true)

local ask = ReplicatedStorage:WaitForChild("SpectateTestAsk") :: RemoteFunction
local gui = player:WaitForChild("PlayerGui") :: any
local held: number? = nil -- the yaw the camera is kept at
local pitch = 0 -- and how far up it looks, in radians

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

-- How near the closest part of the body that still shows is to a point, and which it is.
local function nearest(character: Model, from: Vector3): (number, string)
	local best, name = math.huge, "nothing"
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 and part.LocalTransparencyModifier < 1 then
			local at, half = part.CFrame:PointToObjectSpace(from), part.Size / 2
			local inside = Vector3.new(
				math.clamp(at.X, -half.X, half.X),
				math.clamp(at.Y, -half.Y, half.Y),
				math.clamp(at.Z, -half.Z, half.Z)
			)
			if (at - inside).Magnitude < best then
				best, name = (at - inside).Magnitude, part.Name
			end
		end
	end
	return best, name
end

-- The view over some seconds, as each frame is drawn, against the body with that id: the farthest from its
-- eyes, the most tilt, how far the view itself moved and turned, how often the head showed, the nearest
-- part that shows, the limbs hidden for being too near, and the frames with the view inside the map.
local function sample(userId: number, seconds: number): any
	local camera = Workspace.CurrentCamera :: Camera
	local first = camera.CFrame
	local out = {
		away = 0,
		tilt = 0,
		moved = 0,
		turned = 0,
		off = 0,
		shown = 0,
		frames = 0,
		near = math.huge,
		part = "nothing",
		limbs = "",
		inside = 0,
	}
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	local untilTime = os.clock() + seconds
	local function look()
		local character = characterOf(userId)
		local eye = character and eyeOf(character)
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not character or not eye or not root then
			return
		end
		local frame = camera.CFrame
		out.frames += 1
		out.away = math.max(out.away, (frame.Position - eye).Magnitude)
		out.tilt = math.max(out.tilt, degrees(frame.UpVector.Y))
		out.moved = math.max(out.moved, (frame.Position - first.Position).Magnitude)
		out.turned = math.max(out.turned, degrees(frame.LookVector:Dot(first.LookVector)))
		out.shown = math.max(out.shown, #headShows(character))
		out.off = degrees(frame.LookVector:Dot((root.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit))
		local apart, name = nearest(character, frame.Position)
		if apart < out.near then
			out.near, out.part = apart, name
		end
		if #Workspace:GetPartBoundsInRadius(frame.Position, 0.05, params) > 0 then
			out.inside += 1
		end
		for _, side in { "Left", "Right" } do
			for _, limb in { "UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot" } do
				local part = character:FindFirstChild(side .. limb) :: BasePart?
				if part and part.LocalTransparencyModifier >= 1 and not string.find(out.limbs, part.Name) then
					out.limbs ..= part.Name .. " "
				end
			end
		end
	end
	-- After every view step, so that the camera and the bodies are as they are about to be drawn.
	RunService:BindToRenderStep("SpectateSample", Enum.RenderPriority.Last.Value, look)
	while os.clock() < untilTime do
		RunService.Heartbeat:Wait()
	end
	RunService:UnbindFromRenderStep("SpectateSample")
	return out
end

-- Rays over the whole screen, to measure how much of it a body covers. The middle is the middle third
-- each way.
local COLUMNS, ROWS = 33, 21
local WALL_RUN_OVER = 0.3 -- s without a run before it counts as ended

type Ray = { way: Vector3, middle: boolean }

local function screenRays(camera: Camera): { Ray }
	local size = camera.ViewportSize
	local high = math.tan(math.rad(camera.FieldOfView) / 2)
	local wide = high * size.X / size.Y
	local rays = {}
	for row = 1, ROWS do
		for column = 1, COLUMNS do
			local x, y = (column - 0.5) / COLUMNS * 2 - 1, (row - 0.5) / ROWS * 2 - 1
			table.insert(rays, {
				way = camera.CFrame:VectorToWorldSpace(Vector3.new(x * wide, y * high, -1)),
				middle = math.abs(x) <= 1 / 3 and math.abs(y) <= 1 / 3,
			})
		end
	end
	return rays
end

-- Whether a ray from a point meets a part's box, in front of it or from inside. A limb fills less than
-- its box, so this never finds too little.
local function meets(part: BasePart, from: Vector3, way: Vector3): boolean
	local at, along, half = part.CFrame:PointToObjectSpace(from), part.CFrame:VectorToObjectSpace(way), part.Size / 2
	local a, b = (-half - at) / along, (half - at) / along
	local near, far = a:Min(b), a:Max(b)
	local leaves = math.min(far.X, far.Y, far.Z)
	return leaves > 0 and math.max(near.X, near.Y, near.Z) <= leaves
end

-- What this screen, a watcher's, shows of that Student's wall run: from its first frame to its last.
local function watchWallRun(userId: number): any
	local camera = Workspace.CurrentCamera :: Camera
	local out = {
		frames = 0,
		tilt = 0,
		away = 0,
		travelled = 0,
		followed = 0,
		inside = 0,
		heads = 0,
		near = math.huge,
		nearPart = "nothing",
		nearShare = 0,
		most = 0,
		mostPart = "nothing",
		covered = 0,
		middle = 0,
		middlePart = "nothing",
	}
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	local firstEye: Vector3? = nil
	local firstView = Vector3.zero
	local lastRun: number? = nil
	local function look()
		local character = characterOf(userId)
		local eye = character and eyeOf(character)
		if not character or not eye or character:GetAttribute("WallRunning") ~= true then
			return
		end
		lastRun = os.clock()
		local frame = camera.CFrame
		if not firstEye then
			firstEye, firstView = eye, frame.Position
		end
		out.frames += 1
		out.tilt = math.max(out.tilt, degrees(frame.UpVector.Y))
		out.away = math.max(out.away, (frame.Position - eye).Magnitude)
		out.travelled = (eye - (firstEye :: Vector3)).Magnitude
		out.followed = (frame.Position - firstView).Magnitude
		out.heads = math.max(out.heads, #headShows(character))
		if #Workspace:GetPartBoundsInRadius(frame.Position, 0.05, params) > 0 then
			out.inside += 1
		end

		local rays = screenRays(camera)
		local hit: { [Ray]: boolean } = {}
		local shares: { [string]: number } = {}
		local covered, middle = 0, 0
		for _, part in character:GetDescendants() do
			if not part:IsA("BasePart") or part.Transparency >= 1 or part.LocalTransparencyModifier >= 1 then
				continue
			end
			local count = 0
			for _, ray in rays do
				if meets(part, frame.Position, ray.way) then
					count += 1
					if not hit[ray] then
						hit[ray] = true
						covered += 1
						middle += if ray.middle then 1 else 0
					end
					if ray.middle then
						out.middlePart = part.Name
					end
				end
			end
			local share = count / #rays
			shares[part.Name] = math.max(shares[part.Name] or 0, share)
			if share > out.most then
				out.most, out.mostPart = share, part.Name
			end
		end
		out.covered = math.max(out.covered, covered / #rays)
		out.middle = math.max(out.middle, middle)
		local apart, name = nearest(character, frame.Position)
		if apart < out.near then
			out.near, out.nearPart, out.nearShare = apart, name, shares[name] or 0
		end
	end
	-- As it is about to be drawn.
	RunService:BindToRenderStep("SpectateWallWatch", Enum.RenderPriority.Last.Value, look)
	local untilTime = os.clock() + 12
	while os.clock() < untilTime and not (lastRun and os.clock() - lastRun > WALL_RUN_OVER) do
		RunService.Heartbeat:Wait()
	end
	RunService:UnbindFromRenderStep("SpectateWallWatch")
	return out
end

-- Sprints, jumps past this Z and keeps on until the wall run is over. The server says which way to walk.
-- Returns how far this screen, the runner's own, leaned.
local function runWall(jumpZ: number): any
	local camera = Workspace.CurrentCamera :: Camera
	local sprint = player:WaitForChild("StudentContext"):WaitForChild("Sprint"):WaitForChild("Test") :: InputBinding
	local jump = player:WaitForChild(SprintBot.CONTEXT):WaitForChild("BotJump"):WaitForChild("Test") :: InputBinding
	local out = { frames = 0, roll = 0, lean = 0 }
	local lastRun: number? = nil
	-- A tester's own setting may turn the lean off.
	ReducedMotion.setOverride(false)
	RunService:BindToRenderStep("SpectateWallRun", Enum.RenderPriority.Last.Value, function()
		local character = player.Character
		if character and character:GetAttribute("WallRunning") == true then
			lastRun = os.clock()
			out.frames += 1
			out.roll = math.max(out.roll, math.deg(math.asin(math.clamp(math.abs(camera.CFrame.RightVector.Y), 0, 1))))
			out.lean = math.max(out.lean, math.abs(WallRunEffects.lean))
		end
	end)
	sprint:Fire(true)
	local untilTime = os.clock() + 12
	local jumpedAt: number? = nil
	while os.clock() < untilTime and not (lastRun and os.clock() - lastRun > WALL_RUN_OVER) do
		RunService.PreRender:Wait()
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and not jumpedAt and root.Position.Z <= jumpZ then
			jumpedAt = os.clock()
			jump:Fire(true)
		elseif jumpedAt and os.clock() - jumpedAt > 0.1 then
			jump:Fire(false)
			-- Past the wall without a run.
			if not lastRun and os.clock() - jumpedAt > 2.5 then
				break
			end
		end
	end
	sprint:Fire(false)
	jump:Fire(false)
	RunService:UnbindFromRenderStep("SpectateWallRun")
	ReducedMotion.setOverride(nil)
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
		-- The server gave the player's own actions a test key. The spectating ones exist only here.
		local mine = value[1] == "SpectateContext"
		local context = (if mine then ReplicatedStorage else player):WaitForChild(value[1])
		local action = context:WaitForChild(value[2])
		local key = (if mine then action:FindFirstChild("Test") else action:WaitForChild("Test")) :: InputBinding?
		if not key then
			key = Instance.new("InputBinding")
			local made = key :: InputBinding
			made.Name = "Test"
			made.Type = Enum.InputBindingType.Scriptable
			made.Parent = action
			task.wait(0.1)
		end
		-- One press must count once.
		local count = 0
		local connection = (action :: InputAction).Pressed:Connect(function()
			count += 1
		end);
		(key :: InputBinding):Fire(true)
		task.wait(0.1);
		(key :: InputBinding):Fire(false)
		task.wait(0.1)
		connection:Disconnect()
		return count
	elseif question == "run" then
		-- Sprints, slides from this Z on, and says how fast it went and whether it slid.
		local context = player:WaitForChild("StudentContext")
		local sprint = context:WaitForChild("Sprint"):WaitForChild("Test") :: InputBinding
		local slide = context:WaitForChild("Slide"):WaitForChild("Test") :: InputBinding
		local top, slid = 0, false
		sprint:Fire(true)
		local untilTime = os.clock() + 3.5
		while os.clock() < untilTime do
			RunService.PostSimulation:Wait()
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if character and root then
				top = math.max(top, (root.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude)
				slid = slid or character:GetAttribute("Sliding") == true
				if root.Position.Z < value then
					slide:Fire(true)
				end
			end
		end
		sprint:Fire(false)
		slide:Fire(false)
		return { top = top, slid = slid }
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
	elseif question == "loaded" then
		local map = Workspace:WaitForChild("Map")
		return map:WaitForChild(value, 5) ~= nil
	elseif question == "watchWallRun" then
		return watchWallRun(value)
	elseif question == "runWall" then
		return runWall(value)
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
		pitch = math.rad(value)
		task.wait(0.5)
	elseif question == "looks" then
		-- How far up this screen's view looks, and the head of that player as this screen shows it.
		local camera = Workspace.CurrentCamera :: Camera
		local character = characterOf(value)
		local head = character and character:FindFirstChild("Head") :: BasePart?
		return {
			view = math.deg(math.asin(math.clamp(camera.CFrame.LookVector.Y, -1, 1))),
			head = if head then math.deg(math.asin(math.clamp(head.CFrame.LookVector.Y, -1, 1))) else 0,
		}
	elseif question == "view" then
		local camera = Workspace.CurrentCamera :: Camera
		local panel = gui:WaitForChild("Spectate")
		local top = gui:WaitForChild("HUD"):WaitForChild("Top")
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		return {
			type = camera.CameraType.Name,
			mine = humanoid ~= nil and camera.CameraSubject == humanoid,
			humanoid = if humanoid then humanoid:GetFullName() else "none",
			subject = if camera.CameraSubject then camera.CameraSubject:GetFullName() else "none",
			room = panel.RoomCamera.Text,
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
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0) * CFrame.Angles(pitch, 0, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("SpectateTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
