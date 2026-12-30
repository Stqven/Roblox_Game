-- Test only, built by roles.project.json and never published. Drives rounds through the real
-- services, with roles assigned by the game, and prints PASS, FAIL or SKIPPED lines. Run it as a
-- multiplayer test with 3 clients, and again with 1. With 6 clients, AC2 runs over six rounds:
--   StudioTestService:ExecuteMultiplayerTestAsync(3, { name = "RolesTest", players = 3 })
-- Add part = "rounds" or part = "lost" to run half of it: the rounds, or the Chaser being lost.
-- The checks that kick a player add a new client to replace them.
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StarterPlayer = game:GetService("StarterPlayer")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local ClientFolder = StarterPlayer:WaitForChild("StarterPlayerScripts"):WaitForChild("Client")
local HudText = require(ClientFolder:WaitForChild("HudText") :: ModuleScript) :: any
local PureTests = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts

local args = StudioTestService:GetTestArgs()
local wantedPlayers = if type(args) == "table" then args.players else 1

local lines: { string } = {}
local passed, failed, skipped = 0, 0, 0
local warnings: { string } = {}
local errors: { string } = {}

local function say(text: string)
	local line = `[RolesTest] {text}`
	table.insert(lines, line)
	print(line)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local function skip(name: string, why: string)
	skipped += 1
	say(`SKIPPED {name}: {why}`)
end

LogService.MessageOut:Connect(function(message, kind)
	if kind == Enum.MessageType.MessageWarning then
		table.insert(warnings, message)
	elseif kind == Enum.MessageType.MessageError then
		table.insert(errors, message)
	end
end)

local function setMinPlayers(count: number)
	Workspace:SetAttribute("RoundMinPlayers", count)
end

local function setSpeed(speed: number)
	Workspace:SetAttribute("RoundSpeed", speed)
end

-- Before anything yields, so no round starts until the test asks for one.
setMinPlayers(HELD)
setSpeed(60)

local report = Instance.new("RemoteEvent")
report.Name = "RolesTestReport"
report.Parent = ReplicatedStorage
local ask = Instance.new("RemoteFunction")
ask.Name = "RolesTestAsk"
ask.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
local unlocks: { [Player]: { [Model]: any } } = {}
local cards: { [Player]: { any } } = {}

report.OnServerEvent:Connect(function(player, kind: any, character: any, data: any)
	if kind == "ready" then
		ready[player] = true
	elseif kind == "unlock" and typeof(character) == "Instance" then
		unlocks[player] = unlocks[player] or {}
		unlocks[player][character :: Model] = data
	elseif kind == "card" then
		cards[player] = cards[player] or {}
		table.insert(cards[player], data)
	elseif kind == "cardGone" then
		local list = cards[player]
		if list and #list > 0 then
			list[#list].lasted = data.lasted
		end
	end
end)

-- The next character loaded for whoever is then the Chaser fails, and so does its second try.
local breakChaser = false
local breakLoads: { [Player]: number } = {}

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character)
		if breakChaser and PlayerState.getRole(player) == "Chaser" then
			breakChaser = false
			breakLoads[player] = 2
		end
		local breaks = breakLoads[player] or 0
		if breaks > 0 then
			breakLoads[player] = breaks - 1
			-- The root part goes before the engine is done, so LoadCharacterAsync raises.
			local root = character:WaitForChild("HumanoidRootPart", 5)
			if root then
				root:Destroy()
			end
		end
	end)
end
Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end

local function players(): { Player }
	return Players:GetPlayers()
end

local function withRole(role: string): { Player }
	local found = {}
	for _, player in players() do
		if PlayerState.getRole(player) == role then
			table.insert(found, player)
		end
	end
	return found
end

local function names(list: { any }): string
	local found = {}
	for _, item in list do
		table.insert(found, if type(item) == "string" then item else item.Name)
	end
	return if #found == 0 then "none" else table.concat(found, ", ")
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- The tag of the spawn pad or Chaser point a character stands on, read from where it really is.
local function spotTag(player: Player): string?
	local root = rootOf(player)
	if not root then
		return nil
	end
	for _, tag in { "StudentSpawn", "ChaserSpawn" } do
		for _, spot in CollectionService:GetTagged(tag) do
			local apart = ((spot :: BasePart).Position - root.Position) * Vector3.new(1, 0, 1)
			if apart.Magnitude < 2 then
				return tag
			end
		end
	end
	return nil
end

local function inRound(player: Player, id: number): boolean
	local character = player.Character
	return character ~= nil and rootOf(player) ~= nil and character:GetAttribute("SpawnRound") == id
end

local function everyoneIn(id: number): boolean
	for _, player in players() do
		if PlayerState.getStatus(player) ~= "Spectating" and not inRound(player, id) then
			return false
		end
	end
	return true
end

-- Who had which role as each round's Playing began.
type Snapshot = {
	chasers: { Player },
	students: number,
	others: number,
	present: { [Player]: boolean },
	chaserPlaced: boolean,
	-- Real seconds from the start of Preparing.
	waited: number,
}
local preparingSince = 0
local snapshots: { [number]: Snapshot } = {}
-- Rounds in which everyone was forced to Student.
local noChaser: { [number]: boolean } = {}

ReplicatedStorage:WaitForChild("RoundState"):GetAttributeChangedSignal("State"):Connect(function()
	if RoundState.getState() == "Preparing" then
		preparingSince = os.clock()
	end
	if RoundState.getState() ~= "Playing" then
		return
	end
	local id = RoundState.getId()
	local snapshot: Snapshot = {
		chasers = withRole("Chaser"),
		students = #withRole("Student"),
		others = #withRole("None"),
		present = {},
		chaserPlaced = false,
		waited = os.clock() - preparingSince,
	}
	for _, player in players() do
		snapshot.present[player] = true
	end
	local chaser = snapshot.chasers[1]
	snapshot.chaserPlaced = chaser ~= nil and inRound(chaser, id) and spotTag(chaser) == "ChaserSpawn"
	snapshots[id] = snapshot
end)

local function waitFor(what: string, seconds: number, condition: () -> boolean)
	local deadline = os.clock() + seconds
	while not condition() do
		if os.clock() > deadline then
			local who = {}
			for _, player in players() do
				table.insert(who, `{player.Name} {player.Presence.Name}, ready {ready[player] == true}`)
			end
			local detail = table.concat(who, "; ")
			error(`Timed out waiting for {what}, state {RoundState.getState()}, players: {detail}`)
		end
		RunService.Heartbeat:Wait()
	end
end

local function waitState(state: string, seconds: number?)
	waitFor(state, seconds or 30, function()
		return RoundState.getState() == state
	end)
end

-- Starts a round, held in Playing until finish() is called, and returns its id. before runs during
-- Preparing, which is sped up unless fullLength.
local function begin(before: ((id: number) -> ())?, fullLength: boolean?): number
	waitState("Waiting")
	setSpeed(60)
	setMinPlayers(1)
	if fullLength then
		waitState("Intermission")
		setSpeed(1)
	end
	waitState("Preparing")
	local id = RoundState.getId()
	-- Takes effect when Playing begins.
	setSpeed(1)
	setMinPlayers(HELD)
	if before then
		before(id)
	end
	waitState("Playing")
	-- For the snapshot, the unlock reports and the movement step.
	task.wait(1)
	return id
end

local function finish()
	setSpeed(60)
	RoundService.endRound(RoundState.getId(), "Test")
	waitState("Waiting")
end

local function waitEveryone(id: number)
	waitFor("every round character", 30, function()
		return everyoneIn(id)
	end)
end

-- AC4 for one player: the server's speed and jump, the pad, and what their client had on.
local function correct(name: string, player: Player)
	local role = PlayerState.getRole(player)
	local chaser = role == "Chaser"
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = rootOf(player)
	if not character or not humanoid or not root then
		check(`{name} {player.Name}`, false, "no character")
		return
	end
	local speed = if chaser then GameConfig.Chaser.WalkSpeed else GameConfig.Student.WalkSpeed
	local wantedTag = if chaser then "ChaserSpawn" else "StudentSpawn"
	check(
		`{name} {player.Name} {role} on the server`,
		math.abs(humanoid.WalkSpeed - speed) < 0.01
			and math.abs(humanoid.JumpHeight - GameConfig.Movement.JumpHeight) < 0.01
			and not root.Anchored
			and spotTag(player) == wantedTag,
		`speed {humanoid.WalkSpeed}, jump {humanoid.JumpHeight}, anchored {root.Anchored}, on {spotTag(player)}`
	)

	-- The report says what was on at the unlock, however late a slow window sends it.
	local seen
	local deadline = os.clock() + 10
	repeat
		seen = unlocks[player] and unlocks[player][character]
		if not seen then
			task.wait(0.1)
		end
	until seen or os.clock() > deadline
	if not seen then
		check(`{name} {player.Name} {role} on the client`, false, "no unlock report")
		return
	end
	check(
		`{name} {player.Name} {role} and one Chaser body at unlock`,
		seen.role == role and seen.looks == #withRole("Chaser"),
		`role {seen.role}, {seen.looks} ChaserLook folders`
	)
	check(`{name} {player.Name} {role} controls at unlock`, seen.canAct == true, `can act {seen.canAct}`)
end

local function rolesCleared(name: string)
	local none = #withRole("None")
	check(`{name} roles cleared`, none == #players(), `{none} of {#players()} are None`)
end

-- As many rounds as players, each played by the same players from fresh counts.
local function turnRounds()
	local same = players()
	local turns: { [Player]: number } = {}
	for number = 1, #same do
		cards = {}
		local id = begin(waitEveryone, true)
		local snapshot = snapshots[id]
		local chaser = snapshot.chasers[1]
		if chaser then
			turns[chaser] = (turns[chaser] or 0) + 1
		end
		check(
			`AC1 round {number}`,
			#snapshot.chasers == 1 and snapshot.students == #same - 1 and snapshot.others == 0,
			`Chaser {names(snapshot.chasers)}, {snapshot.students} Students, {snapshot.others} with no role`
		)
		for _, player in players() do
			correct(`AC4 round {number}`, player)
			local role = PlayerState.getRole(player)
			local gone = os.clock() + 10
			while not (cards[player] and cards[player][1] and cards[player][1].lasted) and os.clock() < gone do
				task.wait(0.1)
			end
			local list = cards[player] or {}
			local card = list[1]
			local wantedGoal = if role == "Chaser" then HudText.ChaserGoal else HudText.StudentGoal
			check(
				`card round {number} {player.Name}`,
				#list == 1
					and card.title == HudText.RoleCardTitle[role]
					and card.goal == wantedGoal
					and card.lasted ~= nil
					and card.lasted > GameConfig.Round.RoleCardTime - 0.1
					and card.lasted < GameConfig.Round.RoleCardTime + 1,
				`{#list} cards, "{card and card.title}" for {card and card.lasted} s`
			)
		end
		finish()
		rolesCleared(`round {number}`)
	end

	local once, detail = true, {}
	for _, player in same do
		once = once and turns[player] == 1
		table.insert(detail, `{player.Name} {turns[player] or 0}`)
	end
	check(`AC2 {#same} rounds`, once, table.concat(detail, ", "))
end

local function serverValues(): { [Player]: string }
	local values = {}
	for _, player in players() do
		values[player] =
			`{PlayerState.getRole(player)} {PlayerState.getStatus(player)} {player:GetAttribute("ForceRole")}`
	end
	return values
end

local function attackAll(stage: string)
	local before = serverValues()
	local calls = 0
	local done = 0
	for _, player in players() do
		task.spawn(function()
			calls += ask:InvokeClient(player, "attack")
			done += 1
		end)
	end
	waitFor("the clients to attack", 15, function()
		return done == #players()
	end)
	task.wait(1)
	local after = serverValues()
	local changed = {}
	for player, value in before do
		if after[player] ~= value then
			table.insert(changed, `{player.Name}: {value} to {after[player]}`)
		end
	end
	check(
		`AC3 {stage}`,
		#changed == 0 and calls > 0 and RoundState.getState() == stage,
		`{calls} remote calls, changed: {names(changed)}`
	)
end

local function attacks()
	begin(function(id)
		waitEveryone(id)
		attackAll("Preparing")
	end, true)
	attackAll("Playing")
	finish()
end

local function forced()
	local first = players()[1]
	first:SetAttribute("ForceRole", "Chaser")
	for number = 1, 2 do
		local id = begin(waitEveryone, true)
		check(
			`forced Chaser round {number}`,
			snapshots[id].chasers[1] == first and #snapshots[id].chasers == 1,
			`Chaser {names(snapshots[id].chasers)}`
		)
		for _, player in players() do
			correct(`AC4 forced round {number}`, player)
		end
		finish()
	end

	for _, player in players() do
		player:SetAttribute("ForceRole", "Student")
	end
	local warned = #warnings
	local id = begin(function(round)
		noChaser[round] = true
		waitEveryone(round)
	end, true)
	local warning = false
	for index = warned + 1, #warnings do
		warning = warning or string.find(warnings[index], "no Chaser", 1, true) ~= nil
	end
	check(
		"everyone forced to Student",
		#snapshots[id].chasers == 0 and snapshots[id].students == #players() and warning,
		`{snapshots[id].students} Students, warned {warning}`
	)
	for _, player in players() do
		correct("AC4 forced Student", player)
	end
	finish()
	for _, player in players() do
		player:SetAttribute("ForceRole", nil)
	end
end

-- Several test windows starting on one computer can lag by many seconds, which would only measure the
-- computer. Each must answer and draw 5 frames within a second, three times running.
local function keepUp()
	for _, player in players() do
		local quick = 0
		waitFor(`{player.Name} to keep up`, 180, function()
			local asked = os.clock()
			ask:InvokeClient(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
	end
end

-- Adds clients until there are this many. False if Studio would not add them.
local function need(count: number): boolean
	if #players() < count then
		local ok, err = pcall(function()
			StudioTestService:AddPlayers(count - #players())
		end)
		if not ok then
			say(`could not add a player: {err}`)
			return false
		end
	end
	local deadline = os.clock() + 180
	while os.clock() < deadline do
		local here = 0
		for _, player in players() do
			if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
				here += 1
			end
		end
		if here >= count then
			keepUp()
			return true
		end
		task.wait(0.2)
	end
	return false
end

-- Takes the Chaser away during Preparing and checks that another player takes over. lose is given
-- the Chaser. ready: the new one must be on a Chaser point when Playing begins.
local outInTime = true
local function lost(name: string, lose: (Player) -> (), kicked: boolean, mustBeReady: boolean, broken: boolean?)
	local old: Player? = nil
	cards = {}
	outInTime = true
	if broken then
		-- Otherwise a load for the lobby, still running from the last round, uses up one of the two breaks.
		-- Living, as the body of whoever died in the last round is still there until then.
		waitState("Waiting")
		waitFor("every lobby character", 30, function()
			for _, player in players() do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if not rootOf(player) or not humanoid or humanoid.Health <= 0 then
					return false
				end
			end
			return true
		end)
	end
	breakChaser = broken == true
	local id = begin(function(round)
		old = withRole("Chaser")[1]
		if not broken then
			waitEveryone(round)
			task.wait(0.5)
			lose(old :: Player)
		end
	end, true)
	breakChaser = false
	local gone = old :: Player
	local snapshot = snapshots[id]
	local new = snapshot.chasers[1]
	if (kicked and snapshot.present[gone]) or not outInTime then
		skip(name, "Playing had already begun")
		finish()
		return
	end

	check(
		`AC1 {name}`,
		#snapshot.chasers == 1 and new ~= gone,
		`was {gone.Name}, Chaser at Playing {names(snapshot.chasers)}`
	)
	if not kicked then
		check(
			`{name}, the old Chaser`,
			PlayerState.getRole(gone) == "None" and PlayerState.getStatus(gone) == "Spectating",
			`{PlayerState.getRole(gone)} {PlayerState.getStatus(gone)}`
		)
	end
	if mustBeReady then
		check(
			`{name}, Playing waited`,
			snapshot.chaserPlaced,
			string.format("new Chaser placed: %s, after %.1f s", tostring(snapshot.chaserPlaced), snapshot.waited)
		)
	end
	if new and new.Parent then
		local arrived = os.clock() + GameConfig.Spawn.LoadTimeout
		while os.clock() < arrived and spotTag(new) ~= "ChaserSpawn" do
			task.wait(0.1)
		end
		task.wait(0.5)
		local seen = new.Character and unlocks[new] and unlocks[new][new.Character :: Model]
		if seen or mustBeReady then
			correct(`AC4 {name}`, new)
		else
			-- Placed after Playing began, so it was never anchored.
			local root = rootOf(new)
			check(
				`{name}, late arrival`,
				spotTag(new) == "ChaserSpawn" and root ~= nil and not root.Anchored,
				`on {spotTag(new)}`
			)
		end
		local list = cards[new] or {}
		local card = list[#list]
		check(
			`{name}, new card`,
			card ~= nil and card.title == HudText.RoleCardTitle.Chaser,
			`{#list} cards, last "{card and card.title}"`
		)
	end
	finish()
	rolesCleared(name)
end

local function kickBefore(seconds: number): (Player) -> ()
	return function(player)
		waitFor("the end of Preparing", 10, function()
			return RoundState.getState() ~= "Preparing"
				or Workspace:GetServerTimeNow() >= RoundState.getEndTime() - seconds
		end)
		-- With slow test windows, Preparing can be over by now. The case is then skipped.
		if RoundState.getState() == "Preparing" then
			player:Kick("test")
		end
	end
end

local function chaserLost()
	if wantedPlayers < 2 then
		skip("Chaser lost", "needs two players")
		return
	end
	lost("Chaser dies", function(player)
		((player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid).Health = 0
	end, false, true)
	lost("Chaser fails to load", function() end, false, true, true)
	-- A kick takes a second or more to land, so these take the Chaser out directly, in the last frames.
	for _, seconds in { 0.05, 0.02, 0 } do
		for try = 1, 3 do
			lost(`Chaser out {seconds} s before the end`, function(player)
				waitFor("the end of Preparing", 10, function()
					return RoundState.getState() ~= "Preparing"
						or Workspace:GetServerTimeNow() >= RoundState.getEndTime() - seconds
				end)
				outInTime = RoundState.getState() == "Preparing"
				if outInTime then
					PlayerState.setStatus(player, "Spectating")
				end
			end, false, true)
			-- A slow window can use up all of Preparing.
			if outInTime then
				break
			elseif try < 3 then
				say("  trying that again")
			end
		end
	end
	local kicks: { { any } } = {
		{
			"Chaser leaves early",
			function(player: Player)
				player:Kick("test")
			end,
			true,
		},
		{ "Chaser leaves late", kickBefore(2), true },
	}
	for _, kick in kicks do
		if not need(3) then
			skip(kick[1], "needs three players")
			continue
		end
		lost(kick[1], kick[2], true, kick[3])
	end
end

local function run()
	PureTests(check)

	ReplicatedStorage:WaitForChild("RoundState")
	waitState("Waiting")
	waitFor(`{wantedPlayers} clients`, 180, function()
		local count = 0
		for _, player in players() do
			if ready[player] and player.Presence == Enum.PlayerPresence.Connected then
				count += 1
			end
		end
		return count >= wantedPlayers
	end)
	say(`{#players()} clients`)
	keepUp()

	-- First, while nobody has had a turn.
	local part = if type(args) == "table" then args.part else nil
	if part ~= "lost" then
		turnRounds()
		attacks()
		forced()
	end
	if part ~= "rounds" then
		chaserLost()
	end

	local bad = {}
	local count = 0
	for id, snapshot in snapshots do
		count += 1
		if #snapshot.chasers ~= (if noChaser[id] then 0 else 1) then
			table.insert(bad, `round {id} had {#snapshot.chasers}`)
		end
	end
	check("AC1 every round", #bad == 0, `{count} rounds, wrong: {names(bad)}`)
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
check("no script errors", #errors == 0, `{#errors} errors {table.concat(errors, " | ")}`)
say(`{#warnings} warnings: {table.concat(warnings, " | ")}`)
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)

-- Ends the session only when the test was launched for this.
if type(args) == "table" and args.name == "RolesTest" then
	task.wait(1)
	StudioTestService:EndTest(table.concat(lines, "\n"))
end
