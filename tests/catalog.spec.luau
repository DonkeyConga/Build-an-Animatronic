--!strict
local loader = require("./loader")
local check = require("./check")

local PartCatalog = loader.load("src/shared/PartCatalog.luau")
local Characters = loader.load("src/shared/Characters.luau")
local Config = loader.load("src/shared/Config.luau")

local MOTOR_KINDS = { Motor = true, Head = true, Body = true, Arm = true, Leg = true }

return {
	["every part has unique id and sane numbers"] = function()
		local seen = {}
		local list = PartCatalog.list()
		check.truthy(#list > 40, "catalog should be large")
		for _, p in list do
			check.truthy(not seen[p.id], "duplicate id " .. p.id)
			seen[p.id] = true
			check.truthy(p.price >= 0 and p.sp >= 0 and p.watts >= 0, p.id .. " numbers")
			check.truthy(p.stars >= 0 and p.stars <= 5, p.id .. " stars")
			check.truthy(PartCatalog.get(p.id) == p, p.id .. " get")
		end
		check.eq(PartCatalog.get("nope"), nil)
	end,

	["size-locked kinds have size, cores have capacity"] = function()
		for _, p in PartCatalog.list() do
			if MOTOR_KINDS[p.kind] then
				check.truthy(p.size ~= nil, p.id .. " needs size")
			end
			if p.kind == "Core" then
				check.truthy(p.capacity ~= nil and p.capacity > 0, p.id .. " capacity")
			end
		end
	end,

	["characters reference real parts with matching size"] = function()
		check.eq(Characters.ORDER, { "pip", "tinker", "bramble", "lulu", "ollie", "bruno" })
		for _, id in Characters.ORDER do
			local c = Characters.get(id)
			check.truthy(c ~= nil, id)
			for _, suffix in { "head", "body", "arm", "leg" } do
				local p = PartCatalog.get(id .. "_" .. suffix)
				check.truthy(p ~= nil, id .. "_" .. suffix .. " exists")
				check.eq(p.size, c.size, id .. "_" .. suffix .. " size")
			end
			local prop = PartCatalog.get(c.propId)
			check.truthy(prop ~= nil and prop.kind == "Prop", id .. " prop")
			check.eq(#c.colors.primary, 3)
			check.truthy(c.features.ears ~= nil and c.features.snout ~= nil)
		end
	end,

	["starter kit"] = function()
		check.eq(PartCatalog.STARTER_KIT, {
			"frame_small", "core_pocket", "motor_small", "eyes_bulb",
			"scrap_head", "scrap_body", "scrap_arm", "scrap_arm", "scrap_leg", "scrap_leg",
		})
		local watts = 0
		for _, id in PartCatalog.STARTER_KIT do
			watts += (PartCatalog.get(id) :: any).watts
		end
		check.truthy(watts <= (PartCatalog.get("core_pocket") :: any).capacity, "starter overloads core")
	end,

	["slotsFor"] = function()
		check.eq(PartCatalog.slotsFor("Arm"), { "ArmL", "ArmR" })
		check.eq(PartCatalog.slotsFor("Leg"), { "LegL", "LegR" })
		check.eq(PartCatalog.slotsFor("Head"), { "Head" })
	end,

	["meshName"] = function()
		check.eq(PartCatalog.meshName("pip_arm", "ArmL"), "ArmL_Pip")
		check.eq(PartCatalog.meshName("bruno_leg", "LegR"), "LegR_Bruno")
		check.eq(PartCatalog.meshName("lulu_head", "Head"), "Head_Lulu")
		check.eq(PartCatalog.meshName("prop_tuba", "Prop"), "Prop_Bruno")
		check.eq(PartCatalog.meshName("scrap_head", "Head"), nil)
		check.eq(PartCatalog.meshName("motor_small", "Motor"), nil)
	end,

	["config constants"] = function()
		check.eq(#Config.STAR_THRESHOLDS, 5)
		for i = 2, 5 do
			check.truthy(Config.STAR_THRESHOLDS[i] > Config.STAR_THRESHOLDS[i - 1], "thresholds ascend")
		end
		check.eq(Config.SIZE_SCALE, { Small = 0.75, Standard = 1.0, Giant = 1.5 })
		check.eq(#Config.EYE_COLORS, 12)
		check.eq(Config.PIZZERIA.stars, 1)
	end,
}
