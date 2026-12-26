-- Test only, built by gym.project.json and never published. Shows what the local character is
-- doing, and measures its walk speed and the start of each sprint from where it actually goes. It
-- changes nothing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local WALK_SECONDS = 10
local WALK_TOLERANCE = 0.05
local STRAIGHT = 0.98 -- distance covered in a straight line, as a share of the path taken
local STILL_SPEED = 1 -- studs/s
local CORRECTION = 1 -- studs moved beyond what the speed explains
local FPS_SECONDS = 0.5
local DISTANCE_SECONDS = 1.5

type Sample = { time: number, position: Vector3, path: number }

local player = Players.LocalPlayer

local samples: { Sample } = {}
local lastPosition: Vector3? = nil
local lastSpeed = 0
local correction: { distance: number, time: number }? = nil
local walk = "--"
local unprinted = false
local frames, frameStart, fps = 0, os.clock(), 0
-- The sprint being measured, and the last results.
local sprint: { start: number, origin: Vector3, lastTime: number, lastDistance: number }? = nil
local sprinting = false
local buildTime, buildDistance = "--", "--"

local gui = Instance.new("ScreenGui")
gui.Name = "GymReadout"
gui.ResetOnSpawn = false

local label = Instance.new("TextLabel")
label.Name = "Readout"
label.AnchorPoint = Vector2.new(0, 0.5)
label.Position = UDim2.new(0, 12, 0.5, 0)
label.Size = UDim2.fromOffset(330, 186)
label.BackgroundTransparency = 0.3
label.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.Code
label.TextSize = 16
label.TextXAlignment = Enum.TextXAlignment.Left
label.Text = ""
label.Parent = gui

gui.Parent = player:WaitForChild("PlayerGui")

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

local function rootOf(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- A stop or a correction ends the walk being measured. The last result stays on screen.
local function endRun()
	if unprinted then
		print(`[TestGym] 10 s walk: {walk}`)
		unprinted = false
	end
	table.clear(samples)
end

local function measureWalk(now: number, position: Vector3)
	local previous = samples[#samples]
	local path = if previous then previous.path + (position - previous.position).Magnitude else 0
	table.insert(samples, { time = now, position = position, path = path })

	-- Keep one sample at or before the start of the window, so that it spans the whole time.
	while samples[2] and samples[2].time <= now - WALK_SECONDS do
		table.remove(samples, 1)
	end

	local first = samples[1]
	local elapsed = now - first.time
	if elapsed < WALK_SECONDS then
		return
	end
	local distance = (position - first.position).Magnitude
	if distance < (path - first.path) * STRAIGHT then
		return
	end

	local speed = distance / elapsed
	local target = GameConfig.Student.WalkSpeed
	local off = (speed - target) / target
	local verdict = if math.abs(off) <= WALK_TOLERANCE then "PASS" else "FAIL"
	walk = string.format("%.2f (%+.1f%%) %s", speed, off * 100, verdict)
	unprinted = true
end

-- From the step the sprint key is first held: how long to top speed, and how far in 1.5 s.
local function measureSprint(character: Model, position: Vector3, speed: number)
	local held = Actions.has((character:GetAttribute("ActionsHeld") or 0) :: any, "Sprint")
	if held and not sprinting then
		sprint = { start = time(), origin = position, lastTime = 0, lastDistance = 0 }
		buildTime, buildDistance = "--", "--"
	elseif not held then
		sprint = nil
	end
	sprinting = held
	if not sprint then
		return
	end
	local elapsed = time() - sprint.start
	local distance = (position - sprint.origin).Magnitude
	if buildTime == "--" and speed >= GameConfig.Student.SprintSpeed - 0.1 then
		buildTime = string.format("%.2f s", elapsed)
		print(`[TestGym] sprint to top speed: {buildTime}`)
	end
	if buildDistance == "--" and elapsed >= DISTANCE_SECONDS then
		-- Between the last two frames, so that the frame rate doesn't add to the distance.
		local share = (DISTANCE_SECONDS - sprint.lastTime) / math.max(elapsed - sprint.lastTime, 1e-3)
		buildDistance = string.format("%.1f", sprint.lastDistance + (distance - sprint.lastDistance) * share)
		print(`[TestGym] sprint distance in 1.5 s: {buildDistance}`)
	end
	sprint.lastTime, sprint.lastDistance = elapsed, distance
end

local function sample(delta: number)
	local root = rootOf(player.Character)
	if not root then
		return
	end
	local now = os.clock()
	local position = root.Position
	local speed = root.AssemblyLinearVelocity.Magnitude

	local previous = lastPosition
	local corrected = false
	if previous then
		-- Physics can't carry the body further than its speed explains, so a jump was put there.
		local extra = (position - previous).Magnitude - math.max(lastSpeed, speed) * delta
		if extra > CORRECTION then
			correction = { distance = extra, time = now }
			corrected = true
		end
	end
	lastPosition, lastSpeed = position, speed
	measureSprint(player.Character :: Model, flat(position), flat(root.AssemblyLinearVelocity).Magnitude)

	if corrected or flat(root.AssemblyLinearVelocity).Magnitude < STILL_SPEED then
		endRun()
	else
		measureWalk(now, flat(position))
	end
end

local function stateText(character: Model): string
	local state = character:GetAttribute("MoveState")
	if type(state) == "string" then
		return state
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return if humanoid then `{humanoid:GetState().Name} (Humanoid)` else "no Humanoid"
end

local function eyeHeightText(character: Model): string
	local camera = Workspace.CurrentCamera
	if not camera then
		return "no camera"
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local origin = camera.CFrame.Position
	local hit = Workspace:Raycast(origin, Vector3.new(0, -100, 0), params)
	return if hit then string.format("%.1f", hit.Distance) else "no floor"
end

local function redraw()
	local now = os.clock()
	frames += 1
	if now - frameStart >= FPS_SECONDS then
		fps = frames / (now - frameStart)
		frames, frameStart = 0, now
	end

	local character = player.Character
	local root = rootOf(character)
	if not character or not root then
		label.Text = "No character"
		return
	end

	local stamina = character:GetAttribute("Stamina")
	local corrected = "none seen"
	if correction then
		corrected = string.format("%.1f, %.0f s ago", correction.distance, now - correction.time)
	end

	label.Text = table.concat({
		string.format("Speed: %.1f", flat(root.AssemblyLinearVelocity).Magnitude),
		`State: {stateText(character)}`,
		`Stamina: {if type(stamina) == "number" then string.format("%.0f", stamina) else "not built yet"}`,
		`Eye height: {eyeHeightText(character)}`,
		`Last correction: {corrected}`,
		`10 s walk: {walk}`,
		`Sprint to top: {buildTime}`,
		`Sprint 1.5 s: {buildDistance} studs`,
		string.format("FPS: %.0f", fps),
	}, "\n")
end

-- A new character starts somewhere else, which is not a correction.
player.CharacterAdded:Connect(function()
	endRun()
	lastPosition, lastSpeed = nil, 0
	sprint, sprinting = nil, false
end)

RunService.PostSimulation:Connect(sample)
RunService.PreRender:Connect(redraw)
