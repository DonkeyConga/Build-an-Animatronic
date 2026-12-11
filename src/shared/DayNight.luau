--!strict
-- Pure day/night clock. `elapsed` is seconds since the server's cycle started.
local Config = require(script.Parent.Config)

local DayNight = {}

local CYCLE = Config.DAY_SECONDS + Config.NIGHT_SECONDS

-- (phase, progress 0..1 through the phase, seconds left in the phase)
function DayNight.phase(elapsed: number): (string, number, number)
	local t = elapsed % CYCLE
	if t < Config.DAY_SECONDS then
		return "Day", t / Config.DAY_SECONDS, Config.DAY_SECONDS - t
	end
	local n = t - Config.DAY_SECONDS
	return "Night", n / Config.NIGHT_SECONDS, Config.NIGHT_SECONDS - n
end

-- In-game clock hour: day is 7 -> 19, night is 19 -> 31 (wraps to 7 mod 24).
function DayNight.clockTime(elapsed: number): number
	local phase, progress = DayNight.phase(elapsed)
	if phase == "Day" then
		return 7 + 12 * progress
	end
	return (19 + 12 * progress) % 24
end

function DayNight.isDawn(prevPhase: string, phase: string): boolean
	return prevPhase == "Night" and phase == "Day"
end

return DayNight
