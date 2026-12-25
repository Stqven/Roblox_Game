-- Loads and saves each player's coins, and shows them on the leaderboard.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local DataService = {}

type PlayerData = { coins: number? }

local store: DataStore? = nil
-- Only players whose data loaded are saved, so a failed load can't wipe progress. Each one's Coins
-- value is kept here too: a player who is leaving may have lost their children by the time the save
-- runs, and this still holds the last value.
local loaded: { [Player]: IntValue } = {}

local function keyFor(player: Player): string
	return "player_" .. player.UserId
end

local function save(player: Player)
	local dataStore = store
	local coins = loaded[player]
	if not dataStore or not coins then
		return
	end

	local value = coins.Value
	local ok, err = pcall(function()
		dataStore:UpdateAsync(keyFor(player), function(old: PlayerData?)
			local data: PlayerData = old or {}
			data.coins = value
			return data
		end)
	end)
	if not ok then
		warn(`Could not save {player.Name}: {err}`)
	end
end

local function onPlayerAdded(player: Player)
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = GameConfig.Data.StartingCoins

	local dataStore = store
	if dataStore then
		local ok, result = pcall(function()
			return dataStore:GetAsync(keyFor(player))
		end)
		if ok then
			if result and result.coins then
				coins.Value = result.coins
			end
			if player.Parent then
				loaded[player] = coins
			end
		else
			warn(`Could not load {player.Name}, so this session won't be saved: {result}`)
		end
	end

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	coins.Parent = leaderstats
	leaderstats.Parent = player
end

-- standIn replaces the real data store, for the coin test only.
function DataService.start(standIn: any?)
	local ok, result = pcall(function()
		return standIn or DataStoreService:GetDataStore("PlayerData")
	end)
	if ok then
		store = result
	else
		warn(`Saving is off: {result}`)
	end

	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		save(player)
		loaded[player] = nil
	end)

	-- Save everyone before the server shuts down.
	game:BindToClose(function()
		local pending = 0
		for _, player in Players:GetPlayers() do
			pending += 1
			task.spawn(function()
				save(player)
				pending -= 1
			end)
		end
		while pending > 0 do
			task.wait()
		end
	end)

	task.spawn(function()
		while true do
			task.wait(GameConfig.Data.AutosaveSeconds)
			for _, player in Players:GetPlayers() do
				task.spawn(save, player)
			end
		end
	end)
end

return DataService
