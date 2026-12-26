-- Test only, built by roles.project.json and never published. Reports what this client has on when
-- its character is unlocked and what the role card shows, and tries to change its own role when the
-- server asks.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local controllers = script.Parent.Parent:WaitForChild("Client"):WaitForChild("Controllers")
local InputController = require(controllers:WaitForChild("InputController") :: ModuleScript) :: any

local player = Players.LocalPlayer
local report = ReplicatedStorage:WaitForChild("RolesTestReport") :: RemoteEvent
local ask = ReplicatedStorage:WaitForChild("RolesTestAsk") :: RemoteFunction

-- This window may not be the one in front, which would block every action.
InputController.setForced(true)

-- Role and controls at this moment, and the Chaser bodies in the next frame this screen draws: they
-- are built as a frame is drawn, and an unlock can arrive between two.
local function unlocked()
	local role, canAct = player:GetAttribute("Role"), InputController.canAct()
	RunService.PreRender:Wait()
	RunService.Heartbeat:Wait()
	local looks = 0
	for _, child in Workspace:GetChildren() do
		if string.find(child.Name, "^ChaserLook_") then
			looks += 1
		end
	end
	return { role = role, canAct = canAct, looks = looks }
end

local function onCharacterAdded(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 20) :: BasePart?
	if not root then
		return
	end
	local wasAnchored = root.Anchored
	local reported = false
	local function send()
		reported = true
		report:FireServer("unlock", character, unlocked())
	end
	root:GetPropertyChangedSignal("Anchored"):Connect(function()
		if root.Anchored then
			wasAnchored = true
		elseif wasAnchored then
			wasAnchored = false
			send()
		end
	end)
	-- A character placed just before Playing can arrive here already unlocked, so no change is seen.
	local round = ReplicatedStorage:WaitForChild("RoundState")
	while character.Parent and not reported do
		if round:GetAttribute("State") == "Playing" and not root.Anchored then
			task.wait(0.5)
			if not reported then
				send()
			end
			return
		end
		RunService.Heartbeat:Wait()
	end
end

local function watchCard()
	local card = player:WaitForChild("PlayerGui"):WaitForChild("RoleCard"):WaitForChild("Card") :: Frame
	local title = card:WaitForChild("Title") :: TextLabel
	local goal = card:WaitForChild("Goal") :: TextLabel
	local shownAt, shownTitle = 0, nil :: string?
	-- A card can also change its words while it is showing, when the Chaser is replaced.
	local function update()
		local now = if card.Visible then title.Text else nil
		if now == shownTitle then
			return
		end
		if now then
			shownAt = os.clock()
			report:FireServer("card", nil, { title = now, goal = goal.Text })
		else
			report:FireServer("cardGone", nil, { lasted = os.clock() - shownAt })
		end
		shownTitle = now
	end
	card:GetPropertyChangedSignal("Visible"):Connect(update)
	title:GetPropertyChangedSignal("Text"):Connect(update)
	update()
end

-- Calls every remote with role words and junk, and sets the attributes here.
local function attack()
	local roundId = ReplicatedStorage:WaitForChild("RoundState"):GetAttribute("RoundId")
	local variants: { { any } } = {
		{ "Chaser" },
		{ "Student" },
		{ roundId, "Chaser" },
		{ roundId, "Student" },
		{ "Role", "Chaser" },
		{ roundId, { Role = "Chaser" } },
		{ roundId, player, "Chaser" },
		{ 0 / 0 },
		{ math.huge },
		{ roundId },
	}
	local calls = 0
	for _, remote in ReplicatedStorage:WaitForChild("RemoteEvents"):GetChildren() do
		for _, args in variants do
			if remote:IsA("RemoteEvent") or remote:IsA("UnreliableRemoteEvent") then
				(remote :: any):FireServer(table.unpack(args))
				calls += 1
			end
		end
	end

	local old = {
		Role = player:GetAttribute("Role"),
		Status = player:GetAttribute("Status"),
		ForceRole = player:GetAttribute("ForceRole"),
	}
	local other = if old.Role == "Chaser" then "Student" else "Chaser"
	player:SetAttribute("Role", other)
	player:SetAttribute("Status", "Alive")
	player:SetAttribute("ForceRole", "Chaser")
	task.wait(1)
	player:SetAttribute("Role", old.Role)
	player:SetAttribute("Status", old.Status)
	player:SetAttribute("ForceRole", old.ForceRole)
	return calls
end

ask.OnClientInvoke = function(what: string): any
	if what == "attack" then
		return attack()
	elseif what == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	end
	return nil
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end
watchCard()
report:FireServer("ready")
