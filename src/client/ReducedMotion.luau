-- Whether the player wants less motion: the system's setting, unless something here has set its own.
local GuiService = game:GetService("GuiService")

local ReducedMotion = {}

local override: boolean? = nil

function ReducedMotion.isOn(): boolean
	if override ~= nil then
		return override
	end
	return GuiService.ReducedMotionEnabled
end

-- For an in-game setting and for tests. nil goes back to the system's.
function ReducedMotion.setOverride(on: boolean?)
	override = on
end

return ReducedMotion
