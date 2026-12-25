-- Test only, built by roles.project.json and never published. Reports what this client has on when
-- its character is unlocked and what the role card shows, and tries to change its own role when the
-- server asks.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage:WaitForChild("Shared").Movement.Actions)

local player = Players.LocalPlayer
local report = ReplicatedStorage:WaitForChild("RolesTestReport") :: RemoteEvent
local ask = ReplicatedStorage:WaitForChild("RolesTestAsk") :: RemoteFunction

-- InputController closes its contexts once the window has lost focus.
local focused = true
UserInputService.WindowFocusReleased:Connect(function()
	focused = false
end)
UserInputService.WindowFocused:Connect(function()
	focused = true
end)

local function unlocked()
	local contexts = {}
	for name in Actions.contexts do
		local context = player:FindFirstChild(name)
		contexts[name] = context ~= nil and context:IsA("InputContext") and context.Enabled
	end
	local looks = 0
	for _, child in Workspace:GetChildren() do
		if child.Name == "ChaserLook" then
			looks += 1
		end
	end
	return { role = player:GetAttribute("Role"), contexts = contexts, looks = looks, focused = focused }
end

local function onCharacterAdded(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 20) :: BasePart?
	if not root then
		return
	end
	local wasAnchored = root.Anchored
	root:GetPropertyChangedSignal("Anchored"):Connect(function()
		if root.Anchored then
			wasAnchored = true
		elseif wasAnchored then
			wasAnchored = false
			report:FireServer("unlock", character, unlocked())
		end
	end)
end

local function watchCard()
	local card = player:WaitForChild("PlayerGui"):WaitForChild("RoleCard"):WaitForChild("Card") :: Frame
	local shownAt: number? = nil
	card:GetPropertyChangedSignal("Visible"):Connect(function()
		if card.Visible then
			shownAt = os.clock()
			local title = card:FindFirstChild("Title") :: TextLabel
			local goal = card:FindFirstChild("Goal") :: TextLabel
			report:FireServer("card", nil, { title = title.Text, goal = goal.Text })
		elseif shownAt then
			report:FireServer("cardGone", nil, { lasted = os.clock() - shownAt })
			shownAt = nil
		end
	end)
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
	return if what == "attack" then attack() else nil
end

player.CharacterAdded:Connect(onCharacterAdded)
if player.Character then
	task.spawn(onCharacterAdded, player.Character)
end
watchCard()
report:FireServer("ready")
