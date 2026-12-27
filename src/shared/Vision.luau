-- The shape of what the Chaser sees in each vision state: a total horizontal angle and a range. The
-- only place that pairs a state with its numbers, so that what is drawn and what the server checks
-- can't differ.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Vision = {}

export type Shape = { angle: number, range: number }

local config = GameConfig.Vision
local function shape(angle: number, range: number): Shape
	-- The cast, because the type checker takes a frozen table to be a different type.
	return table.freeze({ angle = angle, range = range }) :: any
end
local shapes: { [string]: Shape } = {
	Tunnel = shape(config.TunnelAngle, config.TunnelRange),
	Noise = shape(config.NoiseAngle, config.NoiseRange),
	Full = shape(config.FullAngle, config.FullRange),
}
table.freeze(shapes)

function Vision.isState(value: any): boolean
	return type(value) == "string" and shapes[value] ~= nil
end

function Vision.shape(state: PlayerTypes.VisionState): Shape
	return shapes[state]
end

return Vision
