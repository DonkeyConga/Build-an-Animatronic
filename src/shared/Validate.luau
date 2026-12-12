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

local function inRanges(cp: number, ranges: { { number } }): boolean
	for _, r in ranges do
		if cp >= r[1] and cp <= r[2] then
			return true
		end
	end
	return false
end

-- Rejected outright: C0/C1 controls, soft hyphen, Arabic letter mark, zero-width, bidi
-- and other format characters, BOM.
local FORBIDDEN = {
	{ 0x00, 0x1F }, { 0x7F, 0x9F }, { 0xAD, 0xAD }, { 0x61C, 0x61C },
	{ 0x200B, 0x200F }, { 0x202A, 0x202E }, { 0x2060, 0x206F }, { 0xFEFF, 0xFEFF },
	{ 0xFFF9, 0xFFFB }, -- interlinear annotation
	{ 0xE0000, 0xE007F }, -- tag characters
	{ 0xFE00, 0xFE0E }, { 0xE0100, 0xE01EF }, { 0x180B, 0x180F }, -- variation selectors (FE0F, emoji, stays)
	{ 0x115F, 0x1160 }, { 0x17B4, 0x17B5 }, { 0x3164, 0x3164 }, { 0xFFA0, 0xFFA0 }, -- invisible fillers
}

-- Combining marks: capped so a name cannot stack them into Zalgo text.
local COMBINING = {
	{ 0x0300, 0x036F }, { 0x0483, 0x0489 }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF }, { 0xFE20, 0xFE2F },
}
local MAX_MARKS_IN_A_ROW = 2

-- Allowed inside a name but do not count as visible content.
local BLANK = {
	{ 0x20, 0x20 }, { 0xA0, 0xA0 }, { 0x1680, 0x1680 }, { 0x2000, 0x200A },
	{ 0x2028, 0x2029 }, { 0x202F, 0x202F }, { 0x205F, 0x205F }, { 0x2800, 0x2800 }, { 0x3000, 0x3000 },
}

function Validate.botName(x: unknown): string?
	if type(x) ~= "string" or #x > MAX_NAME_LENGTH * 4 then
		return nil
	end
	local length = utf8.len(x)
	if length == nil then
		return nil
	end
	local codes: { number } = {}
	for _, cp in utf8.codes(x) do
		if inRanges(cp, FORBIDDEN) then
			return nil
		end
		table.insert(codes, cp)
	end
	local first, last = 1, #codes
	while first <= last and inRanges(codes[first], BLANK) do
		first += 1
	end
	while last >= first and inRanges(codes[last], BLANK) do
		last -= 1
	end
	local count = last - first + 1
	if count < 1 or count > MAX_NAME_LENGTH then
		return nil
	end
	if inRanges(codes[first], COMBINING) then
		return nil -- a mark with nothing to attach to
	end
	local marks, run = 0, 0
	for i = first, last do
		if inRanges(codes[i], COMBINING) then
			marks += 1
			run += 1
			if run > MAX_MARKS_IN_A_ROW then
				return nil
			end
		else
			run = 0
		end
	end
	if marks > count // 2 then
		return nil -- more marks than letters (the in-a-row cap already stops stacked Zalgo)
	end
	return utf8.char(table.unpack(codes, first, last))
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
