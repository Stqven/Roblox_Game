-- Test only. Checks who hears whom in every mix of statuses, without players.
local ServerScriptService = game:GetService("ServerScriptService")

local VoiceRules = require(ServerScriptService:WaitForChild("Server"):WaitForChild("VoiceRules") :: ModuleScript) :: any

type Check = (name: string, ok: boolean, detail: string) -> ()

local STATUSES = { "Lobby", "Alive", "Grabbed", "Spectating" }
-- Test players can have negative ids. Not in order, so that sorting counts.
local IDS = { 30, -2, 7, -1 }

return function(check: Check)
	local deaf = {}
	for _, speaker in STATUSES do
		for _, listener in STATUSES do
			if not VoiceRules.canHear(speaker, listener) then
				table.insert(deaf, `{speaker} to {listener}`)
			end
		end
	end
	local wantedDeaf = "Spectating to Lobby, Spectating to Alive, Spectating to Grabbed"
	check(
		"pure only a spectator is not heard, and only by those still in",
		table.concat(deaf, ", ") == wantedDeaf,
		table.concat(deaf, ", ")
	)

	local lists, emitters, wires = {}, {}, {}
	local mixes = 0
	for mix = 0, (#STATUSES) ^ #IDS - 1 do
		local people, status = {}, {}
		local rest = mix
		for _, id in IDS do
			local one = STATUSES[rest % #STATUSES + 1]
			rest //= #STATUSES
			status[id] = one
			table.insert(people, { userId = id, status = one })
		end
		local plan = VoiceRules.plan(people)
		mixes += 1
		for _, speaker in IDS do
			local wanted = {}
			for _, listener in IDS do
				if listener == speaker or status[speaker] ~= "Spectating" or status[listener] == "Spectating" then
					table.insert(wanted, listener)
				end
			end
			table.sort(wanted)
			local got = plan.access[speaker]
			if not got or table.concat(got, ",") ~= table.concat(wanted, ",") then
				table.insert(lists, `mix {mix}, speaker {speaker}`)
			end
			if plan.emitter[speaker] ~= (status[speaker] ~= "Spectating") then
				table.insert(emitters, `mix {mix}, speaker {speaker}`)
			end
		end
		for _, listener in IDS do
			local wanted = {}
			for _, speaker in IDS do
				if speaker ~= listener and status[speaker] == "Spectating" then
					table.insert(wanted, speaker)
				end
			end
			table.sort(wanted)
			local got = plan.wired[listener]
			local right = if status[listener] == "Spectating"
				then got ~= nil and table.concat(got, ",") == table.concat(wanted, ",")
				else got == nil
			if not right then
				table.insert(wires, `mix {mix}, listener {listener}`)
			end
		end
	end
	local function line(name: string, problems: { string })
		check(name, #problems == 0, `{#problems} wrong in {mixes} mixes {problems[1] or ""}`)
	end
	line("pure each list is sorted, has the speaker, and everyone who may hear them", lists)
	line("pure no spectator has an emitter, and everyone else does", emitters)
	line("pure spectators are wired only to the other spectators", wires)
end
