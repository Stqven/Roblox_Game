-- Test only, built by hear.project.json and never published. Holds the camera facing where the server
-- asks, presses actions through the test bindings, checks the sums of the mark, and reports what this
-- screen was sent and shows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Actions = require(Shared.Movement.Actions)
local Remotes = require(Shared.Remotes)
local Simulation = require(Shared.Movement:WaitForChild("Simulation") :: ModuleScript) :: any

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local controllers = client:WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local NoiseMarker = require(client:WaitForChild("NoiseMarker") :: ModuleScript) :: any
local NoiseMarkerView = require(controllers:WaitForChild("NoiseMarkerView") :: ModuleScript) :: any
local ReducedMotion = require(client:WaitForChild("ReducedMotion") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("HearTestAsk") :: RemoteFunction

-- The camera is held at this yaw while set.
local held: number? = nil
local pressing: Vector3? = nil
Simulation.directionOverride = function(who: Player): Vector3?
	return if who == player then pressing else nil
end

local function fire(values: { [string]: boolean })
	local context = player:FindFirstChild("ChaserContext") :: Instance
	for name, value in values do
		assert(Actions.contexts.ChaserContext[name], name)
		local binding = (context:FindFirstChild(name) :: Instance):FindFirstChild("Test") :: any
		binding:Fire(value)
	end
end

-- Everything the server sent about noise, as it came.
local sent: { { any } } = {}
(Remotes.get("NoiseMade") :: RemoteEvent).OnClientEvent:Connect(function(...: any)
	table.insert(sent, { ... })
end)

-- When this screen first showed each thing since the last "watch", on the server's clock.
type Seen = {
	vision: number?,
	speed: number?,
	maskBegan: number?,
	maskDone: number?,
	mark: number?,
	markGone: number?,
	places: number,
	fastest: number,
	ripple: number,
}
local seen: Seen = { places = 0, fastest = 0, ripple = 0 }
local maskScale: number? = nil
local lastPlace: Vector3? = nil

local function opening(): number
	local gui = (player:WaitForChild("PlayerGui") :: PlayerGui):FindFirstChild("VisionMask")
	local gradient = gui and gui:FindFirstChildWhichIsA("UIGradient", true) :: any
	return if gradient then gradient.Scale else 0
end

RunService.Heartbeat:Connect(function()
	local now = Workspace:GetServerTimeNow()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if player:GetAttribute("VisionState") == "Noise" then
		seen.vision = seen.vision or now
	end
	if humanoid then
		seen.fastest = math.max(seen.fastest, humanoid.WalkSpeed)
		if humanoid.WalkSpeed == 16 then
			seen.speed = seen.speed or now
		end
	end
	local scale = opening()
	if maskScale and scale ~= maskScale then
		seen.maskBegan = seen.maskBegan or now
		seen.maskDone = now
	end
	maskScale = scale
	local place = NoiseMarkerView.place()
	if NoiseMarkerView.shown then
		seen.mark = seen.mark or now
	end
	if place and place ~= lastPlace then
		seen.places += 1
	elseif lastPlace and not place then
		seen.markGone = now
	end
	lastPlace = place
	seen.ripple = math.max(seen.ripple, NoiseMarkerView.ripple)
end)

-- The sums, without a server. Returns the problems found, and how many cases there were.
local function sums(): ({ string }, number)
	local problems, count = {}, 0
	local function expect(name: string, ok: boolean, spot: any)
		count += 1
		if not ok then
			local detail = if spot
				then `{spot.shape} at {spot.x}, {spot.y}, {spot.rotation} degrees, double {spot.double}`
				else "nothing"
			table.insert(problems, `{name}: {detail}`)
		end
	end
	for _, size in { Vector2.new(1920, 1080), Vector2.new(844, 390), Vector2.new(1024, 768), Vector2.new(390, 844) } do
		local function spot(degrees: number, distance: number, pitch: number?, side: number?): any
			local camera = CFrame.new(5, 4.5, -7)
				* CFrame.Angles(0, math.rad(37), 0)
				* CFrame.Angles(math.rad(pitch or 0), 0, 0)
			-- To the right of straight ahead, on the floor.
			local way = math.rad(37 - degrees)
			local place = Vector3.new(5, 0, -7) + Vector3.new(-math.sin(way), 0, -math.cos(way)) * distance
			return NoiseMarker.spot(camera, 70, size.X, size.Y, place, side or 0)
		end
		local ahead = spot(0, 40)
		expect(
			`{size} ahead is a ring in the middle, a little low`,
			ahead and ahead.shape == "Ring" and math.abs(ahead.x - size.X / 2) < 0.5 and ahead.y > size.Y / 2,
			ahead
		)
		local away = spot(0, 70)
		expect(`{size} farther is higher on the screen`, away and away.y < ahead.y, away)
		for degrees = -179, 179, 2 do
			local now = spot(degrees, 30)
			local right = degrees > 0
			local isArrow = now ~= nil and now.shape == "Arrow"
			expect(
				`{size} {degrees} degrees stays on the screen`,
				now ~= nil and now.x >= 0 and now.x <= size.X and now.y >= 0 and now.y <= size.Y,
				now
			)
			if math.abs(degrees) > 62 then
				expect(
					`{size} {degrees} degrees is an arrow to that side, double past 90`,
					isArrow
						and (now.x > size.X / 2) == right
						and now.rotation == (if right then 0 else 180)
						and now.double == (math.abs(degrees) > 90),
					now
				)
			end
		end
		local behind = spot(178, 30, 0, -1)
		expect(`{size} straight behind keeps the last side`, behind and behind.x < size.X / 2, behind)
		behind = spot(150, 30, 0, -1)
		expect(`{size} behind on the right changes to it`, behind and behind.x > size.X / 2, behind)
		local up, down = spot(0, 30, -75), spot(0, 12, 70)
		expect(`{size} looking at the floor, the arrow points up`, up and up.rotation == -90, up)
		expect(`{size} looking up, it points down`, down and down.rotation == 90, down)
		for _, distance in { 2, 3, 4.9, 6 } do
			local close = spot(180, distance)
			expect(`{size} {distance} studs behind is a double arrow`, close.shape == "Arrow" and close.double, close)
		end
		local under = spot(180, 0.5)
		expect(`{size} right under her is a ring on the screen`, under.shape == "Ring" and under.y < size.Y, under)
	end
	-- Turned to the brightness it may reach, the ripple never falls and rises more than 3 times a second.
	local peaks, before, rising = 0, 0, false
	for step = 0, 240 do
		local _, strength = NoiseMarker.ripple(step / 60, 1.5)
		if rising and strength < before then
			peaks += 1
		end
		rising, before = strength > before, strength
	end
	expect(`{peaks} swells in 4 s`, peaks <= 4, nil)
	return problems, count
end

local function guiOrder(name: string): number
	local gui = (player:WaitForChild("PlayerGui") :: PlayerGui):FindFirstChild(name) :: ScreenGui?
	return if gui then gui.DisplayOrder else math.huge
end

ask.OnClientInvoke = function(question: string, value: any): any
	local character = player.Character
	if question == "where" then
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "press" then
		pressing = value
	elseif question == "fire" then
		fire(value)
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "force" then
		-- Only one window can be in front, and the others count as blocked.
		InputController.setForced(value)
		task.wait(0.4)
	elseif question == "watch" then
		table.clear(sent)
		seen = { places = 0, fastest = 0, ripple = 0 }
	elseif question == "seen" then
		return seen
	elseif question == "sent" then
		return sent
	elseif question == "mark" then
		local gui = (player:WaitForChild("PlayerGui") :: PlayerGui):FindFirstChild("NoiseMarker") :: ScreenGui?
		return {
			place = NoiseMarkerView.place(),
			shown = NoiseMarkerView.shown,
			enabled = gui ~= nil and gui.Enabled,
			above = guiOrder("NoiseMarker") > guiOrder("VisionMask"),
			width = if gui then gui.AbsoluteSize.X else 0,
		}
	elseif question == "sums" then
		local problems, count = sums()
		return { problems = problems, count = count }
	elseif question == "reduce" then
		ReducedMotion.setOverride(value)
	end
	return true
end

RunService:BindToRenderStep("HearTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("HearTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
