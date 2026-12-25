-- Test only, built by gym.project.json and never published. Makes every player a Student who is
-- Alive, so that sprinting and jumping work in the gym, where no round runs to assign roles.
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any

local function onPlayerAdded(player: Player)
	PlayerState.setRole(player, "Student")
	PlayerState.setStatus(player, "Alive")
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end
