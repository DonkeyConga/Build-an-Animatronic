--!strict
-- Argument validators for every client request. All take `unknown` and return a cleaned value
-- or nil; callers drop the request on nil. Never index an argument before validating it.
local PartCatalog = require(script.Parent.PartCatalog)

local Validate = {}

local MAX_ID_LENGTH = 40
local MAX_NAME_LENGTH = 20
local COLOR_COUNT = 12

local SPOTS: { [string]: boolean } = {
	Pad1 = true, Pad2 = true, Pad3 = true, Pad4 = true,
	Stage1 = true, Stage2 = true, Stage3 = true,
}

function Validate.partId(x: unknown): string?
	if type(x) ~= "string" or #x == 0 or #x > MAX_ID_LENGTH then
		return nil
	end
	if PartCatalog.get(x) == nil then
		return nil
	end
	return x
end

function Validate.spot(x: unknown): string?
	if type(x) ~= "string" or not SPOTS[x] then
		return nil
	end
	return x
end

function Validate.colorIndex(x: unknown): number?
	if type(x) ~= "number" or x ~= x then
		return nil
	end
	if x < 1 or x > COLOR_COUNT or x ~= math.floor(x) then
		return nil
	end
	return x
end

function Validate.botName(x: unknown): string?
	if type(x) ~= "string" or #x > MAX_NAME_LENGTH * 4 then
		return nil
	end
	local trimmed = string.match(x, "^%s*(.-)%s*$") :: string
	if utf8.len(trimmed) == nil then
		return nil
	end
	local length = utf8.len(trimmed) :: number
	if length < 1 or length > MAX_NAME_LENGTH then
		return nil
	end
	if string.find(trimmed, "%c") then
		return nil
	end
	return trimmed
end

-- Token bucket per (userId, key). `clock` is injectable so tests are deterministic.
export type RateLimiter = {
	allow: (self: RateLimiter, userId: number, key: string) -> boolean,
	forget: (self: RateLimiter, userId: number) -> (),
}

type Bucket = { tokens: number, last: number }

local RateLimiter = {}
RateLimiter.__index = RateLimiter

function RateLimiter.new(perSecond: number, burst: number, clock: (() -> number)?): RateLimiter
	local self = {
		perSecond = perSecond,
		burst = burst,
		clock = clock or os.clock,
		buckets = {} :: { [number]: { [string]: Bucket } },
	}
	return setmetatable(self, RateLimiter) :: any
end

function RateLimiter.allow(self: any, userId: number, key: string): boolean
	local now: number = self.clock()
	local perUser = self.buckets[userId]
	if not perUser then
		perUser = {}
		self.buckets[userId] = perUser
	end
	local bucket: Bucket? = perUser[key]
	if not bucket then
		bucket = { tokens = self.burst, last = now }
		perUser[key] = bucket
	end
	local b = bucket :: Bucket
	b.tokens = math.min(self.burst, b.tokens + (now - b.last) * self.perSecond)
	b.last = now
	if b.tokens < 1 then
		return false
	end
	b.tokens -= 1
	return true
end

function RateLimiter.forget(self: any, userId: number)
	self.buckets[userId] = nil
end

Validate.RateLimiter = RateLimiter

return Validate
