-- Test only. Both sides run this. While a player has the SlideTestStamina attribute and isn't
-- sliding, their stamina is held at that value just before each movement step, so that a press is
-- judged with exactly that much.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Authority = require(ReplicatedStorage:WaitForChild("Shared").Movement.Authority)

local SlideBot = {}

function SlideBot.start()
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			local character = player.Character
			local value = player:GetAttribute("SlideTestStamina")
			if character and type(value) == "number" and character:GetAttribute("Sliding") ~= true then
				character:SetAttribute("Stamina", value)
				character:SetAttribute("StaminaTired", false)
			end
		end
	end, Enum.StepFrequency.Hz60, 2998)
end

return SlideBot
