-- A thin ring round the centre dot that empties as a slide runs out, so that its end can be seen
-- coming with the sound off. Display only.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local SlideRing = {}

local SIZE = 0.035 -- of the screen's height
local MIN_SIZE, MAX_SIZE = 20, 36 -- px
local THICKNESS = 2 -- px
local OUTLINE = 1 -- px of black on each side
local PAD = THICKNESS + OUTLINE -- room for the strokes outside the ring's own circle
local COLOR = Color3.fromRGB(235, 235, 235)

-- A circle's stroke in one half of the ring. The gradient hides the part of it that has emptied. The
-- stroke is drawn outside the circle, which is inset px smaller than the ring on every side.
local function newStroke(half: Frame, x: number, inset: number, thickness: number, color: Color3): UIGradient
	local circle = Instance.new("Frame")
	circle.BackgroundTransparency = 1
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(1 - x, 0.5)
	circle.Size = UDim2.new(2, -(PAD + inset) * 2, 1, -(PAD + inset) * 2)
	circle.Parent = half

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = circle
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Parent = circle
	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.499, 0),
		NumberSequenceKeypoint.new(0.501, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = stroke
	return gradient
end

-- One half of the ring: a light stroke edged in black, like the dot, in a frame that cuts off the
-- other half. x is 0 for the left half and 1 for the right.
local function newHalf(parent: Frame, name: string, x: number): { UIGradient }
	local half = Instance.new("Frame")
	half.Name = name
	half.BackgroundTransparency = 1
	half.ClipsDescendants = true
	half.AnchorPoint = Vector2.new(1 - x, 0.5)
	half.Position = UDim2.fromScale(0.5, 0.5)
	half.Size = UDim2.new(0.5, PAD, 1, PAD * 2)
	half.Parent = parent

	local edge = newStroke(half, x, OUTLINE, THICKNESS + OUTLINE * 2, Color3.new(0, 0, 0))
	local light = newStroke(half, x, 0, THICKNESS, COLOR)
	-- The light stroke over its edge.
	local circle = (light.Parent :: Instance).Parent :: Frame
	circle.ZIndex = 2
	return { edge, light }
end

-- Adds the ring to a ScreenGui with no insets, and returns a function to call every frame.
function SlideRing.new(gui: ScreenGui): (character: Model?) -> ()
	local ring = Instance.new("Frame")
	ring.Name = "SlideRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(SIZE, SIZE)
	ring.SizeConstraint = Enum.SizeConstraint.RelativeYY
	ring.BackgroundTransparency = 1
	ring.Visible = false
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(MIN_SIZE, MIN_SIZE)
	limit.MaxSize = Vector2.new(MAX_SIZE, MAX_SIZE)
	limit.Parent = ring
	local right = newHalf(ring, "Right", 1)
	local left = newHalf(ring, "Left", 0)
	ring.Parent = gui

	return function(character: Model?)
		local startedAt = character and character:GetAttribute("SlideStartedAt")
		local sliding = character ~= nil and character:GetAttribute("Sliding") == true
		ring.Visible = sliding and type(startedAt) == "number"
		if not ring.Visible then
			return
		end
		local fill = math.clamp(1 - (time() - (startedAt :: number)) / GameConfig.Slide.Duration, 0, 1)
		-- Read by the test.
		ring:SetAttribute("Fill", fill)
		for _, gradient in right do
			gradient.Rotation = math.clamp(fill * 360, 0, 180)
		end
		for _, gradient in left do
			gradient.Rotation = math.clamp(fill * 360, 180, 360)
		end
	end
end

return SlideRing
