-- Test only, built by winner.project.json and never published. Reports every result this client's
-- HUD shows, and says what it shows when the server asks.
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local ask = ReplicatedStorage:WaitForChild("WinnerTestAsk") :: RemoteFunction
local report = ReplicatedStorage:WaitForChild("WinnerTestReport") :: RemoteEvent
local round = ReplicatedStorage:WaitForChild("RoundState")
local top = player:WaitForChild("PlayerGui"):WaitForChild("HUD"):WaitForChild("Top")
local result = top:WaitForChild("Result") :: TextLabel
local counts = top:WaitForChild("Counts") :: TextLabel

local function shown(label: TextLabel): string
	return if label.Visible then label.Text else ""
end

local last = ""
RunService.Heartbeat:Connect(function()
	local raw = round:GetAttribute("Result")
	local text = `{shown(result)} | {shown(counts)}`
	if text == last then
		return
	end
	last = text
	if shown(result) ~= "" and type(raw) == "string" and raw ~= "" then
		report:FireServer("shown", (HttpService:JSONDecode(raw) :: any).roundId, text)
	end
end)

ask.OnClientInvoke = function(what: string): any
	if what == "screen" then
		return {
			result = shown(result),
			counts = shown(counts),
			fits = result.TextFits and counts.TextFits,
		}
	end
	for _ = 1, 5 do
		RunService.PreRender:Wait()
	end
	return true
end

report:FireServer("ready")
