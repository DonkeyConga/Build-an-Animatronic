--!strict
-- Pure economy math: income rates, stars, offline earnings, fuse box, fees.
local Config = require(script.Parent.Config)
local PartCatalog = require(script.Parent.PartCatalog)

local Economy = {}

-- Cash per minute for a bot with `sp` Showpower on a "Stage" spot or a "Pad".
function Economy.incomePerMinute(sp: number, spot: string, isNight: boolean): number
	local rate = sp * Config.STAGE_RATE_PER_SP
	if spot == "Pad" then
		rate *= Config.PAD_RATE
	end
	if isNight then
		rate *= Config.NIGHT_INCOME_MULT
	end
	return rate
end

function Economy.starsFor(lifetime: number): number
	local stars = 0
	for i, threshold in Config.STAR_THRESHOLDS do
		if lifetime >= threshold then
			stars = i
		end
	end
	return stars
end

-- Lifetime earnings needed for the next star, or nil at 5 stars.
function Economy.nextThreshold(stars: number): number?
	return Config.STAR_THRESHOLDS[stars + 1]
end

function Economy.offline(ratePerMin: number, secondsAway: number): number
	local seconds = math.clamp(secondsAway, 0, Config.OFFLINE_CAP_SECONDS)
	return ratePerMin * Config.OFFLINE_RATE * (seconds / 60)
end

function Economy.sellPrice(partId: string): number
	local def = PartCatalog.get(partId)
	if def == nil then
		return 0
	end
	return math.floor(def.price * Config.SELL_FRACTION)
end

function Economy.fuseCapacity(level: number): number
	local def = Config.FUSE_LEVELS[math.clamp(level, 1, #Config.FUSE_LEVELS)]
	return def.capacity
end

-- Cost to go from `level` to `level + 1`, or nil at the top level.
function Economy.fuseCost(level: number): number?
	local def = Config.FUSE_LEVELS[level + 1]
	return def and def.cost
end

function Economy.rebootCost(botRatePerMin: number): number
	return math.floor(botRatePerMin * Config.REBOOT_FEE_MINUTES + 0.5)
end

-- (owner amount, visitor tip) for one Applaud.
function Economy.applause(ownerStageRatePerMin: number, visitorStars: number): (number, number)
	local owner = math.floor(ownerStageRatePerMin * Config.APPLAUSE_OWNER_SECONDS / 60)
	local tip = 10 + 10 * math.clamp(visitorStars, 0, 5)
	return owner, tip
end

return Economy
