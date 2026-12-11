--!strict
-- Pacing simulation: a greedy player using the real BotRules and Economy.
-- Usage (from the repo root): lune run tools/sim/pacing.luau [verbose]
local loader = require("../../tests/loader")
local process = require("@lune/process")

local Config = loader.load("src/shared/Config.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")
local Characters = loader.load("src/shared/Characters.luau")
local BotRules = loader.load("src/shared/BotRules.luau")
local Economy = loader.load("src/shared/Economy.luau")
local DayNight = loader.load("src/shared/DayNight.luau")

local verbose = process.args[1] == "verbose"

-- Player model.
local PURCHASE_SECONDS = 10 -- buy and install one part
local STARTER_PART_SECONDS = 3 -- install a part already in the starter kit
local DEPLOY_SECONDS = 10 -- power off/on and redeploy around a swap
local RESET_SECONDS = 10 -- walk up and reset a wanderer
local REBOOT_SECONDS = 5
local RESET_WANDER_SECONDS = 20 -- a reset wanderer earns nothing for this long
local MAX_MINUTES = 6 * 60
local SAVE_SPEND_LIMIT = 0.15 -- while saving for the pizzeria, only spend up to this fraction of its price

type Parts = { [string]: string }
type Bot = { parts: Parts, spot: string?, glitched: boolean, wanderUntil: number }

type State = {
	cash: number,
	lifetime: number,
	stars: number,
	pizzeria: boolean,
	fuse: number,
	bots: { Bot },
}

type Candidate = {
	label: string,
	cost: number,
	duration: number,
	gain: number, -- cash per minute
	apply: (State) -> (),
	boughtPartIds: { string },
	fuseTo: number?,
}

local S: State = { cash = Config.STARTING_CASH, lifetime = 0, stars = 0, pizzeria = false, fuse = 1, bots = {} }

local function newBot(parts: Parts): Bot
	return { parts = parts, spot = nil, glitched = false, wanderUntil = 0 }
end

local function copy(parts: Parts): Parts
	return table.clone(parts)
end

local function def(id: string): any
	return PartCatalog.get(id)
end

local function sp(parts: Parts, glitched: boolean): number
	return BotRules.showpower(parts :: any, glitched)
end

local function draw(parts: Parts): number
	return BotRules.powerDraw(parts :: any)
end

local function spotCounts(pizzeria: boolean): (number, number)
	return (if pizzeria then Config.STAGE_SPOT_COUNT else 0), Config.PAD_COUNT
end

-- Day income per minute for a list of SP values placed best-first on stage then pads.
local function totalRate(spList: { number }, pizzeria: boolean): number
	local list = table.clone(spList)
	table.sort(list, function(a, b)
		return a > b
	end)
	local stage, pads = spotCounts(pizzeria)
	local total = 0
	for i, v in list do
		if i <= stage then
			total += Economy.incomePerMinute(v, "Stage", false)
		elseif i <= stage + pads then
			total += Economy.incomePerMinute(v, "Pad", false)
		end
	end
	return total
end

local function spList(state: State, replaceIndex: number?, replaceWith: Parts?): { number }
	local out = {}
	for i, b in state.bots do
		if i == replaceIndex and replaceWith then
			table.insert(out, sp(replaceWith, false))
		else
			table.insert(out, sp(b.parts, false))
		end
	end
	if replaceIndex == #state.bots + 1 and replaceWith then
		table.insert(out, sp(replaceWith, false))
	end
	return out
end

local function totalDraw(state: State, replaceIndex: number?, replaceWith: Parts?): number
	local total = 0
	for i, b in state.bots do
		total += draw(if i == replaceIndex and replaceWith then replaceWith else b.parts)
	end
	if replaceIndex == #state.bots + 1 and replaceWith then
		total += draw(replaceWith)
	end
	return total
end

local function assignSpots(state: State)
	local order = {}
	for i, b in state.bots do
		table.insert(order, { i = i, sp = sp(b.parts, false) })
	end
	table.sort(order, function(a, b)
		return a.sp > b.sp
	end)
	local stage, pads = spotCounts(state.pizzeria)
	for rank, o in order do
		local bot = state.bots[o.i]
		if rank <= stage then
			bot.spot = "Stage"
		elseif rank <= stage + pads then
			bot.spot = "Pad"
		else
			bot.spot = nil
		end
	end
end

local function maxBots(state: State): number
	local stage, pads = spotCounts(state.pizzeria)
	return stage + pads
end

-- Cheapest core that covers `watts` and is unlocked.
local function coreFor(watts: number, stars: number): any?
	local best: any? = nil
	for _, d in PartCatalog.list() do
		if d.kind == "Core" and (d.capacity or 0) >= watts and d.stars <= stars then
			if best == nil or d.price < best.price then
				best = d
			end
		end
	end
	return best
end

-- Add a fuse upgrade to a candidate if the circuit would overflow. Returns extra cost and target level, or nil if impossible.
local function fuseFix(state: State, circuit: number): (number?, number?)
	local level = state.fuse
	local cost = 0
	while circuit > Economy.fuseCapacity(level) do
		local c = Economy.fuseCost(level)
		if c == nil then
			return nil, nil
		end
		cost += c
		level += 1
	end
	return cost, level
end

local function buildCandidate(state: State, label: string, botIndex: number, newParts: Parts, buys: { string }, sells: number, duration: number): Candidate?
	-- Fit the core.
	local d = draw(newParts)
	local coreDef = def(newParts.Core)
	local cost = 0
	for _, id in buys do
		cost += def(id).price
	end
	cost -= sells
	local bought = table.clone(buys)
	if d > (coreDef.capacity or 0) then
		local c = coreFor(d, state.stars)
		if c == nil then
			return nil
		end
		cost += c.price - Economy.sellPrice(newParts.Core)
		newParts = copy(newParts)
		newParts.Core = c.id
		table.insert(bought, c.id)
		duration += PURCHASE_SECONDS
	end
	if not BotRules.checkBoot(newParts :: any) then
		return nil
	end
	local fuseCost, fuseLevel = fuseFix(state, totalDraw(state, botIndex, newParts))
	if fuseCost == nil then
		return nil
	end
	cost += fuseCost
	local base = totalRate(spList(state), state.pizzeria)
	local after = totalRate(spList(state, botIndex, newParts), state.pizzeria)
	local gain = after - base
	if gain <= 1e-9 then
		return nil
	end
	local finalParts = newParts
	local isNew = botIndex > #state.bots
	return {
		label = label,
		cost = cost,
		duration = duration,
		gain = gain,
		boughtPartIds = bought,
		fuseTo = if fuseCost > 0 then fuseLevel else nil,
		apply = function(st: State)
			if fuseLevel and fuseLevel > st.fuse then
				st.fuse = fuseLevel
			end
			if isNew then
				table.insert(st.bots, newBot(finalParts))
			else
				st.bots[botIndex].parts = finalParts
			end
		end,
	}
end

local COSTUME_SLOTS = { "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" }
local SLOT_KINDS: { [string]: string } = {
	Motor = "Motor", Eyes = "Eyes", Voice = "Voice", Prop = "Prop",
	Head = "Head", Body = "Body", ArmL = "Arm", ArmR = "Arm", LegL = "Leg", LegR = "Leg",
}
local UPGRADE_SLOTS = { "Motor", "Eyes", "Voice", "Prop", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" }

local function setIds(charId: string): { [string]: string }
	return {
		Head = charId .. "_head", Body = charId .. "_body", ArmL = charId .. "_arm",
		ArmR = charId .. "_arm", LegL = charId .. "_leg", LegR = charId .. "_leg",
	}
end

local function candidates(state: State): { Candidate }
	local out: { Candidate } = {}
	local function add(c: Candidate?)
		if c then
			table.insert(out, c)
		end
	end

	for bi, bot in state.bots do
		local frameSize = BotRules.frameSize(bot.parts :: any)
		local dur = PURCHASE_SECONDS + DEPLOY_SECONDS
		-- Single swaps.
		for _, slot in UPGRADE_SLOTS do
			local kind = SLOT_KINDS[slot]
			for _, d in PartCatalog.list() do
				if d.kind == kind and d.stars <= state.stars and bot.parts[slot] ~= d.id then
					local without = copy(bot.parts)
					without[slot] = nil
					local ok, target = BotRules.canInstall(without :: any, d.id)
					if ok and target == slot then
						local np = copy(bot.parts)
						np[slot] = d.id
						local sells = if bot.parts[slot] then Economy.sellPrice(bot.parts[slot]) else 0
						add(buildCandidate(state, `{bi}:{slot}={d.id}`, bi, np, { d.id }, sells, dur))
					end
				end
			end
		end
		-- Whole costume sets (with and without the prop) for the bot's size.
		for _, charId in Characters.ORDER do
			local c = Characters.get(charId)
			local cdef = def(charId .. "_head")
			if c and cdef.size == frameSize and cdef.stars <= state.stars then
				local ids = setIds(charId)
				for withProp = 0, 1 do
					local np = copy(bot.parts)
					local buys, sells = {}, 0
					for _, slot in COSTUME_SLOTS do
						if np[slot] ~= ids[slot] then
							if np[slot] then
								sells += Economy.sellPrice(np[slot])
							end
							np[slot] = ids[slot]
							table.insert(buys, ids[slot])
						end
					end
					if withProp == 1 then
						local propDef = def(c.propId)
						if propDef.stars <= state.stars and np.Prop ~= c.propId then
							if np.Prop then
								sells += Economy.sellPrice(np.Prop)
							end
							np.Prop = c.propId
							table.insert(buys, c.propId)
						else
							buys = {}
						end
					end
					if #buys > 1 then
						add(buildCandidate(state, `{bi}:set {charId}{if withProp == 1 then "+prop" else ""}`, bi, np, buys, sells, #buys * PURCHASE_SECONDS + DEPLOY_SECONDS))
					end
				end
			end
		end
	end

	-- A new bot, if a spot is free.
	if #state.bots < maxBots(state) then
		for _, size in { "Small", "Standard", "Giant" } do
			local frame: any, motor: any
			for _, d in PartCatalog.list() do
				if d.size == size and d.stars <= state.stars then
					if d.kind == "Frame" then
						frame = d
					elseif d.kind == "Motor" and (motor == nil or d.price < motor.price) then
						motor = d
					end
				end
			end
			if frame and motor then
				-- Cheapest costume set of this size.
				local bestChar, bestPrice = nil, math.huge
				for _, charId in { "scrap", table.unpack(Characters.ORDER) } do
					local h = def(charId .. "_head")
					if h and h.size == size and h.stars <= state.stars then
						local total = 0
						for _, id in setIds(charId) do
							total += def(id).price
						end
						if total < bestPrice then
							bestChar, bestPrice = charId, total
						end
					end
				end
				if bestChar then
					local ids = setIds(bestChar)
					local np: Parts = { Frame = frame.id, Core = "core_pocket", Motor = motor.id, Eyes = "eyes_bulb" }
					local buys = { frame.id, "core_pocket", motor.id, "eyes_bulb" }
					for slot, id in ids do
						np[slot] = id
						table.insert(buys, id)
					end
					add(buildCandidate(state, `new {size} bot ({bestChar})`, #state.bots + 1, np, buys, 0, #buys * PURCHASE_SECONDS + DEPLOY_SECONDS))
				end
			end
		end
	end
	table.sort(out, function(a, b)
		return a.cost / (a.gain / 60) + a.duration < b.cost / (b.gain / 60) + b.duration
	end)
	return out
end

-- ===== Simulation =====
local milestones: { [string]: number } = {}
local function mark(name: string, t: number)
	if milestones[name] == nil then
		milestones[name] = t / 60
		if verbose then
			print(string.format("[%6.1f min] %s", t / 60, name))
		end
	end
end

-- Starter bot.
local starter: Parts = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
	LegL = "scrap_leg", LegR = "scrap_leg",
}
assert(BotRules.checkBoot(starter :: any), "starter bot must boot")

local t = 0
local busyUntil = 10 * STARTER_PART_SECONDS + DEPLOY_SECONDS
local pending: { { at: number, c: Candidate } } = {}
local pendingStarter = true
local cache: { Candidate }? = nil
local nightHandled = -1
local prevPhase = "Day"

local function hasPipSet(): boolean
	for _, b in S.bots do
		local ok = true
		for _, slot in COSTUME_SLOTS do
			local d = b.parts[slot] and def(b.parts[slot])
			if d == nil or d.character ~= "pip" then
				ok = false
			end
		end
		if ok then
			return true
		end
	end
	return false
end

local function income(dt: number, isNight: boolean)
	local stage, pads = spotCounts(S.pizzeria)
	local perMin = 0
	for _, b in S.bots do
		if b.spot and b.wanderUntil <= t then
			perMin += Economy.incomePerMinute(sp(b.parts, b.glitched), b.spot, isNight)
		end
	end
	local gained = perMin * dt / 60
	S.cash += gained
	S.lifetime += gained
	local stars = Economy.starsFor(S.lifetime)
	while S.stars < stars do
		S.stars += 1
		cache = nil
		mark(`star{S.stars}`, t)
	end
end

local function finish(c: Candidate)
	c.apply(S)
	if c.fuseTo then
		for level = 2, c.fuseTo do
			mark(`fuse level {level}`, t)
		end
	end
	assignSpots(S)
	cache = nil
	for _, id in c.boughtPartIds do
		local d = def(id)
		if d.character and d.character ~= "scrap" and d.kind ~= "Prop" and d.character ~= nil then
			mark("first costume piece", t)
		end
		if d.kind == "Frame" and d.size == "Standard" then
			mark("first Standard bot", t)
		end
	end
	if hasPipSet() then
		mark("full Pip set", t)
	end
end

math.randomseed(7)

local function nightStart()
	-- Each running bot may wander; the player resets all but one.
	local wanderers: { Bot } = {}
	for _, b in S.bots do
		if b.spot and #wanderers < Config.MAX_WANDERERS and math.random() < Config.WANDER_CHANCE then
			table.insert(wanderers, b)
		end
	end
	for i, b in wanderers do
		if i == 1 then
			b.wanderUntil = math.huge -- the missed reset
		else
			b.wanderUntil = t + RESET_WANDER_SECONDS
			busyUntil = math.max(busyUntil, t) + RESET_SECONDS
		end
	end
end

local function dawn()
	for _, b in S.bots do
		b.glitched = false
		if b.wanderUntil == math.huge then
			b.glitched = true
			b.wanderUntil = 0
		end
	end
	-- Pay the reboot fee on glitched bots when it is cheap relative to cash.
	for _, b in S.bots do
		if b.glitched and b.spot then
			local fee = Economy.rebootCost(Economy.incomePerMinute(sp(b.parts, false), b.spot, false))
			if S.cash >= fee * 2 then
				S.cash -= fee
				b.glitched = false
				busyUntil = math.max(busyUntil, t) + REBOOT_SECONDS
			end
		end
	end
end

local function chooseAndStart()
	if cache == nil then
		cache = candidates(S)
	end
	local saving = S.stars >= Config.PIZZERIA.stars and not S.pizzeria
	if saving and S.cash >= Config.PIZZERIA.price then
		S.cash -= Config.PIZZERIA.price
		S.pizzeria = true
		busyUntil = t + PURCHASE_SECONDS
		assignSpots(S)
		cache = nil
		mark("pizzeria", t)
		return
	end
	for _, c in cache :: { Candidate } do
		if c.cost <= S.cash and (not saving or c.cost <= SAVE_SPEND_LIMIT * Config.PIZZERIA.price) then
			S.cash -= c.cost
			table.insert(pending, { at = t + c.duration, c = c })
			busyUntil = t + c.duration
			if verbose then
				print(string.format("[%6.1f min] %s  cost %d  gain %.1f/min  cash left %d", t / 60, c.label, c.cost, c.gain, S.cash))
			end
			return
		end
	end
end

while t < MAX_MINUTES * 60 and S.stars < 5 do
	local phase = DayNight.phase(t)
	if phase ~= prevPhase then
		if phase == "Night" then
			nightStart()
		elseif DayNight.isDawn(prevPhase, phase) then
			dawn()
		end
		prevPhase = phase
	end
	if pendingStarter and t >= busyUntil then
		pendingStarter = false
		table.insert(S.bots, newBot(copy(starter)))
		assignSpots(S)
		cache = nil
	end
	-- Complete finished actions.
	for i = #pending, 1, -1 do
		if pending[i].at <= t then
			finish(pending[i].c)
			table.remove(pending, i)
		end
	end
	if not pendingStarter and t >= busyUntil and #pending == 0 then
		chooseAndStart()
	end
	income(1, phase == "Night")
	t += 1
end

-- ===== Report =====
local TARGETS = {
	{ "first costume piece", 2 },
	{ "star1", 6 },
	{ "full Pip set", 8 },
	{ "pizzeria", 12 },
	{ "first Standard bot", 20 },
	{ "star3", 60 },
	{ "star5", 210 },
}
local allOk = true
print("milestone            minute   target   within 25%")
for _, m in TARGETS do
	local at = milestones[m[1]]
	local target = m[2]
	local ok = at ~= nil and math.abs(at - target) <= 0.25 * target
	if m[1] == "star5" and at ~= nil then
		ok = at >= 180 and at <= 240 -- the 3-4 h window
	end
	allOk = allOk and ok
	print(string.format("%-20s %7s %8d   %s", m[1], if at then string.format("%.1f", at) else "never", target, if ok then "yes" else "NO"))
end
for _, name in { "fuse level 2", "fuse level 3", "fuse level 4", "star2", "star4" } do
	local at = milestones[name]
	print(string.format("%-20s %7s", name, if at then string.format("%.1f", at) else "never"))
end
print(if allOk then "ALL WITHIN TARGET" else "SOME OUT OF TARGET")
