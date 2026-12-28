-- Test only, built by vision.project.json and never published. Holds the camera facing where the
-- server asks, and tells it where this client sees itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any
local SpottedView = require(controllers:WaitForChild("SpottedView") :: ModuleScript) :: any

local ask = ReplicatedStorage:WaitForChild("VisionTestAsk") :: RemoteFunction

-- The camera is held at this yaw while set.
local held: number? = nil

-- When the red edge first showed since it was last asked to watch.
local redSince: number? = nil

-- The box around everything this client shows of the cone.
local function coneBox(): { parts: number, low: Vector3, high: Vector3, fill: number, flat: { number } }
	local fill = math.huge -- the lowest point of the see-through part
	local flat: { number } = {} -- the heights of the level parts, lowest first
	local parts, low, high = 0, Vector3.one * math.huge, Vector3.one * -math.huge
	local folder = Workspace:FindFirstChild("VisionCone")
	for _, part in if folder then folder:GetChildren() else {} do
		if part:IsA("BasePart") and part.Transparency < 1 then
			parts += 1
			local half = part.Size / 2
			-- Its thin side is up.
			if part.Name == "Fill" and math.abs(part.CFrame.RightVector.Y) > 0.999 then
				table.insert(flat, part.Position.Y)
			end
			for x = -1, 1, 2 do
				for y = -1, 1, 2 do
					for z = -1, 1, 2 do
						-- A wedge has no corner at its upper front.
						if part:IsA("WedgePart") and y == 1 and z == -1 then
							continue
						end
						local corner = part.CFrame * (half * Vector3.new(x, y, z))
						low, high = low:Min(corner), high:Max(corner)
						if part.Name == "Fill" then
							fill = math.min(fill, corner.Y)
						end
					end
				end
			end
		end
	end
	table.sort(flat)
	return { parts = parts, low = low, high = high, fill = fill, flat = flat }
end

local function answer(question: string, value: any): any
	if question == "where" then
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		return if root then (root :: BasePart).Position else nil
	elseif question == "face" then
		held = value
		task.wait(0.3)
	elseif question == "cone" then
		return coneBox()
	elseif question == "redFrom" then
		redSince = nil
	elseif question == "red" then
		return { amount = SpottedView.amount, since = redSince }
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

ask.OnClientInvoke = answer

RunService.PreRender:Connect(function()
	if SpottedView.amount > 0 and not redSince then
		redSince = Workspace:GetServerTimeNow()
	end
end)

RunService:BindToRenderStep("VisionTest", Enum.RenderPriority.Camera.Value + 3, function()
	local camera = Workspace.CurrentCamera
	if held and camera then
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.Angles(0, held, 0)
	end
end)

local ready = ReplicatedStorage:WaitForChild("VisionTestReady") :: RemoteEvent
if not player.Character then
	player.CharacterAdded:Wait()
end
ready:FireServer()
