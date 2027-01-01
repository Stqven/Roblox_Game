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

-- Longer than the action normally takes to follow, which is a frame or two.
local RESEND_AFTER = 0.25 -- s
-- How long the other value is held first. One frame is too short to count.
local RESEND_HOLD = 0.1 -- s

local windowFocused = true
local forced = false
local action: InputAction? = nil
local binding: InputBinding? = nil
local sent = false
local sentAt = 0
local heldUntil = 0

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

-- The action has been seen to stay on after windows changed places, which left every action off.
-- Firing the same value again does nothing then, but the other value and then this one does. So when
-- the two still differ after a moment, this fires the other value and shortly after the right one.
local function update()
	local gate, fire = action, binding
	if not gate or not fire then
		return
	end
	if os.clock() < heldUntil then
		return
	end
	local now = blocked()
	local differs = (gate:GetState() == true) ~= now
	if now ~= sent then
		sent = now
		sentAt = os.clock()
		fire:Fire(now)
	elseif differs and os.clock() - sentAt > RESEND_AFTER then
		sent = not now
		heldUntil = os.clock() + RESEND_HOLD
		fire:Fire(not now)
	end
end

-- Whether keys are going to the chat, a menu or another window, whatever the player's status.
function InputController.keysElsewhere(): boolean
	return blocked()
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
	action = gate:WaitForChild("Blocked") :: InputAction
	binding = (action :: InputAction):WaitForChild("Client") :: InputBinding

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
	-- WindowFocused doesn't always come when a player returns to the window. A key or click that
	-- arrives here shows they are back, so that their actions can't stay off for good.
	UserInputService.InputBegan:Connect(function()
		if not windowFocused then
			windowFocused = true
			update()
		end
	end)
end

-- For test places only: never blocked, because only one test window can be in front.
function InputController.setForced(on: boolean)
	forced = on
	-- At once, because a window behind another one may draw no frames.
	update()
end

function InputController.start()
	task.spawn(run)
end

return InputController
