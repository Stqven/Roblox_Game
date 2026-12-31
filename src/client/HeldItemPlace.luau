-- Where a carried item is drawn in front of the camera: at the lower right, the same size on every
-- screen, inside the part of the screen that is kept for it. Only the numbers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LostItem = require(ReplicatedStorage.Shared.LostItem)

local HeldItemPlace = {}

-- Fractions of the screen, from the top left. The item stays right of LEFT and below TOP.
HeldItemPlace.LEFT = 0.66
HeldItemPlace.TOP = 0.64
HeldItemPlace.MOST = 0.15 -- of the screen's area

local EDGE = 0.98 -- how far right and down it goes
local HEIGHT = 0.3
local WIDEST = 0.28 -- on a narrow screen it shrinks to this width
-- Close, so that a wall the player stands against is always behind it.
local AWAY = 1.2 -- studs from the camera to its front

-- The scale of the model, and where its middle is from the camera. The model's front must be turned
-- to the camera. fieldOfView is the camera's vertical one, in degrees.
function HeldItemPlace.get(aspect: number, fieldOfView: number): (number, Vector3)
	local size = LostItem.SIZE
	local screenHeight = 2 * AWAY * math.tan(math.rad(fieldOfView) / 2)
	local shape = size.X / size.Y
	local height = math.min(HEIGHT, WIDEST * aspect / shape)
	local width = height * shape / aspect
	local scale = height * screenHeight / size.Y
	return scale,
		Vector3.new(
			(EDGE - width / 2 - 0.5) * screenHeight * aspect,
			-(EDGE - height / 2 - 0.5) * screenHeight,
			-(AWAY + size.Z * scale / 2)
		)
end

return HeldItemPlace
