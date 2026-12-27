-- Test only, built by mask.project.json and never published. Sets up the scene and the states that
-- MaskTestClient checks, and prints PASS and FAIL lines.
--   A plain Play checks what is drawn, with one player as the Chaser.
--   StudioTestService:ExecuteMultiplayerTestAsync(3, 3) runs real rounds and reports each client's mask.
--   MaskHold on Workspace, "Tunnel", "Noise" or "Full", set before Play, holds that state for
--   screenshots and runs nothing by itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local Server = ServerScriptService:WaitForChild("Server")
local Services = Server:WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any
local RoundService = require(Services:WaitForChild("RoundService") :: ModuleScript) :: any
local RoundState = require(Services:WaitForChild("RoundState") :: ModuleScript) :: any

local HELD = 100 -- a minimum no test reaches, so no round starts
-- On the empty baseplate east of the map.
local SPOT = Vector3.new(316, 0, 0)

local passed, failed = 0, 0
local lines: { string } = {}

local function say(text: string)
	table.insert(lines, text)
	print(`[MaskTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

-- Before anything yields, so no round starts until the test asks for one.
Workspace:SetAttribute("RoundMinPlayers", HELD)

local remote = Instance.new("RemoteFunction")
remote.Name = "MaskTestAsk"
remote.Parent = ReplicatedStorage

local ready: { [Player]: boolean } = {}
local finished = false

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

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root :: BasePart?
end

local function standChaser(player: Player)
	PlayerState.setRole(player, "Chaser")
	PlayerState.setStatus(player, "Alive")
	waitFor(30, function()
		return rootOf(player) ~= nil
	end)
	local root = rootOf(player) :: BasePart
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local position = SPOT + Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
	root.Anchored = true
	(player.Character :: Model):PivotTo(CFrame.lookAlong(position, Vector3.zAxis))
	-- As SpawnService marks a character it has placed. No round is open here, so this is 0.
	root.Parent:SetAttribute("SpawnRound", RoundState.getId())
end

remote.OnServerInvoke = function(player: Player, question: unknown, first: any, second: any): any
	if question == "ready" then
		ready[player] = true
	elseif question == "stand" then
		standChaser(player)
	elseif question == "vision" then
		PlayerState.setVision(player, first)
	elseif question == "pair" then
		PlayerState.setRole(player, first)
		PlayerState.setStatus(player, second)
	elseif question == "done" then
		finished = true
	end
	return true
end

-- What every client shows now, against what its role and status call for.
local function report(label: string)
	task.wait(1)
	local state = RoundState.getState()
	for _, player in Players:GetPlayers() do
		local seen = remote:InvokeClient(player, "mask")
		local role, status = PlayerState.getRole(player), PlayerState.getStatus(player)
		local wanted = role == "Chaser" and status == "Alive"
		check(
			`{label}: {player.Name}`,
			seen.enabled == wanted and seen.role == role and seen.status == status,
			`round {state}, {role}, {status}, mask {if seen.enabled then "on" else "off"}`
		)
	end
end

local function waitState(state: string): boolean
	local ok = waitFor(60, function()
		return RoundState.getState() == state
	end)
	if not ok then
		check(`reaches {state}`, false, `still {RoundState.getState()}`)
	end
	return ok
end

local function find(role: string, status: string): Player?
	for _, player in Players:GetPlayers() do
		if PlayerState.getRole(player) == role and PlayerState.getStatus(player) == status then
			return player
		end
	end
	return nil
end

local function kill(player: Player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Health = 0
end

local function rounds()
	Workspace:SetAttribute("RoundAutoRoles", nil)
	Workspace:SetAttribute("RoundSpeed", 1)
	report("lobby, waiting")

	Workspace:SetAttribute("RoundMinPlayers", nil)
	waitState("Intermission")
	report("lobby, intermission")

	waitState("Preparing")
	task.wait(1)
	report("Preparing")
	waitState("Playing")
	report("Playing")

	local chaser = find("Chaser", "Alive") :: Player
	local before = chaser.Character
	chaser:LoadCharacterAsync()
	waitFor(20, function()
		return chaser.Character ~= before and rootOf(chaser) ~= nil
	end)
	report(`Chaser {chaser.Name} given a new character`)

	kill(find("Student", "Alive") :: Player)
	task.wait(1)
	report("one Student Spectating")

	kill(chaser)
	task.wait(1)
	report(`Chaser {chaser.Name} died`)

	RoundService.endRound(RoundState.getId(), "TimeUp")
	waitState("Results")
	report("Results")
	waitState("Intermission")
	report("back in the lobby")

	waitState("Preparing")
	task.wait(1)
	local first = find("Chaser", "Alive")
	if first then
		kill(first)
		task.wait(2)
		report(`Chaser {first.Name} died in Preparing and was replaced`)
	end
	waitState("Playing")
	report("second round Playing")
	RoundService.endRound(RoundState.getId(), "TimeUp")
	Workspace:SetAttribute("RoundMinPlayers", HELD)
	waitState("Results")
	check("a living Chaser reaches Results", find("Chaser", "Alive") ~= nil, "so the next lines cover her")
	report("second round Results")
	waitState("Waiting")
	report("lobby after two rounds")

	local turnedOn = 0
	for _, player in Players:GetPlayers() do
		local seen = remote:InvokeClient(player, "mask")
		turnedOn += seen.turnedOn
		check(
			`{player.Name}'s mask never came on before they were placed`,
			seen.early == 0,
			`{seen.early} of {seen.turnedOn} times`
		)
	end
	-- A Chaser in each of two rounds, so that the check above has something to look at.
	check("the mask came on in both rounds", turnedOn >= 2, `{turnedOn} times`)
end

local function run()
	local expected = StudioTestService:GetTestArgs()
	if type(expected) == "number" then
		waitFor(120, function()
			local count = 0
			for _ in ready do
				count += 1
			end
			return count >= expected
		end)
	else
		waitFor(120, function()
			return next(ready) ~= nil
		end)
		task.wait(8)
	end
	local players = Players:GetPlayers()
	local held = Workspace:GetAttribute("MaskHold")

	if #players >= 3 then
		rounds()
		say(`DONE rounds: {passed} passed, {failed} failed`)
		-- Hands the lines back to whoever started the test from a script.
		if type(expected) == "number" then
			StudioTestService:EndTest(table.concat(lines, "\n"))
		end
		return
	end

	Workspace:SetAttribute("RoundAutoRoles", false)
	local player = players[1]
	standChaser(player)
	if type(held) == "string" then
		PlayerState.setVision(player, held :: any)
		Workspace:GetAttributeChangedSignal("MaskHold"):Connect(function()
			PlayerState.setVision(player, Workspace:GetAttribute("MaskHold") :: any)
		end)
		remote:InvokeClient(player, "hold")
		say(`HOLDING {held}`)
		return
	end
	remote:InvokeClient(player, "solo")
	waitFor(180, function()
		return finished
	end)
end

task.spawn(run)
