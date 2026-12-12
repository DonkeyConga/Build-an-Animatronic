--!strict
-- Visiting (spec 5.7): during the day a visitor can Applaud at a pizzeria stage. The owner is
-- paid 30 seconds of stage income, the visitor a small tip, with a 60 s cooldown per
-- (visitor, plot owner). Every rule is re-checked on the server; the prompt state is cosmetic.
local CollectionService = game:GetService("CollectionService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local BotService = require(script.Parent.BotService)
local EconomyService = require(script.Parent.EconomyService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
export type Result = { ok: boolean, reason: string? }

export type Context = {
	visitorIsOwner: boolean,
	ownerPresent: boolean,
	isDay: boolean,
	stageRate: number,
	lastApplause: number?,
	now: number,
}

local VisitService = {}

local limiter = Validate.RateLimiter.new(2, 3)
-- cooldowns[visitorUserId][ownerUserId] = clock of the last applause. Kept across leave/rejoin
-- (a rejoin must not reset it); entries older than the cooldown are pruned in applaud.
local cooldowns: { [number]: { [number]: number } } = {}
local spotPrompts: { [Model]: { [string]: ProximityPrompt } } = {}

-- The engine clock; specs replace it.
VisitService.clock = os.clock

-- Pure rule: can this applause go through? Returns false and a plain-string reason otherwise.
function VisitService.canApplaud(ctx: Context): (boolean, string?)
	if not ctx.ownerPresent then
		return false, "Nobody is performing here"
	end
	if ctx.visitorIsOwner then
		return false, "You can't applaud your own stage"
	end
	if not ctx.isDay then
		return false, "The show is closed at night"
	end
	if ctx.stageRate <= 0 then
		return false, "Nobody is performing on that stage"
	end
	local last = ctx.lastApplause
	if last ~= nil then
		local wait = Config.APPLAUSE_COOLDOWN_SECONDS - (ctx.now - last)
		if wait > 0 then
			return false, `Applause is cooling down ({math.ceil(wait)}s)`
		end
	end
	return true, nil
end

-- Drops cooldown entries that have expired, so memory stays bounded by recent applause.
function VisitService.prune(now: number)
	for visitorId, owners in cooldowns do
		for ownerId, last in owners do
			if now - last >= Config.APPLAUSE_COOLDOWN_SECONDS then
				owners[ownerId] = nil
			end
		end
		if next(owners) == nil then
			cooldowns[visitorId] = nil
		end
	end
end

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

local function refuse(player: Player, reason: string): Result
	toast(player, reason)
	return { ok = false, reason = reason }
end

-- `where` is the stage marker (any instance in the plot) the visitor used; the owner is found from it.
function VisitService.applaud(visitor: Player, where: Instance): Result
	if not limiter:allow(visitor.UserId, "Applaud") then
		return { ok = false, reason = "Slow down" }
	end
	local owner = PlotService.ownerOf(where)
	local visitorProfile = DataService.get(visitor)
	if visitorProfile == nil then
		return { ok = false, reason = "Not ready" }
	end
	local ownerProfile: Profile? = if owner then DataService.get(owner) else nil
	if owner == nil or ownerProfile == nil then
		return refuse(visitor, "Nobody is performing here")
	end
	local handle = PlotService.get(owner)
	if handle == nil then
		return refuse(visitor, "Nobody is performing here")
	end
	local now = VisitService.clock()
	VisitService.prune(now)
	local mine = cooldowns[visitor.UserId]
	local isDay = not EconomyService.isNight()
	local stageRate = EconomyService.stageRate(owner)
	local ok, reason = VisitService.canApplaud({
		visitorIsOwner = owner == visitor,
		ownerPresent = true,
		isDay = isDay,
		stageRate = stageRate,
		lastApplause = if mine then mine[owner.UserId] else nil,
		now = now,
	})
	if not ok then
		return refuse(visitor, reason or "Can't applaud")
	end
	local ownerPay, tip = Economy.applause(stageRate, visitorProfile.stars)
	if mine == nil then
		mine = {}
		cooldowns[visitor.UserId] = mine
	end
	mine[owner.UserId] = now
	if ownerPay >= 1 then
		EconomyService.credit(owner, ownerPay, true)
		toast(owner, `{visitor.DisplayName} applauded your stage: +${ownerPay}`)
		-- The owner alone sees the amount pop up (everyone else gets the plain applause effect below).
		Net.ev("Fx"):FireClient(owner, { kind = "applause", plot = handle.index, amount = ownerPay })
	end
	-- A tip is pocket money, not earnings: it never counts toward stars.
	EconomyService.credit(visitor, tip, false)
	toast(visitor, `Applause! You got a ${tip} tip`)
	Net.ev("Fx"):FireAllClients({ kind = "applause", plot = handle.index })
	return { ok = true }
end

-- A stage prompt is active by day while its spot holds a powered bot (R25: Active, never Enabled).
function VisitService.refreshPlot(plot: Model)
	local prompts = spotPrompts[plot]
	if prompts == nil then
		return
	end
	local owner = PlotService.ownerOf(plot)
	local profile = if owner then DataService.get(owner) else nil
	local day = not EconomyService.isNight()
	for spot, prompt in prompts do
		local staffed = false
		if profile then
			for _, bot in profile.bots do
				if bot.spot == spot and bot.powered then
					staffed = true
					break
				end
			end
		end
		local active = day and staffed
		if prompt:GetAttribute("Active") ~= active then
			prompt:SetAttribute("Active", active)
		end
	end
end

local function refreshAll()
	for plot in spotPrompts do
		VisitService.refreshPlot(plot)
	end
end

function VisitService.init() end

function VisitService.start()
	for _, plot in PlotService.allPlots() do
		local prompts: { [string]: ProximityPrompt } = {}
		for n = 1, Config.STAGE_SPOT_COUNT do
			local spot = "Stage" .. n
			local marker = plot:FindFirstChild(spot, true)
			if marker then
				local prompt = Instance.new("ProximityPrompt")
				prompt.Name = "ApplaudPrompt"
				prompt.ObjectText = "Stage"
				prompt.ActionText = "Applaud"
				prompt.HoldDuration = 0
				prompt.MaxActivationDistance = 14
				prompt.RequiresLineOfSight = false
				prompt.KeyboardKeyCode = Enum.KeyCode.E
				prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
				prompt:SetAttribute("Active", false)
				prompt.Parent = marker
				CollectionService:AddTag(prompt, "VisitorOnly")
				prompts[spot] = prompt
				prompt.Triggered:Connect(function(who: Player)
					VisitService.applaud(who, marker)
				end)
			end
		end
		spotPrompts[plot] = prompts
	end
	BotService.onChange(function(owner: Player)
		local handle = PlotService.get(owner)
		if handle then
			VisitService.refreshPlot(handle.model)
		end
	end)
	EconomyService.onPhase(refreshAll)
	PlotService.onRelease(function(handle: PlotService.PlotHandle)
		VisitService.refreshPlot(handle.model)
	end)
	DataService.onRelease(function(player: Player, _profile: Profile)
		-- the cooldown deliberately survives leaving: rejoining must not reset it
		limiter:forget(player.UserId)
	end)
	refreshAll()
end

return VisitService
