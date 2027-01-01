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

-- The direction a view faces around the vertical axis, in radians. 0 is -Z, turning to -X.
function Authority.yawOf(frame: CFrame): number
	-- From the look vector, which the lean of a wall run doesn't roll. Looking almost straight up or
	-- down it says nothing, and the right vector stays level then.
	local look = frame.LookVector
	if look.X * look.X + look.Z * look.Z > 0.01 then
		return math.atan2(-look.X, -look.Z)
	end
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

-- The direction the player's view faces around the vertical axis, in radians, or nil if unknown.
-- It comes from the client, so it may be nil or not finite.
function Authority.viewYaw(player: Player): number?
	local camera = player:GetCameraState() :: any
	local frame = camera and camera.CFrame
	if typeof(frame) ~= "CFrame" then
		return nil
	end
	return Authority.yawOf(frame)
end

-- How far the player's view looks up, in radians, less than 0 looking down, or nil if unknown. From
-- the client too.
function Authority.viewPitch(player: Player): number?
	local camera = player:GetCameraState() :: any
	local frame = camera and camera.CFrame
	if typeof(frame) ~= "CFrame" then
		return nil
	end
	local pitch = math.asin(math.clamp(frame.LookVector.Y, -1, 1))
	return if pitch == pitch then pitch else nil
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

-- Runs step 60 times a second after the animations have set the joints, so that what it writes to
-- them stays. BindToAnimation runs before that. Each side runs it for every player it can see.
function Authority.bindPose(step: (player: Player) -> ())
	local failed = false
	RunService:BindToSimulation(function()
		for _, player in Players:GetPlayers() do
			local ok, problem = pcall(step, player)
			if not ok and not failed then
				failed = true
				warn(`The pose step failed: {problem}`)
			end
		end
	end, Enum.StepFrequency.Hz60)
end

-- Runs step 60 times a second on the server only, just after the step given to bind. For rules that
-- read what that step did. It does nothing on a client. The engine gives no order to steps with the same
-- priority, so one that must follow the others says that it is last.
function Authority.bindServer(step: (delta: number) -> (), last: boolean?)
	if not RunService:IsServer() then
		return
	end
	local failed = false
	RunService:BindToAnimation(function(delta: number)
		local ok, problem = pcall(step, delta)
		if not ok and not failed then
			failed = true
			warn(`A server step failed: {problem}`)
		end
	end, Enum.StepFrequency.Hz60, PRIORITY + (if last then 2 else 1))
end

return Authority
