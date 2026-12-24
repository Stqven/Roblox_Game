-- Creates every remote and checks each client call before its handler runs.
-- A refused call is dropped silently. Client values are untrusted: nothing indexes, compares or
-- joins one before its type is checked.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RateLimiter = require(script.Parent.Parent.RateLimiter)
local PlayerState = require(script.Parent.PlayerState)
local RoundState = require(script.Parent.RoundState)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local RemoteGuard = {}

-- Receives the checked arguments, without the round id.
type Handler = (player: Player, ...any) -> ()

local handlers: { [string]: Handler } = {}

local function isFinite(number: number): boolean
	-- NaN fails both comparisons.
	return number > -math.huge and number < math.huge
end

local function isValid(value: any, kind: Remotes.ArgType): boolean
	if typeof(value) ~= kind then
		return false
	end
	if kind == "number" then
		return isFinite(value)
	end
	if kind == "Vector3" then
		return isFinite(value.X) and isFinite(value.Y) and isFinite(value.Z)
	end
	return true
end

local function onCall(name: string, rules: Remotes.ClientRules?, player: Player, ...: any)
	-- First, so that invalid calls count toward the limit too.
	if not RateLimiter.allow(player, name) then
		return
	end

	local handler = handlers[name]
	if not rules or not handler then
		return
	end

	local args = table.pack(...)
	local offset = if rules.needsRound then 1 else 0
	if args.n ~= #rules.args + offset then
		return
	end

	if rules.needsRound and not isValid(args[1], "number") then
		return
	end
	for index, kind in rules.args do
		if not isValid(args[index + offset], kind) then
			return
		end
	end

	if not table.find(rules.roles, PlayerState.getRole(player)) then
		return
	end
	if not table.find(rules.statuses, PlayerState.getStatus(player)) then
		return
	end

	if rules.needsRound then
		local openId = RoundState.getId()
		if openId == 0 or args[1] ~= openId then
			return
		end
	end

	handler(player, table.unpack(args, 1 + offset, args.n))
end

-- Sets the one handler for a remote that clients may call.
function RemoteGuard.handle(name: string, handler: Handler)
	local definition = Remotes.list[name]
	if not definition then
		error(`No remote is named {name}`)
	end
	if not definition.fromClient then
		error(`Remote {name} is server to client only`)
	end
	if handlers[name] then
		error(`Remote {name} already has a handler`)
	end
	handlers[name] = handler
end

function RemoteGuard.start()
	local folder = Instance.new("Folder")
	folder.Name = "RemoteEvents"

	-- Every remote is connected, so calls nothing handles are dropped instead of queued.
	for name, definition in Remotes.list do
		local className = if definition.unreliable then "UnreliableRemoteEvent" else "RemoteEvent"
		local remote = Instance.new(className) :: RemoteEvent
		remote.Name = name
		remote.OnServerEvent:Connect(function(player, ...)
			onCall(name, definition.fromClient, player, ...)
		end)
		remote.Parent = folder
	end

	folder.Parent = ReplicatedStorage
end

return RemoteGuard
