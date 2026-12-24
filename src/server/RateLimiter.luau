-- Limits how often each player can call each remote, over a sliding one-second window.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local RateLimiter = {}

-- For each remote, the times of the calls accepted in the last second, oldest first. Refused calls
-- are not kept, so a list never grows past the limit. Only players in the server have an entry.
local accepted: { [Player]: { [string]: { number } } } = {}

local function onPlayerAdded(player: Player)
	-- A player who already left gets no entry, and one already here keeps their call times.
	if player.Parent == Players and not accepted[player] then
		accepted[player] = {}
	end
end

-- Accepts and records one call. False if the player has no entry, or already had the limit accepted
-- in the last second.
function RateLimiter.allow(player: Player, name: string): boolean
	local byName = accepted[player]
	if not byName then
		return false
	end

	local times = byName[name]
	if not times then
		times = {}
		byName[name] = times
	end

	local now = os.clock()
	while times[1] and now - times[1] >= 1 do
		table.remove(times, 1)
	end

	if #times >= GameConfig.Network.MaxCallsPerSecond then
		return false
	end
	table.insert(times, now)
	return true
end

function RateLimiter.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		accepted[player] = nil
	end)
end

return RateLimiter
