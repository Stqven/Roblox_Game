-- Test only. Both sides run this: it jumps a character once each time its Player's TestJump attribute
-- goes up, so that no key is needed and the player's own screen predicts it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Authority = require(ReplicatedStorage:WaitForChild("Shared").Movement.Authority)

local CrashBot = {}

function CrashBot.start()
	-- Before the movement step.
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local wanted = player:GetAttribute("TestJump")
			if not character or not humanoid or type(wanted) ~= "number" then
				continue
			end
			-- Kept on the character, so that a replayed step jumps again.
			if character:GetAttribute("TestJumped") ~= wanted then
				character:SetAttribute("TestJumped", wanted)
				if wanted > 0 then
					humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
				end
			end
		end
	end, Enum.StepFrequency.Hz60, 2998)
end

return CrashBot
