--!strict
-- Pure save/lock decisions so they can be unit-tested without DataStores.
local DataPolicy = {}

DataPolicy.LOCK_STALE_SECONDS = 15 * 60

export type SaveState = { loaded: boolean, memoryOnly: boolean, lockOwned: boolean }
export type Lock = { jobId: string, time: number }

-- A save is allowed only when the stored profile was really loaded, the server is not
-- in memory-only mode, and this server still owns the session lock. A failed load never
-- qualifies, so a default profile can never overwrite a real save.
function DataPolicy.shouldSave(state: SaveState): boolean
	return state.loaded and not state.memoryOnly and state.lockOwned
end

-- True when another server holds a fresh lock on the record.
function DataPolicy.lockBlocks(lock: Lock?, myJobId: string, now: number): boolean
	if lock == nil or type(lock) ~= "table" then
		return false
	end
	if lock.jobId == myJobId then
		return false
	end
	if type(lock.time) ~= "number" then
		return false
	end
	return now - lock.time < DataPolicy.LOCK_STALE_SECONDS
end

-- True when a startup probe error means DataStores can never work here (unpublished place,
-- Studio API access off, forbidden), so retrying is pointless.
function DataPolicy.isNotAllowedError(message: string): boolean
	local m = string.lower(message)
	for _, needle in { "publish", "studio access to apis", "api access", "forbidden", "403" } do
		if string.find(m, needle, 1, true) then
			return true
		end
	end
	return false
end

-- True when a stored save was written by a newer schema than this server understands;
-- older servers must not load (and so downgrade) it.
function DataPolicy.isTooNew(storedVersion: any, currentVersion: number): boolean
	return type(storedVersion) == "number" and storedVersion > currentVersion
end

return DataPolicy
