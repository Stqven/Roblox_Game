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
-- As close as the camera can draw, so that a wall the player stands against is behind it. The eyes are
-- 1.2 studs from that wall, and nearer to it when looking down.
local CLOSEST = 0.3 -- studs from the camera to its front
local NEAR_GAP = 0.05 -- studs beyond the nearest that the camera draws

-- The scale of the model, and where its middle is from the camera. The model's front must be turned
-- to the camera. fieldOfView is the camera's vertical one, in degrees, and
-- nearPlane is its NearPlaneZ, which is from -0.1 to -0.5 depending on the device. How far away the item
-- is makes no difference to its size on the screen.
function HeldItemPlace.get(aspect: number, fieldOfView: number, nearPlane: number): (number, Vector3)
	local away = math.max(CLOSEST, NEAR_GAP - nearPlane)
	local size = LostItem.SIZE
	local screenHeight = 2 * away * math.tan(math.rad(fieldOfView) / 2)
	local shape = size.X / size.Y
	local height = math.min(HEIGHT, WIDEST * aspect / shape)
	local width = height * shape / aspect
	local scale = height * screenHeight / size.Y
	return scale,
		Vector3.new(
			(EDGE - width / 2 - 0.5) * screenHeight * aspect,
			-(EDGE - height / 2 - 0.5) * screenHeight,
			-(away + size.Z * scale / 2)
		)
end

return HeldItemPlace
