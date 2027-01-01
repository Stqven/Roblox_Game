-- Marks the place of a noise on the Chaser's screen for Noise.EffectTime, or points to it. It only draws.
--
-- The server sends a place near the noise, picked once. The mark stays there: it follows nobody, and this
-- screen isn't told who made the noise.
--
-- The look: a broken ring of pale chalk strokes that lies flat, as if drawn on the floor, with a second one
-- that widens slowly out of it. No body, face or symbol stands in it, so it reads as a place. The arrow is
-- the same chalk. Nothing blinks. With reduced motion the second ring is left out.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local NoiseMarker = require(script.Parent.Parent.NoiseMarker)
local ReducedMotion = require(script.Parent.Parent.ReducedMotion)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local NoiseMarkerView = {}

local CHALK = Color3.fromRGB(214, 205, 184)
local OUTLINE = Color3.fromRGB(20, 16, 14)
local STRONGEST = 0.85 -- of full, so that it stays dim
local FADE_IN, FADE_OUT = 0.12, 0.8 -- s
local SAME_PLACE = GameConfig.Noise.MarkerOffset * 2 -- studs that two marks of one place can be apart
local RIPPLE_TIME = 1.5 -- s
local SAME_MOMENT = 0.05 -- s. Of noises this close together only the nearer is marked
local FLOOR = 2.7 -- studs from the middle of a body down to just above the floor

-- Shares of the screen's height, and the fewest pixels, for a phone.
local RING_RADIUS, RING_LEAST = 0.07, 26
local FLATNESS = 0.42 -- of the ring's height to its width
local ARROW, ARROW_LEAST = 0.075, 30
local THICKNESS, THINNEST = 0.006, 3

-- Uneven, as strokes of chalk: the angle of each around the ring, its length as a share of the radius, and
-- its thickness.
local STROKES = {
	{ 4, 0.52, 1 },
	{ 41, 0.4, 0.8 },
	{ 74, 0.5, 1.1 },
	{ 113, 0.56, 0.9 },
	{ 151, 0.38, 1 },
	{ 187, 0.5, 0.8 },
	{ 222, 0.44, 1.1 },
	{ 259, 0.58, 1 },
	{ 297, 0.42, 0.8 },
	{ 331, 0.46, 1 },
}

-- appeared is when a mark first came up. A new noise moves the mark without fading it in again, so that
-- a Student on the ground, who makes one every second, can't make it blink.
type Mark = { place: Vector3, from: number, appeared: number, character: Model }
type Stroke = { frame: Frame, outline: UIStroke }

local mark: Mark? = nil
-- The side of the last arrow, or 0. Straight behind her it stays there, so that the arrow can't flicker over.
local side = 0

-- For test places only: what is drawn now, or nil, and how strong the widening ring is.
NoiseMarkerView.shown = nil :: NoiseMarker.Spot?
NoiseMarkerView.ripple = 0

function NoiseMarkerView.place(): Vector3?
	return if mark then mark.place else nil
end

local function newStroke(parent: Instance): Stroke
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundColor3 = CHALK
	frame.BorderSizePixel = 0
	frame.Visible = false
	-- So that it still shows on a pale wall.
	local outline = Instance.new("UIStroke")
	outline.Color = OUTLINE
	outline.Parent = frame
	frame.Parent = parent
	return { frame = frame, outline = outline }
end

local function newStrokes(parent: Instance, count: number): { Stroke }
	local list = {}
	for _ = 1, count do
		table.insert(list, newStroke(parent))
	end
	return list
end

local function draw(stroke: Stroke, from: Vector2, to: Vector2, thickness: number, amount: number)
	local frame, along = stroke.frame, to - from
	frame.Visible = amount > 0
	if amount <= 0 then
		return
	end
	local middle = (from + to) / 2
	frame.Position = UDim2.fromOffset(middle.X, middle.Y)
	frame.Size = UDim2.fromOffset(along.Magnitude, thickness)
	frame.Rotation = math.deg(math.atan2(along.Y, along.X))
	frame.BackgroundTransparency = 1 - amount
	stroke.outline.Transparency = 1 - amount * 0.7
end

local function hide(strokes: { Stroke })
	for _, stroke in strokes do
		stroke.frame.Visible = false
	end
end

local function drawRing(strokes: { Stroke }, centre: Vector2, radius: number, thickness: number, amount: number)
	for index, shape in STROKES do
		local angle, length = math.rad(shape[1]), shape[2] * radius
		-- Along the flattened ring at that angle.
		local way = Vector2.new(-math.sin(angle), math.cos(angle) * FLATNESS)
		local middle = centre + Vector2.new(math.cos(angle), math.sin(angle) * FLATNESS) * radius
		local half = way * length / 2
		draw(strokes[index], middle - half, middle + half, thickness * shape[3], amount)
	end
end

-- Two strokes that meet at the point, and two more behind them for a double one.
local function drawArrow(strokes: { Stroke }, spot: NoiseMarker.Spot, size: number, thickness: number, amount: number)
	local turn = math.rad(spot.rotation)
	local ahead = Vector2.new(math.cos(turn), math.sin(turn))
	local across = Vector2.new(-ahead.Y, ahead.X)
	local centre = Vector2.new(spot.x, spot.y)
	for index = 0, 1 do
		local tip = centre + ahead * size * (0.3 - index * 0.5)
		local shownHere = if index == 0 or spot.double then amount else 0
		-- One side a little longer, as if drawn by hand.
		draw(strokes[index * 2 + 1], tip, tip - ahead * size * 0.5 + across * size * 0.5, thickness, shownHere)
		draw(strokes[index * 2 + 2], tip, tip - ahead * size * 0.45 - across * size * 0.45, thickness, shownHere)
	end
end

local function rootOf(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

function NoiseMarkerView.start()
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "NoiseMarker"
	gui.ResetOnSpawn = false
	-- The whole screen, as for VisionMask, which is drawn under it.
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	gui.DisplayOrder = -1
	gui.Enabled = false
	local ring, wide = newStrokes(gui, #STROKES), newStrokes(gui, #STROKES)
	local arrow = newStrokes(gui, 4)
	gui.Parent = player:WaitForChild("PlayerGui")

	local round = ReplicatedStorage:WaitForChild("RoundState")
	local function mayShow(character: Model?): boolean
		return player:GetAttribute("Role") == "Chaser"
			and player:GetAttribute("Status") == "Alive"
			and player.Character == character
			and round:GetAttribute("State") == "Playing"
	end

	local remote = Remotes.get("NoiseMade") :: RemoteEvent
	remote.OnClientEvent:Connect(function(_kind: string, place: Vector3)
		local character = player.Character
		local root = rootOf(character)
		if not character or not root or not mayShow(character) then
			return
		end
		local now, old = os.clock(), mark
		if
			old
			and now - old.from < SAME_MOMENT
			and (old.place - root.Position).Magnitude <= (place - root.Position).Magnitude
		then
			return
		end
		local appeared = now
		if old then
			-- One that was fading out comes back from as faint as it is.
			local left = old.from + GameConfig.Noise.EffectTime - now
			local amount = NoiseMarker.amount(now - old.appeared, left, FADE_IN, FADE_OUT)
			appeared = if amount < 1 then now - amount * FADE_IN else old.appeared
		end
		if not old or (old.place - place).Magnitude > SAME_PLACE then
			side = 0
		end
		mark = { place = place, from = now, appeared = appeared, character = character }
	end)

	local function clear()
		mark = nil
		side = 0
		gui.Enabled = false
		NoiseMarkerView.shown = nil
		NoiseMarkerView.ripple = 0
	end

	local function update()
		local now = mark
		if not now then
			return
		end
		local left, elapsed = now.from + GameConfig.Noise.EffectTime - os.clock(), os.clock() - now.appeared
		if left <= 0 or not mayShow(now.character) then
			clear()
			return
		end
		local camera, size = Workspace.CurrentCamera, gui.AbsoluteSize
		local spot = camera
			and size.Y > 0
			and NoiseMarker.spot(
				camera.CFrame,
				camera.FieldOfView,
				size.X,
				size.Y,
				now.place - Vector3.new(0, FLOOR, 0),
				side
			)
		if not spot then
			gui.Enabled = false
			NoiseMarkerView.shown = nil
			return
		end
		side = spot.side
		NoiseMarkerView.shown = spot
		NoiseMarkerView.ripple = 0
		local amount = NoiseMarker.amount(elapsed, left, FADE_IN, FADE_OUT) * STRONGEST
		local thickness = math.max(THICKNESS * size.Y, THINNEST)
		if spot.shape == "Ring" then
			hide(arrow)
			local centre, radius = Vector2.new(spot.x, spot.y), math.max(RING_RADIUS * size.Y, RING_LEAST)
			drawRing(ring, centre, radius * 0.6, thickness, amount)
			local out, strength = NoiseMarker.ripple(elapsed, RIPPLE_TIME)
			strength = if ReducedMotion.isOn() then 0 else strength * amount * 0.7
			NoiseMarkerView.ripple = strength
			drawRing(wide, centre, radius * (0.6 + 0.6 * out), thickness * 0.7, strength)
		else
			hide(ring)
			hide(wide)
			drawArrow(arrow, spot, math.max(ARROW * size.Y, ARROW_LEAST), thickness * 1.3, amount)
		end
		gui.Enabled = true
	end
	-- After everything that moves the camera.
	RunService:BindToRenderStep("NoiseMarker", Enum.RenderPriority.Camera.Value + 6, update)
end

return NoiseMarkerView
