-- Proximity voice. Roblox's default voice setup is off, so this builds the audio objects:
--   AudioDeviceInput   under each Player, their microphone, with a list of who may hear it
--   VoiceEmitter       in the root part of everyone who isn't Spectating, wired from their microphone
--   VoiceOutput        under each Spectating player, wired from every other spectator's microphone
-- VoiceRules says who hears whom. Each step what should be there is compared with what is, and only a
-- difference is written. A voice is not noise, and nothing else in the game reads any of this.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerState = require(script.Parent.PlayerState)
local VoiceRules = require(script.Parent.Parent.VoiceRules)

local VoiceService = {}

local BOUNDS = NumberRange.new(GameConfig.Sound.VoiceFullRadius, GameConfig.Sound.VoiceRadius)

type Record = {
	device: AudioDeviceInput?,
	emitter: AudioEmitter?,
	emitterWire: Wire?,
	output: AudioDeviceOutput?,
	-- The wires into their output, by speaker.
	inputs: { [Player]: Wire },
}

local records: { [Player]: Record } = {}

local function rootOf(player: Player): BasePart?
	local character = player.Character
	if not character or not character:IsDescendantOf(Workspace) then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function newWire(source: Instance, target: Instance): Wire
	local wire = Instance.new("Wire")
	wire.SourceInstance = source
	wire.TargetInstance = target
	wire.Parent = target
	return wire
end

local function wireIsRight(wire: Wire, source: Instance?, target: Instance): boolean
	return source ~= nil and wire.Parent == target and wire.SourceInstance == source and wire.TargetInstance == target
end

local function removeEmitter(record: Record)
	if record.emitter then
		record.emitter:Destroy()
		record.emitter, record.emitterWire = nil, nil
	end
end

local function removeOutput(record: Record)
	if record.output then
		record.output:Destroy()
		record.output = nil
		table.clear(record.inputs)
	end
end

local function forget(player: Player)
	local record = records[player]
	if not record then
		return
	end
	records[player] = nil
	removeEmitter(record)
	removeOutput(record)
	if record.device then
		record.device:Destroy()
	end
	for _, other in records do
		local wire = other.inputs[player]
		if wire then
			wire:Destroy()
			other.inputs[player] = nil
		end
	end
end

-- First for everyone, so that no old path is left when a list is opened or a new path is made.
local function removeUnwanted(plan: VoiceRules.Plan)
	for player in records do
		if player.Parent ~= Players then
			forget(player)
		end
	end
	for player, record in records do
		if record.device and record.device.Parent ~= player then
			record.device:Destroy()
			record.device = nil
		end
	end
	for player, record in records do
		local emitter = record.emitter
		if emitter then
			local wire = record.emitterWire
			local keep = plan.emitter[player.UserId]
				and emitter.Parent ~= nil
				and emitter.Parent == rootOf(player)
				and wire ~= nil
				and wireIsRight(wire, record.device, emitter)
			if not keep then
				removeEmitter(record)
			end
		end

		local output = record.output
		if not output then
			continue
		end
		local wired = plan.wired[player.UserId]
		if not wired or output.Parent ~= player or output.Player ~= player then
			removeOutput(record)
			continue
		end
		for speaker, wire in record.inputs do
			local from = records[speaker]
			local source = from and from.device
			if not table.find(wired, speaker.UserId) or not wireIsRight(wire, source, output) then
				wire:Destroy()
				record.inputs[speaker] = nil
			end
		end
	end
end

local function sameList(device: AudioDeviceInput, wanted: { number }): boolean
	local current = table.clone(device:GetUserIdAccessList())
	table.sort(current)
	if #current ~= #wanted then
		return false
	end
	for index, id in wanted do
		if current[index] ~= id then
			return false
		end
	end
	return true
end

local function setDevice(player: Player, record: Record, access: { number })
	local device = record.device
	if not device then
		local new = Instance.new("AudioDeviceInput")
		new.Player = player
		new.AccessType = Enum.AccessModifierType.Allow
		new:SetUserIdAccessList(access)
		new.Parent = player
		record.device = new
		return
	end
	if device.Player ~= player then
		device.Player = player
	end
	if device.AccessType ~= Enum.AccessModifierType.Allow then
		device.AccessType = Enum.AccessModifierType.Allow
	end
	if not sameList(device, access) then
		device:SetUserIdAccessList(access)
	end
end

local function addEmitter(player: Player, record: Record)
	local root = rootOf(player)
	local device = record.device
	if record.emitter or not root or not device then
		return
	end
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = "VoiceEmitter"
	emitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.LinearSquared
	emitter.DistanceAttenuationBounds = BOUNDS
	record.emitterWire = newWire(device, emitter)
	emitter.Parent = root
	record.emitter = emitter
end

local function addOutput(player: Player, record: Record, wired: { number }, byId: { [number]: Player })
	local output = record.output
	local new = output == nil
	if not output then
		output = Instance.new("AudioDeviceOutput")
		output.Name = "VoiceOutput"
		output.Player = player
		record.output = output
	end
	local target = output :: AudioDeviceOutput
	for _, id in wired do
		local speaker = byId[id]
		local from = records[speaker]
		local source = from and from.device
		if source and not record.inputs[speaker] then
			record.inputs[speaker] = newWire(source, target)
		end
	end
	if new then
		target.Parent = player
	end
end

local function step()
	local players = Players:GetPlayers()
	local people: { VoiceRules.Person } = {}
	local byId: { [number]: Player } = {}
	for _, player in players do
		byId[player.UserId] = player
		table.insert(people, { userId = player.UserId, status = PlayerState.getStatus(player) })
	end
	local plan = VoiceRules.plan(people)

	removeUnwanted(plan)
	for _, player in players do
		local record: Record = records[player] or { inputs = {} }
		records[player] = record
		setDevice(player, record, plan.access[player.UserId])
	end
	for _, player in players do
		local record = records[player]
		if plan.emitter[player.UserId] then
			addEmitter(player, record)
		end
		local wired = plan.wired[player.UserId]
		if wired then
			addOutput(player, record, wired, byId)
		end
	end
end

function VoiceService.start()
	RunService.PostSimulation:Connect(step)
	Players.PlayerRemoving:Connect(forget)
end

return VoiceService
