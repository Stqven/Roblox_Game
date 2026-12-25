-- Client entry point: runs on each player's device.
local HudController = require(script.Parent.Controllers.HudController)
local UIController = require(script.Parent.Controllers.UIController)

-- First, because UIController waits for saved data.
HudController.start()
UIController.start()
