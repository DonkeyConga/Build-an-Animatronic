--!strict
local loader = require("./loader")
local check = require("./check")

local MeshResolver = loader.load("src/server/Visuals/MeshResolver.luau")

local function node(name: string, className: string, children: { any }?): any
	local kids = children or {}
	return {
		Name = name,
		ClassName = className,
		GetChildren = function(_self: any)
			return kids
		end,
	}
end

local function pack(): any
	return node("AnimatronicParts", "Model", {
		node("Heads", "Folder", {
			node("Head_Pip", "MeshPart"),
			node("Sub", "Model", { node("Body_Pip", "MeshPart") }),
		}),
		node("head_Tinker", "MeshPart"),
		node("Head_Lulu.001", "MeshPart"),
		node("Head_Bruno", "Part"),
	})
end

return {
	["finds a mesh nested in a sub-folder"] = function()
		local root = pack()
		local found = MeshResolver.find({ root }, "Head_Pip")
		check.truthy(found ~= nil and (found :: any).Name == "Head_Pip", "Head_Pip")
		local deep = MeshResolver.find({ root }, "Body_Pip")
		check.truthy(deep ~= nil and (deep :: any).Name == "Body_Pip", "Body_Pip")
	end,
	["matches case-insensitively"] = function()
		local found = MeshResolver.find({ pack() }, "HEAD_TINKER")
		check.truthy(found ~= nil and (found :: any).Name == "head_Tinker", "head_tinker")
		check.truthy(MeshResolver.find({ pack() }, "head_pip") ~= nil, "head_pip")
	end,
	["ignores a .001 suffix"] = function()
		local found = MeshResolver.find({ pack() }, "Head_Lulu")
		check.truthy(found ~= nil and (found :: any).Name == "Head_Lulu.001", "Head_Lulu.001")
	end,
	["an exact name beats a suffixed duplicate"] = function()
		local root = node("AnimatronicParts", "Model", {
			node("Head_Pip.001", "MeshPart"),
			node("Head_Pip", "MeshPart"),
		})
		local found = MeshResolver.find({ root }, "Head_Pip")
		check.truthy(found ~= nil and (found :: any).Name == "Head_Pip", "exact first")
	end,
	["returns nil for a missing name"] = function()
		check.truthy(MeshResolver.find({ pack() }, "Head_Ollie") == nil, "missing")
	end,
	["ignores things that are not mesh parts"] = function()
		check.truthy(MeshResolver.find({ pack() }, "Head_Bruno") == nil, "plain Part")
	end,
	["returns nil when no pack exists"] = function()
		check.truthy(MeshResolver.find({}, "Head_Pip") == nil, "no roots")
	end,
	["searches roots in priority order"] = function()
		local a = node("A", "Model", { node("Head_Pip", "MeshPart") })
		local b = node("B", "Model", { node("Head_Pip", "MeshPart") })
		check.truthy(MeshResolver.find({ a, b }, "Head_Pip") == (a:GetChildren())[1], "first root wins")
	end,
}
