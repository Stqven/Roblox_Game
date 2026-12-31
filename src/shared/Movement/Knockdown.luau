-- Whether a character is down after a crash. CrashState writes this, inside the movement step.
--
-- KnockedUntil, on the character, is when it may move again, on the clock of time(), and -1 while it
-- isn't down. The player's Status stays "Alive", so someone who is down can be seen and grabbed.
local Knockdown = {}

-- -1 while it isn't down.
function Knockdown.untilTime(character: Model): number
	local value = character:GetAttribute("KnockedUntil")
	return if type(value) == "number" then value else -1
end

function Knockdown.isDown(character: Model): boolean
	return Knockdown.untilTime(character) >= 0
end

return Knockdown
