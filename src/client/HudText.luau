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

	Chaser = "Chaser",
	Student = "Student",
	StudentCaught = "Student (caught)",
	NoRoleThisRound = "No role this round",
	NoRoleYet = "No role yet",
	StudentsLeft = "Students left: {count}",
	Tasks = "Tasks: {done} / {total}",

	-- Over the bar that shows how long until the Chaser can grab again.
	Grab = "Grab",

	-- What the Chaser can do with a Student in her hands.
	HoldKeys = "Right click: throw    G: let go    {time}",
	HoldOther = "Throw or let go    {time}",

	-- The card shown when a round gives a player a role.
	RoleCardTitle = table.freeze({
		Chaser = "You are the Chaser",
		Student = "You are a Student",
	}) :: { [string]: string },
	ChaserGoal = "Catch every Student before time runs out.",
	StudentGoal = "Don't get caught before time runs out.",

	-- Keyed by the server's Reason. A winner is never shown.
	Reason = table.freeze({
		AllOut = "All Students are out",
		TimeUp = "Time up: {count} survived",
		ChaserLeft = "Round cancelled: the Chaser left",
	}) :: { [string]: string },
	OtherReason = "The round ended",
})
