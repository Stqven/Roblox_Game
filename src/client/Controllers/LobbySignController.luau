-- Writes the round's state on the lobby sign: the HUD's status line, with its timer and the players
-- still needed. It has no rules of its own, and each screen draws its own copy.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HudController = require(script.Parent.HudController)
local HudText = require(script.Parent.Parent.HudText)

local LobbySignController = {}

local function run()
	local round = ReplicatedStorage:WaitForChild("RoundState")
	RunService.PreRender:Connect(function()
		-- Looked up each frame, as streaming takes the sign away and brings it back as a new part.
		local signs = CollectionService:GetTagged("LobbySign")
		if #signs == 0 then
			return
		end
		local state = (round:GetAttribute("State") or "") :: string
		local text = HudController.statusText(round, state, HudText.SignPlaying)
		for _, sign in signs do
			local label = sign:FindFirstChildWhichIsA("TextLabel", true)
			if label and label.Text ~= text then
				label.Text = text
			end
		end
	end)
end

function LobbySignController.start()
	task.spawn(run)
end

return LobbySignController
