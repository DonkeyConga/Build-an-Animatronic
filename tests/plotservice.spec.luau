--!strict
local roblox = require("@lune/roblox")
local loader = require("./loader")
local check = require("./check")

local function setup(): any
	loader.reset()
	local workspace = roblox.Instance.new("Folder")
	local map = roblox.Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace
	local plots = roblox.Instance.new("Folder")
	plots.Name = "Plots"
	plots.Parent = map
	local inside: { any } = {}
	for i = 1, 2 do
		local plot = roblox.Instance.new("Model")
		plot.Name = "Plot" .. i
		plot:SetAttribute("PlotIndex", i)
		plot.Parent = plots
		local spawn = roblox.Instance.new("Part")
		spawn.Name = "Spawn"
		spawn.Parent = plot
		local deep = roblox.Instance.new("Part")
		deep.Parent = spawn
		inside[i] = deep
	end
	local stray = roblox.Instance.new("Part")
	stray.Parent = workspace
	loader.setService("Workspace", workspace)
	local PlotService = loader.load("src/server/Services/PlotService.luau")
	loader.setService("Workspace", nil)
	loader.reset()
	PlotService.init()
	return { PlotService = PlotService, inside = inside, stray = stray }
end

return {
	["ownerOf and owns follow the plot the instance sits in"] = function()
		local t = setup()
		local a: any = { UserId = 11, Name = "A", DisplayName = "A" }
		local b: any = { UserId = 12, Name = "B", DisplayName = "B" }
		t.PlotService.assign(a)
		t.PlotService.assign(b)
		-- a was given plot 1, b plot 2
		check.truthy(t.PlotService.ownerOf(t.inside[1]) == a, "owner of plot 1")
		check.truthy(t.PlotService.ownerOf(t.inside[2]) == b, "owner of plot 2")
		check.eq(t.PlotService.owns(a, t.inside[1]), true)
		check.eq(t.PlotService.owns(a, t.inside[2]), false, "not another player's plot")
		check.eq(t.PlotService.owns(b, t.inside[1]), false)
		check.eq(t.PlotService.ownerOf(t.stray), nil, "outside every plot")
		check.eq(t.PlotService.owns(a, t.stray), false)
		t.PlotService.release(b)
		check.eq(t.PlotService.ownerOf(t.inside[2]), nil, "unowned plot")
		check.eq(t.PlotService.owns(b, t.inside[2]), false)
	end,
	["findMarker returns nil for a missing marker where marker asserts"] = function()
		local t = setup()
		local a: any = { UserId = 11, Name = "A", DisplayName = "A" }
		local handle = t.PlotService.assign(a)
		check.truthy(handle.findMarker("Spawn") ~= nil, "present marker")
		check.eq(handle.findMarker("DeliveryZone"), nil, "missing marker is nil, not an error")
		check.eq(pcall(handle.marker, "DeliveryZone"), false, "marker still asserts")
	end,
}
