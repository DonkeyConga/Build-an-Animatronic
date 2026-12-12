--!strict
-- Persistence for player profiles: session-locked UpdateAsync saves, retry with backoff,
-- autosave, save on leave (Main calls release from PlayerRemoving) and in BindToClose. Gameplay code only touches the in-memory profile.
-- Memory-only mode (no DataStore access) or a failed load means nothing is ever written.
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")

local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local DataPolicy = require(script.Parent.DataPolicy)
local ProfileSchema = require(script.Parent.ProfileSchema)

type Profile = ProfileSchema.Profile

type State = {
	profile: Profile,
	loaded: boolean,
	lockOwned: boolean,
	saving: boolean,
	releasing: boolean,
	nextSave: number,
}

type Record = { lock: DataPolicy.Lock?, profile: any }

local ATTEMPTS = 5
local AUTOSAVE_SECONDS = 60
local CLOSE_WAIT_SECONDS = 25
local LOCK_RETRIES = 4
local LOCK_RETRY_WAIT = 5
local PREVIOUS_RELEASE_WAIT = 30 -- longest a rejoin waits for the same user's final save

local DataService = {}

local store: DataStore? = nil
local memoryOnly = false
local initialised = false
local ready = false
local states: { [Player]: State } = {}
local releaseHooks: { (Player, Profile) -> () } = {}

local function warnf(msg: string)
	warn("[DataService] " .. msg)
end

local function withRetry(fn: () -> ...any): boolean
	local wait = 1
	for attempt = 1, ATTEMPTS do
		local ok, result = pcall(fn)
		if ok then
			return true
		end
		warnf(`attempt {attempt}/{ATTEMPTS} failed: {tostring(result)}`)
		if attempt < ATTEMPTS then
			task.wait(wait)
			wait = math.min(wait * 2, 16)
		end
	end
	return false
end

local function keyFor(player: Player): string
	return "Player_" .. player.UserId
end

local function snapshot(profile: Profile): Profile
	-- migrate builds a fresh, sanitised copy, so the stored table never aliases live state.
	return ProfileSchema.migrate(profile)
end

local function setup()
	if initialised then
		-- Another caller is probing: wait for it so nobody sees a half-initialised service.
		while not ready do
			task.wait(0.1)
		end
		return
	end
	initialised = true

	local ok = false
	if game.PlaceId ~= 0 then
		local backoff = 1
		for attempt = 1, 3 do
			local success, err = pcall(function()
				local s = DataStoreService:GetDataStore(Config.DATASTORE_NAME)
				s:GetAsync("__probe") -- throws when API access is off
				store = s
			end)
			if success then
				ok = true
				break
			end
			warnf(`startup probe {attempt}/3 failed: {tostring(err)}`)
			if DataPolicy.isNotAllowedError(tostring(err)) or attempt == 3 then
				break
			end
			task.wait(backoff)
			backoff *= 2
		end
	end
	if not ok or store == nil then
		memoryOnly = true
		store = nil
		warnf("DataStore unavailable: memory-only mode, nothing will be saved")
	end

	ready = true

	game:BindToClose(function()
		local pending = 0
		for player in states do
			pending += 1
			task.spawn(function()
				DataService.release(player)
				pending -= 1
			end)
		end
		if RunService:IsStudio() then
			return
		end
		local deadline = os.clock() + CLOSE_WAIT_SECONDS
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(5)
			local now = os.clock()
			for player, state in states do
				if now >= state.nextSave then
					state.nextSave = now + AUTOSAVE_SECONDS
					task.spawn(DataService.save, player)
				end
			end
		end
	end)
end

function DataService.isMemoryOnly(): boolean
	setup()
	return memoryOnly
end

-- True only when this player's progress will really be written: a loaded profile, a live DataStore
-- and a session lock this server still owns. False for memory-only play, a failed load and a lost lock.
function DataService.isSaving(player: Player): boolean
	setup()
	local state = states[player]
	if state == nil or state.releasing then
		return false
	end
	return DataPolicy.shouldSave({ loaded = state.loaded, memoryOnly = memoryOnly, lockOwned = state.lockOwned })
end

-- The live profile, or nil for an unknown player or one whose release has started. Gameplay
-- handlers must treat nil as "gone": once the release hooks have folded the hands and crates
-- into the profile, nothing may change it before the final save snapshot.
function DataService.get(player: Player): Profile?
	local state = states[player]
	if state == nil or state.releasing then
		return nil
	end
	return state.profile
end

-- DataPolicy.lockBlocks never blocks this server's own JobId, so a player who leaves and rejoins
-- the same server while the first session's final save is still in flight could read the
-- pre-final record and later autosave over the final one. So a load waits (bounded; other players'
-- loads are untouched, each load waits on its own thread) until every releasing state for the same
-- UserId on a different Player object has finished, and loads anyway after the timeout.
local function waitForPreviousSession(player: Player)
	local deadline = os.clock() + PREVIOUS_RELEASE_WAIT
	while true do
		local pending = false
		for other, otherState in states do
			if other ~= player and other.UserId == player.UserId and otherState.releasing then
				pending = true
				break
			end
		end
		if not pending then
			return
		end
		if os.clock() >= deadline then
			warnf(`previous session of {player.Name} is still saving after {PREVIOUS_RELEASE_WAIT}s; loading anyway`)
			return
		end
		task.wait(0.1)
	end
end

-- Claims the session lock and loads the stored profile. Returns the live profile; on any
-- failure the player gets a fresh in-memory profile that is never saved.
function DataService.load(player: Player): Profile
	setup()
	local existing = states[player]
	if existing then
		return existing.profile
	end

	local state: State = {
		profile = ProfileSchema.new(),
		loaded = false,
		lockOwned = false,
		saving = false,
		releasing = false,
		-- Stagger by user id so players do not all save on the same tick.
		nextSave = os.clock() + AUTOSAVE_SECONDS + (player.UserId % AUTOSAVE_SECONDS),
	}

	if memoryOnly or store == nil then
		states[player] = state
		return state.profile
	end
	local dataStore: DataStore = store

	waitForPreviousSession(player)

	local jobId = game.JobId
	for attempt = 1, LOCK_RETRIES do
		local blocked = false
		local tooNew = false
		local loadedProfile: Profile? = nil
		local ok = withRetry(function()
			blocked = false
			tooNew = false
			loadedProfile = nil
			dataStore:UpdateAsync(keyFor(player), function(old: any): any
				blocked = false
				tooNew = false
				loadedProfile = nil
				local now = os.time()
				local record: Record = if type(old) == "table" then old else { profile = nil }
				if DataPolicy.lockBlocks(record.lock, jobId, now) then
					blocked = true
					return nil -- abort: another server owns this save
				end
				if type(record.profile) == "table"
					and DataPolicy.isTooNew(record.profile.version, ProfileSchema.VERSION) then
					tooNew = true
					return nil -- saved by a newer game version: never downgrade it
				end
				local profile = ProfileSchema.migrate(record.profile)
				loadedProfile = profile
				return { lock = { jobId = jobId, time = now }, profile = snapshot(profile) }
			end)
		end)
		if not ok then
			break -- DataStore failing: play in memory, keep the real save untouched
		end
		if tooNew then
			warnf("stored save is from a newer version; playing in memory")
			break
		end
		if not blocked and loadedProfile ~= nil then
			state.profile = loadedProfile
			state.loaded = true
			state.lockOwned = true
			break
		end
		if attempt < LOCK_RETRIES then
			task.wait(LOCK_RETRY_WAIT)
		end
	end

	if not state.loaded then
		warnf(`could not load {player.Name}: playing in memory, save is left untouched`)
	end
	states[player] = state

	if player.Parent == nil then
		DataService.release(player)
	end
	return state.profile
end

local function write(player: Player, state: State, release: boolean)
	if not DataPolicy.shouldSave({ loaded = state.loaded, memoryOnly = memoryOnly, lockOwned = state.lockOwned }) then
		return
	end
	local dataStore = store
	if dataStore == nil or state.saving then
		return
	end
	state.saving = true
	local jobId = game.JobId
	state.profile.lastOnline = os.time()
	local lostLock = false
	local ok = withRetry(function()
		lostLock = false
		dataStore:UpdateAsync(keyFor(player), function(old: any): any
			lostLock = false
			local now = os.time()
			local record: Record? = if type(old) == "table" then old else nil
			if record and DataPolicy.lockBlocks(record.lock, jobId, now) then
				lostLock = true
				return nil -- someone else owns it now: never overwrite
			end
			if record and type(record.profile) == "table"
				and DataPolicy.isTooNew(record.profile.version, ProfileSchema.VERSION) then
				return nil -- newer save appeared: never downgrade it
			end
			return {
				lock = if release then nil else { jobId = jobId, time = now },
				profile = snapshot(state.profile),
			}
		end)
	end)
	state.saving = false
	if lostLock then
		state.lockOwned = false
		warnf(`lost session lock for {player.Name}; further saves disabled`)
	elseif not ok then
		warnf(`save failed for {player.Name}`)
	elseif release then
		state.lockOwned = false
	end
end

function DataService.save(player: Player)
	local state = states[player]
	if state then
		write(player, state, false)
	end
end

-- Registers a hook run at the very top of release, before the final save, so services can fold
-- transient state (the carried part, undelivered crates) into the live profile. Hooks must not
-- yield and must be idempotent; a hook that errors is skipped and never blocks the save.
function DataService.onRelease(hook: (Player, Profile) -> ())
	table.insert(releaseHooks, hook)
end

-- Final save, clears the lock, and forgets the player. Whoever calls it (Main's PlayerRemoving
-- handler or BindToClose), the hooks run synchronously first, before any yield, and only for
-- a player that is still tracked. `releasing` is set first, so DataService.get stops handing out
-- the profile at once. A second call (BindToClose after PlayerRemoving, or the reverse) never
-- re-runs the hooks or writes again: it waits for the first to finish, then returns.
function DataService.release(player: Player)
	local state = states[player]
	if not state then
		return
	end
	if state.releasing then
		while states[player] == state do
			task.wait(0.1)
		end
		return
	end
	state.releasing = true
	for _, hook in releaseHooks do
		xpcall(hook, function(err: any)
			warnf(`release hook failed for {player.Name}: {tostring(err)}`)
		end, player, state.profile)
	end
	while state.saving do -- let an in-flight autosave finish so the final save is not skipped
		task.wait(0.1)
	end
	write(player, state, true)
	states[player] = nil
end

return DataService
