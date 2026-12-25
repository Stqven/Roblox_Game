-- Tells the server when the local player's keys are going somewhere else, such as the chat, so that
-- typing never makes an action. This only saves a player from accidents: the simulation decides what
-- is allowed. UserInputService is used here to decide that, and never for movement.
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
	if forced then
		return false
	end
	local chat = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	return not windowFocused
		or GuiService.MenuIsOpen
		or UserInputService:GetFocusedTextBox() ~= nil
		or (chat ~= nil and chat.IsFocused)
end

-- Whether the local player's keys do anything now. For showing or hiding what they can do.
function InputController.canAct(): boolean
	local player = Players.LocalPlayer
	return not blocked()
		and Actions.allowed(
			(player:GetAttribute("Role") or "None") :: any,
			(player:GetAttribute("Status") or "Lobby") :: any
		)
end

local function run()
	local gate = Players.LocalPlayer:WaitForChild("GateContext")
	local binding = gate:WaitForChild("Blocked"):WaitForChild("Client") :: InputBinding
	local sent = false

	local function update()
		local now = blocked()
		if now ~= sent then
			sent = now
			binding:Fire(now)
		end
	end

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

-- For test places only: never blocked, because only one test window can be in front.
function InputController.setForced(on: boolean)
	forced = on
end

function InputController.start()
	task.spawn(run)
end

return InputController
