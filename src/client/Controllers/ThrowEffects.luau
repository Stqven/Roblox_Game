-- Shows a throw: the Student is drawn back, thrown, lands with one thud and a puff of dust, lies limp
-- for a moment and breaks into coloured squares. Each screen draws its own from what the server
-- said, with the same random numbers. It decides nothing. The real character is hidden and is
-- removed by the server when the catch counts. If the round ends first, it is shown again.
--
-- The thrown player watches from a steady camera at the side, then from one above the school floor
-- until their next character.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local BodyAnimator = require(script.Parent.BodyAnimator)
local Ragdoll = require(script.Parent.Parent.Ragdoll)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Throw = require(ReplicatedStorage.Shared.Throw)
local ViewController = require(script.Parent.ViewController)

local ThrowEffects = {}

-- See docs/assets.md. An empty id plays nothing.
local THUD = "rbxassetid://9113480917"
local THUD_VOLUME = 0.6

local WIND_BACK, WIND_WHIP = 0.2, 0.08 -- s
local WIND_TWIST, WIND_PULL, WIND_LIFT = math.rad(40), 0.4, 0.4 -- radians, studs, studs
local LAND_TIMEOUT = 1.2 -- s of flight, after which it counts as landed
local LIMP_TIME, BREAK_TIME = 1.3, 0.45 -- s, so it is gone 1.75 s after landing
local SITTING_HEIGHT = 1.7 -- studs from the floor to the middle of the chest, below which it is down
local STOPPED_SPEED = 8 -- studs/s
local STALE = 2 -- s, a throw heard of later than this isn't shown
local WALL_ROOM = 0.6 -- studs kept between the camera, or the body, and a wall
local SCHOOL_CAMERA_HEIGHT = 8 -- studs
local SQUARES = { Color3.fromRGB(99, 240, 228), Color3.fromRGB(232, 95, 208), Color3.fromRGB(70, 118, 132) }

-- For test places only: told of each stage as it is shown.
ThrowEffects.observer = nil :: ((Player, string) -> ())?

type Show = {
	student: Player,
	character: Model,
	started: Throw.Started,
	begunAt: number,
	random: Random,
	stand: CFrame, -- on the floor under the Student
	ragdoll: Ragdoll.Ragdoll,
	thrown: boolean,
	thrownAt: number,
	landedAt: number?,
	slumped: boolean, -- landed against the wall
	torsoAt: Vector3,
	wasThrown: boolean, -- whether the Student's Thrown attribute has been seen
}
local shows: { [Player]: Show } = {}
local hidden: { [Model]: boolean } = {}
-- The local player's own camera, from a throw until their next character.
local watching: CFrame? = nil
local tookCamera = false

local function tell(player: Player, stage: string)
	local observer = ThrowEffects.observer
	if observer then
		observer(player, stage)
	end
end

local function mapRay(from: Vector3, along: Vector3): RaycastResult?
	local map = Workspace:FindFirstChild("Map")
	if not map then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { map }
	return Workspace:Raycast(from, along, params)
end

-- As far from one point towards another as the walls allow.
local function before(from: Vector3, to: Vector3): Vector3
	local along = to - from
	local hit = mapRay(from, along)
	return if hit then from + along.Unit * math.max(hit.Distance - WALL_ROOM, 0) else to
end

local function setHidden(character: Model, hide: boolean)
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") or instance:IsA("Decal") then
			(instance :: any).LocalTransparencyModifier = if hide then 1 else 0
		end
	end
end

local function scrap(name: string, size: Vector3, colour: Color3, at: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = size
	part.Color = colour
	part.Position = at
	part.Parent = Workspace
	return part
end

local function fade(part: BasePart, seconds: number, goal: { [string]: any })
	goal.Transparency = 1
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(part, info, goal):Play()
	task.delay(seconds, part.Destroy, part)
end

local function thud(random: Random, at: Vector3)
	for _ = 1, 14 do
		local size = Vector3.one * random:NextNumber(0.25, 0.6)
		local puff = scrap("Dust", size, Color3.fromRGB(150, 142, 128), at)
		puff.Shape = Enum.PartType.Ball
		puff.Material = Enum.Material.SmoothPlastic
		puff.Transparency = 0.45
		local away = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(0.05, 0.8), random:NextNumber(-1, 1))
		fade(puff, 0.8, { Position = at + away * 1.8, Size = size * 2.2 })
	end
	if THUD == "" then
		return
	end
	local source = scrap("Thud", Vector3.one * 0.2, Color3.new(), at)
	source.Transparency = 1
	local audio = Instance.new("AudioPlayer")
	audio.Asset = THUD
	audio.Volume = THUD_VOLUME
	audio.Parent = source
	local emitter = Instance.new("AudioEmitter")
	emitter:SetDistanceAttenuation({ [4] = 1, [GameConfig.Finisher.SoundRadius] = 0 })
	emitter.Parent = source
	local wire = Instance.new("Wire")
	wire.SourceInstance, wire.TargetInstance = audio, emitter
	wire.Parent = emitter
	audio:Play()
	task.delay(3, source.Destroy, source)
end

local function breakUp(show: Show)
	local random = show.random
	for _, part in show.ragdoll.parts do
		for index = 1, 4 do
			local spread =
				Vector3.new(random:NextNumber(-0.5, 0.5), random:NextNumber(-0.5, 0.5), random:NextNumber(-0.5, 0.5))
			local size = Vector3.one * random:NextNumber(0.14, 0.3)
			local at = part.Position + spread * part.Size
			local square = scrap("Square", size, SQUARES[index % #SQUARES + 1], at)
			square.Material = Enum.Material.Neon
			fade(square, BREAK_TIME, { Position = at + spread + Vector3.new(0, 0.7, 0) })
		end
	end
	show.ragdoll.model:Destroy()
end

local function schoolCamera(): CFrame?
	local points: { Instance } = CollectionService:GetTagged("ChaserSpawn")
	table.sort(points, function(a: Instance, b: Instance): boolean
		return a:GetFullName() < b:GetFullName()
	end)
	local point = points[1]
	if not point or not point:IsA("BasePart") then
		return nil
	end
	local eye = point.Position + Vector3.new(0, 1, 0)
	local up = before(eye, eye + Vector3.new(0, SCHOOL_CAMERA_HEIGHT, 0))
	return CFrame.lookAt(up, eye + point.CFrame.LookVector * 14)
end

local function sideCamera(show: Show): CFrame
	local ahead = show.started.direction
	local side = ahead:Cross(Vector3.yAxis)
	local middle = show.stand.Position + Vector3.new(0, 3, 0)
	-- Whichever side has more room.
	local one = before(middle, middle + side * 9 - ahead * 1 + Vector3.new(0, 2, 0))
	local other = before(middle, middle - side * 9 - ahead * 1 + Vector3.new(0, 2, 0))
	local from = if (one - middle).Magnitude >= (other - middle).Magnitude then one else other
	return CFrame.lookAt(from, show.stand.Position + ahead * 4 + Vector3.new(0, 2, 0))
end

local function remove(show: Show)
	shows[show.student] = nil
	if show.ragdoll.model.Parent then
		show.ragdoll.model:Destroy()
	end
end

local function release(show: Show)
	local random, ahead, stand = show.random, show.started.direction, show.stand
	local side = ahead:Cross(Vector3.yAxis)
	local start, velocity, spin = stand, nil, nil
	if show.started.surface == "Wall" then
		-- Back first: tipped a little away from her, hardly turning, and aimed high enough that the
		-- feet don't catch the floor before the wall.
		start = stand * CFrame.new(0, 3.2, 0) * CFrame.Angles(math.rad(10), 0, 0) * CFrame.new(0, -3, 0)
		local hit = mapRay(start * Vector3.new(0, 3, 0), ahead * GameConfig.Finisher.WallRange * 1.5)
		local speed = random:NextNumber(30, 34)
		local flight = (if hit then hit.Distance else GameConfig.Finisher.WallRange) / speed
		velocity = ahead * speed + Vector3.new(0, math.clamp(Workspace.Gravity / 2 * flight + 3, 6, 26), 0)
		spin = Vector3.new(0, random:NextNumber(-1.2, 1.2), 0) + ahead * random:NextNumber(-1, 1)
	else
		-- A long low arc with one tumble, head going over away from her.
		velocity = ahead * random:NextNumber(18, 22)
			+ side * random:NextNumber(-3, 3)
			+ Vector3.new(0, random:NextNumber(20, 25), 0)
		spin = Vector3.new(0, 1, 0):Cross(ahead) * random:NextNumber(16, 21)
			+ Vector3.new(0, random:NextNumber(-3, 3), 0)
	end
	show.thrown = true
	show.thrownAt = os.clock()
	Ragdoll.throw(show.ragdoll, start, velocity, spin)
	show.torsoAt = show.ragdoll.parts.UpperTorso.Position
	tell(show.student, "Thrown")
end

local function land(show: Show, at: Vector3, onWall: boolean)
	show.landedAt = os.clock()
	show.slumped = onWall
	if onWall then
		Ragdoll.slump(show.ragdoll, show.started.direction)
	else
		Ragdoll.settle(show.ragdoll, 0.35)
	end
	thud(show.random, at)
	tell(show.student, if onWall then "LandedWall" else "LandedFloor")
end

-- After each physics step: finds the landing, and keeps the body on this side of the walls.
local function follow(show: Show)
	local torso = show.ragdoll.parts.UpperTorso
	local ahead = show.started.direction
	local moved = torso.Position - show.torsoAt
	if moved.Magnitude > 0.01 then
		local hit = mapRay(show.torsoAt, moved)
		if hit then
			-- Straight back out of the wall, so that it can still slide down it.
			local out = (torso.Position - hit.Position):Dot(hit.Normal)
			if out < WALL_ROOM then
				Ragdoll.shift(show.ragdoll, hit.Normal * (WALL_ROOM - out))
			end
		end
	end
	show.torsoAt = torso.Position
	local low = torso.Position.Y < show.stand.Position.Y + SITTING_HEIGHT
	if show.landedAt then
		local wall = if show.slumped then mapRay(torso.Position, ahead * 4) else nil
		if wall then
			Ragdoll.lean(show.ragdoll, ahead, wall.Distance)
		end
		if low then
			Ragdoll.sit(show.ragdoll)
		end
		return
	end
	local flown = os.clock() - show.thrownAt
	local onWall = show.started.surface == "Wall"
	-- Its feet or hands may stop it a little short of the wall.
	local stopped = onWall and flown > 0.1 and torso.AssemblyLinearVelocity:Dot(ahead) < STOPPED_SPEED
	local hit = mapRay(torso.Position, ahead * (if stopped then 3 else 1.3))
	if hit then
		land(show, hit.Position, onWall)
	elseif flown > 0.25 and low or flown > LAND_TIMEOUT then
		land(show, torso.Position, false)
	end
end

local function begin(student: Player, chaser: Player, started: Throw.Started)
	local character = student.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if
		not character
		or not humanoid
		or not root
		or not root:IsA("BasePart")
		or Workspace:GetServerTimeNow() - started.at > STALE
	then
		return
	end
	local old = shows[student]
	if old then
		remove(old)
	end
	local below = root.Position.Y - ViewController.floorHeight(humanoid, root)
	local position = started.from.Position - Vector3.new(0, below, 0)
	local stand = CFrame.lookAt(position, position - started.direction)
	local show: Show = {
		student = student,
		character = character,
		started = started,
		begunAt = os.clock(),
		random = Random.new(started.seed),
		stand = stand,
		ragdoll = Ragdoll.new(character, stand),
		thrown = false,
		thrownAt = 0,
		landedAt = nil,
		slumped = false,
		torsoAt = position,
		wasThrown = false,
	}
	shows[student] = show
	if chaser.Character then
		BodyAnimator.act(chaser.Character, "Throw")
	end
	hidden[character] = true
	if student == Players.LocalPlayer then
		watching = sideCamera(show)
	end
	tell(student, `WindUp {started.surface} by {chaser.Name}`)
end

local function advance(show: Show)
	local now = os.clock()
	local elapsed = now - show.begunAt
	if show.student:GetAttribute("Thrown") then
		show.wasThrown = true
	elseif show.wasThrown and show.student.Parent and show.student:GetAttribute("Status") ~= "Spectating" then
		-- The round ended before the catch counted.
		remove(show)
		if show.student == Players.LocalPlayer then
			watching = nil
		end
		return
	end
	if not show.thrown then
		if elapsed >= WIND_BACK + WIND_WHIP then
			release(show)
			return
		end
		local u = if elapsed < WIND_BACK then elapsed / WIND_BACK else 1 - (elapsed - WIND_BACK) / WIND_WHIP
		u = math.clamp(u, 0, 1)
		u = u * u * (3 - 2 * u)
		-- Round her, who stands at arm's length behind the throw.
		local gap = GameConfig.Finisher.HoldGap
		local her = show.stand * CFrame.new(0, 0, -gap)
		local pulled = CFrame.new(0, WIND_LIFT * u, gap - WIND_PULL * u)
		Ragdoll.pose(show.ragdoll, her * CFrame.Angles(0, WIND_TWIST * u, 0) * pulled)
		return
	end
	local landedAt = show.landedAt
	if landedAt and now - landedAt >= LIMP_TIME then
		breakUp(show)
		tell(show.student, "Gone")
		remove(show)
		if show.student == Players.LocalPlayer then
			watching = schoolCamera() or watching
		end
	end
end

local function update()
	for _, show in table.clone(shows) do
		advance(show)
	end
	for character in hidden do
		local owner = Players:GetPlayerFromCharacter(character)
		local thrown = owner ~= nil and (shows[owner] ~= nil or owner:GetAttribute("Thrown") == true)
		if not character:IsDescendantOf(Workspace) then
			hidden[character] = nil
		elseif thrown then
			setHidden(character, true)
		else
			hidden[character] = nil
			setHidden(character, false)
		end
	end

	local camera = Workspace.CurrentCamera
	local view = watching
	if camera and view then
		tookCamera = true
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = view
		camera.Focus = view * CFrame.new(0, 0, -5)
	elseif camera and tookCamera then
		tookCamera = false
		camera.CameraType = Enum.CameraType.Custom
	end
end

function ThrowEffects.start()
	local player = Players.LocalPlayer
	player.CharacterAdded:Connect(function()
		watching = nil
	end)
	Players.PlayerRemoving:Connect(function(leaving)
		local show = shows[leaving]
		if show then
			remove(show)
		end
	end)
	RunService.PostSimulation:Connect(function()
		for _, show in shows do
			if show.thrown and show.ragdoll.model.Parent then
				follow(show)
			end
		end
	end)
	-- Last of the view steps, so that nothing shows the hidden body again.
	RunService:BindToRenderStep("ThrowEffects", Enum.RenderPriority.Camera.Value + 4, update)
	local remote = Remotes.get("ThrowStarted") :: RemoteEvent
	remote.OnClientEvent:Connect(begin)
end

return ThrowEffects
