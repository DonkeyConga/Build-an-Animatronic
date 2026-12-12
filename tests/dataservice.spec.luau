--!strict
-- DataService: a same-server rejoin must not read the record while the previous session's
-- final save is still in flight (it would load the pre-final record and later overwrite the final one).
local loader = require("./loader")
local check = require("./check")

type FakePlayer = { UserId: number, Name: string, Parent: any }

-- UpdateAsync computes against the committed data; while `hold` names the key the write stays in
-- flight (the calling thread is suspended) and only commits when the spec resumes it.
local function newStore(): any
	local store: any = { data = {}, hold = "" }
	function store.GetAsync()
		return nil
	end
	function store.UpdateAsync(_self: any, key: string, transform: (any) -> any)
		local result = transform(store.data[key])
		if store.hold == key then
			coroutine.yield()
		end
		if result ~= nil then
			store.data[key] = result
		end
	end
	return store
end

local function build(): any
	loader.reset()
	loader.sleepers = {}
	loader.game.PlaceId = 7
	local store = newStore()
	loader.setService("RunService", { IsStudio = function() return false end })
	loader.setService("DataStoreService", { GetDataStore = function() return store end })
	local DataService = loader.load("src/server/Data/DataService.luau")
	DataService.isMemoryOnly() -- probe now, while PlaceId and the fake service are set
	loader.setService("RunService", nil)
	loader.setService("DataStoreService", nil)
	loader.reset()
	loader.game.PlaceId = 0
	return { DataService = DataService, store = store }
end

local function player(userId: number): FakePlayer
	return { UserId = userId, Name = "P" .. userId, Parent = {} }
end

-- Starts `fn` on its own coroutine (the way task.spawn does), returning it.
local function spawn(fn: () -> ()): thread
	local co = coroutine.create(fn)
	assert(coroutine.resume(co))
	return co
end

return {
	["rejoin waits for the previous final save, then loads it"] = function()
		local w = build()
		local first = player(1)
		local profile = w.DataService.load(first)
		check.truthy(w.DataService.isSaving(first), "first session owns the lock")
		profile.cash = 777

		w.store.hold = "Player_1"
		local releasing = spawn(function()
			w.DataService.release(first)
		end)
		check.eq(w.store.data["Player_1"].profile.cash ~= 777, true, "final save is still in flight")

		local rejoined = player(1)
		local other = player(2)
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(rejoined)
		end)
		check.eq(loaded, nil, "the rejoin is waiting for the final save")
		local otherLoaded: any = nil
		spawn(function()
			otherLoaded = w.DataService.load(other)
		end)
		check.truthy(otherLoaded ~= nil, "another player's load is not held up")
		check.truthy(w.DataService.isSaving(other), "the other player's profile is saved normally")

		w.store.hold = ""
		coroutine.resume(releasing) -- the final save lands
		loader.advance(0.2)
		check.truthy(loaded ~= nil, "the rejoin loaded once the release finished")
		check.eq(loaded.cash, 777, "the rejoin sees the final save, not the pre-final record")
		check.truthy(w.DataService.isSaving(rejoined), "the rejoin owns the lock and saves")
	end,

	["rejoin loads anyway after the wait times out"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first).cash = 777
		w.store.hold = "Player_1"
		local releasing = spawn(function()
			w.DataService.release(first)
		end)

		loader.silence = true
		loader.warnings = {}
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(player(1))
		end)
		loader.advance(20)
		check.eq(loaded, nil, "still waiting inside the bound")
		w.store.hold = "" -- the in-flight save stays suspended; later writes go through
		loader.advance(11)
		loader.silence = false
		check.truthy(loaded ~= nil, "loaded after the timeout")
		local warned = false
		for _, message in loader.warnings do
			if string.find(message, "loading anyway", 1, true) then
				warned = true
			end
		end
		check.truthy(warned, "the timeout is logged")
		coroutine.resume(releasing)
	end,

	["a rejoin with no release in flight loads at once"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first).cash = 55
		w.DataService.release(first)
		local loaded = w.DataService.load(player(1))
		check.eq(loaded.cash, 55, "saved progress is loaded")
	end,
}
