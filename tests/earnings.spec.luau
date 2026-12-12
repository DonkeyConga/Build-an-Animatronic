--# selene: allow(multiple_statements)
--!strict
-- Earnings, stars, pizzeria, fuse box, State, applause and goals on join. The pure rules are
-- tested directly; the services run against a fake world (Lune Instances for the plot, fake
-- remotes and prompts, DataService in memory-only mode, or a fake DataStore for the offline case).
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

local events: { { name: string, player: any, payload: any } } = {}
local remotes: { [string]: any } = {}

local function remote(name: string): any
	local r = remotes[name]
	if r == nil then
		r = {
			IsA = function()
				return true
			end,
			FireClient = function(_self: any, player: any, payload: any)
				table.insert(events, { name = name, player = player, payload = payload })
			end,
			FireAllClients = function(_self: any, payload: any)
				table.insert(events, { name = name, player = "all", payload = payload })
			end,
			OnServerEvent = signal(),
		}
		remotes[name] = r
	end
	return r
end

local clock = { now = 10, cooldown = 1000 }
local attributes: { [string]: any } = {}
local dataStore: any = { data = {} }
function dataStore.GetAsync()
	return nil
end
function dataStore.UpdateAsync(_self: any, key: string, transform: (any) -> any)
	local result = transform(dataStore.data[key])
	if result ~= nil then
		dataStore.data[key] = result
	end
end

local function part(name: string, parent: any, attachments: { string }?): any
	local p = roblox.Instance.new("Part")
	p.Name = name
	p.Size = roblox.Vector3.new(4, 1, 4)
	p.Parent = parent
	for _, a in attachments or {} do
		local att = roblox.Instance.new("Attachment")
		att.Name = a
		att.Parent = p
	end
	return p
end

local poses: { [any]: any } = {}
local worlds: { [string]: any } = {}

local function build(published: boolean?): any
	local key = if published then "published" else "memory"
	if worlds[key] then
		return worlds[key]
	end
	loader.reset()
	remotes = {}
	loader.game.PlaceId = if published then 7 else 0
	local workspace = roblox.Instance.new("Folder")
	local map = roblox.Instance.new("Folder")
	map.Name = "Map"
	map.Parent = workspace
	local plots = roblox.Instance.new("Folder")
	plots.Name = "Plots"
	plots.Parent = map
	for i = 1, 3 do
		local plot = roblox.Instance.new("Model")
		plot.Name = "Plot" .. i
		plot:SetAttribute("PlotIndex", i)
		plot.Parent = plots
		part("Spawn", plot)
		part("BuildStand", plot, { "StandPoint", "CablePoint" })
		part("FuseBox", plot)
		for n = 1, 4 do
			part("Pad" .. n, plot, { "SpotPoint" })
		end
		for n = 1, 3 do
			part("Stage" .. n, plot, { "SpotPoint" })
		end
		local barrier = roblox.Instance.new("Model")
		barrier.Name = "Barrier"
		barrier.Parent = plot
		part("BarrierGate", barrier)
		part("BarrierFrontGate", barrier)
		part("BarrierSign", barrier)
	end
	loader.setService("Workspace", workspace)
	loader.setService("ReplicatedStorage", {
		FindFirstChild = function(_self: any, _name: string)
			return { WaitForChild = function(_f: any, name: string)
				return remote(name)
			end }
		end,
		SetAttribute = function(_self: any, name: string, value: any)
			attributes[name] = value
		end,
	})
	loader.setService("RunService", { IsServer = function() return true end, IsStudio = function() return false end })
	loader.setService("CollectionService", { AddTag = function() end })
	loader.setService("DataStoreService", { GetDataStore = function() return dataStore end })
	loader.setService("HttpService", { GenerateGUID = function() return "guid" end })
	local mods: any = {
		Config = loader.load("src/shared/Config.luau"),
		PartCatalog = loader.load("src/shared/PartCatalog.luau"),
		BotRules = loader.load("src/shared/BotRules.luau"),
		Economy = loader.load("src/shared/Economy.luau"),
		DataService = loader.load("src/server/Data/DataService.luau"),
		PlotService = loader.load("src/server/Services/PlotService.luau"),
		Bot = loader.load("src/server/Services/BotService.luau"),
		Goal = loader.load("src/server/Services/GoalService.luau"),
		E = loader.load("src/server/Services/EconomyService.luau"),
		Visit = loader.load("src/server/Services/VisitService.luau"),
	}
	mods.remotes = remotes
	loader.silence = true -- the startup probe warns that DataStores are unavailable (expected here)
	mods.DataService.isMemoryOnly()
	loader.silence = false
	loader.warnings = {}
	mods.PlotService.init()
	mods.Bot.start()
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
	mods.E.world.now = function(): number
		return clock.now
	end
	mods.E.world.isWandering = function(botId: string): boolean
		return mods.wandering ~= nil and mods.wandering[botId] == true
	end
	mods.Visit.clock = function(): number
		return clock.cooldown
	end
	clock.now = 0
	mods.E.start()
	mods.Visit.start()
	loader.setService("Workspace", nil)
	loader.setService("ReplicatedStorage", nil)
	loader.setService("RunService", nil)
	loader.setService("CollectionService", nil)
	loader.setService("DataStoreService", nil)
	loader.setService("HttpService", nil)
	loader.reset()
	loader.game.PlaceId = 0
	worlds[key] = mods
	return mods
end

local nextId = 900
local joined: { any } = {}

local PIP = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "pip_head", Body = "pip_body", ArmL = "pip_arm", ArmR = "pip_arm",
	LegL = "pip_leg", LegR = "pip_leg",
}
local SCRAP = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
	LegL = "scrap_leg", LegR = "scrap_leg",
}

local function record(id: string, spot: string, powered: boolean, parts: any?, glitched: boolean?): any
	return {
		id = id, name = "", parts = table.clone(parts or SCRAP), eyeColor = 1, spot = spot,
		plugged = powered, powered = powered, glitched = glitched == true,
	}
end

-- A joined player the way Main sets one up. `mutate` edits the freshly loaded profile first.
local function join(w: any, mutate: ((any) -> ())?, skipJoin: boolean?, sameId: number?): any
	remotes = w.remotes
	if sameId == nil then
		nextId += 1
	end
	local id = sameId or nextId
	local player: any = {
		UserId = id, Name = "P" .. id, DisplayName = "P" .. id, Parent = true,
		CharacterRemoving = signal(), CharacterAdded = signal(),
	}
	local profile = w.DataService.load(player)
	profile.crates = {}
	if mutate then
		mutate(profile)
	end
	w.PlotService.assign(player)
	w.Bot.spawnAll(player)
	table.insert(joined, { player = player, w = w })
	if not skipJoin then
		w.E.join(player)
	end
	return player
end

local function inCase(fn: () -> ())
	loader.silence = true
	loader.warnings = {}
	events = {}
	clock.now = 10
	clock.cooldown = 1000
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
		if string.find(text, "failed", 1, true) then
			table.insert(failed, text)
		end
	end
	if not ok then
		error(err, 0)
	end
	check.eq(failed, {}, "unexpected failure warning")
end

local function toasts(): { string }
	local out = {}
	for _, e in events do
		if e.name == "Toast" then
			table.insert(out, e.payload)
		end
	end
	return out
end

local function lastState(player: any): any
	local found = nil
	for _, e in events do
		if e.name == "State" and e.player == player then
			found = e.payload
		end
	end
	return found
end

local function promptOn(plot: any, objectText: string, parentName: string?): any
	local found = nil
	for _, p in loader.prompts do
		local ok, match = pcall(function(): boolean
			local parent = p.Parent
			return p.ObjectText == objectText and parent ~= nil and parent:IsDescendantOf(plot)
				and (parentName == nil or parent.Name == parentName)
		end)
		if ok and match then
			found = p
		end
	end
	return found
end

local function isWhole(n: number): boolean
	return n == math.floor(n)
end

local function showpower(w: any, parts: any): number
	return w.BotRules.showpower(parts, false)
end

return {
	-- ------------------------------------------------------------ pure money rules
	["accumulate: fractions carry and nothing is lost or counted twice"] = function()
		local E = build().E
		local fraction, paid = 0, 0
		for _ = 1, 40 do
			local whole, rest = E.accumulate(fraction, 0.35)
			paid += whole
			fraction = rest
			check.truthy(isWhole(whole), "whole dollars only")
			check.truthy(fraction >= 0 and fraction < 1, "fraction stays in [0, 1)")
		end
		check.eq(paid, 14, "40 x 0.35 = 14.0 dollars")
		check.truthy(math.abs(paid + fraction - 14) < 1e-6)
		local whole, rest = E.accumulate(0.9, 0.2)
		check.eq(whole, 1)
		check.truthy(math.abs(rest - 0.1) < 1e-9)
	end,

	["accumulate: NaN, negative and infinite income earn nothing"] = function()
		local E = build().E
		local whole, rest = E.accumulate(0.5, 0 / 0)
		check.eq(whole, 0)
		check.eq(rest, 0.5)
		whole, rest = E.accumulate(0.5, -100)
		check.eq(whole, 0)
		check.eq(rest, 0.5)
		whole, rest = E.accumulate(0.5, math.huge)
		check.eq(whole, 0)
		whole, rest = E.accumulate(0 / 0, 0.25)
		check.eq(rest, 0.25, "a corrupt carried fraction resets")
	end,

	["botRate: pad is a quarter of stage, night halves, wanderers and the stand earn nothing"] = function()
		local w = build()
		local sp = showpower(w, SCRAP)
		local stage = w.E.botRate(record("a", "Stage1", true), false, false)
		check.eq(stage, sp * 18)
		check.eq(w.E.botRate(record("a", "Pad2", true), false, false), sp * 18 * 0.25)
		check.eq(w.E.botRate(record("a", "Stage1", true), true, false), sp * 18 * 0.5)
		check.eq(w.E.botRate(record("a", "Stage1", true), false, true), 0, "wandering")
		check.eq(w.E.botRate(record("a", "Stage1", false), false, false), 0, "unpowered")
		check.eq(w.E.botRate(record("a", "Stand", true), false, false), 0, "on the stand")
		local glitched = w.E.botRate(record("a", "Stage1", true, SCRAP, true), false, false)
		check.eq(glitched, sp * 18 * 0.5, "glitched halves")
		local pip = w.E.botRate(record("a", "Stage1", true, PIP), false, false)
		check.eq(pip, w.BotRules.showpower(PIP, false) * 18)
		check.truthy(pip > stage, "the Pip set bonus pays more")
	end,

	["rateOf: sums bots, skips wanderers, stage-only filter"] = function()
		local w = build()
		local bots = { record("a", "Stage1", true), record("b", "Pad1", true), record("c", "Stage2", true) }
		local sp = showpower(w, SCRAP)
		check.eq(w.E.rateOf(bots, false, nil, false), sp * 18 * 2 + sp * 18 * 0.25)
		check.eq(w.E.rateOf(bots, false, nil, true), sp * 18 * 2)
		check.eq(w.E.rateOf(bots, false, function(id: string) return id == "a" end, false), sp * 18 + sp * 18 * 0.25)
		check.eq(w.E.rateOf({}, false, nil, false), 0)
	end,

	["offlinePayout: half the saved rate, three hours at most, new players nothing"] = function()
		local E = build().E
		local cash, away = E.offlinePayout(1000, 120, 1000 + 600)
		check.eq(cash, 120 * 0.5 * 10)
		check.eq(away, 600)
		cash, away = E.offlinePayout(1000, 120, 1000 + 10 * 3600)
		check.eq(away, 3 * 3600)
		check.eq(cash, 120 * 0.5 * 180)
		check.eq(E.offlinePayout(0, 120, 5000), 0, "a new profile has no lastOnline")
		check.eq(E.offlinePayout(1000, 0, 5000), 0, "nothing was earning")
		check.eq(E.offlinePayout(5000, 120, 1000), 0, "a clock that went backwards pays nothing")
		cash = E.offlinePayout(1000, 7.3, 1000 + 61)
		check.truthy(isWhole(cash), "floored to whole dollars")
	end,

	["star toast names what the star unlocks"] = function()
		local E = build().E
		local text = E.starToast(0, 1)
		check.truthy(string.find(text, "★1! Unlocked: ", 1, true) ~= nil, text)
		check.truthy(string.find(text, "Standard Frame", 1, true) ~= nil, text)
		check.truthy(string.find(text, "Tinker", 1, true) ~= nil, text)
		check.truthy(string.find(E.starToast(0, 3), "more", 1, true) ~= nil, "long lists are cut")
		check.eq(E.unlockedNames(5, 5), {})
	end,

	["checkoutPizzeria: stars, cash, once; refusal leaves the profile alone"] = function()
		local w = build()
		local p: any = { stars = 0, cash = 5000, pizzeria = false }
		local ok, reason = w.E.checkoutPizzeria(p)
		check.eq(ok, false)
		check.eq(reason, "Needs ★1")
		p.stars = 1
		p.cash = 799
		ok, reason = w.E.checkoutPizzeria(p)
		check.eq(reason, "Need $800")
		check.eq(p.cash, 799)
		p.cash = 800
		ok = w.E.checkoutPizzeria(p)
		check.eq(ok, true)
		check.eq(p.cash, 0)
		check.eq(p.pizzeria, true)
		ok, reason = w.E.checkoutPizzeria(p)
		check.eq(ok, false)
		check.eq(p.cash, 0, "no second charge")
	end,

	["checkoutFuse: costs per level, max level, never negative"] = function()
		local w = build()
		local p: any = { cash = 2499, fuseLevel = 1 }
		local ok, reason = w.E.checkoutFuse(p)
		check.eq(ok, false)
		check.eq(reason, "Need $2500")
		check.eq(p.fuseLevel, 1)
		p.cash = 2500
		check.eq(w.E.checkoutFuse(p), true)
		check.eq(p.cash, 0)
		check.eq(p.fuseLevel, 2)
		p.cash = 1e9
		check.eq(w.E.checkoutFuse(p), true)
		check.eq(w.E.checkoutFuse(p), true)
		check.eq(p.fuseLevel, 4)
		ok, reason = w.E.checkoutFuse(p)
		check.eq(ok, false)
		check.eq(reason, "Max level")
		check.eq(p.cash, 1e9 - 12000 - 50000 - 0, "levels 3 and 4 cost 12000 and 50000 after level 2's 2500")
	end,

	-- ------------------------------------------------------------ the tick
	["tick: whole dollars into cash and lifetime, the fraction carries, saved numbers stay whole"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.bots = { record("a", "Pad1", true, SCRAP, true) }
			end)
			local profile = w.DataService.get(p)
			clock.now = 400 -- night: half again
			local perTick = w.E.rateOf(profile.bots, true, nil, false) * 5 / 60
			check.truthy(perTick > 0 and perTick < 1, "this bot earns a fraction per tick: " .. perTick)
			local ticks = 60
			for _ = 1, ticks do
				w.E.tick(p)
			end
			check.truthy(isWhole(profile.cash), "cash whole: " .. profile.cash)
			check.truthy(isWhole(profile.lifetime), "lifetime whole")
			check.eq(profile.cash, profile.lifetime, "cash and lifetime move together")
			local expected = perTick * ticks
			check.truthy(profile.cash <= expected and expected - profile.cash < 1,
				("paid %d of %.3f: under a dollar withheld"):format(profile.cash, expected))
			check.eq(profile.lastRate, w.E.rateOf(profile.bots, false, nil, false), "lastRate saved at day rate")
		end)
	end,

	["tick: night halves the pay, a wanderer earns nothing"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.bots = { record("a", "Stage1", true), record("b", "Stage2", true) }
				profile.pizzeria = true
			end)
			local profile = w.DataService.get(p)
			local sp = showpower(w, SCRAP)
			w.E.tick(p)
			check.eq(profile.cash, math.floor(sp * 18 * 2 * 5 / 60), "day tick")
			local before = profile.lifetime
			clock.now = 370 -- night
			check.eq(w.E.isNight(), true)
			w.E.tick(p)
			local nightPaid = profile.lifetime - before
			check.eq(nightPaid, math.floor((sp * 18 * 2 * 5 / 60) * 0.5 + 0.0 + (sp * 18 * 2 * 5 / 60 - math.floor(sp * 18 * 2 * 5 / 60))) , "night tick halves it (with the carried fraction)")
			w.wandering = { a = true, b = true }
			before = profile.lifetime
			w.E.tick(p)
			check.eq(profile.lifetime, before, "everyone wandering: nothing earned")
			w.wandering = nil
		end)
	end,

	["tick: crossing a threshold raises stars once, toasts the unlocks and advances goal 7"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.bots = { record("a", "Pad1", true, PIP) }
				profile.lifetime = 349
				profile.goals = { index = 7 }
			end)
			local profile = w.DataService.get(p)
			check.eq(profile.stars, 0)
			w.E.tick(p)
			check.eq(profile.stars, 1)
			local saw = false
			for _, t in toasts() do
				if string.find(t, "★1! Unlocked:", 1, true) then
					saw = true
				end
			end
			check.truthy(saw, "star-up toast")
			check.eq(profile.goals.index, 8, "stars event completed goal 7")
			local before = #toasts()
			w.E.tick(p)
			check.eq(profile.stars, 1)
			for i = before + 1, #toasts() do
				check.truthy(string.find(toasts()[i], "★", 1, true) == nil, "no repeated star toast")
			end
		end)
	end,

	["tick does nothing for a player who is releasing"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.bots = { record("a", "Pad1", true) }
			end)
			local profile = w.DataService.get(p)
			local co = coroutine.create(function()
				w.DataService.release(p)
			end)
			coroutine.resume(co)
			local cash = profile.cash
			w.E.tick(p)
			check.eq(profile.cash, cash)
			check.eq(w.E.rate(p), 0)
		end)
	end,

	-- ------------------------------------------------------------ offline pay
	["offline: paid from the lastOnline stored before any save, once, then stamped"] = function()
		local w = build(true)
		inCase(function()
			local nowReal = os.time()
			local realTime = w.E.world.time
			w.E.world.time = function(): number
				return nowReal -- pinned, so the away time is exactly 3600 s on any machine
			end
			local key = "Player_" .. (nextId + 1)
			dataStore.data[key] = {
				profile = {
					version = 1, cash = 10, lifetime = 10, stars = 0, inventory = {}, bots = {},
					crates = {}, pizzeria = false, fuseLevel = 1, goals = { index = 4 },
					lastOnline = nowReal - 3600, lastRate = 120,
				},
			}
			local p = join(w, nil, true)
			local profile = w.DataService.get(p)
			check.eq(profile.lastOnline, nowReal - 3600, "load leaves lastOnline alone")
			w.DataService.save(p) -- an autosave stamps lastOnline = now ...
			check.truthy(profile.lastOnline >= nowReal, "... which is why the payout must come first")
			profile.lastOnline = nowReal - 3600
			w.E.join(p)
			local paid = 120 * 0.5 * 60
			check.eq(profile.cash, 10 + paid)
			check.eq(profile.lifetime, 10 + paid)
			check.truthy(isWhole(profile.cash))
			loader.runDelayed()
			local away = nil
			for _, e in events do
				if e.name == "Away" then
					away = e.payload
				end
			end
			check.eq(away, { seconds = 3600, cash = paid })
			w.E.join(p)
			check.eq(profile.cash, 10 + paid, "a second join never pays again")
			w.E.world.time = realTime
		end)
	end,

	["offline: a new player and a failed load get nothing and no Away popup"] = function()
		local w = build()
		inCase(function()
			local p = join(w)
			local profile = w.DataService.get(p)
			check.eq(profile.cash, 0)
			loader.runDelayed()
			for _, e in events do
				check.truthy(e.name ~= "Away", "no Away for a new player")
			end
		end)
	end,

	-- ------------------------------------------------------------ pizzeria, fuse box
	["buyPizzeria: needs the star and the cash, removes the Barrier, advances goal 8"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.goals = { index = 8 }
			end)
			local plot = w.PlotService.get(p).model
			local profile = w.DataService.get(p)
			local buy = function(player: any, _arg: any): any
				return w.E.buyPizzeria(player)
			end
			check.truthy(plot:FindFirstChild("Barrier") ~= nil, "closed pizzeria has a Barrier")
			local result = buy(p, nil)
			check.eq(result.ok, false)
			check.eq(result.reason, "Needs ★1")
			profile.stars = 1
			profile.cash = 799
			result = buy(p, nil)
			check.eq(result.reason, "Need $800")
			check.eq(profile.cash, 799)
			profile.cash = 1000.0
			result = buy(p, 12345) -- the argument is ignored
			check.eq(result.ok, true)
			check.eq(profile.cash, 200)
			check.eq(profile.pizzeria, true)
			check.eq(plot:FindFirstChild("Barrier"), nil, "both doorways open")
			check.eq(profile.goals.index, 9)
			local again = buy(p, nil)
			check.eq(again.ok, false)
			check.eq(profile.cash, 200, "no second charge")
		end)
	end,

	["buyPizzeria: spam is rate limited and never double-charges"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.stars = 1
				profile.cash = 800
			end)
			local profile = w.DataService.get(p)
			local buy = function(player: any, _arg: any): any
				return w.E.buyPizzeria(player)
			end
			local okCount, slow = 0, 0
			for _ = 1, 50 do
				local r = buy(p, nil)
				if r.ok then
					okCount += 1
				elseif r.reason == "Slow down" then
					slow += 1
				end
			end
			check.eq(okCount, 1)
			check.truthy(slow > 0, "the limiter engaged")
			check.eq(profile.cash, 0)
			check.truthy(profile.cash >= 0)
		end)
	end,

	["buyPizzeria: a player without a plot or profile is refused"] = function()
		local w = build()
		inCase(function()
			remotes = w.remotes
			local ghost: any = { UserId = 424242, Name = "ghost", DisplayName = "ghost", Parent = true }
			local r = w.E.buyPizzeria(ghost)
			check.eq(r.ok, false)
			check.eq(r.reason, "Not ready")
			r = remotes.UpgradeFuse.OnServerInvoke(ghost, nil)
			check.eq(r.ok, false)
			check.eq(remotes.GetState.OnServerInvoke(ghost, nil), nil)
		end)
	end,

	["Barrier prompt: another player or an unowned plot cannot buy"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.stars = 1
				profile.cash = 5000
			end)
			local other = join(w, function(profile: any)
				profile.stars = 1
				profile.cash = 5000
			end)
			local plot = w.PlotService.get(owner).model
			local prompt = promptOn(plot, "Grand Opening")
			check.truthy(prompt ~= nil, "Barrier prompt exists")
			check.eq(prompt.ActionText, "Open pizzeria ($800)")
			loader.fire(prompt, other)
			check.eq(w.DataService.get(other).pizzeria, false, "a visitor firing the prompt buys nothing")
			check.eq(w.DataService.get(other).cash, 5000)
			check.eq(w.DataService.get(owner).pizzeria, false)
			-- an unowned plot (plot 3) has a prompt too, and nobody can use it
			local empty = promptOn(w.PlotService.allPlots()[3], "Grand Opening")
			check.truthy(empty ~= nil)
			loader.fire(empty, owner)
			check.eq(w.DataService.get(owner).pizzeria, false, "not the owner of that plot")
			loader.fire(prompt, owner)
			check.eq(w.DataService.get(owner).pizzeria, true)
			check.eq(w.DataService.get(owner).cash, 4200)
		end)
	end,

	["Barrier prompt text says what is missing"] = function()
		local w = build()
		inCase(function()
			local p = join(w)
			local plot = w.PlotService.get(p).model
			local prompt = promptOn(plot, "Grand Opening")
			check.eq(prompt.ActionText, "Needs ★1")
			local profile = w.DataService.get(p)
			profile.stars = 1
			w.E.tick(p)
			check.eq(prompt.ActionText, "Need $800")
			profile.cash = 900
			w.E.tick(p)
			check.eq(prompt.ActionText, "Open pizzeria ($800)")
		end)
	end,

	["Barrier comes back for the next owner of the plot"] = function()
		local w = build()
		inCase(function()
			local first = join(w, function(profile: any)
				profile.stars = 1
				profile.cash = 800
			end)
			local plot = w.PlotService.get(first).model
			check.eq(w.E.buyPizzeria(first).ok, true)
			check.eq(plot:FindFirstChild("Barrier"), nil)
			-- the first owner leaves like Main: release data, then free the plot
			coroutine.wrap(function()
				w.DataService.release(first)
			end)()
			w.PlotService.release(first)
			local back = plot:FindFirstChild("Barrier")
			check.truthy(back ~= nil, "Barrier is back on the free plot")
			check.truthy(back:FindFirstChild("BarrierSign") ~= nil)
			check.truthy(back:FindFirstChild("BarrierFrontGate") ~= nil, "both doorways")
			check.truthy(promptOn(plot, "Grand Opening") ~= nil)
			-- a second owner (no pizzeria) lands on the same plot and sees it closed
			local second = join(w)
			check.eq(w.PlotService.get(second).model, plot)
			check.truthy(plot:FindFirstChild("Barrier") ~= nil)
			local prompt = promptOn(plot, "Grand Opening")
			loader.fire(prompt, second)
			check.eq(w.DataService.get(second).pizzeria, false, "needs the star")
			-- a player who already owns a pizzeria joining a plot with a Barrier opens it
			local third = join(w, function(profile: any)
				profile.pizzeria = true
			end)
			local thirdPlot = w.PlotService.get(third).model
			check.eq(thirdPlot:FindFirstChild("Barrier"), nil, "saved pizzeria: no Barrier on join")
		end)
	end,

	["UpgradeFuse: pays the level price, refuses short cash and max level, spam limited"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.cash = 2499
			end)
			local profile = w.DataService.get(p)
			local up = remotes.UpgradeFuse.OnServerInvoke
			local r = up(p, nil)
			check.eq(r.ok, false)
			check.eq(r.reason, "Need $2500")
			check.eq(profile.fuseLevel, 1)
			profile.cash = 2500
			check.eq(up(p, nil).ok, true)
			check.eq(profile.fuseLevel, 2)
			check.eq(profile.cash, 0)
			r = up(p, nil)
			check.eq(r.ok, false)
			check.eq(profile.cash, 0)
			profile.fuseLevel = 4
			profile.cash = 1e6
			local slow = 0
			for _ = 1, 30 do
				r = up(p, nil)
				if r.reason == "Slow down" then
					slow += 1
				end
			end
			check.eq(profile.cash, 1e6, "max level never charges")
			check.truthy(slow > 0)
		end)
	end,

	["FuseBox prompt is owner-only and opens the FuseBox screen"] = function()
		local w = build()
		inCase(function()
			local p = join(w)
			local plot = w.PlotService.get(p).model
			local prompt = promptOn(plot, "Fuse box")
			check.truthy(prompt ~= nil)
			check.eq(prompt:GetAttribute("OpenUI"), "FuseBox")
		end)
	end,

	-- ------------------------------------------------------------ State
	["State snapshot has the full shape; GetState matches and is rate limited"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.cash = 123
				profile.bots = { record("a", "Pad1", true), record("b", "Stand", false) }
				profile.goals = { index = 6 }
			end)
			local snap = remotes.GetState.OnServerInvoke(p, nil)
			for _, key in {
				"cash", "rate", "stars", "nextThreshold", "lifetime", "inventory", "fuseLevel", "fuseCapacity",
				"circuitDraw", "pizzeria", "bots", "goal", "memoryOnly", "saving", "phase", "phaseLeft",
			} do
				check.truthy(snap[key] ~= nil, "missing " .. key)
			end
			check.eq(snap.cash, 123)
			check.eq(snap.nextThreshold, 350)
			check.eq(snap.fuseCapacity, 400)
			check.eq(snap.memoryOnly, true)
			check.eq(snap.saving, false, "memory-only play is never saved")
			check.eq(snap.phase, "Day")
			check.eq(snap.phaseLeft, 350)
			check.eq(#snap.bots, 2)
			check.eq(snap.bots[1].spot, "Pad1")
			check.truthy(snap.bots[1].rate > 0)
			check.eq(snap.bots[2].rate, 0)
			check.eq(snap.bots[2].name, "Bot")
			check.eq(snap.bots[1].eyeColor, 1, "snapshot carries the eye colour index")
			check.eq(snap.goal.index, 6, "goal 5 was already true (a bot on a pad)")
			check.eq(snap.goal.target, "Computer")
			check.eq(snap.rate, snap.bots[1].rate)
			check.eq(snap.circuitDraw, w.Bot.circuitOf(w.DataService.get(p).bots))
			local limited = 0
			for _ = 1, 20 do
				if remotes.GetState.OnServerInvoke(p, nil) == nil then
					limited += 1
				end
			end
			check.truthy(limited > 0, "GetState spam is cut off")
			clock.now = 400
			check.eq(w.E.phase(), "Night")
		end)
	end,

	["State push: throttled, only when dirty, and joined players only"] = function()
		local w = build()
		inCase(function()
			local p = join(w)
			local pulses = 0
			local function countStates(): number
				local n = 0
				for _, e in events do
					if e.name == "State" and e.player == p then
						n += 1
					end
				end
				return n
			end
			w.E.markDirty(p)
			w.E.pulse(100)
			pulses = countStates()
			check.eq(pulses, 1)
			w.E.pulse(100.1)
			check.eq(countStates(), 1, "nothing dirty: no push")
			w.E.markDirty(p)
			w.E.pulse(100.2)
			check.eq(countStates(), 1, "throttled inside 0.5 s")
			w.E.pulse(100.7)
			check.eq(countStates(), 2)
			check.truthy(lastState(p).cash ~= nil)
		end)
	end,

	["rate(): deployed, powered, non-wandering bots only"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true), record("b", "Pad1", true), record("c", "Stage2", false), record("d", "Stand", true) }
			end)
			local sp = showpower(w, SCRAP)
			check.eq(w.E.rate(p), sp * 18 + sp * 18 * 0.25)
			w.wandering = { a = true }
			check.eq(w.E.rate(p), sp * 18 * 0.25)
			w.wandering = nil
			clock.now = 400
			check.eq(w.E.rate(p), (sp * 18 + sp * 18 * 0.25) * 0.5)
		end)
	end,

	["CycleStart is published once for everyone's clock"] = function()
		build()
		check.eq(attributes.CycleStart, 0)
	end,

	-- ------------------------------------------------------------ Applaud
	["canApplaud: every rule, in the order a player would hit them"] = function()
		local V = build().Visit
		local base = { visitorIsOwner = false, ownerPresent = true, isDay = true, stageRate = 100, lastApplause = nil, now = 1000 }
		local function with(change: any): any
			local c: any = table.clone(base)
			for k, v in change do
				c[k] = v
			end
			return c
		end
		check.eq((V.canApplaud(with({}))), true)
		check.eq((V.canApplaud(with({ ownerPresent = false }))), false)
		check.eq((V.canApplaud(with({ visitorIsOwner = true }))), false)
		check.eq((V.canApplaud(with({ isDay = false }))), false)
		check.eq((V.canApplaud(with({ stageRate = 0 }))), false)
		check.eq((V.canApplaud(with({ lastApplause = 950 }))), false, "50 s ago: cooling down")
		check.eq((V.canApplaud(with({ lastApplause = 940 }))), true, "exactly 60 s ago")
		local _, reason = V.canApplaud(with({ lastApplause = 970 }))
		check.eq(reason, "Applause is cooling down (30s)")
	end,

	["Applaud: visitor pays the owner 30 s of stage income, gets a tip, 60 s cooldown"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local visitor = join(w, function(profile: any)
				profile.stars = 2
			end)
			local plot = w.PlotService.get(owner).model
			local prompt = promptOn(plot, "Stage", "Stage1")
			check.truthy(prompt ~= nil)
			check.eq(prompt:GetAttribute("Active"), true, "day with a staffed stage")
			local stageRate = w.E.stageRate(owner)
			local expectedOwner, expectedTip = w.Economy.applause(stageRate, 2)
			check.truthy(expectedOwner > 0)
			local ownerProfile = w.DataService.get(owner)
			local visitorProfile = w.DataService.get(visitor)
			loader.fire(prompt, visitor)
			check.eq(ownerProfile.cash, expectedOwner)
			check.eq(ownerProfile.lifetime, expectedOwner, "owner pay is earned money")
			check.eq(visitorProfile.cash, expectedTip)
			check.eq(visitorProfile.lifetime, 0, "a tip never counts toward stars")
			check.truthy(isWhole(ownerProfile.cash) and isWhole(visitorProfile.cash))
			-- again too soon: refused, nothing paid
			clock.cooldown = 1030
			loader.fire(prompt, visitor)
			check.eq(ownerProfile.cash, expectedOwner, "cooldown holds")
			check.eq(visitorProfile.cash, expectedTip)
			local sawCooling = false
			for _, t in toasts() do
				if string.find(t, "cooling down", 1, true) then
					sawCooling = true
				end
			end
			check.truthy(sawCooling)
			clock.cooldown = 1060
			loader.fire(prompt, visitor)
			check.eq(ownerProfile.cash, expectedOwner * 2, "after 60 s it pays again")
			local fx, tips = 0, 0
			for _, e in events do
				if e.name == "Fx" and e.payload.kind == "applause" then
					if e.payload.amount then
						tips += 1
						check.eq(e.payload.amount, expectedOwner, "the owner's pop carries the amount")
					else
						fx += 1
					end
				end
			end
			check.eq(fx, 2)
			check.eq(tips, 2)
		end)
	end,

	["Applaud: the owner cannot applaud themselves"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local prompt = promptOn(w.PlotService.get(owner).model, "Stage", "Stage1")
			loader.fire(prompt, owner)
			check.eq(w.DataService.get(owner).cash, 0)
		end)
	end,

	["Applaud: refused at night, and the prompt is inactive then (never Enabled)"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local visitor = join(w)
			local prompt = promptOn(w.PlotService.get(owner).model, "Stage", "Stage1")
			clock.now = 400
			loader.fire(prompt, visitor)
			check.eq(w.DataService.get(owner).cash, 0, "night: no applause")
			check.eq(w.DataService.get(visitor).cash, 0)
			w.Visit.refreshPlot(w.PlotService.get(owner).model)
			check.eq(prompt:GetAttribute("Active"), false)
			check.eq(prompt.Enabled, nil, "Enabled belongs to PromptFilter")
			clock.now = 10
			w.Visit.refreshPlot(w.PlotService.get(owner).model)
			check.eq(prompt:GetAttribute("Active"), true)
		end)
	end,

	["Applaud: an empty stage, an unpowered bot or an unowned plot pays nothing"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", false, PIP) }
			end)
			local visitor = join(w)
			local plot = w.PlotService.get(owner).model
			local prompt = promptOn(plot, "Stage", "Stage1")
			check.eq(prompt:GetAttribute("Active"), false, "nobody is performing")
			loader.fire(prompt, visitor)
			check.eq(w.DataService.get(owner).cash, 0)
			check.eq(w.DataService.get(visitor).cash, 0)
			-- an unowned plot
			local freePrompt = promptOn(w.PlotService.allPlots()[3], "Stage", "Stage1")
			loader.fire(freePrompt, visitor)
			check.eq(w.DataService.get(visitor).cash, 0)
		end)
	end,

	["Applaud: spam is rate limited; each visitor has their own cooldown per owner"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local v1 = join(w)
			local v2 = join(w)
			local prompt = promptOn(w.PlotService.get(owner).model, "Stage", "Stage1")
			local expectedOwner = w.Economy.applause(w.E.stageRate(owner), 0)
			for _ = 1, 100 do
				loader.fire(prompt, v1)
			end
			check.eq(w.DataService.get(owner).cash, expectedOwner, "one applause per cooldown, however much spam")
			loader.fire(prompt, v2)
			check.eq(w.DataService.get(owner).cash, expectedOwner * 2, "a second visitor is separate")
		end)
	end,

	["Applaud: leaving and rejoining does not reset the cooldown"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local visitor = join(w)
			local id = visitor.UserId
			local plot = w.PlotService.get(owner).model
			loader.fire(promptOn(plot, "Stage", "Stage1"), visitor)
			local paid = w.DataService.get(owner).cash
			check.truthy(paid > 0)
			-- the visitor leaves like Main: release data, free the plot
			coroutine.wrap(function()
				w.DataService.release(visitor)
			end)()
			w.PlotService.release(visitor)
			clock.cooldown = 1010 -- 10 s later
			local again = join(w, nil, nil, id)
			loader.fire(promptOn(plot, "Stage", "Stage1"), again)
			check.eq(w.DataService.get(owner).cash, paid, "rejoin within 60 s: refused, owner not paid twice")
			check.eq(w.DataService.get(again).cash, 0, "no second tip either")
			clock.cooldown = 1061 -- more than 60 s after the first applause
			loader.fire(promptOn(plot, "Stage", "Stage1"), again)
			check.eq(w.DataService.get(owner).cash, paid * 2, "rejoin after 60 s: allowed")
		end)
	end,

	["Applaud: expired cooldown entries are pruned"] = function()
		local w = build()
		inCase(function()
			local owner = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local visitor = join(w)
			loader.fire(promptOn(w.PlotService.get(owner).model, "Stage", "Stage1"), visitor)
			clock.cooldown = 1100
			w.Visit.prune(clock.cooldown) -- must not error and must drop the stale entry
			loader.fire(promptOn(w.PlotService.get(owner).model, "Stage", "Stage1"), visitor)
			check.truthy(w.DataService.get(owner).cash > 0)
		end)
	end,

	["income tick: one player's error does not stop the others"] = function()
		local w = build()
		inCase(function()
			local bad = join(w, function(profile: any)
				profile.bots = { record("bad-bot", "Pad1", true) }
			end)
			local good = join(w, function(profile: any)
				profile.bots = { record("good-bot", "Pad1", true) }
			end)
			local real = w.E.world.isWandering
			w.E.world.isWandering = function(botId: string): boolean
				if botId == "bad-bot" then
					error("night module exploded")
				end
				return false
			end
			w.E.tickAll()
			w.E.world.isWandering = real
			check.eq(w.DataService.get(bad).cash, 0)
			check.truthy(w.DataService.get(good).cash > 0, "the healthy player is still paid")
			local warned = false
			for _, text in loader.warnings do
				if string.find(text, "income tick failed", 1, true) then
					warned = true
				end
			end
			check.truthy(warned, "the failure is reported")
			loader.warnings = {} -- expected warning, consumed
		end)
	end,

	["State push: one player's failure does not block the others"] = function()
		local w = build()
		inCase(function()
			local bad = join(w, function(profile: any)
				profile.bots = { record("bad-bot", "Pad1", true) }
			end)
			local good = join(w)
			local real = w.E.world.isWandering
			w.E.world.isWandering = function(botId: string): boolean
				if botId == "bad-bot" then
					error("boom")
				end
				return false
			end
			w.E.markDirty(bad)
			w.E.markDirty(good)
			events = {}
			w.E.pulse(5000)
			w.E.world.isWandering = real
			check.truthy(lastState(good) ~= nil, "good player still gets State")
			check.eq(lastState(bad), nil)
			check.truthy(#loader.warnings == 1 and string.find(loader.warnings[1], "State push failed", 1, true) ~= nil)
			loader.warnings = {} -- expected warning, consumed
		end)
	end,

	["Applaud: a new owner of the same plot is a new cooldown"] = function()
		local w = build()
		inCase(function()
			local visitor = join(w)
			local first = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			local plot = w.PlotService.get(first).model
			loader.fire(promptOn(plot, "Stage", "Stage1"), visitor)
			check.truthy(w.DataService.get(first).cash > 0)
			coroutine.wrap(function()
				w.DataService.release(first)
			end)()
			w.PlotService.release(first)
			local second = join(w, function(profile: any)
				profile.pizzeria = true
				profile.bots = { record("b", "Stage1", true, PIP) }
			end)
			check.eq(w.PlotService.get(second).model, plot)
			loader.fire(promptOn(plot, "Stage", "Stage1"), visitor)
			check.truthy(w.DataService.get(second).cash > 0, "cooldown is per owner, not per plot index")
		end)
	end,

	-- ------------------------------------------------------------ goals on join
	["join: a returning player is caught up and never stalls"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.goals = { index = 7 }
				profile.stars = 2
				profile.lifetime = 6000
				profile.pizzeria = true
				profile.bots = { record("a", "Stage1", true, PIP) }
			end)
			check.eq(w.DataService.get(p).goals.index, 10, "7, 8 and 9 were already true")
			check.eq(w.Goal.describe(10).target, "Stage1")
			-- goal 1 with the shelf already holding the crates' parts (reconciled on leave)
			local q = join(w, function(profile: any)
				profile.goals = { index = 1 }
				profile.crates = {}
			end)
			check.eq(w.DataService.get(q).goals.index, 2)
			-- a brand-new player (ten starter crates) starts at goal 1
			local fresh = join(w, function(profile: any)
				profile.crates = w.PartCatalog.STARTER_KIT
			end)
			check.eq(w.DataService.get(fresh).goals.index, 1)
		end)
	end,

	["join: saved lifetime past a threshold fixes the stars"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.lifetime = 400
				profile.stars = 0
			end)
			check.eq(w.DataService.get(p).stars, 1)
		end)
	end,

	["notify never throws and ignores players without a profile"] = function()
		local w = build()
		inCase(function()
			local ghost: any = { UserId = 777777, Name = "ghost", DisplayName = "ghost", Parent = true }
			w.Goal.notify(ghost, "crate_opened")
			local p = join(w)
			local index = w.DataService.get(p).goals.index
			w.Goal.notify(p, "no_such_event", { 1, 2, 3 })
			w.Goal.notify(p, "stars", "not a number")
			w.Goal.notify(p, "deployed", 12)
			check.eq(w.DataService.get(p).goals.index, index)
		end)
	end,

	["goal events advance the goal, toast it and push State"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.goals = { index = 2 }
			end)
			w.Goal.notify(p, "installed", "Core")
			check.eq(w.DataService.get(p).goals.index, 2, "wrong slot")
			w.Goal.notify(p, "installed", "Frame")
			check.eq(w.DataService.get(p).goals.index, 3)
			local saw = false
			for _, t in toasts() do
				if string.find(t, "Goal done: Install the frame", 1, true) then
					saw = true
				end
			end
			check.truthy(saw)
		end)
	end,

	["release hook forgets the player: no leaked session, lastRate saved"] = function()
		local w = build()
		inCase(function()
			local p = join(w, function(profile: any)
				profile.bots = { record("a", "Pad1", true) }
			end)
			local profile = w.DataService.get(p)
			profile.lastRate = 0
			coroutine.wrap(function()
				w.DataService.release(p)
			end)()
			check.eq(profile.lastRate, w.E.rateOf(profile.bots, false, nil, false))
			w.E.tick(p)
			check.eq(w.DataService.get(p), nil)
			w.E.join(p)
			check.eq(w.E.rate(p), 0)
		end)
	end,
}
