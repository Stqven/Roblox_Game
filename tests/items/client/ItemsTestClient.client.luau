-- Test only, built by items.project.json and never published. Presses prompts through the engine and
-- reports which prompts, labels and carried item this screen shows.
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HoldBot = require(ReplicatedStorage:WaitForChild("HoldBot") :: ModuleScript) :: any
local Knockdown = require(ReplicatedStorage:WaitForChild("Shared").Movement.Knockdown) :: any
local Remotes = require(ReplicatedStorage:WaitForChild("Shared").Remotes)

local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local InputController =
	require(client:WaitForChild("Controllers"):WaitForChild("InputController") :: ModuleScript) :: any

HoldBot.start()

local clues: { [number]: any } = {}
local everTold = false
(Remotes.get("TaskPlaces") :: RemoteEvent).OnClientEvent:Connect(function(_roundId: number, list: { any })
	table.clear(clues)
	for _, place in list do
		clues[place.id] = { clue = place.clue, position = place.position, state = place.state }
		everTold = everTold or place.clue ~= nil
	end
end)

-- While set, the view is kept on this point, as prompts are only shown on screen.
local aim: Vector3? = nil
-- Pixels. Roblox's own prompt is 72 high, and 162 wide with "Put away", as measured.
local PROMPT_SIZE = Vector2.new(170, 72)
local NUMBER_HALF = Vector2.new(1.27, 0.32) -- studs, half the writing on a plate, as measured
-- After ViewController has put the eyes in place, as up close that changes the direction.
RunService:BindToRenderStep("ItemsTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if aim and camera then
		camera.CFrame = CFrame.lookAt(camera.CFrame.Position, aim)
	end
end)

-- While set, this is a changed client that keeps its prompts on while it is down.
local cheating = false
local shownNow: { [ProximityPrompt]: boolean } = {}
ProximityPromptService.PromptShown:Connect(function(prompt)
	shownNow[prompt] = true
end)
ProximityPromptService.PromptHidden:Connect(function(prompt)
	shownNow[prompt] = nil
end)

-- What stands between the view and a point, other than the player's own body.
local function between(point: Vector3): string
	local camera = Workspace.CurrentCamera :: Camera
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local from = camera.CFrame.Position
	local hit = Workspace:Raycast(from, point - from, params)
	return if hit then hit.Instance:GetFullName() else "nothing"
end

local function promptOf(part: Instance, taskId: number): ProximityPrompt?
	for _, child in part:GetChildren() do
		if child:IsA("ProximityPrompt") and child:GetAttribute("TaskId") == taskId then
			return child
		end
	end
	return nil
end

-- Where a locker's prompt should be on this screen, and whether all of it is on the screen and off the
-- number behind it. Worked out from the prompt's point: realPicture compares it with Roblox's own.
local function pictureOf(prompt: ProximityPrompt): any
	local camera = Workspace.CurrentCamera :: Camera
	local screen = camera.ViewportSize
	local part = prompt.Parent :: BasePart
	local at, ahead = camera:WorldToViewportPoint(part.Position)
	local middle = Vector2.new(at.X + prompt.UIOffset.X, at.Y - prompt.UIOffset.Y)
	local low, high = middle - PROMPT_SIZE / 2, middle + PROMPT_SIZE / 2
	local covered = 0
	for _, plate: any in CollectionService:GetTagged("LockerPlate") do
		if (plate.Position - part.Position).Magnitude > 1 then
			continue
		end
		local along = if plate.Size.X > plate.Size.Z then Vector3.xAxis else Vector3.zAxis
		for x = -1, 1, 0.05 do
			for y = -1, 1, 0.25 do
				local point = plate.Position + along * x * NUMBER_HALF.X + Vector3.yAxis * y * NUMBER_HALF.Y
				local seen = camera:WorldToViewportPoint(point)
				local inside = seen.X > low.X and seen.X < high.X and seen.Y > low.Y and seen.Y < high.Y
				covered += if seen.Z > 0 and inside then 1 else 0
			end
		end
	end
	return {
		whole = ahead and low.X >= 0 and low.Y >= 0 and high.X <= screen.X and high.Y <= screen.Y,
		covered = covered,
		moved = prompt.UIOffset.Y < 0,
		middle = middle,
		low = low,
		detail = string.format(
			"picture y %.0f to %.0f of %.0f, over %d points of the number",
			low.Y,
			high.Y,
			screen.Y,
			covered
		),
	}
end

-- The picture that Roblox made for a prompt on this screen, against what PromptPlace and pictureOf expect.
-- Roblox's own script puts it in PlayerGui.ProximityPrompts.
local function realPicture(prompt: ProximityPrompt): any
	-- It is laid out again two frames after it appears, and an old one fades for 0.2 s.
	task.wait(0.5)
	local made = player:WaitForChild("PlayerGui"):FindFirstChild("ProximityPrompts")
	local found: { BillboardGui } = {}
	for _, gui in if made then made:GetChildren() else {} do
		if gui:IsA("BillboardGui") and gui.Name == "Prompt" and gui.Adornee == prompt.Parent then
			table.insert(found, gui)
		end
	end
	local gui = found[1]
	if #found ~= 1 then
		return { ok = false, placed = false, readable = false, detail = `{#found} pictures of the prompt` }
	end
	local size, offset = gui.Size, gui.SizeOffset
	local wanted = prompt.UIOffset.Y / PROMPT_SIZE.Y
	local expected = pictureOf(prompt)
	local at, drawn = gui.AbsolutePosition, gui.AbsoluteSize
	-- Where it really is. Its numbers may start at the top of the screen or below Roblox's top bar.
	local inset = GuiService:GetGuiInset()
	local apart = Vector2.new(at.X + drawn.X / 2 - expected.middle.X, at.Y - expected.low.Y)
	local down = math.min(math.abs(apart.Y), math.abs(apart.Y + inset.Y))
	return {
		ok = size.Y.Offset == PROMPT_SIZE.Y
			and size.Y.Scale == 0
			and size.X.Offset > PROMPT_SIZE.Y
			and size.X.Offset <= PROMPT_SIZE.X
			and offset.X == 0
			and wanted < 0
			and math.abs(offset.Y - wanted) < 0.001,
		readable = at ~= Vector2.zero,
		placed = math.abs(apart.X) <= 4 and down <= 4,
		detail = string.format(
			"%.0f x %.0f pixels, SizeOffset.Y %.3f for %.3f, drawn from %.0f, %.0f, expected %.0f, %.0f, top bar %.0f",
			size.X.Offset,
			size.Y.Offset,
			offset.Y,
			wanted,
			at.X,
			at.Y,
			expected.middle.X - drawn.X / 2,
			expected.low.Y,
			inset.Y
		),
	}
end

-- Makes this screen treat another Student's prompt as its own, as a changed client could, and hides its
-- own ones at the same place. Returns what puts them back.
local function steal(found: ProximityPrompt): () -> ()
	local changed: { { prompt: Instance, name: string, old: any } } = {}
	local function set(prompt: Instance, name: string, new: any)
		table.insert(changed, { prompt = prompt, name = name, old = prompt:GetAttribute(name) })
		prompt:SetAttribute(name, new)
	end
	for _, other in (found.Parent :: Instance):GetChildren() do
		if other:IsA("ProximityPrompt") and other ~= found then
			set(other, "OnlyFor", 0)
		end
	end
	local made = Workspace:FindFirstChild("Tasks")
	for _, folder in if made then made:GetChildren() else {} do
		if folder:GetAttribute("Carrier") == player.UserId then
			set(found, "TaskId", tonumber(folder.Name))
		end
	end
	set(found, "OnlyFor", player.UserId)
	return function()
		for _, change in changed do
			change.prompt:SetAttribute(change.name, change.old)
		end
	end
end

-- Looks at a task's prompt and waits until it is on this screen. Keeps looking at it.
local function look(value: any): boolean
	local part, taskId = value[1] :: BasePart, value[2] :: number
	InputController.setForced(true)
	aim = part.Position
	local deadline = os.clock() + 8
	while os.clock() < deadline do
		local prompt = promptOf(part, taskId)
		if prompt and shownNow[prompt] then
			return true
		end
		RunService.Heartbeat:Wait()
	end
	return false
end

-- Holds E on a task's prompt through the engine. With force, it is another Student's. The view is on the
-- prompt, or on the point value[4].
local function press(value: any): any
	local part, taskId, force = value[1] :: BasePart, value[2] :: number, value[3] == true
	InputController.setForced(true)
	aim = value[4] or part.Position
	local prompt: ProximityPrompt? = nil
	local deadline = os.clock() + 8
	repeat
		RunService.PreRender:Wait()
		prompt = promptOf(part, taskId)
	until prompt or os.clock() > deadline
	local found = prompt
	if not found then
		aim = nil
		InputController.setForced(false)
		return { found = false, shown = false, pressed = false, hold = "no prompt", detail = "found false" }
	end
	local restore = if force then steal(found) else nil
	-- From the floor a table can hide the prompt, and a changed client wouldn't care.
	local needsSight = found.RequiresLineOfSight
	if cheating then
		found.RequiresLineOfSight = false
	end
	-- As a player would, only once it is on the screen.
	local shownBy = os.clock() + 8
	while not shownNow[found] and os.clock() < shownBy do
		RunService.Heartbeat:Wait()
	end
	local shown = shownNow[found] == true
	local enabled, blocker = found.Enabled, between(part.Position)
	local eye = (Workspace.CurrentCamera :: Camera).CFrame
	local away = (eye.Position - part.Position).Magnitude
	local at, onScreen = (Workspace.CurrentCamera :: Camera):WorldToViewportPoint(part.Position)
	local real = if shown and part:HasTag("Locker") then realPicture(found) else nil
	local picture = pictureOf(found)
	local pressed = false
	local connection = found.Triggered:Connect(function()
		pressed = true
	end)
	-- Why a press may not fire: the engine ends a hold when its prompt goes away, even for a frame.
	local goneFrames, offFrames, frames = 0, 0, 0
	found:InputHoldBegin()
	local untilTime = os.clock() + found.HoldDuration + 2
	while not pressed and os.clock() < untilTime do
		RunService.Heartbeat:Wait()
		frames += 1
		goneFrames += if shownNow[found] then 0 else 1
		offFrames += if ProximityPromptService.Enabled and found.Enabled then 0 else 1
	end
	found:InputHoldEnd()
	task.wait(0.3)
	connection:Disconnect()
	found.RequiresLineOfSight = needsSight
	if restore then
		restore()
	end
	aim = nil
	InputController.setForced(false)
	return {
		found = true,
		shown = shown,
		pressed = pressed,
		hold = `of {frames} frames gone in {goneFrames} and off in {offFrames}`,
		picture = picture,
		real = real,
		detail = string.format(
			"found true, enabled %s, shown %s, pressed %s, %.1f studs away, %.2f down the screen, on it %s, in the way: %s",
			tostring(enabled),
			tostring(shown),
			tostring(pressed),
			away,
			at.Y / (Workspace.CurrentCamera :: Camera).ViewportSize.Y,
			tostring(onScreen),
			blocker
		),
	}
end

-- The prompts this screen may show at the lockers, by the task they are for.
local function lockerPrompts(): { [string]: number }
	local on: { [string]: number } = {}
	for _, instance in Workspace:GetDescendants() do
		if instance:IsA("ProximityPrompt") and instance.Enabled and instance:GetAttribute("OnlyFor") then
			local key = tostring(instance:GetAttribute("TaskId"))
			on[key] = (on[key] or 0) + 1
		end
	end
	return on
end

-- The pick-up prompts of one task's item: how many there are here, and how many are on.
local function itemPrompts(taskId: number): { found: number, on: number }
	task.wait(0.5)
	local result = { found = 0, on = 0 }
	local made = Workspace:FindFirstChild("Tasks")
	local folder = made and made:FindFirstChild(tostring(taskId))
	for _, instance in if folder then folder:GetDescendants() else {} do
		if instance:IsA("ProximityPrompt") then
			result.found += 1
			result.on += if instance.Enabled then 1 else 0
		end
	end
	return result
end

-- Turns the view all the way round, level and looking down, and counts the corners of the carried item
-- that are inside the map. Also the farthest corner from the eyes and the nearest wall to them.
local function clipping(): any
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("Map") :: Instance }
	local corners, inside = 0, 0
	local farthest, nearest = 0, math.huge
	InputController.setForced(true)
	for _, down in { 0, 30, 60 } do
		for turn = 0, 345, 15 do
			local way = CFrame.Angles(0, math.rad(turn), 0) * CFrame.Angles(-math.rad(down), 0, 0)
			local camera = Workspace.CurrentCamera :: Camera
			aim = camera.CFrame.Position + way.LookVector * 100
			-- The first frame turns the view, and the next ones move the eyes with it.
			for _ = 1, 3 do
				RunService.PreSimulation:Wait()
			end
			local eye = camera.CFrame.Position
			local flat = Vector3.new(way.LookVector.X, 0, way.LookVector.Z).Unit
			local wall = Workspace:Raycast(eye, flat * 20, params)
			nearest = if wall then math.min(nearest, wall.Distance) else nearest
			local model = camera:FindFirstChild("HeldItem")
			for _, part in if model then model:GetChildren() else {} do
				-- The arm goes on down, out of the view.
				if not part:IsA("BasePart") or part.Name == "Arm" then
					continue
				end
				for x = -1, 1, 2 do
					for y = -1, 1, 2 do
						for z = -1, 1, 2 do
							local corner = part.CFrame * (part.Size / 2 * Vector3.new(x, y, z))
							corners += 1
							farthest = math.max(farthest, (corner - eye).Magnitude)
							inside += if Workspace:Raycast(eye, corner - eye, params) then 1 else 0
						end
					end
				end
			end
		end
	end
	aim = nil
	InputController.setForced(false)
	return {
		corners = corners,
		inside = inside,
		farthest = farthest,
		nearest = nearest,
		nearPlane = (Workspace.CurrentCamera :: Camera).NearPlaneZ,
	}
end

-- The part of the screen the carried item takes, with everything but what is off the screen. In
-- fractions from the top left.
local function heldBounds(): any
	local camera = Workspace.CurrentCamera :: Camera
	local model = camera:FindFirstChild("HeldItem")
	if not model then
		return nil
	end
	local left: number, right: number, top: number, bottom: number = math.huge, -math.huge, math.huge, -math.huge
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") then
			continue
		end
		for x = -1, 1, 2 do
			for y = -1, 1, 2 do
				for z = -1, 1, 2 do
					local corner = part.CFrame * (part.Size / 2 * Vector3.new(x, y, z))
					local at = camera:WorldToViewportPoint(corner)
					left, right = math.min(left, at.X), math.max(right, at.X)
					top, bottom = math.min(top, at.Y), math.max(bottom, at.Y)
				end
			end
		end
	end
	local screen = camera.ViewportSize
	left, right = math.clamp(left / screen.X, 0, 1), math.clamp(right / screen.X, 0, 1)
	top, bottom = math.clamp(top / screen.Y, 0, 1), math.clamp(bottom / screen.Y, 0, 1)
	local label = model:FindFirstChild("Number", true) :: TextLabel?
	local tag = model:FindFirstChild("Tag") :: BasePart?
	local digits = 0
	if label and tag then
		local up = camera:WorldToViewportPoint(tag.CFrame * Vector3.new(0, tag.Size.Y / 2, -tag.Size.Z / 2)).Y
		local down = camera:WorldToViewportPoint(tag.CFrame * Vector3.new(0, -tag.Size.Y / 2, -tag.Size.Z / 2)).Y
		digits = math.abs(down - up) / screen.Y * label.TextBounds.Y / math.max(label.AbsoluteSize.Y, 1)
	end
	return {
		left = left,
		right = right,
		top = top,
		bottom = bottom,
		area = (right - left) * (bottom - top),
		text = label and label.Text,
		digits = digits,
	}
end

-- The most room it takes, and how far it moves on the screen, over some seconds.
local function watchHeld(seconds: number): any
	local all: any = nil
	local frames, missing, moved = 0, 0, 0
	local first: any = nil
	local untilTime = os.clock() + seconds
	while os.clock() < untilTime do
		RunService.PreSimulation:Wait()
		local now = heldBounds()
		frames += 1
		if not now then
			missing += 1
			continue
		end
		first = first or now
		moved = math.max(moved, math.abs(now.right - first.right), math.abs(now.bottom - first.bottom))
		if not all then
			all = now
		else
			all.left, all.top = math.min(all.left, now.left), math.min(all.top, now.top)
			all.area, all.digits = math.max(all.area, now.area), math.min(all.digits, now.digits)
			all.text = if all.text == now.text then now.text else "changed"
		end
	end
	return { all = all, frames = frames, missing = missing, moved = moved }
end

-- How long a fall in the next seconds keeps the prompts off, and the longest that they were not as they
-- should be: off while down, and on otherwise.
local function watchFall(seconds: number): { off: number, late: number }
	InputController.setForced(true)
	local result = { off = 0, late = 0 }
	local wrongSince: number? = nil
	local last = os.clock()
	local untilTime = last + seconds
	while os.clock() < untilTime do
		RunService.Heartbeat:Wait()
		local now = os.clock()
		local on = ProximityPromptService.Enabled
		if not on then
			result.off += now - last
		end
		last = now
		if on == not Knockdown.isDown(player.Character :: Model) then
			wrongSince = nil
		else
			local since = wrongSince or now
			wrongSince = since
			result.late = math.max(result.late, now - since)
		end
	end
	InputController.setForced(false)
	return result
end

local isDown = Knockdown.isDown

local function answer(question: string, value: any): any
	if question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root and root:IsA("BasePart") then root.Position else nil
	elseif question == "clues" then
		local list = {}
		for id, place in clues do
			list[tostring(id)] = place
		end
		return { list = list, ever = everTold }
	elseif question == "press" then
		return press(value)
	elseif question == "lockers" then
		task.wait(0.3)
		-- With how many lockers this client has, as it may not have streamed in the farthest.
		local here = 0
		for _, part in CollectionService:GetTagged("Locker") do
			here += if part:IsDescendantOf(Workspace) then 1 else 0
		end
		return { on = lockerPrompts(), here = here }
	elseif question == "fall" then
		return watchFall(value)
	elseif question == "deny" then
		cheating = value == true
		-- As a changed client could: its prompts stay on while it is down. Only the prompts are told so. Told to
		-- the movement step too, it would mispredict the body on every step while the prompt is held.
		Knockdown.isDown = if value
			then function(character)
				local caller = debug.info(2, "s") :: string
				return string.find(caller, "TaskController", 1, true) == nil and isDown(character)
			end
			else isDown
	elseif question == "look" then
		return look(value)
	elseif question == "picture" then
		local shown = look(value)
		local prompt = promptOf(value[1], value[2])
		local real = if shown and prompt then realPicture(prompt) else nil
		local picture = if prompt then pictureOf(prompt) else nil
		aim = nil
		InputController.setForced(false)
		return { shown = shown, picture = picture, real = real }
	elseif question == "item" then
		return itemPrompts(value)
	elseif question == "clipping" then
		return clipping()
	elseif question == "watch" then
		return watchHeld(value)
	elseif question == "label" then
		-- The label over a task's item, as this screen shows it.
		local made = Workspace:FindFirstChild("Tasks")
		local folder = made and made:FindFirstChild(tostring(value))
		local label = folder and folder:FindFirstChild("Number", true)
		return if label and label:IsA("TextLabel") then label.Text else nil
	elseif question == "hold" then
		InputController.setForced(value[3])
		local binding = player:WaitForChild(value[1]):WaitForChild(value[2]):WaitForChild("Test") :: InputBinding
		binding:Fire(value[3])
	elseif question == "force" then
		InputController.setForced(value)
	elseif question == "tap" then
		local binding = player:WaitForChild(value[1]):WaitForChild(value[2]):WaitForChild("Test") :: InputBinding
		binding:Fire(true)
		task.wait(0.1)
		binding:Fire(false)
	elseif question == "aim" then
		aim = value
	end
	return true
end

local ask = ReplicatedStorage:WaitForChild("ItemsTestAsk") :: RemoteFunction
ask.OnClientInvoke = answer

local ready = ReplicatedStorage:WaitForChild("ItemsTestReady") :: RemoteEvent
ready:FireServer()
