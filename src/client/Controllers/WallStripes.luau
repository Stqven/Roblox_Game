-- A stripe at eye height on every wall that can be run on, so that it is seen early. Drawn on each
-- client, round every part tagged WallRunnable, as they stream in. The stripes touch nothing.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local WallFinder = require(ReplicatedStorage.Shared.Movement.WallFinder)

local WallStripes = {}

WallStripes.FOLDER = "WallStripes"

local COLOUR = Color3.fromRGB(240, 228, 66) -- TEMPORARY
local HEIGHT = 0.3 -- studs
local PROUD = 0.07 -- studs out from the wall, further than the school's colour bands

local stripes: { [Instance]: BasePart } = {}
local folder: Folder

-- Only a block has faces that a band can wrap. The part's bottom is taken to be the floor.
local function add(wall: Instance)
	if stripes[wall] or not wall:IsA("Part") or wall.Shape ~= Enum.PartType.Block then
		return
	end
	local eye = GameConfig.View.StandEyeHeight
	if wall.Size.Y < eye + HEIGHT / 2 then
		return
	end
	local stripe = Instance.new("Part")
	stripe.Name = wall.Name
	stripe.Anchored = true
	stripe.CanCollide = false
	stripe.CanQuery = false
	stripe.CanTouch = false
	stripe.CastShadow = false
	stripe.Color = COLOUR
	stripe.Material = Enum.Material.SmoothPlastic
	stripe.Size = Vector3.new(wall.Size.X + PROUD * 2, HEIGHT, wall.Size.Z + PROUD * 2)
	stripe.CFrame = wall.CFrame * CFrame.new(0, eye - wall.Size.Y / 2, 0)
	stripe.Parent = folder
	stripes[wall] = stripe
end

local function remove(wall: Instance)
	local stripe = stripes[wall]
	if stripe then
		stripe:Destroy()
		stripes[wall] = nil
	end
end

function WallStripes.start()
	folder = Instance.new("Folder")
	folder.Name = WallStripes.FOLDER
	folder.Parent = Workspace
	CollectionService:GetInstanceAddedSignal(WallFinder.TAG):Connect(add)
	CollectionService:GetInstanceRemovedSignal(WallFinder.TAG):Connect(remove)
	for _, wall in CollectionService:GetTagged(WallFinder.TAG) do
		add(wall)
	end
end

return WallStripes
