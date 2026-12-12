--!strict
-- Tunable constants. Rates come from the design spec; Task 3 tunes prices.
local Config = {
	-- Informational: default.project.json sets the real Players.MaxPlayers and tools/validate_place.luau checks it is 6.
	MAX_PLAYERS = 6,
	PLOT_COUNT = 6,
	PAD_COUNT = 4,
	STAGE_SPOT_COUNT = 3,

	SIZE_SCALE = { Small = 0.75, Standard = 1.0, Giant = 1.5 },

	-- Cash per minute per Showpower point on a stage spot (pads pay PAD_RATE of this).
	STAGE_RATE_PER_SP = 18,
	PAD_RATE = 0.25,
	NIGHT_INCOME_MULT = 0.5,
	SET_BONUS = 1.5,
	SET_BONUS_WITH_PROP = 1.75,
	GLITCHED_MULT = 0.5,
	SELL_FRACTION = 0.5,

	OFFLINE_RATE = 0.5,
	OFFLINE_CAP_SECONDS = 3 * 3600,

	DAY_SECONDS = 360,
	NIGHT_SECONDS = 120,
	WANDER_CHANCE = 0.35,
	MAX_WANDERERS = 3,
	INCOME_TICK_SECONDS = 5,

	APPLAUSE_COOLDOWN_SECONDS = 60,
	APPLAUSE_OWNER_SECONDS = 30,
	REBOOT_FEE_MINUTES = 2,

	-- Crates and carrying (Task 10).
	DELIVERY_SECONDS = 3,
	CRATE_MAX_VISIBLE = 12,
	CARRY_SCALE = 0.6,
	RECYCLE_CASH = 1,

	STARTING_CASH = 0,
	-- Studio test mode only (a Studio session that is not saving): enough to buy every model once.
	STUDIO_TEST_CASH = 250000,
	DATASTORE_NAME = "BuildAnAnimatronic_Profiles_v1",
	STAR_THRESHOLDS = { 350, 5000, 300000, 1500000, 3500000 },

	-- Venue circuit wattage per fuse box level (level 1 is the default).
	FUSE_LEVELS = {
		{ capacity = 400, cost = 0 },
		{ capacity = 900, cost = 2500 },
		{ capacity = 2000, cost = 12000 },
		{ capacity = 5000, cost = 50000 },
	},

	PIZZERIA = { price = 800, stars = 1 },

	EYE_COLORS = {
		{ 255, 255, 255 }, { 255, 80, 80 }, { 255, 150, 60 }, { 255, 220, 70 },
		{ 150, 230, 80 }, { 70, 220, 130 }, { 70, 220, 230 }, { 80, 150, 255 },
		{ 130, 100, 255 }, { 200, 100, 255 }, { 255, 110, 200 }, { 255, 180, 190 },
	},

	-- rbxasset sound paths; may stay empty until audio is chosen.
	SOUNDS = {} :: { [string]: string },
}

return Config
