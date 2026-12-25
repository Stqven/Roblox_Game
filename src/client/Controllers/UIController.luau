-- Shows the player's coins on screen.
local Players = game:GetService("Players")

local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)

local UIController = {}

function UIController.start()
	local player = Players.LocalPlayer

	local gui = Instance.new("ScreenGui")
	gui.Name = "Coins"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets

	local label = HudController.newLabel("Coins", 8)
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.fromScale(0.5, 0.98)
	label.Size = UDim2.fromScale(0.2, 0.06)
	label.Text = HudText.CoinsLoading
	label.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")

	local coins = player:WaitForChild("leaderstats"):WaitForChild("Coins") :: IntValue
	local function update()
		label.Text = (HudText.Coins:gsub("{count}", tostring(coins.Value)))
	end
	coins.Changed:Connect(update)
	update()
end

return UIController
