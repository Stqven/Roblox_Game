-- The names and keys of the game's actions, and the pure rules that turn what is down into what a
-- player is doing. Nothing here reads an instance.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Actions = {}

-- The input contexts, the actions in each and their keys. InputService creates them, and they stay
-- on: turning one off while a key is held leaves that key held on the server, even after it is let
-- go. Blocked has no key. The client sends it while keys are going somewhere else, such as the chat.
Actions.contexts = table.freeze({
	StudentContext = {
		Sprint = { Enum.KeyCode.LeftControl, Enum.KeyCode.C },
		Slide = { Enum.KeyCode.LeftShift },
		Jump = { Enum.KeyCode.Space },
		Interact = { Enum.KeyCode.E },
	},
	ChaserContext = {
		Sprint = { Enum.KeyCode.LeftControl, Enum.KeyCode.C },
		Slide = { Enum.KeyCode.LeftShift },
		Jump = { Enum.KeyCode.Space },
		Grab = { Enum.KeyCode.MouseLeftButton },
	},
	HoldContext = {
		Throw = { Enum.KeyCode.MouseRightButton },
		LetGo = { Enum.KeyCode.G },
	},
	GateContext = {
		Blocked = {},
	},
}) :: { [string]: { [string]: { Enum.KeyCode } } }

-- One bit for each thing a player can be doing, so that a set of them is one number. Quiet is the
-- Chaser's quiet walk, which shares the Slide key.
local BITS: { [string]: number } = {
	Sprint = 1,
	Slide = 2,
	Quiet = 4,
	Interact = 8,
	Grab = 16,
	Throw = 32,
	LetGo = 64,
	Jump = 128,
}

export type State = {
	down: number, -- the keys that were down, whether or not they did anything
	held: number,
	pressed: number, -- what began this step
	clickOwner: string, -- what the held grab button belongs to: "None", "Grab" or "Ignored"
	shiftOwner: string, -- what the held Shift belongs to: "None", "Slide", "Quiet" or "Ignored"
	holdingSince: number, -- -1 while not holding
}

export type Situation = {
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	holding: boolean,
	running: boolean,
	now: number,
}

function Actions.has(set: number, name: string): boolean
	return bit32.band(set, BITS[name]) ~= 0
end

-- Actions work only for a player who is Alive in a round, with a role.
function Actions.allowed(role: PlayerTypes.Role, status: PlayerTypes.Status): boolean
	return status == "Alive" and role ~= "None"
end

local function with(set: number, name: string, on: boolean): number
	return if on then bit32.bor(set, BITS[name]) else set
end

-- Which keys are down, whether or not they do anything.
local function downOf(inputs: { [string]: boolean }): number
	local down = 0
	down = with(down, "Sprint", inputs.Sprint == true)
	down = with(down, "Slide", inputs.Slide == true)
	down = with(down, "Interact", inputs.Interact == true)
	down = with(down, "Grab", inputs.Grab == true)
	down = with(down, "Throw", inputs.Throw == true)
	down = with(down, "LetGo", inputs.LetGo == true)
	down = with(down, "Jump", inputs.Jump == true)
	return down
end

-- How a new character starts. inputs are the keys its player is already holding, which must be let go
-- before they count as a press.
function Actions.initial(inputs: { [string]: boolean }?): State
	return {
		down = if inputs then downOf(inputs) else 0,
		held = 0,
		pressed = 0,
		clickOwner = "None",
		shiftOwner = "None",
		holdingSince = -1,
	}
end

-- Whether the quiet walk goes on. Sprint does nothing until it ends, so the Chaser speeds up only after
-- letting go of Shift.
function Actions.staysQuiet(old: State, inputs: { [string]: boolean }): boolean
	return old.shiftOwner == "Quiet" and inputs.Slide == true
end

-- Whether Shift was let go on this step. Not while keys are going elsewhere: what comes up then was
-- not let go on purpose. By the key and not its owner, which reads "Ignored" after a block.
function Actions.released(old: State, inputs: { [string]: boolean }): boolean
	return Actions.has(old.down, "Slide") and not inputs.Slide and not inputs.Blocked
end

-- inputs says which actions' keys are down, by action name.
function Actions.decode(old: State, inputs: { [string]: boolean }, situation: Situation): State
	-- Blocked only stops actions. A key held through it is still down, so it isn't a new press after.
	local allowed = Actions.allowed(situation.role, situation.status) and not inputs.Blocked
	local chaser = situation.role == "Chaser"
	local holdingSince = if not situation.holding
		then -1
		elseif old.holdingSince >= 0 then old.holdingSince
		else situation.now

	-- The Chaser can throw or let go only a moment after a grab.
	local canFinish = allowed
		and chaser
		and situation.holding
		and situation.now - holdingSince >= GameConfig.Finisher.PressDelay

	-- A press belongs to one action by how things stood when it began, until it is let go.
	local clickOwner = old.clickOwner
	if not inputs.Grab then
		clickOwner = "None"
	elseif not allowed or not chaser then
		clickOwner = "Ignored"
	elseif not Actions.has(old.down, "Grab") then
		clickOwner = if situation.holding then "Ignored" else "Grab"
	end

	local shiftOwner = old.shiftOwner
	if not inputs.Slide then
		shiftOwner = "None"
	elseif not allowed then
		shiftOwner = "Ignored"
	elseif not Actions.has(old.down, "Slide") then
		shiftOwner = if chaser and not situation.running then "Quiet" else "Slide"
	end

	local down = downOf(inputs)

	local held = 0
	held = with(held, "Sprint", allowed and inputs.Sprint == true)
	held = with(held, "Slide", shiftOwner == "Slide")
	held = with(held, "Quiet", shiftOwner == "Quiet")
	held = with(held, "Interact", allowed and not chaser and inputs.Interact == true)
	held = with(held, "Grab", clickOwner == "Grab")
	held = with(held, "Throw", canFinish and inputs.Throw == true)
	held = with(held, "LetGo", canFinish and inputs.LetGo == true)
	held = with(held, "Jump", allowed and inputs.Jump == true)

	-- A key that was already down, in the lobby for example, is not a new press.
	local pressed = bit32.band(held, bit32.bnot(old.held))
	for _, name in { "Sprint", "Slide", "Interact", "Throw", "LetGo", "Jump" } do
		if Actions.has(old.down, name) then
			pressed = bit32.band(pressed, bit32.bnot(BITS[name]))
		end
	end

	return {
		down = down,
		held = held,
		pressed = pressed,
		clickOwner = clickOwner,
		shiftOwner = shiftOwner,
		holdingSince = holdingSince,
	}
end

return Actions
