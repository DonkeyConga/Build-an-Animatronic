--!strict
local loader = require("./loader")
local check = require("./check")

local Logic = loader.load("src/client/UI/Logic.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")

local function snapshot(overrides: { [string]: any }?): any
	local s: any = {
		cash = 100, rate = 0, stars = 0, lifetime = 0, inventory = {}, fuseLevel = 1, fuseCapacity = 400,
		fuseCost = 2500, circuitDraw = 100, pizzeria = false, bots = {}, memoryOnly = false, saving = true,
		goal = { index = 1, text = "x", target = "Computer" }, phase = "Day", phaseLeft = 10,
	}
	for k, v in overrides or {} do
		s[k] = v
	end
	return s
end

return {
	["the ten shop tabs fit two rows in the minimum modal"] = function()
		check.eq(#Logic.KINDS, 10)
		check.eq(Logic.tabRows(#Logic.KINDS, 5), 2)
		check.eq(Logic.tabRows(5, 5), 1)
		-- modal body at the 0.7 minimum scale is at most u(100) wide minus its padding (design px)
		local width = Logic.tabWidth(100 * 8 - 2 * 24, 5, 8)
		check.truthy(width * 0.7 >= 44, "a tab is wide enough to tap")
		for _, kind in Logic.KINDS do
			-- label at size 18 is about 0.6 em per character
			check.truthy(#kind * 18 * 0.6 + 8 <= width, kind .. " fits its tab")
		end
	end,
	["formatNumber adds thousands separators"] = function()
		check.eq(Logic.formatNumber(0), "0")
		check.eq(Logic.formatNumber(999), "999")
		check.eq(Logic.formatNumber(1000), "1,000")
		check.eq(Logic.formatNumber(1234567), "1,234,567")
		check.eq(Logic.formatNumber(12.9), "12")
		check.eq(Logic.formatNumber(-4500), "-4,500")
		check.eq(Logic.money(3500000), "$3,500,000")
	end,
	["clock and duration"] = function()
		check.eq(Logic.clock(272), "4:32")
		check.eq(Logic.clock(-5), "0:00")
		check.eq(Logic.duration(45), "45 s")
		check.eq(Logic.duration(90), "1 min 30 s")
		check.eq(Logic.duration(7380), "2 h 3 min")
	end,
	["ui scale is clamped"] = function()
		check.eq(Logic.uiScale(960, 540), 1)
		check.eq(Logic.uiScale(800, 360), 0.7)
		check.eq(Logic.uiScale(3840, 2160), 1.6)
		check.eq(Logic.uiScale(0, 0), 1)
	end,
	["star progress"] = function()
		check.eq(Logic.starProgress(0, 0, 350), 0)
		check.eq(Logic.starProgress(175, 0, 350), 0.5)
		check.eq(Logic.starProgress(2675, 1, 5000), 0.5)
		check.eq(Logic.starProgress(9, 5, nil), 1)
	end,
	["card state: locked, short of cash, buyable"] = function()
		local ember = PartCatalog.get("core_ember") -- price 300, 1 star
		local locked = Logic.cardState(ember, 0, 99999)
		check.truthy(locked.locked and not locked.canBuy)
		check.eq(locked.buttonText, "Needs ★1   $300")
		local poor = Logic.cardState(ember, 1, 100)
		check.truthy(not poor.locked and not poor.canBuy)
		check.eq(poor.note, "Need $200 more")
		local ok = Logic.cardState(ember, 1, 300)
		check.truthy(ok.canBuy)
		check.eq(ok.buttonText, "Buy $300")
	end,
	["parts of kind and badges"] = function()
		local frames = Logic.partsOfKind("Frame")
		check.eq(#frames, 3)
		check.eq(Logic.sizeBadge(PartCatalog.get("frame_small")), "Small")
		check.eq(Logic.sizeBadge(PartCatalog.get("eyes_bulb")), nil)
		check.eq(Logic.characterName(PartCatalog.get("pip_head")), "Pip")
		check.eq(Logic.characterName(PartCatalog.get("scrap_head")), nil)
		check.eq(Logic.statLine(PartCatalog.get("core_pocket")), "120 W capacity")
	end,
	["shelf rows are sorted and show the sell price"] = function()
		local rows = Logic.shelfRows({ pip_head = 1, frame_small = 2, eyes_bulb = 0, nonsense = 3 }, nil)
		check.eq(#rows, 2)
		check.eq(rows[1].id, "frame_small")
		check.eq(rows[1].count, 2)
		check.eq(rows[1].sellPrice, 30)
		check.truthy(rows[1].canTake)
		local carrying = Logic.shelfRows({ frame_small = 1 }, "pip_head")
		check.truthy(not carrying[1].canTake)
		check.eq(carrying[1].takeNote, "Hands full")
	end,
	["deploy options: pads, stages, occupied, pizzeria"] = function()
		local s = snapshot({ bots = { { id = "a", name = "Pip", spot = "Pad2" }, { id = "b", name = "Sam", spot = "Stand" } } })
		local options = Logic.deployOptions(s)
		check.eq(#options, 7)
		check.eq(options[1].spot, "Pad1")
		check.truthy(options[1].free)
		check.truthy(not options[2].free)
		check.eq(options[2].note, "Pip")
		check.truthy(not options[5].free)
		check.eq(options[5].note, "Open the pizzeria")
		local open = Logic.deployOptions(snapshot({ pizzeria = true, bots = { { id = "a", name = "Ann", spot = "Stage1" } } }))
		check.truthy(not open[5].free)
		check.eq(open[5].note, "Ann")
		check.truthy(open[6].free)
		check.eq(Logic.standBot(s).id, "b")
		check.eq(Logic.standBot(snapshot()), nil)
	end,
	["fuse view"] = function()
		local v = Logic.fuseView(snapshot({ circuitDraw = 200 }))
		check.eq(v.capacity, 400)
		check.eq(v.nextCapacity, 900)
		check.eq(v.cost, 2500)
		check.eq(v.drawFraction, 0.5)
		local maxed = snapshot({ fuseLevel = 4, fuseCapacity = 5000, circuitDraw = 6000 })
		maxed.fuseCost = nil
		local top = Logic.fuseView(maxed)
		check.eq(top.nextCapacity, nil)
		check.eq(top.drawFraction, 1)
	end,
	["name clamp limits to 20 characters"] = function()
		check.eq(Logic.clampName("Sparky"), "Sparky")
		check.eq(Logic.clampName(string.rep("a", 30)), string.rep("a", 20))
		check.eq(Logic.clampName(string.rep("é", 25)), string.rep("é", 20))
	end,
	["save notice and goal visibility"] = function()
		check.eq(Logic.saveNotice(true, false), "Progress isn't being saved right now")
		check.eq(Logic.saveNotice(false, false), "Saving is paused")
		check.eq(Logic.saveNotice(false, true), nil)
		check.truthy(Logic.goalActive({ index = 1, text = "a", target = "Pad1" }))
		check.truthy(not Logic.goalActive({ index = 12, text = "done", target = "" }))
		check.truthy(not Logic.goalActive(nil))
	end,
	["toast queue: max three visible, expire, promote"] = function()
		local q = Logic.newToastQueue()
		for i = 1, 5 do
			Logic.toastPush(q, "m" .. i, 0)
		end
		check.eq(#q.visible, 3)
		check.eq(#q.waiting, 2)
		local gone, promoted = Logic.toastExpire(q, 1)
		check.eq(#gone, 0)
		check.eq(#promoted, 0)
		gone, promoted = Logic.toastExpire(q, 3)
		check.eq(#gone, 3)
		check.eq(#promoted, 2)
		check.eq(#q.visible, 2)
		check.eq(q.visible[1].text, "m4")
		check.eq(q.visible[1].expires, 6)
		gone = Logic.toastExpire(q, 6)
		check.eq(#q.visible, 0)
	end,
	["toast queue ignores a message already visible or waiting"] = function()
		local q = Logic.newToastQueue()
		check.eq(#Logic.toastPush(q, "Hands full", 0), 1)
		check.eq(#Logic.toastPush(q, "Hands full", 1), 0)
		check.eq(#q.visible, 1)
		check.eq(q.visible[1].expires, 4, "a repeat refreshes the expiry")
		Logic.toastPush(q, "a", 1)
		Logic.toastPush(q, "b", 1)
		Logic.toastPush(q, "c", 1) -- queued: three are visible
		Logic.toastPush(q, "c", 1)
		check.eq(#q.waiting, 1)
	end,
	["shelf and deploy signatures change only with what is shown"] = function()
		local a = Logic.shelfSignature({ frame_small = 2, pip_head = 1, eyes_bulb = 0 }, nil)
		check.eq(a, Logic.shelfSignature({ pip_head = 1, frame_small = 2 }, nil))
		check.truthy(a ~= Logic.shelfSignature({ pip_head = 1, frame_small = 3 }, nil))
		check.truthy(a ~= Logic.shelfSignature({ pip_head = 1, frame_small = 2 }, "scrap_head"))
		local s = snapshot({ bots = { { id = "a", name = "Pip", spot = "Pad1", rate = 1 } } })
		local d = Logic.deploySignature(s)
		s.bots[1].rate = 99 -- income changes every push but not the picker
		s.cash = 5
		check.eq(Logic.deploySignature(s), d)
		s.bots[1].spot = "Pad2"
		check.truthy(Logic.deploySignature(s) ~= d)
		s.bots[1].spot = "Pad1"
		s.pizzeria = true
		check.truthy(Logic.deploySignature(s) ~= d)
	end,
}
