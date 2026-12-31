-- Where the server says that a player made a noise. Whatever makes one calls raise, and whatever
-- reacts to noise listens with onRaised. It has no rules about range, repeats or sound.
--
-- The position is always the server's own. No client can reach this.
local NoiseEvents = {}

export type Kind = "TaskMistake" | "StudentCrash" | "StayingDown"
export type Callback = (kind: Kind, position: Vector3, player: Player) -> ()

local callbacks: { Callback } = {}

-- Callbacks run at once, in the order they were added, and must not yield.
function NoiseEvents.onRaised(callback: Callback)
	table.insert(callbacks, callback)
end

function NoiseEvents.raise(kind: Kind, position: Vector3, player: Player)
	for _, callback in callbacks do
		callback(kind, position, player)
	end
end

return NoiseEvents
