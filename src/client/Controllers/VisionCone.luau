-- Shows everyone but the Chaser where she looks: one solid see-through cone from her eyes down to the
-- floor, with bright edges. Its angle and range come from Shared/Vision, which the server spots
-- Students with, so standing outside it is safe. Walls cut it short. It decides nothing.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ConeShape = require(script.Parent.Parent.ConeShape)
local ViewController = require(script.Parent.ViewController)
local Vision = require(ReplicatedStorage.Shared.Vision)
local LowBody = require(ReplicatedStorage.Shared.Movement.LowBody)

local VisionCone = {}

local EYES = 6.9 -- studs above the floor, on the figure that ChaserLook draws
local ABOVE_FLOOR = 0.08 -- studs
local FLOOR_FILL, AIR_FILL, SIDE_FILL = 0.8, 0.86, 0.78 -- transparency
local EDGE, EYE_EDGE = 0.16, 0.12 -- studs thick
local THIN = 0.001 -- studs
local FLOOR_SEARCH = 40 -- studs below her line of sight

type Colours = { fill: Color3, edge: Color3 }
-- By vision state. A wider edge goes with each colour, for players who can't tell them apart.
local COLOURS: { [string]: Colours } = {
	Tunnel = { fill = Color3.fromRGB(214, 180, 96), edge = Color3.fromRGB(255, 226, 140) },
	Noise = { fill = Color3.fromRGB(214, 128, 60), edge = Color3.fromRGB(255, 170, 90) },
	Full = { fill = Color3.fromRGB(200, 60, 50), edge = Color3.fromRGB(255, 110, 90) },
}
local EDGE_SCALE: { [string]: number } = { Tunnel = 1, Noise = 1.6, Full = 2.4 }

local folder: Folder? = nil
local wedges: { WedgePart } = {}
local edges: { Part } = {}
local usedWedges, usedEdges = 0, 0
local rayParams: RaycastParams? = nil
-- Characters that are no player's, given a cone by add.
local standIns: { [Model]: boolean } = {}
local rayMap: Instance?, rayWindows: Instance?, rayTables: Instance?, rayBaseplate: Instance? = nil, nil, nil, nil
local raySlopes: Instance? = nil
local floorParams = RaycastParams.new()

local function dress(part: BasePart, name: string)
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Parent = folder
end

local function wedge(size: Vector3, frame: CFrame, transparency: number, colour: Color3)
	usedWedges += 1
	local part = wedges[usedWedges]
	if not part then
		part = Instance.new("WedgePart")
		dress(part, "Fill")
		wedges[usedWedges] = part
	end
	part.Size = size
	part.CFrame = frame
	part.Transparency = transparency
	part.Color = colour
end

-- A flat triangle, from two wedges back to back.
local function triangle(a: Vector3, b: Vector3, c: Vector3, transparency: number, colour: Color3)
	local ab, ac, bc = (b - a).Magnitude, (c - a).Magnitude, (c - b).Magnitude
	-- a ends up facing the longest side.
	if ab > ac and ab > bc then
		a, c = c, a
	elseif ac > bc then
		a, b = b, a
	end
	local across = (c - a):Cross(b - a)
	if across.Magnitude < 0.001 then
		return
	end
	local right = across.Unit
	local back = (c - b).Unit
	local up = back:Cross(right).Unit
	local height = math.abs((b - a):Dot(up))
	wedge(
		Vector3.new(THIN, height, math.abs((b - a):Dot(back))),
		CFrame.fromMatrix((a + b) / 2, right, up, back),
		transparency,
		colour
	)
	wedge(
		Vector3.new(THIN, height, math.abs((c - a):Dot(back))),
		CFrame.fromMatrix((a + c) / 2, -right, up, -back),
		transparency,
		colour
	)
end

local function line(a: Vector3, b: Vector3, thickness: number, colour: Color3)
	local length = (b - a).Magnitude
	if length < 0.02 then
		return
	end
	usedEdges += 1
	local part = edges[usedEdges]
	if not part then
		part = Instance.new("Part")
		dress(part, "Edge")
		edges[usedEdges] = part
	end
	part.Size = Vector3.new(thickness, thickness, length)
	part.CFrame = CFrame.lookAt((a + b) / 2, b)
	part.Transparency = 0
	part.Color = colour
end

-- The same walls the server checks sight against. Glass doesn't block it. The map, its windows and the
-- ground can each arrive late, so the lists are made again when one does.
local function wallParams(): RaycastParams?
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	local windows = map:FindFirstChild("Windows")
	local tables = map:FindFirstChild("Tables")
	local slopes = map:FindFirstChild("Slopes")
	-- The ground floor of the school is the Baseplate, outside the map.
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if
		not rayParams
		or rayMap ~= map
		or rayWindows ~= windows
		or rayTables ~= tables
		or raySlopes ~= slopes
		or rayBaseplate ~= baseplate
	then
		local params = RaycastParams.new()
		params.IncludeInstances = { map }
		params.ExcludeInstances = if windows then { windows } else {}
		floorParams.IncludeInstances = if baseplate then { map, baseplate } else { map }
		-- The cone runs on under a table, also when she stands on one. On stairs it lies on the steps that
		-- are seen, not on the slope over them, which would need a strip for every few hundredths of a stud.
		local notFloor = {}
		for _, model in { windows, tables, slopes } do
			table.insert(notFloor, model)
		end
		floorParams.ExcludeInstances = notFloor
		raySlopes = slopes
		rayParams, rayMap, rayWindows, rayTables, rayBaseplate = params, map, windows, tables, baseplate
	end
	return rayParams
end

local function draw(character: Model, value: any)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local params = wallParams()
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 or not params then
		return
	end
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.01 then
		return
	end
	local state = if Vision.isState(value) then value :: any else "Tunnel"
	local shape = Vision.shape(state)
	local colours, scale = COLOURS[state], EDGE_SCALE[state]

	local feet = ViewController.floorHeight(humanoid, root)
	-- Sight is checked from here, whatever the height of the figure's eyes.
	local from = Vector3.new(root.Position.X, feet + LowBody.eyeHeight(character), root.Position.Z)
	-- Lying low, the figure's eyes come down to about there.
	local eyes = if LowBody.isLow(character) then from else Vector3.new(from.X, feet + EYES, from.Z)
	local points = ConeShape.outline(from, look.Unit, shape.angle, shape.range, function(direction)
		local hit = Workspace:Raycast(from, direction * shape.range, params)
		if hit then
			return hit.Distance, hit.Normal
		end
		return nil, nil
	end)

	-- The real floor below a line of sight, so that the cone lies on it during a jump, and on the gym
	-- floor when she looks out from the gallery.
	local function floorsTo(point: Vector3): { ConeShape.Band }
		local reach = point - from
		local along = if reach.Magnitude > 0.01 then reach.Unit else look.Unit
		return ConeShape.floors(math.max(reach.Magnitude, 0.01), function(distance)
			local below = Workspace:Raycast(from + along * distance, Vector3.new(0, -FLOOR_SEARCH, 0), floorParams)
			return (if below then below.Position.Y else feet) + ABOVE_FLOOR
		end)
	end
	-- The point this part of the way to an end, on a floor.
	local function onFloor(point: Vector3, part: number, height: number): Vector3
		local at = from:Lerp(point, part)
		return Vector3.new(at.X, height, at.Z)
	end

	for index = 2, #points do
		local a, b = points[index - 1], points[index]
		local bands = floorsTo((a + b) / 2)
		for _, band in bands do
			local farA, farB = onFloor(a, band.to, band.height), onFloor(b, band.to, band.height)
			local nearA = onFloor(a, band.from, band.height)
			triangle(nearA, farA, farB, FLOOR_FILL, colours.fill)
			if band.from > 0 then
				triangle(nearA, onFloor(b, band.from, band.height), farB, FLOOR_FILL, colours.fill)
			end
		end
		local last = bands[#bands].height
		local endA, endB = onFloor(a, 1, last), onFloor(b, 1, last)
		triangle(eyes, endA, endB, AIR_FILL, colours.fill)
		line(endA, endB, EDGE * scale, colours.edge)
	end
	for _, point in { points[1], points[#points] } do
		local bands = floorsTo(point)
		local before: Vector3? = nil
		for _, band in bands do
			local near, far = onFloor(point, band.from, band.height), onFloor(point, band.to, band.height)
			if before then
				triangle(eyes, before, near, SIDE_FILL, colours.fill)
			end
			triangle(eyes, near, far, SIDE_FILL, colours.fill)
			line(near, far, EDGE * scale, colours.edge)
			before = far
		end
		line(eyes, onFloor(point, 1, bands[#bands].height), EYE_EDGE * scale, colours.edge)
	end
end

local function update()
	usedWedges, usedEdges = 0, 0
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if
			player ~= Players.LocalPlayer
			and player:GetAttribute("Role") == "Chaser"
			and player:GetAttribute("Status") == "Alive"
			and character
			and character:IsDescendantOf(Workspace)
		then
			draw(character, player:GetAttribute("VisionState"))
		end
	end
	for character in standIns do
		if character:IsDescendantOf(Workspace) then
			draw(character, "Tunnel")
		else
			standIns[character] = nil
		end
	end
	for index = usedWedges + 1, #wedges do
		wedges[index].Transparency = 1
	end
	for index = usedEdges + 1, #edges do
		edges[index].Transparency = 1
	end
end

-- Gives a cone to a character that is no player's, like ChaserLook.add.
function VisionCone.add(character: Model)
	standIns[character] = true
end

function VisionCone.start()
	local made = Instance.new("Folder")
	made.Name = "VisionCone"
	made.Parent = Workspace
	folder = made
	-- With the figure it comes from.
	RunService:BindToRenderStep("VisionCone", Enum.RenderPriority.Camera.Value + 2, update)
end

return VisionCone
