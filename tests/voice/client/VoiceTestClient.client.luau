-- Test only, built by voice.project.json and never published. Reports what this screen has of the voice
-- setup: its wires, how loud an emitter would be from a distance, and where a microphone's wires lead.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local ask = ReplicatedStorage:WaitForChild("VoiceTestAsk") :: RemoteFunction

local function find(userId: number): Player?
	return Players:GetPlayerByUserId(userId)
end

local function rootOf(other: Player): BasePart?
	local character = other.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function emitterOf(other: Player): AudioEmitter?
	local root = rootOf(other)
	return root and root:FindFirstChild("VoiceEmitter") :: AudioEmitter?
end

-- Whether this screen has that player's emitter, and a connected wire into it from their microphone.
local function wireOf(userId: number): { emitter: boolean, wire: boolean }
	local other = find(userId)
	local emitter = other and emitterOf(other)
	local device = other and other:FindFirstChildOfClass("AudioDeviceInput")
	local wired = false
	if emitter then
		for _, child in emitter:GetChildren() do
			if child:IsA("Wire") then
				wired = device ~= nil
					and child.SourceInstance == device
					and child.TargetInstance == emitter
					and child.Connected
			end
		end
	end
	return { emitter = emitter ~= nil, wire = wired }
end

-- How loud that player's emitter is with the view at each distance from their root part, as the real
-- listener on the camera hears it.
local function loudness(userId: number, distances: { number }): any
	local other = find(userId)
	local root = other and rootOf(other)
	local emitter = other and emitterOf(other)
	local camera = Workspace.CurrentCamera :: Camera
	local listener = camera:FindFirstChildWhichIsA("AudioListener")
	if not root or not emitter or not listener then
		return { problem = `root {root ~= nil}, emitter {emitter ~= nil}, camera listener {listener ~= nil}` }
	end
	local before = camera.CameraType
	local wanted = distances[1]
	camera.CameraType = Enum.CameraType.Scriptable
	-- After every other view step, so that nothing moves the camera back.
	RunService:BindToRenderStep("VoiceTest", Enum.RenderPriority.Last.Value, function()
		camera.CFrame = CFrame.new(root.Position + Vector3.new(wanted, 0, 0))
	end)
	local out = {}
	for index, distance in distances do
		wanted = distance
		for _ = 1, 5 do
			RunService.RenderStepped:Wait()
		end
		RunService.Heartbeat:Wait()
		out[index] = {
			at = (camera.CFrame.Position - root.Position).Magnitude,
			heard = emitter:GetAudibilityFor(listener),
		}
	end
	RunService:UnbindFromRenderStep("VoiceTest")
	camera.CameraType = before
	return { readings = out }
end

-- Every place the microphones of these players lead that someone still in could hear: an emitter, or an
-- output that isn't a spectator's. Wires are followed on from whatever they reach.
local function reach(userIds: { number }): { devices: number, bad: { string }, listed: { string } }
	local wires: { Wire } = {}
	for _, instance in game:GetDescendants() do
		if instance:IsA("Wire") then
			table.insert(wires, instance)
		end
	end
	local devices, bad, listed = 0, {}, {}
	for _, userId in userIds do
		local other = find(userId)
		local device = other and other:FindFirstChildOfClass("AudioDeviceInput")
		if not device then
			continue
		end
		devices += 1
		for _, id in device:GetUserIdAccessList() do
			local listener = find(id)
			if listener and listener:GetAttribute("Status") ~= "Spectating" then
				table.insert(listed, `{userId} lists {id}`)
			end
		end
		local seen: { [Instance]: boolean } = { [device] = true }
		local open: { Instance } = { device }
		while #open > 0 do
			local source = table.remove(open) :: Instance
			for _, wire in wires do
				local target = wire.TargetInstance
				if wire.SourceInstance ~= source or not target or seen[target] then
					continue
				end
				seen[target] = true
				table.insert(open, target)
				if target:IsA("AudioEmitter") then
					table.insert(bad, `{userId} reaches {target:GetFullName()}`)
				elseif target:IsA("AudioDeviceOutput") then
					local owner = target.Player
					if not owner or owner:GetAttribute("Status") ~= "Spectating" then
						table.insert(bad, `{userId} reaches {target:GetFullName()}`)
					end
				end
			end
		end
	end
	return { devices = devices, bad = bad, listed = listed }
end

-- The microphones wired into this player's own output, by owner's id.
local function outputs(): { number }
	local heard = {}
	local output = player:FindFirstChild("VoiceOutput")
	if output then
		for _, child in output:GetChildren() do
			if child:IsA("Wire") and child.Connected then
				local source = child.SourceInstance
				if source and source:IsA("AudioDeviceInput") and source.Player then
					table.insert(heard, source.Player.UserId)
				end
			end
		end
	end
	table.sort(heard)
	return heard
end

ask.OnClientInvoke = function(name: string, value: any): any
	if name == "frames" then
		RunService.RenderStepped:Wait()
		return true
	elseif name == "where" then
		local root = rootOf(player)
		return root and root.Position
	elseif name == "wire" then
		return wireOf(value)
	elseif name == "loudness" then
		return loudness(value.userId, value.distances)
	elseif name == "reach" then
		return reach(value)
	elseif name == "outputs" then
		return outputs()
	end
	return nil
end

(ReplicatedStorage:WaitForChild("VoiceTestReady") :: RemoteEvent):FireServer()
