--!strict
-- Earnings and the server-wide clock: the 5 s income tick, stars, the offline payout, the
-- pizzeria and fuse box purchases, and the throttled State push. Cash and lifetime are always
-- whole dollars; the fractional part of each tick is carried per player and never lost.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local BotRules = require(Shared.BotRules)
local Config = require(Shared.Config)
local DayNight = require(Shared.DayNight)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local BotModel = require(script.Parent.Parent.Visuals.BotModel)
local BotService = require(script.Parent.BotService)
local CarryService = require(script.Parent.CarryService)
local GoalService = require(script.Parent.GoalService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Bot = ProfileSchema.Bot
export type Result = { ok: boolean, reason: string? }

export type BotInfo = {
	id: string,
	name: string,
	spot: string,
	sp: number,
	rate: number,
	powered: boolean,
	glitched: boolean,
	eyeColor: number,
}

export type Snapshot = {
	cash: number,
	rate: number,
	stars: number,
	nextThreshold: number?,
	lifetime: number,
	inventory: { [string]: number },
	carried: string?,
	fuseLevel: number,
	fuseCapacity: number,
	fuseCost: number?,
	circuitDraw: number,
	pizzeria: boolean,
	bots: { BotInfo },
	goal: { index: number, text: string, target: string },
	memoryOnly: boolean,
	saving: boolean,
	phase: string,
	phaseLeft: number,
}

type Session = {
	fraction: number, -- carried part of a dollar, always in [0, 1)
	dirty: boolean,
	lastPush: number,
	joined: boolean,
	barrierText: string,
}

local EconomyService = {}

local PUSH_INTERVAL = 0.5
local AWAY_DELAY_SECONDS = 5 -- the client UI needs a moment to connect before an Away popup
local MAX_TOAST_NAMES = 6

local limiter = Validate.RateLimiter.new(3, 5)
local stateLimiter = Validate.RateLimiter.new(2, 4)
local sessions: { [Player]: Session } = {}
local barrierTemplates: { [Model]: Instance } = {}
local barrierPrompts: { [Model]: ProximityPrompt } = {}
local phaseListeners: { (string) -> () } = {}
local cycleStart = 0
local lastPhase = "Day"

-- The engine seams specs replace (Lune has no server clock and no NightService yet).
local nightModule: any = nil
local nightLooked = false
EconomyService.world = {
	-- Wall-clock seconds (what lastOnline is stamped with); specs pin it.
	time = function(): number
		return os.time()
	end,
	now = function(): number
		return Workspace:GetServerTimeNow()
	end,
	-- Late-bound: NightService (Task 13) owns wandering; until it exists nobody wanders.
	isWandering = function(botId: string): boolean
		if not nightLooked then
			nightLooked = true
			local ok, found = pcall(function(): any
				local module = script.Parent:FindFirstChild("NightService")
				if module then
					return (require :: any)(module)
				end
				return nil
			end)
			if ok then
				nightModule = found
			end
		end
		if nightModule ~= nil and nightModule.isWandering ~= nil then
			return nightModule.isWandering(botId) == true
		end
		return false
	end,
}

-- ---------------------------------------------------------------- pure rules

-- Adds `amount` (a possibly fractional income) to the carried `fraction`: returns the whole
-- dollars to credit now and the new fraction. Bad numbers earn nothing.
function EconomyService.accumulate(fraction: number, amount: number): (number, number)
	local carried = if fraction ~= fraction or fraction < 0 or fraction >= 1 then 0 else fraction
	local add = if amount ~= amount or amount <= 0 or amount == math.huge then 0 else amount
	local total = carried + add
	local whole = math.floor(total + 1e-9) -- float dust must not hold back a dollar that is really due
	return whole, math.max(0, total - whole)
end

-- Cash per minute one bot earns right now (0 off a pad/stage, unpowered or wandering).
function EconomyService.botRate(bot: Bot, isNight: boolean, wandering: boolean): number
	if not bot.powered or wandering then
		return 0
	end
	local kind: string
	if string.sub(bot.spot, 1, 3) == "Pad" then
		kind = "Pad"
	elseif string.sub(bot.spot, 1, 5) == "Stage" then
		kind = "Stage"
	else
		return 0
	end
	return Economy.incomePerMinute(BotRules.showpower(bot.parts, bot.glitched), kind, isNight)
end

-- Sum over deployed, powered, non-wandering bots. `stageOnly` limits it to the stage spots.
function EconomyService.rateOf(
	bots: { Bot },
	isNight: boolean,
	isWandering: ((string) -> boolean)?,
	stageOnly: boolean?
): number
	local total = 0
	for _, bot in bots do
		if stageOnly and string.sub(bot.spot, 1, 5) ~= "Stage" then
			continue
		end
		local wandering = isWandering ~= nil and isWandering(bot.id)
		total += EconomyService.botRate(bot, isNight, wandering)
	end
	return total
end

-- Part names a star unlocks, for the star-up toast (stars in (oldStars, newStars]).
function EconomyService.unlockedNames(oldStars: number, newStars: number): { string }
	local names: { string } = {}
	for _, def in PartCatalog.list() do
		if def.stars > oldStars and def.stars <= newStars then
			table.insert(names, def.name)
		end
	end
	return names
end

function EconomyService.starToast(oldStars: number, newStars: number): string
	local names = EconomyService.unlockedNames(oldStars, newStars)
	if #names == 0 then
		return `★{newStars}!`
	end
	local shown: { string } = {}
	for i = 1, math.min(#names, MAX_TOAST_NAMES) do
		shown[i] = names[i]
	end
	local text = `★{newStars}! Unlocked: {table.concat(shown, ", ")}`
	if #names > MAX_TOAST_NAMES then
		text ..= ` and {#names - MAX_TOAST_NAMES} more`
	end
	return text
end

-- Whole dollars owed for time away: half the saved rate, at most three hours. `lastOnline` 0
-- (a brand-new profile) or a clock that went backwards pays nothing.
function EconomyService.offlinePayout(lastOnline: number, lastRate: number, now: number): (number, number)
	if lastOnline <= 0 or lastRate <= 0 or now <= lastOnline then
		return 0, 0
	end
	local away = math.clamp(now - lastOnline, 0, Config.OFFLINE_CAP_SECONDS)
	return math.floor(Economy.offline(lastRate, away)), away
end

-- Pizzeria purchase on the profile alone; the profile is untouched on refusal.
function EconomyService.checkoutPizzeria(profile: Profile): (boolean, string?)
	if profile.pizzeria then
		return false, "Your pizzeria is already open"
	end
	if profile.stars < Config.PIZZERIA.stars then
		return false, `Needs ★{Config.PIZZERIA.stars}`
	end
	if profile.cash < Config.PIZZERIA.price then
		return false, `Need ${Config.PIZZERIA.price}`
	end
	profile.cash -= Config.PIZZERIA.price
	profile.pizzeria = true
	return true, nil
end

-- Fuse box upgrade on the profile alone; the profile is untouched on refusal.
function EconomyService.checkoutFuse(profile: Profile): (boolean, string?)
	local cost = Economy.fuseCost(profile.fuseLevel)
	if cost == nil then
		return false, "Max level"
	end
	if profile.cash < cost then
		return false, `Need ${cost}`
	end
	profile.cash -= cost
	profile.fuseLevel += 1
	return true, nil
end

-- Text for the Barrier prompt: what is missing, or the price.
function EconomyService.barrierText(profile: Profile): string
	if profile.stars < Config.PIZZERIA.stars then
		return `Needs ★{Config.PIZZERIA.stars}`
	end
	if profile.cash < Config.PIZZERIA.price then
		return `Need ${Config.PIZZERIA.price}`
	end
	return `Open pizzeria (${Config.PIZZERIA.price})`
end

-- ---------------------------------------------------------------- clock

function EconomyService.phase(): (string, number)
	local phase, _, left = DayNight.phase(EconomyService.world.now() - cycleStart)
	return phase, left
end

function EconomyService.isNight(): boolean
	local phase = EconomyService.phase()
	return phase == "Night"
end

function EconomyService.onPhase(fn: (string) -> ())
	table.insert(phaseListeners, fn)
end

-- ---------------------------------------------------------------- per-player helpers

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

local function refuse(player: Player, reason: string): Result
	toast(player, reason)
	return { ok = false, reason = reason }
end

local function sessionOf(player: Player): Session
	local session = sessions[player]
	if session == nil then
		session = { fraction = 0, dirty = true, lastPush = 0, joined = false, barrierText = "" }
		sessions[player] = session
	end
	return session
end

local function markDirty(player: Player)
	local session = sessions[player]
	if session then
		session.dirty = true
	end
end
EconomyService.markDirty = markDirty

-- Current $/min (night halves it; wanderers and the stand earn nothing).
function EconomyService.rate(player: Player): number
	local profile = DataService.get(player)
	if profile == nil then
		return 0
	end
	return EconomyService.rateOf(profile.bots, EconomyService.isNight(), EconomyService.world.isWandering, false)
end

-- Income of the stage spots at day rate (what Applaud pays 30 seconds of).
function EconomyService.stageRate(player: Player): number
	local profile = DataService.get(player)
	if profile == nil then
		return 0
	end
	return EconomyService.rateOf(profile.bots, false, EconomyService.world.isWandering, true)
end

local function setPlate(bot: Bot, model: Model, isNight: boolean)
	local wandering = EconomyService.world.isWandering(bot.id)
	local sp = BotRules.showpower(bot.parts, bot.glitched)
	local name = if bot.name == "" then "Bot" else bot.name
	BotModel.setNameplate(model, name, sp, EconomyService.botRate(bot, isNight, wandering))
end

-- Rewrites every nameplate of the player's bots (rate shown is the live $/min).
function EconomyService.refreshPlates(player: Player)
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	local isNight = EconomyService.isNight()
	for _, bot in profile.bots do
		local model = BotService.modelFor(bot.id)
		if model then
			setPlate(bot, model, isNight)
		end
	end
end

-- For NightService: a wander, reset, glitch or reboot changed what a bot earns.
function EconomyService.refresh(player: Player)
	EconomyService.refreshPlates(player)
	markDirty(player)
end

-- Adds whole dollars. `earned` money also counts toward lifetime and stars; tips do not.
function EconomyService.credit(player: Player, amount: number, earned: boolean): boolean
	local profile = DataService.get(player)
	if profile == nil or amount ~= amount or amount < 1 or amount == math.huge then
		return false
	end
	local whole = math.floor(amount)
	profile.cash += whole
	if earned then
		profile.lifetime += whole
		EconomyService.checkStars(player, profile)
	end
	markDirty(player)
	return true
end

-- Raises profile.stars when lifetime earnings crossed a threshold; never lowers it.
function EconomyService.checkStars(player: Player, profile: Profile)
	local stars = Economy.starsFor(profile.lifetime)
	if stars <= profile.stars then
		return
	end
	local old = profile.stars
	profile.stars = stars
	toast(player, EconomyService.starToast(old, stars))
	PlotService.updateSign(player, profile.stars, #profile.bots)
	GoalService.notify(player, "stars", stars)
	markDirty(player)
end

-- ---------------------------------------------------------------- State

function EconomyService.snapshot(player: Player, profile: Profile): Snapshot
	local isNight = EconomyService.isNight()
	local phase, left = EconomyService.phase()
	local bots: { BotInfo } = table.create(#profile.bots)
	local total = 0
	for _, bot in profile.bots do
		local rate = EconomyService.botRate(bot, isNight, EconomyService.world.isWandering(bot.id))
		total += rate
		table.insert(bots, {
			id = bot.id,
			name = if bot.name == "" then "Bot" else bot.name,
			spot = bot.spot,
			sp = BotRules.showpower(bot.parts, bot.glitched),
			rate = math.floor(rate * 10 + 0.5) / 10,
			powered = bot.powered,
			glitched = bot.glitched,
			eyeColor = bot.eyeColor,
		})
	end
	return {
		cash = math.floor(profile.cash),
		rate = math.floor(total * 10 + 0.5) / 10,
		stars = profile.stars,
		nextThreshold = Economy.nextThreshold(profile.stars),
		lifetime = math.floor(profile.lifetime),
		inventory = profile.inventory,
		carried = CarryService.peek(player),
		fuseLevel = profile.fuseLevel,
		fuseCapacity = Economy.fuseCapacity(profile.fuseLevel),
		fuseCost = Economy.fuseCost(profile.fuseLevel),
		circuitDraw = BotService.circuitOf(profile.bots),
		pizzeria = profile.pizzeria,
		bots = bots,
		goal = GoalService.describe(profile.goals.index),
		memoryOnly = DataService.isMemoryOnly(),
		saving = DataService.isSaving(player),
		phase = phase,
		phaseLeft = math.floor(left),
	}
end

local function push(player: Player, session: Session, now: number)
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	session.dirty = false
	session.lastPush = now
	Net.ev("State"):FireClient(player, EconomyService.snapshot(player, profile))
end

function EconomyService.handleGetState(player: Player): Snapshot?
	if not stateLimiter:allow(player.UserId, "GetState") then
		return nil
	end
	local profile = DataService.get(player)
	if profile == nil then
		return nil
	end
	return EconomyService.snapshot(player, profile)
end

-- ---------------------------------------------------------------- Barrier and prompts

local function addPrompt(parent: Instance, object: string, action: string, key: Enum.KeyCode): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenPrompt"
	prompt.ObjectText = object
	prompt.ActionText = action
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = key
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.Parent = parent
	CollectionService:AddTag(prompt, "OwnerOnly")
	return prompt
end

local function attachBarrier(plot: Model, barrier: Instance)
	local sign = barrier:FindFirstChild("BarrierSign", true)
	if sign == nil then
		return
	end
	-- The sign shows the unlock star and price (spec 5.1); skipped silently if the label is missing.
	local priceLabel = sign:FindFirstChild("Price", true)
	if priceLabel and priceLabel:IsA("TextLabel") then
		priceLabel.Text = `★{Config.PIZZERIA.stars} · ${Config.PIZZERIA.price}`
	end
	local prompt = addPrompt(sign, "Grand Opening", "Open pizzeria", Enum.KeyCode.E)
	barrierPrompts[plot] = prompt
	prompt.Triggered:Connect(function(who: Player)
		if not PlotService.owns(who, sign) then
			return -- not this plot's owner (an exploiter firing the prompt remotely)
		end
		EconomyService.buyPizzeria(who)
	end)
end

-- Barrier present = the pizzeria is closed. Idempotent; a fresh clone comes back for the next
-- owner of a plot because the pristine copy is kept from startup.
function EconomyService.ensureBarrier(plot: Model, present: boolean)
	local existing = plot:FindFirstChild("Barrier")
	if present then
		if existing == nil then
			local template: Instance? = barrierTemplates[plot]
			if template == nil then
				return
			end
			local barrier = template:Clone()
			barrier.Parent = plot
			attachBarrier(plot, barrier)
		end
	elseif existing ~= nil then
		barrierPrompts[plot] = nil
		existing:Destroy()
	end
end

local function refreshPrompts(player: Player, profile: Profile)
	local handle = PlotService.get(player)
	local session = sessions[player]
	if handle == nil or session == nil or profile.pizzeria then
		return
	end
	local prompt: ProximityPrompt? = barrierPrompts[handle.model]
	if prompt == nil then
		return
	end
	local text = EconomyService.barrierText(profile)
	if text ~= session.barrierText then
		session.barrierText = text
		prompt.ActionText = text
	end
end

-- ---------------------------------------------------------------- remotes

function EconomyService.buyPizzeria(player: Player): Result
	if not limiter:allow(player.UserId, "BuyPizzeria") then
		return { ok = false, reason = "Slow down" }
	end
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = "Not ready" }
	end
	local ok, reason = EconomyService.checkoutPizzeria(profile)
	if not ok then
		return refuse(player, reason or "Can't open the pizzeria")
	end
	EconomyService.ensureBarrier(handle.model, false)
	toast(player, "Your pizzeria is open! The stage is yours.")
	markDirty(player)
	GoalService.notify(player, "pizzeria_opened")
	return { ok = true }
end

function EconomyService.upgradeFuse(player: Player): Result
	if not limiter:allow(player.UserId, "UpgradeFuse") then
		return { ok = false, reason = "Slow down" }
	end
	local profile = DataService.get(player)
	if profile == nil or PlotService.get(player) == nil then
		return { ok = false, reason = "Not ready" }
	end
	local ok, reason = EconomyService.checkoutFuse(profile)
	if not ok then
		return refuse(player, reason or "Can't upgrade")
	end
	toast(player, `Fuse box upgraded: {Economy.fuseCapacity(profile.fuseLevel)}W`)
	markDirty(player)
	return { ok = true }
end

-- ---------------------------------------------------------------- tick and join

local function tick(player: Player)
	local profile = DataService.get(player)
	local session = sessions[player]
	if profile == nil or session == nil or not session.joined then
		return
	end
	local isNight = EconomyService.isNight()
	local rate = EconomyService.rateOf(profile.bots, isNight, EconomyService.world.isWandering, false)
	local whole, fraction =
		EconomyService.accumulate(session.fraction, rate * Config.INCOME_TICK_SECONDS / 60)
	session.fraction = fraction
	profile.lastRate = EconomyService.rateOf(profile.bots, false, nil, false)
	if whole > 0 then
		EconomyService.credit(player, whole, true)
		Net.ev("Fx"):FireClient(player, { kind = "income", amount = whole })
	end
	refreshPrompts(player, profile)
	session.dirty = true
end

EconomyService.tick = tick

-- Called by Main after the player's plot, crates and bots are in place. Reads the offline
-- payout from `lastOnline` before anything can overwrite it (saves stamp it).
function EconomyService.join(player: Player)
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return -- gone already: a session made now would never be cleaned up
	end
	local session = sessionOf(player)
	if session.joined then
		return
	end
	session.joined = true

	local now = EconomyService.world.time()
	local cash, away = EconomyService.offlinePayout(profile.lastOnline, profile.lastRate, now)
	if cash > 0 then
		EconomyService.credit(player, cash, true)
		task.delay(AWAY_DELAY_SECONDS, function()
			if DataService.get(player) ~= nil then
				Net.ev("Away"):FireClient(player, { seconds = away, cash = cash })
			end
		end)
	end

	EconomyService.checkStars(player, profile) -- a saved lifetime may already be past a threshold
	EconomyService.ensureBarrier(handle.model, not profile.pizzeria)
	PlotService.updateSign(player, profile.stars, #profile.bots)
	EconomyService.refreshPlates(player)
	refreshPrompts(player, profile)
	GoalService.sync(player)
	markDirty(player)
end

local function onBotsChanged(player: Player)
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	EconomyService.refreshPlates(player)
	PlotService.updateSign(player, profile.stars, #profile.bots)
	markDirty(player)
end

local function flush(now: number)
	for player, session in sessions do
		if session.dirty and session.joined and now - session.lastPush >= PUSH_INTERVAL then
			-- one player's failure must never stop State for everyone else
			session.lastPush = now
			xpcall(push, function(err: any)
				warn("[EconomyService] State push failed: " .. tostring(err))
			end, player, session, now)
		end
	end
end

local function pulse(now: number)
	local phase = EconomyService.phase()
	if phase ~= lastPhase then
		lastPhase = phase
		for player, session in sessions do
			if session.joined then
				xpcall(EconomyService.refreshPlates, function(err: any)
					warn("[EconomyService] nameplate refresh failed: " .. tostring(err))
				end, player)
				session.dirty = true
			end
		end
		for _, fn in phaseListeners do
			xpcall(fn, function(err: any)
				warn("[EconomyService] phase listener failed: " .. tostring(err))
			end, phase)
		end
	end
	flush(now)
end

EconomyService.pulse = pulse

-- One income tick for everyone; a throwing player is skipped (with a warning), never the rest.
function EconomyService.tickAll()
	for player in sessions do
		xpcall(tick, function(err: any)
			warn("[EconomyService] income tick failed: " .. tostring(err))
		end, player)
	end
end

function EconomyService.init() end

function EconomyService.start()
	cycleStart = EconomyService.world.now()
	ReplicatedStorage:SetAttribute("CycleStart", cycleStart)
	lastPhase = EconomyService.phase()

	for _, plot in PlotService.allPlots() do
		local barrier = plot:FindFirstChild("Barrier")
		if barrier then
			barrierTemplates[plot] = barrier:Clone() -- pristine, prompt-free copy for the next owner
			attachBarrier(plot, barrier)
		end
		local fuse = plot:FindFirstChild("FuseBox", true)
		if fuse then
			local prompt = addPrompt(fuse, "Fuse box", "Fuse box", Enum.KeyCode.E)
			prompt:SetAttribute("OpenUI", "FuseBox")
		end
	end

	Net.fn("UpgradeFuse").OnServerInvoke = function(player: Player, _arg: unknown): any
		return EconomyService.upgradeFuse(player)
	end
	Net.fn("GetState").OnServerInvoke = function(player: Player, _arg: unknown): any
		return EconomyService.handleGetState(player)
	end

	PlotService.onRelease(function(handle: PlotService.PlotHandle)
		EconomyService.ensureBarrier(handle.model, true) -- the next owner starts behind the Barrier
	end)
	BotService.onChange(onBotsChanged)
	BotService.onBuilt(function(_player: Player, bot: Bot, model: Model)
		setPlate(bot, model, EconomyService.isNight())
	end)
	CarryService.onChanged(markDirty)
	GoalService.onChange(markDirty)
	DataService.onRelease(function(player: Player, profile: Profile)
		profile.lastRate = EconomyService.rateOf(profile.bots, false, nil, false)
		sessions[player] = nil
		limiter:forget(player.UserId)
		stateLimiter:forget(player.UserId)
	end)

	task.spawn(function()
		while true do
			task.wait(PUSH_INTERVAL)
			pulse(os.clock())
		end
	end)
	task.spawn(function()
		while true do
			task.wait(Config.INCOME_TICK_SECONDS)
			EconomyService.tickAll()
		end
	end)
end

return EconomyService
