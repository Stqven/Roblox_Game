-- Client entry point: runs on each player's device.
local RoundController = require(script.Parent.Controllers.RoundController)
local UIController = require(script.Parent.Controllers.UIController)

-- First, because UIController waits for saved data.
RoundController.start()
UIController.start()
