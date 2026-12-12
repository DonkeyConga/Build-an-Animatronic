--!strict
-- Bot records and their models. The profile's `bots` list is the truth (spot "Stand" = on the
-- build stand, Pad1-4 / Stage1-3 = deployed); this module keeps one Model per record in the
-- owner's plot, moves it between the stand and the spots, and answers the circuit question.
-- Editing rules live in BuildService; this module never lets two bots share a spot.
local CollectionService = game:GetService("CollectionService")
local Shared = game:GetService("ReplicatedStorage").Shared
local BotRules = require(Shared.BotRules)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local BotModel = require(script.Parent.Parent.Visuals.BotModel)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Bot = ProfileSchema.Bot
export type Result = { ok: boolean, reason: string? }

local BotService = {}

local MOVE_SECONDS = 0.8
local TWEEN_SERVICE = "TweenService"
local STAND = "Stand"
local FIRST_FREE: { string } = { "Stand", "Pad1", "Pad2", "Pad3", "Pad4", "Stage1", "Stage2", "Stage3" }

-- Bring back rebuilds a model (~50 instances): about 2/s, burst 3.
local limiter = Validate.RateLimiter.new(2, 3)
local models: { [string]: Model } = {}
local owned: { [Player]: { [string]: boolean } } = {}
local cancelMoves: { [string]: () -> () } = {}
local builtListeners: { (Player, Bot, Model) -> () } = {}
local deletedListeners: { (Player, string) -> () } = {}
local changeListeners: { (Player) -> () } = {}
local bringBackPrompts: { [string]: ProximityPrompt } = {}
-- Set by NightService: a wandering bot must be reset before it can be moved (R28 note, Task 13).
local wanderGuard: ((string) -> boolean)? = nil

-- ---------------------------------------------------------------- pure rules

function BotService.standBot(profile: Profile): Bot?
	for _, bot in profile.bots do
		if bot.spot == STAND then
			return bot
		end
	end
	return nil
end

function BotService.findBot(profile: Profile, botId: unknown): Bot?
	if type(botId) ~= "string" then
		return nil
	end
	for _, bot in profile.bots do
		if bot.id == botId then
			return bot
		end
	end
	return nil
end

-- Watts drawn by every powered bot (stand and deployed).
function BotService.circuitOf(bots: { Bot }): number
	local total = 0
	for _, bot in bots do
		if bot.powered then
			total += BotRules.powerDraw(bot.parts)
		end
	end
	return total
end

-- Can the stand bot go to `spot` right now? Pure: reads the profile only.
function BotService.canDeploy(profile: Profile, spot: string): (boolean, string?)
	if Validate.spot(spot) == nil then
		return false, "Unknown spot"
	end
	local bot = BotService.standBot(profile)
	if bot == nil then
		return false, "Nothing on the stand"
	end
	if not bot.powered then
		return false, "Power it on first"
	end
	if string.sub(spot, 1, 5) == "Stage" and not profile.pizzeria then
		return false, "Open your pizzeria first"
	end
	for _, other in profile.bots do
		if other ~= bot and other.spot == spot then
			return false, "That spot is taken"
		end
	end
	return true, nil
end

-- Makes every record's spot valid and unique (stored data may be damaged: duplicates, a stage
-- spot without a pizzeria). The first record keeps a contested spot; the rest move to the
-- first free place. Returns how many records could not be placed (they keep their old spot).
function BotService.resolveSpots(bots: { Bot }, pizzeria: boolean): number
	local taken: { [string]: boolean } = {}
	local function usable(spot: string): boolean
		return spot == STAND or (Validate.spot(spot) ~= nil and (pizzeria or string.sub(spot, 1, 5) ~= "Stage"))
	end
	local pending: { Bot } = {}
	for _, bot in bots do
		if usable(bot.spot) and not taken[bot.spot] then
			taken[bot.spot] = true
		else
			table.insert(pending, bot)
		end
	end
	local unplaced = 0
	for _, bot in pending do
		local placed = false
		for _, spot in FIRST_FREE do
			if usable(spot) and not taken[spot] then
				taken[spot] = true
				bot.spot = spot
				placed = true
				break
			end
		end
		if not placed then
			unplaced += 1
		end
	end
	return unplaced
end

-- Powered flags must be believable after a load: a powered bot needs a bootable build, and the
-- powered bots together must fit the fuse box. Anything else is switched off.
function BotService.settlePower(profile: Profile)
	local capacity = Economy.fuseCapacity(profile.fuseLevel)
	local drawn = 0
	for _, bot in profile.bots do
		if bot.powered then
			local ok = BotRules.checkBoot(bot.parts)
			local draw = BotRules.powerDraw(bot.parts)
			if ok and drawn + draw <= capacity then
				drawn += draw
			else
				bot.powered = false
			end
		end
	end
end

-- ---------------------------------------------------------------- world helpers

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

function BotService.notify(player: Player, event: string, data: any?)
	local ok, err = pcall(function()
		local GoalService = require(script.Parent.GoalService)
		GoalService.notify(player, event, data)
	end)
	if not ok then
		warn("[BotService] goal notify failed: " .. tostring(err))
	end
end

function BotService.onBuilt(fn: (Player, Bot, Model) -> ())
	table.insert(builtListeners, fn)
end

-- Runs after a bot record is deleted (frame removed), so services can drop per-bot state.
function BotService.onDeleted(fn: (Player, string) -> ())
	table.insert(deletedListeners, fn)
end

function BotService.setWanderGuard(fn: ((string) -> boolean)?)
	wanderGuard = fn
end

-- Shows or hides a deployed bot's "Bring back" prompt (hidden while it wanders). Never touches Enabled.
function BotService.setBringBackActive(botId: string, active: boolean)
	local prompt = bringBackPrompts[botId]
	if prompt then
		prompt:SetAttribute("Active", if active then nil else false)
	end
end

function BotService.onChange(fn: (Player) -> ())
	table.insert(changeListeners, fn)
end

local function fireChange(player: Player)
	for _, fn in changeListeners do
		xpcall(fn, function(err: any)
			warn("[BotService] change listener failed: " .. tostring(err))
		end, player)
	end
end

local function attachmentCFrame(plot: Model, partName: string, attachmentName: string): CFrame?
	local part = plot:FindFirstChild(partName, true)
	local attachment = part and part:FindFirstChild(attachmentName)
	if attachment and attachment:IsA("Attachment") then
		local cf = attachment.WorldCFrame
		return CFrame.lookAt(cf.Position, cf.Position + cf.LookVector)
	end
	return nil
end

-- The three places this module touches the engine's spatial API. Specs replace them (Lune has
-- no PivotTo or WorldCFrame); production code never does.
BotService.world = {
	-- Where a bot standing on `spot` belongs (the stand or a pad/stage marker), or nil.
	locate = function(plot: Model, spot: string): CFrame?
		if spot == STAND then
			return attachmentCFrame(plot, "BuildStand", "StandPoint")
		end
		return attachmentCFrame(plot, spot, "SpotPoint")
	end,
	place = function(model: Model, cf: CFrame)
		model:PivotTo(cf)
	end,
	pose = function(model: Model): CFrame
		return model:GetPivot()
	end,
}

local function locationOf(plot: Model, spot: string): CFrame?
	return BotService.world.locate(plot, spot)
end

local function botsFolder(plot: Model): Instance
	local found = plot:FindFirstChild("Bots")
	if found then
		return found
	end
	local folder = Instance.new("Folder")
	folder.Name = "Bots"
	folder.Parent = plot
	return folder
end

local function stopMove(botId: string)
	local cancel = cancelMoves[botId]
	if cancel then
		cancelMoves[botId] = nil
		cancel()
	end
end

local function destroyModel(botId: string)
	stopMove(botId)
	bringBackPrompts[botId] = nil
	local model = models[botId]
	if model then
		models[botId] = nil
		model:Destroy()
	end
end

-- Eases the model to `target`. Server tweens replicate per step, so this is short and rare
-- (one deploy or bring-back); if tweening is unavailable the model simply snaps.
local function moveModel(botId: string, model: Model, target: CFrame)
	stopMove(botId)
	local ok = pcall(function()
		local TweenService = game:GetService(TWEEN_SERVICE)
		local value = Instance.new("CFrameValue")
		value.Value = BotService.world.pose(model)
		local changed = value.Changed:Connect(function(cf: CFrame)
			if model.Parent ~= nil then
				BotService.world.place(model, cf)
			end
		end)
		local tween = TweenService:Create(
			value,
			TweenInfo.new(MOVE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ Value = target }
		)
		local finished = false
		local function finish()
			if finished then
				return
			end
			finished = true
			changed:Disconnect()
			value:Destroy()
		end
		tween.Completed:Once(function()
			if model.Parent ~= nil then
				BotService.world.place(model, target)
			end
			finish()
			cancelMoves[botId] = nil
		end)
		cancelMoves[botId] = function()
			tween:Cancel()
			finish()
		end
		tween:Play()
	end)
	if not ok then
		cancelMoves[botId] = nil
		BotService.world.place(model, target)
	end
end

local function addBringBack(_player: Player, bot: Bot, model: Model)
	local anchor = model:FindFirstChild("Torso") or model.PrimaryPart
	if anchor == nil or not anchor:IsA("BasePart") then
		return
	end
	local botId = bot.id
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "BringBackPrompt"
	prompt.ObjectText = "Bot"
	prompt.ActionText = "Bring back"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor
	CollectionService:AddTag(prompt, "OwnerOnly")
	bringBackPrompts[botId] = prompt
	prompt.Triggered:Connect(function(who: Player)
		if not limiter:allow(who.UserId, "BringBack") then
			return
		end
		if not PlotService.owns(who, anchor) then
			return -- someone else's bot (an exploiter firing the prompt remotely)
		end
		local result = BotService.retrieve(who, botId)
		if not result.ok and result.reason then
			toast(who, result.reason)
		end
	end)
end

-- Replaces the record's model with a fresh build (destroying the old one and every connection
-- on it). `at` overrides the starting pose (used so a deploy can ease from the old spot).
local function buildModel(player: Player, bot: Bot, at: CFrame?)
	destroyModel(bot.id)
	local handle = PlotService.get(player)
	if handle == nil then
		return
	end
	local ok, model = pcall(BotModel.build, bot, nil)
	if not ok then
		warn("[BotService] could not build bot model: " .. tostring(model))
		return
	end
	local pose = at or locationOf(handle.model, bot.spot) or BotService.world.pose(handle.model)
	model:SetAttribute("OwnerUserId", player.UserId)
	BotService.world.place(model, pose)
	model.Parent = botsFolder(handle.model)
	models[bot.id] = model
	local mine = owned[player]
	if mine == nil then
		mine = {}
		owned[player] = mine
	end
	mine[bot.id] = true
	if bot.spot ~= STAND then
		addBringBack(player, bot, model)
	end
	for _, fn in builtListeners do
		xpcall(fn, function(err: any)
			warn("[BotService] build listener failed: " .. tostring(err))
		end, player, bot, model)
	end
end

-- ---------------------------------------------------------------- public API

function BotService.modelFor(botId: string): Model?
	return models[botId]
end

function BotService.circuitDraw(player: Player): number
	local profile = DataService.get(player)
	if profile == nil then
		return 0
	end
	return BotService.circuitOf(profile.bots)
end

-- Tells listeners a bot changed in a way that does not rebuild it (power, name).
function BotService.touch(player: Player)
	fireChange(player)
end

-- Rebuilds one bot's model in place (after an install, removal or power change).
function BotService.rebuild(player: Player, bot: Bot)
	buildModel(player, bot, nil)
	fireChange(player)
end

-- Removes a record and its model (the frame came off). Returns false if it is not in the profile.
function BotService.delete(player: Player, bot: Bot): boolean
	local profile = DataService.get(player)
	if profile == nil then
		return false
	end
	local index = table.find(profile.bots, bot)
	if index == nil then
		return false
	end
	table.remove(profile.bots, index)
	destroyModel(bot.id)
	local mine = owned[player]
	if mine then
		mine[bot.id] = nil
	end
	for _, fn in deletedListeners do
		xpcall(fn, function(err: any)
			warn("[BotService] delete listener failed: " .. tostring(err))
		end, player, bot.id)
	end
	PlotService.updateSign(player, profile.stars, #profile.bots)
	fireChange(player)
	return true
end

-- Adds a freshly created record (a frame went onto an empty stand) and builds its model.
function BotService.add(player: Player, bot: Bot)
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	table.insert(profile.bots, bot)
	buildModel(player, bot, nil)
	PlotService.updateSign(player, profile.stars, #profile.bots)
	fireChange(player)
end

function BotService.spawnAll(player: Player)
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return
	end
	BotService.despawnAll(player)
	local unplaced = BotService.resolveSpots(profile.bots, profile.pizzeria)
	if unplaced > 0 then
		warn(`[BotService] {unplaced} bot(s) for {player.Name} have no free spot`)
	end
	BotService.settlePower(profile)
	for _, bot in profile.bots do
		buildModel(player, bot, nil)
	end
	PlotService.updateSign(player, profile.stars, #profile.bots)
	fireChange(player)
end

-- Stage only with a pizzeria, only a free spot, only a powered stand bot. Saved at once.
function BotService.deploy(player: Player, spotArg: unknown): Result
	local spot = Validate.spot(spotArg)
	if spot == nil then
		return { ok = false, reason = "Unknown spot" }
	end
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = "Not ready" }
	end
	local ok, reason = BotService.canDeploy(profile, spot)
	if not ok then
		return { ok = false, reason = reason }
	end
	local target = locationOf(handle.model, spot)
	if target == nil then
		return { ok = false, reason = "That spot isn't available" }
	end
	local bot = BotService.standBot(profile) :: Bot
	local old = models[bot.id]
	local from = if old then BotService.world.pose(old) else nil
	bot.spot = spot
	buildModel(player, bot, from)
	local model = models[bot.id]
	if model then
		moveModel(bot.id, model, target)
	end
	fireChange(player)
	BotService.notify(player, "deployed", spot)
	return { ok = true }
end

-- Back to the stand; the stand must be empty. Powered and plugged state is kept.
function BotService.retrieve(player: Player, botId: unknown): Result
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = "Not ready" }
	end
	local bot = BotService.findBot(profile, botId)
	if bot == nil then
		return { ok = false, reason = "Bot not found" }
	end
	if bot.spot == STAND then
		return { ok = false, reason = "It's already on the stand" }
	end
	if wanderGuard ~= nil and wanderGuard(bot.id) then
		return { ok = false, reason = "It's wandering: reset it first" }
	end
	if BotService.standBot(profile) ~= nil then
		return { ok = false, reason = "The stand is busy: bring that bot off first" }
	end
	local target = locationOf(handle.model, STAND)
	if target == nil then
		return { ok = false, reason = "The stand isn't available" }
	end
	local old = models[bot.id]
	local from = if old then BotService.world.pose(old) else nil
	bot.spot = STAND
	buildModel(player, bot, from)
	local model = models[bot.id]
	if model then
		moveModel(bot.id, model, target)
	end
	fireChange(player)
	return { ok = true }
end

-- Leave teardown: models gone, moves cancelled. The records stay in the profile (they are saved).
-- Never yields and is safe to call twice.
function BotService.despawnAll(player: Player)
	local mine = owned[player]
	owned[player] = nil
	if mine then
		for botId in mine do
			destroyModel(botId)
		end
	end
end

function BotService.init() end

function BotService.start()
	DataService.onRelease(function(player: Player, _profile: Profile)
		BotService.despawnAll(player)
		limiter:forget(player.UserId)
	end)
end

return BotService
