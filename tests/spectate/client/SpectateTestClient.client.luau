-- Test only, built by spectate.project.json and never published. Presses keys, sends bad requests as a
-- cheating client would, and reports what this screen shows.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Seen = require(ReplicatedStorage:WaitForChild("SpectateSeen"))

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local SpottedView = require(controllers:WaitForChild("SpottedView") :: ModuleScript) :: any
local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LowBody = require(Shared:WaitForChild("Movement"):WaitForChild("LowBody") :: ModuleScript) :: any
local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintBot") :: ModuleScript) :: any
local WallBot = require(ReplicatedStorage:WaitForChild("WallBot") :: ModuleScript) :: any
local ThrowEffects = require(controllers:WaitForChild("ThrowEffects") :: ModuleScript) :: any
local ViewController = require(controllers:WaitForChild("ViewController") :: ModuleScript) :: any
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

local EYES_SETTLE = 0.5 -- s

-- The view over some seconds, as each frame is drawn, against the body with that id: the farthest from its
-- eyes, the most tilt, how far the view itself moved and turned, how often the head showed, the nearest
-- part that shows, the limbs hidden for being too near, and the frames with the view inside the map.
local function sample(userId: number, seconds: number): Seen.Sample
	local camera = Workspace.CurrentCamera :: Camera
	local first = camera.CFrame
	local out = {
		low = math.huge,
		height = 0,
		side = 0,
		fastest = 0,
		pushed = 0,
		inOneStep = 0,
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
	local wanted, wantedSince = -1, -math.huge
	local lastHeight: number? = nil
	local wasPushed = false
	-- Whether something overhead holds the view at this height above the floor.
	local function isPushed(eye: Vector3, eyes: number, root: BasePart, height: number): boolean
		local stand = GameConfig.View.StandEyeHeight
		local most = ViewController.underCeiling(eye.Y - eyes, root, stand)
		return most < stand - 0.01 and height >= most - 0.02
	end
	-- delta is the time the view was given for this frame too.
	local function look(delta: number)
		local character = characterOf(userId)
		local eye = character and eyeOf(character)
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not character or not eye or not root then
			lastHeight = nil
			return
		end
		local frame = camera.CFrame
		out.frames += 1
		local now, flat = os.clock(), Vector3.new(1, 0, 1)
		local eyes = LowBody.eyeHeight(character)
		local dropped = math.max(wanted - eyes, 0)
		if eyes ~= wanted then
			wantedSince = if wanted < 0 then -math.huge else now
			wanted = eyes
		end
		local apart3 = frame.Position - eye
		out.away = math.max(out.away, (if now - wantedSince < EYES_SETTLE then apart3 * flat else apart3).Magnitude)
		out.height = frame.Position.Y - eye.Y + eyes
		out.low = math.min(out.low, out.height)
		out.side = math.max(out.side, ((frame.Position - first.Position) * flat).Magnitude)
		local pushed = isPushed(eye, eyes, root, out.height)
		if lastHeight then
			local speed = math.abs(out.height - lastHeight) / delta
			if pushed or wasPushed then
				out.pushed = math.max(out.pushed, speed)
			else
				out.fastest = math.max(out.fastest, speed)
				-- The view settles by 95% in SmoothTime.
				local settled = 1 - math.exp(-3 * delta / GameConfig.Spectate.SmoothTime)
				out.inOneStep = math.max(out.inOneStep, dropped * settled / delta)
			end
		end
		lastHeight, wasPushed = out.height, pushed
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
local WATCH_OVER = 0.6 -- s, the same for a watcher: longer than the longest gap that the test allows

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

-- How much of the screen a body covers over some frames. The runner's own screen and the watcher's are
-- measured by the same code.
local function newCover(): Seen.Cover
	return {
		frames = 0,
		near = math.huge,
		nearPart = "nothing",
		nearShare = 0,
		most = 0,
		mostPart = "nothing",
		covered = 0,
		middle = 0,
		middlePart = "nothing",
	}
end

local function cover(out: Seen.Cover, character: Model, camera: Camera)
	local from = camera.CFrame.Position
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
			if meets(part, from, ray.way) then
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
	out.frames += 1
	out.covered = math.max(out.covered, covered / #rays)
	out.middle = math.max(out.middle, middle)
	local apart, name = nearest(character, from)
	if apart < out.near then
		out.near, out.nearPart, out.nearShare = apart, name, shares[name] or 0
	end
end

-- What this screen, a watcher's, shows of that Student's wall run: from its first frame to its last.
local function watchWallRun(userId: number): Seen.WallRun
	local camera = Workspace.CurrentCamera :: Camera
	local out = {
		drawn = 0,
		frames = 0,
		seconds = 0,
		gap = 0,
		tilt = 0,
		away = 0,
		travelled = 0,
		followed = 0,
		inside = 0,
		heads = 0,
		cover = newCover(),
	}
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	local firstEye: Vector3? = nil
	local firstView = Vector3.zero
	local lastRun: number? = nil
	local lastLook, wasRunning = os.clock(), false
	local function look()
		local character = characterOf(userId)
		local eye = character and eyeOf(character)
		local running = character ~= nil and character:GetAttribute("WallRunning") == true
		local now = os.clock()
		if running or wasRunning then
			out.gap = math.max(out.gap, now - lastLook)
		end
		out.drawn += 1
		lastLook, wasRunning = now, running
		if not character or not eye or not running then
			return
		end
		if lastRun then
			out.seconds += now - lastRun
		end
		lastRun = now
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
		cover(out.cover, character, camera)
	end
	-- As it is about to be drawn.
	RunService:BindToRenderStep("SpectateWallWatch", Enum.RenderPriority.Last.Value, look)
	local untilTime = os.clock() + 12
	while os.clock() < untilTime and not (lastRun and os.clock() - lastRun > WATCH_OVER) do
		RunService.Heartbeat:Wait()
	end
	RunService:UnbindFromRenderStep("SpectateWallWatch")
	return out
end

-- Which arms this screen draws whole, and whether that body is in a wall run now.
local function armsOf(userId: number): Seen.Arms
	local character = characterOf(userId)
	local out = { Left = character ~= nil, Right = character ~= nil, running = false }
	if character then
		out.running = character:GetAttribute("WallRunning") == true
		for _, side in { "Left", "Right" } do
			for _, limb in { "UpperArm", "LowerArm", "Hand" } do
				local part = character:FindFirstChild(side .. limb) :: BasePart?
				if not part or part.LocalTransparencyModifier > 0 then
					(out :: any)[side] = false
				end
			end
		end
	end
	return out
end

-- The room cameras over some seconds while the Student walks: how much the view moves between cuts, how
-- many cuts there are and the least time between two, and the longest that Student was out of it.
local function roomWalk(userId: number, seconds: number): Seen.RoomWalk
	local camera = Workspace.CurrentCamera :: Camera
	local last = camera.CFrame
	local out = { frames = 0, moved = 0, turned = 0, cuts = 0, gap = math.huge, lost = 0 }
	local cutAt: number? = nil
	local seenAt = os.clock()
	RunService:BindToRenderStep("SpectateRoomWalk", Enum.RenderPriority.Last.Value, function()
		local frame, now = camera.CFrame, os.clock()
		local moved, turned = (frame.Position - last.Position).Magnitude, degrees(frame.LookVector:Dot(last.LookVector))
		if moved > 0.5 or turned > 2 then
			out.cuts += 1
			if cutAt then
				out.gap = math.min(out.gap, now - cutAt)
			end
			cutAt = now
		else
			out.moved, out.turned = math.max(out.moved, moved), math.max(out.turned, turned)
		end
		last = frame
		out.frames += 1
		local character = characterOf(userId)
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and select(2, camera:WorldToViewportPoint(root.Position)) then
			seenAt = now
		end
		out.lost = math.max(out.lost, now - seenAt)
	end)
	task.wait(seconds)
	RunService:UnbindFromRenderStep("SpectateRoomWalk")
	return out
end

-- Each frame while the view goes from one Student to another: through whose eyes it is, how long it took
-- once the first was out, whether it stayed in the first one's place once their throw showed, and for how
-- many frames it was with the second before the server's word had arrived.
local function handover(firstId: number, secondId: number, seconds: number): Seen.Handover
	local camera = Workspace.CurrentCamera :: Camera
	local first = Players:GetPlayerByUserId(firstId) :: Player
	local out = { first = 0, second = 0, other = 0, stayed = 0, early = 0, took = -1 }
	local lastEye: Vector3? = nil
	local goneAt: number? = nil
	RunService:BindToRenderStep("SpectateHandover", Enum.RenderPriority.Last.Value, function()
		local at = camera.CFrame.Position
		local body, nextBody = first.Character, characterOf(secondId)
		local eye = (body and eyeOf(body)) or lastEye
		local nextEye = nextBody and eyeOf(nextBody)
		lastEye = eye
		local throwing = ThrowEffects.isShowing(first) or first:GetAttribute("Thrown") == true
		if not goneAt and (throwing or not first.Parent) then
			goneAt = os.clock()
		end
		if nextEye and (at - nextEye).Magnitude < 2 then
			out.second += 1
			out.early += if player:GetAttribute("Watching") ~= secondId then 1 else 0
			if goneAt and out.took < 0 then
				out.took = os.clock() - goneAt
			end
		elseif eye and (at - eye).Magnitude < 2 then
			out.first += 1
			out.stayed += if throwing then 1 else 0
		else
			out.other += 1
		end
	end)
	task.wait(seconds)
	RunService:UnbindFromRenderStep("SpectateHandover")
	return out
end

-- From asking to watch a Student in a part of the school this client hasn't loaded: what arrives, and for
-- how long the engine paused the game meanwhile.
local function cold(value: any): Seen.Cold
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	params.MaxParts = 0
	local function count(): number
		return #Workspace:GetPartBoundsInRadius(value.at, value.radius, params)
	end
	local out = { before = count(), after = 0, loadedIn = -1, paused = 0, pausedNow = false, body = false }
	local remote = (ReplicatedStorage :: any).RemoteEvents.Spectate :: RemoteEvent
	remote:FireServer(value.roundId, value.userId)
	local startedAt = os.clock()
	while os.clock() - startedAt < value.seconds do
		local delta = RunService.Heartbeat:Wait()
		if player.GameplayPaused then
			out.paused += delta
		end
		if out.loadedIn < 0 and count() >= value.expected then
			out.loadedIn = os.clock() - startedAt
		end
	end
	local character = characterOf(value.userId)
	out.after, out.pausedNow = count(), player.GameplayPaused
	out.body = character ~= nil and character:FindFirstChild("HumanoidRootPart") ~= nil
	return out
end

-- Presses Next while a text box has the keys, with the game's own guard on.
local function typing(press: () -> number): Seen.Typing
	local screen = Instance.new("ScreenGui")
	local box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(200, 40)
	box.Parent = screen
	screen.Parent = gui
	InputController.setForced(false)
	box:CaptureFocus()
	task.wait(0.2)
	local out = {
		focused = UserInputService:GetFocusedTextBox() == box,
		elsewhere = InputController.keysElsewhere(),
		pressed = press(),
	}
	box:ReleaseFocus()
	screen:Destroy()
	InputController.setForced(true)
	-- For the server to hear that the keys are back.
	task.wait(0.6)
	return out
end

-- Takes a watched body out of the world on this screen only, as streaming does, for a second. Returns the
-- last moment the view was still where it had been, the first it wasn't, and how far from the school camera
-- it was at the end.
local function unload(userId: number): Seen.Unloaded
	local camera = Workspace.CurrentCamera :: Camera
	local character = characterOf(userId) :: Model
	local parent = character.Parent
	local from, startedAt = camera.CFrame.Position, os.clock()
	local out = { frames = 0, kept = 0, left = -1, school = math.huge }
	character.Parent = nil
	RunService:BindToRenderStep("SpectateUnload", Enum.RenderPriority.Last.Value, function()
		out.frames += 1
		local at = camera.CFrame.Position
		if (at - from).Magnitude < 0.5 then
			out.kept = os.clock() - startedAt
		else
			out.left = if out.left < 0 then os.clock() - startedAt else out.left
			local school = ThrowEffects.schoolCamera() :: CFrame?
			out.school = if school then (at - school.Position).Magnitude else math.huge
		end
	end)
	task.wait(1)
	RunService:UnbindFromRenderStep("SpectateUnload")
	character.Parent = parent
	return out
end

-- What another Student carries, as it is drawn on this screen.
local function itemOf(userId: number): Seen.Item
	local out =
		{ frames = 0, parts = 0, shown = 0, label = false, prompts = ProximityPromptService.Enabled, held = false }
	local made: Instance? = Workspace:FindFirstChild("Tasks")
	local tasks: { Instance } = if made then made:GetChildren() else {}
	RunService:BindToRenderStep("SpectateItem", Enum.RenderPriority.Last.Value, function()
		out.frames += 1
		out.parts, out.shown, out.label = 0, 0, false
		out.held = (Workspace.CurrentCamera :: Camera):FindFirstChild("HeldItem") ~= nil
		for _, folder in tasks do
			if folder:GetAttribute("Carrier") ~= userId then
				continue
			end
			for _, instance in folder:GetDescendants() do
				if instance:IsA("BasePart") and instance.Transparency < 1 then
					out.parts += 1
					out.shown += if instance.LocalTransparencyModifier < 1 then 1 else 0
				elseif instance:IsA("BillboardGui") then
					out.label = out.label or instance.Enabled
				end
			end
		end
	end)
	task.wait(1)
	RunService:UnbindFromRenderStep("SpectateItem")
	return out
end

-- The keys on each spectating action, and whether its button can be pressed.
local function keysOf(): { [string]: string }
	local out = {}
	for _, action in ReplicatedStorage:WaitForChild("SpectateContext"):GetChildren() do
		local keys = {}
		for _, binding in action:GetChildren() do
			if binding:IsA("InputBinding") and binding.Name ~= "Test" then
				table.insert(keys, binding.KeyCode.Name)
			end
		end
		table.sort(keys)
		local button = gui.Spectate:FindFirstChild(action.Name)
		local ready = button ~= nil and button.Visible and button.Active and button.Modal
		out[action.Name] = table.concat(keys, " ") .. (if ready then " button" else " no button")
	end
	return out
end

-- Sprints, jumps past this Z and keeps on until the wall run is over. The server says which way to walk.
-- Returns how far this screen, the runner's own, leaned, and how much of it their body covers.
local function runWall(jumpZ: number): Seen.OwnRun
	local camera = Workspace.CurrentCamera :: Camera
	local sprint = player:WaitForChild("StudentContext"):WaitForChild("Sprint"):WaitForChild("Test") :: InputBinding
	local jump = player:WaitForChild(SprintBot.CONTEXT):WaitForChild("BotJump"):WaitForChild("Test") :: InputBinding
	local out = { frames = 0, roll = 0, lean = 0, cover = newCover() }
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
			cover(out.cover, character, camera)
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

local answer: (question: string, value: any) -> any
function answer(question: string, value: any): any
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
		local context = ((if mine then ReplicatedStorage else player) :: Instance):WaitForChild(value[1])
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
		local ran: Seen.Run = { top = top, slid = slid }
		return ran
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
	elseif question == "arms" then
		return armsOf(value)
	elseif question == "roomWalk" then
		return roomWalk(value[1], value[2])
	elseif question == "handover" then
		return handover(value[1], value[2], value[3])
	elseif question == "cold" then
		return cold(value)
	elseif question == "item" then
		return itemOf(value)
	elseif question == "unload" then
		return unload(value)
	elseif question == "reducedMotion" then
		-- true, false, or nothing for the system's own setting.
		ReducedMotion.setOverride(value)
		task.wait(0.3)
	elseif question == "keys" then
		return keysOf()
	elseif question == "typing" then
		return typing(function(): number
			return answer("press", { "SpectateContext", "Next" })
		end)
	elseif question == "reads" then
		-- What any client can read of another player.
		local other = Players:GetPlayerByUserId(value) :: Player
		return `Watching {other:GetAttribute("Watching")}, ReplicationFocus {other.ReplicationFocus}`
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
		local looks: Seen.Looks = {
			view = math.deg(math.asin(math.clamp(camera.CFrame.LookVector.Y, -1, 1))),
			head = if head then math.deg(math.asin(math.clamp(head.CFrame.LookVector.Y, -1, 1))) else 0,
		}
		return looks
	elseif question == "view" then
		local camera = Workspace.CurrentCamera :: Camera
		local panel = gui:WaitForChild("Spectate")
		local top = gui:WaitForChild("HUD"):WaitForChild("Top")
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local view: Seen.View = {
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
			tasks = if top.Parent.TasksSlot.Tasks.Visible then top.Parent.TasksSlot.Tasks.Text else "",
			result = top.Result.Visible and top.Result.Text or "",
			spotted = SpottedView.amount,
			mouse = UserInputService.MouseBehavior.Name,
			acts = InputController.canAct(),
		}
		return view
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
