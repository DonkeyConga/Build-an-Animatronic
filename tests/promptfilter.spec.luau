--!strict
local loader = require("./loader")
local check = require("./check")

local function signal()
	local handlers: { [number]: any } = {}
	local nextId = 0
	local sig: any = { handlers = handlers }
	function sig.Connect(_self: any, fn: any)
		nextId += 1
		local id = nextId
		handlers[id] = fn
		return {
			Disconnect = function()
				handlers[id] = nil
			end,
		}
	end
	function sig.fire(_self: any, ...: any)
		for _, fn in handlers do
			fn(...)
		end
	end
	function sig.count(_self: any): number
		local n = 0
		for _ in handlers do
			n += 1
		end
		return n
	end
	return sig
end

local cached: any

-- The loader caches modules, so fakes are built once and shared by the tests.
local function setup()
	if cached then
		return cached
	end
	local added: { [string]: any } = { OwnerOnly = signal(), VisitorOnly = signal() }
	local removed: { [string]: any } = { OwnerOnly = signal(), VisitorOnly = signal() }
	local tagged: { [string]: { any } } = { OwnerOnly = {}, VisitorOnly = {} }
	local tags: { [any]: { [string]: boolean } } = {}
	local collection: any = {
		GetTagged = function(_self: any, tag: string)
			return tagged[tag]
		end,
		GetInstanceAddedSignal = function(_self: any, tag: string)
			return added[tag]
		end,
		GetInstanceRemovedSignal = function(_self: any, tag: string)
			return removed[tag]
		end,
		HasTag = function(_self: any, inst: any, tag: string)
			return (tags[inst] or {})[tag] == true
		end,
	}
	local ownerChanged = signal()
	local plotState = { owner = 5 }
	local plot: any = {
		IsA = function(_self: any, c: string)
			return c == "Model"
		end,
		GetAttribute = function(_self: any, name: string)
			if name == "PlotIndex" then
				return 1
			end
			return plotState.owner
		end,
		GetAttributeChangedSignal = function()
			return ownerChanged
		end,
	}
	local function prompt(...: string): any
		local p: any = {
			Enabled = false,
			Parent = plot,
			Destroying = signal(),
			IsA = function(_self: any, c: string)
				return c == "ProximityPrompt"
			end,
			attrs = {},
			activeChanged = signal(),
			GetAttribute = function(self: any, name: string)
				return self.attrs[name]
			end,
			GetAttributeChangedSignal = function(self: any)
				return self.activeChanged
			end,
		}
		tags[p] = {}
		for _, t in { ... } do
			tags[p][t] = true
		end
		return p
	end
	local promptService: any = { PromptTriggered = signal() }
	loader.setService("CollectionService", collection)
	loader.setService("Players", { LocalPlayer = { UserId = 5 } })
	loader.setService("ProximityPromptService", promptService)
	local PromptFilter = loader.load("src/client/Fx/PromptFilter.luau")
	cached = { PromptFilter = PromptFilter, started = false, added = added, removed = removed, tagged = tagged, tags = tags,
		ownerChanged = ownerChanged, prompt = prompt, plotState = plotState }
	return cached
end

return {
	["attach is idempotent and detach disconnects"] = function()
		local t = setup()
		local p = t.prompt("OwnerOnly", "VisitorOnly")
		table.insert(t.tagged.OwnerOnly, p)
		table.insert(t.tagged.VisitorOnly, p)
		if not t.started then
			t.started = true
			t.PromptFilter.start()
		end
		t.added.OwnerOnly:fire(p)
		check.eq(t.ownerChanged:count(), 1, "one owner connection despite two tags and re-tag")
		check.eq(p.Destroying:count(), 1)
		-- losing one tag keeps it attached; losing both detaches
		t.tags[p].OwnerOnly = nil
		t.removed.OwnerOnly:fire(p)
		check.eq(t.ownerChanged:count(), 1)
		t.tags[p].VisitorOnly = nil
		t.removed.VisitorOnly:fire(p)
		check.eq(t.ownerChanged:count(), 0)
		check.eq(p.Destroying:count(), 0)
	end,
	["destroying disconnects and enabled follows ownership"] = function()
		local t = setup()
		local p = t.prompt("OwnerOnly")
		if not t.started then
			t.started = true
			t.PromptFilter.start()
		end
		t.added.OwnerOnly:fire(p)
		check.eq(p.Enabled, true, "local player owns plot 5")
		p.Destroying:fire()
		check.eq(t.ownerChanged:count(), 0)
		check.eq(p.Destroying:count(), 0)
	end,
	["Active attribute and unowned plots drive Enabled"] = function()
		local t = setup()
		if not t.started then
			t.started = true
			t.PromptFilter.start()
		end
		local owner = t.prompt("OwnerOnly")
		t.added.OwnerOnly:fire(owner)
		check.eq(owner.Enabled, true)
		owner.attrs.Active = false
		owner.activeChanged:fire()
		check.eq(owner.Enabled, false, "Active=false hides an owner prompt")
		owner.attrs.Active = nil
		owner.activeChanged:fire()
		check.eq(owner.Enabled, true, "nil Active means active")

		local visitor = t.prompt("VisitorOnly")
		t.added.VisitorOnly:fire(visitor)
		check.eq(visitor.Enabled, false, "owner never sees visitor prompts")
		t.plotState.owner = 9
		t.ownerChanged:fire()
		check.eq(visitor.Enabled, true, "someone else's plot")
		visitor.attrs.Active = false
		visitor.activeChanged:fire()
		check.eq(visitor.Enabled, false)
		visitor.attrs.Active = nil
		t.plotState.owner = 0
		t.ownerChanged:fire()
		check.eq(visitor.Enabled, false, "unowned plot hides visitor prompts")
		t.plotState.owner = 5
		visitor.Destroying:fire()
		owner.Destroying:fire()
	end,
}
