-- Stops players hearing their own voice. The server wires every microphone to an emitter on its owner's
-- body, and this screen removes its own copy of that one wire. Nothing else is touched.
local Players = game:GetService("Players")

local VoiceController = {}

local function removeOwnWire(instance: Instance)
	local parent = instance.Parent
	if instance:IsA("Wire") and parent and parent.Name == "VoiceEmitter" then
		instance:Destroy()
	end
end

local function onCharacterAdded(character: Model)
	character.DescendantAdded:Connect(removeOwnWire)
	for _, instance in character:GetDescendants() do
		removeOwnWire(instance)
	end
end

function VoiceController.start()
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(onCharacterAdded)
	if player.Character then
		onCharacterAdded(player.Character)
	end
end

return VoiceController
