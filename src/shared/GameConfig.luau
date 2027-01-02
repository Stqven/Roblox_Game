-- Every tuning value in the game. The server and clients read this same module, and the server
-- never accepts one of these numbers from a client. Clients can read it, so never put secrets here.
--
-- Marks on values:
--   SET        decided
--   SUGGESTED  suggested earlier, never confirmed
--   TEMPORARY  proposed default, still awaiting a decision
-- Unmarked values are starting values to tune in playtest.
--
-- A new or removed key must also be changed in src/server/ConfigCheck.luau.
return table.freeze({
	Data = table.freeze({
		StartingCoins = 0,
		AutosaveSeconds = 120, -- s
	}),

	Round = table.freeze({
		Duration = 180, -- s, SET
		Intermission = 15, -- s
		Preparing = 5, -- s
		Results = 8, -- s
		MinPlayers = 3, -- players, TEMPORARY
		MaxPlayers = 6, -- players, SET
		RoleCardTime = 3, -- s, TEMPORARY
	}),

	Student = table.freeze({
		WalkSpeed = 14, -- studs/s
		SprintSpeed = 24, -- studs/s
		SprintBuildTime = 1.5, -- s, SUGGESTED
		SlowdownTime = 0.3, -- s
	}),

	Chaser = table.freeze({
		WalkSpeed = 10, -- studs/s
		QuietSpeed = 7, -- studs/s
		NoiseSpeed = 16, -- studs/s
		ChaseSpeed = 27, -- studs/s
		ChaseMemory = 3, -- s a chase lasts after the last Student is lost from sight
	}),

	Movement = table.freeze({
		JumpHeight = 7.2, -- studs
		HardSpeedCap = 40, -- studs/s
		SharpTurnAngle = 100, -- degrees
		SharpTurnWindow = 0.3, -- s
		SharpTurnKeep = 0.5,
		SprintAngle = 60, -- degrees from straight ahead that still count as forward
	}),

	Stamina = table.freeze({
		Max = 100, -- points
		StudentDrain = 20, -- points/s
		ChaserDrain = 14, -- points/s
		RecoverRate = 15, -- points/s
		RecoverDelay = 1, -- s
		RestartMinimum = 25, -- points
	}),

	Slide = table.freeze({
		Duration = 1, -- s, SUGGESTED
		StartSpeed = 28, -- studs/s
		EndSpeed = 24, -- studs/s
		MinEntrySpeed = 22, -- studs/s
		StandUpTime = 0.4, -- s, SUGGESTED
		Cooldown = 0.5, -- s
		StaminaCost = 15, -- points, TEMPORARY
		GapHeight = 3.5, -- studs
		SteerRate = 45, -- degrees/s
	}),

	Wall = table.freeze({
		RunTime = 1.2, -- s
		MinSpeed = 15, -- studs/s
		SinkSpeed = 2, -- studs/s
		DetectRange = 2.5, -- studs
		MaxLean = 15, -- degrees
		LeaveAngle = 30, -- degrees, TEMPORARY. Steering further from the wall than this leaves it
		JumpGrace = 0.15, -- s
		JumpUp = 50, -- studs/s
		JumpAway = 28, -- studs/s
		MaxJumps = 2, -- jumps
		RunCost = 10, -- points, TEMPORARY
		JumpCost = 10, -- points, TEMPORARY
	}),

	Fall = table.freeze({
		CrashSpeed = 22, -- studs/s into a wall
		StudentCrashSpeed = 8, -- studs/s between two Students when one runs or slides, TEMPORARY
		CrashAngle = 30, -- degrees
		KnockdownTime = 1.5, -- s
		PairCooldown = 3, -- s
		HardDropHeight = 14, -- studs
		SpawnProtection = 2, -- s without a crash after a character is free to move
		ViewTime = 0.2, -- s the view takes down, and up again
	}),

	-- The round collision body around every character. See BodyService.
	Body = table.freeze({
		Diameter = 2.4, -- studs, the smallest width
		Clearance = 0.15, -- studs, at least this much wider than any body part
		Height = 5.5, -- studs, every avatar is scaled to this
		-- The engine's one box that collides for the whole avatar. Inside the round body's width.
		BoxWidth = 2, -- studs
		BoxHeight = 3, -- studs
		BoxDepth = 1, -- studs
	}),

	-- Angles are total horizontal angles.
	Vision = table.freeze({
		-- With TunnelRange, 8.4 studs across where it ends: about half of a hallway, which is 16 or 20
		-- wide, so that a Student has room beside it.
		TunnelAngle = 12, -- degrees
		NoiseAngle = 75, -- degrees
		FullAngle = 100, -- degrees
		TunnelRange = 40, -- studs
		NoiseRange = 60, -- studs
		FullRange = 90, -- studs
		ChecksPerSecond = 10, -- times/s
		SpotTime = 0.2, -- s
		SpawnProtection = 2, -- s
		-- The screen mask. It is black from the edge of the angle outwards.
		-- In Tunnel it has its own angle: at TunnelAngle she would see almost nothing.
		MaskTunnelAngle = 50, -- degrees
		EdgeFade = 3, -- degrees the soft edge reaches inwards from there
		ChangeTime = 0.25, -- s
	}),

	-- First-person view. These change only what a player sees, never speed, reach or hit shape.
	View = table.freeze({
		FieldOfView = 70, -- degrees
		SprintViewAdd = 5, -- degrees
		StandEyeHeight = 4.5, -- studs above the floor
		SlideEyeHeight = 2, -- studs above the floor
		GroundEyeHeight = 1.5, -- studs above the floor
		EyeMoveTime = 0.1, -- s
		WallTilt = 6, -- degrees
		WallTiltTime = 0.15, -- s
		BobHeight = 0.1, -- studs
		SwayWidth = 0.06, -- studs to each side, TEMPORARY
		SwayRoll = 0.6, -- degrees to each side, TEMPORARY
		ShakeMax = 0.1, -- studs
		FaceTurnTime = 0.3, -- s, TEMPORARY
		GlideSpeed = 12, -- studs/s, fastest the view follows after a server correction, TEMPORARY
		GlideTime = 0.07, -- s, TEMPORARY
		LookDownPush = 0.4, -- studs the view moves forward when looking straight down
		GlideStepMax = 0.16, -- studs, most the glide moves the view in one frame, TEMPORARY
	}),

	Grab = table.freeze({
		Cooldown = 1, -- s, SET
		WindUp = 0.2, -- s
		ActiveTime = 0.15, -- s
		Reach = 7, -- studs
		HalfAngle = 35, -- degrees
		LagTolerance = 1, -- studs
		TurnLimit = 180, -- degrees/s
		WarningRadius = 20, -- studs
	}),

	Finisher = table.freeze({
		PressDelay = 0.4, -- s
		ReleaseTime = 10, -- s, SET. With no action, she lets go
		Duration = 1.5, -- s
		HeadStart = 2, -- s, SET. She can't walk after letting go
		NoRegrabTime = 3, -- s, SET
		HoldGap = 3.6, -- studs between the two bodies, TEMPORARY
		WallRange = 10, -- studs, TEMPORARY
		FloorPitch = 38, -- degrees, TEMPORARY. Looking down more than this throws at the floor
		FaceFullTime = 3, -- s, TEMPORARY. Then her face is dimmed for the Student
		SoundRadius = 50, -- studs
		DarkTime = 0.5, -- s
	}),

	Spectate = table.freeze({
		SmoothTime = 0.15, -- s the watched view takes to follow
		RoomCameraHeight = 8, -- studs above the floor, TEMPORARY
		RoomCameraStay = 2, -- s, the least between two cuts, TEMPORARY
	}),

	Noise = table.freeze({
		MistakeRadius = 70, -- studs
		CrashRadius = 50, -- studs
		HardFallRadius = 65, -- studs
		StayingDownRadius = 35, -- studs
		RepeatDelay = 2, -- s
		StayingDownRepeat = 1, -- s
		EffectTime = 4, -- s
		MarkerOffset = 5, -- studs
	}),

	Sound = table.freeze({
		WalkRadius = 60, -- studs
		RunRadius = 85, -- studs
		VoiceRadius = 50, -- studs
		VoiceFullRadius = 7, -- studs a voice stays at full volume, before it fades out to VoiceRadius, TEMPORARY
		SprintStepVolume = 1.5, -- times a walking step's loudness at top speed, TEMPORARY
	}),

	Sighting = table.freeze({
		Range = 100, -- studs
		FacingAngle = 100, -- degrees
		UpdatesPerSecond = 5, -- times/s
		SpotTime = 0.2, -- s
	}),

	Tasks = table.freeze({
		PerStudent = 2, -- tasks, TEMPORARY
		PickupHold = 0.5, -- s
		LockerHold = 1, -- s
		TrayHold = 1, -- s, TEMPORARY
		PapersPerRoom = 3, -- papers, TEMPORARY
		PromptDistance = 8, -- studs, TEMPORARY
		DistanceTolerance = 2, -- studs the server allows beyond PromptDistance, TEMPORARY
		HoldTolerance = 0.2, -- s a hold may arrive short, or end before its trigger, TEMPORARY
		HoldGrace = 2, -- s past its length before an unfinished hold is dropped, TEMPORARY
	}),

	Spawn = table.freeze({
		StudentZones = 4, -- zones
		ChaserDistance = 120, -- studs
		LoadTimeout = 10, -- s
		FallReturnTime = 2, -- s
		FaceHoldTime = 5, -- s, longest a body that is free to move waits for its view, TEMPORARY
	}),

	Network = table.freeze({
		MaxCallsPerSecond = 10, -- calls/s per player per remote, TEMPORARY
	}),

	Debug = table.freeze({
		LookBackTest = false, -- true only in playtest 2, TEMPORARY
	}),
})
