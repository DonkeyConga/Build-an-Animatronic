--!strict
local loader = require("./loader")
local check = require("./check")

local Validate = loader.load("src/shared/Validate.luau")
local Net = loader.load("src/shared/Net.luau")

return {
	["partId accepts catalog ids and rejects the rest"] = function()
		check.eq(Validate.partId("pip_head"), "pip_head")
		check.eq(Validate.partId("nope"), nil)
		check.eq(Validate.partId(5), nil)
		check.eq(Validate.partId(nil), nil)
		check.eq(Validate.partId({}), nil)
		check.eq(Validate.partId(string.rep("a", 500)), nil)
	end,
	["spot only allows pads and stages"] = function()
		check.eq(Validate.spot("Stage2"), "Stage2")
		check.eq(Validate.spot("Pad4"), "Pad4")
		check.eq(Validate.spot("Stage9"), nil)
		check.eq(Validate.spot("Stand"), nil)
		check.eq(Validate.spot(2), nil)
	end,
	["colorIndex is an integer 1..12"] = function()
		check.eq(Validate.colorIndex(0 / 0), nil)
		check.eq(Validate.colorIndex(13), nil)
		check.eq(Validate.colorIndex(0), nil)
		check.eq(Validate.colorIndex(2.5), nil)
		check.eq(Validate.colorIndex(math.huge), nil)
		check.eq(Validate.colorIndex("3"), nil)
		check.eq(Validate.colorIndex(1), 1)
		check.eq(Validate.colorIndex(12), 12)
	end,
	["botName trims and bounds"] = function()
		check.eq(Validate.botName(string.rep("a", 21)), nil)
		check.eq(Validate.botName(string.rep("a", 20)), string.rep("a", 20))
		check.eq(Validate.botName("  Pip  "), "Pip")
		check.eq(Validate.botName("   "), nil)
		check.eq(Validate.botName("a\nb"), nil)
		check.eq(Validate.botName("a\0b"), nil)
		check.eq(Validate.botName(7), nil)
	end,
	["rate limiter is a token bucket per user and key"] = function()
		local now = 0
		local limiter = Validate.RateLimiter.new(2, 2, function()
			return now
		end)
		check.eq(limiter:allow(1, "buy"), true)
		check.eq(limiter:allow(1, "buy"), true)
		check.eq(limiter:allow(1, "buy"), false)
		check.eq(limiter:allow(1, "other"), true)
		check.eq(limiter:allow(2, "buy"), true)
		now = 0.5
		check.eq(limiter:allow(1, "buy"), true)
		check.eq(limiter:allow(1, "buy"), false)
		now = 100
		check.eq(limiter:allow(1, "buy"), true)
		check.eq(limiter:allow(1, "buy"), true)
		check.eq(limiter:allow(1, "buy"), false)
	end,
	["net lists the agreed remotes"] = function()
		check.eq(#Net.FUNCTIONS, 9)
		check.eq(#Net.EVENTS, 5)
	end,
}
