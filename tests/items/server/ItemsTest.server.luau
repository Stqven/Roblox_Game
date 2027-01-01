-- Test only, built by items.project.json and never published. Returns lost items through the real
-- services and three real clients, and prints PASS or FAIL lines.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3)
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LostItem = require(ReplicatedStorage.Shared.LostItem)
local CrashState = require(ReplicatedStorage.Shared.Movement.CrashState)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local Server = ServerScriptService:WaitForChild("Server")
local ReachCheck = require(Server:WaitForChild("ReachCheck") :: ModuleScript) :: any
local Services = Server:WaitForChild("Services")
local LostItemService = require(Services:WaitForChild("LostItemService") :: ModuleScript) :: any
local NoiseService = require(Services:WaitForChild("NoiseService") :: ModuleScript) :: any
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local TaskService = require(Services:WaitForChild("TaskService") :: ModuleScript) :: any
local clientScripts = StarterPlayer:WaitForChild("StarterPlayerScripts"):WaitForChild("Client")
local PromptPlace = require(clientScripts:WaitForChild("PromptPlace") :: ModuleScript) :: any
local HeldItemPlace = require(clientScripts:WaitForChild("HeldItemPlace") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local LOCKERS = 22
local STAND_OFF = 2.8 -- studs from a locker's point, so 3 from the bank
local PICKUP, DELIVER = GameConfig.Tasks.PickupHold, GameConfig.Tasks.LockerHold

local passed, failed = 0, 0
local lockerTime = "locker check not timed"

local function say(text: string)
	print(`[ItemsTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

HoldBot.start()

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "ItemsTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "ItemsTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local raised: { { position: Vector3, player: Player, counted: boolean } } = {}
-- Every call, also one that comes too soon after another to count. tests/noise checks which count.
NoiseService.observer = function(kind: string, position: Vector3, player: Player, counted: boolean)
	if kind == "TaskMistake" then
		table.insert(raised, { position = position, player = player, counted = counted })
	end
end

local chaser: Player
local one: Player
local two: Player

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function waitFor(seconds: number, condition: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			return false
		end
		RunService.Heartbeat:Wait()
	end
	return true
end

local function waitState(state: string)
	if not waitFor(40, function()
		return RoundState.getState() == state
	end) then
		error(`Timed out waiting for {state}, state {RoundState.getState()}`)
	end
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

local function legs(player: Player): number
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	return humanoid.HipHeight + rootOf(player).Size.Y / 2
end

-- Stands a player on a floor point, held still, and lets it replicate.
local function stand(player: Player, floor: Vector3, free: boolean?)
	local root = rootOf(player)
	root.Anchored = true
	(player.Character :: Model):PivotTo(CFrame.new(floor + Vector3.new(0, legs(player), 0)))
	task.wait(0.25)
	root.Anchored = free ~= true
end

-- Stands a player there and waits until their own client agrees, before it is asked to press anything.
local function arrive(player: Player, floor: Vector3)
	stand(player, floor)
	local settled = waitFor(20, function()
		local seen = question(player, "where")
		return seen ~= nil and (seen - rootOf(player).Position).Magnitude < 0.5
	end)
	if not settled then
		check(`{player.Name} settles`, false, "the client never agreed where it is")
	end
end

type Entry = { id: number, folder: Folder, number: number }

local function bodyOf(entry: Entry): BasePart?
	local model = entry.folder:FindFirstChild("Item")
	return (model and model:FindFirstChild("Body")) :: BasePart?
end

local function floorOf(entry: Entry): Vector3
	return (bodyOf(entry) :: BasePart).Position - Vector3.new(0, LostItem.SIZE.Y / 2, 0)
end

local function carrierOf(entry: Entry): number?
	return entry.folder:GetAttribute("Carrier") :: number?
end

local lockers: { [number]: BasePart } = {}
for _, part in CollectionService:GetTagged("Locker") do
	lockers[part:GetAttribute("Number") :: number] = part :: BasePart
end

-- The floor point a player would deliver from, on the hall side of a locker. along is how far to one
-- side of it.
local function before(number: number, along: number?): Vector3
	local part = lockers[number]
	for _, plate: any in CollectionService:GetTagged("LockerPlate") do
		local apart = (part.Position - plate.Position) * Vector3.new(1, 0, 1)
		if apart.Magnitude < 2 then
			local out = apart.Unit
			return part.Position * Vector3.new(1, 0, 1) + out * STAND_OFF + out:Cross(Vector3.yAxis) * (along or 0)
		end
	end
	error(`Locker {number} has no plate`)
end

local function everyone()
	PlayerState.setRole(chaser, "Chaser")
	PlayerState.setRole(one, "Student")
	PlayerState.setRole(two, "Student")
end

-- Starts a round held in Playing. Returns its tasks, by the numbers a Student's client was sent.
local function begin(): { Entry }
	waitState("Waiting")
	Workspace:SetAttribute("RoundSpeed", 60)
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundSpeed", 1)
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	waitFor(30, function()
		for _, player in Players:GetPlayers() do
			local character = player.Character
			if not character or character:GetAttribute("SpawnRound") ~= RoundState.getId() then
				return false
			end
		end
		return true
	end)
	task.wait(1)
	local made = Workspace:WaitForChild("Tasks", 5) :: Folder
	local entries: { Entry } = {}
	local list = question(one, "clues").list
	for _, folder in made:GetChildren() do
		local place = list[folder.Name]
		if place and place.clue then
			table.insert(
				entries,
				{ id = tonumber(folder.Name) :: number, folder = folder :: Folder, number = place.clue.number }
			)
		end
	end
	table.sort(entries, function(a: Entry, b: Entry)
		return a.id < b.id
	end)
	if #entries < 4 then
		error(`Expected 4 items with a number, not {#entries}`)
	end
	return entries
end

local function finish()
	Workspace:SetAttribute("RoundSpeed", 60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

local function done(): number
	local count = RoundState.getTasks()
	return count
end

-- A whole hold at a part, by the server's own functions, as if the engine had sent it.
local function use(player: Player, entry: Entry, part: BasePart, seconds: number): boolean
	TaskService.tryHold(player, entry.id, part)
	task.wait(seconds)
	return TaskService.tryInteract(player, entry.id, part)
end

local function besideItem(player: Player, entry: Entry, side: number?)
	local body = bodyOf(entry) :: BasePart
	stand(player, Vector3.new(body.Position.X + 3 * (side or 1), 0, body.Position.Z))
end

local function pickUp(player: Player, entry: Entry): boolean
	besideItem(player, entry)
	return use(player, entry, bodyOf(entry) :: BasePart, PICKUP) and carrierOf(entry) == player.UserId
end

local function deliver(player: Player, entry: Entry, number: number): boolean
	stand(player, before(number))
	return use(player, entry, lockers[number], DELIVER)
end

local function wrongFor(entry: Entry): number
	for number in lockers do
		if number ~= entry.number then
			return number
		end
	end
	error("There is one locker")
end

-- Whether another Student takes an item and brings it home, with the number it always had.
local function rescued(player: Player, entry: Entry): (boolean, string)
	local clue = question(player, "clues").list[tostring(entry.id)].clue
	local same = clue ~= nil and clue.number == entry.number
	local took = pickUp(player, entry)
	local count = done()
	local home = deliver(player, entry, entry.number)
	return same and took and home and done() == count + 1, `same number {same}, taken {took}, delivered {home}`
end

-- Rules that need no player.

local function lockerRules()
	local found = LostItemService.findLockers()
	check("edge 6, every locker is numbered, readable and reached", #found == LOCKERS, `{#found} of {LOCKERS}`)

	local pads: { any } = CollectionService:GetTagged("StudentSpawn")
	local hall = Vector3.new(-20, 0, -38)
	local times: { number } = {}
	local points = 0
	for _ = 1, 5 do
		local from = os.clock()
		LostItemService.findLockers()
		table.insert(times, os.clock() - from)
	end
	table.sort(times)
	local bad = {}
	for _, pad in pads do
		local reach = ReachCheck.from(pad.Position - Vector3.new(0, pad.Size.Y / 2, 0))
		local count, near = 0, 0
		for _ in reach do
			count += 1
		end
		for _, part in lockers do
			near += if ReachCheck.isNear(reach, part.Position, GameConfig.Tasks.PromptDistance) then 1 else 0
		end
		points = if points == 0 then count else points
		if count ~= points or near ~= LOCKERS or not ReachCheck.includes(reach, hall) then
			table.insert(bad, `{pad.Name} {count} points, {near} lockers`)
		end
	end
	check(
		"edge 6, every start reaches the hall and every locker",
		#pads == 20 and #bad == 0,
		`{#pads} starts, {points} points each, wrong: {table.concat(bad, "; ")}`
	)

	-- Tagging again moves a part in the list.
	local least = LOCKERS
	local firsts: { [string]: boolean } = {}
	for _ = 1, #pads do
		local first = CollectionService:GetTagged("StudentSpawn")[1]
		firsts[first.Name] = true
		CollectionService:RemoveTag(first, "StudentSpawn")
		CollectionService:AddTag(first, "StudentSpawn")
		least = math.min(least, #LostItemService.findLockers())
	end
	local orders = 0
	for _ in firsts do
		orders += 1
	end
	check("edge 6, in any order of the list", least == LOCKERS, `{least} lockers at least, {orders} different firsts`)
	lockerTime = `locker check {math.round(times[3] * 1000)} ms, {math.round(times[5] * 1000)} ms at most`
	-- The middle one of 5, as three test windows share this computer.
	check("the locker check is quick", times[3] < 0.05, `{lockerTime}, {points} points`)

	local part = lockers[701]
	local function without(name: string, change: () -> () -> ())
		local undo = change()
		local left = LostItemService.findLockers()
		undo()
		local gone = true
		for _, locker in left do
			gone = gone and locker.part ~= part
		end
		check(`edge 6, a locker {name} is not used`, gone and #left == LOCKERS - 1, `{#left} left`)
	end
	without("with no number", function()
		part:SetAttribute("Number", nil)
		return function()
			part:SetAttribute("Number", 701)
		end
	end)
	without("whose plate is too high", function()
		for _, plate: any in CollectionService:GetTagged("LockerPlate") do
			if ((plate.Position - part.Position) * Vector3.new(1, 0, 1)).Magnitude < 2 then
				plate.CFrame += Vector3.new(0, 2, 0)
				return function()
					plate.CFrame -= Vector3.new(0, 2, 0)
				end
			end
		end
		error("no plate")
	end)
	local function cutOff(pad: any): () -> ()
		-- So that its Students could get to no locker.
		local walls = Instance.new("Folder")
		for _, side in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
			local wall = Instance.new("Part")
			wall.Anchored = true
			wall.Size = if side.X ~= 0 then Vector3.new(1, 14, 17) else Vector3.new(17, 14, 1)
			wall.CFrame = CFrame.new(pad.Position + side * 8)
			wall.Parent = walls
		end
		walls.Parent = Workspace:FindFirstChild("Map")
		return function()
			walls:Destroy()
		end
	end
	-- The first by name is where the check starts walking.
	table.sort(pads, function(a: any, b: any)
		return a.Name < b.Name
	end)
	for _, pad in { pads[1], pads[#pads] } do
		local open = cutOff(pad)
		local alone = not ReachCheck.includes(ReachCheck.from(pad.Position - Vector3.new(0, pad.Size.Y / 2, 0)), hall)
		local kept = #LostItemService.findLockers()
		open()
		check(
			`edge 6, {pad.Name} walled in takes no locker from the others`,
			alone and kept == LOCKERS,
			`cut off {alone}, {kept} lockers`
		)
	end
	without("behind a wall", function()
		local wall = Instance.new("Part")
		wall.Anchored = true
		wall.Size = Vector3.new(24, 14, 1)
		wall.CFrame = CFrame.new(before(701) + Vector3.new(0, 7, 0))
		wall.Parent = Workspace:FindFirstChild("Map")
		return function()
			wall:Destroy()
		end
	end)
	check("the lockers are back", #LostItemService.findLockers() == LOCKERS, "after the changes")
end

-- AC3 on paper, for screens and views the test windows don't have.
local function heldRoom()
	local left: number, top: number, area: number = 1, 1, 0
	local far: number, uneven: number = 0, 0
	for _, aspect in { 0.45, 0.56, 0.75, 1, 4 / 3, 1.6, 16 / 9, 19.5 / 9, 2.4 } do
		for _, view in { 60, 70, 75, 80, 90, 100 } do
			local scale, offset = HeldItemPlace.get(aspect, view, -0.1)
			local size = LostItem.SIZE * scale
			local x0: number, x1: number, y0: number, y1: number = 1, 0, 1, 0
			for x = -1, 1, 2 do
				for y = -1, 1, 2 do
					for z = -1, 1, 2 do
						local corner = offset + size / 2 * Vector3.new(x, y, z)
						local half = -corner.Z * math.tan(math.rad(view) / 2)
						local atX, atY = 0.5 + corner.X / half / aspect / 2, 0.5 - corner.Y / half / 2
						x0, x1 = math.min(x0, atX), math.max(x1, atX)
						y0, y1 = math.min(y0, atY), math.max(y1, atY)
					end
				end
			end
			left, top = math.min(left, x0), math.min(top, y0)
			-- Down to the edge of the screen, for the arm.
			area = math.max(area, (x1 - x0) * (1 - y0))

			-- The same size on every device, and short of a wall 1.2 studs from the eyes, for the views and
			-- screens there are.
			local high = scale / -(offset.Z + size.Z / 2)
			for _, near in { -0.1, -0.25, -0.5 } do
				local otherScale, other = HeldItemPlace.get(aspect, view, near)
				local otherSize = LostItem.SIZE * otherScale
				local front = -(other.Z + otherSize.Z / 2)
				uneven = math.max(uneven, math.abs(otherScale / front / high - 1), if front > -near then 0 else 1)
				if view <= 75 and aspect < 2.2 then
					local reach = Vector2.new(other.X + otherSize.X / 2, -other.Z + otherSize.Z / 2).Magnitude
					far = math.max(far, reach)
				end
			end
		end
	end
	check(
		"AC3 room on every shape of screen",
		left >= HeldItemPlace.LEFT and top >= HeldItemPlace.TOP and area <= HeldItemPlace.MOST,
		string.format("left %.3f, top %.3f, area %.3f", left, top, area)
	)
	check(
		"AC3 short of a wall, and the same size on every device",
		far < 1.2 and uneven < 0.001,
		string.format("%.2f studs from the eyes at most, size differs by %.4f", far, uneven)
	)
end

-- The locker prompt's picture against every plate, for screens the test windows don't have: from pressed
-- against the lockers out to the farthest the prompt shows, and from the side.
local function promptRoom()
	local plates: { any } = CollectionService:GetTagged("LockerPlate")
	local half = Vector2.new(170, 72) / 2 -- pixels
	local number = Vector2.new(1.27, 0.32) -- studs, half the writing on a plate, as measured
	for name, screen in
		{
			["desktop window"] = Vector2.new(812, 663),
			["full screen"] = Vector2.new(1920, 1080),
			["phone"] = Vector2.new(844, 390),
			["small phone"] = Vector2.new(667, 375),
		}
	do
		local offset = PromptPlace.offset(screen.Y)
		local pixels = screen.Y / 2 / math.tan(math.rad(GameConfig.View.FieldOfView) / 2)
		local views, off, covered, others, lowest = 0, 0, 0, 0, 0
		for id, part in lockers do
			local out = (before(id) - part.Position) * Vector3.new(1, 0, 1)
			out = out.Unit
			local side = out:Cross(Vector3.yAxis)
			for _, away in { 1, 1.25, 1.5, 2, 3, 4.5, 6, 7.75 } do
				for _, along in { -4, -1.5, 0, 1.5, 4 } do
					if math.abs(along) > away * 1.5 or Vector2.new(away, along).Magnitude > 8 then
						continue
					end
					local eye = part.Position + out * away + side * along
					local view = CFrame.lookAt(eye, part.Position)
					local function seen(point: Vector3): Vector2?
						local at = view:PointToObjectSpace(point)
						return if at.Z < -0.1 then screen / 2 + Vector2.new(at.X, -at.Y) / -at.Z * pixels else nil
					end
					local middle = (seen(part.Position) :: Vector2) + Vector2.new(offset.X, -offset.Y)
					local low, high = middle - half, middle + half
					views += 1
					off += if low.X < 0 or low.Y < 0 or high.X > screen.X or high.Y > screen.Y then 1 else 0
					lowest = math.max(lowest, high.Y / screen.Y)
					for _, plate in plates do
						local own = (plate.Position - part.Position).Magnitude < 1
						if not own and (plate.Position - eye).Magnitude > 40 then
							continue
						end
						local wide = if plate.Size.X > plate.Size.Z then Vector3.xAxis else Vector3.zAxis
						-- All of a neighbour's plate, but only the writing on its own.
						local reach = if own then number else Vector2.new(1.5, 0.5)
						local hit = false
						for x = -1, 1, 0.05 do
							for y = -1, 1, 0.5 do
								local at = seen(plate.Position + wide * x * reach.X + Vector3.yAxis * y * reach.Y)
								hit = hit
									or at ~= nil
										and at.X > low.X
										and at.X < high.X
										and at.Y > low.Y
										and at.Y < high.Y
							end
						end
						if hit and own then
							covered += 1
						elseif hit then
							others += 1
						end
					end
				end
			end
		end
		check(
			`the locker prompt leaves the number free, {name}`,
			views > 0 and off == 0 and covered == 0 and others == 0,
			string.format(
				"%d views: %d off the screen, %d over the number, %d over another plate, down to %.2f",
				views,
				off,
				covered,
				others,
				lowest
			)
		)
	end
end

-- Roblox's own picture of a locker's prompt, as the client found it.
local function realPicture(where: string, real: any)
	check(
		`Roblox's own prompt has the size and offset, {where}`,
		real ~= nil and real.ok,
		if real then real.detail else "none"
	)
	if real and not real.readable then
		-- Not a pass: then only a person or a screenshot can tell where it is drawn.
		say(`NOT CHECKED where Roblox draws the prompt, {where}: its position reads as 0, 0`)
	else
		check(
			`Roblox draws the prompt where expected, {where}`,
			real ~= nil and real.placed,
			if real then real.detail else "none"
		)
	end
end

-- Rounds.

local function secrets(entries: { Entry })
	local theirs = question(chaser, "clues")
	local count = 0
	for _ in theirs.list do
		count += 1
	end
	check("the Chaser is told nothing", count == 0 and not theirs.ever, `{count} places, a number ever {theirs.ever}`)
	local leaks = {}
	for _, entry in entries do
		local number = tostring(entry.number)
		for _, instance in { entry.folder :: Instance, table.unpack(entry.folder:GetDescendants()) } do
			local texts: { string } = { instance.Name }
			for _, value in instance:GetAttributes() do
				table.insert(texts, tostring(value))
			end
			if instance:IsA("ProximityPrompt") then
				table.insert(texts, instance.ActionText)
				table.insert(texts, instance.ObjectText)
			end
			-- A task's own id is not its number.
			if instance ~= entry.folder and table.find(texts, number) then
				table.insert(leaks, instance:GetFullName())
			end
		end
	end
	check("no number in the world", #leaks == 0, table.concat(leaks, ", "))
	local mine, hers = question(one, "label", entries[1].id), question(chaser, "label", entries[1].id)
	check(
		"the label",
		mine ~= nil and string.find(mine, tostring(entries[1].number), 1, true) == 1 and hers == nil,
		`Student sees {mine}, Chaser sees {hers}`
	)
end

-- AC1 and AC2.
local function delivering()
	everyone()
	local entries = begin()
	secrets(entries)
	local item = entries[1]
	check("AC1 picked up", pickUp(one, item), `carrier {carrierOf(item)}`)

	local solid = {}
	for _, part in (item.folder:FindFirstChild("Item") :: Instance):GetDescendants() do
		if
			part:IsA("BasePart")
			and (part.CanCollide or part.CanQuery or part.CanTouch or part.Anchored or not part.Massless)
		then
			table.insert(solid, part.Name)
		end
	end
	local tools = one.Character and (one.Character :: Model):FindFirstChildWhichIsA("Tool", true)
	check("the model meets nothing and is no Tool", #solid == 0 and not tools, table.concat(solid, ", "))
	check("one item each", not pickUp(one, entries[2]), "the second is refused")

	table.clear(raised)
	local wrong, kept, near = 0, 0, 0
	for number in lockers do
		if number ~= item.number then
			local count = #raised
			deliver(one, item, number)
			wrong += 1
			kept += if carrierOf(item) == one.UserId and done() == 0 then 1 else 0
			local last = raised[#raised]
			if #raised == count + 1 and last.player == one and (last.position - rootOf(one).Position).Magnitude < 1 then
				near += 1
			end
		end
	end
	check("AC1 no wrong locker completes", wrong == LOCKERS - 1 and kept == wrong, `{kept} of {wrong} kept the item`)
	check("the first makes a noise that counts", raised[1] ~= nil and raised[1].counted, `{#raised} mistakes`)
	check("AC2 one TaskMistake each, at the Student", near == wrong and #raised == wrong, `{#raised} for {wrong}`)

	local wrongPart = lockers[wrongFor(item)]
	local count = #raised
	local again = TaskService.tryInteract(one, item.id, wrongPart)
	stand(one, before(wrongFor(item)))
	TaskService.tryHold(one, item.id, wrongPart)
	task.wait(DELIVER / 2)
	TaskService.endHold(one, item.id, wrongPart)
	local short = TaskService.tryInteract(one, item.id, wrongPart)
	task.wait(GameConfig.Tasks.HoldTolerance + 0.2)
	check(
		"AC2 letting go early is no mistake",
		not again and not short and #raised == count and carrierOf(item) == one.UserId,
		`trigger with no hold {again}, short hold {short}, {#raised - count} mistakes`
	)

	local right = deliver(one, item, item.number)
	check(
		"AC1 the right locker completes",
		right and done() == 1 and not bodyOf(item) and not carrierOf(item) and #raised == count,
		`accepted {right}, done {done()}, item left {bodyOf(item) ~= nil}`
	)
	local after = question(one, "lockers")
	check("no locker prompts afterwards", next(after.on) == nil, `{next(after.on)}`)
	check("free to carry again", pickUp(one, entries[2]), "another item")
	finish()
end

-- One Student alone, with the engine's prompts: a wrong delivery at a bank of each facing, then the
-- right one.
local function alone()
	everyone()
	local entries = begin()
	local item = entries[1]
	arrive(two, Vector3.new(-20, 0, -38))
	besideItem(one, item)
	local took = question(one, "press", { bodyOf(item), item.id })
	check("AC1 client picks up", took.pressed and carrierOf(item) == one.UserId, took.detail)

	local tried: { [string]: boolean } = {}
	local count = 0
	table.clear(raised)
	for number, part in lockers do
		local apart = before(number) - part.Position
		local side = if math.abs(apart.X) > math.abs(apart.Z)
			then (if apart.X > 0 then "east" else "west")
			else (if apart.Z > 0 then "south" else "north")
		if number == item.number or tried[side] then
			continue
		end
		tried[side] = true
		count += 1
		arrive(one, before(number))
		local result = question(one, "press", { part, item.id })
		check(
			`AC2 client delivers wrongly, facing {side}`,
			result.shown and result.pressed and #raised == count and done() == 0 and carrierOf(item) == one.UserId,
			`locker {number}, {#raised} of {count} TaskMistake, {result.detail}`
		)
	end
	check("a bank of each facing", count == 4, `{count} facings`)
	local spot, part = before(item.number), lockers[item.number]
	local out = ((spot - part.Position) * Vector3.new(1, 0, 1)).Unit
	for _, away in { 7, 4.5, 3 } do
		arrive(one, spot + out * (away - STAND_OFF))
		local seen = question(one, "picture", { part, item.id })
		local picture = seen.picture
		check(
			`the number is free of the prompt from {away} studs`,
			seen.shown and picture and picture.moved and picture.whole and picture.covered == 0,
			if picture then picture.detail else "no prompt"
		)
		realPicture(`{away} studs`, seen.real)
	end
	arrive(one, spot)
	local result = question(one, "press", { part, item.id })
	check(
		"AC1 client delivers",
		result.shown and done() == 1 and #raised == count and not carrierOf(item),
		`done {done()}, {result.detail}`
	)
	finish()
end

-- Two carriers, through real clients and the engine's prompts.
local function clients()
	everyone()
	local entries = begin()
	local first, second = entries[1], entries[2]
	besideItem(one, first)
	local took = question(one, "press", { bodyOf(first), first.id })
	check("the first of two picks up", took.pressed and carrierOf(first) == one.UserId, took.detail)
	local idle = question(two, "lockers")
	check("empty hands see no locker prompt", next(idle.on) == nil, `{next(idle.on)}`)

	besideItem(two, second)
	question(two, "press", { bodyOf(second), second.id })
	local mine, theirs = question(one, "lockers"), question(two, "lockers")
	local function only(shown: any, entry: Entry): boolean
		local count = 0
		for _ in shown.on do
			count += 1
		end
		-- One at every locker that the client has streamed in.
		return count == 1 and shown.here > 0 and shown.on[tostring(entry.id)] == shown.here
	end
	check(
		"two carriers see only their own prompts",
		only(mine, first) and only(theirs, second),
		`{mine.on[tostring(first.id)]} at {mine.here} lockers and {theirs.on[tostring(second.id)]} at {theirs.here}`
	)

	-- Both at the locker of the first, side by side, as two bodies stand. The second one's client forces
	-- the first one's prompt.
	arrive(one, before(first.number, 1.5))
	arrive(two, before(first.number, -1.5))
	local locker = lockers[first.number]
	table.clear(raised)
	local arrived = 0
	for _, prompt in locker:GetChildren() do
		if prompt:IsA("ProximityPrompt") and prompt:GetAttribute("TaskId") == first.id then
			prompt.Triggered:Connect(function(player)
				arrived += if player == two then 1 else 0
			end)
		end
	end
	local forced = question(two, "press", { locker, first.id, true })
	check(
		"another's prompt, forced on the client, reaches the server",
		forced.pressed and arrived == 1,
		`{arrived} triggers, {forced.detail}`
	)
	local direct = use(two, first, locker, DELIVER)
	check(
		"another's prompt is refused",
		not direct and done() == 0 and #raised == 0 and carrierOf(first) == one.UserId,
		`on the server {direct}, done {done()}, {#raised} TaskMistake`
	)
	local tried = question(two, "press", { locker, second.id })
	check(
		"AC2 one of two at a locker delivers wrongly",
		tried.shown and #raised == 1 and done() == 0 and carrierOf(second) == two.UserId,
		`{#raised} TaskMistake, {tried.detail}`
	)
	tried = question(one, "press", { locker, first.id })
	check(
		"AC1 the other of two delivers",
		tried.shown and done() == 1 and #raised == 1,
		`done {done()}, {tried.detail}`
	)
	-- Side by side at the second one's locker, where the first now has empty hands.
	arrive(one, before(second.number, 1.5))
	arrive(two, before(second.number, -1.5))
	tried = question(two, "press", { lockers[second.number], second.id })
	check(
		"AC1 the second of two delivers",
		tried.shown and tried.pressed and done() == 2 and #raised == 1,
		`done {done()}, {tried.detail}`
	)
	finish()
end

-- What a Student with empty hands sees at an item that another one carries.
local function stale()
	everyone()
	local entries = begin()
	local first, second, third = entries[1], entries[2], entries[3]
	check("both carry", pickUp(one, first) and pickUp(two, second), "one item each")
	local before2 = question(one, "item", second.id)
	check("the first of two delivers", deliver(one, first, first.number), `done {done()}`)
	-- Beside the other carrier, so that its item is sure to be on this client.
	local beside = rootOf(two).Position - Vector3.new(-3, legs(two), 0)
	arrive(one, beside)
	local seen = question(one, "item", second.id)
	check(
		"no pick-up prompt on what another carries",
		seen.found == 1 and seen.on == 0 and carrierOf(second) == two.UserId,
		`{seen.on} on of {seen.found}, {before2.on} while carrying`
	)
	besideItem(one, third)
	local open = question(one, "item", third.id)
	check("the pick-up prompt of a free item is back", open.found == 1 and open.on == 1, `{open.on} of {open.found}`)
	arrive(one, beside)
	PlayerState.setStatus(two, "Grabbed")
	task.wait(0.3)
	seen = question(one, "item", second.id)
	check(
		"the pick-up prompt is back once it is dropped",
		seen.found == 1 and seen.on == 1 and not carrierOf(second),
		`{seen.on} of {seen.found}`
	)
	-- Off the item, so that they don't hide it.
	PlayerState.setStatus(two, "Alive")
	stand(two, Vector3.new(-20, 0, -38))
	besideItem(one, second)
	local took = question(one, "press", { bodyOf(second), second.id })
	check("a dropped item is taken with E", took.shown and carrierOf(second) == one.UserId, took.detail)
	finish()
end

-- A crash knocks a Student down: no E until they stand, and what they carry stays in their hands.
local function fallen()
	everyone()
	local entries = begin()
	local first, second, third = entries[1], entries[2], entries[3]
	local away = Vector3.new(-20, 0, -38)

	local function isDown(): boolean
		return Knockdown.isDown(one.Character :: Model)
	end
	-- As CrashService does when two Students meet. Some checks need longer than a real fall.
	local function fall(seconds: number?)
		local character = one.Character :: Model
		CrashState.knock(character, "Student", time())
		if seconds then
			(rootOf(one) :: BasePart):SetAttribute("KnockedUntil", time() + seconds)
		end
	end
	local function getUp()
		if isDown() then
			(rootOf(one) :: BasePart):SetAttribute("KnockedUntil", time())
		end
		check(
			"stands up again",
			waitFor(3, function()
				return not isDown()
			end),
			"after the fall"
		)
	end
	-- Held still, a character can't fall.
	local function letLoose()
		rootOf(one).Anchored = false
		task.wait(0.4)
	end

	-- The server's rules, at an item.
	besideItem(one, first)
	besideItem(two, first, -1)
	letLoose()
	local body = bodyOf(first) :: BasePart
	local held = TaskService.tryHold(one, first.id, body)
	task.wait(0.1)
	fall()
	task.wait(PICKUP)
	local late = TaskService.tryInteract(one, first.id, body)
	local again = TaskService.tryHold(one, first.id, body)
	local freed = TaskService.tryHold(two, first.id, body)
	check(
		"a fall stops a hold",
		held and isDown() and not late and freed and not carrierOf(first),
		`held {held}, finished {late}, free for another {freed}`
	)
	check("no new hold while down", not again and isDown(), `accepted {again}`)
	TaskService.endHold(two, first.id, body)
	stand(two, away)
	getUp()
	task.wait(0.3)
	local took = use(one, first, body, PICKUP)
	check("E works again after standing up", took and carrierOf(first) == one.UserId, `accepted {took}`)

	-- The same with the item in their hands, at its locker.
	local spot = before(first.number)
	stand(one, spot)
	arrive(two, spot + (spot - lockers[first.number].Position * Vector3.new(1, 0, 1)).Unit * 5)
	letLoose()
	table.clear(raised)
	local locker = lockers[first.number]
	held = TaskService.tryHold(one, first.id, locker)
	task.wait(0.1)
	fall(6)
	task.wait(DELIVER)
	late = TaskService.tryInteract(one, first.id, locker)
	local model = first.folder:FindFirstChild("Item")
	local inHand = model ~= nil and model:FindFirstChild("InHand", true) ~= nil
	local seen = question(two, "item", first.id)
	check(
		"a carrier who falls keeps the item",
		held and not late and isDown() and inHand and carrierOf(first) == one.UserId and done() == 0 and #raised == 0,
		`delivered {late}, in hand {inHand}, {#raised} mistakes`
	)
	check("nobody else is offered it", seen.found == 1 and seen.on == 0, `{seen.on} on of {seen.found}`)
	getUp()
	local after = question(two, "item", first.id)
	check("nor after the fall", after.found == 1 and after.on == 0, `{after.on} on of {after.found}`)
	arrive(one, spot)
	local result = question(one, "press", { locker, first.id })
	check("and it can still be delivered with E", result.shown and done() == 1, `done {done()}, {result.detail}`)
	stand(two, away)

	-- Through a real client: E is down when the fall begins.
	local target = bodyOf(second) :: BasePart
	local prompt = target:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
	local began, triggers = false, 0
	prompt.PromptButtonHoldBegan:Once(function()
		began = true
		fall(5)
	end)
	local whileDown = 0
	prompt.Triggered:Connect(function()
		triggers += 1
		whileDown += if isDown() then 1 else 0
	end)
	arrive(one, Vector3.new(target.Position.X + 3, 0, target.Position.Z))
	letLoose()
	result = question(one, "press", { target, second.id })
	check(
		"a real E that is down when the fall begins does nothing",
		result.shown and began and not carrierOf(second),
		`{triggers} triggers, {result.detail}`
	)
	getUp()

	-- A changed client that keeps its prompts on.
	triggers, whileDown = 0, 0
	question(one, "deny", true)
	fall(60)
	-- Pressed again only if no press fired, as the server then had nothing to refuse.
	local fellAt, tries = os.clock(), {}
	repeat
		result = question(one, "press", { target, second.id })
		table.insert(
			tries,
			string.format("%.1f s pressed %s, %s", os.clock() - fellAt, tostring(result.pressed), result.hold)
		)
	until result.pressed or triggers > 0 or carrierOf(second) or #tries == 3
	local stillDown = isDown()
	question(one, "deny", false)
	check(
		"a prompt forced on the client while down is refused",
		result.pressed and triggers == 1 and whileDown == 1 and stillDown and not carrierOf(second),
		`{triggers} triggers reached the server, {whileDown} while down, still down {stillDown}, `
			.. `carrier {carrierOf(second)}, tries: {table.concat(tries, "; ")}, {result.detail}`
	)
	getUp()
	task.wait(0.3)
	result = question(one, "press", { target, second.id })
	check("a real E works after it", result.shown and carrierOf(second) == one.UserId, result.detail)
	deliver(one, second, second.number)

	besideItem(one, third)
	letLoose()
	task.delay(1, function()
		fall()
	end)
	local watched = question(one, "fall", 4)
	check(
		"prompts are off for the 1.5 s, and back at once",
		watched.off > 1.3 and watched.off < 1.8 and watched.late < 0.2,
		string.format("off for %.2f s, at most %.2f s late", watched.off, watched.late)
	)
	finish()
end

-- Walked up against a locker, looking at its plate: the item stays out of the wall, and E delivers.
local function pressed()
	everyone()
	local entries = begin()
	local item = entries[1]
	arrive(two, Vector3.new(-20, 0, -38))
	check("picked up for the wall", pickUp(one, item), `carrier {carrierOf(item)}`)
	local locker = lockers[item.number]
	local spot = before(item.number)
	local out = ((spot - locker.Position) * Vector3.new(1, 0, 1)).Unit
	arrive(one, spot)
	rootOf(one).Anchored = false
	one:SetAttribute("TestWalk", -out)
	task.wait(1.5)
	local gap = ((rootOf(one).Position - locker.Position) * Vector3.new(1, 0, 1)):Dot(out)
	check("stands against the bank", gap > 0.5 and gap < 1.6, string.format("%.2f studs from its point", gap))

	local seen = question(one, "clipping")
	check(
		"AC3 the item never goes into the wall",
		seen.corners > 0 and seen.inside == 0 and seen.nearest < 1.6,
		string.format(
			"%d of %d corners inside, %.2f studs from the eyes at most, wall at %.2f, near plane %.2f",
			seen.inside,
			seen.corners,
			seen.farthest,
			seen.nearest,
			seen.nearPlane
		)
	)
	local plate = Vector3.new(locker.Position.X, 4.5, locker.Position.Z)
	local result = question(one, "press", { locker, item.id, false, plate })
	one:SetAttribute("TestWalk", nil)
	check(
		"AC1 delivers against the locker, looking at the plate",
		result.shown and result.pressed and done() == 1,
		`done {done()}, {result.detail}`
	)
	local picture = result.picture
	check(
		"the whole prompt is on the screen there, off the number",
		picture and picture.moved and picture.whole and picture.covered == 0,
		if picture then picture.detail else "no prompt"
	)
	realPicture("against the locker", result.real)
	finish()
end

-- The Chaser's own grab of a carrier, and her letting go.
local function grabbed()
	everyone()
	local entries = begin()
	local item = entries[1]
	local at = Vector3.new(-20, 0, -38)
	local floor = at + Vector3.new(6, 0, 0)
	arrive(two, at + Vector3.new(-20, 0, 0))
	check("picked up for the grab", pickUp(one, item), `carrier {carrierOf(item)}`)
	arrive(one, floor)
	arrive(chaser, at)
	rootOf(one).Anchored = false
	rootOf(chaser).Anchored = false
	question(chaser, "force", true)
	question(chaser, "aim", at + Vector3.new(1000, 4.5, 0))
	task.wait(1)
	local held = false
	-- Now and then a frozen window loses a press.
	for _ = 1, 4 do
		question(chaser, "tap", { "ChaserContext", "Grab" })
		held = waitFor(2.5, function()
			return chaser:GetAttribute("Holding") == true
		end)
		if held then
			break
		end
	end
	local status = PlayerState.getStatus(one)
	check("AC4 the Chaser grabs a carrier", held and status == "Grabbed", `holding {held}, status {status}`)
	task.wait(0.3)
	local apart = if bodyOf(item) then (floorOf(item) - floor).Magnitude else math.huge
	check(
		"AC4 a real grab drops the item",
		carrierOf(item) == nil and apart < 0.5,
		string.format("%.2f studs from where they stood", apart)
	)
	local saved, how = rescued(two, item)
	check("AC4 another Student delivers it during the hold", saved, how)
	local free = waitFor(GameConfig.Finisher.ReleaseTime + 5, function()
		return PlayerState.getStatus(one) == "Alive"
	end)
	local view = question(one, "watch", 0.3)
	check(
		"AC4 let go by the Chaser, without the item",
		free and view.all == nil,
		`status {PlayerState.getStatus(one)}, in view {view.all ~= nil}`
	)
	question(chaser, "aim", nil)
	question(chaser, "force", false)
	finish()
end

-- Edge 7, by the server's order and by two real clients.
local function race()
	everyone()
	local entries = begin()
	local item = entries[1]
	besideItem(one, item)
	besideItem(two, item, -1)
	local body = bodyOf(item) :: BasePart
	local a, b = TaskService.tryHold(one, item.id, body), TaskService.tryHold(two, item.id, body)
	task.wait(PICKUP)
	local loser = TaskService.tryInteract(two, item.id, body)
	local winner = TaskService.tryInteract(one, item.id, body)
	check(
		"edge 7, the first hold wins",
		a and not b and winner and not loser and carrierOf(item) == one.UserId,
		`holds {a} {b}, pick-ups {winner} {loser}`
	)
	-- The first one already carries, so it needs empty hands for the next.
	deliver(one, item, item.number)

	local wrong, races, looked = 0, 0, 0
	for index = 2, 3 do
		local entry = entries[index]
		besideItem(one, entry)
		besideItem(two, entry, -1)
		local target = bodyOf(entry)
		-- Both have it on the screen before either presses.
		local finished = 0
		for _, name in { "look", "press" } do
			finished = 0
			for _, player in { one, two } do
				task.spawn(function()
					local answer = question(player, name, { target, entry.id })
					looked += if answer == true then 1 else 0
					finished += 1
				end)
			end
			waitFor(30, function()
				return finished == 2
			end)
		end
		local holder = carrierOf(entry)
		races += 1
		wrong += if holder == one.UserId or holder == two.UserId then 0 else 1
		local player = if holder == one.UserId then one else two
		if holder then
			deliver(player, entry, entry.number)
		end
	end
	check(
		"edge 7, two clients",
		wrong == 0 and looked == 2 * races and done() == 1 + races,
		`{races} races, prompt shown {looked} times, {wrong} with no holder, done {done()}`
	)
	finish()
end

-- AC3 with real screens, and the pace of a carrier.
local function walking()
	everyone()
	local entries = begin()
	local item = entries[1]
	local from = Vector3.new(-40, 0, -38)

	local function run(): (number, any)
		stand(one, from, true)
		-- She runs only the way she looks.
		question(one, "aim", Vector3.new(1000, 5, from.Z))
		task.wait(0.5)
		local start = rootOf(one).Position
		question(one, "hold", { "StudentContext", "Sprint", true })
		one:SetAttribute("TestWalk", Vector3.xAxis)
		local seen = question(one, "watch", 2)
		local far = (rootOf(one).Position - start).Magnitude
		one:SetAttribute("TestWalk", nil)
		question(one, "hold", { "StudentContext", "Sprint", false })
		question(one, "aim", nil)
		task.wait(1)
		return far, seen
	end
	run()
	-- Long enough for a full bar of stamina.
	task.wait(GameConfig.Stamina.Max / GameConfig.Stamina.RecoverRate + 1)
	local without, empty = run()
	check("empty hands show nothing", empty.all == nil, "no item in view")
	check("picked up for the run", pickUp(one, item), `carrier {carrierOf(item)}`)
	task.wait(GameConfig.Stamina.Max / GameConfig.Stamina.RecoverRate + 1)
	local with, seen = run()
	local all = seen.all
	if not all then
		check("AC3 while running", false, "the item was never in view")
	else
		check(
			"AC3 never near the centre, at most 15%",
			all.left >= HeldItemPlace.LEFT - 0.005 and all.top >= HeldItemPlace.TOP - 0.005 and all.area <= 0.15,
			string.format("left %.3f, top %.3f, area %.3f", all.left, all.top, all.area)
		)
		check(
			"AC3 readable while running",
			string.find(all.text, tostring(item.number), 1, true) == 1
				and all.digits >= 0.04
				and seen.missing == 0
				and seen.moved < 0.02,
			string.format(
				"%s, %.3f of the screen high, moved %.4f, %d of %d frames missing",
				all.text,
				all.digits,
				seen.moved,
				seen.missing,
				seen.frames
			)
		)
	end
	-- Two test windows on one computer never step quite alike.
	check("carrying slows nobody", with > without * 0.9, string.format("%.1f studs, %.1f without", with, without))
	finish()
end

-- What a player stands on over the middle of a step: the slope, or the step itself in a map without one.
local function overStep(name: string): Vector3
	local map = Workspace:FindFirstChild("Map") :: Instance
	local step = map:FindFirstChild(name, true) :: BasePart
	local params = RaycastParams.new()
	params.IncludeInstances = { map }
	params.RespectCanCollide = true
	local above = Vector3.new(step.Position.X, 20, step.Position.Z)
	local hit = Workspace:Raycast(above, Vector3.new(0, -30, 0), params)
	return if hit then hit.Position else error(`Nothing to stand on over {name}`)
end

-- KAN-79: a slide that starts on a real flight, going up. Pressed by place, as only near the foot does it
-- end before the gallery's wall.
local function slideOnStairs(x: number)
	local FOOT, EDGE = 94.2, 116.6 -- z, where the slope starts and ends
	task.wait(GameConfig.Stamina.Max / GameConfig.Stamina.RecoverRate + 1)
	stand(one, Vector3.new(x, 0, 72.5), true)
	question(one, "aim", Vector3.new(x, 5, 1000))
	task.wait(0.5)
	local feet = legs(one)
	question(one, "hold", { "StudentContext", "Sprint", true })
	one:SetAttribute("TestWalk", Vector3.zAxis)
	local character = one.Character :: Model
	waitFor(5, function()
		return rootOf(one).Position.Z >= 98.5
	end)
	task.spawn(question, one, "hold", { "StudentContext", "Slide", true })
	local began: Vector3? = nil
	local level = 0
	waitFor(1, function()
		if character:GetAttribute("Sliding") == true then
			began = rootOf(one).Position
			return true
		end
		level = (rootOf(one).AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
		return false
	end)
	waitFor(3, function()
		return character:GetAttribute("Sliding") ~= true
	end)
	one:SetAttribute("TestWalk", nil)
	question(one, "hold", { "StudentContext", "Slide", false })
	question(one, "hold", { "StudentContext", "Sprint", false })
	question(one, "aim", nil)
	task.wait(0.5)
	local height = rootOf(one).Position.Y - feet
	check(
		"KAN-79 AC3 slides from a press on the school's stairs",
		began ~= nil and began.Z > FOOT and began.Z < EDGE and math.abs(height - 16) < 0.5,
		string.format(
			"began at z %.1f, %.1f studs/s over the ground before, ended %.2f high at z %.1f",
			if began then began.Z else 0,
			level,
			height,
			rootOf(one).Position.Z
		)
	)
end

-- KAN-79: walks and sprints up and down both flights of the gym's stairs.
local function flights()
	everyone()
	begin()
	local LOW, HIGH = 72.5, 126 -- z, on the gym floor and on the gallery
	local FOOT, TOP = 94.2, 118 -- z, where the slope starts and where the gallery does
	-- The least speed over the ground at a full sprint. The slope takes 24 to about 19.5.
	local LEAST = 19
	local full = GameConfig.Student.SprintSpeed
	local wedge = (Workspace:FindFirstChild("Map") :: Instance):FindFirstChild("Slope_West", true) :: BasePart
	local steep = wedge.Size.Y / wedge.Size.Z
	for side, x in { West = -56, East = -18 } do
		for _, up in { true, false } do
			for _, sprint in { false, true } do
				-- Long enough for a full bar of stamina.
				task.wait(if sprint then GameConfig.Stamina.Max / GameConfig.Stamina.RecoverRate + 1 else 0)
				local from = if up then Vector3.new(x, 0, LOW) else Vector3.new(x, 16, HIGH)
				local way = if up then Vector3.zAxis else -Vector3.zAxis
				local feet = legs(one)
				stand(one, from, true)
				question(one, "aim", Vector3.new(x, 5, way.Z * 1000))
				task.wait(0.5)
				question(one, "hold", { "StudentContext", "Sprint", sprint })
				one:SetAttribute("TestWalk", way)
				local entry, lowest, along, atZ, share = 0, math.huge, math.huge, 0, math.huge
				local airTime, seenAt, slowestWalk = 0, time(), math.huge
				local humanoid = (one.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
				local crossed = waitFor(8, function()
					local root = rootOf(one)
					local position, velocity = root.Position, root.AssemblyLinearVelocity
					local level = (velocity * Vector3.new(1, 0, 1)).Magnitude
					-- With both edges.
					if position.Z >= FOOT - 4 and position.Z <= TOP + 2 then
						airTime += if humanoid.FloorMaterial == Enum.Material.Air then time() - seenAt else 0
					end
					seenAt = time()
					if position.Z >= FOOT and position.Z <= TOP then
						-- The sprint is still building up at the foot, so it is judged against the speed
						-- the body is made to walk at there.
						share = math.min(share, level / humanoid.WalkSpeed)
						slowestWalk = math.min(slowestWalk, humanoid.WalkSpeed)
						if level < lowest then
							lowest, atZ = level, position.Z
						end
						along = math.min(along, velocity.Magnitude)
					elseif lowest == math.huge then
						entry = level
					end
					return if up then position.Z > TOP + 2 else position.Z < FOOT - 4
				end)
				one:SetAttribute("TestWalk", nil)
				question(one, "hold", { "StudentContext", "Sprint", false })
				question(one, "aim", nil)
				task.wait(0.5)
				local height = rootOf(one).Position.Y - feet
				local name =
					`{if sprint then "sprinting" else "walking"} {if up then "up" else "down"} the {side} stairs`
				local detail = string.format(
					"%.1f before, least %.1f over the ground at z %.1f, least %.1f along the slope, at a full sprint %.1f, "
						.. "made to walk at %.1f or more, %.3f s in the air",
					entry,
					lowest,
					atZ,
					along,
					share * full,
					slowestWalk,
					airTime
				)
				check(
					`KAN-79 AC3 {name}`,
					crossed and math.abs(height - (if up then 16 else 0)) < 0.5,
					string.format("ended %.2f high, %s", height, detail)
				)
				if sprint and up then
					-- Someone who only walks isn't sprinting up, however well they keep their speed.
					check(
						`KAN-79 AC1 {name} stays at {LEAST} or more, scaled to a full sprint`,
						slowestWalk >= 20 and share * full >= LEAST,
						detail
					)
				end
				-- A body that runs off the top edge at this speed and falls freely meets the slope again
				-- after 2 * speed * steepness / gravity: 0.17 s at a sprint. Going up it is less. Nothing
				-- else may lift it, so more than that is a trip or a bounce. Two steps are for the ends.
				local flight = 2 * (if sprint then full else GameConfig.Student.WalkSpeed) * steep / Workspace.Gravity
				check(
					`KAN-79 {name} keeps to the floor`,
					airTime <= flight + 2 / 60,
					string.format("%.3f s in the air, at most %.3f", airTime, flight + 2 / 60)
				)
			end
		end
	end
	slideOnStairs(-56)
	finish()
end

-- AC4 and edge 5.
local function drops()
	everyone()
	local entries = begin()
	local floor = Vector3.new(-20, 0, -38)

	local function landed(entry: Entry, at: Vector3): (boolean, string)
		if not bodyOf(entry) then
			return false, "no item"
		end
		local apart = (floorOf(entry) - at).Magnitude
		return carrierOf(entry) == nil and apart < 0.5, string.format("%.2f studs from the last floor", apart)
	end

	-- Grabbed in the middle of a jump, then let go.
	pickUp(one, entries[1])
	stand(one, floor)
	rootOf(one).CFrame += Vector3.new(4, 5, 0)
	task.wait(0.2)
	PlayerState.setStatus(one, "Grabbed")
	task.wait(0.2)
	local ok, detail = landed(entries[1], floor)
	check("edge 5, grabbed in a jump", ok, detail)
	PlayerState.setStatus(one, "Alive")
	task.wait(0.3)
	local view = question(one, "watch", 0.3)
	check(
		"AC4 let go, but without the item",
		carrierOf(entries[1]) == nil and view.all == nil,
		`in view {view.all ~= nil}`
	)
	local saved, how = rescued(two, entries[1])
	check("AC4 another Student takes and delivers it", saved, how)

	-- On the stairs of the gym.
	local top = overStep("Stair_West_08")
	pickUp(one, entries[2])
	stand(one, top)
	PlayerState.setStatus(one, "Grabbed")
	task.wait(0.2)
	ok, detail = landed(entries[2], top)
	check("edge 5, grabbed on the stairs", ok, detail)
	PlayerState.setStatus(one, "Alive")
	-- Off the item, so that they don't hide it.
	stand(one, floor)
	arrive(two, overStep("Stair_West_06"))
	local took = question(two, "press", { bodyOf(entries[2]), entries[2].id })
	check("edge 5, taken again from the stairs with E", took.shown and carrierOf(entries[2]) == two.UserId, took.detail)
	local count = done()
	local home = deliver(two, entries[2], entries[2].number)
	check("edge 5, an item from the stairs is delivered", home and done() == count + 1, `done {done()}`)

	-- Out of the map, and back 2 s later.
	pickUp(two, entries[3])
	stand(two, floor, true);
	(two.Character :: Model):PivotTo(CFrame.new(floor + Vector3.new(0, -30, 0)))
	task.wait(0.5)
	ok, detail = landed(entries[3], floor)
	check("edge 5, fell out of the map", ok, detail)
	task.wait(GameConfig.Spawn.FallReturnTime + 0.5)
	view = question(two, "watch", 0.3)
	check(
		"edge 5, back without the item",
		PlayerState.getStatus(two) == "Alive"
			and rootOf(two).Position.Y > 0
			and carrierOf(entries[3]) == nil
			and view.all == nil,
		`status {PlayerState.getStatus(two)}, in view {view.all ~= nil}`
	)
	saved, how = rescued(one, entries[3])
	check("edge 5, a fallen item is delivered", saved, how)

	-- Loses the character.
	pickUp(two, entries[4])
	stand(two, floor);
	(two.Character :: Model):Destroy()
	task.wait(0.3)
	ok, detail = landed(entries[4], floor)
	check("edge 5, lost their character", ok, detail)
	saved, how = rescued(one, entries[4])
	check("edge 5, that item is delivered", saved, how)
	finish()
end

-- Last, as it kicks a player.
local function leaver()
	everyone()
	local entries = begin()
	local floor = Vector3.new(-20, 0, -38)
	pickUp(two, entries[1])
	stand(two, floor)
	two:Kick("test")
	waitFor(10, function()
		return two.Parent == nil
	end)
	task.wait(0.3)
	local apart = if bodyOf(entries[1]) then (floorOf(entries[1]) - floor).Magnitude else math.huge
	check(
		"edge 5, left the game",
		apart < 0.5 and carrierOf(entries[1]) == nil,
		string.format("%.2f studs away", apart)
	)
	local saved, how = rescued(one, entries[1])
	check("edge 5, a leaver's item is delivered", saved, how)
	finish()
	local left = Workspace:FindFirstChild("Tasks") ~= nil
	for _, instance in Workspace:GetDescendants() do
		left = left or instance:IsA("ProximityPrompt")
	end
	check("nothing is left after a round", not left, `left {left}`)
end

local function run()
	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	if
		not waitFor(180, function()
			local count = 0
			for _, player in Players:GetPlayers() do
				if readyPlayers[player] and player.Presence == Enum.PlayerPresence.Connected then
					count += 1
				end
			end
			return count >= 3
		end)
	then
		error("Needs 3 clients")
	end
	local all = Players:GetPlayers()
	chaser, one, two = all[1], all[2], all[3]
	for _, player in all do
		-- Several test windows starting on one computer can lag by many seconds.
		local quick = 0
		waitFor(180, function()
			local asked = os.clock()
			question(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
	end
	local function addBinding(player: Player, contextName: string, actionName: string)
		local context = player:WaitForChild(contextName, 10) :: Instance
		local binding = Instance.new("InputBinding")
		binding.Name = "Test"
		binding.Type = Enum.InputBindingType.Scriptable
		binding.Parent = context:WaitForChild(actionName)
	end
	addBinding(one, "StudentContext", "Sprint")
	addBinding(one, "StudentContext", "Slide")
	addBinding(chaser, "ChaserContext", "Grab")

	lockerRules()
	heldRoom()
	promptRoom()
	delivering()
	alone()
	pressed()
	clients()
	stale()
	fallen()
	race()
	walking()
	flights()
	drops()
	grabbed()
	leaver()
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE {passed} passed, {failed} failed, {lockerTime}`)
