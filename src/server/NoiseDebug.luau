-- Studio only: draws each noise that counts, while the NoiseDebug attribute on Workspace is true. A ball
-- shows where it was, a disc how far it carries, and a label its kind and radius. Everyone sees it.
-- In a published game start does nothing, so nothing listens and nothing can turn it on.
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local NoiseService = require(script.Parent.Services.NoiseService)

local NoiseDebug = {}

local SHOWN_TIME = 4 -- s
local COLOURS: { [string]: Color3 } = {
	TaskMistake = Color3.fromRGB(255, 190, 60),
	StudentCrash = Color3.fromRGB(255, 90, 80),
	StayingDown = Color3.fromRGB(90, 170, 255),
	HardFall = Color3.fromRGB(200, 110, 255),
}

local function newPart(name: string, shape: Enum.PartType, size: Vector3, transparency: number, colour: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.Transparency = transparency
	part.Color = colour
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

local function draw(folder: Folder, noise: NoiseService.Made)
	local colour = COLOURS[noise.kind]
	local model = Instance.new("Model")
	model.Name = `{noise.id} {noise.kind}`

	local place = newPart("Place", Enum.PartType.Ball, Vector3.one, 0, colour)
	place.Position = noise.position
	place.Parent = model
	-- A cylinder's round faces point along X.
	local reach =
		newPart("Reach", Enum.PartType.Cylinder, Vector3.new(0.1, noise.radius * 2, noise.radius * 2), 0.8, colour)
	reach.CFrame = CFrame.new(noise.position) * CFrame.Angles(0, 0, math.rad(90))
	reach.Parent = model

	local board = Instance.new("BillboardGui")
	board.Name = "Label"
	board.AlwaysOnTop = true
	board.Size = UDim2.fromOffset(240, 32)
	board.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = `{noise.kind}, {noise.radius} studs`
	text.TextColor3 = colour
	text.TextStrokeTransparency = 0
	text.TextSize = 20
	text.Parent = board
	board.Parent = place

	model.Parent = folder
	task.delay(SHOWN_TIME, model.Destroy, model)
end

function NoiseDebug.start()
	if not RunService:IsStudio() then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "NoiseDebug"
	folder.Parent = Workspace
	NoiseService.onEmitted(function(noise)
		if Workspace:GetAttribute("NoiseDebug") == true then
			draw(folder, noise)
		end
	end)
end

return NoiseDebug
