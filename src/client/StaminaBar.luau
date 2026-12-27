-- Draws the local character's stamina from the attributes the movement step sets. Display only.
-- No wording; KAN-50 can add it if it is useful.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local StaminaBar = {}

local PULSE = 0.4 -- s, one fade of the outline after a refused move
local READY_COLOR = Color3.fromRGB(235, 235, 235)
local TIRED_COLOR = Color3.fromRGB(120, 120, 120)

local function newPart(name: string, parent: Instance, color: Color3): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Parent = parent
	return frame
end

-- Fills the slot, and returns a function to call every frame.
function StaminaBar.new(slot: Frame): (character: Model?, shown: boolean) -> ()
	local max = GameConfig.Stamina.Max

	local bar = newPart("Bar", slot, Color3.fromRGB(30, 30, 30))
	bar.Size = UDim2.fromScale(1, 1)
	bar.BackgroundTransparency = 0.3
	bar.Visible = false
	local outline = Instance.new("UIStroke")
	outline.Color = Color3.new(1, 1, 1)
	outline.Thickness = 3
	outline.Transparency = 1
	outline.Parent = bar

	local fill = newPart("Fill", bar, READY_COLOR)
	-- Where a tired character can sprint again.
	local notch = newPart("Notch", bar, Color3.new(1, 1, 1))
	notch.AnchorPoint = Vector2.new(0.5, 0)
	notch.Position = UDim2.fromScale(GameConfig.Stamina.RestartMinimum / max, 0)
	notch.Size = UDim2.new(0, 2, 1, 0)

	local refusedSeen, pulsedAt = -math.huge, -math.huge

	return function(character: Model?, shown: boolean)
		local value = character and character:GetAttribute("Stamina")
		bar.Visible = shown and type(value) == "number"
		if not character or not bar.Visible then
			return
		end
		fill.Size = UDim2.fromScale(math.clamp((value :: number) / max, 0, 1), 1)
		local tired = character:GetAttribute("StaminaTired") == true
		fill.BackgroundColor3 = if tired then TIRED_COLOR else READY_COLOR
		notch.Visible = tired

		-- A later time only, and not during a pulse, so that a server correction can't flash it twice.
		local refusedAt = character:GetAttribute("StaminaRefusedAt")
		if type(refusedAt) == "number" and refusedAt >= 0 and refusedAt > refusedSeen + PULSE then
			refusedSeen, pulsedAt = refusedAt, os.clock()
		end
		outline.Transparency = math.clamp((os.clock() - pulsedAt) / PULSE, 0, 1)
	end
end

return StaminaBar
