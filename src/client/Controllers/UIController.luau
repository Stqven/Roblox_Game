-- Shows the player's coins on screen.
local Players = game:GetService("Players")

local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)

local UIController = {}

local WIDTH = 0.2 -- of the safe area's width
-- How many times its text size the longest coins text is wide.
local TEXT_LENGTH = 8

function UIController.start()
	local player = Players.LocalPlayer

	local gui = Instance.new("ScreenGui")
	gui.Name = "Coins"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local label = HudController.newLabel("Coins")
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.fromScale(0.5, 0.98)
	label.Text = HudText.CoinsLoading
	label.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")

	local function resize()
		local area = gui.AbsoluteSize
		local textSize = HudController.textSize(area.Y, area.X * WIDTH, TEXT_LENGTH)
		label.TextSize = textSize
		label.Size = UDim2.new(WIDTH, 0, 0, HudController.lineHeight(textSize))
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	resize()

	local coins = player:WaitForChild("leaderstats"):WaitForChild("Coins") :: IntValue
	local function update()
		label.Text = (HudText.Coins:gsub("{count}", tostring(coins.Value)))
	end
	coins.Changed:Connect(update)
	update()
end

return UIController
