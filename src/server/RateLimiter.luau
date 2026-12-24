-- Limits how often each player can call each remote, in one-second windows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local RateLimiter = {}

type Window = { openedAt: number, calls: number }

-- Only players in the server have an entry.
local windows: { [Player]: { [string]: Window } } = {}

local function onPlayerAdded(player: Player)
	-- A player who already left gets no entry, and one already here keeps their counts.
	if player.Parent == Players and not windows[player] then
		windows[player] = {}
	end
end

-- Counts one call. False if the player is over the limit or has no entry.
function RateLimiter.allow(player: Player, name: string): boolean
	local byName = windows[player]
	if not byName then
		return false
	end

	local now = os.clock()
	local window = byName[name]
	if not window or now - window.openedAt >= 1 then
		window = { openedAt = now, calls = 0 }
		byName[name] = window
	end

	if window.calls >= GameConfig.Network.MaxCallsPerSecond then
		return false
	end
	window.calls += 1
	return true
end

function RateLimiter.start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		windows[player] = nil
	end)
end

return RateLimiter
