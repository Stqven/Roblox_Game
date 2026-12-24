-- Test only, built by gym.project.json and never published. A stand-in that gives gym characters
-- the configured walk speed, which nothing in the game applies yet. Delete it when the real
-- movement code does.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local function onCharacterAdded(character: Model)
	local humanoid = character:WaitForChild("Humanoid", GameConfig.Spawn.LoadTimeout)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.WalkSpeed = GameConfig.Student.WalkSpeed
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		task.spawn(onCharacterAdded, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end
