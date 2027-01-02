-- Who hears whom in voice chat. Pure: VoiceService applies it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

export type Person = { userId: number, status: PlayerTypes.Status }

export type Plan = {
	-- By speaker, everyone who may hear them, sorted. Their own id is always there, so it is never empty.
	access: { [number]: { number } },
	-- By speaker, whether their voice comes from their body.
	emitter: { [number]: boolean },
	-- By Spectating listener, the other spectators whose voices go straight to them, sorted.
	wired: { [number]: { number } },
}

local VoiceRules = {}

-- A caught player is heard only by other caught players.
function VoiceRules.canHear(speaker: PlayerTypes.Status, listener: PlayerTypes.Status): boolean
	return speaker ~= "Spectating" or listener == "Spectating"
end

function VoiceRules.plan(people: { Person }): Plan
	local plan: Plan = { access = {}, emitter = {}, wired = {} }
	for _, speaker in people do
		local access = {}
		for _, listener in people do
			if listener.userId == speaker.userId or VoiceRules.canHear(speaker.status, listener.status) then
				table.insert(access, listener.userId)
			end
		end
		table.sort(access)
		plan.access[speaker.userId] = access
		plan.emitter[speaker.userId] = speaker.status ~= "Spectating"
	end
	for _, listener in people do
		if listener.status == "Spectating" then
			local wired = {}
			for _, speaker in people do
				if speaker.userId ~= listener.userId and speaker.status == "Spectating" then
					table.insert(wired, speaker.userId)
				end
			end
			table.sort(wired)
			plan.wired[listener.userId] = wired
		end
	end
	return plan
end

return VoiceRules
