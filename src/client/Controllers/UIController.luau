-- Shows the player's coins on screen.
local Players = game:GetService("Players")

local UIController = {}

function UIController.start()
	local player = Players.LocalPlayer

	local gui = Instance.new("ScreenGui")
	gui.Name = "HUD"
	gui.ResetOnSpawn = false

	local label = Instance.new("TextLabel")
	label.Name = "Coins"
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, 12)
	label.Size = UDim2.fromOffset(180, 40)
	label.BackgroundTransparency = 0.3
	label.BackgroundColor3 = Color3.fromRGB(30, 30, 30)
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextSize = 22
	label.Text = "Loading..."
	label.Parent = gui

	gui.Parent = player:WaitForChild("PlayerGui")

	local coins = player:WaitForChild("leaderstats"):WaitForChild("Coins") :: IntValue
	local function update()
		label.Text = `Coins: {coins.Value}`
	end
	coins.Changed:Connect(update)
	update()
end

return UIController
