--!strict
-- The Computer shop: BuyPart and SellPart remotes. The client sends a part id and nothing else;
-- prices, stars and balances all come from the server's catalog and profile.
local Shared = game:GetService("ReplicatedStorage").Shared
local CollectionService = game:GetService("CollectionService")
local BotRules = require(Shared.BotRules)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local DeliveryService = require(script.Parent.DeliveryService)
local GoalService = require(script.Parent.GoalService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
export type Result = { ok: boolean, reason: string? }

local ShopService = {}

local limiter = Validate.RateLimiter.new(5, 5)

local COSTUME_KINDS: { [string]: boolean } = { Head = true, Body = true, Arm = true, Leg = true, Prop = true }

-- Pure purchase rule: checks stars and cash, deducts, and queues one crate entry. The profile is
-- untouched on refusal.
function ShopService.checkout(profile: Profile, partId: string): (boolean, string?)
	local def = PartCatalog.get(partId)
	if def == nil then
		return false, "Unknown part"
	end
	if profile.stars < def.stars then
		return false, `Needs ★{def.stars}`
	end
	if profile.cash < def.price then
		return false, "Not enough cash"
	end
	profile.cash -= def.price
	table.insert(profile.crates, partId)
	return true, nil
end

-- True when the profile owns at least one bot whose parts pass BotRules.checkBoot.
function ShopService.hasWorkingBot(profile: Profile): boolean
	for _, bot in profile.bots do
		local bootable = BotRules.checkBoot(bot.parts)
		if bootable then
			return true
		end
	end
	return false
end

-- Pure sell rule: one part from the inventory for its sell price (whole dollars). Refused until the
-- player owns a working bot, so the free starter kit can't be sold into a soft-lock.
function ShopService.sell(profile: Profile, partId: string): (boolean, string?)
	if not ShopService.hasWorkingBot(profile) then
		return false, "Build a working bot before selling parts"
	end
	if not ProfileSchema.removePart(profile, partId) then
		return false, "You don't have that part"
	end
	profile.cash += math.floor(Economy.sellPrice(partId))
	return true, nil
end

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

local function refuse(player: Player, reason: string, silent: boolean?): Result
	if not silent then
		toast(player, reason)
	end
	return { ok = false, reason = reason }
end

function ShopService.handleBuy(player: Player, arg: unknown): Result
	if not limiter:allow(player.UserId, "BuyPart") then
		return { ok = false, reason = "Slow down" }
	end
	local partId = Validate.partId(arg)
	if partId == nil then
		return { ok = false, reason = "Unknown part" }
	end
	local profile = DataService.get(player)
	if profile == nil or PlotService.get(player) == nil or not DeliveryService.accepting(player) then
		return { ok = false, reason = "Not ready" }
	end
	local ok, reason = ShopService.checkout(profile, partId)
	if not ok then
		return refuse(player, reason or "Can't buy that")
	end
	DeliveryService.enqueue(player, partId)
	local def = PartCatalog.get(partId)
	if def and COSTUME_KINDS[def.kind] then
		GoalService.notify(player, "bought", partId)
	end
	return { ok = true }
end

function ShopService.handleSell(player: Player, arg: unknown): Result
	if not limiter:allow(player.UserId, "SellPart") then
		return { ok = false, reason = "Slow down" }
	end
	local partId = Validate.partId(arg)
	if partId == nil then
		return { ok = false, reason = "Unknown part" }
	end
	local profile = DataService.get(player)
	if profile == nil or PlotService.get(player) == nil then
		return { ok = false, reason = "Not ready" }
	end
	local ok, reason = ShopService.sell(profile, partId)
	if not ok then
		return refuse(player, reason or "Can't sell that")
	end
	return { ok = true }
end

local function addPrompt(parent: Instance, objectText: string, actionText: string, screen: string)
	if parent:FindFirstChild("OpenPrompt") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenPrompt"
	prompt.ObjectText = objectText
	prompt.ActionText = actionText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("OpenUI", screen)
	prompt.Parent = parent
	CollectionService:AddTag(prompt, "OwnerOnly")
end

function ShopService.init() end

function ShopService.start()
	Net.fn("BuyPart").OnServerInvoke = function(player: Player, arg: unknown): any
		return ShopService.handleBuy(player, arg)
	end
	Net.fn("SellPart").OnServerInvoke = function(player: Player, arg: unknown): any
		return ShopService.handleSell(player, arg)
	end
	DataService.onRelease(function(player: Player, _profile: Profile)
		limiter:forget(player.UserId)
	end)
	-- R6: the shop owns the Computer and Shelf prompts. Both only open client UI; every action
	-- they lead to is a remote that checks the caller's own plot and profile.
	for _, plot in PlotService.allPlots() do
		local computer = plot:FindFirstChild("Computer", true)
		if computer then
			addPrompt(computer, "Computer", "Shop", "Shop")
		end
		local shelf = plot:FindFirstChild("Shelf", true)
		if shelf then
			addPrompt(shelf, "Parts shelf", "Shelf", "Shelf")
		end
	end
end

return ShopService
