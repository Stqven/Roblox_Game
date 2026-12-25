-- Test only. Reports what this client's camera sees from a new character, and when its character
-- can move, on the clock the server shares.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local player = Players.LocalPlayer
local report = ReplicatedStorage:WaitForChild("SpawnTestReport") :: RemoteEvent
local ask = ReplicatedStorage:WaitForChild("SpawnTestAsk") :: RemoteFunction

-- Where the camera looks, against the way the server set, and how far it is clear at eye height.
local function view(character: Model, root: BasePart)
	local camera = Workspace.CurrentCamera :: Camera
	local look = (camera.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
	local wanted = character:GetAttribute("SpawnLook")
	local angle = if typeof(wanted) == "Vector3" then math.deg(math.acos(math.clamp(look:Dot(wanted), -1, 1))) else -1
	-- The floor is y = 0.
	local eye = Vector3.new(root.Position.X, GameConfig.View.StandEyeHeight, root.Position.Z)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:WaitForChild("Map") }
	local hit = Workspace:Raycast(eye, look * 500, params)
	return {
		round = character:GetAttribute("SpawnRound") or 0,
		angle = angle,
		clear = if hit then hit.Distance else 500,
		anchored = root.Anchored,
		paused = player.GameplayPaused,
	}
end

local function onCharacterAdded(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 20) :: BasePart?
	if not root then
		return
	end
	local wasAnchored = root.Anchored
	report:FireServer("start", character, { anchored = wasAnchored, time = Workspace:GetServerTimeNow() })
	root:GetPropertyChangedSignal("Anchored"):Connect(function()
		if root.Anchored then
			wasAnchored = true
			report:FireServer("anchor", character, { time = Workspace:GetServerTimeNow() })
		elseif wasAnchored then
			wasAnchored = false
			local seen = view(character, root) :: any
			seen.time = Workspace:GetServerTimeNow()
			report:FireServer("unlock", character, seen)
		end
	end)
	while player.Character == character and character:GetAttribute("SpawnLook") == nil do
		task.wait()
	end
	task.wait(0.5)
	if player.Character == character and character:IsDescendantOf(Workspace) then
		report:FireServer("view", character, view(character, root))
	end
end

ask.OnClientInvoke = function(what: string): any
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if what == "reset" and humanoid then
		-- What the Reset button does: the client kills its own character.
		humanoid.Health = 0
		return true
	end
	return false
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end
report:FireServer("ready")
