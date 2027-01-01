-- Shows a throw: the Student is drawn back in her one hand, thrown like a javelin, lands with one thud and a puff of dust, lies limp
-- for a moment and breaks into coloured squares. Each screen draws its own from what the server
-- said, with the same random numbers. It decides nothing. The real character is hidden and is
-- removed by the server when the catch counts. If the round ends first, it is shown again.
--
-- The thrown player watches from a steady camera at the side, then from one above the school floor
-- until their next character. SpectateController draws over that second one.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local BodyAnimator = require(script.Parent.BodyAnimator)
local BodyMotion = require(script.Parent.Parent.BodyMotion)
local ChaserLook = require(script.Parent.ChaserLook)
local Ragdoll = require(script.Parent.Parent.Ragdoll)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Throw = require(ReplicatedStorage.Shared.Throw)
local ViewController = require(script.Parent.ViewController)

local ThrowEffects = {}

-- See docs/assets.md. An empty id plays nothing.
local THUD = "rbxassetid://9113480917"
local THUD_VOLUME = 0.6

-- Until it lets go, the Student follows her hand, held by the front of the shirt. Their body lags behind
-- it: the legs swing out ahead as she draws back, and trail as she throws.
local GRIPPED = Vector3.new(-0.3, 3.6, -0.4) -- in the Student's space, on the floor under them
local TAKEN = 0.14 -- s until the Student is all the way in her hand
local LEAVES = 0.02 -- s before she lets go, when the Student starts to leave her hand for the shared place
local DRAWN, WHIP = 0.34, 0.44 -- s, all the way back, and when it comes forward
local DRAWN_TILT = -52 -- degrees. Less than 0 tips the head towards her
local OUT_TILT: { [Throw.Surface]: number } = { Wall = 10, Floor = 24 }
-- Where it lets go, from the floor under her: the same on every screen. Her model's palm is there, and her
-- own view's is near it. Measure it again if the clip changes.
local OUT_AHEAD, OUT_UP, OUT_SIDE = 4.45, 8.1, 1.2 -- studs, where her palm is at THROW_RELEASE
local HIT_HEIGHT = 4.2 -- studs up a wall that the grip meets it
local STRIDE_ROOM, NO_STRIDE = 5, 2.5 -- studs to the wall for her whole step, and for none
local LAND_TIMEOUT = 1.2 -- s of flight, after which it counts as landed
local LIMP_TIME, BREAK_TIME = 1.3, 0.45 -- s, so it is gone 1.75 s after landing
local SITTING_HEIGHT = 1.7 -- studs from the floor to the middle of the chest, below which it is down
local STOPPED_SPEED = 8 -- studs/s
local STALE = 2 -- s, a throw heard of later than this isn't shown
local WALL_ROOM = 0.6 -- studs kept between the camera, or the body, and a wall
local SCHOOL_CAMERA_HEIGHT = 8 -- studs
local SQUARES = { Color3.fromRGB(99, 240, 228), Color3.fromRGB(232, 95, 208), Color3.fromRGB(70, 118, 132) }

-- For test places only: a clock that can be held still, and what is told of each stage as it is shown.
ThrowEffects.clock = os.clock
ThrowEffects.observer = nil :: ((Player, string) -> ())?

type Show = {
	student: Player,
	character: Model,
	started: Throw.Started,
	begunAt: number,
	random: Random,
	stand: CFrame, -- on the floor under the Student
	her: CFrame, -- on the floor under the Chaser, facing the throw
	thrower: Model?,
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

-- A Student held at a point, tipped by so many degrees.
local function inHand(show: Show, grip: Vector3, tilt: number): CFrame
	local held = CFrame.new(grip) * show.stand.Rotation * CFrame.Angles(math.rad(tilt), 0, 0) * CFrame.new(-GRIPPED)
	-- The middle of the body stays on her side of any wall.
	local middle = held * show.ragdoll.middle
	return held + before(show.her * Vector3.new(0, OUT_UP, 0), middle) - middle
end

local function outFrame(show: Show): CFrame
	return inHand(show, show.her * Vector3.new(OUT_SIDE, OUT_UP, -OUT_AHEAD), OUT_TILT[show.started.surface])
end

local function smooth(share: number): number
	local u = math.clamp(share, 0, 1)
	return u * u * (3 - 2 * u)
end

local function release(show: Show)
	local random, ahead, stand = show.random, show.started.direction, show.stand
	local side = ahead:Cross(Vector3.yAxis)
	local start = outFrame(show)
	local velocity, spin
	if show.started.surface == "Wall" then
		-- Back first: tipped a little away from her, hardly turning, and driven at the wall high enough
		-- that the feet don't catch the floor before it.
		local grip = start * GRIPPED
		local level = Vector3.new(grip.X, stand.Position.Y + HIT_HEIGHT, grip.Z)
		local hit = mapRay(level, ahead * GameConfig.Finisher.WallRange * 1.5)
		local speed = random:NextNumber(46, 52)
		local flight = math.max(if hit then hit.Distance else GameConfig.Finisher.WallRange, 1) / speed
		local rise = (level.Y - grip.Y) / flight + Workspace.Gravity / 2 * flight
		velocity = ahead * speed + Vector3.new(0, math.clamp(rise, -30, 26), 0)
		spin = Vector3.new(0, random:NextNumber(-1.2, 1.2), 0) + ahead * random:NextNumber(-1, 1)
	else
		-- Long, low and hard, with one tumble, head going over away from her.
		velocity = ahead * random:NextNumber(32, 37)
			+ side * random:NextNumber(-3, 3)
			+ Vector3.new(0, random:NextNumber(3, 7), 0)
		spin = Vector3.new(0, 1, 0):Cross(ahead) * random:NextNumber(16, 21)
			+ Vector3.new(0, random:NextNumber(-3, 3), 0)
	end
	show.thrown = true
	show.thrownAt = ThrowEffects.clock()
	Ragdoll.throw(show.ragdoll, start, velocity, spin)
	show.torsoAt = show.ragdoll.parts.UpperTorso.Position
	tell(show.student, "Thrown")
end

local function land(show: Show, at: Vector3, onWall: boolean)
	show.landedAt = ThrowEffects.clock()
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
	local flown = ThrowEffects.clock() - show.thrownAt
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
	local thrower = chaser.Character
	local herRoot = thrower and thrower:FindFirstChild("HumanoidRootPart")
	local gap = GameConfig.Finisher.HoldGap
	if herRoot and herRoot:IsA("BasePart") then
		-- A wall may have pushed the two closer.
		gap = math.clamp((started.from.Position - herRoot.Position):Dot(started.direction), 1, gap)
	end
	local herPlace = position - started.direction * gap
	local show: Show = {
		student = student,
		character = character,
		started = started,
		begunAt = ThrowEffects.clock(),
		random = Random.new(started.seed),
		stand = stand,
		her = CFrame.lookAt(herPlace, herPlace + started.direction),
		thrower = thrower,
		ragdoll = Ragdoll.new(character, stand),
		thrown = false,
		thrownAt = 0,
		landedAt = nil,
		slumped = false,
		torsoAt = position,
		wasThrown = false,
	}
	shows[student] = show
	if thrower then
		local room = (started.distance - NO_STRIDE) / (STRIDE_ROOM - NO_STRIDE)
		BodyAnimator.act(thrower, "Throw", math.clamp(room, 0, 1))
	end
	hidden[character] = true
	if student == Players.LocalPlayer then
		watching = sideCamera(show)
	end
	tell(student, `WindUp {started.surface} by {chaser.Name}`)
end

local function advance(show: Show)
	local now = ThrowEffects.clock()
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
		local out = BodyMotion.THROW_RELEASE
		if elapsed >= out then
			release(show)
			return
		end
		local final = OUT_TILT[show.started.surface]
		local tilt = DRAWN_TILT * smooth(elapsed / DRAWN)
			+ (final - DRAWN_TILT) * smooth((elapsed - WHIP) / (out - WHIP))
		local palm = show.thrower and ChaserLook.palm(show.thrower)
		local held = inHand(show, palm or show.her * Vector3.new(OUT_SIDE, OUT_UP, -OUT_AHEAD), tilt)
		held = show.stand:Lerp(held, smooth(elapsed / TAKEN))
		-- Every screen lets go from the same place.
		Ragdoll.pose(show.ragdoll, held:Lerp(outFrame(show), smooth((elapsed - out + LEAVES) / LEAVES)))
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

-- For SpectateController: whether this player's throw is on show here, whether it hides this body, and the
-- steady view above the school floor.
function ThrowEffects.isShowing(player: Player): boolean
	return shows[player] ~= nil
end

function ThrowEffects.hides(character: Model): boolean
	return hidden[character] == true
end

ThrowEffects.schoolCamera = schoolCamera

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
