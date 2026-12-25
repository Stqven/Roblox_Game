-- Makes tagged lamps dip and recover, on this client only. A lamp is a part holding a SurfaceLight
-- and tagged SchoolKitFlicker, so any room can use it. One schedule drives every lamp, so only one
-- dips at a time, and no second of play holds more than two dips: always under three flashes. A lamp
-- never goes out, and in calm mode (reduced motion) none dips.
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local TAG = "SchoolKitFlicker"
local DEPTH = NumberRange.new(0.25, 0.45) -- share of full brightness at the bottom of a dip
local FALL_SECONDS, HOLD_SECONDS, RISE_SECONDS = 0.07, 0.05, 0.13
local DOUBLE_CHANCE = 0.35 -- a dip is sometimes followed by a second one
local DOUBLE_GAP_SECONDS = 0.1
-- Seconds between one event and the next. Below 0.75 three dips could fall inside one second.
local GAP = NumberRange.new(0.8, 2.8)

type Lamp = { lens: BasePart, light: SurfaceLight, brightness: number, colour: Color3 }

local LightFlicker = {}
local calm = false

function LightFlicker.setCalm(value: boolean)
	calm = value
end

-- onDip is called with the lamp's part as each dip begins.
function LightFlicker.start(onDip: (BasePart) -> ())
	local lamps: { Lamp } = {}
	for _, lens in CollectionService:GetTagged(TAG) do
		local light = lens:FindFirstChild("Lamp")
		if lens:IsA("BasePart") and light and light:IsA("SurfaceLight") then
			local lamp: Lamp = {
				lens = lens,
				light = light,
				brightness = light.Brightness,
				colour = lens.Color,
			}
			table.insert(lamps, lamp)
		end
	end
	if #lamps == 0 then
		return
	end

	local random = Random.new()
	local fall = TweenInfo.new(FALL_SECONDS, Enum.EasingStyle.Sine)
	local rise = TweenInfo.new(RISE_SECONDS, Enum.EasingStyle.Sine)

	local function dip(lamp: Lamp)
		local share = random:NextNumber(DEPTH.Min, DEPTH.Max)
		onDip(lamp.lens)
		TweenService:Create(lamp.light, fall, { Brightness = lamp.brightness * share }):Play()
		TweenService:Create(lamp.lens, fall, { Color = Color3.new():Lerp(lamp.colour, share) }):Play()
		task.wait(FALL_SECONDS + HOLD_SECONDS)
		TweenService:Create(lamp.light, rise, { Brightness = lamp.brightness }):Play()
		TweenService:Create(lamp.lens, rise, { Color = lamp.colour }):Play()
		task.wait(RISE_SECONDS)
	end

	task.spawn(function()
		while true do
			task.wait(random:NextNumber(GAP.Min, GAP.Max))
			if calm then
				continue
			end
			local lamp = lamps[random:NextInteger(1, #lamps)]
			dip(lamp)
			if not calm and random:NextNumber() < DOUBLE_CHANCE then
				task.wait(DOUBLE_GAP_SECONDS)
				dip(lamp)
			end
		end
	end)
end

return LightFlicker
