--# selene: allow(multiple_statements)
--!strict
-- DataService: a same-server rejoin must not read the record while the previous session's
-- final save is still in flight (it would load the pre-final record and later overwrite the final one).
local loader = require("./loader")
local check = require("./check")

type FakePlayer = { UserId: number, Name: string, Parent: any }

-- UpdateAsync computes against the committed data; while `hold` names the key the write stays in
-- flight (the calling thread is suspended) and only commits when the spec resumes it.
local function newStore(): any
	local store: any = { data = {}, hold = "", fail = false, cost = 0 }
	function store.GetAsync()
		return nil
	end
	function store.UpdateAsync(_self: any, key: string, transform: (any) -> any)
		loader.clock += store.cost -- a call takes (fake) time
		if store.fail then
			error("DataStore request failed")
		end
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
	local closeCallback: (() -> ())? = nil
	loader.game.BindToClose = function(_self: any, fn: () -> ())
		closeCallback = fn
	end
	local DataService = loader.load("src/server/Data/DataService.luau")
	DataService.isMemoryOnly() -- probe now, while PlaceId and the fake service are set
	loader.game.BindToClose = function() end -- the default no-op other specs expect
	loader.setService("RunService", nil)
	loader.setService("DataStoreService", nil)
	loader.reset()
	loader.game.PlaceId = 0
	return {
		DataService = DataService,
		store = store,
		close = function()
			(closeCallback :: () -> ())()
		end,
	}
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

	["rejoin that times out plays in memory and the final save survives"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first).cash = 777
		w.store.hold = "Player_1"
		local releasing = spawn(function()
			w.DataService.release(first)
		end)

		loader.silence = true
		loader.warnings = {}
		local rejoined = player(1)
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(rejoined)
		end)
		loader.advance(20)
		check.eq(loaded, nil, "still waiting inside the bound")
		loader.advance(11)
		loader.silence = false
		check.truthy(loaded ~= nil, "the rejoin gets a profile after the timeout")
		check.eq(w.DataService.isSaving(rejoined), false, "but it is memory-only and never saved")
		local warned = false
		for _, message in loader.warnings do
			if string.find(message, "playing in memory", 1, true) then
				warned = true
			end
		end
		check.truthy(warned, "the timeout is logged")

		w.store.hold = ""
		coroutine.resume(releasing) -- the old final save lands late
		check.eq(w.store.data["Player_1"].profile.cash, 777, "the final save is stored")
		check.eq(w.store.data["Player_1"].lock, nil, "and the lock is cleared")
		loaded.cash = 5
		loader.advance(130) -- autosave interval passes
		w.DataService.release(rejoined)
		check.eq(w.store.data["Player_1"].profile.cash, 777, "the memory-only session never overwrites it")
	end,

	["an autosave that is retrying gives way to the final save"] = function()
		local w = build()
		local p = player(1)
		local profile = w.DataService.load(p)
		profile.cash = 321
		w.store.fail = true
		loader.silence = true
		loader.warnings = {}
		spawn(function()
			w.DataService.save(p) -- fails, then sleeps before retrying
		end)
		local released = false
		spawn(function()
			w.DataService.release(p)
			released = true
		end)
		check.eq(released, false, "release waits for the autosave to give way")
		w.store.fail = false
		loader.advance(0.7) -- less than the autosave's 1 s backoff
		loader.silence = false
		check.truthy(released, "the final save did not wait out the autosave's retries")
		check.eq(w.store.data["Player_1"].profile.cash, 321, "final save stored")
		check.eq(w.store.data["Player_1"].lock, nil, "lock cleared")
	end,

	["the final save stops retrying at its deadline"] = function()
		local w = build()
		local p = player(1)
		w.DataService.load(p).cash = 9
		w.store.fail = true
		w.store.cost = 6 -- every UpdateAsync takes 6 s
		loader.silence = true
		loader.warnings = {}
		local startedAt = loader.clock
		local finishedAt: number? = nil
		spawn(function()
			w.DataService.release(p)
			finishedAt = loader.clock
		end)
		loader.advance(90)
		loader.silence = false
		check.truthy(finishedAt ~= nil, "release finishes even though the store keeps failing")
		-- FINAL_SAVE_SECONDS (20) plus the one call that was already running at the deadline
		check.truthy((finishedAt :: number) - startedAt <= 20 + 6, "release is bounded by the final-save deadline")
	end,

	["a player who leaves while waiting never touches the store"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first)
		local before = w.store.data["Player_1"]
		local rejoined = player(1)
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(rejoined)
		end)
		check.eq(loaded, nil, "waiting for the live session of the same user")
		rejoined.Parent = nil
		loader.advance(0.2)
		check.truthy(loaded ~= nil, "the load returns")
		check.eq(w.DataService.isSaving(rejoined), false, "untracked and never saved")
		check.truthy(w.store.data["Player_1"] == before, "the record is untouched")
	end,

	["a player who leaves after the lock claim only clears the lock"] = function()
		local w = build()
		local p = player(1)
		w.DataService.load(p).cash = 40
		w.DataService.release(p)
		local lastOnline = 1000 -- an old stamp the leaving load must not refresh
		w.store.data["Player_1"].profile.lastOnline = lastOnline

		local again = player(1)
		w.store.hold = "Player_1"
		local loaded: any = nil
		local co = spawn(function()
			loaded = w.DataService.load(again)
		end)
		again.Parent = nil -- leaves while the claim is in flight
		w.store.hold = ""
		coroutine.resume(co)
		check.truthy(loaded ~= nil, "the load returned")
		check.eq(w.store.data["Player_1"].lock, nil, "the lock is handed back")
		check.eq(w.store.data["Player_1"].profile.cash, 40, "the profile is as it was")
		check.eq(w.store.data["Player_1"].profile.lastOnline, lastOnline, "lastOnline is not stamped")
		check.eq(w.DataService.isSaving(again), false, "not tracked")
	end,

	["a load that finishes after the server starts closing never claims the lock"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first).cash = 12
		local rejoined = player(1)
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(rejoined)
		end)
		check.eq(loaded, nil, "waiting for the first session")
		spawn(function()
			w.close() -- BindToClose: releases the first session and waits for loads in flight
		end)
		loader.advance(2)
		check.truthy(loaded ~= nil, "the load returned")
		check.eq(w.DataService.isSaving(rejoined), false, "untracked, never saved")
		check.eq(w.store.data["Player_1"].lock, nil, "no lock was claimed")
		check.eq(w.store.data["Player_1"].profile.cash, 12, "the first session's save stands")
	end,

	["a rejoin also waits for a live session of the same user"] = function()
		local w = build()
		local first = player(1)
		w.DataService.load(first).cash = 12
		local loaded: any = nil
		spawn(function()
			loaded = w.DataService.load(player(1))
		end)
		check.eq(loaded, nil, "waiting")
		w.DataService.release(first)
		loader.advance(0.2)
		check.truthy(loaded ~= nil, "loaded after the first session ended")
		check.eq(loaded.cash, 12, "with its saved progress")
	end,

	["snapshot hooks add to the saved copy only, once, and nothing after release"] = function()
		local w = build()
		local p = player(1)
		local profile = w.DataService.load(p)
		local hand: string? = "frame_small"
		w.DataService.onSnapshot(function(_player: any, copy: any)
			if hand ~= nil then
				table.insert(copy.crates, hand)
			end
		end)
		w.DataService.onRelease(function(_player: any, live: any)
			if hand ~= nil then
				table.insert(live.crates, hand)
				hand = nil
			end
		end)
		local before = #profile.crates
		w.DataService.save(p)
		check.eq(#w.store.data["Player_1"].profile.crates, before + 1, "autosave includes the held part once")
		check.eq(#profile.crates, before, "the live profile is untouched")
		w.DataService.release(p)
		check.eq(#w.store.data["Player_1"].profile.crates, before + 1, "final save includes it once")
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
