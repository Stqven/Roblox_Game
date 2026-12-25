-- Test only, built by school-kit.project.json and never published to the live game. Moves between
-- the dim hallway and its greybox twin, and measures what the hallway's look costs. It changes
-- nothing on the server.
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")
local Workspace = game:GetService("Workspace")

local LampSound = require(script.Parent:WaitForChild("LampSound"))
local LightFlicker = require(script.Parent:WaitForChild("LightFlicker"))

local GREY_X = 400
local EYE_HEIGHT = 4.5
local START_Z = -2
local SETTLE_SECONDS = 10
local RECORD_SECONDS = 20
local ORDER = { "Grey", "Kit", "Kit", "Grey", "Grey", "Kit", "Kit", "Grey" }
-- A time below the frame interval, with room for noise, is believable in that unit.
local SLACK = 1.5

local METRICS = {
	{ key = "FrameTime", title = "Frame", isTime = true },
	{ key = "RenderCPUFrameTime", title = "Render CPU", isTime = true },
	{ key = "RenderGPUFrameTime", title = "Render GPU", isTime = true },
	{ key = "SceneDrawcallCount", title = "Draw calls", isTime = false },
}

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera
local map = Workspace:WaitForChild("Map")

local measuring = false

-- The place file holds the dim look. The greybox is seen under the engine's default lighting, as the
-- game has it now, so that the measurement compares the whole look with today's.
local LOOK = { "Ambient", "OutdoorAmbient", "Brightness", "ClockTime", "FogColor", "FogStart", "FogEnd" }
local DEFAULT: { [string]: any } = {
	Ambient = Color3.new(0, 0, 0),
	OutdoorAmbient = Color3.fromRGB(127, 127, 127),
	Brightness = 1,
	ClockTime = 14,
	FogColor = Color3.fromRGB(192, 192, 192),
	FogStart = 0,
	FogEnd = 100000,
}
local dim: { [string]: any } = {}
for _, property in LOOK do
	dim[property] = (Lighting :: any)[property]
end

local gui = Instance.new("ScreenGui")
gui.Name = "SchoolKitTest"
gui.ResetOnSpawn = false

local bar = Instance.new("Frame")
bar.BackgroundTransparency = 1
bar.AnchorPoint = Vector2.new(0.5, 1)
bar.Position = UDim2.new(0.5, 0, 1, -8)
bar.Size = UDim2.new(1, -16, 0, 40)
bar.Parent = gui

local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.Padding = UDim.new(0, 6)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = bar

local report = Instance.new("TextLabel")
report.Name = "Report"
report.Position = UDim2.fromOffset(12, 60)
report.Size = UDim2.fromOffset(460, 200)
report.BackgroundTransparency = 0.25
report.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
report.TextColor3 = Color3.new(1, 1, 1)
report.Font = Enum.Font.Code
report.TextSize = 13
report.TextXAlignment = Enum.TextXAlignment.Left
report.TextYAlignment = Enum.TextYAlignment.Top
report.Visible = false
report.Parent = gui

gui.Parent = player:WaitForChild("PlayerGui")

-- A soft darkening at the screen's edges, drawn with gradients so that nothing is uploaded.
local vignette = Instance.new("ScreenGui")
vignette.Name = "SchoolKitVignette"
vignette.ResetOnSpawn = false
vignette.IgnoreGuiInset = true
vignette.DisplayOrder = -1
for _, edge in
	{
		{ position = UDim2.fromScale(0, 0), size = UDim2.fromScale(0.18, 1), turn = 0 },
		{ position = UDim2.fromScale(0.82, 0), size = UDim2.fromScale(0.18, 1), turn = 180 },
		{ position = UDim2.fromScale(0, 0), size = UDim2.fromScale(1, 0.18), turn = 90 },
		{ position = UDim2.fromScale(0, 0.82), size = UDim2.fromScale(1, 0.18), turn = 270 },
	}
do
	local shade = Instance.new("Frame")
	shade.Position = edge.position
	shade.Size = edge.size
	shade.BorderSizePixel = 0
	shade.BackgroundColor3 = Color3.new(0, 0, 0)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = edge.turn
	gradient.Transparency = NumberSequence.new(0.45, 1)
	gradient.Parent = shade
	shade.Parent = vignette
end
vignette.Parent = player.PlayerGui

local function setLook(kit: boolean)
	for _, property in LOOK do
		(Lighting :: any)[property] = if kit then dim[property] else DEFAULT[property]
	end
	for _, effect in Lighting:GetChildren() do
		if effect:IsA("PostEffect") then
			effect.Enabled = kit
		end
	end
	vignette.Enabled = kit
end

local context = Instance.new("InputContext")
context.Name = "SchoolKitTest"
context.Parent = gui

local function show(words: string)
	report.Text = words
	report.Visible = words ~= ""
end

local function walkTo(x: number)
	setLook(x ~= GREY_X)
	camera.CameraType = Enum.CameraType.Custom
	local character = player.Character
	if character then
		-- Faces north, which is down the hall.
		character:PivotTo(CFrame.new(x, 3, START_Z))
	end
	camera.CFrame = CFrame.lookAlong(Vector3.new(x, EYE_HEIGHT, START_Z), -Vector3.zAxis)
end

-- A still view from an exact place, whatever the avatar's height.
local function look(from: Vector3, direction: Vector3)
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = CFrame.lookAlong(from, direction)
end

local function median(values: { number }): number
	table.sort(values)
	local count = #values
	if count == 0 then
		return 0
	end
	return (values[math.ceil(count / 2)] + values[math.floor(count / 2) + 1]) / 2
end

-- What to multiply a raw time by to get milliseconds, judged against the measured time between
-- frames. The units of the render times aren't documented, so nothing is assumed.
local function toMilliseconds(raw: number, interval: number): number?
	if raw * 1000 <= interval * 1000 * SLACK then
		return 1000
	elseif raw <= interval * 1000 * SLACK then
		return 1
	end
	return nil
end

local function record(samples: { [string]: { number } })
	local finish = os.clock() + RECORD_SECONDS
	while os.clock() < finish do
		local interval = RunService.RenderStepped:Wait()
		table.insert(samples.Interval, interval)
		for _, metric in METRICS do
			table.insert(samples[metric.key], (Stats :: any)[metric.key])
		end
	end
end

local function results(all: { [string]: { [string]: { number } } }): string
	local interval = median(all.Kit.Interval)
	local greyInterval = median(all.Grey.Interval)
	local lines = {
		string.format("Time between frames: Kit %.2f ms, Grey %.2f ms", interval * 1000, greyInterval * 1000),
		"Medians. Raw values first, as Roblox gives them.",
	}
	for _, metric in METRICS do
		local kitRaw = median(all.Kit[metric.key])
		local greyRaw = median(all.Grey[metric.key])
		local line = string.format(
			"%s raw: Kit %.6g, Grey %.6g, difference %.6g",
			metric.title,
			kitRaw,
			greyRaw,
			kitRaw - greyRaw
		)
		table.insert(lines, line)
		if metric.isTime then
			local scale = toMilliseconds(math.max(kitRaw, greyRaw), math.max(interval, greyInterval))
			if scale then
				table.insert(lines, string.format("  Kit minus Grey: %.2f ms", (kitRaw - greyRaw) * scale))
			else
				table.insert(lines, "  unit unclear: don't read this as milliseconds")
			end
		end
	end
	return table.concat(lines, "\n")
end

local function measure()
	local kitHall = map:FindFirstChild("Kit")
	local greyHall = map:FindFirstChild("Grey")
	if not (kitHall and greyHall) then
		show("The halls are missing from this place.")
		return
	end

	measuring = true
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local ran, message = pcall(function()
		if character and root and root:IsA("BasePart") then
			-- Behind the camera, and still.
			character:PivotTo(CFrame.new(0, 3, -0.8))
			root.Anchored = true
		end

		local all: { [string]: { [string]: { number } } } = {}
		for _, name in { "Kit", "Grey" } do
			all[name] = { Interval = {} }
			for _, metric in METRICS do
				all[name][metric.key] = {}
			end
		end

		for run, name in ORDER do
			local x = if name == "Kit" then 0 else GREY_X
			kitHall.Parent = if name == "Kit" then map else nil
			greyHall.Parent = if name == "Grey" then map else nil
			setLook(name == "Kit")
			if root and root:IsA("BasePart") and character then
				character:PivotTo(CFrame.new(x, 3, -0.8))
			end
			look(Vector3.new(x, EYE_HEIGHT, START_Z), -Vector3.zAxis)
			show(`Measuring {run} of {#ORDER} ({name}). Leave it still.`)
			-- The report is hidden while recording, so that it isn't part of what is measured.
			task.wait(SETTLE_SECONDS / 2)
			show("")
			task.wait(SETTLE_SECONDS / 2)
			record(all[name])
		end

		local words = results(all)
		print(`[SchoolKit]\n{words}`)
		show(words)
	end)

	kitHall.Parent = map
	greyHall.Parent = map
	setLook(true)
	if root and root:IsA("BasePart") then
		root.Anchored = false
	end
	measuring = false
	if not ran then
		show(`Measuring failed: {message}`)
		warn(`[SchoolKit] measuring failed: {message}`)
	end
end

local buttons = {
	{
		name = "Hallway",
		key = Enum.KeyCode.One,
		act = function()
			show("")
			walkTo(0)
		end,
	},
	{
		name = "Greybox",
		key = Enum.KeyCode.Two,
		act = function()
			show("")
			walkTo(GREY_X)
		end,
	},
	{
		name = "Reading spot",
		key = Enum.KeyCode.Three,
		-- 15 studs from the face of the worn lockers, looking west.
		act = function()
			show("")
			setLook(true)
			look(Vector3.new(5, EYE_HEIGHT, -30), -Vector3.xAxis)
		end,
	},
	{ name = "Measure", key = Enum.KeyCode.Four, act = measure },
}

-- The reduced-motion switch: the lamps stop dipping and keep their hum. It starts as the player's
-- own Roblox setting.
local calm = GuiService.ReducedMotionEnabled
local calmButton: TextButton
local function setCalm(value: boolean)
	calm = value
	LightFlicker.setCalm(value)
	calmButton.Text = `5 Calm lights: {if value then "on" else "off"}`
end
table.insert(buttons, {
	name = "Calm lights",
	key = Enum.KeyCode.Five,
	act = function()
		setCalm(not calm)
	end,
})

for order, entry in buttons do
	local button = Instance.new("TextButton")
	button.Name = entry.name
	button.LayoutOrder = order
	button.Size = UDim2.new(1 / #buttons, -6, 1, 0)
	button.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.SourceSansBold
	button.TextScaled = true
	button.Text = `{order} {entry.name}`
	button.Parent = bar

	local action = Instance.new("InputAction")
	action.Name = entry.name
	action.Parent = context

	local key = Instance.new("InputBinding")
	key.KeyCode = entry.key
	key.Parent = action

	local touch = Instance.new("InputBinding")
	touch.UIButton = button
	touch.Parent = action

	if entry.name == "Calm lights" then
		calmButton = button
	end

	action.Pressed:Connect(function()
		if not measuring then
			entry.act()
		end
	end)
end

setCalm(calm)
GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
	setCalm(GuiService.ReducedMotionEnabled)
end)

if not game:IsLoaded() then
	game.Loaded:Wait()
end
LightFlicker.start(LampSound.start(map, camera))
