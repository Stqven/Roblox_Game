-- The minimap, for Students: the school from above with north up, the player's own arrow and the
-- Chaser. While a Student sees her the server sends where she is, and she is drawn there as an icon.
-- After that there is only a ? at the last place sent, with the seconds since. It has no rules: who
-- sees her is for the server.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)
local SchoolMap = require(script.Parent.Parent.SchoolMap)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local MinimapController = {}

-- TEMPORARY: the same states as the task count.
local SHOWN_IN: { [string]: boolean } = { Preparing = true, Playing = true, Results = true }

-- Sizes as parts of the map's height, with the least in px for a phone.
local ICON_SIZE, ICON_MIN = 0.07, 7
local ARROW_SIZE, ARROW_MIN = 0.09, 9
local TEXT_SIZE, TEXT_MIN = 0.07, 14
-- How many times its text size the longest seconds text is wide.
local SECONDS_LENGTH = 3.5

local BACKING = Color3.fromRGB(25, 25, 30)
local HALL = Color3.fromRGB(205, 205, 198)
local ROOM = Color3.fromRGB(160, 160, 168)
local SOLID = Color3.fromRGB(70, 70, 76)
local CHASER = Color3.fromRGB(200, 30, 30)
local SELF = Color3.fromRGB(0, 130, 230)

-- The newest thing the server said about her.
type Mark = { roundId: number, kind: "Seen" | "Hidden", x: number, z: number, lastSeenAt: number }

-- What is drawn of it. position is the x and z of the point she is marked at, and seconds is shown
-- only with the ?.
export type Shown = { visible: boolean, kind: string?, position: Vector2?, seconds: number? }

local mark: Mark? = nil
local shown: Shown = { visible = false }

-- Where a point of the school is on the map, from 0 to 1 across and down.
function MinimapController.place(x: number, z: number): Vector2
	local size = SchoolMap.high - SchoolMap.low
	return Vector2.new((x - SchoolMap.low.X) / size.X, (z - SchoolMap.low.Y) / size.Y)
end

-- For tests.
function MinimapController.shown(): Shown
	return table.clone(shown)
end

local function newFrame(name: string, parent: Instance, colour: Color3?, layer: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BorderSizePixel = 0
	frame.BackgroundTransparency = if colour then 0 else 1
	frame.BackgroundColor3 = colour or Color3.new()
	frame.ZIndex = layer
	frame.Parent = parent
	return frame
end

local function outline(frame: Frame, colour: Color3)
	local stroke = Instance.new("UIStroke")
	stroke.Color = colour
	stroke.Thickness = 1.5
	stroke.Parent = frame
end

-- A square of the map's height times size, centred on where it is put.
local function newSymbol(name: string, parent: Instance, size: number, least: number, colour: Color3?): Frame
	local frame = newFrame(name, parent, colour, 3)
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Size = UDim2.fromScale(size, size)
	frame.SizeConstraint = Enum.SizeConstraint.RelativeYY
	local limit = Instance.new("UISizeConstraint")
	limit.MinSize = Vector2.new(least, least)
	limit.Parent = frame
	frame.Visible = false
	return frame
end

local function newChip(name: string, parent: Instance): TextLabel
	local label = HudController.newLabel(name)
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.TextColor3 = Color3.fromRGB(255, 160, 150)
	label.ZIndex = 5
	-- Its own, and not only the map's: a label that is not in use must not count as showing.
	label.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = label
	label.Parent = parent
	return label
end

local function drawSchool(map: Frame)
	local size = SchoolMap.high - SchoolMap.low
	local layers = {
		{ name = "Hall", rects = SchoolMap.halls, colour = HALL, layer = 1 },
		{ name = "Room", rects = SchoolMap.rooms, colour = ROOM, layer = 1 },
		{ name = "Door", rects = SchoolMap.doors, colour = HALL, layer = 1 },
		{ name = "Solid", rects = SchoolMap.solids, colour = SOLID, layer = 2 },
	}
	for _, kind in layers do
		for _, rect in kind.rects do
			local frame = newFrame(kind.name, map, kind.colour, kind.layer)
			local corner = MinimapController.place(rect[1], rect[3])
			frame.Position = UDim2.fromScale(corner.X, corner.Y)
			frame.Size = UDim2.fromScale((rect[2] - rect[1]) / size.X, (rect[4] - rect[3]) / size.Y)
		end
	end
end

-- An arrowhead of two bars, pointing up until it is turned.
local function newArrow(map: Frame): Frame
	local arrow = newSymbol("Arrow", map, ARROW_SIZE, ARROW_MIN, nil)
	arrow.ZIndex = 4
	for _, side in { -1, 1 } do
		local bar = newFrame("Bar", arrow, SELF, 4)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		bar.Position = UDim2.fromScale(0.5 + side * 0.16, 0.5)
		bar.Size = UDim2.fromScale(0.28, 0.85)
		bar.Rotation = -side * 22
		outline(bar, Color3.new(0, 0, 0))
	end
	return arrow
end

local function listen()
	local remote = Remotes.get("Sighting") :: RemoteEvent
	remote.OnClientEvent:Connect(function(roundId: number, kind: string, a: number?, b: number?)
		local before = mark
		-- Round ids only count up.
		if before and roundId < before.roundId then
			return
		end
		if kind == "Seen" then
			mark = { roundId = roundId, kind = "Seen", x = a :: number, z = b :: number, lastSeenAt = 0 }
		elseif before and before.roundId == roundId then
			if kind == "Hidden" then
				before.kind = "Hidden"
				before.lastSeenAt = a :: number
			elseif kind == "Clear" then
				mark = nil
			end
		end
	end)
end

local function livingRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function run()
	local player = Players.LocalPlayer
	local hud = player:WaitForChild("PlayerGui"):WaitForChild("HUD") :: ScreenGui
	local slot = hud:WaitForChild("MinimapSlot") :: Frame
	local size = SchoolMap.high - SchoolMap.low

	local map = newFrame("Map", slot, BACKING, 1)
	map.BackgroundTransparency = 0.2
	map.AnchorPoint = Vector2.new(1, 0.5)
	map.Position = UDim2.fromScale(1, 0.5)
	map.Size = UDim2.fromScale(1, 1)
	map.Visible = false
	local shape = Instance.new("UIAspectRatioConstraint")
	shape.AspectRatio = size.X / size.Y
	shape.Parent = map
	drawSchool(map)

	local arrow = newArrow(map)
	-- A diamond, so that it differs from the arrow and the ? in shape too.
	local icon = newSymbol("Chaser", map, ICON_SIZE, ICON_MIN, CHASER)
	icon.Rotation = 45
	outline(icon, Color3.fromRGB(250, 240, 230))
	local lastSeen = newChip("LastSeen", map)
	lastSeen.Text = HudText.MapLastSeen
	local since = newChip("Seconds", map)

	local round = ReplicatedStorage:WaitForChild("RoundState")
	RunService.PreRender:Connect(function()
		local state = (round:GetAttribute("State") or "") :: string
		-- TEMPORARY: the Chaser and players in the lobby have no map.
		map.Visible = player:GetAttribute("Role") == "Student" and SHOWN_IN[state] == true

		-- A mark from another round, or after this one, is never drawn.
		local current = mark
		local drawn = if map.Visible
				and state == "Playing"
				and current
				and current.roundId == round:GetAttribute("RoundId")
			then current
			else nil
		local seen = drawn ~= nil and drawn.kind == "Seen"
		local hidden = drawn ~= nil and drawn.kind == "Hidden"
		icon.Visible = seen
		lastSeen.Visible = hidden
		since.Visible = hidden

		local seconds: number? = nil
		if drawn and seen then
			local at = MinimapController.place(drawn.x, drawn.z)
			icon.Position = UDim2.fromScale(at.X, at.Y)
		elseif drawn then
			local at = MinimapController.place(drawn.x, drawn.z)
			local count = math.max(0, math.floor(Workspace:GetServerTimeNow() - drawn.lastSeenAt))
			seconds = count

			local area = map.AbsoluteSize
			local textSize = math.max(TEXT_MIN, math.floor(area.Y * TEXT_SIZE))
			local height = HudController.lineHeight(textSize)
			local width = math.ceil(textSize * SECONDS_LENGTH)
			-- Kept inside the map's edge.
			local halfX = math.min(height / 2 / math.max(area.X, 1), 0.5)
			local halfY = math.min(height / 2 / math.max(area.Y, 1), 0.5)
			local centre = UDim2.fromScale(math.clamp(at.X, halfX, 1 - halfX), math.clamp(at.Y, halfY, 1 - halfY))
			lastSeen.TextSize = textSize
			lastSeen.Size = UDim2.fromOffset(height, height)
			lastSeen.Position = centre
			-- The seconds go on whichever side has room.
			local side = if at.X * area.X + height / 2 + width > area.X then -1 else 1
			since.TextSize = textSize
			since.Size = UDim2.fromOffset(width, height)
			since.Position = centre + UDim2.fromOffset(side * (height + width) / 2, 0)
			local text = string.gsub(HudText.MapSeconds, "{count}", tostring(count))
			since.Text = text
		end
		shown = {
			visible = map.Visible,
			kind = if drawn then drawn.kind else nil,
			position = if drawn then Vector2.new(drawn.x, drawn.z) else nil,
			seconds = seconds,
		}

		local root = livingRoot(player)
		local camera = Workspace.CurrentCamera
		local at = if root then MinimapController.place(root.Position.X, root.Position.Z) else nil
		-- A caught Student has no arrow, and neither has anyone outside the school.
		arrow.Visible = map.Visible
			and player:GetAttribute("Status") ~= "Spectating"
			and at ~= nil
			and at.X >= 0
			and at.X <= 1
			and at.Y >= 0
			and at.Y <= 1
		if arrow.Visible and at and camera then
			arrow.Position = UDim2.fromScale(at.X, at.Y)
			arrow.Rotation = -math.deg(Authority.yawOf(camera.CFrame))
		end
	end)
end

function MinimapController.start()
	task.spawn(listen)
	task.spawn(run)
end

return MinimapController
