-- The pure rules of watching the round after being caught: who may be watched, and who is next. The
-- server decides with them, and the client uses them to offer the right players.
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local Spectating = {}

-- Whether a player may be chosen to watch. Only a Student who is still free: never the Chaser.
function Spectating.canStart(role: unknown, status: unknown): boolean
	return role == "Student" and status == "Alive"
end

-- Whether someone already being watched may go on being watched. The view stays with a grabbed Student
-- until the throw begins, so that nobody sees that from inside.
function Spectating.canKeep(role: unknown, status: unknown, thrown: unknown): boolean
	return Spectating.canStart(role, status) or (role == "Student" and status == "Grabbed" and thrown ~= true)
end

-- The user id after the current one, or before it if way is less than 0, going round at the ends. The
-- current one doesn't have to be in the list any more. nil if the list is empty.
function Spectating.pick(ids: { number }, current: number?, way: number): number?
	local sorted = table.clone(ids)
	table.sort(sorted)
	if not current then
		return sorted[1]
	end
	if way < 0 then
		for index = #sorted, 1, -1 do
			if sorted[index] < current then
				return sorted[index]
			end
		end
		return sorted[#sorted]
	end
	for _, id in sorted do
		if id > current then
			return id
		end
	end
	return sorted[1]
end

-- Where the view rests while there is nobody to watch: the first Chaser point, or nil without one.
function Spectating.restPoint(): BasePart?
	local points: { BasePart } = {}
	for _, instance in CollectionService:GetTagged("ChaserSpawn") do
		if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
			table.insert(points, instance)
		end
	end
	table.sort(points, function(a: BasePart, b: BasePart): boolean
		return a:GetFullName() < b:GetFullName()
	end)
	return points[1]
end

return Spectating
