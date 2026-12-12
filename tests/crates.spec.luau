--# selene: allow(multiple_statements)
--!strict
-- Shop, crates, carrying: Review Focus 1 (nothing lost on leave) and 4 (exploit calls rejected).
-- Runs the real services against a fake world: Lune Instances for the plot, fake remotes,
-- fake ProximityPrompts (see loader), DataService in memory-only mode.
local roblox = require("@lune/roblox")
local loader = require("./loader")
local check = require("./check")

local function signal(): any
	local handlers: { (...any) -> () } = {}
	local sig: any = {}
	function sig.Connect(_self: any, fn: (...any) -> ())
		table.insert(handlers, fn)
		return { Disconnect = function() end }
	end
	function sig.fire(_self: any, ...: any)
		for _, fn in handlers do
			fn(...)
		end
	end
	return sig
end

local toasts: { { player: any, text: string } } = {}
local remotes: { [string]: any } = {}

local function remote(name: string): any
	local r = remotes[name]
	if r == nil then
		r = {
			IsA = function()
				return true
			end,
			FireClient = function(_self: any, player: any, text: string)
				table.insert(toasts, { player = player, text = text })
			end,
			OnServerEvent = signal(),
		}
		remotes[name] = r
	end
	return r
end

local worlds: { [string]: any } = {}

-- A fake DataStore for the published world: UpdateAsync applies the transform at once and, while
-- `hold` is set, suspends the calling thread (the save is "in flight") until the spec resumes it.
local dataStore: any = { data = {}, hold = false }
function dataStore.GetAsync()
	return nil
end
function dataStore.UpdateAsync(_self: any, key: string, transform: (any) -> any)
	local result = transform(dataStore.data[key])
	if result ~= nil then
		dataStore.data[key] = result
	end
	if dataStore.hold then
		coroutine.yield()
	end
end

local function part(name: string, parent: any, x: number, size: any): any
	local p = roblox.Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = roblox.CFrame.new(x, 0, 0)
	p.Parent = parent
	return p
end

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
	for i = 1, 2 do
		local plot = roblox.Instance.new("Model")
		plot.Name = "Plot" .. i
		plot:SetAttribute("PlotIndex", i)
		plot.Parent = plots
		part("Spawn", plot, i * 100, roblox.Vector3.new(4, 0.2, 4))
		part("DeliveryZone", plot, i * 100 + 10, roblox.Vector3.new(8, 0.2, 7))
		part("Computer", plot, i * 100 + 20, roblox.Vector3.new(6, 3, 3))
		part("Shelf", plot, i * 100 + 30, roblox.Vector3.new(12, 8, 3))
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
	loader.setService("DataStoreService", { GetDataStore = function() return dataStore end })
	local mods: any = {
		Config = loader.load("src/shared/Config.luau"),
		PartCatalog = loader.load("src/shared/PartCatalog.luau"),
		BotRules = loader.load("src/shared/BotRules.luau"),
		DataService = loader.load("src/server/Data/DataService.luau"),
		PlotService = loader.load("src/server/Services/PlotService.luau"),
		Shop = loader.load("src/server/Services/ShopService.luau"),
		Delivery = loader.load("src/server/Services/DeliveryService.luau"),
		Carry = loader.load("src/server/Services/CarryService.luau"),
	}
	mods.remotes = remotes
	mods.DataService.isMemoryOnly() -- probe now, while PlaceId is set for this world
	mods.PlotService.init()
	mods.Shop.start()
	mods.Delivery.start()
	mods.Carry.start()
	loader.setService("Workspace", nil)
	loader.setService("ReplicatedStorage", nil)
	loader.setService("RunService", nil)
	loader.setService("CollectionService", nil)
	loader.setService("DataStoreService", nil)
	loader.reset()
	loader.game.PlaceId = 0
	mods.key = key
	worlds[key] = mods
	return mods
end

local nextId = 100
local joined: { any } = {}

-- A joined player the way Main sets one up: profile, plot, crates, carry watch.
local function join(w: any, withPlot: boolean?): any
	remotes = w.remotes -- each world's services registered their handlers on their own remotes
	nextId += 1
	local character: any = {
		FindFirstChild = function(_self: any, name: string)
			if name == "HumanoidRootPart" then
				return { IsA = function(_s: any, c: string) return c == "BasePart" end, CFrame = roblox.CFrame.new() }
			end
			return nil
		end,
		FindFirstChildOfClass = function() return { Health = 100 } end,
	}
	local player: any = {
		UserId = nextId, Name = "P" .. nextId, DisplayName = "P" .. nextId, Parent = true,
		Character = character, CharacterRemoving = signal(), CharacterAdded = signal(),
	}
	w.DataService.load(player)
	table.insert(joined, { player = player, w = w })
	if withPlot ~= false then
		w.PlotService.assign(player)
		w.Carry.watch(player)
		w.Delivery.load(player)
	end
	return player
end

-- Runs a release on its own thread (the fake task.wait suspends threads) and starts it.
local inflight: { thread } = {}
local function startRelease(w: any, p: any): thread
	local co = coroutine.create(function()
		w.DataService.release(p)
	end)
	table.insert(inflight, co)
	coroutine.resume(co)
	return co
end

local function inCase(fn: () -> ())
	loader.silence = true
	loader.warnings = {}
	local ok, err = pcall(fn)
	dataStore.hold = false
	-- finish any save a case left in flight, then everyone leaves like Main's PlayerRemoving:
	-- plots are freed for the next case
	for _, co in inflight do
		while coroutine.status(co) == "suspended" do
			coroutine.resume(co)
		end
	end
	inflight = {}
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
		if string.find(text, "release hook failed", 1, true) then
			table.insert(failed, text)
		end
	end
	if not ok then
		error(err, 0)
	end
	check.eq(failed, {}, "a release hook errored")
end

local function openPrompts(from: number): { any }
	local out = {}
	for i = from + 1, #loader.prompts do
		local p = loader.prompts[i]
		if p.ActionText == "Open" then
			table.insert(out, p)
		end
	end
	return out
end

local function total(profile: any): number
	local n = 0
	for _, count in profile.inventory do
		n += count
	end
	return n
end

local function crateModels(w: any, player: any): number
	local folder = w.PlotService.get(player).model:FindFirstChild("Crates")
	return if folder then #folder:GetChildren() else 0
end

return {
	["pickSlot prefers free slots, then the oldest box, else waits"] = function()
		inCase(function()
			local D = build().Delivery
			check.eq(select(1, D.pickSlot({}, 12)), 1)
			local full: any = {}
			for i = 1, 12 do
				full[i] = { kind = "crate", seq = i }
			end
			check.eq(select(1, D.pickSlot(full, 12)), nil)
			full[5] = { kind = "box", seq = 9 }
			full[7] = { kind = "box", seq = 3 }
			local slot, evict = D.pickSlot(full, 12)
			check.eq(slot, 7)
			check.eq(evict, true)
			full[5] = nil
			slot, evict = D.pickSlot(full, 12)
			check.eq(slot, 5)
			check.eq(evict, false)
		end)
	end,

	["starter crates appear at once and survive until opened"] = function()
		inCase(function()
			local w = build()
			local before = #loader.prompts
			local p = join(w)
			local profile = w.DataService.get(p)
			check.eq(#profile.crates, 10)
			check.eq(#openPrompts(before), 10)
			check.eq(crateModels(w, p), 10)
			check.eq(profile.inventory, {})
		end)
	end,

	["a crate prompt fired twice in one frame gives one part"] = function()
		inCase(function()
			local w = build()
			local before = #loader.prompts
			local p = join(w)
			local profile = w.DataService.get(p)
			local prompts = openPrompts(before)
			loader.fire(prompts[1], p)
			loader.fire(prompts[1], p)
			check.eq(#profile.crates, 9, "exactly one crate consumed")
			check.truthy(w.Carry.peek(p) ~= nil, "holding the part")
			check.eq(profile.inventory, {})
			-- another crate while the hands are full: refused, crate kept
			loader.fire(prompts[2], p)
			check.eq(#profile.crates, 9)
			check.eq(toasts[#toasts].text, "Hands full — store it first")
			-- the empty box recycles once for RECYCLE_CASH
			local recycle: any
			for i = before + 1, #loader.prompts do
				if string.find(loader.prompts[i].ActionText, "Recycle", 1, true) then
					recycle = loader.prompts[i]
				end
			end
			check.truthy(recycle, "recycle prompt")
			loader.fire(recycle, p)
			loader.fire(recycle, p)
			check.eq(profile.cash, w.Config.RECYCLE_CASH)
		end)
	end,

	["someone else's crate prompt does nothing"] = function()
		inCase(function()
			local w = build()
			local before = #loader.prompts
			local owner = join(w)
			local thief = join(w)
			local profile = w.DataService.get(owner)
			local prompts = openPrompts(before)
			loader.fire(prompts[1], thief) -- exploiter fires the owner's prompt remotely
			check.eq(#profile.crates, 10)
			check.eq(w.Carry.peek(thief), nil)
			check.eq(w.Carry.peek(owner), nil)
		end)
	end,

	["leaving while carrying loses nothing"] = function()
		inCase(function()
			local w = build()
			local before = #loader.prompts
			local p = join(w)
			local profile = w.DataService.get(p)
			loader.fire(openPrompts(before)[1], p)
			check.eq(#profile.crates, 9)
			check.truthy(w.Carry.peek(p) ~= nil)
			w.DataService.release(p)
			check.eq(total(profile), 10, "starter kit fully on the shelf")
			check.eq(profile.crates, {})
			check.eq(w.Carry.peek(p), nil)
			check.eq(w.Delivery.accepting(p), false)
			-- BindToClose after PlayerRemoving: second release must not double-add
			w.DataService.release(p)
			check.eq(total(profile), 10)
		end)
	end,

	["leaving with crates queued but not yet visible loses nothing"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local profile = w.DataService.get(p)
			profile.cash = 1000
			local result = remote("BuyPart").OnServerInvoke(p, "scrap_head")
			check.eq(result.ok, true)
			check.eq(#profile.crates, 11, "paid crate is owed from the moment of purchase")
			local prompts = #loader.prompts
			w.DataService.release(p) -- leaves during the delivery delay
			check.eq(total(profile), 11)
			check.eq(profile.crates, {})
			loader.runDelayed() -- the delivery timer fires after the player is gone
			check.eq(#loader.prompts, prompts, "no crate is built for a player who left")
			check.eq(profile.crates, {})
			check.eq(total(profile), 11)
		end)
	end,

	["crates beyond the visible limit wait and take over swept boxes"] = function()
		inCase(function()
			local w = build()
			local before = #loader.prompts
			local p = join(w)
			local profile = w.DataService.get(p)
			profile.cash = 100000
			for _ = 1, 4 do
				check.eq(remote("BuyPart").OnServerInvoke(p, "scrap_head").ok, true)
			end
			check.eq(crateModels(w, p), 10, "bought crates are still in transit")
			loader.runDelayed()
			check.eq(crateModels(w, p), 12, "only CRATE_MAX_VISIBLE show")
			check.eq(#profile.crates, 14)
			loader.fire(openPrompts(before)[1], p)
			check.eq(#profile.crates, 13)
			check.eq(crateModels(w, p), 12, "a waiting crate took the opened box's slot")
			w.DataService.release(p)
			check.eq(total(profile), 14)
		end)
	end,

	["BuyPart rejects exploit input without touching the profile"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local profile = w.DataService.get(p)
			profile.cash = 500
			local snapshot = { cash = profile.cash, crates = #profile.crates }
			local bad: { any } = {
				nil, 42, 0 / 0, math.huge, -math.huge, {}, { id = "scrap_head" }, "", "bogus",
				string.rep("a", 5000), true, function() end, "../scrap_head", "SCRAP_HEAD",
			}
			for i = 1, 14 do
				-- a fresh caller each time so the rate limiter is not what rejects it
				local r = remote("BuyPart").OnServerInvoke(join(w, false), bad[i])
				check.eq(r.reason, "Unknown part", "bad arg " .. tostring(i))
			end
			local own = remote("BuyPart")
			local noPlot = join(w, false)
			check.eq(own.OnServerInvoke(noPlot, "scrap_head").ok, false, "no plot, no purchase")
			check.eq(profile.cash, snapshot.cash)
			check.eq(#profile.crates, snapshot.crates)
			-- gated by stars and by cash
			local gated = own.OnServerInvoke(p, "frame_standard")
			check.eq(gated.ok, false)
			check.eq(gated.reason, "Needs ★1")
			profile.cash = 0
			check.eq(own.OnServerInvoke(p, "scrap_head").reason, "Not enough cash")
			check.eq(profile.cash, 0)
			check.eq(#profile.crates, snapshot.crates)
		end)
	end,

	["BuyPart is rate limited"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local limited = 0
			for _ = 1, 40 do
				local r = remote("BuyPart").OnServerInvoke(p, "frame_giant")
				if r.reason == "Slow down" then
					limited += 1
				end
			end
			check.truthy(limited >= 30, "spam is throttled, got " .. limited)
		end)
	end,

	["SellPart and TakeFromShelf reject bad ids and missing parts"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local profile = w.DataService.get(p)
			local sell, take = remote("SellPart"), remote("TakeFromShelf")
			local sellers: { any } = { 0 / 0, {}, "bogus", false, math.huge }
			for _, arg in sellers do
				check.eq(sell.OnServerInvoke(join(w, false), arg).reason, "Unknown part")
				check.eq(take.OnServerInvoke(join(w, false), arg).reason, "Unknown part")
			end
			check.eq(sell.OnServerInvoke(p, "scrap_head").ok, false, "nothing in inventory")
			check.eq(take.OnServerInvoke(p, "scrap_head").ok, false)
			check.eq(profile.cash, 0)
			profile.inventory.scrap_head = 1
			local r = take.OnServerInvoke(p, "scrap_head")
			check.eq(r.ok, true)
			check.eq(profile.inventory.scrap_head, nil)
			check.eq(w.Carry.peek(p), "scrap_head")
			profile.inventory.scrap_arm = 2
			check.eq(take.OnServerInvoke(p, "scrap_arm").reason, "Hands full — store it first")
			check.eq(profile.inventory.scrap_arm, 2, "nothing taken while carrying")
			-- StoreCarried puts it back; storing again with empty hands does nothing
			remote("StoreCarried").OnServerEvent:fire(p)
			check.eq(w.Carry.peek(p), nil)
			check.eq(profile.inventory.scrap_head, 1)
			remote("StoreCarried").OnServerEvent:fire(p)
			check.eq(profile.inventory.scrap_head, 1)
			-- no working bot yet: selling is refused and nothing changes (soft-lock guard, R44)
			local cashBefore = profile.cash
			local refused = sell.OnServerInvoke(p, "scrap_arm")
			check.eq(refused.ok, false)
			check.eq(refused.reason, "Build a working bot before selling parts")
			check.eq(profile.cash, cashBefore)
			check.eq(profile.inventory.scrap_arm, 2)
			-- with a bootable bot, selling pays the whole-dollar sell price, once per part
			local bootable: any = {}
			for _, id in w.PartCatalog.STARTER_KIT do
				local def = w.PartCatalog.get(id)
				local ok, slot = w.BotRules.canInstall(bootable, id)
				if def and ok and slot then
					bootable[slot] = id
				end
			end
			check.eq(w.BotRules.checkBoot(bootable), true, "starter kit boots")
			table.insert(profile.bots, { id = "b1", name = "Bot", parts = bootable, eyeColor = 1, spot = "Stand", plugged = false, powered = false, glitched = false })
			local price = w.PartCatalog.get("scrap_arm").price
			check.eq(sell.OnServerInvoke(p, "scrap_arm").ok, true)
			check.eq(profile.cash, math.floor(price * w.Config.SELL_FRACTION))
			check.eq(profile.inventory.scrap_arm, 1)
		end)
	end,

	["respawn returns the carried part to the inventory"] = function()
		inCase(function()
			local w = build()
			local p = join(w)
			local profile = w.DataService.get(p)
			profile.inventory.scrap_leg = 1
			check.eq(remote("TakeFromShelf").OnServerInvoke(p, "scrap_leg").ok, true)
			p.CharacterRemoving:fire()
			check.eq(w.Carry.peek(p), nil)
			check.eq(profile.inventory.scrap_leg, 1)
		end)
	end,

	["an autosave while carrying saves the part once, and so does the final save"] = function()
		inCase(function()
			local w = build(true)
			local p = join(w)
			local profile = w.DataService.load(p)
			profile.inventory.prop_cane = 1
			check.eq(remote("TakeFromShelf").OnServerInvoke(p, "prop_cane").ok, true)
			local key = "Player_" .. p.UserId
			w.DataService.save(p)
			check.eq(dataStore.data[key].profile.inventory.prop_cane, 1, "autosave includes the held part once")
			check.eq(profile.inventory.prop_cane or 0, 0, "the live profile still has it in hand, not on the shelf")
			w.DataService.release(p)
			check.eq(dataStore.data[key].profile.inventory.prop_cane, 1, "final save includes it once, not twice")
		end)
	end,

	["a release in flight refuses every handler that touches the profile or the hands"] = function()
		inCase(function()
			local w = build(true)
			local p = join(w)
			local profile = w.DataService.load(p)
			check.eq(w.DataService.isMemoryOnly(), false, "published world uses the fake store")
			profile.cash = 1000
			profile.inventory.scrap_head = 1
			profile.inventory.scrap_arm = 2
			check.eq(remote("TakeFromShelf").OnServerInvoke(p, "scrap_head").ok, true)
			local owed = #profile.crates + 1 + 2 -- crates + carried + shelf arms
			dataStore.hold = true
			local co = startRelease(w, p) -- hooks ran, the final save is now in flight
			check.eq(coroutine.status(co), "suspended")
			check.eq(w.DataService.get(p), nil, "profile is no longer handed out")
			local inventory = total(profile)
			check.eq(inventory, owed + 0, "carried part and crates were folded in by the hooks")
			check.eq(remote("TakeFromShelf").OnServerInvoke(p, "scrap_arm").ok, false)
			check.eq(remote("BuyPart").OnServerInvoke(p, "scrap_head").ok, false)
			check.eq(remote("SellPart").OnServerInvoke(p, "scrap_arm").ok, false)
			remote("StoreCarried").OnServerEvent:fire(p)
			check.eq(w.Carry.give(p, "scrap_leg"), false)
			p.CharacterRemoving:fire()
			check.eq(total(profile), inventory, "inventory unchanged")
			check.eq(profile.cash, 1000)
			check.eq(w.Carry.peek(p), nil)
			dataStore.hold = false
			coroutine.resume(co)
			check.eq(coroutine.status(co), "dead")
			local saved = dataStore.data["Player_" .. p.UserId]
			local savedTotal = 0
			for _, n in saved.profile.inventory do
				savedTotal += n
			end
			check.eq(savedTotal, owed, "nothing lost in the saved snapshot")
		end)
	end,

	["two releases while the first save is in flight run the hooks once"] = function()
		inCase(function()
			local w = build(true)
			local p = join(w)
			local profile = w.DataService.load(p)
			local calls = 0
			w.DataService.onRelease(function(who: any)
				if who == p then
					calls += 1
				end
			end)
			profile.inventory.scrap_head = 1
			check.eq(remote("TakeFromShelf").OnServerInvoke(p, "scrap_head").ok, true)
			dataStore.hold = true
			local first = startRelease(w, p) -- BindToClose
			local second = startRelease(w, p) -- PlayerRemoving
			check.eq(coroutine.status(second), "suspended", "second waits for the first")
			check.eq(calls, 1)
			dataStore.hold = false
			coroutine.resume(first)
			coroutine.resume(second)
			check.eq(coroutine.status(second), "dead")
			check.eq(calls, 1, "hooks ran exactly once")
			check.eq(total(profile), 11, "kit plus the carried part, nothing doubled")
			check.eq(profile.inventory.scrap_head, 2, "kit head plus the carried one")
		end)
	end,
}
