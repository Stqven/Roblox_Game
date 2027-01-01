-- The one owner of task rules, states and counts. A task type only makes its objects and says what
-- an interaction did: register it with registerType before the round it should first appear in.
--
-- Prompts reach tryHold and tryInteract, which decide everything, so what is wrong with a prompt is
-- put right in wirePrompt alone. A type's hooks must not yield, and everything a type makes goes in
-- task.folder, apart from prompts, which only task.addPrompt makes.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local RateLimiter = require(script.Parent.Parent.RateLimiter)
local PlayerState = require(script.Parent.PlayerState)
local RoundService = require(script.Parent.RoundService)
local RoundState = require(script.Parent.RoundState)
local SpawnService = require(script.Parent.SpawnService)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local SlideState = require(ReplicatedStorage.Shared.Movement.SlideState)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TaskTypes = require(ReplicatedStorage.Shared.TaskTypes)

local TaskService = {}

export type Result = "Complete" | "Progress" | "Mistake" | "Ignored"

export type Task = {
	id: number,
	roundId: number,
	spot: BasePart,
	folder: Folder,
	data: { [string]: any }, -- the type's own state, emptied whenever the task is built again
	place: Vector3, -- where Students are told it is: the spot, unless the type moves it
	clue: TaskTypes.Clue?, -- sent to Students with the place, and never to the Chaser
	-- One prompt for each part. hold is how long E is held, in seconds.
	-- With the attribute OnlyFor set to a UserId, only that player is shown it, and only while they
	-- carry this task: the type sets Carrier on task.folder to the UserId of whoever carries it.
	addPrompt: (part: BasePart, actionText: string, hold: number) -> ProximityPrompt,
}

export type TaskType = {
	name: string,
	spotTag: string, -- the CollectionService tag of the parts a task may stand at
	-- True if a step puts something in the worker's hands. They then keep the task wherever they go,
	-- and can do no other, until they finish it, are caught, leave or fall out of the map. The task is
	-- then built again: cleanup, then setup. For any other type, whoever
	-- comes next carries on from the finished steps.
	carried: boolean,
	setup: (task: Task) -> (), -- must call addPrompt at least once
	interact: (task: Task, player: Player, part: BasePart) -> Result,
	mistake: (task: Task, player: Player) -> (),
	complete: (task: Task, player: Player) -> (),
	cleanup: (task: Task) -> (),
}

type Record = {
	task: Task,
	taskType: TaskType,
	state: TaskTypes.TaskState,
	prompts: { [BasePart]: ProximityPrompt },
	worker: Player?, -- who has it while it is InProgress
	progressed: boolean, -- a step is finished, so losing its worker rebuilds it
	holdPart: BasePart?, -- where the worker is holding E
	holdStartedAt: number,
	holdEndedAt: number?, -- when E was let go, nil while it is held
}

local types: { TaskType } = {}
local records: { [number]: Record } = {}
local random = Random.new()

-- Only counts up, so an id from an old round never names a new task.
local lastId = 0
local done, total = 0, 0
-- Who has been sent the places of this round.
local sent: { [Player]: boolean } = {}
local folder: Folder? = nil
local sweep: RBXScriptConnection? = nil

-- For the line about one Student left with too much to do.
local starters = 0
local counted, reported = false, false
local countedRounds, reportedRounds = 0, 0

-- Runs one hook of a type. False if it failed or yielded, which stops it.
local function callHook(record: Record, hookName: string, hook: any, ...: any): (boolean, any)
	local ok, result = false, nil
	local thread = task.spawn(function(...)
		ok, result = xpcall(hook :: (...any) -> ...any, debug.traceback, ...)
	end, ...)
	local name = `Task type {record.taskType.name}: {hookName}`
	if coroutine.status(thread) ~= "dead" then
		pcall(task.cancel, thread)
		warn(`{name} yielded, so was stopped`)
		return false, nil
	end
	if not ok then
		warn(`{name} failed: {result}`)
		return false, nil
	end
	return true, result
end

local function listPlaces(): { TaskTypes.TaskPlace }
	local places: { TaskTypes.TaskPlace } = {}
	for id, record in records do
		table.insert(places, {
			id = id,
			typeName = record.taskType.name,
			position = record.task.place,
			state = record.state,
			clue = record.task.clue,
		})
	end
	table.sort(places, function(a: TaskTypes.TaskPlace, b: TaskTypes.TaskPlace)
		return a.id < b.id
	end)
	return places
end

-- Only during Playing: until then a Student can still become the Chaser, who must never get them.
local function sendPlaces(newOnly: boolean?)
	if RoundState.getState() ~= "Playing" then
		return
	end
	local remote = Remotes.get("TaskPlaces") :: RemoteEvent
	local places: { TaskTypes.TaskPlace }? = nil
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) == "Student" and not (newOnly and sent[player]) then
			local list = places or listPlaces()
			places = list
			sent[player] = true
			remote:FireClient(player, RoundState.getId(), list)
		end
	end
end

-- Where prompt events come in. All of them are untrusted.
local function wirePrompt(prompt: ProximityPrompt, taskId: number, part: BasePart)
	prompt.PromptButtonHoldBegan:Connect(function(player)
		TaskService.tryHold(player, taskId, part)
	end)
	prompt.PromptButtonHoldEnded:Connect(function(player)
		TaskService.endHold(player, taskId, part)
	end)
	prompt.Triggered:Connect(function(player)
		TaskService.tryInteract(player, taskId, part)
	end)
end

local function addPrompt(record: Record, part: BasePart, actionText: string, hold: number): ProximityPrompt
	if record.prompts[part] then
		error(`{part.Name} already has a prompt for this task`)
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = actionText
	prompt.HoldDuration = hold
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = GameConfig.Tasks.PromptDistance
	prompt.RequiresLineOfSight = true
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OneGlobally
	prompt:SetAttribute("TaskId", record.task.id)
	CollectionService:AddTag(prompt, "TaskPrompt")
	wirePrompt(prompt, record.task.id, part)
	record.prompts[part] = prompt
	prompt.Parent = part
	return prompt
end

local function setUp(record: Record): boolean
	local ok = callHook(record, "setup", record.taskType.setup, record.task)
	if ok and not next(record.prompts) then
		warn(`Task type {record.taskType.name}: setup added no prompt`)
		return false
	end
	return ok
end

-- Removes everything a task made. A type's prompts may be on map parts, so they are removed here.
local function clear(record: Record)
	callHook(record, "cleanup", record.taskType.cleanup, record.task)
	for _, prompt in record.prompts do
		prompt:Destroy()
	end
	table.clear(record.prompts)
	record.task.folder:ClearAllChildren()
	table.clear(record.task.data)
end

-- Whether the worker has something of this task in their hands.
local function isCarried(record: Record): boolean
	return record.taskType.carried and record.progressed and record.worker ~= nil
end

-- Ends a hold. The task is anyone's again, unless its worker is carrying it.
local function free(record: Record)
	record.holdPart = nil
	record.holdEndedAt = nil
	if isCarried(record) then
		return
	end
	record.state = "Available"
	record.worker = nil
end

-- For a worker who was grabbed, left, fell or lost their character, and for an interaction that failed. A
-- task that had moved on is built again. Anything else that ends a worker's turn uses free, which keeps the finished steps.
local function release(record: Record)
	local progressed = record.progressed
	record.progressed = false
	free(record)
	if progressed then
		clear(record)
		if not setUp(record) then
			warn(`Task {record.task.id} could not be built again`)
			clear(record)
		end
	end
	sendPlaces()
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Whether the player is in the pause after a cancelled slide, when they can do nothing.
local function isStandingUp(player: Player): boolean
	local character = player.Character
	return character ~= nil and SlideState.isStandingUp(character)
end

-- By the server's own positions.
local function inReach(player: Player, part: BasePart): boolean
	local root = rootOf(player)
	local reach = GameConfig.Tasks.PromptDistance + GameConfig.Tasks.DistanceTolerance
	return root ~= nil and part:IsDescendantOf(Workspace) and (root.Position - part.Position).Magnitude <= reach
end

-- Knocked down by a crash. The Student is still Alive, and keeps what they carry.
local function isDown(player: Player): boolean
	local character = player.Character
	return character ~= nil and Knockdown.isDown(character)
end

-- The checks that a hold and a trigger share.
local function allowed(player: Player, taskId: number, part: BasePart): (Record?, ProximityPrompt?)
	local record = records[taskId]
	if not record or not RoundService.isOpen(record.task.roundId) then
		return nil, nil
	end
	if PlayerState.getRole(player) ~= "Student" or PlayerState.getStatus(player) ~= "Alive" or isDown(player) then
		return nil, nil
	end
	local prompt = record.prompts[part]
	if not prompt or not inReach(player, part) or isStandingUp(player) then
		return nil, nil
	end
	if record.state == "Complete" or (record.state == "InProgress" and record.worker ~= player) then
		return nil, nil
	end
	for _, other in records do
		if other ~= record and other.worker == player and isCarried(other) then
			return nil, nil
		end
	end
	return record, prompt
end

-- A player has started holding E at a part of a task.
function TaskService.tryHold(player: Player, taskId: number, part: BasePart): boolean
	if not RateLimiter.allow(player, "TaskHold") then
		return false
	end
	local record, prompt = allowed(player, taskId, part)
	if not record or not prompt or prompt.HoldDuration <= 0 then
		return false
	end
	local changed = record.state ~= "InProgress"
	-- One hold at a time, so nobody can keep several tasks from the others.
	for _, other in records do
		if other ~= record and other.worker == player then
			free(other)
			changed = true
		end
	end
	record.state = "InProgress"
	record.worker = player
	record.holdPart = part
	record.holdStartedAt = os.clock()
	record.holdEndedAt = nil
	if changed then
		sendPlaces()
	end
	return true
end

-- A player has let go of E, or finished the hold. Only marked, because the trigger of a finished
-- hold may be right behind: the sweep frees the task after HoldTolerance.
function TaskService.endHold(player: Player, taskId: number, part: BasePart)
	local record = records[taskId]
	if record and record.worker == player and record.holdPart == part and not record.holdEndedAt then
		record.holdEndedAt = os.clock()
	end
end

-- A player has triggered a prompt. True if it was accepted and the type handled it.
function TaskService.tryInteract(player: Player, taskId: number, part: BasePart): boolean
	if not RateLimiter.allow(player, "TaskTrigger") then
		return false
	end
	local record, prompt = allowed(player, taskId, part)
	if not record or not prompt then
		return false
	end
	if prompt.HoldDuration > 0 then
		local tolerance = GameConfig.Tasks.HoldTolerance
		local now = os.clock()
		local ended = record.holdEndedAt
		if record.worker ~= player or record.holdPart ~= part or (ended and now - ended > tolerance) then
			return false
		end
		-- Measured to when E was let go, so the wait for the trigger never lengthens a hold.
		if (ended or now) - record.holdStartedAt < prompt.HoldDuration - tolerance then
			return false
		end
	end
	-- Used up, so another trigger needs another hold.
	record.holdPart = nil
	record.holdEndedAt = nil

	local ok, result = callHook(record, "interact", record.taskType.interact, record.task, player, part)
	if ok and result == "Complete" then
		-- Counted before anything else can run, so one task never counts twice.
		record.state = "Complete"
		record.worker = nil
		done += 1
		RoundState.setTasks(done, total)
		sendPlaces()
		callHook(record, "complete", record.taskType.complete, record.task, player)
		for _, each in record.prompts do
			each.Enabled = false
		end
		-- Last, as the last task ends the round.
		RoundService.checkRound(record.task.roundId)
	elseif ok and result == "Progress" then
		record.progressed = true
		record.state = "InProgress"
		record.worker = player
		free(record)
		sendPlaces()
	elseif ok and result == "Mistake" then
		callHook(record, "mistake", record.taskType.mistake, record.task, player)
		free(record)
		sendPlaces()
	elseif ok and result == "Ignored" then
		free(record)
		sendPlaces()
	else
		if ok then
			warn(`Task type {record.taskType.name}: interact returned {result}`)
		end
		-- It may have stopped halfway through a step, so build the task again.
		record.progressed = true
		release(record)
		return false
	end
	return true
end

-- Whether a worker was grabbed, left, lost their character or fell out of the map. SpawnService brings
-- back someone who fell, still Alive, but without what they carried.
local function lost(player: Player): boolean
	local root = rootOf(player)
	return player.Parent ~= Players
		or not root
		or root.Position.Y < SpawnService.FALL_HEIGHT
		or PlayerState.getStatus(player) ~= "Alive"
end

-- Whether a hold is over without a trigger: E let go, the worker out of reach, knocked down or standing
-- up from a cancelled slide, or a client that started a hold and never finished it.
local function holdStopped(record: Record, player: Player): boolean
	local part = record.holdPart
	if not part then
		return false
	end
	if isDown(player) or isStandingUp(player) then
		return true
	end
	local now = os.clock()
	local ended = record.holdEndedAt
	if ended and now - ended > GameConfig.Tasks.HoldTolerance then
		return true
	end
	local prompt = record.prompts[part]
	local longest = (if prompt then prompt.HoldDuration else 0) + GameConfig.Tasks.HoldGrace
	return now - record.holdStartedAt > longest or not inReach(player, part)
end

-- Prints how often one Student is left with more tasks than one Student is given.
local function checkLastStudent()
	if RoundState.getState() ~= "Playing" or starters <= 1 then
		return
	end
	if not counted then
		counted = true
		countedRounds += 1
	end
	local left = total - done
	if reported or left <= GameConfig.Tasks.PerStudent then
		return
	end
	local still = 0
	for _, player in Players:GetPlayers() do
		local status = PlayerState.getStatus(player)
		if PlayerState.getRole(player) == "Student" and (status == "Alive" or status == "Grabbed") then
			still += 1
		end
	end
	if still == 1 then
		reported = true
		reportedRounds += 1
		print(`Tasks: one Student left with {left} to do ({reportedRounds} of {countedRounds} rounds in this server)`)
	end
end

local function onHeartbeat()
	sendPlaces(true)
	for _, record in records do
		local worker = record.worker
		if record.state == "InProgress" and worker then
			if lost(worker) then
				release(record)
			elseif holdStopped(record, worker) then
				free(record)
				sendPlaces()
			end
		end
	end
	checkLastStudent()
end

-- The parts with a tag, in a random order.
local function spotsFor(tag: string): { BasePart }
	local spots = {}
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
			table.insert(spots, instance)
		end
	end
	random:Shuffle(spots)
	return spots
end

local function newRecord(taskType: TaskType, roundId: number, spot: BasePart, parent: Folder): Record
	lastId += 1
	local own = Instance.new("Folder")
	own.Name = tostring(lastId)
	own.Parent = parent
	local record: Record
	record = {
		task = {
			id = lastId,
			roundId = roundId,
			spot = spot,
			folder = own,
			data = {},
			place = spot.Position,
			clue = nil :: TaskTypes.Clue?,
			addPrompt = function(part: BasePart, actionText: string, hold: number): ProximityPrompt
				return addPrompt(record, part, actionText, hold)
			end,
		},
		taskType = taskType,
		state = "Available",
		prompts = {},
		worker = nil :: Player?,
		progressed = false,
		holdPart = nil :: BasePart?,
		holdStartedAt = 0,
		holdEndedAt = nil :: number?,
	}
	return record
end

-- Makes up to wanted tasks, taking the types in turn and each spot once.
local function makeTasks(roundId: number, wanted: number, parent: Folder)
	local rotation = table.clone(types)
	random:Shuffle(rotation)
	local spots: { [string]: { BasePart } } = {}
	local taken: { [BasePart]: boolean } = {}
	local turn = 0

	local function freeSpot(tag: string): BasePart?
		local list = spots[tag]
		if not list then
			list = spotsFor(tag)
			spots[tag] = list
		end
		while #list > 0 do
			local spot = table.remove(list) :: BasePart
			if not taken[spot] then
				return spot
			end
		end
		return nil
	end

	for _ = 1, wanted do
		local taskType: TaskType? = nil
		local spot: BasePart? = nil
		for _ = 1, #rotation do
			turn = turn % #rotation + 1
			spot = freeSpot(rotation[turn].spotTag)
			if spot then
				taskType = rotation[turn]
				break
			end
		end
		if not taskType or not spot then
			break
		end
		taken[spot :: BasePart] = true
		local record = newRecord(taskType, roundId, spot :: BasePart, parent)
		-- Listed first, so cleanup finds it even if setup never finishes.
		records[record.task.id] = record
		if setUp(record) then
			total += 1
		else
			clear(record)
			record.task.folder:Destroy()
			records[record.task.id] = nil
		end
	end
end

local function startRound(roundId: number)
	done, total = 0, 0
	starters = 0
	counted, reported = false, false
	table.clear(sent)
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) == "Student" and PlayerState.getStatus(player) == "Alive" then
			starters += 1
		end
	end
	local wanted = starters * GameConfig.Tasks.PerStudent
	if #types == 0 or wanted == 0 then
		return
	end

	local made = Instance.new("Folder")
	made.Name = "Tasks"
	made.Parent = Workspace
	folder = made
	makeTasks(roundId, wanted, made)
	if total < wanted then
		warn(`Tasks: wanted {wanted}, made {total}`)
	end
	RoundState.setTasks(done, total)
	if total > 0 then
		sweep = RunService.Heartbeat:Connect(onHeartbeat)
	end
end

local function cleanupRound(roundId: number)
	if sweep then
		sweep:Disconnect()
		sweep = nil
	end
	for _, record in records do
		clear(record)
	end
	table.clear(records)
	if folder then
		folder:Destroy()
		folder = nil
	end
	-- To everyone, whatever their role is by now.
	(Remotes.get("TaskPlaces") :: RemoteEvent):FireAllClients(roundId, {})
end

-- A type registered during a round joins from the next one.
function TaskService.registerType(taskType: TaskType)
	for _, other in types do
		if other.name == taskType.name then
			error(`Task type {taskType.name} is already registered`)
		end
	end
	table.insert(types, taskType)
end

-- Frees whatever a leaver was working on. The sweep still does it for a grab or a lost character.
local function onLeave(player: Player)
	for _, record in records do
		if record.worker == player then
			release(record)
		end
	end
end

function TaskService.start()
	RoundService.register("Tasks", startRound, cleanupRound)
	RoundService.onLeave("Tasks", onLeave)
end

return TaskService
