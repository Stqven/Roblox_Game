-- Test only. Both sides run this: it walks a character in the direction of its Player's TestWalk
-- attribute, so that no key is needed and the player's own screen predicts it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Movement = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Movement")
local Authority = require(Movement:WaitForChild("Authority") :: ModuleScript) :: any
local Simulation = require(Movement:WaitForChild("Simulation") :: ModuleScript) :: any

local SightingBot = {}

local function direction(player: Player): Vector3?
	local value = player:GetAttribute("TestWalk")
	return if typeof(value) == "Vector3" then value else nil
end

function SightingBot.start()
	Simulation.directionOverride = direction
	local moving: { [Player]: boolean } = {}
	-- Before the movement step.
	RunService:BindToAnimation(function()
		for _, player in Authority.simulatedPlayers() do
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local way = direction(player)
			-- Once more after it ends, so that the character stops.
			if humanoid and (way or moving[player]) then
				humanoid:Move(way or Vector3.zero)
				moving[player] = way ~= nil
			end
		end
	end, Enum.StepFrequency.Hz60, 2999)
end

return SightingBot
