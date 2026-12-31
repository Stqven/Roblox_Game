-- The kinds of noise, how far each one carries, and how soon a player can make the same kind again.
local GameConfig = require(script.Parent.GameConfig)

local config = GameConfig.Noise

export type Kind = "TaskMistake" | "StudentCrash" | "StayingDown" | "HardFall"
type Rule = { radius: number, delay: number }

local Noise = {}

local rules: { [string]: Rule } = {
	TaskMistake = { radius = config.MistakeRadius, delay = config.RepeatDelay },
	StudentCrash = { radius = config.CrashRadius, delay = config.RepeatDelay },
	StayingDown = { radius = config.StayingDownRadius, delay = config.StayingDownRepeat },
	-- Nothing makes this one yet.
	HardFall = { radius = config.HardFallRadius, delay = config.RepeatDelay },
}

-- Studs.
function Noise.radius(kind: Kind): number
	return rules[kind].radius
end

-- Seconds.
function Noise.delay(kind: Kind): number
	return rules[kind].delay
end

return Noise
