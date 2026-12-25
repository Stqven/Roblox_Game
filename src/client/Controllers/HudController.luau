-- Draws the round HUD: role, time left, result and the centre dot. It has no game rules: it only
-- shows the attributes the server sets, so a player who joins mid-round sees the right thing at once.
--
-- Grab ring: on an accepted grab the server sets GrabReadyAt on the Chaser's Player to
-- Workspace:GetServerTimeNow() + GameConfig.Grab.Cooldown. The ring is display only, so the server
-- must enforce the cooldown itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HudText = require(script.Parent.Parent.HudText)

local HudController = {}

local ROW_HEIGHT = 0.06 -- of the safe area's height
local TEXT_OF_ROW = 0.6
local MIN_TEXT, MAX_TEXT = 14, 32
local ROW_WIDTH = 0.44 -- of the safe area's width
-- How many times its text size a label's longest text is wide.
local ROW_TEXT_LENGTH = 20

local function fill(template: string, name: string, value: string | number): string
	return (string.gsub(template, `\{{name}\}`, tostring(value)))
end

-- A one-line label whose text size follows its height, made smaller if the label is too narrow for
-- textLength times that size. Longer text is cut short, never overlapped.
function HudController.newLabel(name: string, textLength: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 0.3
	label.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = ""

	local function resize()
		local box = label.AbsoluteSize
		local size = math.floor(math.min(box.Y * TEXT_OF_ROW, box.X / textLength))
		label.TextSize = math.clamp(size, MIN_TEXT, MAX_TEXT)
	end
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	resize()
	return label
end

local function newGui(name: string, insets: Enum.ScreenInsets): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ScreenInsets = insets
	return gui
end

local function newFrame(name: string, parent: Instance, anchor: Vector2, position: UDim2, size: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = anchor
	frame.Position = position
	frame.Size = size
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	return frame
end

local function round_(frame: Frame)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
end

-- A row of the top panel. An empty row is hidden and the rows below move up.
local function newRow(name: string, order: number, parent: Instance): (string) -> ()
	local label = HudController.newLabel(name, ROW_TEXT_LENGTH)
	label.LayoutOrder = order
	label.Size = UDim2.fromScale(1, 0.25)
	label.Visible = false
	label.Parent = parent
	return function(text: string)
		if label.Text ~= text then
			label.Text = text
			label.Visible = text ~= ""
		end
	end
end

local function clock(endTime: number): string
	local seconds = math.ceil(math.max(0, endTime - Workspace:GetServerTimeNow()))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function statusText(round: Instance, state: string): string
	local time = clock((round:GetAttribute("EndTime") or 0) :: number)
	if state == "Intermission" then
		return fill(HudText.Intermission, "time", time)
	elseif state == "Preparing" then
		return fill(HudText.Preparing, "time", time)
	elseif state == "Playing" then
		return fill(HudText.Playing, "time", time)
	elseif state == "Results" then
		return HudText.Results
	end
	local needed = (round:GetAttribute("PlayersNeeded") or 0) :: number
	if needed <= 0 then
		return HudText.Waiting
	end
	return fill(if needed == 1 then HudText.WaitingForOne else HudText.WaitingForMany, "count", needed)
end

local function roleText(role: unknown, status: unknown, state: string): string
	if role == "Chaser" then
		return HudText.Chaser
	elseif role == "Student" then
		return if status == "Spectating" then HudText.StudentCaught else HudText.Student
	elseif state == "Playing" or state == "Results" then
		return HudText.NoRoleThisRound
	end
	return HudText.NoRoleYet
end

local function resultText(round: Instance): string
	local reason = (round:GetAttribute("Reason") or "") :: string
	local template = HudText.Reason[reason] or HudText.OtherReason
	return fill(template, "count", (round:GetAttribute("Survivors") or 0) :: number)
end

local function run()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	-- Inside the safe area, so it stays clear of the Roblox top bar and screen cutouts.
	local gui = newGui("HUD", Enum.ScreenInsets.CoreUISafeInsets)
	local top = newFrame(
		"Top",
		gui,
		Vector2.new(0.5, 0),
		UDim2.fromScale(0.5, 0.01),
		UDim2.fromScale(ROW_WIDTH, ROW_HEIGHT * 4)
	)
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = top
	local setStatus = newRow("Status", 1, top)
	local setRole = newRow("Role", 2, top)
	local setStudentsLeft = newRow("StudentsLeft", 3, top)
	local setResult = newRow("Result", 4, top)

	-- Empty places for later tickets, clear of chat, the player list and the touch controls.
	-- Tasks: left middle.
	newFrame("TasksSlot", gui, Vector2.new(0, 0.5), UDim2.fromScale(0.01, 0.5), UDim2.fromScale(0.2, 0.24))
	-- Stamina: bottom centre, above the coins.
	newFrame("StaminaSlot", gui, Vector2.new(0.5, 1), UDim2.fromScale(0.5, 0.91), UDim2.fromScale(0.25, 0.04))
	-- Minimap: right middle.
	newFrame("MinimapSlot", gui, Vector2.new(1, 0.5), UDim2.fromScale(0.99, 0.5), UDim2.fromScale(0.18, 0.24))

	-- No insets, so its centre is the true centre of the screen.
	local centreGui = newGui("HUDCentre", Enum.ScreenInsets.None)
	local middle = UDim2.fromScale(0.5, 0.5)

	-- A steady point against motion sickness. It is never animated.
	local dot = newFrame("Dot", centreGui, Vector2.new(0.5, 0.5), middle, UDim2.fromScale(0.008, 0.008))
	dot.SizeConstraint = Enum.SizeConstraint.RelativeYY
	dot.BackgroundTransparency = 0
	dot.BackgroundColor3 = Color3.fromRGB(235, 235, 235)
	dot.BorderSizePixel = 0
	round_(dot)
	local dotLimit = Instance.new("UISizeConstraint")
	dotLimit.MinSize = Vector2.new(4, 4)
	dotLimit.MaxSize = Vector2.new(8, 8)
	dotLimit.Parent = dot
	local dotOutline = Instance.new("UIStroke")
	dotOutline.Color = Color3.new(0, 0, 0)
	dotOutline.Parent = dot

	local ring = newFrame("Ring", centreGui, Vector2.new(0.5, 0.5), middle, UDim2.fromScale(0.04, 0.04))
	ring.SizeConstraint = Enum.SizeConstraint.RelativeYY
	ring.Visible = false
	round_(ring)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = 3
	stroke.Parent = ring
	-- Scale is the part of the circle that is swept, clockwise from the top. Clamp leaves the rest
	-- with the last, invisible, value.
	local sweep = Instance.new("UIGradient")
	sweep.Type = Enum.GradientType.Conical
	sweep.TileMode = Enum.GradientTileMode.Clamp
	sweep.Rotation = -90
	sweep.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.99, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweep.Parent = stroke

	gui.Parent = playerGui
	centreGui.Parent = playerGui

	local round = ReplicatedStorage:WaitForChild("RoundState")
	RunService.PreRender:Connect(function()
		local state = (round:GetAttribute("State") or "") :: string
		local role = player:GetAttribute("Role")
		local chasing = role == "Chaser"

		setStatus(statusText(round, state))
		setRole(roleText(role, player:GetAttribute("Status"), state))
		local left = (round:GetAttribute("StudentsLeft") or 0) :: number
		setStudentsLeft(if chasing and state == "Playing" then fill(HudText.StudentsLeft, "count", left) else "")
		setResult(if state == "Results" then resultText(round) else "")

		local readyAt = player:GetAttribute("GrabReadyAt")
		local remaining = if type(readyAt) == "number" then readyAt - Workspace:GetServerTimeNow() else 0
		ring.Visible = chasing and remaining > 0
		if ring.Visible then
			sweep.Scale = math.clamp(1 - remaining / GameConfig.Grab.Cooldown, 0, 1)
		end
	end)
end

function HudController.start()
	task.spawn(run)
end

return HudController
