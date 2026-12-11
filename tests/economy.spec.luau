--!strict
local loader = require("./loader")
local check = require("./check")

local Economy = loader.load("src/shared/Economy.luau")
local Config = loader.load("src/shared/Config.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")

return {
	["pad pays 25% of stage"] = function()
		check.eq(Economy.incomePerMinute(100, "Pad", false), Economy.incomePerMinute(100, "Stage", false) * 0.25)
	end,
	["night halves income"] = function()
		check.eq(Economy.incomePerMinute(80, "Stage", true), Economy.incomePerMinute(80, "Stage", false) * 0.5)
		check.eq(Economy.incomePerMinute(80, "Pad", true), Economy.incomePerMinute(80, "Pad", false) * 0.5)
	end,
	["offline is 50% capped at 3h"] = function()
		check.eq(Economy.offline(60, 4 * 3600), 60 * 0.5 * 180)
		check.eq(Economy.offline(60, 600), 60 * 0.5 * 10)
		check.eq(Economy.offline(60, -5), 0)
	end,
	["stars"] = function()
		check.eq(Economy.starsFor(0), 0)
		check.eq(Economy.starsFor(Config.STAR_THRESHOLDS[3] :: number), 3)
		check.eq(Economy.starsFor(Config.STAR_THRESHOLDS[3] - 1), 2)
		check.eq(Economy.starsFor(1e12), 5)
		check.eq(Economy.nextThreshold(0), Config.STAR_THRESHOLDS[1])
		check.eq(Economy.nextThreshold(5), nil)
	end,
	["reboot cost is 2 minutes of income"] = function()
		check.eq(Economy.rebootCost(30), 60)
	end,
	["sell price is half, floored"] = function()
		for _, p in PartCatalog.list() do
			check.eq(Economy.sellPrice(p.id), math.floor(p.price * 0.5))
		end
		check.eq(Economy.sellPrice("nope"), 0)
	end,
	["fuse box levels"] = function()
		check.eq(Economy.fuseCapacity(1), Config.FUSE_LEVELS[1].capacity)
		check.eq(Economy.fuseCapacity(4), Config.FUSE_LEVELS[4].capacity)
		check.eq(Economy.fuseCost(1), Config.FUSE_LEVELS[2].cost)
		check.eq(Economy.fuseCost(4), nil)
		for i = 1, 4 do
			check.eq(Economy.fuseCapacity(i) % 1, 0)
		end
	end,
	["applause gives owner 30s of stage income"] = function()
		local owner, tip = Economy.applause(120, 2)
		check.eq(owner, 60)
		check.truthy(tip > 0)
		local _, tip0 = Economy.applause(120, 0)
		check.truthy(tip > tip0)
	end,
}
