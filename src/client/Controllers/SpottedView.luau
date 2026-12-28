-- Tells a Student that the Chaser sees them: a steady red edge around the screen, an eye and one short
-- sound. Only the spotted Student's own client is told. It decides nothing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local SpottedView = {}

local FADE_IN, FADE_OUT = 0.15, 1 -- s
local EDGE_OF_SCREEN = 0.16 -- of the screen's height or width, so the middle stays clear
local EDGE_TRANSPARENCY = 0.25
local RED = Color3.fromRGB(190, 20, 20)
local EYE = Color3.fromRGB(255, 220, 210)
local QUIET_TIME = 3 -- s after a sound before the next, for a Student who slips in and out of sight
local SOUND = "rbxassetid://9119387345" -- see docs/assets.md. Empty plays nothing.
local VOLUME = 0.6

-- For test places only: how red the edge is now, from 0 to 1.
SpottedView.amount = 0

local function newEdge(gui: ScreenGui, name: string, position: UDim2, size: UDim2, rotation: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = RED
	frame.BackgroundTransparency = 1
	frame.Position = position
	frame.Size = size
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	gradient.Transparency = NumberSequence.new(0, 1)
	gradient.Parent = frame
	frame.Parent = gui
	return frame
end

local function round(parent: Frame)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = parent
end

-- An almond shape with a pupil, in the lower part of the screen.
local function newEye(gui: ScreenGui): (UIStroke, Frame)
	local lid = Instance.new("Frame")
	lid.Name = "Eye"
	lid.AnchorPoint = Vector2.new(0.5, 0.5)
	lid.Position = UDim2.fromScale(0.5, 0.8)
	lid.Size = UDim2.fromScale(0.07, 0.035)
	lid.SizeConstraint = Enum.SizeConstraint.RelativeYY
	lid.BackgroundTransparency = 1
	round(lid)
	local stroke = Instance.new("UIStroke")
	stroke.Color = EYE
	stroke.Thickness = 3
	stroke.Transparency = 1
	stroke.Parent = lid
	local pupil = Instance.new("Frame")
	pupil.Name = "Pupil"
	pupil.AnchorPoint = Vector2.new(0.5, 0.5)
	pupil.Position = UDim2.fromScale(0.5, 0.5)
	pupil.Size = UDim2.fromScale(0.6, 0.6)
	pupil.SizeConstraint = Enum.SizeConstraint.RelativeYY
	pupil.BackgroundColor3 = EYE
	pupil.BackgroundTransparency = 1
	pupil.BorderSizePixel = 0
	round(pupil)
	pupil.Parent = lid
	lid.Parent = gui
	return stroke, pupil
end

local function newSound(gui: ScreenGui): AudioPlayer?
	if SOUND == "" then
		return nil
	end
	local audio = Instance.new("AudioPlayer")
	audio.Name = "SpottedSound"
	audio.Asset = SOUND
	audio.Volume = VOLUME
	local output = Instance.new("AudioDeviceOutput")
	output.Parent = audio
	local wire = Instance.new("Wire")
	wire.SourceInstance = audio
	wire.TargetInstance = output
	wire.Parent = audio
	audio.Parent = gui
	return audio
end

function SpottedView.start()
	local player = Players.LocalPlayer
	local gui = Instance.new("ScreenGui")
	gui.Name = "Spotted"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = -1 -- under the HUD
	gui.Enabled = false
	local edges = {
		newEdge(gui, "Top", UDim2.fromScale(0, 0), UDim2.fromScale(1, EDGE_OF_SCREEN), 90),
		newEdge(gui, "Bottom", UDim2.fromScale(0, 1 - EDGE_OF_SCREEN), UDim2.fromScale(1, EDGE_OF_SCREEN), -90),
		newEdge(gui, "Left", UDim2.fromScale(0, 0), UDim2.fromScale(EDGE_OF_SCREEN, 1), 0),
		newEdge(gui, "Right", UDim2.fromScale(1 - EDGE_OF_SCREEN, 0), UDim2.fromScale(EDGE_OF_SCREEN, 1), 180),
	}
	local lid, pupil = newEye(gui)
	local sound = newSound(gui)
	gui.Parent = player:WaitForChild("PlayerGui")

	local spotted = false
	local soundedAt = -math.huge
	local function clear()
		spotted = false
		SpottedView.amount = 0
	end
	-- A new body, or a Student who is grabbed or out, starts clear at once.
	player.CharacterAdded:Connect(clear)
	for _, name in { "Role", "Status" } do
		player:GetAttributeChangedSignal(name):Connect(clear)
	end

	local remote = Remotes.get("Spotted") :: RemoteEvent
	remote.OnClientEvent:Connect(function(now: boolean)
		if now and not spotted and sound and os.clock() - soundedAt > QUIET_TIME then
			soundedAt = os.clock()
			sound.TimePosition = 0
			sound:Play()
		end
		spotted = now
	end)

	RunService.PreRender:Connect(function(delta: number)
		local step = if spotted then delta / FADE_IN else -delta / FADE_OUT
		local amount = math.clamp(SpottedView.amount + step, 0, 1)
		SpottedView.amount = amount
		gui.Enabled = amount > 0
		if amount > 0 then
			for _, edge in edges do
				edge.BackgroundTransparency = 1 - amount * (1 - EDGE_TRANSPARENCY)
			end
			lid.Transparency = 1 - amount
			pupil.BackgroundTransparency = 1 - amount
		end
	end)
end

return SpottedView
