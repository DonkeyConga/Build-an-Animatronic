--!strict
local loader = require("./loader")
local check = require("./check")

local DayNight = loader.load("src/shared/DayNight.luau")

local function near(a: number, b: number)
	check.truthy(math.abs(a - b) < 1e-9, string.format("expected %s, got %s", b, a))
end

return {
	["phase boundaries"] = function()
		check.eq((DayNight.phase(0)), "Day")
		check.eq((DayNight.phase(359)), "Day")
		check.eq((DayNight.phase(360)), "Night")
		check.eq((DayNight.phase(479)), "Night")
		check.eq((DayNight.phase(480)), "Day")
		check.eq((DayNight.phase(480 + 361)), "Night")
	end,
	["progress and seconds left"] = function()
		local _, p, left = DayNight.phase(90)
		near(p, 0.25)
		near(left, 270)
		local _, p2, left2 = DayNight.phase(420)
		near(p2, 0.5)
		near(left2, 60)
	end,
	["clock time"] = function()
		near(DayNight.clockTime(0), 7)
		near(DayNight.clockTime(180), 13)
		near(DayNight.clockTime(360), 19)
		near(DayNight.clockTime(420), 1)
		near(DayNight.clockTime(480), 7)
	end,
	["dawn"] = function()
		check.truthy(DayNight.isDawn("Night", "Day"))
		check.truthy(not DayNight.isDawn("Day", "Night"))
		check.truthy(not DayNight.isDawn("Day", "Day"))
	end,
}
