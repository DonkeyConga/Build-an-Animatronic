--!strict
-- The build stand and everything around it: install/swap/remove parts, plug in, power, deploy,
-- eye color and naming. Only the plot owner acts; every handler re-checks ownership, the live
-- profile and the rules on the server, whatever the prompt text said. A part moves between the
-- stand and the hands in one step with no yield, and is never removed from one place before the
-- other has accepted it.
local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local TextService = game:GetService("TextService")
local Shared = game:GetService("ReplicatedStorage").Shared
local BotRules = require(Shared.BotRules)
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local BotModel = require(script.Parent.Parent.Visuals.BotModel)
local BotService = require(script.Parent.BotService)
local CarryService = require(script.Parent.CarryService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Bot = ProfileSchema.Bot
type Slot = Types.Slot
export type Result = { ok: boolean, reason: string? }

local BuildService = {}

local STAND = "Stand"
local HANDS_FULL = "Hands full — store it first"
local NOT_READY = "Not ready"
local ALL_SLOTS: { Slot } =
	{ "Frame", "Core", "Motor", "Eyes", "Voice", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR", "Prop" }

type PromptSet = {
	stand: ProximityPrompt,
	plug: ProximityPrompt,
	lever: ProximityPrompt,
	deploy: ProximityPrompt,
	eye: ProximityPrompt,
	name: ProximityPrompt,
}

local limiter = Validate.RateLimiter.new(5, 5)
-- Install, Remove and Deploy each rebuild a ~50-instance model: about 2/s, burst 3.
local rebuildLimiter = Validate.RateLimiter.new(2, 3)
local REBUILDS: { [string]: boolean } = { Install = true, Remove = true, Deploy = true }

local function allow(userId: number, key: string): boolean
	if REBUILDS[key] then
		return rebuildLimiter:allow(userId, key)
	end
	return limiter:allow(userId, key)
end
local renameLimiter = Validate.RateLimiter.new(1, 2)
local promptSets: { [Model]: PromptSet } = {}
local beams: { [Model]: Beam } = {}
local renaming: { [Player]: boolean } = {}

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

local function refuse(player: Player, reason: string): Result
	toast(player, reason)
	return { ok = false, reason = reason }
end

local function findSlot(x: unknown): Slot?
	for _, slot: Slot in ALL_SLOTS do
		if slot == x then
			return slot
		end
	end
	return nil
end

-- ---------------------------------------------------------------- pure prompt text

-- (action text, object text, active, install slot) for the stand prompt. A refusal the player
-- should read stays visible (R32): the reason is the action text and the part is the object.
-- Only "nothing in hand" hides it. The slot is set only when the part can go in (R33: the client
-- glows that socket). Text is only a hint: install() re-checks everything.
function BuildService.standPromptState(
	parts: Types.Parts?,
	carried: string?,
	powered: boolean
): (string, string, boolean, Slot?)
	if carried == nil then
		return "Carry a part here", "Build stand", false, nil
	end
	local def = PartCatalog.get(carried)
	local object = if def then def.name else "Build stand"
	if powered then
		return "Power off first", object, true, nil
	end
	local ok, slot, reason, old = BotRules.canInstall(parts or {}, carried)
	if not ok or slot == nil then
		return reason or "Can't install that", object, true, nil
	end
	local verb = if old ~= nil then "Swap " else "Install "
	local action = verb .. object
	return action, "Build stand", true, findSlot(slot)
end

-- Plug prompt: (action, active). Unplugging needs the power off, and says so (R32).
function BuildService.plugPromptState(bot: Bot?): (string, boolean)
	if bot == nil then
		return "Plug in", false
	end
	if bot.powered then
		return "Power off first", true
	end
	return (if bot.plugged then "Unplug" else "Plug in"), true
end

function BuildService.leverPromptState(bot: Bot?): (string, boolean)
	if bot == nil then
		return "Power on", false
	end
	return (if bot.powered then "Power off" else "Power on"), true
end

-- Can this bot power on, given everything already powered? Pure.
function BuildService.canPowerOn(profile: Profile, bot: Bot): (boolean, string?)
	if bot.powered then
		return false, "Already on"
	end
	if not bot.plugged then
		return false, "Plug it in first"
	end
	local ok, reason = BotRules.checkBoot(bot.parts)
	if not ok then
		return false, reason
	end
	local draw = BotService.circuitOf(profile.bots) + BotRules.powerDraw(bot.parts)
	if draw > Economy.fuseCapacity(profile.fuseLevel) then
		return false, "Circuit overloaded: upgrade the fuse box"
	end
	return true, nil
end

-- ---------------------------------------------------------------- world: prompts, beam, refresh

local function updateBeam(plot: Model, bot: Bot?)
	local want = bot ~= nil and bot.plugged and bot.spot == STAND
	local existing = beams[plot]
	if not want then
		if existing then
			beams[plot] = nil
			existing:Destroy()
		end
		return
	end
	if existing then
		return
	end
	local stand = plot:FindFirstChild("BuildStand", true)
	local cable = stand and stand:FindFirstChild("CablePoint")
	local socket = plot:FindFirstChild("WallSocket", true)
	if stand == nil or cable == nil or socket == nil or not cable:IsA("Attachment") then
		return
	end
	local existingPlug = socket:FindFirstChild("PlugPoint")
	local plug: Attachment
	if existingPlug ~= nil and existingPlug:IsA("Attachment") then
		plug = existingPlug
	else
		plug = Instance.new("Attachment")
		plug.Name = "PlugPoint"
		plug.Parent = socket
	end
	local beam = Instance.new("Beam")
	beam.Name = "PowerCable"
	beam.Attachment0 = cable
	beam.Attachment1 = plug
	beam.Width0 = 0.3
	beam.Width1 = 0.3
	beam.Segments = 12
	beam.CurveSize0 = -3
	beam.CurveSize1 = 3
	beam.FaceCamera = true
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 200, 40))
	beam.Parent = stand
	beams[plot] = beam
end

local function setPrompt(prompt: ProximityPrompt, action: string, active: boolean)
	prompt.ActionText = action
	prompt:SetAttribute("Active", active)
end

-- Recomputes every stand prompt and the cable from the live profile and hands.
local function refresh(player: Player)
	local handle = PlotService.get(player)
	local set = handle and promptSets[handle.model]
	if handle == nil or set == nil then
		return
	end
	local profile = DataService.get(player)
	if profile == nil then
		for _, prompt in set :: any do
			(prompt :: ProximityPrompt):SetAttribute("Active", false)
		end
		set.stand:SetAttribute("InstallSlot", nil)
		updateBeam(handle.model, nil)
		return
	end
	local bot = BotService.standBot(profile)
	local action, object, active, installSlot = BuildService.standPromptState(
		if bot then bot.parts else nil,
		CarryService.peek(player),
		bot ~= nil and bot.powered
	)
	set.stand.ObjectText = object
	setPrompt(set.stand, action, active)
	set.stand:SetAttribute("InstallSlot", installSlot)
	local plugText, plugActive = BuildService.plugPromptState(bot)
	setPrompt(set.plug, plugText, plugActive)
	local leverText, leverActive = BuildService.leverPromptState(bot)
	setPrompt(set.lever, leverText, leverActive)
	set.deploy:SetAttribute("Active", bot ~= nil and bot.powered)
	set.eye:SetAttribute("Active", bot ~= nil)
	set.name:SetAttribute("Active", bot ~= nil)
	updateBeam(handle.model, bot)
end

-- ---------------------------------------------------------------- actions

local function context(player: Player): (Profile?, PlotService.PlotHandle?)
	local profile = DataService.get(player)
	local handle = PlotService.get(player)
	if profile == nil or handle == nil then
		return nil, nil
	end
	return profile, handle
end

local function newBot(frameId: string): Bot
	return {
		id = HttpService:GenerateGUID(false),
		name = "",
		parts = { Frame = frameId },
		eyeColor = 1,
		spot = STAND,
		plugged = false,
		powered = false,
		glitched = false,
	}
end

-- Hands -> stand. Empty slot: install. Occupied: swap, the old part going into the hands.
function BuildService.install(player: Player): Result
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local carried = CarryService.peek(player)
	if carried == nil then
		return refuse(player, "Carry a part to the stand first")
	end
	local bot = BotService.standBot(profile)
	if bot ~= nil and bot.powered then
		return refuse(player, "Power off first")
	end
	local ok, slot, reason, old = BotRules.canInstall(if bot then bot.parts else {}, carried)
	if not ok or slot == nil then
		return refuse(player, reason or "Can't install that")
	end
	-- Past this point nothing can refuse and nothing yields: take, hand back the old part, install.
	CarryService.take(player)
	if old ~= nil and not CarryService.give(player, old) then
		ProfileSchema.addPart(profile, old, 1) -- hands unavailable: the old part goes to the shelf
		toast(player, "The old part went to your shelf")
	end
	if bot == nil then
		BotService.add(player, newBot(carried))
		bot = BotService.standBot(profile)
	else
		bot.parts[slot] = carried
		BotService.rebuild(player, bot)
	end
	refresh(player)
	BotService.notify(player, "installed", slot)
	if bot ~= nil and #BotRules.missing(bot.parts) == 0 then
		BotService.notify(player, "slots_filled", nil)
	end
	return { ok = true }
end

-- Stand -> hands (a click on an installed part). The part reaches the hands before it leaves the bot.
function BuildService.removeSlot(player: Player, slotArg: unknown): Result
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local found: Slot? = findSlot(slotArg)
	if found == nil then
		return { ok = false, reason = "Nothing installed there" }
	end
	local slot: Slot = found
	local bot = BotService.standBot(profile)
	if bot == nil then
		return refuse(player, "Nothing on the stand")
	end
	if CarryService.peek(player) ~= nil then
		return refuse(player, HANDS_FULL)
	end
	local ok, reason = BotRules.canRemove(bot.parts, slot, bot.powered, bot.spot ~= STAND)
	if not ok then
		return refuse(player, reason or "Can't remove that")
	end
	local partId = bot.parts[slot]
	if not CarryService.give(player, partId) then
		return refuse(player, "You can't carry that right now") -- the bot is untouched
	end
	bot.parts[slot] = nil
	if slot == "Frame" then
		BotService.delete(player, bot) -- canRemove guarantees nothing else is installed
	else
		BotService.rebuild(player, bot)
	end
	refresh(player)
	return { ok = true }
end

function BuildService.togglePlug(player: Player): Result
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local bot = BotService.standBot(profile)
	if bot == nil then
		return refuse(player, "Nothing on the stand")
	end
	if bot.powered then
		return refuse(player, "Power off first")
	end
	bot.plugged = not bot.plugged
	refresh(player)
	return { ok = true }
end

function BuildService.togglePower(player: Player): Result
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local bot = BotService.standBot(profile)
	if bot == nil then
		return refuse(player, "Nothing on the stand")
	end
	local model = BotService.modelFor(bot.id)
	if bot.powered then
		bot.powered = false -- off is always allowed
		if model then
			model:SetAttribute("Powered", false)
		end
		refresh(player)
		BotService.touch(player)
		return { ok = true }
	end
	local ok, reason = BuildService.canPowerOn(profile, bot)
	if not ok then
		return refuse(player, reason or "Can't power on")
	end
	bot.powered = true
	if model then
		model:SetAttribute("Powered", true)
	end
	Net.ev("Fx"):FireAllClients({ kind = "boot", botId = bot.id })
	refresh(player)
	BotService.touch(player)
	BotService.notify(player, "powered_on", nil)
	if BotRules.setBonus(bot.parts) > 1 then
		BotService.notify(player, "set_complete", nil)
	end
	return { ok = true }
end

function BuildService.setEyeColor(player: Player, arg: unknown): Result
	local index = Validate.colorIndex(arg)
	if index == nil then
		return { ok = false, reason = "Unknown color" }
	end
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local bot = BotService.standBot(profile)
	if bot == nil then
		return refuse(player, "Nothing on the stand")
	end
	bot.eyeColor = index
	BotService.touch(player)
	local model = BotService.modelFor(bot.id)
	if model then
		BotModel.setEyeColor(model, Config.EYE_COLORS[index])
	end
	return { ok = true }
end

-- The filter result, or nil when the service failed (the raw text is never used instead).
function BuildService.filterName(player: Player, text: string): string?
	local ok, result = pcall(function(): string
		local filtered = TextService:FilterStringAsync(text, player.UserId)
		return filtered:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(result) == "string" then
		return result
	end
	warn("[BuildService] name filter failed: " .. tostring(result))
	return nil
end

-- Yields in the filter. Everything is looked up again afterwards: the player may have left and
-- the bot may have moved or gone.
function BuildService.rename(player: Player, arg: unknown): Result
	if not renameLimiter:allow(player.UserId, "RenameBot") then
		return { ok = false, reason = "Slow down" }
	end
	local name = Validate.botName(arg)
	if name == nil then
		return { ok = false, reason = "That name won't work (1-20 letters, no odd characters)" }
	end
	if renaming[player] then
		return { ok = false, reason = "Slow down" }
	end
	local profile, handle = context(player)
	if profile == nil or handle == nil then
		return { ok = false, reason = NOT_READY }
	end
	local bot = BotService.standBot(profile)
	if bot == nil then
		return refuse(player, "Nothing on the stand")
	end
	local botId = bot.id
	renaming[player] = true
	local filtered = BuildService.filterName(player, name)
	renaming[player] = nil
	if filtered == nil then
		return refuse(player, "Couldn't check that name, try again")
	end
	local clean = Validate.botName(filtered)
	if clean == nil then
		return refuse(player, "That name isn't allowed")
	end
	local profileNow = DataService.get(player)
	if profileNow == nil or PlotService.get(player) == nil then
		return { ok = false, reason = NOT_READY }
	end
	local botNow = BotService.findBot(profileNow, botId)
	if botNow == nil or botNow.spot ~= STAND then
		return refuse(player, "That bot isn't on the stand any more")
	end
	botNow.name = clean
	local model = BotService.modelFor(botId)
	if model then
		BotModel.setNameplate(model, clean, BotRules.showpower(botNow.parts, botNow.glitched), 0)
	end
	BotService.touch(player)
	return { ok = true }
end

-- ---------------------------------------------------------------- setup

local function makePrompt(
	parent: Instance,
	name: string,
	object: string,
	action: string,
	key: Enum.KeyCode,
	gamepad: Enum.KeyCode,
	offsetY: number,
	screen: string?,
	exclusivity: Enum.ProximityPromptExclusivity
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ObjectText = object
	prompt.ActionText = action
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = key
	prompt.GamepadKeyCode = gamepad
	prompt.Exclusivity = exclusivity
	prompt.UIOffset = Vector2.new(0, offsetY)
	if screen then
		prompt:SetAttribute("OpenUI", screen)
	end
	prompt:SetAttribute("Active", false)
	prompt.Parent = parent
	CollectionService:AddTag(prompt, "OwnerOnly")
	return prompt
end

local function guarded(prompt: ProximityPrompt, part: Instance, key: string, action: (Player) -> Result)
	prompt.Triggered:Connect(function(player: Player)
		if not allow(player.UserId, key) then
			return
		end
		if not PlotService.owns(player, part) then
			return -- someone else's stand
		end
		action(player)
	end)
end

-- One ClickDetector per installed part of the stand bot; the slot comes from the server-set
-- attribute on the part, never from the client.
local function attachRemovers(_player: Player, bot: Bot, model: Model)
	if bot.spot ~= STAND then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("Slot") ~= nil then
			local part = d :: BasePart
			local detector = Instance.new("ClickDetector")
			detector.MaxActivationDistance = 12
			detector.Parent = part
			detector.MouseClick:Connect(function(who: Player)
				if not allow(who.UserId, "Remove") then
					return
				end
				if not PlotService.owns(who, part) then
					return
				end
				BuildService.removeSlot(who, part:GetAttribute("Slot"))
			end)
		end
	end
end

local function remote(name: string, handler: (Player, unknown) -> Result)
	Net.fn(name).OnServerInvoke = function(player: Player, arg: unknown): any
		if not allow(player.UserId, name) then
			return { ok = false, reason = "Slow down" }
		end
		return handler(player, arg)
	end
end

function BuildService.init() end

function BuildService.start()
	CarryService.onChanged(refresh)
	BotService.onChange(refresh)
	BotService.onBuilt(attachRemovers)

	remote("Deploy", function(player: Player, arg: unknown): Result
		local result = BotService.deploy(player, arg)
		if not result.ok and result.reason then
			toast(player, result.reason)
		end
		return result
	end)
	remote("SetEyeColor", BuildService.setEyeColor)
	Net.fn("RenameBot").OnServerInvoke = function(player: Player, arg: unknown): any
		return BuildService.rename(player, arg)
	end

	DataService.onRelease(function(player: Player, _profile: Profile)
		local handle = PlotService.get(player)
		if handle then
			local set = promptSets[handle.model]
			if set then
				for _, prompt in set :: any do
					(prompt :: ProximityPrompt):SetAttribute("Active", false)
				end
				set.stand:SetAttribute("InstallSlot", nil)
			end
			updateBeam(handle.model, nil)
		end
		renaming[player] = nil
		limiter:forget(player.UserId)
		rebuildLimiter:forget(player.UserId)
		renameLimiter:forget(player.UserId)
	end)

	local always = Enum.ProximityPromptExclusivity.AlwaysShow
	local default = Enum.ProximityPromptExclusivity.OnePerButton
	for _, plot in PlotService.allPlots() do
		local stand = plot:FindFirstChild("BuildStand", true)
		local socket = plot:FindFirstChild("WallSocket", true)
		local lever = plot:FindFirstChild("Lever", true)
		if stand and socket and lever and promptSets[plot] == nil then
			local set: PromptSet = {
				stand = makePrompt(stand, "StandPrompt", "Build stand", "Carry a part here", Enum.KeyCode.E, Enum.KeyCode.ButtonX, 0, nil, always),
				deploy = makePrompt(stand, "DeployPrompt", "Bot", "Deploy", Enum.KeyCode.F, Enum.KeyCode.ButtonY, 70, "Deploy", always),
				eye = makePrompt(stand, "EyeColorPrompt", "Bot", "Eye color", Enum.KeyCode.R, Enum.KeyCode.ButtonL1, 140, "EyeColor", always),
				name = makePrompt(stand, "NamePrompt", "Bot", "Name bot", Enum.KeyCode.H, Enum.KeyCode.ButtonR1, 210, "Rename", always),
				plug = makePrompt(socket, "PlugPrompt", "Wall socket", "Plug in", Enum.KeyCode.E, Enum.KeyCode.ButtonX, 0, nil, default),
				lever = makePrompt(lever, "PowerPrompt", "Power lever", "Power on", Enum.KeyCode.E, Enum.KeyCode.ButtonX, 0, nil, default),
			}
			promptSets[plot] = set
			guarded(set.stand, stand, "Install", BuildService.install)
			guarded(set.plug, socket, "Plug", BuildService.togglePlug)
			guarded(set.lever, lever, "Power", BuildService.togglePower)
		end
	end
end

return BuildService
