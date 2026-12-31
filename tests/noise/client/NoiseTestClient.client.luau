-- Test only, built by noise.project.json and never published. Reports which noises reached this screen
-- and what became of their sounds, and tries to make noise through every remote.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared").Remotes)
local player = Players.LocalPlayer
local client = script.Parent.Parent:WaitForChild("Client")
local NoiseEffects = require(client:WaitForChild("Controllers"):WaitForChild("NoiseEffects") :: ModuleScript) :: any

type Heard = {
	kind: string,
	position: Vector3,
	audio: AudioPlayer?,
	source: BasePart?,
	far: number,
	wired: boolean,
	from: number,
	length: number, -- s, 0 until it has loaded
	lasted: number?, -- s until it was removed
}
local heard: { Heard } = {}

-- How far the sound carries, by its own curve, and whether it is wired up.
local function reach(record: Heard): (number, boolean)
	local source, audio = record.source, record.audio
	local emitter = source and source:FindFirstChildOfClass("AudioEmitter")
	local wire = source and source:FindFirstChildOfClass("Wire")
	if not emitter or not wire then
		return -1, false
	end
	local last, volume = 0, 1
	for distance, share in emitter:GetDistanceAttenuation() do
		if distance > last then
			last, volume = distance, share
		end
	end
	return if volume == 0 then last else math.huge, wire.SourceInstance == audio and wire.TargetInstance == emitter
end

NoiseEffects.observer = function(kind: string, position: Vector3, audio: AudioPlayer?)
	local source = audio and audio.Parent
	local record: Heard = {
		kind = kind,
		position = position,
		audio = audio,
		source = if source and source:IsA("BasePart") then source else nil,
		far = 0,
		wired = false,
		from = os.clock(),
		length = 0,
		lasted = nil,
	}
	-- Now, as a short sound is soon gone.
	record.far, record.wired = reach(record)
	table.insert(heard, record)
end

RunService.Heartbeat:Connect(function()
	for _, record in heard do
		local audio, source = record.audio, record.source
		if audio and audio.IsReady then
			record.length = audio.TimeLength
		end
		if source and not source.Parent and not record.lasted then
			record.lasted = os.clock() - record.from
		end
	end
end)

local function report(): { any }
	local list = {}
	for _, record in heard do
		table.insert(list, {
			kind = record.kind,
			position = record.position,
			at = if record.source then record.source.Position else nil,
			sound = record.audio ~= nil,
			here = record.source ~= nil and record.source.Parent ~= nil,
			length = record.length,
			lasted = record.lasted,
			reach = record.far,
			wired = record.wired,
		})
	end
	return list
end

-- Calls everything a client could call, as a changed client might.
local function attack(roundId: number): number
	local root = (player.Character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart
	local tries: { { any } } = {
		{ "TaskMistake", root.Position, player },
		{ roundId, "TaskMistake", root.Position, player },
		{ "TaskMistake", root.Position },
		{ "Emit", "StudentCrash", root.Position, player },
		{ root.Position },
	}
	local count = 0
	for name in Remotes.list do
		local remote: any = Remotes.get(name)
		for _, try in tries do
			remote:FireServer(table.unpack(try))
			count += 1
		end
	end
	return count
end

local ask = ReplicatedStorage:WaitForChild("NoiseTestAsk") :: RemoteFunction
ask.OnClientInvoke = function(question: string, value: any): any
	if question == "frames" then
		for _ = 1, 5 do
			RunService.PreRender:Wait()
		end
	elseif question == "clear" then
		table.clear(heard)
	elseif question == "heard" then
		return report()
	elseif question == "attack" then
		return attack(value)
	end
	return true
end

-- The number on each task's item, which only this screen is told.
local numbers: { [string]: number } = {}
(Remotes.get("TaskPlaces") :: RemoteEvent).OnClientEvent:Connect(function(_roundId: number, list: { any })
	table.clear(numbers)
	for _, place in list do
		if place.clue then
			numbers[tostring(place.id)] = place.clue.number
		end
	end
end)
local clues = ReplicatedStorage:WaitForChild("NoiseTestClues") :: RemoteFunction
clues.OnClientInvoke = function()
	return numbers
end

local ready = ReplicatedStorage:WaitForChild("NoiseTestReady") :: RemoteEvent
ready:FireServer()
