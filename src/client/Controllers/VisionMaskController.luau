-- Darkens the living Chaser's view, leaving a round, soft-edged opening in the middle. In Noise it is as
-- wide as what the server lets her see, and in Tunnel wider, so that she can find her way: she sees
-- more than she can spot. The server's angle is level only, so above and below the opening she can
-- spot what the dark hides. It only draws: the server sets VisionState on her Player,
-- and nothing here changes what she is told or the camera's field of view.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Vision = require(ReplicatedStorage.Shared.Vision)
local VisionMask = require(script.Parent.Parent.VisionMask)

local VisionMaskController = {}

-- px the dark runs past the screen, so rounding never leaves a bright line at an edge.
local OVERLAP = 4
-- Where along the gradient the black starts. At the very end, the last bit of the fade would carry on
-- outwards and let bright things show through.
local BLACK_FROM = 0.8

local function run()
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "VisionMask"
	gui.ResetOnSpawn = false
	-- The whole screen, cutouts included: the camera draws there too.
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.None
	-- Under every other game gui, so the mask never dims the HUD or the mark of a noise.
	gui.DisplayOrder = -2
	gui.Enabled = false
	local dark = Instance.new("Frame")
	dark.Name = "Dark"
	dark.BackgroundColor3 = Color3.new(0, 0, 0)
	dark.BorderSizePixel = 0
	dark.Active = false
	dark.Position = UDim2.fromOffset(-OVERLAP, -OVERLAP)
	dark.Size = UDim2.new(1, OVERLAP * 2, 1, OVERLAP * 2)
	-- Clear in the middle and black from the end of the gradient outwards.
	local opening = Instance.new("UIGradient")
	opening.Type = Enum.GradientType.Radial
	opening.TileMode = Enum.GradientTileMode.Clamp
	opening.Parent = dark
	dark.Parent = gui
	gui.Parent = playerGui

	-- The last size and rounded edges written.
	local drawn: { number } = {}
	local function draw(width: number, height: number, inner: number, outer: number)
		local edges = { width, height, math.round(inner), math.max(math.round(outer), 1) }
		local same = true
		for index, value in edges do
			same = same and drawn[index] == value
		end
		if same then
			return
		end
		drawn = edges

		-- A radial gradient ends at a quarter of the frame's width and height together, times Scale.
		opening.Scale = edges[4] / BLACK_FROM / ((width + height + OVERLAP * 4) / 4)
		opening.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(math.clamp(edges[3] / edges[4], 0.001, 0.999) * BLACK_FROM, 1),
			NumberSequenceKeypoint.new(BLACK_FROM, 0),
			NumberSequenceKeypoint.new(1, 0),
		})
	end

	-- She counts as in the round before her character for it has loaded, so the mask waits for one
	-- that SpawnService has placed for this round. Until then she still stands in the lobby.
	local round = ReplicatedStorage:WaitForChild("RoundState")
	local placed = false
	local function isInAndPlaced(): boolean
		local roundId = round:GetAttribute("RoundId")
		local character = player.Character
		if player:GetAttribute("Role") ~= "Chaser" or player:GetAttribute("Status") ~= "Alive" then
			placed = false
		elseif character and roundId ~= nil and character:GetAttribute("SpawnRound") == roundId then
			placed = true
		end
		-- Remembered while she is in, so that neither a new character later in the round nor Results,
		-- when RoundId is 0 again, uncovers her view.
		return placed
	end

	-- The state being shown, or nil while the mask is off.
	local shown: string? = nil
	local angle = 0
	local from = 0
	local elapsed = 0

	RunService.PreRender:Connect(function(deltaTime: number)
		local camera = Workspace.CurrentCamera
		if not isInAndPlaced() or not camera then
			shown = nil
			gui.Enabled = false
			return
		end
		-- The gui's own size, not the camera's ViewportSize, which may leave out the cutouts.
		local size = gui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end

		local value = player:GetAttribute("VisionState")
		local state = if Vision.isState(value) then value :: string else "Tunnel"
		local fieldOfView = camera.FieldOfView
		local edgeFade = GameConfig.Vision.EdgeFade
		-- Worked out every frame, so that a resized screen stays right.
		local target = if state == "Full"
			then VisionMask.openAngle(size.X, size.Y, fieldOfView, edgeFade)
			elseif state == "Tunnel" then GameConfig.Vision.MaskTunnelAngle / 2
			else Vision.shape(state :: any).angle / 2

		if not shown then
			-- Turning on is immediate: there is nothing to ease from.
			from, elapsed = target, GameConfig.Vision.ChangeTime
		elseif shown ~= state then
			-- From wherever the edges are now, which may be part way through another change.
			from, elapsed = angle, 0
		else
			elapsed += deltaTime
		end
		shown = state
		angle = VisionMask.ease(from, target, elapsed, GameConfig.Vision.ChangeTime)

		if state == "Full" and elapsed >= GameConfig.Vision.ChangeTime then
			gui.Enabled = false
			return
		end
		local inner, outer = VisionMask.edges(size.Y, fieldOfView, angle, edgeFade)
		draw(size.X, size.Y, inner, outer)
		gui.Enabled = true
	end)
end

function VisionMaskController.start()
	task.spawn(run)
end

return VisionMaskController
