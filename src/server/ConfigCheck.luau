-- Stops the server at start if GameConfig has a missing, unknown or invalid value.
-- The expected keys are listed here, apart from the values, so a deleted value is noticed.
local ConfigCheck = {}

local expected: { [string]: { [string]: string } } = {
	Data = {
		StartingCoins = "number",
		AutosaveSeconds = "number",
	},
	Round = {
		Duration = "number",
		Intermission = "number",
		Preparing = "number",
		Results = "number",
		MinPlayers = "number",
		MaxPlayers = "number",
		RoleCardTime = "number",
	},
	Student = {
		WalkSpeed = "number",
		SprintSpeed = "number",
		SprintBuildTime = "number",
		SlowdownTime = "number",
	},
	Chaser = {
		WalkSpeed = "number",
		QuietSpeed = "number",
		NoiseSpeed = "number",
		ChaseSpeed = "number",
		ChaseMemory = "number",
	},
	Movement = {
		JumpHeight = "number",
		HardSpeedCap = "number",
		SharpTurnAngle = "number",
		SharpTurnWindow = "number",
		SharpTurnKeep = "number",
		SprintAngle = "number",
	},
	Stamina = {
		Max = "number",
		StudentDrain = "number",
		ChaserDrain = "number",
		RecoverRate = "number",
		RecoverDelay = "number",
		RestartMinimum = "number",
	},
	Slide = {
		Duration = "number",
		StartSpeed = "number",
		EndSpeed = "number",
		MinEntrySpeed = "number",
		StandUpTime = "number",
		Cooldown = "number",
		StaminaCost = "number",
		GapHeight = "number",
		SteerRate = "number",
	},
	Wall = {
		RunTime = "number",
		MinSpeed = "number",
		SinkSpeed = "number",
		DetectRange = "number",
		MaxLean = "number",
		LeaveAngle = "number",
		JumpGrace = "number",
		JumpUp = "number",
		JumpAway = "number",
		MaxJumps = "number",
		RunCost = "number",
		JumpCost = "number",
	},
	Fall = {
		CrashSpeed = "number",
		StudentCrashSpeed = "number",
		CrashAngle = "number",
		KnockdownTime = "number",
		PairCooldown = "number",
		HardDropHeight = "number",
		SpawnProtection = "number",
		ViewTime = "number",
	},
	Body = {
		Diameter = "number",
		Clearance = "number",
		Height = "number",
		BoxWidth = "number",
		BoxHeight = "number",
		BoxDepth = "number",
	},
	Vision = {
		TunnelAngle = "number",
		NoiseAngle = "number",
		FullAngle = "number",
		TunnelRange = "number",
		NoiseRange = "number",
		FullRange = "number",
		ChecksPerSecond = "number",
		SpotTime = "number",
		SpawnProtection = "number",
		MaskTunnelAngle = "number",
		EdgeFade = "number",
		ChangeTime = "number",
	},
	View = {
		FieldOfView = "number",
		SprintViewAdd = "number",
		StandEyeHeight = "number",
		SlideEyeHeight = "number",
		GroundEyeHeight = "number",
		EyeMoveTime = "number",
		WallTilt = "number",
		WallTiltTime = "number",
		BobHeight = "number",
		SwayWidth = "number",
		SwayRoll = "number",
		ShakeMax = "number",
		FaceTurnTime = "number",
		GlideSpeed = "number",
		GlideTime = "number",
		LookDownPush = "number",
		GlideStepMax = "number",
	},
	Grab = {
		Cooldown = "number",
		WindUp = "number",
		ActiveTime = "number",
		Reach = "number",
		HalfAngle = "number",
		LagTolerance = "number",
		TurnLimit = "number",
		WarningRadius = "number",
	},
	Finisher = {
		PressDelay = "number",
		ReleaseTime = "number",
		Duration = "number",
		HeadStart = "number",
		NoRegrabTime = "number",
		HoldGap = "number",
		WallRange = "number",
		FloorPitch = "number",
		FaceFullTime = "number",
		SoundRadius = "number",
		DarkTime = "number",
	},
	Spectate = {
		SmoothTime = "number",
		RoomCameraHeight = "number",
		RoomCameraStay = "number",
	},
	Noise = {
		MistakeRadius = "number",
		CrashRadius = "number",
		HardFallRadius = "number",
		StayingDownRadius = "number",
		RepeatDelay = "number",
		StayingDownRepeat = "number",
		EffectTime = "number",
		MarkerOffset = "number",
	},
	Sound = {
		WalkRadius = "number",
		RunRadius = "number",
		VoiceRadius = "number",
		VoiceFullRadius = "number",
		SprintStepVolume = "number",
	},
	Sighting = {
		Range = "number",
		FacingAngle = "number",
		UpdatesPerSecond = "number",
		SpotTime = "number",
	},
	Tasks = {
		PerStudent = "number",
		PickupHold = "number",
		LockerHold = "number",
		TrayHold = "number",
		PapersPerRoom = "number",
		PromptDistance = "number",
		DistanceTolerance = "number",
		HoldTolerance = "number",
		HoldGrace = "number",
	},
	Spawn = {
		StudentZones = "number",
		ChaserDistance = "number",
		LoadTimeout = "number",
		FallReturnTime = "number",
		FaceHoldTime = "number",
	},
	Network = {
		MaxCallsPerSecond = "number",
	},
	Debug = {
		LookBackTest = "boolean",
	},
}

local function checkGroup(name: string, group: any, keys: { [string]: string }, problems: { string })
	if type(group) ~= "table" then
		table.insert(problems, `{name} is missing or is not a group`)
		return
	end

	if not table.isfrozen(group) then
		table.insert(problems, `{name} is not frozen`)
	end

	for key, kind in keys do
		local value = group[key]
		if value == nil then
			table.insert(problems, `{name}.{key} is missing`)
		elseif type(value) ~= kind then
			table.insert(problems, `{name}.{key} must be a {kind}, not a {type(value)}`)
		elseif kind == "number" and not (value >= 0 and value < math.huge) then
			table.insert(problems, `{name}.{key} must be 0 or more and finite, not {value}`)
		end
	end

	for key in group do
		if not keys[key] then
			table.insert(problems, `{name}.{key} is not a known key`)
		end
	end
end

-- Raises one error that names every problem.
function ConfigCheck.run(config: any)
	local problems: { string } = {}

	for name, keys in expected do
		checkGroup(name, config[name], keys, problems)
	end

	for name in config do
		if not expected[name] then
			table.insert(problems, `{name} is not a known group`)
		end
	end

	if #problems > 0 then
		table.sort(problems)
		local list = table.concat(problems, "\n")
		error(`GameConfig is invalid, so the server did not start:\n{list}`, 0)
	end
end

return ConfigCheck
