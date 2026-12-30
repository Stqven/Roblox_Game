-- Draws the round HUD: role, time left, result, the centre dot and SlideRing round it. It has no
-- game rules: it only shows the attributes the server sets, so a player who joins mid-round sees the
-- right thing at once.
--
-- Grab bar: on an accepted grab the server sets GrabReadyAt on the Chaser's Player to
-- Workspace:GetServerTimeNow() + GameConfig.Grab.Cooldown. The bar is display only, so the server
-- must enforce the cooldown itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local RoundResult = require(ReplicatedStorage.Shared.RoundResult)
local HudText = require(script.Parent.Parent.HudText)
local SlideRing = require(script.Parent.Parent.SlideRing)
local StaminaBar = require(script.Parent.Parent.StaminaBar)

local HudController = {}

local TEXT_OF_SCREEN = 0.036 -- of the safe area's height
local MIN_TEXT, MAX_TEXT = 14, 32
-- The default font draws a line, tails included, this many times its text size high.
local LINE_HEIGHT = 1.5
-- How many times its text size the longest row text is wide.
local ROW_TEXT_LENGTH = 20
-- The same for the result and counts rows, which hold longer lines.
local RESULT_TEXT_LENGTH = 24
local ROWS = 4
local CHAT_GAP = 8 -- px

local function fill(template: string, name: string, value: string | number): string
	return (string.gsub(template, `\{{name}\}`, tostring(value)))
end

-- The text size for a screen this high, made smaller if textLength times it is wider than width.
function HudController.textSize(screenHeight: number, width: number, textLength: number): number
	local size = math.floor(math.min(screenHeight * TEXT_OF_SCREEN, width / textLength))
	return math.clamp(size, MIN_TEXT, MAX_TEXT)
end

-- How high a label must be to show a line of this text size.
function HudController.lineHeight(textSize: number): number
	return math.ceil(textSize * LINE_HEIGHT)
end

-- A one-line label. Long text is cut short, never overlapped.
function HudController.newLabel(name: string): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 0.3
	label.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	label.BorderSizePixel = 0
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = ""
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

local function makeCircle(frame: Frame)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
end

-- A row of the top panel. An empty row is hidden and the rows below move up.
local function newRow(name: string, order: number, parent: Instance): (TextLabel, (string) -> ())
	local label = HudController.newLabel(name)
	label.LayoutOrder = order
	label.Visible = false
	label.Parent = parent
	return label,
		function(text: string)
			if label.Text ~= text then
				label.Text = text
				label.Visible = text ~= ""
			end
		end
end

-- The right edge of the chat on the left of the screen, or 0 if there is none. Both chat systems are
-- read, whichever is running. TextChatService's chat draws above every game ScreenGui, so the only
-- way to stay readable is to keep clear of it.
local function chatRight(playerGui: Instance, screenWidth: number): number
	local right = 0
	local function add(position: Vector2, size: Vector2)
		if size.X > 0 and position.X < screenWidth / 2 then
			right = math.max(right, position.X + size.X)
		end
	end

	local window = TextChatService:FindFirstChildOfClass("ChatWindowConfiguration")
	if window and window.Enabled then
		add(window.AbsolutePosition, window.AbsoluteSize)
	end
	local inputBar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	if inputBar and inputBar.Enabled then
		add(inputBar.AbsolutePosition, inputBar.AbsoluteSize)
	end
	local legacy = playerGui:FindFirstChild("Chat")
	local frame = legacy and legacy:FindFirstChild("Frame")
	if frame and frame:IsA("GuiObject") and frame.Visible then
		add(frame.AbsolutePosition, frame.AbsoluteSize)
	end
	return right
end

-- Centres the panel, moved right only as far as it takes to clear the chat.
local function placeTop(gui: ScreenGui, top: Frame, rows: { TextLabel }, chat: number)
	local area = gui.AbsoluteSize
	local start = if chat > 0 then chat - gui.AbsolutePosition.X + CHAT_GAP else 0
	local room = math.max(area.X - start, 0)
	local textSize = HudController.textSize(area.Y, room, ROW_TEXT_LENGTH)
	local height = HudController.lineHeight(textSize)
	-- The panel is as wide as its widest row that shows. The others are centred in it.
	local panel = 0
	for _, row in rows do
		local long = row.Name == "Result" or row.Name == "Counts"
		local length = if long then RESULT_TEXT_LENGTH else ROW_TEXT_LENGTH
		local size = if long then HudController.textSize(area.Y, room, length) else textSize
		local width = math.floor(math.min(size * length, room))
		row.TextSize = size
		row.Size = UDim2.fromOffset(width, height)
		if row.Visible then
			panel = math.max(panel, width)
		end
	end
	local x = math.max((area.X - panel) / 2, start)

	top.Position = UDim2.fromOffset(math.ceil(x), math.floor(area.Y * 0.01))
	top.Size = UDim2.fromOffset(panel, height * ROWS)
end

local function clock(endTime: number): string
	local seconds = math.ceil(math.max(0, endTime - Workspace:GetServerTimeNow()))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

-- The line that says where the round is. The lobby sign shows the same words, except in Playing, for
-- which it passes its own.
function HudController.statusText(round: Instance, state: string, playing: string?): string
	local time = clock((round:GetAttribute("EndTime") or 0) :: number)
	if state == "Intermission" then
		return fill(HudText.Intermission, "time", time)
	elseif state == "Preparing" then
		return fill(HudText.Preparing, "time", time)
	elseif state == "Playing" then
		return fill(playing or HudText.Playing, "time", time)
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

-- Who won and why, and the counts under it. Both empty if there is no result.
local function resultTexts(raw: unknown): (string, string)
	local result = RoundResult.decode(raw)
	if not result then
		return "", ""
	end
	local counts = fill(HudText.Counts, "done", result.tasksDone)
	counts = fill(counts, "total", result.tasksTotal)
	return HudText.Reason[result.reason] or HudText.OtherReason, fill(counts, "caught", result.caught)
end

local function run()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	-- Inside the safe area, so it stays clear of the Roblox top bar and screen cutouts.
	local gui = newGui("HUD", Enum.ScreenInsets.CoreUISafeInsets)
	-- placeTop sets its position and size.
	local top = newFrame("Top", gui, Vector2.zero, UDim2.new(), UDim2.new())
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = top
	local status, setStatus = newRow("Status", 1, top)
	local roleRow, setRole = newRow("Role", 2, top)
	local studentsLeft, setStudentsLeft = newRow("StudentsLeft", 3, top)
	local result, setResult = newRow("Result", 4, top)
	-- StudentsLeft only shows in Playing and these two only in Results, so no more than ROWS show.
	local counts, setCounts = newRow("Counts", 5, top)
	local rows = { status, roleRow, studentsLeft, result, counts }

	-- Places for the stamina bar and later tickets, clear of chat, the player list and the touch controls.
	-- Tasks: left middle.
	newFrame("TasksSlot", gui, Vector2.new(0, 0.5), UDim2.fromScale(0.01, 0.5), UDim2.fromScale(0.2, 0.24))
	-- Stamina: bottom centre, above the coins.
	local staminaSlot =
		newFrame("StaminaSlot", gui, Vector2.new(0.5, 1), UDim2.fromScale(0.5, 0.91), UDim2.fromScale(0.25, 0.04))
	local drawStamina = StaminaBar.new(staminaSlot)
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
	makeCircle(dot)
	local dotLimit = Instance.new("UISizeConstraint")
	dotLimit.MinSize = Vector2.new(4, 4)
	dotLimit.MaxSize = Vector2.new(8, 8)
	dotLimit.Parent = dot
	local dotOutline = Instance.new("UIStroke")
	dotOutline.Color = Color3.new(0, 0, 0)
	dotOutline.Parent = dot
	local drawSlide = SlideRing.new(centreGui)

	-- Bottom left. Full when a grab starts, and drained when the next one can.
	local bar = newFrame("GrabBar", gui, Vector2.new(0, 1), UDim2.fromScale(0.01, 0.98), UDim2.fromScale(0.2, 0.025))
	bar.BackgroundTransparency = 0.3
	bar.BackgroundColor3 = Color3.fromRGB(20, 16, 14)
	bar.BorderSizePixel = 0
	bar.Visible = false
	-- So the drained part still shows where the Chaser's mask puts black behind it.
	local barOutline = Instance.new("UIStroke")
	barOutline.Color = Color3.fromRGB(130, 120, 110)
	barOutline.Parent = bar
	local barLimit = Instance.new("UISizeConstraint")
	barLimit.MinSize = Vector2.new(120, 10)
	barLimit.MaxSize = Vector2.new(320, 24)
	barLimit.Parent = bar
	local barFill = newFrame("Fill", bar, Vector2.zero, UDim2.new(), UDim2.fromScale(1, 1))
	barFill.BackgroundTransparency = 0
	barFill.BackgroundColor3 = Color3.fromRGB(150, 40, 35)
	barFill.BorderSizePixel = 0
	local barLabel = HudController.newLabel("Label")
	barLabel.BackgroundTransparency = 1
	barLabel.AnchorPoint = Vector2.new(0, 1)
	barLabel.Position = UDim2.fromOffset(0, -4)
	barLabel.Size = UDim2.new(1, 0, 0, 28)
	barLabel.TextSize = 18
	barLabel.TextXAlignment = Enum.TextXAlignment.Left
	barLabel.TextStrokeTransparency = 0.5
	barLabel.Text = HudText.Grab
	barLabel.Parent = bar

	-- Low in the middle, shown to the Chaser during a hold.
	local holdLabel = HudController.newLabel("Hold")
	holdLabel.BackgroundTransparency = 0.4
	holdLabel.BackgroundColor3 = Color3.fromRGB(20, 16, 14)
	holdLabel.AnchorPoint = Vector2.new(0.5, 1)
	holdLabel.Position = UDim2.fromScale(0.5, 0.84)
	holdLabel.Size = UDim2.fromScale(0.36, 0.05)
	holdLabel.TextSize = 18
	holdLabel.Visible = false
	holdLabel.Parent = gui

	gui.Parent = playerGui
	centreGui.Parent = playerGui

	local round = ReplicatedStorage:WaitForChild("RoundState")
	-- The result is read once each time the server's string changes.
	local raw: unknown = nil
	local resultLine, countsLine = "", ""
	RunService.PreRender:Connect(function()
		placeTop(gui, top, rows, chatRight(playerGui, gui.AbsoluteSize.X))

		local state = (round:GetAttribute("State") or "") :: string
		local role = player:GetAttribute("Role")
		local chasing = role == "Chaser"
		local playerStatus = player:GetAttribute("Status")
		drawStamina(player.Character, Actions.allowed((role or "None") :: any, (playerStatus or "Lobby") :: any))
		drawSlide(player.Character)

		setStatus(HudController.statusText(round, state))
		setRole(roleText(role, playerStatus, state))
		local left = (round:GetAttribute("StudentsLeft") or 0) :: number
		setStudentsLeft(if chasing and state == "Playing" then fill(HudText.StudentsLeft, "count", left) else "")
		local newRaw = round:GetAttribute("Result")
		if newRaw ~= raw then
			raw = newRaw
			resultLine, countsLine = resultTexts(raw)
		end
		setResult(if state == "Results" then resultLine else "")
		setCounts(if state == "Results" then countsLine else "")

		local readyAt = player:GetAttribute("GrabReadyAt")
		local remaining = if type(readyAt) == "number" then readyAt - Workspace:GetServerTimeNow() else 0
		bar.Visible = chasing and remaining > 0
		if bar.Visible then
			barFill.Size = UDim2.fromScale(math.clamp(remaining / GameConfig.Grab.Cooldown, 0, 1), 1)
		end

		local holdUntil = player:GetAttribute("HoldUntil")
		holdLabel.Visible = chasing and type(holdUntil) == "number"
		if holdLabel.Visible then
			local seconds = math.max(0, math.ceil((holdUntil :: number) - Workspace:GetServerTimeNow()))
			local keys = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
			holdLabel.Text = fill(if keys then HudText.HoldKeys else HudText.HoldOther, "time", seconds)
		end
	end)
end

function HudController.start()
	task.spawn(run)
end

return HudController
