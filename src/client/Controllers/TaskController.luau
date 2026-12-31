-- Shows the task count, keeps the newest list of task places and turns prompts on and off. It has no
-- task rules: the server decides everything, so a forced prompt gains nothing.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HudController = require(script.Parent.HudController)
local InputController = require(script.Parent.InputController)
local SlideState = require(ReplicatedStorage.Shared.Movement.SlideState)
local HudText = require(script.Parent.Parent.HudText)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TaskTypes = require(ReplicatedStorage.Shared.TaskTypes)

local TaskController = {}

-- How many times its text size the longest count text is wide.
local TEXT_LENGTH = 9
local SHOWN_IN: { [string]: boolean } = { Preparing = true, Playing = true, Results = true }

local places: { TaskTypes.TaskPlace } = {}

local function listen()
	local remote = Remotes.get("TaskPlaces") :: RemoteEvent
	remote.OnClientEvent:Connect(function(_roundId: number, list: { TaskTypes.TaskPlace })
		places = list
	end)
end

local function run()
	local player = Players.LocalPlayer
	local hud = player:WaitForChild("PlayerGui"):WaitForChild("HUD") :: ScreenGui
	local slot = hud:WaitForChild("TasksSlot") :: Frame

	local label = HudController.newLabel("Tasks")
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.fromScale(0, 0.5)
	label.Visible = false
	label.Parent = slot

	local round = ReplicatedStorage:WaitForChild("RoundState")
	RunService.PreRender:Connect(function()
		local state = (round:GetAttribute("State") or "") :: string
		-- On only for an Alive Student who is not typing, in the menu or standing up from a slide.
		local character = player.Character
		ProximityPromptService.Enabled = state == "Playing"
			and player:GetAttribute("Role") == "Student"
			and InputController.canAct()
			and not (character and SlideState.isStandingUp(character))

		local total = (round:GetAttribute("TasksTotal") or 0) :: number
		label.Visible = total > 0 and SHOWN_IN[state] == true
		if label.Visible then
			local textSize = HudController.textSize(hud.AbsoluteSize.Y, slot.AbsoluteSize.X, TEXT_LENGTH)
			label.TextSize = textSize
			label.Size = UDim2.new(1, 0, 0, HudController.lineHeight(textSize))
			local done = (round:GetAttribute("TasksDone") or 0) :: number
			label.Text = (HudText.Tasks:gsub("{done}", tostring(done)):gsub("{total}", tostring(total)))
		end
	end)
end

-- Empty for the Chaser and between rounds.
function TaskController.getPlaces(): { TaskTypes.TaskPlace }
	return places
end

function TaskController.start()
	task.spawn(listen)
	task.spawn(run)
end

return TaskController
