-- Client entry point: runs on each player's device.
local HudController = require(script.Parent.Controllers.HudController)
local SpawnController = require(script.Parent.Controllers.SpawnController)
local UIController = require(script.Parent.Controllers.UIController)

-- First, because UIController waits for saved data.
HudController.start()
SpawnController.start()
UIController.start()
