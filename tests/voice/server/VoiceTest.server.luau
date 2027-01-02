-- Test only, built by voice.project.json and never published. Checks the proximity voice setup with real
-- players, but no real voices. Press Play for the checks with one player. Then run it as a multiplayer test
-- with 4 players. With 3 it skips the checks that need two spectators.
--   StudioTestService:ExecuteMultiplayerTestAsync(4, 4)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local TextChatService = game:GetService("TextChatService")
local VoiceChatService = game:GetService("VoiceChatService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any
local pure = require(script.Parent:WaitForChild("PureTests") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
local FULL, SILENT = GameConfig.Sound.VoiceFullRadius, GameConfig.Sound.VoiceRadius
local DISTANCES = { 5, 25, 49, 50, 51, 60 }
local SETTLE = 0.5 -- s for a change to be applied and replicated

local arguments = StudioTestService:GetTestArgs()
local wanted = if type(arguments) == "number" then arguments else 1
local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[VoiceTest] {text}`)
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

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)
Workspace:SetAttribute("RoundSpeed", 60)

local ask = Instance.new("RemoteFunction")
ask.Name = "VoiceTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "VoiceTestReady"
ready.Parent = ReplicatedStorage
local readyPlayers: { Player } = {}
ready.OnServerEvent:Connect(function(player)
	if not table.find(readyPlayers, player) then
		table.insert(readyPlayers, player)
	end
end)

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

local function keepUp(player: Player)
	local quick = 0
	if
		not waitFor(180, function()
			local asked = os.clock()
			question(player, "frames")
			quick = if os.clock() - asked < 1 then quick + 1 else 0
			return quick >= 3
		end)
	then
		error(`{player.Name} never kept up`)
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function devicesOf(player: Player): { AudioDeviceInput }
	local list = {}
	for _, child in player:GetChildren() do
		if child:IsA("AudioDeviceInput") then
			table.insert(list, child)
		end
	end
	return list
end

local function emittersOf(player: Player): { AudioEmitter }
	local list = {}
	local character = player.Character
	if character then
		for _, instance in character:GetDescendants() do
			if instance:IsA("AudioEmitter") and instance.Name == "VoiceEmitter" then
				table.insert(list, instance)
			end
		end
	end
	return list
end

local function accessOf(player: Player): string
	local device = devicesOf(player)[1]
	if not device then
		return "no device"
	end
	local list = table.clone(device:GetUserIdAccessList())
	table.sort(list)
	return table.concat(list, ",")
end

local function idsOf(players: { Player }): string
	local ids = {}
	for _, player in players do
		table.insert(ids, player.UserId)
	end
	table.sort(ids)
	return table.concat(ids, ",")
end

-- The microphones wired into that player's output, by owner's id, as the server has them.
local function outputOf(player: Player): (boolean, string)
	local output = player:FindFirstChild("VoiceOutput") :: AudioDeviceOutput?
	local ids = {}
	if output then
		for _, child in output:GetChildren() do
			if child:IsA("Wire") then
				local source = child.SourceInstance
				local owner = source and source:IsA("AudioDeviceInput") and source.Player
				table.insert(ids, if owner then tostring(owner.UserId) else "nothing")
			end
		end
	end
	table.sort(ids)
	return output ~= nil and output.Player == player, table.concat(ids, ",")
end

-- One device, and an emitter with its wire in the root part, as they should be.
local function wiredUp(player: Player): (boolean, string)
	local devices, emitters = devicesOf(player), emittersOf(player)
	local device, emitter = devices[1], emitters[1]
	local wire = emitter and emitter:FindFirstChildOfClass("Wire")
	local ok = #devices == 1
		and #emitters == 1
		and emitter.Parent == rootOf(player)
		and wire ~= nil
		and wire.SourceInstance == device
		and wire.TargetInstance == emitter
	return ok, `{#devices} devices, {#emitters} emitters, wire {wire ~= nil}`
end

-- The rule that matters most, on every step of the server: nothing leads from a spectator's microphone to
-- anyone still in. A change of status is given two steps to be applied.
local since: { [Player]: number } = {}
local broken: { string } = {}
local watched = 0
local function outFor(player: Player): boolean
	return PlayerState.getStatus(player) == "Spectating"
end
RunService.PostSimulation:Connect(function()
	local players = Players:GetPlayers()
	for _, player in players do
		-- Positive counts the steps spent Spectating, negative the steps spent still in.
		local count = since[player] or 0
		since[player] = if outFor(player) then math.max(count, 0) + 1 else math.min(count, 0) - 1
	end
	local function settledIn(player: Player): boolean
		return (since[player] or 0) < -2
	end
	local function report(text: string)
		if #broken < 5 then
			table.insert(broken, text)
		end
	end
	for _, speaker in players do
		if (since[speaker] or 0) <= 2 then
			continue
		end
		watched += 1
		if #emittersOf(speaker) > 0 then
			report(`{speaker.UserId} has an emitter`)
		end
		for _, device in devicesOf(speaker) do
			local access = device:GetUserIdAccessList()
			for _, listener in players do
				if settledIn(listener) and table.find(access, listener.UserId) then
					report(`{speaker.UserId} lists {listener.UserId}`)
				end
			end
			for _, item in device:GetConnectedWires("Output") do
				local wire = item :: Wire
				local target = wire.TargetInstance
				if target and target:IsA("AudioEmitter") then
					report(`{speaker.UserId} is wired to {target:GetFullName()}`)
				elseif target and target:IsA("AudioDeviceOutput") then
					local owner = target.Player
					if not owner or settledIn(owner) then
						report(`{speaker.UserId} is wired to {target:GetFullName()}`)
					end
				end
			end
		end
	end
end)

local function expectedLoudness(distance: number): number
	local share = math.clamp((SILENT - distance) / (SILENT - FULL), 0, 1)
	return share * share
end

-- What the listener's screen gives for the speaker's emitter at each distance.
local function judgeLoudness(name: string, listener: Player, speaker: Player)
	local answer = question(listener, "loudness", { userId = speaker.UserId, distances = DISTANCES })
	if not answer.readings then
		check(name, false, answer.problem)
		return
	end
	local ok, told = true, {}
	for index, distance in DISTANCES do
		local reading = answer.readings[index]
		local want = expectedLoudness(distance)
		local close = if distance >= SILENT
			then reading.heard < 0.0001
			elseif want < 0.01 then reading.heard < 0.005
			else math.abs(reading.heard - want) < 0.02
		ok = ok and close and math.abs(reading.at - distance) < 0.5
		table.insert(told, string.format("%.2f studs %.4f (%.4f)", reading.at, reading.heard, want))
	end
	check(name, ok, table.concat(told, ", "))
end

local function onePlayer(player: Player)
	-- The engine may not let a game script read these. Then the line is skipped, and they have to be looked at
	-- in Studio, in the Properties window.
	local settings: { { any } } = {
		{ VoiceChatService, "UseAudioApi", Enum.AudioApiRollout.Enabled },
		{ VoiceChatService, "EnableDefaultVoice", false },
		{ TextChatService, "ChatVersion", Enum.ChatVersion.TextChatService },
	}
	for _, setting in settings do
		local readable, value = pcall(function()
			return setting[1][setting[2]]
		end)
		local name = `{setting[2]} is {setting[3]}`
		if readable then
			check(name, value == setting[3], tostring(value))
		else
			skip(name, `a script can't read it: {value}`)
		end
	end

	waitFor(30, function()
		return rootOf(player) ~= nil and #emittersOf(player) == 1
	end)
	task.wait(SETTLE)
	local device = devicesOf(player)[1]
	check(
		"one microphone, theirs, that only those allowed may hear",
		#devicesOf(player) == 1
			and device.Name == "AudioDeviceInput"
			and device.Player == player
			and device.AccessType == Enum.AccessModifierType.Allow
			and accessOf(player) == tostring(player.UserId),
		`{#devicesOf(player)} devices, list {accessOf(player)}`
	)
	local right, detail = wiredUp(player)
	check("an emitter in the root part, wired from it on the server", right, detail)
	local emitter = emittersOf(player)[1]
	local bounds = emitter.DistanceAttenuationBounds
	check(
		"it fades with distance between the two radiuses",
		emitter.DistanceAttenuationMode == Enum.DistanceAttenuationMode.LinearSquared
			and bounds.Min == FULL
			and bounds.Max == SILENT,
		`{emitter.DistanceAttenuationMode.Name}, {bounds.Min} to {bounds.Max}`
	)
	local own = question(player, "wire", player.UserId)
	check(
		"their own screen has no wire to hear themselves by",
		own.emitter and not own.wire,
		`emitter {own.emitter}, wire {own.wire}`
	)
	judgeLoudness("AC1 how loud it is at each distance", player, player)

	local character = player.Character
	PlayerState.setStatus(player, "Spectating")
	task.wait(SETTLE)
	local has, heard = outputOf(player)
	check(
		"AC2 a spectator has no emitter, though the body stays",
		player.Character == character and rootOf(player) ~= nil and #emittersOf(player) == 0,
		`{#emittersOf(player)} emitters, same body {player.Character == character}`
	)
	check("and an output with nobody else in it", has and heard == "", `output {has}, wired from "{heard}"`)
	PlayerState.setStatus(player, "Lobby")
	task.wait(SETTLE)
	check(
		"back in, the emitter returns and the output goes",
		wiredUp(player) and player:FindFirstChild("VoiceOutput") == nil,
		`{select(2, wiredUp(player))}`
	)

	local old, oldCharacter = emittersOf(player)[1], player.Character
	local humanoid = (oldCharacter :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Health = 0
	local replaced = waitFor(30, function()
		return player.Character ~= oldCharacter and rootOf(player) ~= nil
	end)
	task.wait(1)
	local again, told = wiredUp(player)
	check(
		"a new body gets one new emitter, and the old one is gone",
		replaced and again and emittersOf(player)[1] ~= old and old.Parent == nil,
		`replaced {replaced}, {told}, old parent {old.Parent}`
	)
	own = question(player, "wire", player.UserId)
	check("and no wire to hear themselves by", own.emitter and not own.wire, `emitter {own.emitter}, wire {own.wire}`)
end

local function begin(roles: { [Player]: string })
	waitState("Waiting")
	for player, role in roles do
		PlayerState.setRole(player, role)
	end
	Workspace:SetAttribute("RoundMinPlayers", 1)
	waitState("Intermission")
	Workspace:SetAttribute("RoundSpeed", 1)
	waitState("Preparing")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Playing")
	-- The checks take longer than a round.
	local state = ReplicatedStorage:WaitForChild("RoundState")
	state:SetAttribute("EndTime", Workspace:GetServerTimeNow() + 900)
	task.wait(1)
end

-- Side by side in a hallway, so that every screen has every body loaded.
local function gather(players: { Player })
	for index, player in players do
		local character = player.Character :: Model
		local root = rootOf(player) :: BasePart
		local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
		local position = Vector3.new(-34 + 4 * index, humanoid.HipHeight + root.Size.Y / 2 + 0.1, 39)
		character:PivotTo(CFrame.new(position) * root.CFrame.Rotation)
	end
	for _, player in players do
		waitFor(30, function()
			local seen = question(player, "where")
			local root = rootOf(player)
			return seen ~= nil and root ~= nil and ((seen - root.Position) * Vector3.new(1, 0, 1)).Magnitude < 0.5
		end)
	end
	task.wait(1)
end

-- Every listener's screen has a wire for every other player still in.
local function hearTheLiving(name: string, listeners: { Player }, living: { Player })
	for _, listener in listeners do
		local ok, told = true, {}
		for _, speaker in living do
			if speaker ~= listener then
				local seen = question(listener, "wire", speaker.UserId)
				ok = ok and seen.emitter and seen.wire
				table.insert(told, `{speaker.UserId}: emitter {seen.emitter}, wire {seen.wire}`)
			end
		end
		check(`{name}: {listener.Name} is wired for each other player still in`, ok, table.concat(told, ". "))
	end
end

local function neverTheSpectators(name: string, living: { Player }, out: { Player })
	local ids = {}
	for _, player in out do
		table.insert(ids, player.UserId)
	end
	for _, listener in living do
		local seen = question(listener, "reach", ids)
		check(
			`AC2 {name}: nothing from a spectator reaches {listener.Name}`,
			seen.devices == #out and #seen.bad == 0 and #seen.listed == 0,
			`{seen.devices} of {#out} microphones, {table.concat(seen.bad, ". ")} {table.concat(seen.listed, ". ")}`
		)
	end
	for _, speaker in out do
		check(
			`AC2 {name}: {speaker.Name}'s list has the spectators only`,
			accessOf(speaker) == idsOf(out),
			`{accessOf(speaker)}, wanted {idsOf(out)}`
		)
	end
end

-- Every spectator's output holds the other spectators, on the server and on their own screen.
local function spectatorsHearEachOther(name: string, out: { Player })
	for _, listener in out do
		local others = table.clone(out)
		table.remove(others, table.find(others, listener) :: number)
		local wantedIds = idsOf(others)
		local has, onServer = outputOf(listener)
		local onScreen = table.concat(question(listener, "outputs"), ",")
		check(
			`{name}: {listener.Name} hears the other spectators and not themselves`,
			has and onServer == wantedIds and onScreen == wantedIds,
			`server "{onServer}", their screen "{onScreen}", wanted "{wantedIds}"`
		)
	end
end

-- Nothing left over from anyone: lists of present players only, and no wire from nowhere.
local function nothingLeft(gone: number)
	local problems = {}
	for _, player in Players:GetPlayers() do
		for _, device in devicesOf(player) do
			if table.find(device:GetUserIdAccessList(), gone) then
				table.insert(problems, `{player.UserId} still lists them`)
			end
		end
		local _, heard = outputOf(player)
		if string.find(heard, "nothing", 1, true) or table.find(string.split(heard, ","), tostring(gone)) then
			table.insert(problems, `{player.UserId}'s output has "{heard}"`)
		end
		for _, emitter in emittersOf(player) do
			local wire = emitter:FindFirstChildOfClass("Wire")
			if not wire or not wire.SourceInstance then
				table.insert(problems, `{player.UserId}'s emitter has no source`)
			end
		end
	end
	check("a leaver leaves no wire or id behind", #problems == 0, table.concat(problems, ". "))
end

local function lateJoiner(out: { Player })
	local before = #readyPlayers
	local ok, err = pcall(function()
		StudioTestService:AddPlayers(1)
	end)
	if not ok or not waitFor(90, function()
		return #readyPlayers > before
	end) then
		skip("a late joiner", if ok then "no new client within 90 s" else `could not add a player: {err}`)
		return
	end
	local joiner = readyPlayers[#readyPlayers]
	keepUp(joiner)
	waitFor(30, function()
		return rootOf(joiner) ~= nil and #emittersOf(joiner) == 1
	end)
	task.wait(1)
	local right, detail = wiredUp(joiner)
	check("a late joiner gets a microphone and an emitter", right, detail)
	local everyone = Players:GetPlayers()
	local missing = {}
	for _, player in everyone do
		local device = devicesOf(player)[1]
		local list = if device then device:GetUserIdAccessList() else {}
		if not table.find(out, player) and not table.find(list, joiner.UserId) then
			table.insert(missing, player.UserId)
		end
	end
	check(
		"those still in let the late joiner hear them",
		#missing == 0 and accessOf(joiner) == idsOf(everyone),
		`not listed by {table.concat(missing, ",")}, their own list {accessOf(joiner)}`
	)
	if #out > 0 then
		neverTheSpectators("a late joiner", { joiner }, out)
	else
		skip("the late joiner and the spectators", "needs 4 players")
	end
end

local function multiplayer(players: { Player })
	local roles: { [Player]: string } = {}
	for index, player in players do
		roles[player] = if index == 1 then "Chaser" else "Student"
	end
	begin(roles)
	gather(players)

	for _, player in players do
		local right, detail = wiredUp(player)
		check(
			`all in: {player.Name} is wired up, and everyone may hear them`,
			right and accessOf(player) == idsOf(players),
			`{detail}, list {accessOf(player)}`
		)
		local own = question(player, "wire", player.UserId)
		check(
			`all in: {player.Name} can't hear themselves`,
			own.emitter and not own.wire,
			`emitter {own.emitter}, wire {own.wire}`
		)
	end
	hearTheLiving("all in", players, players)
	for index, listener in players do
		local speaker = players[index % #players + 1]
		judgeLoudness(`AC1 how loud {speaker.Name} is to {listener.Name} at each distance`, listener, speaker)
	end

	local reset, caught = players[2], if #players >= 4 then players[3] else nil
	local out: { Player } = { reset }
	local body = reset.Character
	local humanoid = (body :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Health = 0
	waitFor(10, function()
		return PlayerState.getStatus(reset) == "Spectating"
	end)
	task.wait(0.2)
	check(
		"AC2 a reset body has no emitter",
		body ~= nil and body.Parent ~= nil and reset.Character == body and #emittersOf(reset) == 0,
		`body still there {body ~= nil and body.Parent ~= nil}, {#emittersOf(reset)} emitters`
	)
	if caught then
		-- As HoldService ends a throw.
		PlayerState.setStatus(caught, "Grabbed")
		local counted = RoundService.catchStudent(RoundState.getId(), caught)
		if caught.Character then
			caught.Character:Destroy()
		end
		table.insert(out, caught)
		check("set up: the catch counts", counted, tostring(PlayerState.getStatus(caught)))
	end
	task.wait(1)

	local living = {}
	for _, player in players do
		if not table.find(out, player) then
			table.insert(living, player)
		end
	end
	neverTheSpectators("two out", living, out)
	for _, player in living do
		check(
			`those still in: {player.Name} may still be heard by everyone`,
			wiredUp(player) and accessOf(player) == idsOf(players),
			`{select(2, wiredUp(player))}, list {accessOf(player)}`
		)
	end
	hearTheLiving("with spectators", living, living)
	if caught then
		spectatorsHearEachOther("two out", out)
	else
		skip("spectators hearing each other", "needs 4 players")
	end

	-- A spectator leaves, so that the round goes on.
	local leaver = caught or reset
	local gone = leaver.UserId
	leaver:Kick("test")
	local left = waitFor(20, function()
		return leaver.Parent == nil
	end)
	task.wait(1)
	check("set up: the leaver left", left, tostring(leaver.Parent))
	table.remove(out, table.find(out, leaver) :: number)
	table.remove(readyPlayers, table.find(readyPlayers, leaver) :: number)
	nothingLeft(gone)
	if caught then
		spectatorsHearEachOther("after a leaver", out)
	end

	lateJoiner(out)

	check("set up: the round ran until the end", RoundState.getState() == "Playing", RoundState.getState())
	RoundService.endRound(RoundState.getId(), "Test")
	Workspace:SetAttribute("RoundSpeed", 60)
	local state = ReplicatedStorage:WaitForChild("RoundState")
	state:SetAttribute("EndTime", 0)
	waitState("Waiting")
	waitFor(30, function()
		for _, player in Players:GetPlayers() do
			if PlayerState.getStatus(player) ~= "Lobby" or #emittersOf(player) ~= 1 then
				return false
			end
		end
		return true
	end)
	task.wait(1)
	local everyone = Players:GetPlayers()
	for _, player in everyone do
		local right, detail = wiredUp(player)
		check(
			`after the round: {player.Name} is heard by everyone again, with no output`,
			right and player:FindFirstChild("VoiceOutput") == nil and accessOf(player) == idsOf(everyone),
			`{detail}, list {accessOf(player)}, output {player:FindFirstChild("VoiceOutput") ~= nil}`
		)
	end
end

local function run()
	pure(check)
	if not waitFor(180, function()
		return #readyPlayers >= wanted
	end) then
		error(`Timed out waiting for {wanted} clients, {#readyPlayers} ready`)
	end
	for _, player in readyPlayers do
		keepUp(player)
	end
	if wanted == 1 then
		onePlayer(readyPlayers[1])
		skip("everything between players", "needs a multiplayer test with 3 or 4 players")
	elseif wanted >= 3 then
		multiplayer(table.clone(readyPlayers))
	else
		skip("everything with players", "run with 1, 3 or 4 players")
	end
	if wanted >= 3 then
		check(
			"AC2 on every server step, nothing led from a spectator to someone still in",
			watched > 0 and #broken == 0,
			`{watched} spectator steps checked. {table.concat(broken, ". ")}`
		)
	end
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("the test ran to the end", false, tostring(err))
end
say(`{passed} passed, {failed} failed, {skipped} skipped`)
