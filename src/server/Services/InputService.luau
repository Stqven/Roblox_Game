-- Gives every player their input contexts. They sit under the Player, which is how the engine knows
-- whose input they carry to the server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Actions = require(ReplicatedStorage.Shared.Movement.Actions)

local InputService = {}

-- The one binding with no key, which the client's InputController fires.
local GATE_BINDING = "Client"

local STOCK_TIMEOUT = 20 -- s

local function newContext(name: string, actions: { [string]: { Enum.KeyCode } }): InputContext
	local context = Instance.new("InputContext")
	context.Name = name
	for actionName, keys in actions do
		local action = Instance.new("InputAction")
		action.Name = actionName
		for _, key in keys do
			local binding = Instance.new("InputBinding")
			binding.Name = key.Name
			binding.KeyCode = key
			binding.Parent = action
		end
		if #keys == 0 then
			local binding = Instance.new("InputBinding")
			binding.Name = GATE_BINDING
			binding.Type = Enum.InputBindingType.Scriptable
			binding.Parent = action
		end
		action.Parent = context
	end
	return context
end

-- In first person, Roblox's own controls write the body's CFrame on every step. Every other player
-- then sees it freeze and skip instead of moving smoothly. Movement.Simulation turns the body.
local function stopStockTurning(player: Player)
	local found: Instance? = player
	for _, name in { "InputContexts", "CharacterContext", "RotationAction" } do
		found = found and found:WaitForChild(name, STOCK_TIMEOUT)
	end
	if found and found:IsA("InputAction") then
		found.Enabled = false
	elseif player.Parent then
		warn("Roblox's own turning was not found, so runners may look jerky to other players.")
	end
end

local function onPlayerAdded(player: Player)
	task.spawn(stopStockTurning, player)
	for name, actions in Actions.contexts do
		if not player:FindFirstChild(name) then
			newContext(name, actions).Parent = player
		end
	end
end

function InputService.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

return InputService
