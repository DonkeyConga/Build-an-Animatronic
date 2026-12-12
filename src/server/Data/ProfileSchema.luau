--!strict
-- Player save schema: defaults, migration/sanitising of stored data, leave reconciliation.
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)

export type Bot = {
	id: string,
	name: string,
	parts: Types.Parts,
	eyeColor: number,
	spot: string,
	plugged: boolean,
	powered: boolean,
	glitched: boolean,
}

export type Profile = {
	version: number,
	cash: number,
	lifetime: number,
	stars: number,
	inventory: { [string]: number },
	bots: { Bot },
	crates: { string },
	pizzeria: boolean,
	fuseLevel: number,
	goals: { index: number },
	lastOnline: number,
	lastRate: number,
}

local ProfileSchema = {}

-- Removing or renaming a catalog part id needs a VERSION bump AND a rename map in `migrate`:
-- migrate drops ids it does not know, so a bare rename would silently delete players' parts.
ProfileSchema.VERSION = 1

local SLOTS: { [string]: boolean } = {
	Frame = true, Core = true, Motor = true, Eyes = true, Voice = true, Head = true,
	Body = true, ArmL = true, ArmR = true, LegL = true, LegR = true, Prop = true,
}

local SPOTS: { [string]: boolean } = {
	Stand = true, Pad1 = true, Pad2 = true, Pad3 = true, Pad4 = true,
	Stage1 = true, Stage2 = true, Stage3 = true,
}

-- Finite, non-negative number or the fallback.
local function nonNeg(v: any, fallback: number): number
	if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
		return fallback
	end
	return math.max(0, v)
end

local function clampInt(v: any, lo: number, hi: number, fallback: number): number
	if type(v) ~= "number" or v ~= v then
		return fallback
	end
	return math.clamp(math.floor(v), lo, hi)
end

local function knownPart(id: any): boolean
	return type(id) == "string" and PartCatalog.get(id) ~= nil
end

local function addPart(inventory: { [string]: number }, id: string, n: number)
	inventory[id] = (inventory[id] or 0) + n
end

-- Inventory helpers shared by every service that moves parts (one place for the arithmetic).
function ProfileSchema.addPart(profile: Profile, partId: string, n: number)
	addPart(profile.inventory, partId, n)
end

-- Takes one part out of the inventory; false (and no change) if there is none.
function ProfileSchema.removePart(profile: Profile, partId: string): boolean
	local have = profile.inventory[partId]
	if have == nil or have < 1 then
		return false
	end
	if have == 1 then
		profile.inventory[partId] = nil
	else
		profile.inventory[partId] = have - 1
	end
	return true
end

function ProfileSchema.new(): Profile
	-- The starter kit arrives as unopened crates ("open your starter crates" is the first goal).
	local crates: { string } = table.clone(PartCatalog.STARTER_KIT)
	local inventory: { [string]: number } = {}
	return {
		version = ProfileSchema.VERSION,
		cash = Config.STARTING_CASH,
		lifetime = 0,
		stars = 0,
		inventory = inventory,
		bots = {},
		crates = crates,
		pizzeria = false,
		fuseLevel = 1,
		goals = { index = 1 },
		lastOnline = 0,
		lastRate = 0,
	}
end

local function cleanBot(raw: any): Bot?
	if type(raw) ~= "table" or type(raw.id) ~= "string" or raw.id == "" then
		return nil
	end
	local parts: { [string]: string } = {}
	if type(raw.parts) == "table" then
		for slot, id in raw.parts do
			if SLOTS[slot :: any] and knownPart(id) then
				parts[slot :: any] = id
			end
		end
	end
	local spot = if type(raw.spot) == "string" and SPOTS[raw.spot] then raw.spot else "Stand"
	return {
		id = raw.id,
		name = if type(raw.name) == "string" and raw.name ~= "" then raw.name else "Bot",
		parts = parts :: any,
		eyeColor = clampInt(raw.eyeColor, 1, #Config.EYE_COLORS, 1),
		spot = spot,
		plugged = raw.plugged == true,
		powered = raw.powered == true,
		glitched = raw.glitched == true,
	}
end

-- Fills missing fields, drops unknown part ids, clamps negatives. Never errors on bad input.
function ProfileSchema.migrate(raw: any): Profile
	local profile = ProfileSchema.new()
	if type(raw) ~= "table" then
		return profile
	end

	-- Fields absent from `raw` keep the new-profile defaults.
	if raw.cash ~= nil then
		profile.cash = math.floor(nonNeg(raw.cash, profile.cash))
	end
	profile.lifetime = math.floor(nonNeg(raw.lifetime, 0)) -- money is saved in whole dollars
	profile.stars = clampInt(raw.stars, 0, #Config.STAR_THRESHOLDS, 0)
	profile.lastOnline = nonNeg(raw.lastOnline, 0)
	profile.lastRate = nonNeg(raw.lastRate, 0)
	profile.pizzeria = raw.pizzeria == true
	profile.fuseLevel = clampInt(raw.fuseLevel, 1, #Config.FUSE_LEVELS, 1)

	if type(raw.goals) == "table" then
		profile.goals = { index = clampInt(raw.goals.index, 1, 1000000, 1) }
	end

	if type(raw.inventory) == "table" then
		local inventory: { [string]: number } = {}
		for id, count in raw.inventory do
			if knownPart(id) and type(count) == "number" and count == count then
				local n = math.floor(math.clamp(count, 0, 1000000))
				if n > 0 then
					inventory[id :: any] = n
				end
			end
		end
		profile.inventory = inventory
	end

	if type(raw.bots) == "table" then
		local bots: { Bot } = {}
		for _, b in raw.bots do
			local bot = cleanBot(b)
			if bot then
				table.insert(bots, bot)
			end
		end
		profile.bots = bots
	end

	if type(raw.crates) == "table" then
		local crates: { string } = {}
		for _, id in raw.crates do
			if knownPart(id) then
				table.insert(crates, id)
			end
		end
		profile.crates = crates
	else
		-- A stored profile with no crate list has none pending; only a brand-new profile gets the
		-- starter crates (ProfileSchema.new).
		profile.crates = {}
	end

	return profile
end

-- Called when a player leaves: the part in hand and crates still undelivered go back to the
-- inventory so nothing is lost. Each pending crate is also removed from `profile.crates`
-- (one entry per id) so nothing is double-counted. Returns a new profile.
function ProfileSchema.reconcileOnLeave(profile: Profile, carried: string?, pendingCrates: { string }): Profile
	local out = ProfileSchema.migrate(profile)
	if carried ~= nil and knownPart(carried) then
		addPart(out.inventory, carried, 1)
	end
	for _, id in pendingCrates do
		if knownPart(id) then
			addPart(out.inventory, id, 1)
		end
		local i = table.find(out.crates, id)
		if i then
			table.remove(out.crates, i)
		end
	end
	return out
end

-- Same as reconcileOnLeave but writes the result into the live profile table (the caller keeps
-- its reference). Safe to call repeatedly: with nothing carried and no pending crates it is a no-op.
function ProfileSchema.reconcileInPlace(profile: Profile, carried: string?, pendingCrates: { string })
	local out = ProfileSchema.reconcileOnLeave(profile, carried, pendingCrates)
	profile.inventory = out.inventory
	profile.crates = out.crates
end

-- Studio test mode: test cash and every star (via lifetime earnings) so every shop item can be
-- bought straight away. Only Main calls this, and only for a Studio session that never saves.
-- Never lowers cash or lifetime.
function ProfileSchema.applyTestKit(profile: Profile)
	local top = Config.STAR_THRESHOLDS[#Config.STAR_THRESHOLDS]
	profile.cash = math.max(profile.cash, Config.STUDIO_TEST_CASH)
	profile.lifetime = math.max(profile.lifetime, top)
	profile.stars = #Config.STAR_THRESHOLDS
end

return ProfileSchema
