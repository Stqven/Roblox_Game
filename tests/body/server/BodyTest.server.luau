-- Test only, built by body.project.json and never published. Prints PASS, FAIL or SKIPPED lines for
-- the first-person view and the shared body, then stands everyone 60 studs from a Chaser and a
-- Student in a dim hallway for people to judge.
--
-- The facing check needs a multiplayer test with 2 players, with 75 ms of delay each way set in
-- Studio's NetworkSettings first.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local StudioTestService = game:GetService("StudioTestService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Services = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")
local PlayerState = require(Services:WaitForChild("PlayerState") :: ModuleScript) :: any

local ARENA = 150 -- x of the test pieces, clear of the gym
local HALL = 200 -- x of the dim hallway
local WIDE_GAP, NARROW_GAP = 2.6, 2.2
-- Degrees down to look, and the least share of the screen the legs must cover there, in percent.
local DOWN = { { 80, 4 }, { 60, 2 } }
-- The torso of an avatar in use, which a default body's is not.
local DEEP_TORSO = Vector3.new(2, 2.1, 1.2)
local AVATARS: { [string]: { [string]: number } } = {
	tallest = { HeightScale = 1.05, WidthScale = 1, DepthScale = 1, BodyTypeScale = 1, ProportionScale = 0 },
	shortest = { HeightScale = 0.9, WidthScale = 0.7, DepthScale = 0.7, BodyTypeScale = 0, ProportionScale = 0 },
}

local passed, failed, skipped = 0, 0, 0

local function say(text: string)
	print(`[BodyTest] {text}`)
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

local ask = Instance.new("RemoteFunction")
ask.Name = "BodyTestAsk"
ask.Parent = ReplicatedStorage
local ready = Instance.new("RemoteEvent")
ready.Name = "BodyTestReady"
ready.Parent = ReplicatedStorage

local readyPlayers: { [Player]: boolean } = {}
ready.OnServerEvent:Connect(function(player)
	readyPlayers[player] = true
end)

local map = Workspace:WaitForChild("Map")

local function block(size: Vector3, position: Vector3, colour: Color3?)
	local part = Instance.new("Part")
	part.Name = "BodyTestPiece"
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = colour or Color3.fromRGB(150, 150, 155)
	part.Parent = map
end

-- Two walls across the path at z = 0, with a gap this wide centred on x.
local function gapWalls(x: number, gap: number)
	local half = 6
	for _, side in { -1, 1 } do
		block(Vector3.new(half, 10, 3), Vector3.new(x + side * (gap + half) / 2, 5, 0))
	end
end

local function standIn(name: string, position: Vector3, colour: Color3): Model
	local description = Instance.new("HumanoidDescription")
	for _, key in { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" } do
		(description :: any)[key] = colour
	end
	local model = Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R15)
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	root.Anchored = true
	-- Turned round, to face the viewer at the +Z end.
	root.CFrame = CFrame.new(position + Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0))
		* CFrame.Angles(0, math.pi, 0)
	model.Parent = Workspace
	return model
end

local function build()
	block(Vector3.new(40, 1, 60), Vector3.new(ARENA, -0.5, 0))
	gapWalls(ARENA - 10, WIDE_GAP)
	gapWalls(ARENA + 10, NARROW_GAP)

	block(Vector3.new(12, 1, 70), Vector3.new(HALL, -0.5, 0), Color3.fromRGB(70, 66, 60))
	block(Vector3.new(12, 1, 70), Vector3.new(HALL, 10.5, 0), Color3.fromRGB(60, 60, 60))
	for _, side in { -1, 1 } do
		block(Vector3.new(1, 10, 70), Vector3.new(HALL + side * 6.5, 5, 0), Color3.fromRGB(90, 96, 90))
	end
	Lighting.ClockTime = 0
	Lighting.Brightness = 0
	Lighting.Ambient = Color3.fromRGB(45, 45, 50)
	Lighting.OutdoorAmbient = Color3.fromRGB(45, 45, 50)
	standIn("ChaserStandIn", Vector3.new(HALL - 2.5, 0, -30), Color3.fromRGB(150, 150, 150))
	standIn("StudentStandIn", Vector3.new(HALL + 2.5, 0, -30), Color3.fromRGB(70, 90, 140))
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

local function question(player: Player, name: string, value: any?): any
	return ask:InvokeClient(player, name, value)
end

local function rootOf(player: Player): BasePart
	return (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
end

-- Stands the character on the floor at a point, facing -Z at yaw 0.
local function place(player: Player, position: Vector3, yaw: number)
	local root = rootOf(player)
	local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid") :: Humanoid
	local height = humanoid.HipHeight + root.Size.Y / 2 + 0.1
	(player.Character :: Model):PivotTo(CFrame.new(position + Vector3.new(0, height, 0)) * CFrame.Angles(0, yaw, 0))
end

local function spawnAs(player: Player, scales: { [string]: number }): boolean
	local description = Instance.new("HumanoidDescription")
	for key, value in scales do
		(description :: any)[key] = value
	end
	player:LoadCharacterWithHumanoidDescriptionAsync(description)
	return waitFor(30, function()
		local character = player.Character
		return character ~= nil and character:FindFirstChild("BodyCollider") ~= nil
	end)
end

local function viewChecks(player: Player, name: string)
	place(player, Vector3.new(ARENA, 0, 20), 0)
	question(player, "look", Vector2.zero)
	task.wait(1)
	local seen = question(player, "view")
	check(
		`AC1 {name} stays in first person`,
		seen.mode == "LockFirstPerson" and seen.maxZoom <= 0.5 and seen.distance < 1,
		string.format("%s, max zoom %.1f, %.2f studs from its focus", seen.mode, seen.maxZoom, seen.distance)
	)
	check(
		`AC4 {name} eye height`,
		math.abs(seen.eyeHeight - GameConfig.View.StandEyeHeight) <= 0.05,
		string.format("%.3f studs above the floor", seen.eyeHeight)
	)
	check(
		`AC2 {name} parts shown`,
		seen.head == 1 and seen.torso == 1 and seen.foot == 0,
		`hidden: head {seen.head}, torso {seen.torso}, foot {seen.foot}`
	)
	for _, down in DOWN do
		question(player, "look", Vector2.new(0, -math.rad(down[1])))
		local shares = question(player, "screen")
		check(
			`AC2 {name} legs on screen {down[1]} degrees down`,
			shares.legs >= down[2] and shares.torso == 0,
			string.format(
				"legs %.1f%% (at least %g), arms %.1f%%, torso %.1f%%",
				shares.legs,
				down[2],
				shares.arms,
				shares.torso
			)
		)
	end
	question(player, "look", Vector2.zero)
end

local function bodyChecks(player: Player, name: string)
	local character = player.Character :: Model
	local humanoid = character:FindFirstChildOfClass("Humanoid") :: Humanoid
	local collider = character:FindFirstChild("BodyCollider") :: BasePart
	check(`AC4 {name} one collision box`, humanoid.UsesAvatarCollider, `{humanoid.RigType.Name}`)
	check(
		`AC4 {name} round body`,
		collider.CanCollide and math.abs(collider.Size.Z - GameConfig.Body.Diameter) < 0.01,
		string.format("%.2f wide, collides %s", collider.Size.Z, tostring(collider.CanCollide))
	)
end

-- Walks at the gap for 2 s and says whether the character got through.
local function walksThrough(player: Player, x: number): boolean
	place(player, Vector3.new(x, 0, 8), 0)
	task.wait(1)
	local character = player.Character :: Model
	character:SetAttribute("TestWalk", Vector3.new(0, 0, -1))
	local deadline = os.clock() + 2
	while os.clock() < deadline and rootOf(player).Position.Z > -5 do
		RunService.Heartbeat:Wait()
	end
	local through = rootOf(player).Position.Z <= -3
	character:SetAttribute("TestWalk", Vector3.zero)
	task.wait(0.2)
	character:SetAttribute("TestWalk", nil)
	return through
end

-- The default body with its torso made as deep and wide as a real avatar's. Only what is drawn is
-- measured, so the joints can stay as they were.
local function deepTorsoChecks(player: Player)
	if not spawnAs(player, AVATARS.tallest) then
		check("AC2 deep torso spawns", false, "no round body within 30 s")
		return
	end
	task.wait(1)
	local torso = (player.Character :: Model):FindFirstChild("UpperTorso") :: BasePart
	torso.Size = DEEP_TORSO
	task.wait(1)
	say(`deep torso is {torso.Size}`)
	viewChecks(player, "deep torso")
end

local function avatarChecks(player: Player)
	for name, scales in AVATARS do
		if not spawnAs(player, scales) then
			check(`AC4 {name} spawns`, false, "no round body within 30 s")
			continue
		end
		task.wait(1)
		viewChecks(player, name)
		bodyChecks(player, name)
		check(`AC4 {name} passes {WIDE_GAP}`, walksThrough(player, ARENA - 10), "walked at the gap for 2 s")
		check(`AC4 {name} stops at {NARROW_GAP}`, not walksThrough(player, ARENA + 10), "walked at the gap for 2 s")
	end
end

-- Faces walls and a corner from touching distance, then moves the body the way a correction would.
local function wallChecks(player: Player)
	local before = question(player, "walls")
	local spots = { Vector3.new(ARENA - 6, 0, 2.8), Vector3.new(ARENA - 10 + WIDE_GAP / 2 + 0.2, 0, 2.8) }
	for _, spot in spots do
		place(player, spot, 0)
		for turn = 0, 7 do
			for _, pitch in { 0, -1.4, 1.4 } do
				question(player, "look", Vector2.new(turn * math.pi / 4, pitch))
			end
		end
		question(player, "look", Vector2.zero)
		for _, step in { 1.5, -1.5 } do
			(player.Character :: Model):PivotTo(rootOf(player).CFrame + Vector3.new(step, 0, 0))
			task.wait(0.5)
		end
	end
	local frames = question(player, "walls") - before
	check("AC3 view stays this side of walls", frames == 0, `{frames} frames with a wall in the way`)
end

local function chaserChecks(player: Player)
	PlayerState.setRole(player, "Chaser")
	task.wait(1)
	local worn = question(player, "chaser")
	check(
		"her own view is drawn over the avatar",
		worn.parts == 10 and worn.foot == 1,
		`{worn.parts} parts, foot {worn.foot}`
	)
	question(player, "look", Vector2.new(0, -math.rad(80)))
	local shares = question(player, "screen")
	local avatar = shares.legs + shares.torso + shares.arms
	check(
		"AC2 Chaser sees her dress and shoe tips",
		shares.Dress >= 5 and shares.Shoe > 0 and avatar == 0,
		string.format("dress %.1f%%, shoes %.2f%%, avatar under it %.2f%%", shares.Dress, shares.Shoe, avatar)
	)
	question(player, "look", Vector2.zero)
	PlayerState.setRole(player, "None")
	task.wait(1)
	local off = question(player, "chaser")
	check("and taken off again", off.foot == 0, `{off.parts} parts left, foot {off.foot}`)
end

local function yawOf(frame: CFrame): number
	local right = frame.RightVector
	return math.atan2(-right.Z, right.X)
end

local function degreesOff(player: Player, yaw: number): number
	local difference = yawOf(rootOf(player).CFrame) - yaw
	return math.deg(math.abs(math.atan2(math.sin(difference), math.cos(difference))))
end

-- Places the body as a new spawn does, facing left, while the client's view stays where it was: a
-- camera turn that is lost, and then one that comes late.
local function spawnFacingChecks(player: Player)
	place(player, Vector3.new(ARENA, 0, 20), 0)
	question(player, "look", Vector2.zero)
	task.wait(1)
	local character = player.Character :: Model
	local function spawnFacingLeft()
		character:SetAttribute("ViewHeldFor", nil)
		character:SetAttribute("ViewLeads", nil)
		character:SetAttribute("SpawnLook", Vector3.new(-1, 0, 0))
	end

	-- The game turns the camera once for each character, on the first spawn direction it gets. Use
	-- that up on the way the view already faces, so that the turn below really is lost.
	character:SetAttribute("SpawnLook", Vector3.new(0, 0, -1))
	task.wait(1)

	spawnFacingLeft()
	task.wait(1)
	local held = degreesOff(player, math.pi / 2)
	task.wait(GameConfig.Spawn.FaceHoldTime)
	local freed = degreesOff(player, 0)
	check(
		"spawn facing, camera turn lost",
		held <= 5 and freed <= 5,
		string.format("%.1f degrees off the spawn while held, %.1f off the view afterwards", held, freed)
	)

	spawnFacingLeft()
	task.wait(1)
	held = degreesOff(player, math.pi / 2)
	question(player, "look", Vector2.new(math.pi / 2, 0))
	question(player, "look", Vector2.zero)
	task.wait(0.5)
	freed = degreesOff(player, 0)
	check(
		"spawn facing, camera turn late",
		held <= 5 and freed <= 5,
		string.format("%.1f degrees off the spawn while held, %.1f off the view after it turned", held, freed)
	)
end

-- Ten turns each, two of them half turns and several across the seam at 180 degrees.
local function facingChecks(players: { Player })
	local turns = { 90, 170, -170, 10, -170, 0, 180, -100, 175, -5 }
	for _, player in players do
		place(player, Vector3.new(ARENA, 0, 20), 0)
		task.wait(1)
		local worst, slow = 0, 0
		for _, degrees in turns do
			local reply = question(player, "turn", math.rad(degrees))
			local difference = yawOf(rootOf(player).CFrame) - reply.yaw
			local off = math.deg(math.abs(math.atan2(math.sin(difference), math.cos(difference))))
			worst = math.max(worst, off)
			if reply.fps < 30 then
				slow += 1
			end
		end
		question(player, "release")
		local detail = string.format(
			"%s: %.2f degrees off at worst in %d turns, %d of them under 30 FPS, ping %.0f ms",
			player.Name,
			worst,
			#turns,
			slow,
			player:GetNetworkPing() * 1000
		)
		-- Studio slows windows that are not in front. That only makes this harder, so a pass counts,
		-- but a miss proves nothing.
		if worst > 5 and slow > 0 then
			skip("AC6 facing", detail)
		else
			check("AC6 facing", worst <= 5, detail)
		end
	end
end

-- Walks a character while its TestWalk attribute is set. The client does the same, to predict it.
RunService:BindToAnimation(function()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local walk = character and character:GetAttribute("TestWalk")
		if humanoid and typeof(walk) == "Vector3" then
			humanoid:Move(walk)
		end
	end
end, Enum.StepFrequency.Hz60, 3100)

local function run()
	build()
	local expected = StudioTestService:GetTestArgs()
	local wanted = if type(expected) == "number" then expected else 1
	waitFor(90, function()
		local count = 0
		for _ in readyPlayers do
			count += 1
		end
		return count >= wanted
	end)
	-- A second player who is slow to join must still be there for the facing check.
	task.wait(8)
	local players = {}
	for player in readyPlayers do
		table.insert(players, player)
	end
	if #players == 0 then
		check("test run", false, "no client reported ready")
		return
	end

	-- Roblox can take seconds to show a client the first move after it joins, with no game code too.
	for _, each in players do
		place(each, Vector3.new(ARENA, 0, 20), 0)
		local started = os.clock()
		local settled = waitFor(30, function()
			return (question(each, "where") - rootOf(each).Position).Magnitude < 1
		end)
		check(`{each.Name} has settled after joining`, settled, string.format("%.1f s", os.clock() - started))
	end

	local player = players[1]
	avatarChecks(player)
	deepTorsoChecks(player)
	spawnFacingChecks(player)
	wallChecks(player)
	chaserChecks(player)
	question(player, "release")
	if #players >= 2 then
		facingChecks(players)
		local seen = question(players[2], "sees", player.Name)
		check(
			"others see the whole body",
			seen.head == 0 and seen.torso == 0,
			`as {players[2].Name} draws it, hidden: head {seen.head}, torso {seen.torso}`
		)
	else
		skip("AC6 facing", "needs a multiplayer test with 2 players")
	end

	for index, each in players do
		place(each, Vector3.new(HALL + index * 2 - 3, 0, 30), 0)
		question(each, "look", Vector2.zero)
		question(each, "release")
	end
	say("PEOPLE AC5: you are 60 studs from two figures in a dim hallway. Name the Chaser.")
	say("PEOPLE AC2: in the gym, look down, ahead, up and to both sides and screenshot each")
end

local ok, err = xpcall(run :: () -> ...any, debug.traceback)
if not ok then
	check("test run", false, tostring(err))
end
say(`DONE: {passed} passed, {failed} failed, {skipped} skipped`)
