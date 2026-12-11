--!strict
-- Pure lookup of an imported model-pack mesh by name. Works on anything with
-- Name, ClassName and GetChildren (real Instances or the fake tables used in tests).
-- Matching is recursive, case-insensitive, and ignores a trailing ".001"-style suffix
-- (Studio adds one when a name collides). An exact name beats a suffixed duplicate.
local MeshResolver = {}

local function stripSuffix(name: string): string
	return (name:gsub("%.%d+$", ""))
end

local function search(node: any, target: string, fallback: { any }): any?
	for _, child in node:GetChildren() do
		if child.ClassName == "MeshPart" then
			local lower = (child.Name :: string):lower()
			if lower == target then
				return child
			end
			if fallback[1] == nil and stripSuffix(lower) == target then
				fallback[1] = child
			end
		end
		local found = search(child, target, fallback)
		if found ~= nil then
			return found
		end
	end
	return nil
end

-- roots: containers to search, in priority order (nil entries are not allowed; pass only what exists).
function MeshResolver.find(roots: { any }, meshName: string): MeshPart?
	local target = meshName:lower()
	local fallback: { any } = {}
	for _, root in roots do
		local found = search(root, target, fallback)
		if found ~= nil then
			return found
		end
	end
	return fallback[1]
end

return MeshResolver
