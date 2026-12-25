-- Test only. Tells the server what this client's HUD status label first showed.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local startedAt = os.clock()
local report = ReplicatedStorage:WaitForChild("RoundTestReport") :: RemoteEvent
local round = ReplicatedStorage:WaitForChild("RoundState")
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local label = playerGui:WaitForChild("HUD"):WaitForChild("Top"):WaitForChild("Status") :: TextLabel

while label.Text == "" do
	task.wait()
end
report:FireServer(round:GetAttribute("State"), label.Text, os.clock() - startedAt)
