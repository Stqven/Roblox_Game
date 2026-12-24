-- Shows the round's state and time left. It only reads the attributes the server sets, so a player
-- who joins mid-round sees the right thing at once.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local RoundController = {}

local REDRAW_SECONDS = 0.1 -- s

local function clock(endTime: number): string
	local seconds = math.ceil(math.max(0, endTime - Workspace:GetServerTimeNow()))
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

local function textFor(round: Instance): string
	local state = round:GetAttribute("State")
	local endTime = (round:GetAttribute("EndTime") or 0) :: number
	if state == "Intermission" then
		return `Next round in {clock(endTime)}`
	elseif state == "Preparing" then
		return `Get ready {clock(endTime)}`
	elseif state == "Playing" then
		return clock(endTime)
	elseif state == "Results" then
		local reason = round:GetAttribute("Reason")
		if reason == "AllOut" then
			return "All Students are out"
		elseif reason == "TimeUp" then
			return `Time up: {round:GetAttribute("Survivors")} survived`
		end
		return "Round over"
	end
	return "Waiting for players"
end

local function run()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "Round"
	gui.ResetOnSpawn = false

	local label = Instance.new("TextLabel")
	label.Name = "Status"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 60)
	label.Size = UDim2.fromOffset(260, 40)
	label.BackgroundTransparency = 0.3
	label.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextSize = 22
	label.Text = ""
	label.Parent = gui

	gui.Parent = playerGui

	local round = ReplicatedStorage:WaitForChild("RoundState")
	while true do
		label.Text = textFor(round)
		task.wait(REDRAW_SECONDS)
	end
end

function RoundController.start()
	task.spawn(run)
end

return RoundController
