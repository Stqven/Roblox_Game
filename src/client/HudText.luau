-- Every string the HUD shows, in one table so it can be translated later. {name} marks a value.
-- All wording is a placeholder.
return table.freeze({
	CoinsLoading = "Loading...",
	Coins = "Coins: {count}",

	Waiting = "Waiting for players",
	WaitingForOne = "Waiting for {count} more player",
	WaitingForMany = "Waiting for {count} more players",
	Intermission = "Next round in {time}",
	Preparing = "Get ready {time}",
	Playing = "{time}",
	Results = "Round over",
	-- On the lobby sign, for those who wait while others play.
	SignPlaying = "Round in progress {time}",

	Chaser = "Chaser",
	Student = "Student",
	StudentCaught = "Student (caught)",
	NoRoleThisRound = "No role this round",
	NoRoleYet = "No role yet",
	StudentsLeft = "Students left: {count}",
	Tasks = "Tasks: {done} / {total}",

	-- On the minimap, where the Chaser was last seen and how long ago.
	MapLastSeen = "?",
	MapSeconds = "{count} s",

	-- Over the bar that shows how long until the Chaser can grab again.
	Grab = "Grab",

	-- What the Chaser can do with a Student in her hands.
	HoldKeys = "Right click: throw    G: let go    {time}",
	HoldOther = "Throw or let go    {time}",

	-- Under the view of a caught player. A key may follow the last four, in brackets.
	Watching = "Watching {name}",
	NoOneToWatch = "No one left to watch",
	WatchPrevious = "Previous",
	WatchNext = "Next",
	WatchRoom = "Room camera",
	WatchEyes = "Their eyes",

	-- The card shown when a round gives a player a role.
	RoleCardTitle = table.freeze({
		Chaser = "You are the Chaser",
		Student = "You are a Student",
	}) :: { [string]: string },
	ChaserGoal = "Catch every Student before time runs out.",
	StudentGoal = "Finish every task before time runs out.",

	-- Keyed by the reason in the round's result. Each says who won.
	Reason = table.freeze({
		TasksDone = "Students win: every task is done",
		AllCaught = "Chaser wins: every Student was caught",
		TimeUp = "Chaser wins: time ran out",
		Cancelled = "No winner: too few players to go on",
	}) :: { [string]: string },
	OtherReason = "The round ended",
	-- Under the result.
	Counts = "Tasks: {done} / {total}    Students caught: {caught}",
})
