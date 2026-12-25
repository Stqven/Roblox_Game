-- Starts the camera looking the way the server set for a new character, then tells the server the
-- character is ready to be seen.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local SpawnController = {}

-- Runs the callback with the attribute's value, now or when the server's copy of it arrives.
local function whenSet(character: Model, name: string, callback: (any) -> ())
	local value = character:GetAttribute(name)
	if value ~= nil then
		task.spawn(callback, value)
		return
	end
	character:GetAttributeChangedSignal(name):Once(function()
		callback(character:GetAttribute(name))
	end)
end

-- Roblox's camera keeps the direction it finds, so turning it once is enough.
local function face(look: Vector3)
	local camera = Workspace.CurrentCamera
	if camera then
		local distance = (camera.CFrame.Position - camera.Focus.Position).Magnitude
		camera.CFrame = CFrame.lookAlong(camera.Focus.Position - look * distance, look)
	end
end

local function onCharacterAdded(player: Player, character: Model)
	whenSet(character, "SpawnLook", function(look)
		if typeof(look) ~= "Vector3" then
			return
		end
		character:WaitForChild("HumanoidRootPart")
		while player.Character == character and not character:IsDescendantOf(Workspace) do
			task.wait()
		end
		if player.Character == character then
			face(look)
		end
	end)

	whenSet(character, "SpawnRound", function(roundId)
		if type(roundId) ~= "number" then
			return
		end
		while player.Character == character do
			if character:IsDescendantOf(Workspace) and not player.GameplayPaused then
				(Remotes.get("SpawnReady") :: RemoteEvent):FireServer(roundId)
				return
			end
			task.wait()
		end
	end)
end

function SpawnController.start()
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(function(character)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		onCharacterAdded(player, player.Character)
	end
end

return SpawnController
