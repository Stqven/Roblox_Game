-- Whether a character is down after a crash. CrashState writes this, inside the movement step.
--
-- KnockedUntil is when it may move again, on the clock of time(), and -1 while it isn't down. The
-- player's Status stays "Alive", so someone who is down can be seen and grabbed.
--
-- It is on the HumanoidRootPart, as are KnockedBy and CrashFreeSince. The root is predicted and rolled
-- back like the character, and the engine caps all the attributes of one instance at 1024 bytes, which
-- the character is close to.
local Knockdown = {}

function Knockdown.rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- -1 while it isn't down.
function Knockdown.untilTime(character: Model): number
	local root = Knockdown.rootOf(character)
	local value = root and root:GetAttribute("KnockedUntil")
	return if type(value) == "number" then value else -1
end

function Knockdown.isDown(character: Model): boolean
	return Knockdown.untilTime(character) >= 0
end

-- What knocked it down last: "Wall", "Student" or "Fall", and "" before any knockdown.
function Knockdown.cause(character: Model): string
	local root = Knockdown.rootOf(character)
	local value = root and root:GetAttribute("KnockedBy")
	return if type(value) == "string" then value else ""
end

return Knockdown
