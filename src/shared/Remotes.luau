-- The only list of remotes. The server creates them from it in RemoteGuard.
--
-- Use a RemoteEvent for important events. Use an UnreliableRemoteEvent only for disposable updates
-- under 1,000 bytes.
--
-- Attributes and remotes can arrive in either order, so a handler reads the current attribute,
-- listens for changes and never assumes one came first.
--
-- Strings, tables and Instances are left out of ArgType because they need their own size or content
-- checks.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerTypes = require(script.Parent.PlayerTypes)

export type ArgType = "boolean" | "number" | "Vector3"

-- What a client must satisfy to call a remote. With needsRound the client sends the round id first.
export type ClientRules = {
	args: { ArgType },
	roles: { PlayerTypes.Role },
	statuses: { PlayerTypes.Status },
	needsRound: boolean,
}

export type Definition = {
	unreliable: boolean,
	fromClient: ClientRules?, -- nil means server to client only
}

local Remotes = {}

Remotes.list = table.freeze({
	-- The client's new round character is in the world and its area has loaded.
	SpawnReady = {
		unreliable = false,
		fromClient = {
			args = {},
			roles = { "None", "Student", "Chaser" },
			statuses = { "Alive" },
			needsRound = true,
		},
	},
	-- The round id and every task's place. Only Students are sent a list with anything in it.
	TaskPlaces = { unreliable = false },
	-- The Student, the Chaser and a Throw.Started. For showing the throw only.
	ThrowStarted = { unreliable = false },
	-- Whether the Chaser sees the Student it is sent to. No one else is told.
	Spotted = { unreliable = false },
	-- Where the Chaser is on the minimap, to Students only. The round id, then "Seen" with her x and z
	-- while a Student sees her, "Hidden" with the server time she was last seen and no place, or
	-- "Clear" when the Chaser changes. Reliable, so that the three arrive in order.
	Sighting = { unreliable = false },
	-- The UserId of the Student a caught player asks to watch. SpectateService checks who that is.
	Spectate = {
		unreliable = false,
		fromClient = {
			args = { "number" },
			roles = { "Student" },
			statuses = { "Spectating" },
			needsRound = true,
		},
	},
	-- A noise's kind and place, for its sound. Only players in range are told, and the
	-- Chaser only of a place near it.
	NoiseMade = { unreliable = false },
}) :: { [string]: Definition }

-- Yields until the server has created the remote.
function Remotes.get(name: string): RemoteEvent | UnreliableRemoteEvent
	local folder = ReplicatedStorage:WaitForChild("RemoteEvents")
	return folder:WaitForChild(name) :: any
end

return Remotes
