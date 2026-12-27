-- How long a character can sprint. next and spend are pure. prepare, isTired, step and trySpend keep
-- the state in attributes on the character, so that prediction can roll it back. Both sides call them
-- from inside the simulation only.
--
-- Stamina is the value, from 0 to Max. StaminaTired is set at 0 and lasts until RestartMinimum.
-- StaminaRecoverTime, when recovery may start, and StaminaRefusedAt, the last refused move, are on
-- the clock of time(), 0 and -1 before there is one. StaminaRole is the role the value belongs to.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Stamina = {}

local SNAP = 1e-6

export type State = { value: number, tired: boolean, recoverTime: number }

-- Within the limits, and exactly on a mark that rounding missed by a hair.
local function settle(value: number): number
	local settings = GameConfig.Stamina
	for _, mark in { 0, settings.RestartMinimum, settings.Max } do
		if math.abs(value - mark) <= SNAP then
			return mark
		end
	end
	return math.clamp(value, 0, settings.Max)
end

-- The state after one step of dt seconds.
function Stamina.next(state: State, role: PlayerTypes.Role, spending: boolean, now: number, dt: number): State
	local settings = GameConfig.Stamina
	local value, tired, recoverTime = state.value, state.tired, state.recoverTime
	if spending then
		local drain = if role == "Chaser" then settings.ChaserDrain else settings.StudentDrain
		value = settle(value - drain * dt)
		recoverTime = now + settings.RecoverDelay
		tired = tired or value == 0
	elseif now >= recoverTime - SNAP then
		value = settle(value + settings.RecoverRate * dt)
	end
	if value >= settings.RestartMinimum then
		tired = false
	end
	return { value = value, tired = tired, recoverTime = recoverTime }
end

-- Takes a move's cost, or returns false and the state as it was if there isn't enough.
function Stamina.spend(state: State, cost: number, now: number): (State, boolean)
	if cost > state.value + SNAP then
		return state, false
	end
	local value = settle(state.value - cost)
	local recoverTime = now + GameConfig.Stamina.RecoverDelay
	return { value = value, tired = state.tired or value == 0, recoverTime = recoverTime }, true
end

local function set(character: Model, name: string, value: number | boolean | string)
	if character:GetAttribute(name) ~= value then
		character:SetAttribute(name, value)
	end
end

local function read(character: Model): State
	return {
		value = (character:GetAttribute("Stamina") or GameConfig.Stamina.Max) :: any,
		tired = character:GetAttribute("StaminaTired") == true,
		recoverTime = (character:GetAttribute("StaminaRecoverTime") or 0) :: any,
	}
end

local function write(character: Model, state: State)
	set(character, "Stamina", state.value)
	set(character, "StaminaTired", state.tired)
	set(character, "StaminaRecoverTime", state.recoverTime)
end

-- Fills the bar for a new character, and again when its player's role changes.
function Stamina.prepare(character: Model, role: PlayerTypes.Role)
	if character:GetAttribute("StaminaRole") == role then
		return
	end
	write(character, { value = GameConfig.Stamina.Max, tired = false, recoverTime = 0 })
	if character:GetAttribute("StaminaRefusedAt") == nil then
		character:SetAttribute("StaminaRefusedAt", -1)
	end
	set(character, "StaminaRole", role)
end

function Stamina.isTired(character: Model): boolean
	return character:GetAttribute("StaminaTired") == true
end

function Stamina.step(character: Model, role: PlayerTypes.Role, spending: boolean, now: number, dt: number)
	write(character, Stamina.next(read(character), role, spending, now, dt))
end

-- For a move with a cost: call it from the simulation, on both sides, and only make the move if it
-- returns true. A refusal flashes the bar.
function Stamina.trySpend(character: Model, cost: number): boolean
	local now = time()
	local state, spent = Stamina.spend(read(character), cost, now)
	if spent then
		write(character, state)
	else
		set(character, "StaminaRefusedAt", now)
	end
	return spent
end

return Stamina
