--# selene: allow(bad_string_escape) -- valid Luau \u{...} and \0 escapes that selene parses with Lua 5.1 rules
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
		check.eq(Validate.colorIndex(-math.huge), nil)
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
		for _, bad in { "a\u{0085}b", "a\u{202E}b", "a\u{2066}b", "a\u{200B}b", "\u{FEFF}Pip",
			"\u{00A0}", "\u{200B}", "\u{3000}\u{00A0}" } do
			check.eq(Validate.botName(bad), nil, "should reject")
		end
		for _, bad in { "a\u{E0041}b", "a\u{FFF9}b", "a\u{FE0E}b", "a\u{E0100}b", "a\u{3164}b",
			"Z\u{0300}\u{0301}\u{0302}algo", "a\u{0301}\u{0302}\u{0303}\u{0304}", "\u{0300}\u{0301}ab", "\u{2800}", "a\u{0483}\u{0484}\u{0485}b", "\u{0300}\u{0301}\u{0302}" } do
			check.eq(Validate.botName(bad), nil, "should reject invisible or stacked-mark names")
		end
		check.eq(Validate.botName("e\u{0301}"), "e\u{0301}", "decomposed e-acute")
		check.eq(Validate.botName("Le\u{0323}\u{0302}"), "Le\u{0323}\u{0302}", "decomposed Le with two marks")
		check.eq(Validate.botName("\u{2800}Pip\u{2800}"), "Pip", "braille blank is trimmed like other blanks")
		check.eq(Validate.botName("Se\u{006E}\u{0303}or"), "Se\u{006E}\u{0303}or", "one or two marks are fine")
		check.eq(Validate.botName("Pip"), "Pip")
		check.eq(Validate.botName("Se\u{00F1}or \u{00D6}laf"), "Se\u{00F1}or \u{00D6}laf")
		local emoji = string.rep("\u{1F600}", 20)
		check.eq(Validate.botName(emoji), emoji)
		check.eq(Validate.botName(string.rep("\u{1F600}", 21)), nil)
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
		check.eq(#Net.FUNCTIONS, 8)
		check.eq(#Net.EVENTS, 5)
	end,
}
