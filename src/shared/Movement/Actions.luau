-- The names and keys of the game's actions, and the pure rules that turn what is down into what a
-- player is doing. Nothing here reads an instance.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local PlayerTypes = require(ReplicatedStorage.Shared.PlayerTypes)

local Actions = {}

-- The input contexts, the actions in each and their keys. InputService creates them.
Actions.contexts = table.freeze({
	StudentContext = {
		Sprint = { Enum.KeyCode.LeftControl, Enum.KeyCode.C },
		Slide = { Enum.KeyCode.LeftShift },
		Interact = { Enum.KeyCode.E },
	},
	ChaserContext = {
		Sprint = { Enum.KeyCode.LeftControl, Enum.KeyCode.C },
		Slide = { Enum.KeyCode.LeftShift },
		Grab = { Enum.KeyCode.MouseLeftButton },
	},
	HoldContext = {
		Throw = { Enum.KeyCode.MouseLeftButton },
		LetGo = { Enum.KeyCode.G },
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
}

export type State = {
	down: number, -- the keys that were down, whether or not they did anything
	held: number,
	pressed: number, -- what began this step
	clickOwner: string, -- what the held mouse button belongs to: "None", "Grab", "Throw" or "Ignored"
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

function Actions.initial(): State
	return { down = 0, held = 0, pressed = 0, clickOwner = "None", shiftOwner = "None", holdingSince = -1 }
end

-- Actions work only for a player who is Alive in a round, with a role.
function Actions.allowed(role: PlayerTypes.Role, status: PlayerTypes.Status): boolean
	return status == "Alive" and role ~= "None"
end

local function with(set: number, name: string, on: boolean): number
	return if on then bit32.bor(set, BITS[name]) else set
end

-- inputs says which actions' keys are down, by action name.
function Actions.decode(old: State, inputs: { [string]: boolean }, situation: Situation): State
	local allowed = Actions.allowed(situation.role, situation.status)
	local chaser = situation.role == "Chaser"
	local holdingSince = if not situation.holding
		then -1
		elseif old.holdingSince >= 0 then old.holdingSince
		else situation.now

	-- Grab and Throw are the same physical button.
	local click = inputs.Grab == true or inputs.Throw == true

	-- A press belongs to one action by how things stood when it began, until it is let go.
	local clickOwner = old.clickOwner
	if not click then
		clickOwner = "None"
	elseif not allowed or not chaser then
		clickOwner = "Ignored"
	elseif not Actions.has(old.down, "Grab") then
		if not situation.holding then
			clickOwner = "Grab"
		elseif situation.now - holdingSince >= GameConfig.Finisher.PressDelay then
			clickOwner = "Throw"
		else
			clickOwner = "Ignored"
		end
	end

	local shiftOwner = old.shiftOwner
	if not inputs.Slide then
		shiftOwner = "None"
	elseif not allowed then
		shiftOwner = "Ignored"
	elseif not Actions.has(old.down, "Slide") then
		shiftOwner = if chaser and not situation.running then "Quiet" else "Slide"
	end
	-- Starting to run ends the quiet walk, for as long as this press lasts.
	if shiftOwner == "Quiet" and situation.running then
		shiftOwner = "Ignored"
	end

	local down = 0
	down = with(down, "Sprint", inputs.Sprint == true)
	down = with(down, "Slide", inputs.Slide == true)
	down = with(down, "Interact", inputs.Interact == true)
	down = with(down, "Grab", click)
	down = with(down, "LetGo", inputs.LetGo == true)

	local held = 0
	held = with(held, "Sprint", allowed and inputs.Sprint == true)
	held = with(held, "Slide", shiftOwner == "Slide")
	held = with(held, "Quiet", shiftOwner == "Quiet")
	held = with(held, "Interact", allowed and not chaser and inputs.Interact == true)
	held = with(held, "Grab", clickOwner == "Grab" and inputs.Grab == true)
	held = with(held, "Throw", clickOwner == "Throw" and inputs.Throw == true)
	held = with(held, "LetGo", allowed and chaser and situation.holding and inputs.LetGo == true)

	-- A key that was already down, in the lobby for example, is not a new press.
	local pressed = bit32.band(held, bit32.bnot(old.held))
	for _, name in { "Sprint", "Slide", "Interact", "LetGo" } do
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

-- Which contexts a client should have on. blocked is true while typing, in the Roblox menu or away
-- from the window. The holding context waits for the mouse button to be up before it comes on.
function Actions.openContexts(
	role: PlayerTypes.Role,
	status: PlayerTypes.Status,
	holding: boolean,
	blocked: boolean,
	mouseDown: boolean,
	holdOpen: boolean
): { [string]: boolean }
	local open = not blocked and Actions.allowed(role, status)
	return {
		StudentContext = open and role == "Student",
		ChaserContext = open and role == "Chaser",
		HoldContext = open and role == "Chaser" and holding and (holdOpen or not mouseDown),
	}
end

return Actions
