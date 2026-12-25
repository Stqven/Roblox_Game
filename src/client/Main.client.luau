-- Client entry point: runs on each player's device.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ChaserLook = require(script.Parent.Controllers.ChaserLook)
local HudController = require(script.Parent.Controllers.HudController)
local SpawnController = require(script.Parent.Controllers.SpawnController)
local UIController = require(script.Parent.Controllers.UIController)
local ViewController = require(script.Parent.Controllers.ViewController)
local Simulation = require(ReplicatedStorage.Shared.Movement.Simulation)

-- First, because UIController waits for saved data.
Simulation.start()
ViewController.start()
ChaserLook.start()
HudController.start()
SpawnController.start()
UIController.start()
