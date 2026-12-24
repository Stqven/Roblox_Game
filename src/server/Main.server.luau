-- Server entry point: checks the config, then starts each service.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ConfigCheck = require(script.Parent.ConfigCheck)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

-- Must run before any service is required, so a bad config stops the server.
ConfigCheck.run(GameConfig)

local DataService = require(script.Parent.Services.DataService)

DataService.start()
