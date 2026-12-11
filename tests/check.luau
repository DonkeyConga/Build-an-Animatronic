--!strict
-- Tiny assertion helpers shared by specs.
local Check = {}

local function show(v: any): string
	if type(v) == "table" then
		local parts = {}
		for k, x in v :: any do
			table.insert(parts, tostring(k) .. "=" .. show(x))
		end
		table.sort(parts)
		return "{" .. table.concat(parts, ", ") .. "}"
	end
	return tostring(v)
end

local function same(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end
	if type(a) ~= "table" then
		return a == b
	end
	for k, v in a :: any do
		if not same(v, (b :: any)[k]) then
			return false
		end
	end
	for k in b :: any do
		if (a :: any)[k] == nil then
			return false
		end
	end
	return true
end

function Check.eq(actual: any, expected: any, msg: string?)
	if not same(actual, expected) then
		error(string.format("%sexpected %s, got %s", msg and (msg .. ": ") or "", show(expected), show(actual)), 2)
	end
end

function Check.truthy(v: any, msg: string?)
	if not v then
		error(msg or "expected truthy value", 2)
	end
end

return Check
