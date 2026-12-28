-- Test only, built by mask.project.json and never published. Holds the camera level and facing +Z,
-- puts bright copies of the character 30 degrees to each side, and checks what the mask covers.
--
-- To check again on another screen, switch the Studio device and then, from the client, set the
-- MaskCheck attribute on Workspace to any new label.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("GameConfig") :: ModuleScript) :: any

local OFF_CENTRE = 30 -- degrees
local DISTANCES = { 20, 55 } -- studs
-- Nearer than this, a body is wide enough to cross the edge of the opening, so only its middle is
-- checked. The server also goes by the middle of the body for the angle.
local WHOLE_BODY_FROM = 30 -- studs
local FIELD_OF_VIEW = 70 -- degrees
local CHANGE_TIME = 0.25 -- s
-- What the ticket and plan call for, written out again so that the game's numbers are checked too.
local WANTED = { Tunnel = { inner = 22, outer = 25 }, Noise = { inner = 34.5, outer = 37.5 } }

local player = Players.LocalPlayer
local remote = ReplicatedStorage:WaitForChild("MaskTestAsk") :: RemoteFunction
local playerGui = player:WaitForChild("PlayerGui")

local passed, failed = 0, 0
local holding = false
local clones: { { model: Model, side: number, distance: number } } = {}

local function say(text: string)
	print(`[MaskTest] {text}`)
end

local function check(name: string, ok: boolean, detail: string)
	if ok then
		passed += 1
	else
		failed += 1
	end
	say(`{if ok then "PASS" else "FAIL"} {name}: {detail}`)
end

local function frames(count: number)
	for _ = 1, count do
		RunService.Heartbeat:Wait()
	end
end

local function ask(question: string, first: any?, second: any?)
	remote:InvokeServer(question, first, second)
end

local function mask(): ScreenGui
	return playerGui:WaitForChild("VisionMask") :: ScreenGui
end

local function isOn(): boolean
	local gui = playerGui:FindFirstChild("VisionMask") :: ScreenGui?
	return gui ~= nil and gui.Enabled
end

-- How often the mask came on, and how often it did so while the character wasn't one that
-- SpawnService had placed for this round.
local turnedOn, early = 0, 0
local function watchTurningOn()
	local round = ReplicatedStorage:WaitForChild("RoundState")
	local before = false
	RunService.Heartbeat:Connect(function()
		local now = isOn()
		if now and not before then
			turnedOn += 1
			local character = player.Character
			if not character or character:GetAttribute("SpawnRound") ~= round:GetAttribute("RoundId") then
				early += 1
			end
		end
		before = now
	end)
end

local function setState(state: string)
	ask("vision", state)
	local deadline = os.clock() + 5
	while player:GetAttribute("VisionState") ~= state and os.clock() < deadline do
		frames(1)
	end
end

-- How far out from the middle the fade starts and ends, in px, from what the gradient is set to.
local function radii(): (number, number)
	local dark = mask():FindFirstChild("Dark") :: Frame
	local opening = dark:FindFirstChildOfClass("UIGradient") :: UIGradient
	local whole = opening.Scale * (dark.AbsoluteSize.X + dark.AbsoluteSize.Y) / 4
	local points = opening.Transparency.Keypoints
	return math.round(points[2].Time * whole), math.round(points[3].Time * whole)
end

-- Where the edges are on the level line through the middle, in px from the left of the whole screen.
local function edges(): { outerLeft: number, innerLeft: number, innerRight: number, outerRight: number }
	local inner, outer = radii()
	local centre = mask().AbsoluteSize.X / 2
	return {
		outerLeft = centre - outer,
		innerLeft = centre - inner,
		innerRight = centre + inner,
		outerRight = centre + outer,
	}
end

-- The angle off centre of a place on the screen, from the engine's own ray through it.
local function angleAt(x: number, y: number?): number
	local camera = Workspace.CurrentCamera :: Camera
	local gui = mask()
	local screen = gui.AbsolutePosition + Vector2.new(x, y or gui.AbsoluteSize.Y / 2)
	local direction = camera:ScreenPointToRay(screen.X, screen.Y).Direction.Unit
	return math.deg(math.acos(math.clamp(direction:Dot(camera.CFrame.LookVector), -1, 1)))
end

local function makeClones()
	local character = player.Character :: Model
	local camera = Workspace.CurrentCamera :: Camera
	character.Archivable = true
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	local forward, right = camera.CFrame.LookVector, camera.CFrame.RightVector
	for _, distance in DISTANCES do
		for _, side in { -1, 1 } do
			local model = character:Clone()
			model.Name = `MaskClone_{distance}_{side}`
			for _, item in model:GetDescendants() do
				if
					item:IsA("LuaSourceContainer")
					or item:IsA("Decal")
					or item:IsA("Clothing")
					or item:IsA("SurfaceAppearance")
				then
					item:Destroy()
				elseif item:IsA("BasePart") then
					item.Anchored = true
					item.CanCollide = false
					item.LocalTransparencyModifier = 0
					item.Color = if side < 0 then Color3.fromRGB(0, 255, 60) else Color3.fromRGB(255, 0, 220)
					item.Material = Enum.Material.Neon
					if item:IsA("MeshPart") then
						item.TextureID = ""
					end
				end
			end
			local humanoid = model:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
			local angle = math.rad(OFF_CENTRE)
			local offset = forward * math.cos(angle) * distance + right * math.sin(angle) * distance * side
			local position = Vector3.new(camera.CFrame.Position.X, root.Position.Y, camera.CFrame.Position.Z)
				+ offset * Vector3.new(1, 0, 1)
			model:PivotTo(CFrame.lookAlong(position, -offset * Vector3.new(1, 0, 1)))
			model.Parent = Workspace
			table.insert(clones, { model = model, side = side, distance = distance })
		end
	end
end

-- The least and most px from the left of the whole screen that any corner of any visible part has.
local function span(model: Model): (number, number)
	local camera = Workspace.CurrentCamera :: Camera
	local gui = mask()
	local low, high = math.huge, -math.huge
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") or part.Transparency >= 1 then
			continue
		end
		local half = part.Size / 2
		for _, x in { -1, 1 } do
			for _, y in { -1, 1 } do
				for _, z in { -1, 1 } do
					local corner = part.CFrame:PointToWorldSpace(half * Vector3.new(x, y, z))
					-- WorldToScreenPoint counts from the safe area, so shift it to the whole screen.
					local screen = camera:WorldToScreenPoint(corner)
					local px = screen.X - gui.AbsolutePosition.X
					low, high = math.min(low, px), math.max(high, px)
				end
			end
		end
	end
	return low, high
end

-- How many px from the left of the whole screen the middle of the body is.
local function middle(model: Model): number
	local camera = Workspace.CurrentCamera :: Camera
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	return camera:WorldToScreenPoint(root.Position).X - mask().AbsolutePosition.X
end

local function geometry(label: string)
	local camera = Workspace.CurrentCamera :: Camera
	for _, state in { "Tunnel", "Noise" } do
		setState(state)
		task.wait(CHANGE_TIME + 0.3)
		local gui = mask()
		local size, at, wanted = gui.AbsoluteSize, edges(), WANTED[state]
		local name = `{label} {state} ({size.X}x{size.Y})`
		check(`{name} on`, gui.Enabled, `viewport {camera.ViewportSize.X}x{camera.ViewportSize.Y}`)
		for edge, angle in
			{
				outerLeft = wanted.outer,
				innerLeft = wanted.inner,
				innerRight = wanted.inner,
				outerRight = wanted.outer,
			}
		do
			local x = (at :: any)[edge]
			local got = angleAt(x)
			check(
				`{name} {edge}`,
				math.abs(got - angle) < 0.3,
				string.format("%.2f degrees, wanted %.1f, at %d px", got, angle, x)
			)
		end
		-- The same angle straight up and on the slant, so it is a circle.
		local _, outer = radii()
		for direction, way in { up = Vector2.new(0, -1), slant = Vector2.new(1, 1).Unit } do
			local place = size / 2 + way * outer
			local got = angleAt(place.X, place.Y)
			check(
				`{name} outer {direction}`,
				math.abs(got - wanted.outer) < 0.3,
				string.format("%.2f degrees, wanted %.1f", got, wanted.outer)
			)
		end
		local opening = at.outerRight - at.outerLeft
		say(string.format("%s opening %.1f%% of the width", name, opening / size.X * 100))
		-- How wide the angle is on a 16:9 screen this high, with a pixel of rounding at each edge.
		local widest = size.Y * math.tan(math.rad(wanted.outer)) / math.tan(math.rad(FIELD_OF_VIEW / 2))
		check(
			`{name} no wider than 16:9 would be`,
			opening <= widest + 2,
			string.format("%d px of %.1f", opening, widest)
		)
		for _, clone in clones do
			local bodyLow, bodyHigh = span(clone.model)
			local whole = clone.distance >= WHOLE_BODY_FROM
			local centre = middle(clone.model)
			local low = if whole then bodyLow else centre
			local high = if whole then bodyHigh else centre
			local onScreen = low >= 0 and high <= size.X
			local ok, where
			if state == "Tunnel" then
				-- Wholly in the black.
				ok = if clone.side < 0 then high <= at.outerLeft else low >= at.outerRight
				where = "hidden"
			else
				-- Wholly in the clear.
				ok = low >= at.innerLeft and high <= at.innerRight
				where = "visible"
			end
			local side = if clone.side < 0 then "left" else "right"
			local judged = if whole then "whole body" else "middle"
			check(
				`{name} {clone.distance} studs {side}, {judged}, is {where}`,
				ok and onScreen,
				string.format(
					"middle at %.1f degrees, body %.1f to %.1f",
					angleAt(centre),
					angleAt(bodyLow),
					angleAt(bodyHigh)
				)
			)
		end
	end
end

type Sample = { at: number, edge: number, on: boolean }

-- Records the right black edge each frame while the states are set, and returns the samples.
local function record(changes: { { state: string, after: number } }, seconds: number): { Sample }
	local camera = Workspace.CurrentCamera :: Camera
	local samples: { Sample } = {}
	local fieldsOk, longest = true, 0
	local connection = RunService.Heartbeat:Connect(function(delta)
		longest = math.max(longest, delta)
		fieldsOk = fieldsOk and math.abs(camera.FieldOfView - FIELD_OF_VIEW) < 0.001
		table.insert(samples, { at = os.clock(), edge = edges().outerRight, on = isOn() })
	end)
	frames(5)
	for _, change in changes do
		task.wait(change.after)
		ask("vision", change.state)
	end
	task.wait(seconds)
	connection:Disconnect()
	check("field of view stays 70 through a change", fieldsOk, `{camera.FieldOfView}, longest frame {longest} s`)
	return samples
end

local function largestStep(samples: { Sample }): number
	local largest = 0
	for index = 2, #samples do
		if samples[index].on and samples[index - 1].on then
			largest = math.max(largest, math.abs(samples[index].edge - samples[index - 1].edge))
		end
	end
	return largest
end

-- From the last frame before anything moved to the first frame at the end.
local function changeTime(samples: { Sample }, done: (Sample) -> boolean): (number, number)
	local first = samples[1]
	local start, frame = first.at, 0
	for index = 2, #samples do
		local sample = samples[index]
		if sample.edge ~= first.edge or sample.on ~= first.on then
			start, frame = samples[index - 1].at, index
			break
		end
	end
	if frame == 0 then
		return math.huge, 0
	end
	for index = frame, #samples do
		if done(samples[index]) then
			return samples[index].at - start, index - frame + 1
		end
	end
	return math.huge, 0
end

local function timing()
	setState("Tunnel")
	task.wait(0.5)
	local tunnel = edges().outerRight
	setState("Noise")
	task.wait(0.5)
	local noise = edges().outerRight
	setState("Tunnel")
	task.wait(0.5)

	local clean = 0
	for _, change in
		{ { "Noise", noise }, { "Tunnel", tunnel }, { "Noise", noise }, { "Full", 0 }, { "Tunnel", tunnel } }
	do
		local state, goal = change[1] :: string, change[2] :: number
		local samples = record({ { state = state, after = 0 } }, 0.6)
		local took, count = changeTime(samples, function(sample)
			if state == "Full" then
				return not sample.on
			end
			return sample.on and sample.edge == goal
		end)
		clean = math.max(clean, largestStep(samples))
		-- Going to and from Full, the edges pass off the screen's side, so only the whole time counts.
		check(
			`change to {state} takes {CHANGE_TIME} s`,
			math.abs(took - CHANGE_TIME) <= 0.04,
			string.format("%.3f s over %d frames", took, count)
		)
	end

	setState("Tunnel")
	task.wait(0.5)
	local samples = record({ { state = "Noise", after = 0 }, { state = "Tunnel", after = 0.12 } }, 0.6)
	local furthest = 0
	for _, sample in samples do
		furthest = math.max(furthest, sample.edge)
	end
	check(
		"a change midway carries on from where the edges are",
		furthest > tunnel and furthest < noise and largestStep(samples) <= clean and edges().outerRight == tunnel,
		`went to {furthest} of {tunnel} to {noise} px, largest step {largestStep(samples)} against {clean}`
	)
end

local function pairsOfRoleAndStatus()
	setState("Tunnel")
	for _, role in { "None", "Student", "Chaser" } do
		for _, status in { "Lobby", "Alive", "Grabbed", "Spectating" } do
			ask("pair", role, status)
			while player:GetAttribute("Role") ~= role or player:GetAttribute("Status") ~= status do
				frames(1)
			end
			frames(2)
			local wanted = role == "Chaser" and status == "Alive"
			check(`{role} and {status}`, isOn() == wanted, `mask {if isOn() then "on" else "off"}`)
		end
	end
	ask("pair", "Chaser", "Alive")
	setState("Full")
	task.wait(0.5)
	check("Chaser and Alive in Full", not isOn(), `mask {if isOn() then "on" else "off"}`)

	-- Set here only, as the server never sends these.
	setState("Noise")
	task.wait(0.5)
	for _, value in { "Sideways", false } do
		player:SetAttribute("VisionState", value or nil)
		task.wait(0.5)
		local got = angleAt(edges().outerRight)
		check(
			`VisionState {if value then value else "missing"} is Tunnel`,
			math.abs(got - WANTED.Tunnel.outer) < 0.3,
			string.format("%.2f degrees", got)
		)
	end
	setState("Tunnel")
end

local function setUp()
	ask("stand")
	RunService:BindToRenderStep("MaskTest", Enum.RenderPriority.Camera.Value + 3, function()
		local camera = Workspace.CurrentCamera
		if camera then
			camera.CFrame = CFrame.lookAlong(camera.CFrame.Position, Vector3.zAxis)
		end
	end)
	task.wait(2)
	makeClones()
	task.wait(0.5)
end

local function solo()
	setUp()
	check(
		"EdgeFade and ChangeTime",
		GameConfig.Vision.EdgeFade == 3 and GameConfig.Vision.ChangeTime == 0.25,
		"3, 0.25"
	)
	geometry("first screen")
	timing()
	pairsOfRoleAndStatus()
	say(`DONE solo: {passed} passed, {failed} failed`)
	ask("done")
end

Workspace:GetAttributeChangedSignal("MaskCheck"):Connect(function()
	local label = tostring(Workspace:GetAttribute("MaskCheck"))
	passed, failed = 0, 0
	geometry(label)
	if holding then
		setState(tostring(Workspace:GetAttribute("MaskHold") or "Tunnel"))
	end
	say(`DONE {label}: {passed} passed, {failed} failed`)
end)

remote.OnClientInvoke = function(question: string): any
	if question == "solo" then
		task.spawn(solo)
	elseif question == "hold" then
		holding = true
		setUp()
	elseif question == "mask" then
		frames(5)
		return {
			enabled = isOn(),
			role = player:GetAttribute("Role") or "None",
			status = player:GetAttribute("Status") or "Lobby",
			turnedOn = turnedOn,
			early = early,
		}
	end
	return true
end

if not player.Character then
	player.CharacterAdded:Wait()
end
playerGui:WaitForChild("VisionMask")
watchTurningOn()
ask("ready")
