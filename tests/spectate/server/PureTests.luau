-- Test only. Checks who may be watched and who is next, without players.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Spectating = require(Shared:WaitForChild("Spectating") :: ModuleScript) :: any
local Remotes = require(Shared:WaitForChild("Remotes") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

return function(check: Check)
	local starts = {}
	for _, role in { "None", "Student", "Chaser" } do
		for _, status in { "Lobby", "Alive", "Grabbed", "Spectating" } do
			if Spectating.canStart(role, status) then
				table.insert(starts, `{role} {status}`)
			end
		end
	end
	check(
		"pure only a free Student may be chosen",
		table.concat(starts, ", ") == "Student Alive",
		table.concat(starts, ", ")
	)
	check(
		"pure a grabbed Student is kept until the throw",
		Spectating.canKeep("Student", "Grabbed", false) == true
			and Spectating.canKeep("Student", "Grabbed", nil)
			and not Spectating.canKeep("Student", "Grabbed", true)
			and not Spectating.canKeep("Student", "Spectating", false)
			and not Spectating.canKeep("Chaser", "Alive", false),
		"kept, then not"
	)
	local ids = { 30, 10, 20 }
	check(
		"pure next and previous go round",
		Spectating.pick(ids, 10, 1) == 20
			and Spectating.pick(ids, 30, 1) == 10
			and Spectating.pick(ids, 10, -1) == 30
			and Spectating.pick(ids, 30, -1) == 20,
		"both ways"
	)
	check(
		"pure someone who has gone",
		Spectating.pick(ids, 15, 1) == 20
			and Spectating.pick(ids, 15, -1) == 10
			and Spectating.pick(ids, nil, 1) == 10
			and Spectating.pick({}, 15, 1) == nil
			and Spectating.pick({ -2, -1 }, -2, 1) == -1,
		"the one after them, or nil"
	)
	local rules = Remotes.list.Spectate.fromClient
	check(
		"pure the remote is only for a caught Student",
		rules.needsRound == true
			and table.concat(rules.statuses) == "Spectating"
			and table.concat(rules.roles) == "Student",
		table.concat(rules.statuses)
	)
end
