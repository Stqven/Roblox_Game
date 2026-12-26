-- Test only, built by sprint.project.json and never published. Drives the local character along the
-- route the server asks for, and measures what this screen shows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared").GameConfig)
local SprintBot = require(ReplicatedStorage:WaitForChild("SprintTestShared").SprintBot)

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local SprintFeel = require(client:WaitForChild("SprintFeel") :: ModuleScript) :: any
local Controllers = client:WaitForChild("Controllers")
local ViewController = require(Controllers:WaitForChild("ViewController") :: ModuleScript) :: any
local InputController = require(Controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("SprintTestAsk") :: RemoteFunction

local SLOW_FRAME = 1 / 30

-- While a number, the view faces this yaw, in degrees.
local facing: number? = nil
local onFrame: ((delta: number) -> ())? = nil
local recording: { first: { any }, replays: { [string]: any }, seen: { [number]: boolean } }? = nil
local rollbacks = 0
local holdSlow = false

SprintBot.start()
-- This window may not be the one in front, which would turn the sprint off.
InputController.setForced(true)

local function rootOf(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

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

-- How far something moved in a frame beyond what a body's speed explains. Both the frame's length
-- and the simulation's time are tried, because the body moves in whole steps.
local function unexplained(moved: Vector3, velocity: Vector3, delta: number, simDelta: number): number
	return math.min((moved - velocity * delta).Magnitude, (moved - velocity * simDelta).Magnitude)
end

local function watcherFor(position: () -> Vector3?, body: () -> BasePart?)
	local last: { position: Vector3, velocity: Vector3, time: number }? = nil
	return function(delta: number): (number, number)
		local now, root = position(), body()
		if not now or not root then
			last = nil
			return 0, 0
		end
		local velocity = root.AssemblyLinearVelocity
		local previous = last
		last = { position = now, velocity = velocity, time = time() }
		if not previous then
			return 0, 0
		end
		local moved = now - previous.position
		local average = (velocity + previous.velocity) / 2
		return unexplained(moved, average, delta, time() - previous.time), moved.Magnitude
	end
end

-- route: duration, hold30, reduced, and segments of { at, yaw, rate, offset, sprint, jump }. offset is
-- the way to move in degrees from straight ahead, or nil to stand. rate turns towards yaw at that
-- many degrees a second instead of at once.
local function drive(route: any): any
	local result = {
		jerk = 0,
		jerks = {},
		fps = 0,
		rollbacks = 0,
		fovMin = math.huge,
		fovMax = 0,
		bobMin = math.huge,
		bobMax = -math.huge,
		step = "no Running sound found",
		stepMax = 0,
		stepBase = 0,
		first = {} :: { any },
		replays = {} :: { any },
	}
	SprintFeel.setReducedMotion(route.reduced == true)
	holdSlow = route.hold30 == true
	local yaw = facing or route.segments[1].yaw
	local log = { first = {}, replays = {}, seen = {} }
	recording = log
	local rollbacksBefore = rollbacks
	local view = watcherFor(function()
		local camera = Workspace.CurrentCamera
		return if camera then camera.CFrame.Position else nil
	end, function()
		return rootOf(player.Character)
	end)
	local elapsed, frames, done = 0, 0, false

	onFrame = function(delta: number)
		elapsed += delta
		frames += 1
		local segment = route.segments[1]
		for _, each in route.segments do
			if each.at <= elapsed then
				segment = each
			end
		end
		if segment.rate then
			local change = segment.yaw - yaw
			yaw += math.sign(change) * math.min(math.abs(change), segment.rate * delta)
		else
			yaw = segment.yaw
		end
		facing = yaw
		local move = Vector2.zero
		if segment.offset then
			local angle = math.rad(yaw + segment.offset)
			move = Vector2.new(-math.sin(angle), -math.cos(angle))
		end
		inputs(move, segment.sprint == true, segment.jump == true)

		local jerk = view(delta)
		-- The first frames follow the placing of the character.
		if frames > 2 then
			result.jerk = math.max(result.jerk, jerk)
			if jerk > 0.2 then
				table.insert(result.jerks, { size = jerk, k = math.floor(time() * 60 + 0.5) })
			end
		end
		local camera = Workspace.CurrentCamera
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = rootOf(character)
		if camera and humanoid and root then
			result.fovMin = math.min(result.fovMin, camera.FieldOfView)
			result.fovMax = math.max(result.fovMax, camera.FieldOfView)
			local floor = ViewController.floorHeight(humanoid, root)
			local bob = camera.CFrame.Position.Y - floor - GameConfig.View.StandEyeHeight
			if humanoid:GetState() == Enum.HumanoidStateType.Running then
				result.bobMin = math.min(result.bobMin, bob)
				result.bobMax = math.max(result.bobMax, bob)
			end
			local steps = root:FindFirstChild("Running") :: any
			if steps and (steps:IsA("Sound") or steps:IsA("AudioPlayer")) then
				if result.step == "no Running sound found" then
					result.step, result.stepBase = steps.ClassName, steps.Volume
				end
				result.stepMax = math.max(result.stepMax, steps.Volume)
			end
		end
		done = elapsed >= route.duration
	end

	while not done do
		task.wait()
	end
	onFrame, recording, holdSlow = nil, nil, false
	inputs(Vector2.zero, false, false)
	result.fps = frames / elapsed
	result.rollbacks = rollbacks - rollbacksBefore
	result.first = log.first
	for _, record in log.replays do
		table.insert(result.replays, record)
	end
	return result
end

-- What this screen shows of another player's character.
local function watch(userId: number, seconds: number): any
	local result = { jump = 0, block = 0, raw = 0, jumps = {}, fps = 0, moving = 0, frozen = 0, slowest = 0 }
	local runner = Players:GetPlayerByUserId(userId)
	local function root(): BasePart?
		return rootOf(runner and runner.Character)
	end
	local block = Workspace:WaitForChild("SprintTestBlock") :: BasePart
	-- Shown as the server sends it, like another player's character.
	RunService:SetPredictionMode(block, Enum.PredictionMode.Off)
	-- A jump is what is left of a frame's movement after all that the top speed could explain. The
	-- velocity this screen has for the runner can be out of date, so it isn't used. A step backwards
	-- counts in full, unless a slow frame could hide a turn.
	local last: Vector3? = nil
	local lastMove = Vector3.zero
	local lastBlock = block.Position
	local lastDelta = 0
	local elapsed, frames = 0, 0
	local travelled = 0
	local steps: { { moved: number, before: number, delta: number } } = {}
	while elapsed < seconds do
		local delta = RunService.RenderStepped:Wait()
		elapsed += delta
		frames += 1
		local part = root()
		local now = part and part.Position
		local move = if now and last then now - last else Vector3.zero
		local raw = move.Magnitude
		last = now
		-- After a slow frame, the movement for that time shows one frame later.
		local longest = math.max(delta, lastDelta)
		local reach = GameConfig.Student.SprintSpeed * longest
		local backwards = longest < 0.04 and move:Dot(lastMove) < 0
		local jump = if backwards then raw else math.max(0, raw - reach)
		local blockJump = (block.Position - lastBlock).Magnitude - reach
		lastMove, lastBlock = move, block.Position
		lastDelta = delta
		if frames > 2 then
			table.insert(steps, { moved = raw, before = travelled, delta = delta })
			result.slowest = math.max(result.slowest, delta)
			travelled += raw
			result.jump = math.max(result.jump, jump)
			result.block = math.max(result.block, blockJump)
			result.raw = math.max(result.raw, raw)
			if jump > 1 then
				-- What came just before the jump: how far each frame moved, and how long it took.
				local before = {}
				for index = math.max(1, #steps - 8), #steps do
					table.insert(before, string.format("%.2f/%.0f", steps[index].moved, steps[index].delta * 1000))
				end
				local trail = table.concat(before, " ")
				table.insert(result.jumps, { size = jump, k = math.floor(time() * 60 + 0.5), trail = trail })
			end
		end
	end
	-- Frames in which the runner stood still, leaving out the start and the end of the run.
	for _, step in steps do
		if step.before > 6 and step.before < travelled - 3 then
			result.moving += 1
			result.frozen += if step.moved < 0.02 then 1 else 0
		end
	end
	result.fps = frames / elapsed
	return result
end

ask.OnClientInvoke = function(question: string, value: any, extra: any): any
	if question == "face" then
		facing = value
	elseif question == "drive" then
		return drive(value)
	elseif question == "watch" then
		return watch(value, extra)
	elseif question == "wrong" then
		player:SetAttribute("SprintTestWrong", value)
	elseif question == "fps" then
		local frames, began = 0, os.clock()
		while os.clock() - began < 1 do
			RunService.RenderStepped:Wait()
			frames += 1
		end
		return frames
	elseif question == "ping" then
		return player:GetNetworkPing()
	end
	return true
end

-- Holds the frame rate at 30 by waiting out the rest of each frame.
local frameStart = os.clock()
RunService:BindToRenderStep("SprintTestSlow", Enum.RenderPriority.First.Value, function()
	local now = os.clock()
	while holdSlow and now - frameStart < SLOW_FRAME do
		now = os.clock()
	end
	frameStart = now
end)

-- After the view has been placed.
RunService:BindToRenderStep("SprintTest", Enum.RenderPriority.Camera.Value + 3, function(delta: number)
	if onFrame then
		onFrame(delta)
	end
	local camera = Workspace.CurrentCamera
	if camera and facing then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, math.rad(facing), 0)
	end
end)

-- After the movement step: what was predicted first, and what a replay made of it.
RunService:BindToAnimation(function()
	local log = recording
	if not log then
		return
	end
	local record = SprintBot.record(player)
	if not record then
		return
	end
	if RunService:IsResimulating() then
		log.replays[tostring(record.k)] = record
	else
		table.insert(log.first, record)
	end
end, Enum.StepFrequency.Hz60, 3001)

pcall(function()
	RunService.Rollback:Connect(function()
		rollbacks += 1
	end)
end)

while not (player.Character and player:FindFirstChild("StudentContext")) do
	task.wait(0.2)
end
(ReplicatedStorage:WaitForChild("SprintTestReady") :: RemoteEvent):FireServer()
