-- What a held Student sees: their view is turned to the Chaser's face and stays on it. Her face is
-- in full view for a few seconds and then goes dark. It is a picture only: the server doesn't read a
-- held Student's view. Afterwards the view is theirs again, looking the way it was left.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ChaserLook = require(script.Parent.ChaserLook)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local HoldView = {}

local FACE_HEIGHT = 4.1 -- studs from her root up to her face
local DIM = 0.92 -- how dark her face goes

type Held = { begunAt: number, from: CFrame, character: Model }
local held: Held? = nil

local function chaserCharacter(): Model?
	local userId = Players.LocalPlayer:GetAttribute("HeldBy")
	local chaser = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	return chaser and chaser.Character
end

local function update()
	local character = chaserCharacter()
	local camera = Workspace.CurrentCamera
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not camera or not root or not root:IsA("BasePart") then
		if held then
			ChaserLook.setDim(held.character, 0)
			held = nil
		end
		return
	end
	local current = held
	if not current or current.character ~= character then
		current = { begunAt = os.clock(), from = camera.CFrame.Rotation, character = character }
		held = current
	end
	local hold = current :: Held
	local elapsed = os.clock() - hold.begunAt
	local dark = (elapsed - GameConfig.Finisher.FaceFullTime) / GameConfig.Finisher.DarkTime
	ChaserLook.setDim(character, math.clamp(dark, 0, 1) * DIM)

	if camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	local position = camera.CFrame.Position
	local face = root.Position + Vector3.new(0, FACE_HEIGHT - 0.6, 0)
	local goal = CFrame.lookAt(position, face).Rotation
	local eased = TweenService:GetValue(
		math.min(elapsed / GameConfig.View.FaceTurnTime, 1),
		Enum.EasingStyle.Sine,
		Enum.EasingDirection.Out
	)
	local turned = CFrame.new(position) * hold.from:Lerp(goal, eased)
	-- Turned together, so Roblox's camera still measures first-person distance.
	camera.Focus = turned * camera.CFrame:ToObjectSpace(camera.Focus)
	camera.CFrame = turned
end

function HoldView.start()
	-- After the view has been moved to the eyes, and before the Chaser's look is drawn.
	RunService:BindToRenderStep("HoldView", Enum.RenderPriority.Camera.Value + 2, update)
end

return HoldView
