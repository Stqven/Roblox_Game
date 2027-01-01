-- The task of returning a lost item: pick it up, read its number and put it in the locker with the
-- same number. TaskService decides who may do what and when; this makes the items and compares the
-- numbers.
--
-- The item's number and symbol are only in the clue, which TaskService sends to Students. Nothing
-- that the Chaser's client also gets, such as the model or a prompt, may carry them.
--
-- An item whose carrier is grabbed, leaves, loses their character or falls out of the map is set down
-- where they last stood on a floor, with the same number. TaskService sees that and builds the task again.
--
-- A wrong delivery is a mistake, sent once as TaskMistake to NoiseService. Letting go early is not.
--
-- In Studio, LostItems = false on Workspace leaves this task out, for tests that count tasks.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ReachCheck = require(script.Parent.Parent.ReachCheck)
local NoiseService = require(script.Parent.NoiseService)
local PlayerState = require(script.Parent.PlayerState)
local TaskService = require(script.Parent.TaskService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LostItem = require(ReplicatedStorage.Shared.LostItem)

local LostItemService = {}

local PICK_UP, PUT_AWAY = "Pick up", "Put away"
local PLATE_LOW, PLATE_HIGH = 4, 5 -- studs above the floor a plate must be between
local PLATE_REACH = 2 -- studs from a locker's point to its plate
local FLOOR_SEARCH = 10 -- studs below a task spot
local FLOOR_SLACK = 0.5 -- studs under the feet that still count as standing
-- Where the hand holds it: below the hand, front forward.
local IN_HAND = CFrame.new(0, -0.6, -0.1)

type Locker = { part: BasePart, number: number, symbol: string }
type Item = {
	kind: string,
	locker: Locker,
	turn: number, -- radians it is turned as it stands
	floor: Vector3, -- where it stands, or where it will if it is dropped now
	carrier: Player?,
	model: Model?,
}

-- This round's items, by task id. They outlast the task's own data when it is built again.
local items: { [number]: Item } = {}
local preparedRound = 0
local lockers: { Locker } = {}
-- Lockers not given out yet, so that two items share one only when there are too few.
local unused: { Locker } = {}
local random = Random.new()

-- The floor or table right under a point.
local function floorUnder(point: Vector3, search: number): Vector3?
	local solid = {}
	for _, name in { "Map", "Baseplate" } do
		local found = Workspace:FindFirstChild(name)
		if found then
			table.insert(solid, found)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = solid
	local hit = Workspace:Raycast(point, Vector3.new(0, -search, 0), params)
	return if hit then hit.Position else nil
end

-- The plate that shows a locker's number and symbol, if it is where a player can read it.
local function hasPlate(part: BasePart, text: string, floor: number): boolean
	for _, plate in CollectionService:GetTagged("LockerPlate") do
		if not plate:IsA("BasePart") or not plate:IsDescendantOf(Workspace) or plate.Transparency >= 1 then
			continue
		end
		local label = plate:FindFirstChildWhichIsA("TextLabel", true)
		local low, high = plate.Position.Y - plate.Size.Y / 2 - floor, plate.Position.Y + plate.Size.Y / 2 - floor
		local flat = (plate.Position - part.Position) * Vector3.new(1, 0, 1)
		if
			label
			and label.Text == text
			and low >= PLATE_LOW - 0.01
			and high <= PLATE_HIGH + 0.01
			and flat.Magnitude <= PLATE_REACH
		then
			return true
		end
	end
	return false
end

-- By name, because GetTagged gives no fixed order.
local function taggedParts(tag: string): { BasePart }
	local found: { BasePart } = {}
	for _, part in CollectionService:GetTagged(tag) do
		if part:IsA("BasePart") and part:IsDescendantOf(Workspace) then
			table.insert(found, part)
		end
	end
	table.sort(found, function(a: BasePart, b: BasePart)
		return a.Name < b.Name
	end)
	return found
end

local function floorPoint(part: BasePart): Vector3
	return part.Position - Vector3.new(0, part.Size.Y / 2, 0)
end

-- The walk that comes by the most starts. The others are cut off, which is a fault in the map: they are
-- left out with a warning, so that one bad start doesn't take the task away from everyone.
local function walkFromStarts(starts: { BasePart }): ReachCheck.Reach
	local best: ReachCheck.Reach = {}
	local bestStarts: { [BasePart]: boolean } = {}
	local most = 0
	local walked: { [BasePart]: boolean } = {}
	for _, start in starts do
		if walked[start] then
			continue
		end
		local reach = ReachCheck.from(floorPoint(start))
		local joined: { [BasePart]: boolean } = { [start] = true }
		local count = 1
		for _, other in starts do
			if other ~= start and ReachCheck.includes(reach, floorPoint(other)) then
				joined[other] = true
				count += 1
			end
		end
		for other in joined do
			walked[other] = true
		end
		if count > most then
			best, bestStarts, most = reach, joined, count
		end
	end
	for _, start in starts do
		if not bestStarts[start] then
			warn(`Lost items: {start.Name} is cut off from the other starts, so it is left out`)
		end
	end
	return best
end

-- The lockers an item may belong to: numbered, with a readable plate, and reached on foot from the
-- places where Students start.
function LostItemService.findLockers(): { Locker }
	local found: { Locker } = {}
	local starts = taggedParts("StudentSpawn")
	if #starts == 0 then
		warn("Lost items: there is no StudentSpawn to walk from")
		return found
	end
	local floor = floorPoint(starts[1]).Y
	local reach = walkFromStarts(starts)
	local seen: { [number]: boolean } = {}
	for _, part in taggedParts("Locker") do
		local number, symbol = part:GetAttribute("Number"), part:GetAttribute("Symbol")
		local problem: string? = nil
		if type(number) ~= "number" or type(symbol) ~= "string" or symbol == "" then
			problem = "has no number or symbol"
		elseif seen[number] then
			problem = `has the number {number} of another locker`
		elseif not hasPlate(part, `{number} {symbol}`, floor) then
			problem = "has no plate at eye level"
		elseif not ReachCheck.isNear(reach, part.Position, GameConfig.Tasks.PromptDistance) then
			problem = "can't be reached"
		end
		if problem then
			warn(`Lost items: {part.Name} {problem}, so is not used`)
		else
			seen[number :: number] = true
			table.insert(found, { part = part, number = number :: number, symbol = symbol :: string })
		end
	end
	return found
end

local function prepare(roundId: number)
	preparedRound = roundId
	table.clear(items)
	table.clear(unused)
	lockers = LostItemService.findLockers()
end

local function takeLocker(): Locker?
	if #unused == 0 then
		unused = table.clone(lockers)
		random:Shuffle(unused)
	end
	return table.remove(unused)
end

local function newItem(task: TaskService.Task): Item?
	local locker = takeLocker()
	if not locker then
		return nil
	end
	local spot = task.spot
	return {
		kind = LostItem.kinds[random:NextInteger(1, #LostItem.kinds)],
		locker = locker,
		turn = random:NextNumber(0, 2 * math.pi),
		floor = floorUnder(spot.Position, FLOOR_SEARCH) or spot.Position - Vector3.new(0, spot.Size.Y / 2, 0),
		carrier = nil,
		model = nil,
	}
end

-- Stands the item on its floor point. Also after a drop, when the task is built again.
local function setup(task: TaskService.Task)
	if task.roundId ~= preparedRound then
		prepare(task.roundId)
	end
	local item = items[task.id] or newItem(task)
	if not item then
		-- With no prompt, TaskService leaves the task out.
		warn("Lost items: no locker can be used")
		return
	end
	items[task.id] = item
	task.clue = { number = item.locker.number, symbol = item.locker.symbol }

	local model = LostItem.build(item.kind)
	model:SetAttribute("Kind", item.kind)
	local at = item.floor + Vector3.new(0, LostItem.SIZE.Y / 2, 0)
	model:PivotTo(CFrame.new(at) * CFrame.Angles(0, item.turn, 0))
	model.Parent = task.folder
	item.model = model
	task.place = at
	local body = model.PrimaryPart :: BasePart
	task.addPrompt(body, PICK_UP, GameConfig.Tasks.PickupHold).ObjectText = item.kind
end

local function handOf(character: Model): BasePart?
	for _, name in { "RightHand", "Right Arm", "HumanoidRootPart" } do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return nil
end

local function pickUp(task: TaskService.Task, item: Item, player: Player): TaskService.Result
	local character = player.Character
	local hand = character and handOf(character)
	local model = item.model
	local body = model and model.PrimaryPart
	if not hand or not model or not body then
		return "Ignored"
	end
	item.carrier = player
	local prompt = body:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Enabled = false
	end

	model:PivotTo(hand.CFrame * IN_HAND)
	local weld = Instance.new("Weld")
	weld.Name = "InHand"
	weld.Part0 = hand
	weld.Part1 = body
	weld.C0 = IN_HAND
	weld.Parent = body
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
		end
	end

	-- Every locker, so that the prompts don't give the right one away.
	task.folder:SetAttribute("Carrier", player.UserId)
	for _, locker in lockers do
		task.addPrompt(locker.part, PUT_AWAY, GameConfig.Tasks.LockerHold):SetAttribute("OnlyFor", player.UserId)
	end
	return "Progress"
end

local function interact(task: TaskService.Task, player: Player, part: BasePart): TaskService.Result
	local item = items[task.id]
	if not item then
		return "Ignored"
	end
	if not item.carrier then
		return pickUp(task, item, player)
	end
	local number = part:GetAttribute("Number")
	if item.carrier ~= player or type(number) ~= "number" then
		return "Ignored"
	end
	return if number == item.locker.number then "Complete" else "Mistake"
end

local function livingRoot(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- TaskService calls this once for each wrong delivery.
local function mistake(_task: TaskService.Task, player: Player)
	local root = livingRoot(player)
	if root then
		NoiseService:Emit("TaskMistake", root.Position, player)
	end
end

-- Takes the item out of the carrier's hands. Its floor point stays, for setup.
local function letGo(task: TaskService.Task)
	local item = items[task.id]
	task.folder:SetAttribute("Carrier", nil)
	if not item then
		return
	end
	item.carrier = nil
	local model = item.model
	if model then
		item.model = nil
		model:Destroy()
	end
end

-- Remembers where each carrier last stood on a floor. In the air, that is where they jumped from.
local function followCarriers()
	for _, item in items do
		local carrier = item.carrier
		local root = carrier and PlayerState.getStatus(carrier) == "Alive" and livingRoot(carrier)
		if not root then
			continue
		end
		local humanoid = (root.Parent :: Instance):FindFirstChildOfClass("Humanoid")
		-- An R6 character has no HipHeight: its legs are 2 studs.
		local legs = if humanoid and humanoid.RigType == Enum.HumanoidRigType.R15 then humanoid.HipHeight else 2
		local floor = floorUnder(root.Position, root.Size.Y / 2 + legs + FLOOR_SLACK)
		if floor then
			item.floor = floor
		end
	end
end

function LostItemService.start()
	if RunService:IsStudio() and Workspace:GetAttribute("LostItems") == false then
		return
	end
	TaskService.registerType({
		name = "LostItem",
		spotTag = "TaskSpot",
		carried = true,
		setup = setup,
		interact = interact,
		mistake = mistake,
		complete = letGo,
		cleanup = letGo,
	})
	RunService.Heartbeat:Connect(followCarriers)
end

return LostItemService
