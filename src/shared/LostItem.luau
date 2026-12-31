-- The look of the school items that Students return. The server places and carries them, and the
-- carrier's own screen builds a second one to hold in view. A model never says its number: that is
-- sent to Students only, and their own screens write it on.
local LostItem = {}

-- Every item fills this box, with its front towards -Z. Body is the box itself.
LostItem.SIZE = Vector3.new(1.2, 1.2, 0.4) -- studs

type Piece = { size: Vector3, at: Vector3, colour: Color3, material: Enum.Material }

-- The front of every item but its blank card.
local BACK = 0.02 -- studs from the middle of the box
local DEPTH = 0.36 -- studs

local function piece(width: number, height: number, y: number, colour: Color3, material: Enum.Material): Piece
	return {
		size = Vector3.new(width, height, DEPTH),
		at = Vector3.new(0, y, BACK),
		colour = colour,
		material = material,
	}
end

local KINDS: { [string]: { Piece } } = {
	Binder = {
		piece(1.2, 1.2, 0, Color3.fromRGB(70, 92, 120), Enum.Material.SmoothPlastic),
	},
	Lunchbox = {
		piece(1.2, 1, -0.1, Color3.fromRGB(122, 74, 58), Enum.Material.Metal),
		piece(0.5, 0.2, 0.5, Color3.fromRGB(60, 60, 60), Enum.Material.Metal),
	},
	["Gym bag"] = {
		piece(1.2, 1.05, -0.075, Color3.fromRGB(74, 90, 66), Enum.Material.Fabric),
		piece(0.8, 0.15, 0.525, Color3.fromRGB(45, 45, 45), Enum.Material.Fabric),
	},
	Notebook = {
		piece(1.14, 1.2, 0.0, Color3.fromRGB(150, 130, 84), Enum.Material.SmoothPlastic),
	},
}

LostItem.kinds = {} :: { string }
for kind in KINDS do
	table.insert(LostItem.kinds, kind)
end
table.sort(LostItem.kinds)

local function newPart(name: string, size: Vector3, frame: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = frame
	part.Anchored = true
	-- It must never be in anyone's way, nor in the way of a grab, a view or a prompt.
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	part.CastShadow = false
	return part
end

-- Part of the model, joined to its body.
function LostItem.addPart(model: Model, name: string, size: Vector3, offset: CFrame): Part
	local body = model.PrimaryPart :: BasePart
	local part = newPart(name, size, body.CFrame * offset)
	local weld = Instance.new("Weld")
	weld.Part0 = body
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	part.Parent = model
	return part
end

-- An anchored item at the origin, with a blank card named Tag on its front.
function LostItem.build(kind: string): Model
	local model = Instance.new("Model")
	model.Name = "Item"
	local body = newPart("Body", LostItem.SIZE, CFrame.identity)
	body.Transparency = 1
	body.Parent = model
	model.PrimaryPart = body
	for index, look in KINDS[kind] do
		local part = LostItem.addPart(model, `Piece{index}`, look.size, CFrame.new(look.at))
		part.Color = look.colour
		part.Material = look.material
	end
	local front = -LostItem.SIZE.Z / 2 + 0.02
	local tag = LostItem.addPart(model, "Tag", Vector3.new(1.1, 0.62, 0.04), CFrame.new(0, 0.18, front))
	tag.Color = Color3.fromRGB(245, 245, 240)
	return model
end

return LostItem
