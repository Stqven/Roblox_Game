-- Makes tagged lamps dip and recover, on this client only. A lamp is a part holding a SurfaceLight
-- and tagged SchoolKitFlicker, so any room can use it. It never goes out: the lowest point still
-- lights the floor. A dip takes about half a second and at least two seconds pass between dips, so
-- it is never a strobe.
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local TAG = "SchoolKitFlicker"
local LOWEST = 0.5 -- share of the lamp's full brightness
local FALL_SECONDS = 0.2
local RISE_SECONDS = 0.4
local WAIT_MIN, WAIT_MAX = 2, 7 -- seconds between dips

local LightFlicker = {}

local function run(lens: BasePart)
	local light = lens:FindFirstChildOfClass("SurfaceLight")
	if not light then
		return
	end
	local random = Random.new()
	local brightness = light.Brightness
	local colour = lens.Color
	local fall = TweenInfo.new(FALL_SECONDS, Enum.EasingStyle.Sine)
	local rise = TweenInfo.new(RISE_SECONDS, Enum.EasingStyle.Sine)

	while lens.Parent do
		task.wait(random:NextNumber(WAIT_MIN, WAIT_MAX))
		local share = random:NextNumber(LOWEST, 0.75)
		TweenService:Create(light, fall, { Brightness = brightness * share }):Play()
		TweenService:Create(lens, fall, { Color = Color3.new():Lerp(colour, share) }):Play()
		task.wait(FALL_SECONDS)
		TweenService:Create(light, rise, { Brightness = brightness }):Play()
		TweenService:Create(lens, rise, { Color = colour }):Play()
		task.wait(RISE_SECONDS)
	end
end

function LightFlicker.start()
	for _, lens in CollectionService:GetTagged(TAG) do
		if lens:IsA("BasePart") then
			task.spawn(run, lens)
		end
	end
end

return LightFlicker
