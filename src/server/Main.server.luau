-- Server entry point: checks the config, then starts each service.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ConfigCheck = require(script.Parent.ConfigCheck)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

-- Must run before any service is required, so a bad config stops the server.
ConfigCheck.run(GameConfig)

local BodyService = require(script.Parent.Services.BodyService)
local DataService = require(script.Parent.Services.DataService)
local InputService = require(script.Parent.Services.InputService)
local PlayerState = require(script.Parent.Services.PlayerState)
local RateLimiter = require(script.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Services.RemoteGuard)
local RoundService = require(script.Parent.Services.RoundService)
local RoundState = require(script.Parent.Services.RoundState)
local Simulation = require(ReplicatedStorage.Shared.Movement.Simulation)

BodyService.start()
InputService.start()
Simulation.start()
PlayerState.start()
RoundState.start()
RateLimiter.start()
RemoteGuard.start()
DataService.start()
RoundService.start()
