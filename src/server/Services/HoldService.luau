-- What happens to a grabbed Student. The Chaser carries them in front of her, face to face, until
-- she throws them out of the round, lets them go, or Finisher.ReleaseTime passes, which lets them go
-- too. Nothing the Student does ends it.
--
-- The two bodies are welded, so they move as one: her movement carries both, and the Student's body
-- stops at walls like hers does. The movement step reads her presses, so a press is noted there and
-- acted on after the physics, where parts may be changed.
--
-- HeldBy on the Student's Player is the Chaser's UserId. HoldUntil on the Chaser's Player is when a
-- hold ends by itself, on the clock of Workspace:GetServerTimeNow().
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GrabService = require(script.Parent.GrabService)
local PlayerState = require(script.Parent.PlayerState)
local RoundService = require(script.Parent.RoundService)
local RoundState = require(script.Parent.RoundState)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Actions = require(ReplicatedStorage.Shared.Movement.Actions)
local Authority = require(ReplicatedStorage.Shared.Movement.Authority)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Throw = require(ReplicatedStorage.Shared.Throw)

local HoldService = {}

local ROOT_PRIORITY = 10 -- hers leads the pair, so the Student never steers it
local CLOSEST = 1.2 -- studs, how near a wall may push the Student to her
local BODY_ROOM = 1.3 -- studs kept between the Student's middle and a wall ahead
local GAP_SPEED = 4 -- studs/s back out to arm's length
local STEP_UP = 1.25 -- studs, the highest step of a stair
local STEP_SAMPLE = 0.7 -- studs between looks at the floor ahead, less than a step is deep
local LIFT_SPEED = 12 -- studs/s, more than she climbs at

type Outcome = "LetGo" | "Caught" | "Ended"
type Hold = {
	chaser: Player,
	student: Player,
	roundId: number,
	startedAt: number, -- on the clock of time()
	endsAt: number, -- when it runs out
	chaserCharacter: Model?,
	studentCharacter: Model?,
	-- What she has asked for since the last frame.
	wants: "Throw" | "LetGo" | nil,
	thrownAt: number?,
	-- endsAt and thrownAt are real time, on the clock of Workspace:GetServerTimeNow(). time() runs slow
	-- on a busy server, and a hold should not last longer for it.
	weld: Weld?,
	from: CFrame?, -- where the Student was grabbed, from her
	gap: number,
	lift: number, -- how far above her own floor the Student is held
	massless: { [BasePart]: boolean },
	rootPriority: number,
}

-- By Chaser. She holds one Student at a time.
local holds: { [Player]: Hold } = {}
-- By Chaser, the Student she let go and whose head start she may still be giving.
local letGo: { [Player]: Player } = {}

local function rootOf(character: Model?): BasePart?
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not root:IsA("BasePart") or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return root
end

local function humanoidOf(character: Model): Humanoid
	return character:FindFirstChildOfClass("Humanoid") :: Humanoid
end

-- Called inside the simulation, so the bodies are joined later in the frame.
local function onHit(chaser: Player, student: Player)
	if holds[chaser] then
		return
	end
	letGo[chaser] = nil
	holds[chaser] = {
		chaser = chaser,
		student = student,
		roundId = RoundState.getId(),
		startedAt = time(),
		endsAt = Workspace:GetServerTimeNow() + GameConfig.Finisher.ReleaseTime,
		chaserCharacter = chaser.Character,
		studentCharacter = student.Character,
		gap = GameConfig.Finisher.HoldGap,
		lift = 0,
		massless = {},
		rootPriority = 0,
	}
	PlayerState.setHolding(chaser, true)
	PlayerState.setHeldBy(student, chaser.UserId)
end

local function join(hold: Hold, chaserRoot: BasePart, studentRoot: BasePart)
	local character = hold.studentCharacter :: Model
	humanoidOf(character).PlatformStand = true
	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") then
			hold.massless[instance] = instance.Massless
			instance.Massless = true
		end
	end
	hold.rootPriority = chaserRoot.RootPriority
	chaserRoot.RootPriority = ROOT_PRIORITY

	local from = chaserRoot.CFrame:ToObjectSpace(studentRoot.CFrame)
	hold.from = from
	hold.gap = math.clamp(-from.Position.Z, CLOSEST, GameConfig.Finisher.HoldGap)
	local weld = Instance.new("Weld")
	weld.Name = "Hold"
	weld.Part0 = chaserRoot
	weld.Part1 = studentRoot
	weld.C0 = from
	weld.Parent = studentRoot
	hold.weld = weld
	PlayerState.setHoldUntil(hold.chaser, hold.endsAt)
end

local function separate(hold: Hold)
	local weld = hold.weld
	if not weld then
		return
	end
	hold.weld = nil
	weld:Destroy()
	for part, massless in hold.massless do
		part.Massless = massless
	end
	local chaserRoot = rootOf(hold.chaserCharacter)
	if chaserRoot then
		chaserRoot.RootPriority = hold.rootPriority
	end
	local character = hold.studentCharacter
	if character and rootOf(character) then
		local humanoid = humanoidOf(character)
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
end

-- The only way a hold ends. The record goes first, so nothing can end it twice.
local function finish(hold: Hold, outcome: Outcome)
	holds[hold.chaser] = nil
	separate(hold)

	local chaser, student = hold.chaser, hold.student
	-- Before Thrown is cleared, so that no screen takes the end of a throw for one that was called off.
	-- False if the round ended first: then they are still in.
	local out = outcome == "Caught" and RoundService.catchStudent(hold.roundId, student)
	PlayerState.setHolding(chaser, false)
	PlayerState.setHoldUntil(chaser, nil)
	PlayerState.setHeldBy(student, nil)
	PlayerState.setThrown(student, false)
	PlayerState.setRootedUntil(chaser, 0)

	if out then
		local character = hold.studentCharacter
		if character then
			character:Destroy()
		end
		return
	end
	if PlayerState.getStatus(student) == "Grabbed" then
		PlayerState.setStatus(student, "Alive")
	end
	if outcome == "LetGo" then
		GrabService.setSafe(student, time() + GameConfig.Finisher.NoRegrabTime)
		PlayerState.setRootedUntil(chaser, time() + GameConfig.Finisher.HeadStart)
		letGo[chaser] = student
	end
end

-- How much higher than her feet the floor is where the Student is held. It climbs stairs a step at a
-- time, and leaves out anything too high to step on, such as a table. Never less than 0: on the way
-- down the Student stays level with her.
local function riseAhead(root: BasePart, humanoid: Humanoid, ahead: Vector3, gap: number): number
	local feet = root.Position.Y - root.Size.Y / 2 - humanoid.HipHeight
	local search = root.Position.Y - feet + STEP_UP
	local under = Throw.distanceToMap(root.Position, -Vector3.yAxis, search)
	-- The ground floor isn't in the map, so there she stands on nothing it can find.
	local floor = if under < search then root.Position.Y - under else feet
	-- As far as the front of the Student's body.
	local reach = gap + GameConfig.Body.Diameter / 2
	for distance = STEP_SAMPLE, reach, STEP_SAMPLE do
		local above = root.Position + ahead * distance
		local from = Vector3.new(above.X, floor + STEP_UP, above.Z)
		floor += math.max(STEP_UP - Throw.distanceToMap(from, -Vector3.yAxis, STEP_UP), 0)
	end
	return math.max(floor - feet, 0)
end

-- Moves the Student from where they were grabbed to arm's length, turning to face her. Closer than
-- that while a wall is in the way, and higher while there are stairs.
local function carry(hold: Hold, chaserRoot: BasePart, delta: number)
	local weld, from = hold.weld, hold.from
	if not weld or not from then
		return
	end
	local ahead = chaserRoot.CFrame.LookVector
	local humanoid = humanoidOf(hold.chaserCharacter :: Model)
	local rise = riseAhead(chaserRoot, humanoid, ahead, hold.gap)
	hold.lift += math.clamp(rise - hold.lift, -LIFT_SPEED * delta, LIFT_SPEED * delta)
	-- From as high as the Student is held, so that stairs are no wall.
	local chest = chaserRoot.Position + Vector3.new(0, rise, 0)
	local room = Throw.distanceToMap(chest, ahead, GameConfig.Finisher.HoldGap + BODY_ROOM)
	local allowed = math.clamp(room - BODY_ROOM, CLOSEST, GameConfig.Finisher.HoldGap)
	local eased = math.clamp((time() - hold.startedAt) / GameConfig.View.FaceTurnTime, 0, 1)
	if eased < 1 then
		-- Later, the walls push the two bodies back instead.
		hold.gap = math.min(hold.gap, allowed)
	elseif hold.gap < allowed then
		hold.gap = math.min(allowed, hold.gap + GAP_SPEED * delta)
	end
	local goal = CFrame.new(0, hold.lift, -hold.gap) * CFrame.Angles(0, math.pi, 0)
	local place = if eased < 1 then from:Lerp(goal, eased) else goal
	if weld.C0 ~= place then
		weld.C0 = place
	end
end

local function throw(hold: Hold, chaserRoot: BasePart, studentRoot: BasePart)
	hold.thrownAt = Workspace:GetServerTimeNow()
	PlayerState.setHoldUntil(hold.chaser, nil)
	-- She stands still for as long as it takes, until finish frees her.
	PlayerState.setRootedUntil(hold.chaser, time() + GameConfig.Finisher.Duration)
	PlayerState.setThrown(hold.student, true)

	local ahead = chaserRoot.CFrame.LookVector
	local aim = Throw.choose(chaserRoot.Position, ahead, Authority.viewPitch(hold.chaser))
	local started: Throw.Started = {
		roundId = hold.roundId,
		from = studentRoot.CFrame,
		direction = ahead,
		surface = aim.surface,
		distance = aim.distance,
		seed = math.random(1, 2 ^ 31 - 1),
		at = Workspace:GetServerTimeNow(),
	}
	local remote = Remotes.get("ThrowStarted") :: RemoteEvent
	remote:FireAllClients(hold.student, hold.chaser, started)
end

local function update(hold: Hold, delta: number)
	local chaser, student = hold.chaser, hold.student
	local chaserRoot, studentRoot = rootOf(hold.chaserCharacter), rootOf(hold.studentCharacter)
	if
		RoundState.getState() ~= "Playing"
		or RoundState.getId() ~= hold.roundId
		or not chaserRoot
		or not studentRoot
		or chaser.Character ~= hold.chaserCharacter
		or student.Character ~= hold.studentCharacter
		or PlayerState.getStatus(student) ~= "Grabbed"
		or PlayerState.getStatus(chaser) ~= "Alive"
		or PlayerState.getRole(chaser) ~= "Chaser"
	then
		finish(hold, "Ended")
		return
	end
	if not hold.weld then
		join(hold, chaserRoot, studentRoot)
	end
	carry(hold, chaserRoot, delta)

	local now = Workspace:GetServerTimeNow()
	local wants = hold.wants
	hold.wants = nil
	if hold.thrownAt then
		if now - hold.thrownAt >= GameConfig.Finisher.Duration then
			finish(hold, "Caught")
		end
	elseif wants == "LetGo" or now >= hold.endsAt then
		finish(hold, "LetGo")
	elseif wants == "Throw" then
		throw(hold, chaserRoot, studentRoot)
	end
end

-- Just after the movement step. A press lasts one step, and a frame may have several.
local function readPresses(_delta: number)
	for _, hold in holds do
		local character = hold.chaserCharacter
		local pressed = character and character:GetAttribute("ActionsPressed")
		if type(pressed) ~= "number" then
			continue
		end
		-- With both at once, she lets go.
		if Actions.has(pressed, "LetGo") then
			hold.wants = "LetGo"
		elseif Actions.has(pressed, "Throw") and not hold.wants then
			hold.wants = "Throw"
		end
	end
end

-- A leaver's hold ends. A head start given to a Student who has left is no use to anyone, so she may
-- walk at once. A newer hold, or a throw, is left alone.
local function onLeave(player: Player)
	for _, hold in table.clone(holds) do
		if hold.chaser == player or hold.student == player then
			finish(hold, "Ended")
		end
	end
	for chaser, student in letGo do
		if student == player and not holds[chaser] then
			PlayerState.setRootedUntil(chaser, 0)
		end
		if student == player or chaser == player then
			letGo[chaser] = nil
		end
	end
end

function HoldService.start()
	GrabService.onHit(onHit)
	Authority.bindServer(readPresses)
	RunService.PostSimulation:Connect(function(delta)
		for _, hold in table.clone(holds) do
			update(hold, delta)
		end
	end)
	RoundService.onLeave("Hold", onLeave)
end

return HoldService
