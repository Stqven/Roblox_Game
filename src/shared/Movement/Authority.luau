-- The only module that knows the movement is server-authoritative: the server runs the step for
-- every player, each client predicts its own character, and the view comes from the input stream.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Authority = {}

-- Roblox's own controls move the humanoid at this stage. A later priority puts the step after them,
-- so that a Move made by the step is not overwritten.
local PRIORITY = 3000

-- s, the length of one step: the frequency bound below.
Authority.STEP = 1 / 60

type Step = (player: Player, delta: number) -> ()

-- The players whose characters this side simulates.
function Authority.simulatedPlayers(): { Player }
	if RunService:IsServer() then
		return Players:GetPlayers()
	end
	return { Players.LocalPlayer }
end

-- The direction the player's view faces around the vertical axis, in radians, or nil if unknown.
-- It comes from the client, so it may be nil or not finite.
function Authority.viewYaw(player: Player): number?
	local camera = player:GetCameraState() :: any
	local frame = camera and camera.CFrame
	if typeof(frame) ~= "CFrame" then
		return nil
	end
	-- From the right vector, which stays level when looking up or down.
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

-- Runs step for each simulated player, 60 times a second, inside the engine's simulation.
function Authority.bind(step: Step)
	local failed = false
	RunService:BindToAnimation(function(delta: number)
		for _, player in Authority.simulatedPlayers() do
			-- One player's error must not stop the others. Reported once, not 60 times a second.
			local ok, problem = pcall(step, player, delta)
			if not ok and not failed then
				failed = true
				warn(`The movement step failed: {problem}`)
			end
		end
	end, Enum.StepFrequency.Hz60, PRIORITY)
end

return Authority
