-- Test only, built by sighting.project.json and never published. Holds the camera facing where the
-- server asks, records every message the game's remotes send this client, and tells the server what
-- this screen's minimap really shows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SightingBot = require(ReplicatedStorage:WaitForChild("SightingBot") :: ModuleScript) :: any
SightingBot.start()

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local MinimapController = require(controllers:WaitForChild("MinimapController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("SightingTestAsk") :: RemoteFunction

type Entry = { name: string, count: number, args: { any }, at: number }

local log: { Entry } = {}

local function record(remote: Instance)
	if not remote:IsA("RemoteEvent") and not remote:IsA("UnreliableRemoteEvent") then
		return
	end
	local event = (remote :: any).OnClientEvent :: RBXScriptSignal
	event:Connect(function(...)
		local entry =
			{ name = remote.Name, count = select("#", ...), args = { ... }, at = Workspace:GetServerTimeNow() }
		table.insert(log, entry)
	end)
end

local remotes = ReplicatedStorage:WaitForChild("RemoteEvents")
remotes.ChildAdded:Connect(record)
for _, remote in remotes:GetChildren() do
	record(remote)
end

-- The camera is held this way while set.
local held: { yaw: number, pitch: number }? = nil

local function minimap(): Instance?
	local gui = player:FindFirstChild("PlayerGui")
	local hud = gui and gui:FindFirstChild("HUD")
	local slot = hud and hud:FindFirstChild("MinimapSlot")
	return slot and slot:FindFirstChild("Map")
end

local function scale(object: GuiObject): Vector2
	return Vector2.new(object.Position.X.Scale, object.Position.Y.Scale)
end

-- Read from the instances themselves, beside what the controller says it shows.
local function state(): { [string]: any }
	local result: { [string]: any } = { shown = MinimapController.shown(), mapVisible = false, icons = 0 }
	local map = minimap()
	if not map or not map:IsA("GuiObject") then
		return result
	end
	result.mapVisible = map.Visible
	for _, child in map:GetChildren() do
		if not child:IsA("GuiObject") or not child.Visible or not map.Visible then
			continue
		end
		if child.Name == "Chaser" then
			result.icons += 1
			result.iconAt = scale(child)
		elseif child.Name == "LastSeen" and child:IsA("TextLabel") then
			result.questionAt = scale(child)
			result.questionText = child.Text
		elseif child.Name == "Seconds" and child:IsA("TextLabel") then
			result.secondsText = child.Text
		elseif child.Name == "Arrow" then
			result.arrowAt = scale(child)
			result.arrowTurn = child.Rotation
		end
	end
	return result
end

-- When the icon first showed since it was last asked to watch.
local watching = false
local appeared: number? = nil

RunService.PreRender:Connect(function()
	if watching and not appeared and state().icons > 0 then
		appeared = Workspace:GetServerTimeNow()
	end
end)

local function answer(question: string, value: any): any
	if question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "state" then
		return state()
	elseif question == "arm" then
		appeared, watching = nil, true
		return state().icons
	elseif question == "appeared" then
		return appeared
	elseif question == "count" then
		return #log
	elseif question == "log" then
		return table.move(log, value + 1, #log, 1, {})
	elseif question == "place" then
		return MinimapController.place(value.X, value.Y)
	elseif question == "ping" then
		return player:GetNetworkPing()
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	end
	return true
end

ask.OnClientInvoke = answer

RunService:BindToRenderStep("SightingTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position)
			* CFrame.Angles(0, held.yaw, 0)
			* CFrame.Angles(held.pitch, 0, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("SightingTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
