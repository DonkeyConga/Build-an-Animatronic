--!strict
local loader = require("./loader")
local check = require("./check")

local BotRules = loader.load("src/shared/BotRules.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")

local function starter(): any
	return {
		Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
		Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
		LegL = "scrap_leg", LegR = "scrap_leg",
	}
end

local function pipSet(): any
	local p = starter()
	p.Head, p.Body, p.ArmL, p.ArmR, p.LegL, p.LegR = "pip_head", "pip_body", "pip_arm", "pip_arm", "pip_leg", "pip_leg"
	return p
end

return {
	["starter bot boots"] = function()
		local p = starter()
		check.eq(BotRules.missing(p), {})
		check.eq(BotRules.frameSize(p), "Small")
		check.eq(BotRules.capacity(p), 120)
		check.truthy(BotRules.powerDraw(p) <= 120)
		local ok, why = BotRules.checkBoot(p)
		check.truthy(ok, tostring(why))
	end,

	["missing parts are listed and block boot"] = function()
		local p = starter()
		p.Eyes = nil
		p.LegR = nil
		check.eq(BotRules.missing(p), { "Eyes", "LegR" })
		local ok, why = BotRules.checkBoot(p)
		check.eq(ok, false)
		check.eq(why, "Missing: Eyes, LegR")
		check.eq(BotRules.frameSize({}), nil)
	end,

	["core overload message"] = function()
		local p = starter()
		p.Motor, p.Eyes, p.Voice = "motor_small_turbo", "eyes_spot", "voice_stadium"
		local draw = BotRules.powerDraw(p)
		check.truthy(draw > 120, "draw " .. draw)
		local ok, why = BotRules.checkBoot(p)
		check.eq(ok, false)
		check.eq(why, string.format("Core overloaded: needs %dW, core gives 120W", draw))
	end,

	["canInstall size rules"] = function()
		local p = starter()
		p.Head = nil
		local ok, slot, why, swaps = BotRules.canInstall(p, "pip_head")
		check.truthy(ok)
		check.eq(slot, "Head")
		check.eq(why, nil)
		check.eq(swaps, nil)
		local ok2, _, why2 = BotRules.canInstall(p, "bramble_head")
		check.eq(ok2, false)
		check.eq(why2, "Wrong size: Standard part, Small frame")
		local ok3, slot3, _, swaps3 = BotRules.canInstall(starter(), "pip_head")
		check.truthy(ok3)
		check.eq(slot3, "Head")
		check.eq(swaps3, "scrap_head")
		check.truthy(BotRules.canInstall(starter(), "voice_stadium"))
		local okU = BotRules.canInstall(starter(), "nope")
		check.eq(okU, false)
	end,

	["no frame means frame only"] = function()
		local ok, _, why = BotRules.canInstall({}, "core_pocket")
		check.eq(ok, false)
		check.eq(why, "Install a frame first")
		local ok2, slot = BotRules.canInstall({}, "frame_giant")
		check.truthy(ok2)
		check.eq(slot, "Frame")
	end,

	["arms pick free side then swap left"] = function()
		local p = starter()
		p.ArmL, p.ArmR = nil, nil
		local _, slot1 = BotRules.canInstall(p, "pip_arm")
		check.eq(slot1, "ArmL")
		p.ArmL = "pip_arm"
		local _, slot2 = BotRules.canInstall(p, "pip_arm")
		check.eq(slot2, "ArmR")
		p.ArmR = "pip_arm"
		local ok, slot3, _, swaps = BotRules.canInstall(p, "tinker_arm")
		check.truthy(ok)
		check.eq(slot3, "ArmL")
		check.eq(swaps, "pip_arm")
		local q = starter()
		q.LegL = nil
		local _, legSlot = BotRules.canInstall(q, "pip_leg")
		check.eq(legSlot, "LegL")
	end,

	["frame swap refused under size-locked parts"] = function()
		local ok, _, why = BotRules.canInstall(starter(), "frame_standard")
		check.eq(ok, false)
		check.eq(why, "Remove costume and motors first")
		local p: any = { Frame = "frame_small", Core = "core_pocket", Eyes = "eyes_bulb" }
		local ok2, slot, _, swaps = BotRules.canInstall(p, "frame_standard")
		check.truthy(ok2)
		check.eq(slot, "Frame")
		check.eq(swaps, "frame_small")
	end,

	["canRemove"] = function()
		local p = starter()
		local ok, why = BotRules.canRemove(p, "Head", true, false)
		check.eq(ok, false)
		check.eq(why, "Power off first")
		local ok2, why2 = BotRules.canRemove(p, "Head", false, true)
		check.eq(ok2, false)
		check.eq(why2, "Bring it back to the stand first")
		check.truthy(BotRules.canRemove(p, "Head", false, false))
		local ok3 = BotRules.canRemove(p, "Frame", false, false)
		check.eq(ok3, false)
		check.truthy(BotRules.canRemove({ Frame = "frame_small" } :: any, "Frame", false, false))
		local ok4 = BotRules.canRemove(p, "Prop", false, false)
		check.eq(ok4, false)
	end,

	["set bonus"] = function()
		local p = pipSet()
		local b, who = BotRules.setBonus(p)
		check.eq(b, 1.5)
		check.eq(who, "pip")
		p.Prop = "prop_cane"
		check.eq((BotRules.setBonus(p)), 1.75)
		p.Prop = "prop_key"
		check.eq((BotRules.setBonus(p)), 1.5)
		p.LegR = "tinker_leg"
		check.eq((BotRules.setBonus(p)), 1)
		check.eq((BotRules.setBonus(starter())), 1)
		local q = pipSet()
		q.LegR = nil
		check.eq((BotRules.setBonus(q)), 1)
	end,

	["showpower"] = function()
		local p = starter()
		local base = 0
		for _, id in PartCatalog.STARTER_KIT do
			base += (PartCatalog.get(id) :: any).sp
		end
		check.eq(BotRules.showpower(p, false), base)
		check.eq(BotRules.showpower(p, true), math.floor(base * 0.5 * 10 + 0.5) / 10)
		local q = pipSet()
		local raw = 0
		for _, id in q do
			raw += (PartCatalog.get(id :: string) :: any).sp
		end
		check.eq(BotRules.showpower(q, false), math.floor(raw * 1.5 * 10 + 0.5) / 10)
		check.eq(BotRules.showpower({}, false), 0)
	end,
}
