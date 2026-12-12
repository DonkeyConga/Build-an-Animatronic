--# selene: allow(bad_string_escape)
--# selene: allow(multiple_statements)
--!strict
-- Building and bots: Review Focus 5 (editing powered/deployed bots, frame swaps, circuit totals),
-- 1 (a part is never lost between stand and hands, including during release) and 4 (other
-- players' stands, bad spots, NaN colors, unfiltered names, spam). Runs the real services against
-- a fake world: Lune Instances for the plot, fake remotes, prompts and click detectors (see loader).
local roblox = require("@lune/roblox")
local loader = require("./loader")
local check = require("./check")

local function signal(): any
	local sig: any = {}
	function sig.Connect(_self: any, _fn: (...any) -> ())
		return { Disconnect = function() end }
	end
	return sig
end

local toasts: { string } = {}
local broadcasts: { any } = {}
local remotes: { [string]: any } = {}

local function remote(name: string): any
	local r = remotes[name]
	if r == nil then
		r = {
			IsA = function()
				return true
			end,
			FireClient = function(_self: any, _player: any, payload: any)
				if type(payload) == "string" then
					table.insert(toasts, payload)
				end
			end,
			FireAllClients = function(_self: any, payload: any)
				table.insert(broadcasts, payload)
			end,
			OnServerEvent = signal(),
		}
		remotes[name] = r
	end
	return r
end

-- Name filter fake: `fail` makes the service error, `hold` suspends the caller mid-filter,
-- `map` rewrites the text (the real filter replaces bad words with #).
local filter: any = { fail = false, hold = false, map = function(text: string): string return text end }
local guidCount = 0

local function part(name: string, parent: any): any
	local p = roblox.Instance.new("Part")
	p.Name = name
	p.Size = roblox.Vector3.new(4, 1, 4)
	p.Parent = parent
	return p
end

local function marker(name: string, parent: any, attachments: { string }): any
	local p = part(name, parent)
	for _, a in attachments do
		local att = roblox.Instance.new("Attachment")
		att.Name = a
		att.Parent = p
	end
	return p
end

local poses: { [any]: any } = {}
local goals: { { event: string, data: any } } = {}
local worldMods: any

local function build(): any
	if worldMods then
		return worldMods
	end
	loader.reset()
	loader.game.PlaceId = 0
	local workspace = roblox.Instance.new("Folder")
	local map = roblox.Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace
	local plots = roblox.Instance.new("Folder")
	plots.Name = "Plots"
	plots.Parent = map
	for i = 1, 2 do
		local plot = roblox.Instance.new("Model")
		plot.Name = "Plot" .. i
		plot:SetAttribute("PlotIndex", i)
		plot.Parent = plots
		part("Spawn", plot)
		marker("BuildStand", plot, { "StandPoint", "CablePoint" })
		part("WallSocket", plot)
		part("Lever", plot)
		for n = 1, 4 do
			marker("Pad" .. n, plot, { "SpotPoint" })
		end
		for n = 1, 3 do
			marker("Stage" .. n, plot, { "SpotPoint" })
		end
	end
	loader.setService("Workspace", workspace)
	loader.setService("ReplicatedStorage", {
		FindFirstChild = function(_self: any, _name: string)
			return { WaitForChild = function(_f: any, name: string)
				return remote(name)
			end }
		end,
	})
	loader.setService("RunService", { IsServer = function() return true end, IsStudio = function() return false end })
	loader.setService("CollectionService", { AddTag = function() end })
	loader.setService("HttpService", {
		GenerateGUID = function()
			guidCount += 1
			return "guid-" .. guidCount
		end,
	})
	loader.setService("TextService", {
		FilterStringAsync = function(_self: any, text: string, _userId: number)
			if filter.hold then
				coroutine.yield()
			end
			if filter.fail then
				error("filter service down")
			end
			return { GetNonChatStringForBroadcastAsync = function() return filter.map(text) end }
		end,
	})
	local mods: any = {
		Config = loader.load("src/shared/Config.luau"),
		PartCatalog = loader.load("src/shared/PartCatalog.luau"),
		BotRules = loader.load("src/shared/BotRules.luau"),
		DataService = loader.load("src/server/Data/DataService.luau"),
		PlotService = loader.load("src/server/Services/PlotService.luau"),
		Carry = loader.load("src/server/Services/CarryService.luau"),
		Bot = loader.load("src/server/Services/BotService.luau"),
		Build = loader.load("src/server/Services/BuildService.luau"),
	}
	mods.remotes = remotes
	mods.DataService.isMemoryOnly()
	mods.PlotService.init()
	mods.Carry.start()
	mods.Bot.start()
	local before = #loader.prompts
	mods.Build.start()
	mods.promptsOf = {}
	for i = before + 1, #loader.prompts do
		local p = loader.prompts[i]
		local index = math.ceil((i - before) / 6)
		mods.promptsOf[index] = mods.promptsOf[index] or {}
		mods.promptsOf[index][p.Name] = p
	end
	mods.Bot.world = {
		locate = function(plot: any, spot: string): any
			local name = if spot == "Stand" then "BuildStand" else spot
			if plot:FindFirstChild(name, true) then
				return roblox.CFrame.new(#spot, 0, 0)
			end
			return nil
		end,
		place = function(model: any, cf: any)
			poses[model] = cf
		end,
		pose = function(model: any): any
			return poses[model] or roblox.CFrame.new()
		end,
	}
	mods.realNotify = mods.Bot.notify
	mods.Bot.notify = function(_player: any, event: string, data: any)
		table.insert(goals, { event = event, data = data })
	end
	loader.setService("Workspace", nil)
	loader.setService("ReplicatedStorage", nil)
	loader.setService("RunService", nil)
	loader.setService("CollectionService", nil)
	loader.setService("HttpService", nil)
	loader.setService("TextService", nil)
	loader.reset()
	worldMods = mods
	return mods
end

local nextId = 500
local joined: { any } = {}

-- A joined player the way Main sets one up (profile, plot, carry watch, saved bots spawned).
local function join(w: any, mutate: ((any) -> ())?): any
	remotes = w.remotes
	nextId += 1
	local humanoid: any = { Health = 100 }
	local character: any = {
		FindFirstChild = function(_self: any, name: string)
			if name == "HumanoidRootPart" then
				return { IsA = function(_s: any, c: string) return c == "BasePart" end, CFrame = roblox.CFrame.new() }
			end
			return nil
		end,
		FindFirstChildOfClass = function() return humanoid end,
	}
	local player: any = {
		UserId = nextId, Name = "P" .. nextId, DisplayName = "P" .. nextId, Parent = true,
		Character = character, CharacterRemoving = signal(), humanoid = humanoid,
	}
	local profile = w.DataService.load(player)
	profile.crates = {}
	if mutate then
		mutate(profile)
	end
	w.PlotService.assign(player)
	w.Carry.watch(player)
	w.Bot.spawnAll(player)
	table.insert(joined, { player = player, w = w })
	return player
end

local function inCase(fn: () -> ())
	loader.silence = true
	loader.warnings = {}
	toasts = {}
	broadcasts = {}
	goals = {}
	filter.fail = false
	filter.hold = false
	filter.map = function(text: string): string return text end
	local ok, err = pcall(fn)
	for _, entry in joined do
		coroutine.wrap(function()
			entry.w.DataService.release(entry.player)
		end)()
		entry.w.PlotService.release(entry.player)
	end
	joined = {}
	loader.silence = false
	local failed: { string } = {}
	for _, text in loader.warnings do
		if string.find(text, "release hook failed", 1, true) or string.find(text, "listener failed", 1, true) or string.find(text, "could not build bot", 1, true) then
			table.insert(failed, text)
		end
	end
	if not ok then
		error(err, 0)
	end
	check.eq(failed, {}, "unexpected failure warning")
end

local STARTER = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
	LegL = "scrap_leg", LegR = "scrap_leg",
}

local function record(id: string, spot: string, parts: any?, extra: any?): any
	local bot: any = {
		id = id, name = "Bot", parts = table.clone(parts or STARTER), eyeColor = 1, spot = spot,
		plugged = false, powered = false, glitched = false,
	}
	for k, v in extra or {} do
		bot[k] = v
	end
	return bot
end

local function standOf(w: any, p: any): any
	return w.Bot.standBot(w.DataService.get(p))
end

local function total(profile: any): number
	local n = 0
	for _, count in profile.inventory do
		n += count
	end
	return n
end

local function partCount(parts: any): number
	local n = 0
	for _ in parts do
		n += 1
	end
	return n
end

-- Every part the player owns: shelf + hands + installed in bots. Conservation checks use this.
local function everything(w: any, p: any, live: any?): number
	local profile = live or w.DataService.get(p)
	local n = total(profile)
	if w.Carry.peek(p) then
		n += 1
	end
	for _, bot in profile.bots do
		n += partCount(bot.parts)
	end
	return n
end

local function lastToast(): string?
	return toasts[#toasts]
end

local function modelCount(w: any, p: any): number
	local folder = w.PlotService.get(p).model:FindFirstChild("Bots")
	return if folder then #folder:GetChildren() else 0
end

return {
	["stand prompt text: install, swap, blocked reasons"] = function()
		local B = build().Build
		local action, _, active = B.standPromptState(nil, nil, false)
		check.eq(active, false)
		action, _, active = B.standPromptState(nil, "frame_small", false)
		check.eq(action, "Install Small Frame")
		check.eq(active, true)
		action, _, active = B.standPromptState({ Frame = "frame_small" }, "core_pocket", false)
		check.eq(action, "Install Pocket Core")
		action, _, active = B.standPromptState({ Frame = "frame_small", Core = "core_pocket" }, "core_ember", false)
		check.eq(action, "Swap Ember Core")
		check.eq(active, true)
		action, _, active = B.standPromptState({ Frame = "frame_small" }, "motor_standard", false)
		check.eq(action, "Wrong size: Standard part, Small frame")
		check.eq(active, true, "a refusal stays visible so the reason can be read")
		action, _, active = B.standPromptState(nil, "core_pocket", false)
		check.eq(action, "Install a frame first")
		check.eq(active, true)
		local object: string
		local slot: any
		action, object, active, slot = B.standPromptState({ Frame = "frame_small" }, "core_pocket", true)
		check.eq(action, "Power off first")
		check.eq(object, "Pocket Core")
		check.eq(active, true)
		check.eq(slot, nil)
		action, object, active, slot = B.standPromptState({ Frame = "frame_small" }, "motor_standard", false)
		check.eq(object, "Standard Servo")
		check.eq(slot, nil)
		action, object, active, slot = B.standPromptState({ Frame = "frame_small" }, "core_pocket", false)
		check.eq(slot, "Core")
		action, object, active, slot = B.standPromptState(nil, nil, false)
		check.eq(active, false, "empty hands hide the prompt")
		check.eq(slot, nil)
		check.eq({ B.plugPromptState({ powered = true, plugged = true } :: any) }, { "Power off first", true })
		-- a frame swap under size-locked parts is refused with the rule's reason
		action, _, active = B.standPromptState({ Frame = "frame_small", Motor = "motor_small" }, "frame_standard", false)
		check.eq(action, "Remove costume and motors first")
		check.eq(active, true)
		action, _, active = B.standPromptState({ Frame = "frame_small", Core = "core_pocket" }, "frame_standard", false)
		check.eq(action, "Swap Standard Frame")
	end,

	["circuit and spot rules are pure and correct"] = function()
		local w = build()
		local heavy = { Frame = "frame_giant", Motor = "motor_giant", Eyes = "eyes_spot" }
		local bots = { record("a", "Pad1", heavy, { powered = true }), record("b", "Stand", STARTER) }
		check.eq(w.Bot.circuitOf(bots), 450 + 40)
		bots[2].powered = true
		check.eq(w.Bot.circuitOf(bots), 450 + 40 + w.BotRules.powerDraw(STARTER))
		-- stage spot without a pizzeria; occupied; unknown
		local profile: any = { bots = { record("s", "Stand", STARTER, { powered = true }), record("o", "Pad2", STARTER) }, pizzeria = false }
		check.eq({ w.Bot.canDeploy(profile, "Stage1") }, { false, "Open your pizzeria first" })
		check.eq({ w.Bot.canDeploy(profile, "Pad2") }, { false, "That spot is taken" })
		check.eq({ w.Bot.canDeploy(profile, "Pad3") }, { true })
		check.eq({ w.Bot.canDeploy(profile, "Stand") }, { false, "Unknown spot" })
		check.eq({ w.Bot.canDeploy(profile, "Stage9") }, { false, "Unknown spot" })
		profile.pizzeria = true
		check.eq({ w.Bot.canDeploy(profile, "Stage3") }, { true })
		profile.bots[1].powered = false
		check.eq({ w.Bot.canDeploy(profile, "Pad3") }, { false, "Power it on first" })
	end,

	["resolveSpots fixes duplicates and locked stage spots"] = function()
		local w = build()
		local bots = { record("a", "Stand"), record("b", "Stand"), record("c", "Stage1"), record("d", "Pad1"), record("e", "Pad1") }
		local unplaced = w.Bot.resolveSpots(bots, false)
		check.eq(unplaced, 0)
		local seen: { [string]: boolean } = {}
		for _, bot in bots do
			check.truthy(not seen[bot.spot], "unique spot " .. bot.spot)
			seen[bot.spot] = true
			check.truthy(string.sub(bot.spot, 1, 5) ~= "Stage", "no stage without pizzeria")
		end
		check.eq(bots[1].spot, "Stand")
		check.eq(bots[4].spot, "Pad1")
	end,

	["settlePower switches off unbootable or over-limit bots"] = function()
		local w = build()
		local profile: any = {
			fuseLevel = 1,
			bots = {
				record("a", "Stand", STARTER, { powered = true }),
				record("b", "Pad1", { Frame = "frame_small" }, { powered = true }), -- not bootable
				record("c", "Pad2", STARTER, { powered = true }),
			},
		}
		local giant = { Frame = "frame_giant", Core = "core_titan", Motor = "motor_giant", Eyes = "eyes_spot", Voice = "voice_stadium", Head = "bruno_head", Body = "bruno_body", ArmL = "bruno_arm", ArmR = "bruno_arm", LegL = "bruno_leg", LegR = "bruno_leg" }
		table.insert(profile.bots, record("d", "Pad3", giant, { powered = true }))
		w.Bot.settlePower(profile)
		check.eq(profile.bots[1].powered, true)
		check.eq(profile.bots[2].powered, false)
		check.eq(profile.bots[3].powered, true)
		check.eq(profile.bots[4].powered, false, "over the 400W fuse")
	end,

	["install builds a bot from a frame, then parts fill the slots"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local profile = w.DataService.get(p)
			check.eq(modelCount(w, p), 0)
			w.Carry.give(p, "frame_small")
			check.eq(w.Build.install(p).ok, true)
			check.eq(w.Carry.peek(p), nil)
			check.eq(#profile.bots, 1)
			local bot = standOf(w, p)
			check.eq(bot.parts, { Frame = "frame_small" })
			check.eq(bot.eyeColor, 1)
			check.eq(modelCount(w, p), 1)
			check.truthy(w.Bot.modelFor(bot.id) ~= nil, "modelFor")
			check.eq(goals[1], { event = "installed", data = "Frame" })
			for _, id in { "core_pocket", "motor_small", "eyes_bulb", "scrap_head", "scrap_body", "scrap_arm", "scrap_arm", "scrap_leg", "scrap_leg" } do
				w.Carry.give(p, id)
				check.eq(w.Build.install(p).ok, true, id)
			end
			check.eq(w.BotRules.missing(bot.parts), {})
			check.eq(goals[#goals].event, "slots_filled")
			check.eq(modelCount(w, p), 1, "one model, rebuilt in place")
			check.eq(bot.parts.ArmL, "scrap_arm")
			check.eq(bot.parts.ArmR, "scrap_arm")
			check.eq(everything(w, p), 10)
		end)
	end,

	["install is refused with the reason and the part stays in hand"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			w.Carry.give(p, "core_pocket")
			local r = w.Build.install(p) -- no frame yet
			check.eq(r.ok, false)
			check.eq(r.reason, "Install a frame first")
			check.eq(w.Carry.peek(p), "core_pocket")
			check.eq(lastToast(), "Install a frame first")
			w.Carry.take(p)
			check.eq(w.Build.install(p).ok, false, "empty hands")
			local q = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small" }))
			end)
			w.Carry.give(q, "motor_standard")
			check.eq(w.Build.install(q).reason, "Wrong size: Standard part, Small frame")
			check.eq(w.Carry.peek(q), "motor_standard")
			check.eq(standOf(w, q).parts, { Frame = "frame_small" })
		end)
	end,

	["swap with full hands: the old part comes back to the hands, nothing lost"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			w.Carry.give(p, "core_ember")
			local before = everything(w, p)
			check.eq(w.Build.install(p).ok, true)
			check.eq(standOf(w, p).parts.Core, "core_ember")
			check.eq(w.Carry.peek(p), "core_pocket", "old part is in the hands now")
			check.eq(everything(w, p), before, "conserved")
		end)
	end,

	["swap when the hands cannot take the old part sends it to the shelf"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			w.Carry.give(p, "core_ember")
			local before = everything(w, p)
			p.humanoid.Health = 0 -- dead: give() will refuse after the part leaves the hands
			check.eq(w.Build.install(p).ok, true)
			check.eq(standOf(w, p).parts.Core, "core_ember")
			check.eq(w.Carry.peek(p), nil)
			check.eq(w.DataService.get(p).inventory.core_pocket, 1)
			check.eq(everything(w, p), before)
		end)
	end,

	["a frame install while a stand bot exists swaps the frame, no second bot"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			w.Carry.give(p, "frame_standard")
			check.eq(w.Build.install(p).ok, true)
			check.eq(#w.DataService.get(p).bots, 1)
			check.eq(standOf(w, p).parts.Frame, "frame_standard")
			check.eq(w.Carry.peek(p), "frame_small")
			check.eq(modelCount(w, p), 1)
			-- with size-locked parts installed the swap is refused and nothing moves
			w.Carry.take(p)
			standOf(w, p).parts.Motor = "motor_standard"
			w.Carry.give(p, "frame_small")
			local r = w.Build.install(p)
			check.eq(r.reason, "Remove costume and motors first")
			check.eq(standOf(w, p).parts.Frame, "frame_standard")
			check.eq(w.Carry.peek(p), "frame_small")
		end)
	end,

	["remove with full hands is refused and the bot is untouched"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			w.Carry.give(p, "eyes_bulb")
			local r = w.Build.removeSlot(p, "Core")
			check.eq(r.ok, false)
			check.eq(r.reason, "Hands full — store it first")
			check.eq(standOf(w, p).parts.Core, "core_pocket")
			check.eq(w.Carry.peek(p), "eyes_bulb")
		end)
	end,

	["remove puts the part in hand; bad slot names are rejected"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			for _, bad in { "", "Bogus", 5, false, { "Core" }, "core" } do
				check.eq(w.Build.removeSlot(p, bad).ok, false)
			end
			check.eq(w.Build.removeSlot(p, "Eyes").reason, "Nothing installed there")
			local before = everything(w, p)
			check.eq(w.Build.removeSlot(p, "Core").ok, true)
			check.eq(w.Carry.peek(p), "core_pocket")
			check.eq(standOf(w, p).parts.Core, nil)
			check.eq(everything(w, p), before)
		end)
	end,

	["removing the frame of a bot with other parts is refused; the lone frame deletes the bot"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			local r = w.Build.removeSlot(p, "Frame")
			check.eq(r.reason, "Remove the other parts first")
			check.eq(standOf(w, p).parts.Frame, "frame_small")
			check.eq(w.Carry.peek(p), nil)
			check.eq(w.Build.removeSlot(p, "Core").ok, true)
			w.Carry.store(p)
			check.eq(w.Build.removeSlot(p, "Frame").ok, true)
			check.eq(w.Carry.peek(p), "frame_small")
			check.eq(#w.DataService.get(p).bots, 0)
			check.eq(modelCount(w, p), 0)
			check.eq(standOf(w, p), nil)
			check.eq(everything(w, p), 2)
		end)
	end,

	["removing from a click detector uses the server's slot and the owner only"] = function()
		inCase(function()
			local w = build()
			local before = #loader.clicks
			local owner = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			local thief = join(w)
			check.truthy(#loader.clicks > before, "click detectors on the stand bot")
			local core: any
			for i = before + 1, #loader.clicks do
				local d = loader.clicks[i]
				if d.Parent:GetAttribute("Slot") == "Core" then
					core = d
				end
			end
			check.truthy(core, "a detector on the core")
			loader.click(core, thief)
			check.eq(standOf(w, owner).parts.Core, "core_pocket")
			check.eq(w.Carry.peek(thief), nil)
			loader.click(core, owner)
			check.eq(standOf(w, owner).parts.Core, nil)
			check.eq(w.Carry.peek(owner), "core_pocket")
		end)
	end,

	["a powered bot cannot be edited, unplugged or have its frame swapped"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER, { plugged = true, powered = true }))
			end)
			w.Carry.give(p, "core_ember")
			check.eq(w.Build.install(p).reason, "Power off first")
			w.Carry.take(p)
			check.eq(w.Build.removeSlot(p, "Core").reason, "Power off first")
			check.eq(w.Build.togglePlug(p).reason, "Power off first")
			w.Carry.give(p, "frame_standard")
			check.eq(w.Build.install(p).reason, "Power off first")
			check.eq(standOf(w, p).parts.Core, "core_pocket")
			check.eq(standOf(w, p).parts.Frame, "frame_small")
			check.eq(standOf(w, p).plugged, true)
		end)
	end,

	["power on needs the plug, a complete bot and a circuit with room"] = function()
		inCase(function()
			local w = build()
			local heavy = { Frame = "frame_giant", Motor = "motor_giant", Eyes = "eyes_spot" }
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER))
				table.insert(profile.bots, record("h", "Pad1", heavy, { powered = true }))
			end)
			local profile = w.DataService.get(p)
			profile.bots[2].powered = true -- the deployed bot is running (spawnAll would have settled an unbootable one)
			check.eq(w.Build.togglePower(p).reason, "Plug it in first")
			check.eq(w.Build.togglePlug(p).ok, true)
			check.truthy(w.PlotService.get(p).model:FindFirstChild("PowerCable", true) ~= nil, "cable drawn")
			-- circuit: 490W already drawn by the deployed bot, fuse level 1 holds 400W
			check.eq(w.Bot.circuitDraw(p), 490)
			check.eq(w.Build.togglePower(p).reason, "Circuit overloaded: upgrade the fuse box")
			check.eq(standOf(w, p).powered, false)
			check.eq(#goals, 0)
			profile.fuseLevel = 2 -- 900W
			check.eq(w.Build.togglePower(p).ok, true)
			check.eq(standOf(w, p).powered, true)
			check.eq(#broadcasts, 1, "boot Fx goes to every client so visitors see it too")
			check.eq(broadcasts[1].kind, "boot")
			check.eq(broadcasts[1].botId, "x")
			check.eq(w.Bot.circuitDraw(p), 490 + w.BotRules.powerDraw(STARTER))
			check.eq(goals[1].event, "powered_on")
			check.eq(#goals, 1, "a scrap set is no character set")
		end)
	end,

	["power on rejects an incomplete bot and overloaded core; off is always allowed"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }, { plugged = true }))
			end)
			local r = w.Build.togglePower(p)
			check.truthy(string.find(r.reason or "", "Missing:", 1, true), "missing parts reason")
			-- R1: turbo motor + spot eyes + stadium voice on a pocket core overloads the core
			local bot = standOf(w, p)
			bot.parts = table.clone(STARTER)
			bot.parts.Motor = "motor_small_turbo"
			bot.parts.Eyes = "eyes_spot"
			bot.parts.Voice = "voice_stadium"
			r = w.Build.togglePower(p)
			check.truthy(string.find(r.reason or "", "Core overloaded", 1, true), r.reason)
			bot.parts = table.clone(STARTER)
			check.eq(w.Build.togglePower(p).ok, true)
			check.eq(w.Build.togglePower(p).ok, true)
			check.eq(bot.powered, false)
			check.eq(w.Bot.circuitDraw(p), 0)
		end)
	end,

	["deploy: power, spot string, pizzeria lock, occupied spot"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER, { plugged = true }))
				table.insert(profile.bots, record("o", "Pad2", STARTER))
			end)
			local profile = w.DataService.get(p)
			check.eq(w.Bot.deploy(p, "Pad1").reason, "Power it on first")
			check.eq(w.Build.togglePower(p).ok, true)
			for _, bad in { "", "Pad9", "Stage0", "Stand", "pad1", 5, 0 / 0, false, { "Pad1" }, string.rep("Pad1", 50) } do
				check.eq(w.Bot.deploy(p, bad).ok, false)
			end
			check.eq(standOf(w, p).id, "x")
			check.eq(w.Bot.deploy(p, "Pad2").reason, "That spot is taken")
			check.eq(w.Bot.deploy(p, "Stage1").reason, "Open your pizzeria first")
			check.eq(standOf(w, p).id, "x")
			check.eq(w.Bot.deploy(p, "Pad1").ok, true)
			check.eq(profile.bots[1].spot, "Pad1")
			check.eq(standOf(w, p), nil)
			check.eq(goals[#goals], { event = "deployed", data = "Pad1" })
			check.eq(poses[w.Bot.modelFor("x")].Position.X, 4, "moved to the Pad1 marker")
			check.eq(profile.bots[1].powered, true, "still powered while deployed")
		end)
	end,

	["deploy to a stage spot works with a pizzeria and the remote is guarded"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				profile.pizzeria = true
				table.insert(profile.bots, record("x", "Stand", STARTER, { plugged = true, powered = true }))
			end)
			local invoke = w.remotes.Deploy.OnServerInvoke
			check.eq(invoke(p, "Stage2").ok, true)
			check.eq(w.DataService.get(p).bots[1].spot, "Stage2")
			check.eq(invoke(p, "Stage2").ok, false, "nothing on the stand now")
			check.eq(invoke(p, nil).ok, false)
			-- spam: the rate limit drops the burst
			local refused = 0
			for _ = 1, 30 do
				if invoke(p, "Pad1").reason == "Slow down" then
					refused += 1
				end
			end
			check.truthy(refused > 15, "rate limit kicks in")
		end)
	end,

	["bring back needs an empty stand and keeps powered and plugged"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("d", "Pad1", STARTER, { plugged = true, powered = true }))
				table.insert(profile.bots, record("s", "Stand", STARTER))
			end)
			local before = #loader.prompts
			check.eq(w.Bot.retrieve(p, "d").reason, "The stand is busy: bring that bot off first")
			check.eq(w.DataService.get(p).bots[1].spot, "Pad1")
			check.eq(w.Bot.retrieve(p, "nope").reason, "Bot not found")
			check.eq(w.Bot.retrieve(p, 7).reason, "Bot not found")
			check.eq(w.Bot.retrieve(p, "s").reason, "It's already on the stand")
			w.Build.removeSlot(p, "Core") -- take parts off the stand bot down to nothing, then its frame
			w.Carry.store(p)
			for _, slot in { "Eyes", "Motor", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" } do
				check.eq(w.Build.removeSlot(p, slot).ok, true, slot)
				w.Carry.store(p)
			end
			check.eq(w.Build.removeSlot(p, "Frame").ok, true)
			w.Carry.store(p)
			check.eq(standOf(w, p), nil)
			-- the deployed bot's prompt (an exploiter could fire it too) brings it back
			local bring: any
			for i = #loader.prompts, 1, -1 do
				if loader.prompts[i].Name == "BringBackPrompt" then
					bring = loader.prompts[i]
					break
				end
			end
			check.truthy(bring and #loader.prompts > before - 1, "bring back prompt exists")
			local other = join(w)
			loader.fire(bring, other)
			check.eq(w.DataService.get(p).bots[1].spot, "Pad1", "someone else cannot bring it back")
			loader.fire(bring, p)
			local bot = standOf(w, p)
			check.eq(bot.id, "d")
			check.eq(bot.powered, true)
			check.eq(bot.plugged, true)
		end)
	end,

	["editing a deployed bot is impossible: the stand bot is the only target"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("d", "Pad1", STARTER, { plugged = true }))
			end)
			check.eq(standOf(w, p), nil)
			w.Carry.give(p, "core_ember")
			check.eq(w.Build.install(p).reason, "Install a frame first", "a part cannot reach the deployed bot")
			check.eq(w.DataService.get(p).bots[1].parts.Core, "core_pocket")
			w.Carry.take(p)
			check.eq(w.Build.removeSlot(p, "Core").reason, "Nothing on the stand")
			check.eq(w.Build.setEyeColor(p, 3).reason, "Nothing on the stand")
			check.eq(w.Build.togglePower(p).reason, "Nothing on the stand")
		end)
	end,

	["eye color validates the index and applies to the stand bot"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER))
			end)
			for _, bad in { 0 / 0, 0, 13, 1.5, -1, math.huge, "3", false, { 3 } } do
				check.eq(w.Build.setEyeColor(p, bad).ok, false)
			end
			check.eq(standOf(w, p).eyeColor, 1)
			check.eq(w.Build.setEyeColor(p, 7).ok, true)
			check.eq(standOf(w, p).eyeColor, 7)
		end)
	end,

	["rename stores the filtered text, never the raw one"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER))
			end)
			filter.map = function(text: string): string return (string.gsub(text, "heck", "####")) end
			check.eq(w.Build.rename(p, "  heckler  ").ok, true)
			check.eq(standOf(w, p).name, "####ler")
		end)
	end,

	["rename when the filter fails is refused and keeps the old name"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER, { name = "Old" }))
			end)
			filter.fail = true
			local r = w.Build.rename(p, "Fresh")
			check.eq(r.ok, false)
			check.eq(r.reason, "Couldn't check that name, try again")
			check.eq(standOf(w, p).name, "Old")
			check.eq(lastToast(), "Couldn't check that name, try again")
		end)
	end,

	["rename rejects bad names before any filter call, and spam is limited"] = function()
		-- a fresh player per input: the rate limiter (burst 2) must not be what refuses them
		for _, bad in { "", "   ", string.rep("a", 21), "a\0b", "x\u{202E}y", 5, false, { "a" }, string.rep("é", 100) } do
			inCase(function()
				local w = build()
				local p = join(w, function(profile: any)
					table.insert(profile.bots, record("x", "Stand", STARTER, { name = "Old" }))
				end)
				filter.fail = true -- a filter call would show as "Couldn't check that name"
				local r = w.Build.rename(p, bad)
				check.eq(r.ok, false)
				check.eq(r.reason, "That name won't work (1-20 letters, no odd characters)", "input: " .. tostring(bad))
				check.eq(standOf(w, p).name, "Old")
			end)
		end
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER))
			end)
			local refused = 0
			for _ = 1, 20 do
				if w.Build.rename(p, "Spam").reason == "Slow down" then
					refused += 1
				end
			end
			check.truthy(refused >= 17, "rename burst is 2")
		end)
	end,

	["leaving while the filter is pending writes nothing"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER, { name = "Old" }))
			end)
			local profile = w.DataService.get(p)
			filter.hold = true
			local result: any
			local co = coroutine.create(function()
				result = w.Build.rename(p, "Late")
			end)
			coroutine.resume(co)
			filter.hold = false
			coroutine.wrap(function()
				w.DataService.release(p)
			end)()
			coroutine.resume(co)
			check.eq(result.ok, false)
			check.eq(profile.bots[1].name, "Old")
		end)
	end,

	["another player's stand, socket and lever do nothing"] = function()
		inCase(function()
			local w = build()
			local owner = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER))
			end)
			local thief = join(w)
			local set = w.promptsOf[1]
			w.Carry.give(thief, "frame_small")
			loader.fire(set.StandPrompt, thief)
			loader.fire(set.PlugPrompt, thief)
			loader.fire(set.PowerPrompt, thief)
			check.eq(w.Carry.peek(thief), "frame_small")
			check.eq(standOf(w, owner).plugged, false)
			check.eq(#w.DataService.get(thief).bots, 0)
			-- the owner can use them
			loader.fire(set.PlugPrompt, owner)
			check.eq(standOf(w, owner).plugged, true)
			loader.fire(set.PowerPrompt, owner)
			check.eq(standOf(w, owner).powered, true)
			-- a visitor cannot change the owner's eye color or name through remotes either: they act
			-- on the caller's own stand
			check.eq(w.Build.setEyeColor(thief, 5).reason, "Nothing on the stand")
		end)
	end,

	["stand prompt text follows the hands"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			local prompt = w.promptsOf[1].StandPrompt
			check.eq(prompt.attrs.Active, false)
			check.eq(prompt.attrs.InstallSlot, nil)
			w.Carry.give(p, "core_ember")
			check.eq(prompt.ActionText, "Swap Ember Core")
			check.eq(prompt.attrs.Active, true)
			check.eq(prompt.attrs.InstallSlot, "Core")
			w.Carry.take(p)
			check.eq(prompt.attrs.Active, false)
			check.eq(prompt.attrs.InstallSlot, nil, "cleared with empty hands")
			w.Carry.give(p, "motor_standard")
			check.eq(prompt.ActionText, "Wrong size: Standard part, Small frame")
			check.eq(prompt.ObjectText, "Standard Servo")
			check.eq(prompt.attrs.Active, true, "the reason is readable in play")
			check.eq(prompt.attrs.InstallSlot, nil, "no glow for a refused part")
			-- triggering the visible refusal refuses server-side with a toast
			loader.fire(prompt, p)
			check.eq(lastToast(), "Wrong size: Standard part, Small frame")
			check.eq(w.Carry.peek(p), "motor_standard")
			w.Carry.take(p)
			w.Carry.give(p, "eyes_bulb")
			check.eq(prompt.attrs.InstallSlot, "Eyes")
			w.DataService.release(p)
			check.eq(prompt.attrs.InstallSlot, nil, "cleared when release starts")
			check.eq(prompt.attrs.Active, false)
		end)
	end,

	["the plug prompt explains why it cannot unplug a powered bot"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("x", "Stand", STARTER, { plugged = true }))
			end)
			local plug = w.promptsOf[1].PlugPrompt
			check.eq(plug.ActionText, "Unplug")
			w.Build.togglePower(p)
			check.eq(plug.ActionText, "Power off first")
			check.eq(plug.attrs.Active, true)
			loader.fire(plug, p)
			check.eq(lastToast(), "Power off first")
			check.eq(standOf(w, p).plugged, true)
		end)
	end,

	["stand prompts use E/F/R/H, gamepad X/Y/L1/R1, and always show; G stays free"] = function()
		local set = build().promptsOf[1]
		local always = roblox.Enum.ProximityPromptExclusivity.AlwaysShow
		local expect = {
			StandPrompt = { roblox.Enum.KeyCode.E, roblox.Enum.KeyCode.ButtonX },
			DeployPrompt = { roblox.Enum.KeyCode.F, roblox.Enum.KeyCode.ButtonY },
			EyeColorPrompt = { roblox.Enum.KeyCode.R, roblox.Enum.KeyCode.ButtonL1 },
			NamePrompt = { roblox.Enum.KeyCode.H, roblox.Enum.KeyCode.ButtonR1 },
		}
		for name, keys in expect do
			check.truthy(set[name].KeyboardKeyCode == keys[1], name .. " key")
			check.truthy(set[name].GamepadKeyCode == keys[2], name .. " gamepad")
			check.truthy(set[name].Exclusivity == always, name .. " exclusivity")
		end
		for _, prompt in set do
			check.truthy(prompt.KeyboardKeyCode ~= roblox.Enum.KeyCode.G, "G is the Store key")
		end
	end,

	["power on at exactly the fuse capacity is allowed, one watt over is refused"] = function()
		local w = build()
		local B = w.Build
		local level = w.Config.FUSE_LEVELS[1]
		local original = level.capacity
		local filler = { Frame = "frame_standard", Motor = "motor_standard", Eyes = "eyes_spot" } -- 130 W
		local own = w.BotRules.powerDraw(STARTER)
		local others = w.BotRules.powerDraw(filler)
		check.eq(others, 130)
		local function profileFor(): any
			return {
				fuseLevel = 1,
				bots = {
					record("s", "Stand", STARTER, { plugged = true }),
					record("f", "Pad1", filler, { powered = true }),
				},
			}
		end
		for _, case in {
			{ capacity = own + others, allowed = true, label = "exactly at capacity" },
			{ capacity = own + others + 1, allowed = true, label = "1 W under capacity" },
			{ capacity = own + others - 1, allowed = false, label = "1 W over capacity" },
		} do
			level.capacity = case.capacity
			local profile = profileFor()
			local ok, reason = B.canPowerOn(profile, profile.bots[1])
			level.capacity = original
			check.eq(ok, case.allowed, case.label)
			if not case.allowed then
				check.eq(reason, "Circuit overloaded: upgrade the fuse box")
			end
		end
		check.eq(level.capacity, original)
	end,

	["leaving with a bot on the stand and bots deployed keeps every record"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("s", "Stand", STARTER, { plugged = true }))
				table.insert(profile.bots, record("d", "Pad1", STARTER, { plugged = true, powered = true }))
			end)
			local profile = w.DataService.get(p)
			check.eq(modelCount(w, p), 2)
			w.Carry.give(p, "core_ember")
			w.DataService.release(p)
			check.eq(modelCount(w, p), 0, "models despawned before the plot is freed")
			check.eq(#profile.bots, 2)
			check.eq(profile.bots[1].parts.Core, "core_pocket")
			check.eq(profile.inventory.core_ember, 1, "the carried part is on the shelf")
			check.eq(w.PlotService.get(p).model:FindFirstChild("PowerCable", true), nil)
			check.eq(w.promptsOf[1].StandPrompt.attrs.Active, false)
			-- BindToClose after PlayerRemoving: second release is harmless
			w.DataService.release(p)
			w.Bot.despawnAll(p)
			-- every handler now refuses without touching anything
			check.eq(w.Build.togglePower(p).ok, false)
			check.eq(w.Bot.deploy(p, "Pad2").ok, false)
			check.eq(w.Build.removeSlot(p, "Core").ok, false)
			check.eq(w.Build.install(p).ok, false)
			check.eq(profile.bots[1].parts.Core, "core_pocket")
		end)
	end,

	["a bot removed during release cannot lose the part"] = function()
		inCase(function()
			local w = build()
			local p = join(w, function(profile: any)
				table.insert(profile.bots, record("s", "Stand", { Frame = "frame_small", Core = "core_pocket" }))
			end)
			local profile = w.DataService.get(p)
			local before = everything(w, p)
			w.DataService.release(p)
			check.eq(w.Build.removeSlot(p, "Core").ok, false)
			check.eq(profile.bots[1].parts.Core, "core_pocket", "still on the bot, which is saved")
			check.eq(w.Carry.peek(p), nil)
			check.eq(everything(w, p, profile), before)
		end)
	end,

	["a rejoining owner gets models back and a previous owner's bots never leak"] = function()
		inCase(function()
			local w = build()
			local first = join(w, function(profile: any)
				profile.pizzeria = true
				table.insert(profile.bots, record("s", "Stand", STARTER))
				table.insert(profile.bots, record("d", "Stage1", STARTER, { plugged = true, powered = true }))
				table.insert(profile.bots, record("e", "Stage1", STARTER)) -- damaged save: same spot twice
			end)
			check.eq(modelCount(w, first), 3)
			local seen: { [string]: boolean } = {}
			for _, bot in w.DataService.get(first).bots do
				check.truthy(not seen[bot.spot], "unique spot after load")
				seen[bot.spot] = true
			end
			local plot = w.PlotService.get(first).model
			coroutine.wrap(function()
				w.DataService.release(first)
			end)()
			w.PlotService.release(first)
			check.eq(#plot:FindFirstChild("Bots"):GetChildren(), 0)
			local second = join(w)
			check.eq(modelCount(w, second), 0)
		end)
	end,

	["the late-bound goal notify reaches GoalService, and a throwing GoalService does not stop the work"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			-- normal: the real helper reaches the stub's notify and warns about nothing
			local reached = 0
			local goal = loader.load("src/server/Services/GoalService.luau")
			local original = goal.notify
			goal.notify = function()
				reached += 1
			end
			w.realNotify(p, "installed", "Frame")
			check.eq(reached, 1, "GoalService.notify was called")
			check.eq(#loader.warnings, 0, "no warning in the normal case")
			-- throwing notify: warned about, and the caller carries on
			goal.notify = function()
				error("goal boom")
			end
			local done = false
			w.realNotify(p, "installed", "Frame")
			done = true
			goal.notify = original
			check.truthy(done, "operation completed")
			local warned = false
			for _, text in loader.warnings do
				if string.find(text, "[BotService] goal notify failed", 1, true) then
					warned = true
				end
			end
			check.truthy(warned, "the failure is reported")
			loader.warnings = {}
		end)
	end,
}
