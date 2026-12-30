-- Test only. Reports what this client's HUD really shows.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local report = ReplicatedStorage:WaitForChild("HudTestReport") :: RemoteEvent
local ask = ReplicatedStorage:WaitForChild("HudTestAsk") :: RemoteFunction

local hud = playerGui:WaitForChild("HUD") :: ScreenGui
local centre = playerGui:WaitForChild("HUDCentre") :: ScreenGui
local coinsGui = playerGui:WaitForChild("Coins") :: ScreenGui
local top = hud:WaitForChild("Top") :: Frame
local status = top:WaitForChild("Status") :: TextLabel

-- The instances seen first, so a rebuilt or second HUD shows up later.
local originals = { hud, centre, coinsGui }

local function shown(name: string): string
	local label = top:FindFirstChild(name) :: TextLabel
	return if label.Visible then label.Text else ""
end

local function copies(): string
	local result = {}
	for _, original in originals do
		local found = 0
		for _, child in playerGui:GetChildren() do
			if child.Name == original.Name then
				found += 1
			end
		end
		local same = original.Parent == playerGui
		table.insert(result, `{original.Name} {found}{if same then "" else " replaced"}`)
	end
	return table.concat(result, ", ")
end

local function overlaps(a: GuiObject, b: GuiObject): boolean
	local aMin, bMin = a.AbsolutePosition, b.AbsolutePosition
	local aMax, bMax = aMin + a.AbsoluteSize, bMin + b.AbsoluteSize
	return aMin.X < bMax.X - 0.5 and bMin.X < aMax.X - 0.5 and aMin.Y < bMax.Y - 0.5 and bMin.Y < aMax.Y - 0.5
end

local TextChatService = game:GetService("TextChatService")
local StarterGui = game:GetService("StarterGui")

-- Opens the chat and fills it with long lines, in whichever chat system is running.
local function fillChat()
	local line = string.rep("a long chat line with tails, pygjq ", 5)
	StarterGui:SetCore("ChatActive", true)
	if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
		local channel = TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral") :: TextChannel
		for _ = 1, 12 do
			channel:DisplaySystemMessage(line)
		end
	else
		playerGui:WaitForChild("Chat")
		for _ = 1, 12 do
			StarterGui:SetCore("ChatMakeSystemMessage", { Text = line })
		end
	end
	task.wait(1)
end

-- The screen rectangle of each part of the real chat, read apart from the HUD's own code.
local function chatBoxes()
	local boxes = {}
	local parts: { any } = {}
	if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
		table.insert(parts, TextChatService:FindFirstChildOfClass("ChatWindowConfiguration"))
		table.insert(parts, TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration"))
	else
		local chat = playerGui:FindFirstChild("Chat")
		local frame = chat and chat:FindFirstChild("Frame") :: Frame?
		if frame and frame.Visible then
			table.insert(parts, frame)
		end
	end
	for _, part in parts do
		if part.AbsoluteSize.X > 0 and part.AbsoluteSize.Y > 0 then
			table.insert(boxes, { min = part.AbsolutePosition, max = part.AbsolutePosition + part.AbsoluteSize })
		end
	end
	return boxes
end

local function layout()
	local labels: { TextLabel } = {}
	for _, instance in { hud, coinsGui } do
		for _, child in instance:GetDescendants() do
			if child:IsA("TextLabel") and child.Visible then
				table.insert(labels, child)
			end
		end
	end
	local boxes: { GuiObject } = table.clone(labels) :: any
	for _, name in { "TasksSlot", "StaminaSlot", "MinimapSlot" } do
		table.insert(boxes, hud:FindFirstChild(name) :: GuiObject)
	end

	local problems = {}
	local sizes = {}
	local chat = chatBoxes()
	if #chat == 0 then
		table.insert(problems, "no open chat found")
	end
	local screen = (Workspace.CurrentCamera :: Camera).ViewportSize
	local inset = GuiService:GetGuiInset()
	for _, label in labels do
		local high, row = label.TextBounds.Y, label.AbsoluteSize.Y
		table.insert(sizes, `{label.Name} {label.TextSize}px {high} in {row} "{label.Text}"`)
		if high > row then
			table.insert(problems, `{label.Name} text is {high} px high in a row of {row} px`)
		end
		for _, part in chat do
			local min = label.AbsolutePosition
			local max = min + label.AbsoluteSize
			if min.X < part.max.X and part.min.X < max.X and min.Y < part.max.Y and part.min.Y < max.Y then
				table.insert(problems, `{label.Name} at x {min.X} is under the chat, which ends at x {part.max.X}`)
			end
		end
		if not label.TextFits then
			table.insert(problems, `{label.Name} text does not fit`)
		end
		if label.TextSize < 14 then
			table.insert(problems, `{label.Name} is {label.TextSize} px`)
		end
		local min = label.AbsolutePosition + inset
		local max = min + label.AbsoluteSize
		if min.X < 0 or min.Y < 0 or max.X > screen.X + 1 or max.Y > screen.Y + 1 then
			table.insert(problems, `{label.Name} is off screen`)
		end
		for _, box in boxes do
			if box ~= label and overlaps(label, box) then
				table.insert(problems, `{label.Name} overlaps {box.Name}`)
			end
		end
	end
	return {
		screen = `{screen.X}x{screen.Y}`,
		width = screen.X,
		height = screen.Y,
		sizes = table.concat(sizes, ", "),
		problems = table.concat(problems, ", "),
	}
end

local function dot()
	local frame = centre:FindFirstChild("Dot") :: Frame
	local screen = (Workspace.CurrentCamera :: Camera).ViewportSize
	local middle = frame.AbsolutePosition + frame.AbsoluteSize / 2 + GuiService:GetGuiInset()
	return {
		off = (middle - screen / 2).Magnitude,
		size = frame.AbsoluteSize.X,
		visible = frame.Visible and centre.Enabled,
	}
end

local function longName()
	local role = top:FindFirstChild("Role") :: TextLabel
	local copy = role:Clone()
	copy.Text = string.rep("LongPlayerName", 15)
	copy.Visible = true
	copy.Parent = hud
	copy.Size = UDim2.fromOffset(top.AbsoluteSize.X, role.AbsoluteSize.Y)
	task.wait(0.1)
	local result = { text = copy.TextBounds.X, box = copy.AbsoluteSize.X, fits = copy.TextFits }
	copy:Destroy()
	return result
end

-- Moves this client's copy of EndTime into the past, as if the server's next message were late.
local function pastEndTime()
	local round = ReplicatedStorage:WaitForChild("RoundState")
	local endTime = round:GetAttribute("EndTime")
	round:SetAttribute("EndTime", Workspace:GetServerTimeNow() - 5)
	task.wait(0.3)
	local text = status.Text
	round:SetAttribute("EndTime", endTime)
	return text
end

ask.OnClientInvoke = function(what: string): any
	if what == "fillChat" then
		fillChat()
		return true
	elseif what == "layout" then
		return layout()
	elseif what == "dot" then
		return dot()
	elseif what == "longName" then
		return longName()
	elseif what == "pastEndTime" then
		return pastEndTime()
	end
	local bar = hud:FindFirstChild("GrabBar") :: Frame
	local fill = bar:FindFirstChild("Fill") :: Frame
	local middle = bar.AbsolutePosition + bar.AbsoluteSize / 2
	local coins = coinsGui:FindFirstChild("Coins") :: TextLabel
	return {
		status = shown("Status"),
		role = shown("Role"),
		students = shown("StudentsLeft"),
		result = shown("Result"),
		counts = shown("Counts"),
		coins = coins.Text,
		bar = bar.Visible,
		fill = fill.AbsoluteSize.X / math.max(bar.AbsoluteSize.X, 1),
		barAcross = (middle.X - hud.AbsolutePosition.X) / hud.AbsoluteSize.X,
		barDown = (middle.Y - hud.AbsolutePosition.Y) / hud.AbsoluteSize.Y,
		copies = copies(),
	}
end

status:GetPropertyChangedSignal("Text"):Connect(function()
	report:FireServer("clock", status.Text, DateTime.now().UnixTimestampMillis)
end)
report:FireServer("ready")
