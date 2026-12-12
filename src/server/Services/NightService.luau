--!strict
-- Night: lights flicker, bots wander, you reset them. This module does NOT own the clock
-- (R31): EconomyService.start stamps ReplicatedStorage.CycleStart and fires onPhase; here we
-- only mirror it into Lighting.ClockTime and the Phase/PhaseLeft attributes, once a second.
--
-- Wandering is transient: it lives only in this module's tables and on the bot's model
-- (Wandering/LastMove attributes). Nothing about it is written to the profile, so a player who
-- leaves at night returns to bots at home. The one thing that is saved is `glitched`, set at
-- dawn for the bots still wandering and cleared at the next dawn (or by a paid Reboot).
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local BotRules = require(Shared.BotRules)
local Config = require(Shared.Config)
local DayNight = require(Shared.DayNight)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local BotModel = require(script.Parent.Parent.Visuals.BotModel)
local BotService = require(script.Parent.BotService)
local EconomyService = require(script.Parent.EconomyService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Bot = ProfileSchema.Bot
export type Result = { ok: boolean, reason: string? }
export type Rng = { NextNumber: (any, number?, number?) -> number }
export type Waypoint = { key: any, position: Vector3, pizzeria: boolean }

type Wanderer = {
	botId: string,
	player: Player,
	plot: Model,
	model: Model,
	waypoint: Waypoint?,
	nextMove: number,
	cancel: (() -> ())?,
	prompt: ProximityPrompt?,
}

local NightService = {}

local WANDER_EYES = 2 -- Config.EYE_COLORS index used for wandering eyes
local MIN_MOVE_GAP = 25
local MAX_MOVE_GAP = 40
local WALK_SPEED = 8 -- studs per second
local MIN_WALK = 1.5
local MAX_WALK = 6
local RESET_SECONDS = 0.8

local limiter = Validate.RateLimiter.new(2, 4)
local wandering: { [string]: Wanderer } = {}
local byPlayer: { [Player]: { [string]: boolean } } = {}
local occupied: { [Model]: { [any]: string } } = {}
local rebootPrompts: { [string]: ProximityPrompt } = {}
local floorCache: { [Model]: Instance } = {} -- plot -> its PizzeriaFloor (a recursive search)
local inNight = false
local lastPhase = ""
local lastLeft = -1

NightService.rng = nil :: Rng? -- created in start(); specs inject a scripted one

-- Everything that touches the engine's clock, lighting, tweens and the plot's markers. Specs
-- replace these; production code never does.
NightService.world = {
	now = function(): number
		return Workspace:GetServerTimeNow()
	end,
	cycleStart = function(): number?
		local value = ReplicatedStorage:GetAttribute("CycleStart")
		if type(value) == "number" then
			return value
		end
		return nil
	end,
	setClock = function(hours: number)
		game:GetService("Lighting").ClockTime = hours
	end,
	setPhase = function(phase: string, left: number)
		ReplicatedStorage:SetAttribute("Phase", phase)
		ReplicatedStorage:SetAttribute("PhaseLeft", left)
	end,
	-- Every owner currently holding a plot.
	owners = function(): { Player }
		local out: { Player } = {}
		for _, plot in PlotService.allPlots() do
			local owner = PlotService.ownerOf(plot)
			if owner then
				table.insert(out, owner)
			end
		end
		return out
	end,
	-- The plot's waypoints, each flagged as inside the pizzeria floor or not.
	waypoints = function(plot: Model): { Waypoint }
		local out: { Waypoint } = {}
		local folder = plot:FindFirstChild("Waypoints")
		if folder == nil then
			return out
		end
		local floor: Instance? = floorCache[plot]
		if floor == nil then
			floor = plot:FindFirstChild("PizzeriaFloor", true)
			if floor ~= nil then
				floorCache[plot] = floor
			end
		end
		for _, child in folder:GetChildren() do
			if child:IsA("BasePart") then
				local part = child :: BasePart
				local center = part.CFrame.Position
				local top = center + Vector3.new(0, part.Size.Y / 2, 0)
				local inside = floor ~= nil
					and floor:IsA("BasePart")
					and NightService.insideFloor(center, (floor :: BasePart).CFrame, (floor :: BasePart).Size)
				table.insert(out, { key = part, position = top, pizzeria = inside })
			end
		end
		return out
	end,
	-- Eases a model to `target`; returns a function that stops the move.
	move = function(model: Model, target: CFrame, seconds: number): () -> ()
		local cancel: () -> () = function() end
		local ok = pcall(function()
			local TweenService = game:GetService("TweenService")
			local value = Instance.new("CFrameValue")
			value.Value = BotService.world.pose(model)
			local changed = value.Changed:Connect(function(cf: CFrame)
				if model.Parent ~= nil then
					BotService.world.place(model, cf)
				end
			end)
			local tween = TweenService:Create(
				value,
				TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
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
			tween.Completed:Once(function(state: Enum.PlaybackState)
				NightService.settleMove(state, model, target)
				finish()
			end)
			cancel = function()
				tween:Cancel()
				finish()
			end
			tween:Play()
		end)
		if not ok then
			BotService.world.place(model, target)
		end
		return cancel
	end,
}

-- ---------------------------------------------------------------- pure rules

-- A tween's Completed also fires when it is cancelled; only a real finish puts the model on
-- its target (a cancelled walk must leave the bot wherever dawn or Reset just sent it).
function NightService.settleMove(state: Enum.PlaybackState, model: Model, target: CFrame)
	if state == Enum.PlaybackState.Completed and model.Parent ~= nil then
		BotService.world.place(model, target)
	end
end

-- Is a world point inside the floor part's footprint (Y ignored)?
function NightService.insideFloor(point: Vector3, floorCf: CFrame, size: Vector3): boolean
	local local3 = floorCf:PointToObjectSpace(point)
	return math.abs(local3.X) <= size.X / 2 and math.abs(local3.Z) <= size.Z / 2
end

-- Which bots start wandering tonight: deployed and powered only, each rolls `chance`, at most
-- `cap` of them (a random surplus is dropped). Uses rng:NextNumber() only.
function NightService.pickWanderers(bots: { Bot }, rng: Rng, chance: number, cap: number): { Bot }
	local picked: { Bot } = {}
	for _, bot in bots do
		if bot.powered and bot.spot ~= "Stand" and rng:NextNumber() < chance then
			table.insert(picked, bot)
		end
	end
	while #picked > cap do
		local index = math.clamp(math.floor(rng:NextNumber() * #picked) + 1, 1, #picked)
		table.remove(picked, index)
	end
	return picked
end

-- Waypoints a wanderer may walk to: pizzeria points only once the pizzeria is open, and never
-- one another wanderer is standing on (`taken` maps waypoint key -> bot id).
function NightService.candidateWaypoints(
	list: { Waypoint },
	pizzeriaOpen: boolean,
	taken: { [any]: string }
): { Waypoint }
	local out: { Waypoint } = {}
	for _, wp in list do
		if (pizzeriaOpen or not wp.pizzeria) and taken[wp.key] == nil then
			table.insert(out, wp)
		end
	end
	return out
end

function NightService.pickWaypoint(candidates: { Waypoint }, rng: Rng): Waypoint?
	if #candidates == 0 then
		return nil
	end
	return candidates[math.clamp(math.floor(rng:NextNumber() * #candidates) + 1, 1, #candidates)]
end

-- Dawn on the profile alone: yesterday's glitch is cleared for every bot, then each bot that
-- is still wandering becomes glitched. Returns how many are glitched now.
function NightService.applyDawn(bots: { Bot }, isWandering: (string) -> boolean): number
	local count = 0
	for _, bot in bots do
		bot.glitched = isWandering(bot.id)
		if bot.glitched then
			count += 1
		end
	end
	return count
end

-- The Reboot fee: two minutes of this bot's normal (unglitched, daytime) STAGE income, wherever
-- it stands now, so bringing a bot back and putting it on a pad never makes a reboot cheaper.
function NightService.rebootFee(bot: Bot): number
	local rate = Economy.incomePerMinute(BotRules.showpower(bot.parts, false), "Stage", false)
	return math.max(0, Economy.rebootCost(rate))
end

function NightService.isWandering(botId: string): boolean
	return wandering[botId] ~= nil
end

function NightService.wandererCount(player: Player): number
	local count = 0
	local mine = byPlayer[player]
	if mine then
		for _ in mine do
			count += 1
		end
	end
	return count
end

-- ---------------------------------------------------------------- helpers

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

local function refuse(player: Player, reason: string): Result
	toast(player, reason)
	return { ok = false, reason = reason }
end

local function rngOrError(): Rng
	local rng = NightService.rng
	if rng == nil then
		error("NightService.rng is not set")
	end
	return rng
end

local function anchorOf(model: Model): BasePart?
	local anchor = model:FindFirstChild("Torso") or model.PrimaryPart
	if anchor ~= nil and anchor:IsA("BasePart") then
		return anchor :: BasePart
	end
	return nil
end

local function eyeRgb(bot: Bot?): { number }
	local index = if bot then bot.eyeColor else 1
	return Config.EYE_COLORS[index] or Config.EYE_COLORS[1]
end

local function addPrompt(
	anchor: BasePart,
	name: string,
	object: string,
	action: string,
	key: Enum.KeyCode,
	pad: Enum.KeyCode
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ObjectText = object
	prompt.ActionText = action
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = key
	prompt.GamepadKeyCode = pad
	prompt.Parent = anchor
	CollectionService:AddTag(prompt, "OwnerOnly")
	return prompt
end

local function nameOf(bot: Bot): string
	return if bot.name == "" then "Bot" else bot.name
end

local function findBot(profile: Profile, botId: string): Bot?
	return BotService.findBot(profile, botId)
end

-- Forgets one wanderer's transient state (move stopped, waypoint freed, prompt gone). Does not
-- touch the model's look; callers that keep the model restore it.
local function forget(entry: Wanderer)
	if wandering[entry.botId] ~= entry then
		return
	end
	wandering[entry.botId] = nil
	if entry.cancel then
		entry.cancel()
		entry.cancel = nil
	end
	local wp = entry.waypoint
	if wp then
		local occ = occupied[entry.plot]
		if occ and occ[wp.key] == entry.botId then
			occ[wp.key] = nil
		end
		entry.waypoint = nil
	end
	if entry.prompt then
		entry.prompt:Destroy()
		entry.prompt = nil
	end
	local mine = byPlayer[entry.player]
	if mine then
		mine[entry.botId] = nil
	end
end

-- Puts the model back to its resting look: eyes, attribute, Bring back prompt.
local function calm(entry: Wanderer, bot: Bot?)
	if entry.model.Parent ~= nil then
		entry.model:SetAttribute("Wandering", false)
		BotModel.setEyeColor(entry.model, eyeRgb(bot))
	end
	BotService.setBringBackActive(entry.botId, true)
end

local function removeReboot(botId: string)
	local prompt = rebootPrompts[botId]
	if prompt then
		rebootPrompts[botId] = nil
		prompt:Destroy()
	end
end

local function ensureReboot(_player: Player, bot: Bot, model: Model)
	removeReboot(bot.id)
	local anchor = anchorOf(model)
	if anchor == nil then
		return
	end
	local botId = bot.id
	local prompt = addPrompt(
		anchor,
		"RebootPrompt",
		nameOf(bot),
		`Reboot (${NightService.rebootFee(bot)})`,
		Enum.KeyCode.T,
		Enum.KeyCode.ButtonR2
	)
	rebootPrompts[botId] = prompt
	prompt.Triggered:Connect(function(who: Player)
		if not PlotService.owns(who, anchor) then
			return -- someone else's bot (an exploiter firing the prompt remotely)
		end
		NightService.reboot(who, botId)
	end)
end

-- Walks a wanderer to a fresh waypoint (or leaves it where it is if none is free).
local function goToWaypoint(entry: Wanderer, now: number)
	local profile = DataService.get(entry.player)
	if profile == nil then
		return
	end
	local rng = rngOrError()
	local occ = occupied[entry.plot]
	if occ == nil then
		occ = {}
		occupied[entry.plot] = occ
	end
	local list = NightService.world.waypoints(entry.plot)
	local pick = NightService.pickWaypoint(NightService.candidateWaypoints(list, profile.pizzeria, occ), rng)
	entry.nextMove = now + rng:NextNumber(MIN_MOVE_GAP, MAX_MOVE_GAP)
	if pick == nil then
		return
	end
	local old = entry.waypoint
	if old and occ[old.key] == entry.botId then
		occ[old.key] = nil
	end
	occ[pick.key] = entry.botId
	entry.waypoint = pick

	if entry.cancel then
		entry.cancel()
		entry.cancel = nil
	end
	local from = BotService.world.pose(entry.model)
	local dx, dz = pick.position.X - from.Position.X, pick.position.Z - from.Position.Z
	local distance = math.sqrt(dx * dx + dz * dz)
	local target = CFrame.new(pick.position)
	if distance > 0.1 then
		target = CFrame.lookAt(pick.position, pick.position + Vector3.new(dx, 0, dz))
	end
	entry.cancel = NightService.world.move(entry.model, target, math.clamp(distance / WALK_SPEED, MIN_WALK, MAX_WALK))
	entry.model:SetAttribute("LastMove", now)
end

local function startWander(player: Player, plot: Model, bot: Bot, now: number): boolean
	local model = BotService.modelFor(bot.id)
	if model == nil or wandering[bot.id] ~= nil then
		return false
	end
	local anchor = anchorOf(model)
	local entry: Wanderer = {
		botId = bot.id,
		player = player,
		plot = plot,
		model = model,
		waypoint = nil,
		nextMove = now,
		cancel = nil,
		prompt = nil,
	}
	wandering[bot.id] = entry
	local mine = byPlayer[player]
	if mine == nil then
		mine = {}
		byPlayer[player] = mine
	end
	mine[bot.id] = true

	model:SetAttribute("Wandering", true)
	model:SetAttribute("LastMove", now)
	BotModel.setEyeColor(model, Config.EYE_COLORS[WANDER_EYES])
	BotService.setBringBackActive(bot.id, false)
	removeReboot(bot.id) -- a glitched bot that wanders again is reset first, rebooted after
	if anchor then
		local botId = bot.id
		local prompt = addPrompt(anchor, "ResetPrompt", nameOf(bot), "Reset", Enum.KeyCode.E, Enum.KeyCode.ButtonX)
		entry.prompt = prompt
		prompt.Triggered:Connect(function(who: Player)
			if not PlotService.owns(who, anchor) then
				return
			end
			NightService.reset(who, botId)
		end)
	end
	goToWaypoint(entry, now)
	return true
end

-- ---------------------------------------------------------------- night and dawn

local function nightFor(player: Player, now: number, rng: Rng)
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return
	end
	local started = 0
	for _, bot in NightService.pickWanderers(profile.bots, rng, Config.WANDER_CHANCE, Config.MAX_WANDERERS) do
		if startWander(player, handle.model, bot, now) then
			started += 1
		end
	end
	if started > 0 then
		toast(player, if started == 1 then "A bot is wandering. Reset it before dawn!" else `{started} bots are wandering. Reset them before dawn!`)
		EconomyService.refresh(player)
	end
end

-- Night falls: every owner present now rolls for their deployed, powered bots. Players who join
-- later in the night are not affected until the next night.
function NightService.startNight()
	if inNight then
		return
	end
	inNight = true
	local now = NightService.world.now()
	local rng = rngOrError()
	for _, player in NightService.world.owners() do
		xpcall(nightFor, function(err: any)
			warn("[NightService] night start failed: " .. tostring(err))
		end, player, now, rng)
	end
end

-- Dawn: yesterday's glitch clears, then the bots still wandering go home glitched (and saved so).
function NightService.dawn()
	if not inNight then
		return
	end
	inNight = false
	for _, player in NightService.world.owners() do
		xpcall(NightService.dawnFor, function(err: any)
			warn("[NightService] dawn failed: " .. tostring(err))
		end, player)
	end
end

function NightService.dawnFor(player: Player)
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	local handle = PlotService.get(player)
	local leftovers = NightService.applyDawn(profile.bots, NightService.isWandering)
	for _, bot in profile.bots do
		local entry = wandering[bot.id]
		local model = BotService.modelFor(bot.id)
		if entry then
			forget(entry)
			calm(entry, bot)
			if handle then
				local home = BotService.world.locate(handle.model, bot.spot)
				if home and entry.model.Parent ~= nil then
					BotService.world.place(entry.model, home)
				end
			end
		end
		if model and model.Parent ~= nil then
			model:SetAttribute("Glitched", bot.glitched)
			if bot.glitched then
				ensureReboot(player, bot, model)
			else
				removeReboot(bot.id)
			end
		end
	end
	if leftovers > 0 then
		toast(
			player,
			if leftovers == 1 then "Dawn: a bot is glitched. Reboot it to restore full Showpower." else `Dawn: {leftovers} bots are glitched. Reboot them to restore full Showpower.`
		)
	end
	EconomyService.refresh(player)
end

-- ---------------------------------------------------------------- player actions

-- Sends a wandering bot home (ownership and "is it still wandering" are checked here, not
-- trusted from the prompt).
function NightService.reset(player: Player, botId: unknown): Result
	if type(botId) ~= "string" then
		return { ok = false, reason = "Bot not found" }
	end
	if not limiter:allow(player.UserId, "Reset") then
		return { ok = false, reason = "Slow down" }
	end
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = "Not ready" }
	end
	local bot = findBot(profile, botId)
	local entry = wandering[botId]
	if bot == nil or entry == nil or entry.player ~= player then
		return refuse(player, "That bot isn't wandering")
	end
	forget(entry)
	calm(entry, bot)
	local home = BotService.world.locate(handle.model, bot.spot)
	if home and entry.model.Parent ~= nil then
		NightService.world.move(entry.model, home, RESET_SECONDS)
	end
	toast(player, `{nameOf(bot)} is back on the job.`)
	EconomyService.refresh(player)
	BotService.notify(player, "wanderer_reset")
	return { ok = true }
end

-- Pays the fee and clears the glitch. The glitch flag is the guard against a double charge: it
-- is cleared in the same step as the money moves, with no yield in between.
function NightService.reboot(player: Player, botId: unknown): Result
	if type(botId) ~= "string" then
		return { ok = false, reason = "Bot not found" }
	end
	if not limiter:allow(player.UserId, "Reboot") then
		return { ok = false, reason = "Slow down" }
	end
	local profile = DataService.get(player)
	if profile == nil or PlotService.get(player) == nil then
		return { ok = false, reason = "Not ready" }
	end
	local bot = findBot(profile, botId)
	if bot == nil then
		return refuse(player, "Bot not found")
	end
	if not bot.glitched then
		return refuse(player, "That bot isn't glitched")
	end
	local fee = NightService.rebootFee(bot)
	if profile.cash < fee then
		return refuse(player, `Reboot costs ${fee}`)
	end
	profile.cash = math.max(0, profile.cash - fee)
	bot.glitched = false
	removeReboot(botId)
	local model = BotService.modelFor(botId)
	if model then
		model:SetAttribute("Glitched", false)
	end
	toast(player, `{nameOf(bot)} rebooted (${fee}).`)
	EconomyService.refresh(player)
	return { ok = true }
end

-- ---------------------------------------------------------------- tick and wiring

-- One second: mirror the shared clock into lighting and attributes, and move due wanderers.
function NightService.step()
	local start = NightService.world.cycleStart()
	if start == nil then
		return
	end
	local now = NightService.world.now()
	local elapsed = now - start
	local phase, _, left = DayNight.phase(elapsed)
	NightService.world.setClock(DayNight.clockTime(elapsed))
	local whole = math.floor(left)
	if phase ~= lastPhase or whole ~= lastLeft then
		lastPhase = phase
		lastLeft = whole
		NightService.world.setPhase(phase, whole)
	end
	for _, entry in wandering do
		if now >= entry.nextMove and entry.model.Parent ~= nil then
			xpcall(goToWaypoint, function(err: any)
				warn("[NightService] wander move failed: " .. tostring(err))
			end, entry, now)
		end
	end
end

-- EconomyService's phase listener: "Night" starts the wandering, "Day" is dawn.
function NightService.onPhase(phase: string)
	if phase == "Night" then
		NightService.startNight()
	elseif phase == "Day" then
		NightService.dawn()
	end
end

function NightService.init() end

-- Hooks and listeners (everything start() does except the random source and the loop).
function NightService.wire()
	BotService.setWanderGuard(NightService.isWandering)
	EconomyService.onPhase(NightService.onPhase)

	-- A rebuilt model (install, reload) loses any wander state; a glitched one gets its Reboot.
	BotService.onBuilt(function(player: Player, bot: Bot, model: Model)
		local entry = wandering[bot.id]
		if entry and entry.model ~= model then
			forget(entry)
		end
		if bot.glitched then
			ensureReboot(player, bot, model)
		else
			removeReboot(bot.id)
		end
	end)

	-- A deleted bot leaves no wander state or Reboot prompt behind.
	BotService.onDeleted(function(_player: Player, botId: string)
		local entry = wandering[botId]
		if entry then
			forget(entry)
		end
		removeReboot(botId)
	end)

	DataService.onRelease(function(player: Player, profile: Profile)
		for _, bot in profile.bots do
			removeReboot(bot.id) -- every bot, not just the wanderers
		end
		local mine = byPlayer[player]
		if mine then
			for botId in mine do
				local entry = wandering[botId]
				if entry then
					forget(entry)
				end
				removeReboot(botId)
			end
		end
		byPlayer[player] = nil
		limiter:forget(player.UserId)
	end)

	-- A freed plot carries nothing over to the next owner.
	PlotService.onRelease(function(handle: PlotService.PlotHandle)
		occupied[handle.model] = nil
		for _, entry in wandering do
			if entry.plot == handle.model then
				forget(entry)
			end
		end
	end)

end

function NightService.start()
	local random = Random.new()
	NightService.rng = {
		NextNumber = function(_self: any, lo: number?, hi: number?): number
			return random:NextNumber(lo or 0, hi or 1)
		end,
	}
	NightService.wire()
	task.spawn(function()
		while true do
			xpcall(NightService.step, function(err: any)
				warn("[NightService] step failed: " .. tostring(err))
			end)
			task.wait(1)
		end
	end)
end

return NightService
