-- Where the picture of a locker's prompt goes, so that it doesn't hide the number on the plate. Only
-- the numbers.
--
-- The prompt's point is in the middle of the plate. Roblox draws the prompt the same size in pixels at
-- any distance, while the plate grows as the player comes closer. So the picture hangs below the point
-- by what clears the number from the closest that anyone can stand. Changing it with the distance would
-- make the picture flicker, because Roblox lays it out again after every change.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local PromptPlace = {}

PromptPlace.HEIGHT = 72 -- pixels, of Roblox's own prompt

local NUMBER_HALF = 0.34 -- studs from the middle of the plate to the bottom of its number, and a little
local NEAREST = 1.1 -- studs from the eyes to the plate, for someone pressed against the lockers
local EDGE = 4 -- pixels left between the picture and the edge of a very low screen

-- The prompt's UIOffset, in whole pixels. Up is positive.
function PromptPlace.offset(screenHeight: number): Vector2
	-- How many pixels a stud is, one stud from the eyes. Sprinting only makes it less.
	local pixels = screenHeight / 2 / math.tan(math.rad(GameConfig.View.FieldOfView) / 2)
	local clear = PromptPlace.HEIGHT / 2 + NUMBER_HALF / NEAREST * pixels
	local most = screenHeight / 2 - PromptPlace.HEIGHT / 2 - EDGE
	return Vector2.new(0, -math.floor(math.max(math.min(clear, most), 0)))
end

return PromptPlace
