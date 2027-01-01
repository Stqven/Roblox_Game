-- Test only. The limits of a sighting with made-up positions, and the yaw of a steep view. The range
-- is tested only here: the map keeps sight lines to about Sighting.Range.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig") :: ModuleScript) :: any
local Authority = require(Shared:WaitForChild("Movement"):WaitForChild("Authority") :: ModuleScript) :: any
local Server = ServerScriptService:WaitForChild("Server")
local VisionRules = require(Server:WaitForChild("VisionRules") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

return function(check: Check)
	local config = GameConfig.Sighting
	local shape = { angle = config.FacingAngle, range = config.Range }
	local origin = Vector3.new(0, 3, 0)
	local east = Vector3.new(1, 0, 0)
	local function inView(degrees: number, distance: number): boolean
		local angle = math.rad(degrees)
		local target = origin + Vector3.new(math.cos(angle), 0, math.sin(angle)) * distance
		return VisionRules.inView(origin, east, target, shape)
	end
	for _, side in { 1, -1 } do
		check(`pure 49 degrees, side {side}`, inView(49 * side, 20), "in view")
		check(`pure 51 degrees, side {side}`, not inView(51 * side, 20), "not in view")
	end
	check("pure 99 studs", inView(0, 99), "in view")
	check("pure 101 studs", not inView(0, 101), "not in view")

	local worst = 0
	for _, yaw in { 0, 1, math.pi / 2, -math.pi / 2, math.pi } do
		for _, pitch in { -89.9, -85, 0, 85, 89.9 } do
			local frame = CFrame.Angles(0, yaw, 0) * CFrame.Angles(math.rad(pitch), 0, 0)
			local found = Authority.yawOf(frame)
			worst = math.max(worst, math.abs(math.atan2(math.sin(found - yaw), math.cos(found - yaw))))
		end
	end
	check("pure yaw of a steep view", worst < 0.01, string.format("at most %.5f radians off", worst))
end
