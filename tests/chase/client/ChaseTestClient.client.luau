-- Test only, built by chase.project.json and never published. Holds the camera facing where the server
-- asks, presses actions through the test bindings, and tells it what this client sees.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)
local Simulation = require(ReplicatedStorage.Shared.Movement:WaitForChild("Simulation") :: ModuleScript) :: any

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("ChaseTestAsk") :: RemoteFunction

-- The camera is held at this yaw while set.
local held: number? = nil

-- Which way the keys point while set, as on the server.
local pressing: Vector3? = nil
Simulation.directionOverride = function(who: Player): Vector3?
	return if who == player then pressing else nil
end

local function fire(values: { [string]: boolean })
	local context = player:FindFirstChild("ChaserContext") :: Instance
	for name, value in values do
		assert(Actions.contexts.ChaserContext[name], name)
		local binding = (context:FindFirstChild(name) :: Instance):FindFirstChild("Test") :: any
		binding:Fire(value)
	end
end

ask.OnClientInvoke = function(question: string, value: any): any
	local character = player.Character
	if question == "where" then
		local root = character and character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "press" then
		pressing = value
	elseif question == "fire" then
		fire(value)
	elseif question == "state" then
		return {
			vision = player:GetAttribute("VisionState"),
			chasing = character and character:GetAttribute("SpottedChase"),
			gain = character and character:GetAttribute("SprintGain"),
		}
	elseif question == "cheat" and character then
		character:SetAttribute("SpottedChase", value)
		player:SetAttribute("VisionState", if value then "Full" else "Tunnel")
	elseif question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "force" then
		-- Only one window can be in front, and the others count as blocked.
		InputController.setForced(value)
		task.wait(0.4)
	end
	return true
end

RunService:BindToRenderStep("ChaseTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("ChaseTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
