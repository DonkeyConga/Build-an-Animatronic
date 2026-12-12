--# selene: allow(multiple_statements)
--!strict
-- Night: wanderer selection, waypoints, dawn glitch, Reset, Reboot, leaving at night, the shared
-- clock mirror. Pure rules are tested directly; the service runs against a fake world (Lune
-- Instances for the plot, fake remotes and prompts, DataService in memory-only mode).
local roblox = require("@lune/roblox")
local loader = require("./loader")
local check = require("./check")

local function falsy(v: any, msg: string?)
	check.truthy(not v, msg)
end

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
			FireAllClients = function() end,
			OnServerEvent = signal(),
		}
		remotes[name] = r
	end
	return r
end

local function part(name: string, parent: any, attachments: { string }?, x: number?, z: number?): any
	local p = roblox.Instance.new("Part")
	p.Name = name
	p.Size = roblox.Vector3.new(4, 1, 4)
	p.CFrame = roblox.CFrame.new(x or 0, 0, z or 0)
	p.Parent = parent
	for _, a in attachments or {} do
		local att = roblox.Instance.new("Attachment")
		att.Name = a
		att.Parent = p
	end
	return p
end

local clock = { now = 100 }
local attributes: { [string]: any } = {}
local poses: { [any]: any } = {}
local moveMode = "instant"
local pendingMoves: { any } = {}
local moves: { { model: any, target: any, seconds: number, cancelled: boolean } } = {}
local clockHours: { number } = {}
local phases: { { phase: string, left: number } } = {}

local PIZZERIA_X = 100

local function build(): any
	loader.reset()
	remotes = {}
	loader.game.PlaceId = 0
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
		local floors = roblox.Instance.new("Folder")
		floors.Name = "Floors"
		floors.Parent = plot
		part("PizzeriaFloor", floors, nil, PIZZERIA_X, 0).Size = roblox.Vector3.new(40, 1, 40)
		local wps = roblox.Instance.new("Folder")
		wps.Name = "Waypoints"
		wps.Parent = plot
		part("W1", wps, nil, 0, 0)
		part("W2", wps, nil, 10, 0)
		part("W3", wps, nil, 20, 0)
		part("W4", wps, nil, PIZZERIA_X, 5)
		part("W5", wps, nil, PIZZERIA_X + 5, 5)
		local barrier = roblox.Instance.new("Model")
		barrier.Name = "Barrier"
		barrier.Parent = plot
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
		GetAttribute = function(_self: any, name: string): any
			return attributes[name]
		end,
	})
	loader.setService("RunService", { IsServer = function() return true end, IsStudio = function() return false end })
	loader.setService("CollectionService", { AddTag = function() end })
	loader.setService("DataStoreService", {
		GetDataStore = function()
			return { GetAsync = function() return nil end, UpdateAsync = function() end }
		end,
	})
	loader.setService("HttpService", { GenerateGUID = function() return "guid" end })
	local mods: any = {
		Config = loader.load("src/shared/Config.luau"),
		BotRules = loader.load("src/shared/BotRules.luau"),
		Economy = loader.load("src/shared/Economy.luau"),
		DataService = loader.load("src/server/Data/DataService.luau"),
		PlotService = loader.load("src/server/Services/PlotService.luau"),
		Bot = loader.load("src/server/Services/BotService.luau"),
		E = loader.load("src/server/Services/EconomyService.luau"),
		N = loader.load("src/server/Services/NightService.luau"),
	}
	mods.remotes = remotes
	loader.silence = true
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
	mods.E.world.isWandering = mods.N.isWandering
	mods.N.world.now = function(): number
		return clock.now
	end
	mods.N.world.setClock = function(hours: number)
		table.insert(clockHours, hours)
	end
	mods.N.world.setPhase = function(phase: string, left: number)
		table.insert(phases, { phase = phase, left = left })
	end
	mods.N.world.move = function(model: any, target: any, seconds: number): () -> ()
		local move = { model = model, target = target, seconds = seconds, cancelled = false }
		table.insert(moves, move)
		if moveMode == "instant" then
			poses[model] = target
			return function()
				move.cancelled = true
			end
		end
		-- Roblox fires Tween.Completed on completion AND on Cancel (state Cancelled), through the
		-- same settle step the real tween uses. "immediate" fires it inside Cancel, "deferred"
		-- later (flushMoves), like Deferred signals.
		table.insert(pendingMoves, move)
		return function()
			if move.cancelled or move.done then
				return
			end
			move.cancelled = true
			if moveMode == "immediate" then
				mods.N.settleMove(roblox.Enum.PlaybackState.Cancelled, model, target)
			end
		end
	end
	mods.flushMoves = function()
		local list = pendingMoves
		pendingMoves = {}
		for _, move in list do
			if move.done then
				continue
			end
			move.done = true
			local state = if move.cancelled then roblox.Enum.PlaybackState.Cancelled else roblox.Enum.PlaybackState.Completed
			mods.N.settleMove(state, move.model, move.target)
		end
	end
	mods.E.start()
	mods.N.wire()
	loader.setService("Workspace", nil)
	loader.setService("ReplicatedStorage", nil)
	loader.setService("RunService", nil)
	loader.setService("CollectionService", nil)
	loader.setService("DataStoreService", nil)
	loader.setService("HttpService", nil)
	loader.reset()
	return mods
end

-- A scripted random source: NextNumber() pops the queue (then repeats the last value);
-- ranged calls return the minimum.
local function scripted(values: { number }): any
	local i = 0
	return {
		NextNumber = function(_self: any, lo: number?, _hi: number?): number
			if lo ~= nil then
				return lo
			end
			i += 1
			return values[math.min(i, #values)]
		end,
	}
end

local SCRAP = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
	LegL = "scrap_leg", LegR = "scrap_leg",
}

local function record(id: string, spot: string, powered: boolean, glitched: boolean?): any
	return {
		id = id, name = "", parts = table.clone(SCRAP), eyeColor = 1, spot = spot,
		plugged = powered, powered = powered, glitched = glitched == true,
	}
end

local nextId = 3000
local joined: { { player: any, w: any } } = {}

local function join(w: any, bots: { any }, mutate: ((any) -> ())?, sameId: number?): any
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
	if #profile.bots == 0 then
		profile.bots = bots
	end
	if mutate then
		mutate(profile)
	end
	w.PlotService.assign(player)
	w.Bot.spawnAll(player)
	table.insert(joined, { player = player, w = w })
	w.E.join(player)
	return player
end

local function leave(w: any, player: any)
	coroutine.wrap(function()
		w.DataService.release(player)
	end)()
	w.PlotService.release(player)
	for i = #joined, 1, -1 do
		if joined[i].player == player then
			table.remove(joined, i)
		end
	end
end

local function inCase(fn: () -> ())
	loader.silence = true
	loader.warnings = {}
	events = {}
	moves = {}
	pendingMoves = {}
	moveMode = "instant"
	poses = {}
	clockHours = {}
	phases = {}
	attributes = {}
	clock.now = 100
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

local function lastToast(): string?
	local all = toasts()
	return all[#all]
end

local function promptOn(plot: any, name: string, botId: string?): any
	local found = nil
	for _, p in loader.prompts do
		local ok, match = pcall(function(): boolean
			local parent = p.Parent
			return p.Name == name and parent ~= nil and parent:IsDescendantOf(plot)
				and (botId == nil or parent.Parent:GetAttribute("BotId") == botId)
		end)
		if ok and match then
			found = p
		end
	end
	return found
end

local function plotOf(w: any, player: any): any
	return w.PlotService.get(player).model
end

local ALWAYS = scripted({ 0 }) -- every roll succeeds (0 < chance)

-- Starts a night where every deployed powered bot wanders (cap permitting).
local function nightFalls(w: any, rng: any?)
	w.N.rng = rng or ALWAYS
	w.N.startNight()
end

local function dawnBreaks(w: any)
	w.N.dawn()
end

return {
	-- ------------------------------------------------------------ pure rules
	["pickWanderers: deployed and powered only, chance applies, cap 3"] = function()
		local N = build().N
		local bots = {
			record("a", "Pad1", true), record("b", "Pad2", true), record("c", "Stage1", true),
			record("d", "Stage2", true), record("stand", "Stand", true), record("off", "Pad3", false),
		}
		local picked = N.pickWanderers(bots, scripted({ 0 }), 0.35, 3)
		check.eq(#picked, 3, "four eligible all roll success, capped at 3")
		for _, bot in picked do
			check.truthy(bot.spot ~= "Stand" and bot.powered, "stand and unpowered bots never wander")
		end
		check.eq(#N.pickWanderers(bots, scripted({ 0.9 }), 0.35, 3), 0, "rolls above the chance stay home")
		-- roll 1 passes (0.1), 2 fails (0.5), 3 passes (0.2), 4 fails (0.9)
		local some = N.pickWanderers(bots, scripted({ 0.1, 0.5, 0.2, 0.9 }), 0.35, 3)
		check.eq({ some[1].id, some[2].id }, { "a", "c" })
		check.eq(#N.pickWanderers({}, scripted({ 0 }), 0.35, 3), 0)
	end,

	["candidateWaypoints: pizzeria points need an open pizzeria, taken points are skipped"] = function()
		local N = build().N
		local list = {
			{ key = "w1", position = roblox.Vector3.new(0, 0, 0), pizzeria = false },
			{ key = "w2", position = roblox.Vector3.new(1, 0, 0), pizzeria = false },
			{ key = "p1", position = roblox.Vector3.new(2, 0, 0), pizzeria = true },
		}
		local closed = N.candidateWaypoints(list, false, {})
		check.eq(#closed, 2)
		check.eq(#N.candidateWaypoints(list, true, {}), 3)
		local taken = N.candidateWaypoints(list, true, { w1 = "a", p1 = "b" })
		check.eq(#taken, 1)
		check.eq(taken[1].key, "w2")
		check.eq(#N.candidateWaypoints(list, false, { w1 = "a", w2 = "b" }), 0)
		check.eq(N.pickWaypoint({}, scripted({ 0.5 })), nil)
		check.eq(N.pickWaypoint(list, scripted({ 0.99 })).key, "p1")
		check.eq(N.pickWaypoint(list, scripted({ 0 })).key, "w1")
	end,

	["insideFloor and the real waypoint lookup split workshop from pizzeria points"] = function()
		local w = build()
		local floorCf = roblox.CFrame.new(0, 0, 0)
		local size = roblox.Vector3.new(20, 1, 20)
		check.truthy(w.N.insideFloor(roblox.Vector3.new(5, 9, 5), floorCf, size))
		falsy(w.N.insideFloor(roblox.Vector3.new(11, 0, 0), floorCf, size))
		local plot = w.PlotService.allPlots()[1]
		local list = w.N.world.waypoints(plot)
		check.eq(#list, 5)
		local flags: { [string]: boolean } = {}
		for _, wp in list do
			flags[wp.key.Name] = wp.pizzeria
		end
		check.eq(flags, { W1 = false, W2 = false, W3 = false, W4 = true, W5 = true })
	end,

	["applyDawn: yesterday's glitch clears, leftovers become glitched"] = function()
		local N = build().N
		local bots = { record("old", "Pad1", true, true), record("left", "Pad2", true), record("fine", "Pad3", true) }
		local count = N.applyDawn(bots, function(id: string): boolean
			return id == "left"
		end)
		check.eq(count, 1)
		check.eq({ bots[1].glitched, bots[2].glitched, bots[3].glitched }, { false, true, false })
	end,

	["rebootFee: two minutes of the unglitched day STAGE income wherever the bot stands"] = function()
		local w = build()
		local sp = w.BotRules.showpower(SCRAP, false)
		local stage = w.N.rebootFee(record("s", "Stage1", true, true))
		check.eq(stage, w.Economy.rebootCost(sp * w.Config.STAGE_RATE_PER_SP))
		check.eq(w.N.rebootFee(record("p", "Pad1", true, true)), stage, "a pad bot pays the stage rate (bring-back + pad is no discount)")
		check.eq(w.N.rebootFee(record("st", "Stand", true, true)), stage, "stand priced like a stage bot")
		check.eq(w.N.rebootFee(record("same", "Stage1", true, false)), stage, "glitch does not change the fee")
	end,

	["reboot prompts are removed when the player leaves and when a bot is deleted"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true, true), record("b", "Pad2", true, true) })
			local profile = w.DataService.get(player)
			local plot = plotOf(w, player)
			local gone: { [string]: boolean } = {}
			for _, id in { "a", "b" } do
				local prompt = promptOn(plot, "RebootPrompt", id)
				check.truthy(prompt ~= nil, "glitched bot " .. id .. " has a Reboot prompt")
				prompt.Destroy = function()
					gone[id] = true
				end
			end
			w.Bot.delete(player, profile.bots[2])
			check.eq(gone.b, true, "deleting the bot drops its prompt")
			check.eq(gone.a, nil)
			w.DataService.release(player)
			check.eq(gone.a, true, "leaving drops the prompt of a bot that was not wandering")
		end)
	end,

	["night: wanderers are marked, walk to distinct waypoints, never saved, never earn"] = function()
		inCase(function()
			local w = build()
			local player = join(w, {
				record("a", "Pad1", true), record("b", "Pad2", true), record("c", "Stage1", true),
				record("d", "Pad3", true), record("stand", "Stand", true), record("off", "Pad4", false),
			}, function(p)
				p.pizzeria = true
			end)
			local profile = w.DataService.get(player)
			local before = w.E.rate(player)
			check.truthy(before > 0)
			nightFalls(w)
			check.eq(w.N.wandererCount(player), 3, "cap of 3 per plot")
			falsy(w.N.isWandering("stand"))
			falsy(w.N.isWandering("off"))
			local seen: { [any]: boolean } = {}
			local ids: { string } = {}
			for _, bot in profile.bots do
				if w.N.isWandering(bot.id) then
					table.insert(ids, bot.id)
				end
			end
			check.eq(#ids, 3)
			for _, id in ids do
				local model = w.Bot.modelFor(id)
				check.eq(model:GetAttribute("Wandering"), true)
				check.truthy(model:GetAttribute("LastMove") ~= nil)
				check.truthy(promptOn(plotOf(w, player), "ResetPrompt", id) ~= nil, "Reset prompt on " .. id)
				local pose = poses[model]
				local key = tostring(pose.Position)
				falsy(seen[key], "two wanderers on one waypoint")
				seen[key] = true
			end
			check.eq(#moves, 3)
			for _, bot in profile.bots do
				falsy(bot.glitched, "nothing is glitched until dawn")
				check.eq((bot :: any).wandering, nil, "no wander state on the profile")
			end
			check.truthy(w.E.rate(player) < before, "wanderers earn nothing")
			local wanderingBots = {}
			for _, bot in profile.bots do
				if w.N.isWandering(bot.id) then
					table.insert(wanderingBots, bot)
				end
			end
			check.eq(w.E.rateOf(wanderingBots, false, w.N.isWandering, false), 0)
		end)
	end,

	["night: pizzeria waypoints only once the pizzeria is open"] = function()
		inCase(function()
			local w = build()
			local closedOwner = join(w, { record("a", "Pad1", true), record("b", "Pad2", true), record("c", "Pad3", true) })
			nightFalls(w)
			for _, move in moves do
				check.truthy(move.target.Position.X < PIZZERIA_X - 20, "workshop point only")
			end
			check.eq(w.N.wandererCount(closedOwner), 3)
		end)
	end,

	["night: a player who joins mid-night is not affected until the next night"] = function()
		inCase(function()
			local w = build()
			local early = join(w, { record("a", "Pad1", true) })
			nightFalls(w)
			local late = join(w, { record("late", "Pad1", true) })
			check.eq(w.N.wandererCount(early), 1)
			check.eq(w.N.wandererCount(late), 0)
			falsy(w.N.isWandering("late"))
			dawnBreaks(w)
			nightFalls(w) -- next night: the late joiner rolls too
			check.eq(w.N.wandererCount(late), 1)
		end)
	end,

	["night: startNight twice does not roll again"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true) })
			nightFalls(w)
			local count = #moves
			w.N.startNight()
			check.eq(#moves, count)
			check.eq(w.N.wandererCount(player), 1)
		end)
	end,

	-- ------------------------------------------------------------ Reset
	["reset: the owner sends a wanderer home, it earns again, the goal fires, Bring back is guarded"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true), record("stand", "Stand", true) })
			local profile = w.DataService.get(player)
			local base = w.E.rate(player)
			nightFalls(w)
			check.eq(w.E.rate(player), 0)
			local bring = promptOn(plotOf(w, player), "BringBackPrompt", "a")
			check.eq(bring:GetAttribute("Active"), false, "Bring back hidden while it wanders")
			local retrieve = w.Bot.retrieve(player, "a")
			falsy(retrieve.ok)
			check.eq(retrieve.reason, "It's wandering: reset it first")
			local prompt = promptOn(plotOf(w, player), "ResetPrompt", "a")
			loader.fire(prompt, player)
			falsy(w.N.isWandering("a"))
			check.eq(w.Bot.modelFor("a"):GetAttribute("Wandering"), false)
			local home = poses[w.Bot.modelFor("a")]
			check.eq(home.Position.X, #"Pad1", "tweened to its spot")
			check.eq(w.E.rate(player), base)
			check.truthy(prompt.Parent ~= nil)
			check.eq(profile.bots[1].glitched, false)
			-- the waypoint is free again
			check.eq(w.N.wandererCount(player), 0)
		end)
	end,

	["reset: another player, a non-wandering bot and spam are all refused"] = function()
		inCase(function()
			local w = build()
			local owner = join(w, { record("mine", "Pad1", true), record("calm", "Pad2", false) })
			local other = join(w, { record("theirs", "Pad1", true) })
			w.N.rng = scripted({ 0.1, 0.9 })
			-- owner's first bot rolls to wander, the second is unpowered; the other player's bot too (0.9: stays)
			w.N.startNight()
			check.truthy(w.N.isWandering("mine"))
			falsy(w.N.isWandering("theirs"))
			-- the other player tries to reset the owner's wanderer
			local result = w.N.reset(other, "mine")
			falsy(result.ok)
			check.truthy(w.N.isWandering("mine"), "still wandering")
			-- firing the owner's prompt as the other player does nothing
			loader.fire(promptOn(plotOf(w, owner), "ResetPrompt", "mine"), other)
			check.truthy(w.N.isWandering("mine"))
			-- a bot that is not wandering
			local calm = w.N.reset(owner, "calm")
			falsy(calm.ok)
			check.eq(calm.reason, "That bot isn't wandering")
			falsy(w.N.reset(owner, 12).ok)
			falsy(w.N.reset(owner, nil).ok)
			-- spam: tokens run out, the bot is not harmed
			local refused = 0
			for _ = 1, 12 do
				if not w.N.reset(owner, "calm").ok then
					refused += 1
				end
			end
			check.eq(refused, 12)
			local slow = w.N.reset(owner, "calm")
			check.eq(slow.reason, "Slow down")
			check.truthy(w.N.isWandering("mine"))
		end)
	end,

	-- ------------------------------------------------------------ dawn
	["dawn: the old glitch clears, leftovers go home glitched and it is saved"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("old", "Pad1", true, true), record("a", "Pad2", true), record("b", "Pad3", true) })
			local profile = w.DataService.get(player)
			w.N.rng = scripted({ 0.9, 0.1, 0.1 }) -- old stays, a and b wander
			w.N.startNight()
			check.eq(w.N.wandererCount(player), 2)
			loader.fire(promptOn(plotOf(w, player), "ResetPrompt", "b"), player) -- b is reset in time
			local glitchedRate = w.E.botRate(profile.bots[1], false, false)
			dawnBreaks(w)
			check.eq(profile.bots[1].glitched, false, "yesterday's glitch is gone")
			check.eq(profile.bots[2].glitched, true, "the leftover is glitched")
			check.eq(profile.bots[3].glitched, false, "the reset bot is fine")
			check.truthy(w.E.botRate(profile.bots[1], false, false) > glitchedRate, "cleared bot earns full again")
			falsy(w.N.isWandering("a"))
			local a = w.Bot.modelFor("a")
			check.eq(a:GetAttribute("Wandering"), false)
			check.eq(a:GetAttribute("Glitched"), true)
			check.eq(w.Bot.modelFor("old"):GetAttribute("Glitched"), false)
			check.eq(poses[a].Position.X, #"Pad2", "snapped home")
			check.truthy(promptOn(plotOf(w, player), "RebootPrompt", "a") ~= nil)
			-- half Showpower while glitched
			local halved = w.BotRules.showpower(profile.bots[2].parts, true)
			check.eq(halved, w.BotRules.showpower(profile.bots[2].parts, false) * w.Config.GLITCHED_MULT)
			-- the save carries it
			w.DataService.save(player)
			check.eq(profile.bots[2].glitched, true)
			-- a second dawn call (or a late listener) must not undo it
			dawnBreaks(w)
			check.eq(profile.bots[2].glitched, true)
			-- and the next night's dawn clears it
			w.N.rng = scripted({ 0.9 })
			w.N.startNight()
			dawnBreaks(w)
			check.eq(profile.bots[2].glitched, false, "next dawn clears yesterday's glitch")
		end)
	end,

	["dawn: a glitched bot that wanders again is glitched again at dawn"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true, true) })
			local profile = w.DataService.get(player)
			nightFalls(w)
			check.truthy(w.N.isWandering("a"))
			dawnBreaks(w)
			check.eq(profile.bots[1].glitched, true)
		end)
	end,

	-- ------------------------------------------------------------ Reboot
	["reboot: charges the fee once, clears the glitch, cash never goes negative"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("g", "Stage1", true, true) }, function(p)
				p.pizzeria = true
			end)
			local profile = w.DataService.get(player)
			local fee = w.N.rebootFee(profile.bots[1])
			profile.cash = fee + 7
			local result = w.N.reboot(player, "g")
			check.truthy(result.ok)
			check.eq(profile.cash, 7)
			check.eq(profile.bots[1].glitched, false)
			check.eq(w.Bot.modelFor("g"):GetAttribute("Glitched"), false)
			-- a second trigger (spam or a stale prompt) is refused and charges nothing
			local again = w.N.reboot(player, "g")
			falsy(again.ok)
			check.eq(again.reason, "That bot isn't glitched")
			check.eq(profile.cash, 7)
		end)
	end,

	["reboot: too little cash is refused with the fresh price and costs nothing"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("g", "Pad1", true, true) })
			local profile = w.DataService.get(player)
			local fee = w.N.rebootFee(profile.bots[1])
			profile.cash = fee - 1
			local result = w.N.reboot(player, "g")
			falsy(result.ok)
			check.eq(result.reason, `Reboot costs ${fee}`)
			check.eq(lastToast(), `Reboot costs ${fee}`)
			check.eq(profile.cash, fee - 1)
			check.eq(profile.bots[1].glitched, true)
			profile.cash = 0
			falsy(w.N.reboot(player, "g").ok)
			check.eq(profile.cash, 0)
			profile.cash = fee
			check.truthy(w.N.reboot(player, "g").ok)
			check.eq(profile.cash, 0, "exactly enough leaves zero, not below")
		end)
	end,

	["reboot: another player's bot, an unknown bot and spam are refused"] = function()
		inCase(function()
			local w = build()
			local owner = join(w, { record("g", "Pad1", true, true) })
			local other = join(w, { record("theirs", "Pad1", true) })
			local otherProfile = w.DataService.get(other)
			otherProfile.cash = 100000
			local ownerProfile = w.DataService.get(owner)
			ownerProfile.cash = 5000
			falsy(w.N.reboot(other, "g").ok, "not their bot")
			check.eq(otherProfile.cash, 100000)
			check.eq(ownerProfile.bots[1].glitched, true)
			-- firing the owner's Reboot prompt as someone else does nothing
			loader.fire(promptOn(plotOf(w, owner), "RebootPrompt", "g"), other)
			check.eq(ownerProfile.bots[1].glitched, true)
			check.eq(otherProfile.cash, 100000)
			falsy(w.N.reboot(owner, "nope").ok)
			falsy(w.N.reboot(owner, 5).ok)
			falsy(w.N.reboot(owner, "theirs").ok)
			-- spam is cut off after the burst
			for _ = 1, 10 do
				w.N.reboot(owner, "nope")
			end
			check.eq(w.N.reboot(owner, "nope").reason, "Slow down")
			check.eq(ownerProfile.cash, 5000)
		end)
	end,

	["reboot: the prompt trigger from the owner pays and removes the glitch"] = function()
		inCase(function()
			local w = build()
			local owner = join(w, { record("a", "Pad1", true) })
			local profile = w.DataService.get(owner)
			nightFalls(w)
			dawnBreaks(w)
			check.eq(profile.bots[1].glitched, true)
			profile.cash = 1000
			local fee = w.N.rebootFee(profile.bots[1])
			loader.fire(promptOn(plotOf(w, owner), "RebootPrompt", "a"), owner)
			check.eq(profile.bots[1].glitched, false)
			check.eq(profile.cash, 1000 - fee)
		end)
	end,

	-- ------------------------------------------------------------ leaving
	["leaving at night: wander state is gone, the rejoin has bots at home and not glitched"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true), record("b", "Pad2", true) })
			local id = player.UserId
			nightFalls(w)
			check.eq(w.N.wandererCount(player), 2)
			leave(w, player)
			falsy(w.N.isWandering("a"))
			falsy(w.N.isWandering("b"))
			check.eq(w.N.wandererCount(player), 0)
			-- the new session of the same player (memory-only data starts fresh here, so build the
			-- saved shape by hand): bots at their spots, nothing glitched, nothing wandering
			local again = join(w, { record("a", "Pad1", true), record("b", "Pad2", true) }, nil, id)
			local profile = w.DataService.get(again)
			falsy(w.N.isWandering("a"))
			check.eq(profile.bots[1].glitched, false)
			check.eq(profile.bots[2].glitched, false)
			check.eq(w.Bot.modelFor("a"):GetAttribute("Wandering"), false)
			check.eq(poses[w.Bot.modelFor("a")].Position.X, #"Pad1")
			-- dawn finds nothing of the old session
			dawnBreaks(w)
			check.eq(profile.bots[1].glitched, false)
		end)
	end,

	["leaving: nothing leaks to the next owner of the plot"] = function()
		inCase(function()
			local w = build()
			local first = join(w, { record("a", "Pad1", true), record("b", "Pad2", true), record("c", "Pad3", true) })
			nightFalls(w)
			check.eq(w.N.wandererCount(first), 3)
			leave(w, first)
			-- the next owner lands on the same plot (lowest free) mid-night
			local second = join(w, { record("x", "Pad1", true), record("y", "Pad2", true), record("z", "Pad3", true) })
			check.eq(w.N.wandererCount(second), 0)
			falsy(w.N.isWandering("x"))
			falsy(w.Bot.modelFor("x"):GetAttribute("Wandering"))
			check.eq(promptOn(plotOf(w, second), "ResetPrompt", "x"), nil)
			-- the old wanderers' waypoints were freed: a new night can use all of them
			dawnBreaks(w)
			w.N.rng = ALWAYS
			w.N.startNight()
			check.eq(w.N.wandererCount(second), 3)
			dawnBreaks(w)
			local profile = w.DataService.get(second)
			for _, bot in profile.bots do
				check.eq(bot.glitched, true)
			end
		end)
	end,

	["a cancelled walk never drags the bot back: dawn snap home survives the late Completed"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true) })
			moveMode = "deferred"
			nightFalls(w)
			check.truthy(w.N.isWandering("a"))
			local model = w.Bot.modelFor("a")
			local walkTarget = moves[1].target
			dawnBreaks(w)
			check.eq(poses[model].Position.X, #"Pad1", "snapped home at dawn")
			w.flushMoves() -- the cancelled walk's Completed fires after the snap
			check.eq(poses[model].Position.X, #"Pad1", "still home")
			check.truthy(poses[model].Position.X ~= walkTarget.Position.X)
			check.eq(w.DataService.get(player).bots[1].glitched, true)
		end)
	end,

	["a cancelled walk never pops the bot forward: Reset mid-walk"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true) })
			moveMode = "immediate"
			nightFalls(w)
			local model = w.Bot.modelFor("a")
			local start = poses[model]
			local walkTarget = moves[1].target
			check.truthy(w.N.reset(player, "a").ok)
			check.truthy(poses[model] ~= walkTarget, "cancel did not place the bot at the walk's end")
			check.eq(poses[model], start, "bot is where it was when Reset cancelled the walk")
			w.flushMoves()
			check.eq(poses[model].Position.X, #"Pad1", "then it glides home")
		end)
	end,

	["startNight: one owner throwing does not stop the next owner's bots wandering"] = function()
		inCase(function()
			local w = build()
			loader.silence = true
			loader.warnings = {}
			local first = join(w, { record("a", "Pad1", true) })
			local second = join(w, { record("b", "Pad1", true) })
			local real = w.N.world.waypoints
			w.N.world.waypoints = function(plot: any): any
				if plot == plotOf(w, first) then
					error("boom")
				end
				return real(plot)
			end
			nightFalls(w)
			check.truthy(w.N.isWandering("b"), "the second owner still wanders")
			check.eq(w.N.wandererCount(second), 1)
			local warned = false
			for _, text in loader.warnings do
				if string.find(text, "night start failed", 1, true) then
					warned = true
				end
			end
			check.truthy(warned, "the failure was warned about")
			loader.warnings = {}
			w.N.world.waypoints = real
		end)
	end,

	-- ------------------------------------------------------------ clock mirror and movement
	["step: mirrors the shared clock into lighting and Phase attributes, no second clock"] = function()
		inCase(function()
			local w = build()
			attributes.CycleStart = 1000
			clock.now = 1000 + 100
			w.N.step()
			check.eq(clockHours[#clockHours], 7 + 12 * (100 / 360))
			check.eq(phases[#phases], { phase = "Day", left = 260 })
			clock.now = 1000 + 360 + 60
			w.N.step()
			check.eq(phases[#phases].phase, "Night")
			check.eq(phases[#phases].left, 60)
			check.eq(clockHours[#clockHours], 1, "night hour 25 wraps to 1")
			local count = #phases
			w.N.step()
			check.eq(#phases, count, "unchanged phase text is not re-sent")
			attributes.CycleStart = nil
			local hours = #clockHours
			w.N.step()
			check.eq(#clockHours, hours, "no clock before EconomyService stamps CycleStart")
		end)
	end,

	["step: wanderers move on every 25 to 40 seconds and stamp LastMove"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true) })
			attributes.CycleStart = 0
			clock.now = 100
			nightFalls(w)
			local model = w.Bot.modelFor("a")
			local firstMoves = #moves
			check.eq(model:GetAttribute("LastMove"), 100)
			clock.now = 110
			w.N.step()
			check.eq(#moves, firstMoves, "not due yet")
			clock.now = 100 + 25
			w.N.step()
			check.eq(#moves, firstMoves + 1)
			check.eq(model:GetAttribute("LastMove"), 125)
			check.truthy(moves[firstMoves].cancelled, "the previous walk was stopped")
			-- a different waypoint each time (the old one is released, the pick avoids occupied ones only)
			check.eq(w.N.wandererCount(player), 1)
		end)
	end,

	["onPhase wires night start and dawn"] = function()
		inCase(function()
			local w = build()
			local player = join(w, { record("a", "Pad1", true) })
			w.N.rng = ALWAYS
			w.N.onPhase("Night")
			check.truthy(w.N.isWandering("a"))
			w.N.onPhase("Day")
			falsy(w.N.isWandering("a"))
			check.eq(w.DataService.get(player).bots[1].glitched, true)
		end)
	end,
}
