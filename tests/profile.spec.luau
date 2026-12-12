--!strict
local loader = require("./loader")
local check = require("./check")

local ProfileSchema = loader.load("src/server/Data/ProfileSchema.luau")
local DataPolicy = loader.load("src/server/Data/DataPolicy.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")
local Config = loader.load("src/shared/Config.luau")

return {
	["new profile survives migrate unchanged"] = function()
		local p = ProfileSchema.new()
		check.eq(ProfileSchema.migrate(p), p)
		check.eq(p.cash, Config.STARTING_CASH)
		check.eq(p.inventory, {})
		check.eq(#p.crates, 10)
		check.eq(p.crates, PartCatalog.STARTER_KIT)
		check.eq(p.fuseLevel, 1)
		check.eq(p.goals.index, 1)
	end,

	["the Studio test kit grants test cash and every star"] = function()
		local p = ProfileSchema.new()
		ProfileSchema.applyTestKit(p)
		check.eq(p.cash, Config.STUDIO_TEST_CASH)
		check.eq(p.lifetime, Config.STAR_THRESHOLDS[#Config.STAR_THRESHOLDS])
		check.eq(p.stars, #Config.STAR_THRESHOLDS)
		check.eq(p.crates, PartCatalog.STARTER_KIT) -- the starter crates still arrive
		-- Never lowers what a profile already has.
		local rich = ProfileSchema.new()
		rich.cash = Config.STUDIO_TEST_CASH + 5
		rich.lifetime = 9999999
		ProfileSchema.applyTestKit(rich)
		check.eq(rich.cash, Config.STUDIO_TEST_CASH + 5)
		check.eq(rich.lifetime, 9999999)
	end,

	["new profiles do not share tables"] = function()
		local a, b = ProfileSchema.new(), ProfileSchema.new()
		a.inventory.pip_head = 3
		check.eq(b.inventory.pip_head, nil)
		table.remove(a.crates)
		check.eq(#b.crates, 10)
		check.eq(#PartCatalog.STARTER_KIT, 10)
	end,

	["migrate keeps money in whole dollars"] = function()
		local p = ProfileSchema.migrate({ cash = 12.9, lifetime = 99.99 })
		check.eq(p.cash, 12)
		check.eq(p.lifetime, 99)
	end,

	["migrate clamps negatives and drops unknown parts"] = function()
		local p = ProfileSchema.migrate({ cash = -5, inventory = { bogus = 2, pip_head = 2, pip_arm = -1 } })
		check.eq(p.cash, 0)
		check.eq(p.inventory, { pip_head = 2 })
	end,

	["migrate survives garbage"] = function()
		check.eq(ProfileSchema.migrate(nil), ProfileSchema.new())
		check.eq(ProfileSchema.migrate("x"), ProfileSchema.new())
		local p = ProfileSchema.migrate({ cash = 0 / 0, lifetime = math.huge, fuseLevel = 99, bots = { 5, { id = "" } } })
		check.eq(p.cash, Config.STARTING_CASH)
		check.eq(p.lifetime, 0)
		check.eq(p.fuseLevel, #Config.FUSE_LEVELS)
		check.eq(p.bots, {})
	end,

	["migrate: a stored profile without crates gets none; only a new one gets the starter crates"] = function()
		check.eq(ProfileSchema.migrate({ cash = 5 }).crates, {})
		check.eq(ProfileSchema.migrate({}).crates, {})
		check.eq(ProfileSchema.migrate(nil).crates, PartCatalog.STARTER_KIT)
		check.eq(ProfileSchema.new().crates, PartCatalog.STARTER_KIT)
	end,

	["migrate cleans bots and crates"] = function()
		local p = ProfileSchema.migrate({
			bots = {
				{
					id = "b1", name = "Pip", eyeColor = 99, spot = "Nowhere", plugged = true, powered = "yes",
					parts = { Head = "pip_head", Body = "bogus", Cape = "pip_body" },
				},
			},
			crates = { "pip_arm", "bogus" },
		})
		check.eq(p.bots[1].parts, { Head = "pip_head" })
		check.eq(p.bots[1].spot, "Stand")
		check.eq(p.bots[1].eyeColor, #Config.EYE_COLORS)
		check.eq(p.bots[1].plugged, true)
		check.eq(p.bots[1].powered, false)
		check.eq(p.crates, { "pip_arm" })
	end,

	["leaving returns carried part and pending crates"] = function()
		local p = ProfileSchema.new()
		local out = ProfileSchema.reconcileOnLeave(p, "pip_head", { "pip_arm" })
		check.eq(out.inventory.pip_head, 1)
		check.eq(out.inventory.pip_arm, 1)
		check.eq(p.inventory.pip_head, nil)
		check.eq(ProfileSchema.reconcileOnLeave(p, nil, {}), p)
	end,

	["reconcileInPlace keeps the live table and is idempotent"] = function()
		local p = ProfileSchema.new()
		local live = p
		local pending = table.clone(p.crates)
		ProfileSchema.reconcileInPlace(p, "pip_head", pending)
		check.truthy(live == p)
		check.eq(p.crates, {})
		check.eq(p.inventory.pip_head, 1)
		check.eq(p.inventory.scrap_arm, 2)
		check.eq(p.inventory.frame_small, 1)
		local before = ProfileSchema.migrate(p)
		ProfileSchema.reconcileInPlace(p, nil, {})
		check.eq(p, before)
	end,

	["every starter kit id exists"] = function()
		for _, id in PartCatalog.STARTER_KIT do
			check.truthy(PartCatalog.get(id), id)
		end
	end,

	["shouldSave refuses failed loads and memory-only"] = function()
		check.eq(DataPolicy.shouldSave({ loaded = false, memoryOnly = false, lockOwned = true }), false)
		check.eq(DataPolicy.shouldSave({ loaded = true, memoryOnly = true, lockOwned = true }), false)
		check.eq(DataPolicy.shouldSave({ loaded = true, memoryOnly = false, lockOwned = false }), false)
		check.eq(DataPolicy.shouldSave({ loaded = true, memoryOnly = false, lockOwned = true }), true)
	end,

	["lock blocks only when fresh and foreign"] = function()
		local now = 10000
		check.eq(DataPolicy.lockBlocks(nil, "A", now), false)
		check.eq(DataPolicy.lockBlocks({ jobId = "A", time = now }, "A", now), false)
		check.eq(DataPolicy.lockBlocks({ jobId = "B", time = now - 60 }, "A", now), true)
		check.eq(DataPolicy.lockBlocks({ jobId = "B", time = now - 901 }, "A", now), false)
		-- a Studio lock (empty jobId) is stale after 2 minutes; a live one keeps the 15-minute rule
		check.eq(DataPolicy.lockBlocks({ jobId = "", time = now - 60 }, "A", now), true)
		check.eq(DataPolicy.lockBlocks({ jobId = "", time = now - 121 }, "A", now), false)
		check.eq(DataPolicy.lockBlocks({ jobId = "B", time = now - 121 }, "A", now), true)
	end,

	["leaving moves pending crates out of the crate list"] = function()
		local p = ProfileSchema.new()
		p.crates = { "pip_arm", "pip_arm", "pip_leg" }
		local out = ProfileSchema.reconcileOnLeave(p, "pip_head", { "pip_arm" })
		check.eq(out.inventory.pip_head, 1)
		check.eq(out.inventory.pip_arm, 1)
		check.eq(out.crates, { "pip_arm", "pip_leg" })
		local none = ProfileSchema.reconcileOnLeave(p, nil, {})
		check.eq(none.inventory, p.inventory)
	end,

	["probe errors classified"] = function()
		check.eq(DataPolicy.isNotAllowedError("Studio access to APIs is not allowed"), true)
		check.eq(DataPolicy.isNotAllowedError("403: Place is not published"), true)
		check.eq(DataPolicy.isNotAllowedError("HTTP 500 InternalServerError"), false)
		check.eq(
			DataPolicy.isNotAllowedError("502: API Services rejected request with error. HTTP 500 (Internal Server Error)"),
			false
		)
		check.eq(DataPolicy.isNotAllowedError("104: Cannot store Dictionary in data store"), false)
	end,

	["too-new saves are detected"] = function()
		check.eq(DataPolicy.isTooNew(2, 1), true)
		check.eq(DataPolicy.isTooNew(1, 1), false)
		check.eq(DataPolicy.isTooNew(nil, 1), false)
	end,
}
