-- Shows the task count, keeps the newest list of task places and turns prompts on and off. It has no
-- task rules: the server decides everything, so a forced prompt gains nothing.
--
-- A player with their hands full sees only the prompts of what they carry, and nobody else sees those.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local HudController = require(script.Parent.HudController)
local InputController = require(script.Parent.InputController)
local SlideState = require(ReplicatedStorage.Shared.Movement.SlideState)
local HudText = require(script.Parent.Parent.HudText)
local Knockdown = require(ReplicatedStorage.Shared.Movement.Knockdown)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TaskTypes = require(ReplicatedStorage.Shared.TaskTypes)

local TaskController = {}

-- How many times its text size the longest count text is wide.
local TEXT_LENGTH = 9
local SHOWN_IN: { [string]: boolean } = { Preparing = true, Playing = true, Results = true }

local places: { TaskTypes.TaskPlace } = {}
-- Prompts turned off here, to be turned on again. The server may have turned off others.
local hidden: { [Instance]: boolean } = {}

local function listen()
	local remote = Remotes.get("TaskPlaces") :: RemoteEvent
	remote.OnClientEvent:Connect(function(_roundId: number, list: { TaskTypes.TaskPlace })
		places = list
	end)
end

local function isComplete(taskId: unknown): boolean
	for _, place in places do
		if place.id == taskId then
			return place.state == "Complete"
		end
	end
	return false
end

-- Whether someone has the thing a task is about in their hands.
local function isCarried(taskId: unknown): boolean
	local made = Workspace:FindFirstChild("Tasks")
	local folder = made and made:FindFirstChild(tostring(taskId))
	return folder ~= nil and folder:GetAttribute("Carrier") ~= nil
end

local function filterPrompts()
	local userId = Players.LocalPlayer.UserId
	local carried = TaskController.getCarried()
	for prompt in hidden do
		if not prompt.Parent then
			hidden[prompt] = nil
		end
	end
	for _, prompt in CollectionService:GetTagged("TaskPrompt") do
		if not prompt:IsA("ProximityPrompt") then
			continue
		end
		local taskId, onlyFor = prompt:GetAttribute("TaskId"), prompt:GetAttribute("OnlyFor")
		local mine: boolean
		if carried then
			mine = taskId == carried and onlyFor == userId
		else
			-- What another Student is carrying can't be picked up until they lose it.
			mine = onlyFor == nil and not isCarried(taskId)
		end
		if not mine and prompt.Enabled then
			hidden[prompt] = true
			prompt.Enabled = false
		elseif mine and hidden[prompt] then
			hidden[prompt] = nil
			prompt.Enabled = not isComplete(taskId)
		end
	end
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
		local character = player.Character
		-- On only for an Alive Student who is on their feet, and not typing, in the menu or standing up
		-- from a slide.
		ProximityPromptService.Enabled = state == "Playing"
			and player:GetAttribute("Role") == "Student"
			and InputController.canAct()
			and not (character ~= nil and (Knockdown.isDown(character) or SlideState.isStandingUp(character)))

		filterPrompts()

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

-- The id of the task whose object the local player is carrying.
function TaskController.getCarried(): number?
	local made = Workspace:FindFirstChild("Tasks")
	if made then
		for _, folder in made:GetChildren() do
			if folder:GetAttribute("Carrier") == Players.LocalPlayer.UserId then
				return tonumber(folder.Name)
			end
		end
	end
	return nil
end

function TaskController.start()
	task.spawn(listen)
	task.spawn(run)
end

return TaskController
