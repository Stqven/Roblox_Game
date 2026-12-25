-- Turns the local player's input contexts on and off. This only saves them from typing actions by
-- accident: the simulation decides what is allowed, so a forced context gains nothing.
-- UserInputService is used here to decide that, and never for movement.
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local Actions = require(ReplicatedStorage.Shared.Movement.Actions)

local InputController = {}

local windowFocused = true
local forced = false

-- Whether keys are going somewhere else: a text box, the chat, the Roblox menu or another window.
local function blocked(): boolean
	local chat = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	return not windowFocused
		or GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
		or (chat ~= nil and chat.IsFocused)
end

local function run()
	local player = Players.LocalPlayer
	local contexts: { [string]: InputContext } = {}
	for name in Actions.contexts do
		contexts[name] = player:WaitForChild(name) :: InputContext
	end

	local function update()
		local open = Actions.openContexts(
			(player:GetAttribute("Role") or "None") :: any,
			(player:GetAttribute("Status") or "Lobby") :: any,
			player:GetAttribute("Holding") == true,
			blocked(),
			UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1),
			contexts.HoldContext.Enabled and player:GetAttribute("Holding") == true
		)
		for name, context in contexts do
			-- Turning a context off sends the release of whatever was held in it.
			context.Enabled = forced or open[name]
		end
	end

	-- The holding context starts off, so that it waits for the mouse button like any other time.
	contexts.HoldContext.Enabled = false
	update()
	RunService.PreRender:Connect(update)
	-- At once, because frames may stop while the window is away.
	UserInputService.WindowFocusReleased:Connect(function()
		windowFocused = false
		update()
	end)
	UserInputService.WindowFocused:Connect(function()
		windowFocused = true
		update()
	end)
end

-- For the controls test place only: turns every context on, whatever the player is doing.
function InputController.setForced(on: boolean)
	forced = on
end

function InputController.start()
	task.spawn(run)
end

return InputController
