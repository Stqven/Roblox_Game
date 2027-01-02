-- Server entry point: checks the config, then starts each service.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ConfigCheck = require(script.Parent.ConfigCheck)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

-- Must run before any service is required, so a bad config stops the server.
ConfigCheck.run(GameConfig)

local BodyService = require(script.Parent.Services.BodyService)
local ChaseService = require(script.Parent.Services.ChaseService)
local CrashService = require(script.Parent.Services.CrashService)
local DataService = require(script.Parent.Services.DataService)
local GrabService = require(script.Parent.Services.GrabService)
local HoldService = require(script.Parent.Services.HoldService)
local InputService = require(script.Parent.Services.InputService)
local LostItemService = require(script.Parent.Services.LostItemService)
local NoiseDebug = require(script.Parent.NoiseDebug)
local NoiseService = require(script.Parent.Services.NoiseService)
local PlayerState = require(script.Parent.Services.PlayerState)
local RateLimiter = require(script.Parent.RateLimiter)
local RemoteGuard = require(script.Parent.Services.RemoteGuard)
local RoleService = require(script.Parent.Services.RoleService)
local RoundService = require(script.Parent.Services.RoundService)
local RoundState = require(script.Parent.Services.RoundState)
local SightingService = require(script.Parent.Services.SightingService)
local Simulation = require(ReplicatedStorage.Shared.Movement.Simulation)
local SlidePose = require(ReplicatedStorage.Shared.Movement.SlidePose)
local SpawnService = require(script.Parent.Services.SpawnService)
local SpectateService = require(script.Parent.Services.SpectateService)
local TaskService = require(script.Parent.Services.TaskService)
local VisionService = require(script.Parent.Services.VisionService)
local VoiceService = require(script.Parent.Services.VoiceService)

BodyService.start()
InputService.start()
Simulation.start()
SlidePose.start()
PlayerState.start()
RoundState.start()
RateLimiter.start()
RemoteGuard.start()
NoiseService.start()
-- Does nothing in a published game.
NoiseDebug.start()
DataService.start()
GrabService.start()
-- Before TaskService, so that a leaver's hold ends before their task is freed.
HoldService.start()
-- After the grabs, so that a Student caught on the same step doesn't fall.
CrashService.start()
VisionService.start()
ChaseService.start()
-- After VisionService, which keeps track of who is leaving.
SightingService.start()
-- Round systems start in the order they register. Roles come first and are set without yielding, so
-- that SpawnService reads them.
RoleService.start()
SpawnService.start()
SpectateService.start()
VoiceService.start()
LostItemService.start()
-- After spawning, which sets every status that the task count reads.
TaskService.start()
RoundService.start()
