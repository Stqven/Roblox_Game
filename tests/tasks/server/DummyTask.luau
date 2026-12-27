-- Test only. A task type that does nothing but what the test tells it to.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local DummyTask = {}

DummyTask.hold = GameConfig.Tasks.PickupHold -- s, 0 triggers at once
DummyTask.result = "Complete" -- what interact returns, or "Error" to raise
DummyTask.cleanupWay = "fine" -- or "error" or "yield"
DummyTask.secondPrompt = false -- adds another prompt 2 studs from the first

export type Made = { task: any, part: BasePart }

DummyTask.made = {} :: { Made }
DummyTask.instances = {} :: { Instance } -- every part and prompt, to see that none is left
DummyTask.calls = { setup = 0, interact = 0, mistake = 0, complete = 0, cleanup = 0 }

local function newPart(parent: Instance, position: Vector3): Part
	local part = Instance.new("Part")
	part.Name = "DummyObject"
	part.Size = Vector3.one
	part.Anchored = true
	part.CanCollide = false
	part.CFrame = CFrame.new(position)
	part.Parent = parent
	table.insert(DummyTask.instances, part)
	return part
end

function DummyTask.new(name: string, spotTag: string)
	return {
		name = name,
		spotTag = spotTag,
		carried = false,
		setup = function(this: any)
			DummyTask.calls.setup += 1
			-- Below the prompt, which a part around it would hide.
			newPart(this.folder, this.spot.Position - Vector3.new(0, 1.2, 0))
			local prompt: Instance = this.addPrompt(this.spot, "Dummy", DummyTask.hold)
			table.insert(DummyTask.instances, prompt)
			table.insert(DummyTask.made, { task = this, part = this.spot })
			if DummyTask.secondPrompt then
				local other = newPart(this.folder, this.spot.Position + Vector3.new(0, 0, 2))
				local second: Instance = this.addPrompt(other, "Other", DummyTask.hold)
				table.insert(DummyTask.instances, second)
			end
		end,
		interact = function(this: any, _player: Player, _part: BasePart): any
			DummyTask.calls.interact += 1
			if DummyTask.result == "Progress" then
				this.data.steps = (this.data.steps or 0) + 1
			end
			if DummyTask.result == "Error" then
				error("expected test error")
			end
			return DummyTask.result
		end,
		mistake = function()
			DummyTask.calls.mistake += 1
		end,
		complete = function()
			DummyTask.calls.complete += 1
		end,
		cleanup = function()
			DummyTask.calls.cleanup += 1
			if DummyTask.cleanupWay == "error" then
				error("expected test error")
			elseif DummyTask.cleanupWay == "yield" then
				coroutine.yield()
			end
		end,
	}
end

return DummyTask
