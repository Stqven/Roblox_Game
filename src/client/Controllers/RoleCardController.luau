-- Shows the local player's role for a few seconds when a round gives them one, and again if it
-- changes before the round is over. Display only: it shows the attributes the server sets.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)

local RoleCardController = {}

local TOP = 0.26 -- of the screen's height: below the HUD rows and above the centre dot
local TITLE_SCALE = 1.5 -- the title against the goal
-- How many times the goal's text size the card is wide.
local GOAL_TEXT_LENGTH = 24

local function run()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local round = ReplicatedStorage:WaitForChild("RoundState")

	local gui = Instance.new("ScreenGui")
	gui.Name = "RoleCard"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.fromScale(0.5, TOP)
	card.BackgroundTransparency = 1
	card.Visible = false
	card.Parent = gui

	local title = HudController.newLabel("Title")
	title.Parent = card
	local goal = HudController.newLabel("Goal")
	goal.Parent = card

	gui.Parent = playerGui

	local shownKey: string? = nil
	local hideAt = 0

	local function resize()
		local area = gui.AbsoluteSize
		local size = HudController.textSize(area.Y, area.X, GOAL_TEXT_LENGTH)
		local titleSize = math.floor(size * TITLE_SCALE)
		local titleHeight, goalHeight = HudController.lineHeight(titleSize), HudController.lineHeight(size)
		card.Size = UDim2.fromOffset(math.min(size * GOAL_TEXT_LENGTH, area.X), titleHeight + goalHeight)
		title.TextSize = titleSize
		title.Size = UDim2.new(1, 0, 0, titleHeight)
		goal.TextSize = size
		goal.Position = UDim2.fromOffset(0, titleHeight)
		goal.Size = UDim2.new(1, 0, 0, goalHeight)
	end

	RunService.PreRender:Connect(function()
		local state = round:GetAttribute("State")
		local roundId = (round:GetAttribute("RoundId") or 0) :: number
		local role = player:GetAttribute("Role")
		local key: string? = nil
		if
			(role == "Chaser" or role == "Student")
			and roundId ~= 0
			and (state == "Preparing" or state == "Playing")
		then
			key = `{roundId}:{role}`
		end

		if key and key ~= shownKey then
			shownKey = key
			hideAt = os.clock() + GameConfig.Round.RoleCardTime
			title.Text = HudText.RoleCardTitle[role :: string]
			goal.Text = if role == "Chaser" then HudText.ChaserGoal else HudText.StudentGoal
		end

		card.Visible = key ~= nil and os.clock() < hideAt
		if card.Visible then
			resize()
		end
	end)
end

function RoleCardController.start()
	task.spawn(run)
end

return RoleCardController
