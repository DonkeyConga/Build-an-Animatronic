--!strict
-- Loads a src/ module under Lune with a fake Roblox environment.
-- Paths are relative to the repo root (run Lune from there).
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local Loader = {}

local cache: { [string]: any } = {}
local SHARED_DIR = "src/shared"

local function parentDir(path: string): string
	return path:match("^(.*)/[^/]+$") or "."
end

local function resolveModule(dir: string, name: string): string
	local file = dir .. "/" .. name .. ".luau"
	if fs.isFile(file) then
		return file
	end
	local init = dir .. "/" .. name .. "/init.luau"
	if fs.isFile(init) then
		return init
	end
	error("module not found: " .. file)
end

local loadFile: (path: string) -> any

-- A stand-in for a Roblox container; indexing yields child markers or the parent.
local function folderProxy(dir: string): any
	return setmetatable({}, {
		__index = function(_, name: string)
			if name == "Parent" then
				return folderProxy(parentDir(dir))
			end
			return { __dir = dir, __name = name }
		end,
	})
end

-- Specs may register fake services (e.g. ServerStorage) by name before loading modules.
local services: { [string]: any } = {}

local fakeGame: any = {
	GetService = function(_self: any, name: string)
		return services[name] or { Shared = folderProxy(SHARED_DIR) }
	end,
}

local function makeEnv(path: string): { [string]: any }
	local env: { [string]: any } = {
		assert = assert, error = error, ipairs = ipairs, next = next, pairs = pairs,
		pcall = pcall, select = select, setmetatable = setmetatable, getmetatable = getmetatable,
		tonumber = tonumber, tostring = tostring, type = type, typeof = typeof, unpack = table.unpack,
		rawget = rawget, rawset = rawset, rawequal = rawequal, xpcall = xpcall,
		print = print, warn = warn,
		math = math, string = string, table = table, os = os, bit32 = bit32,
		utf8 = utf8, coroutine = coroutine, buffer = buffer,
		Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3,
		Enum = roblox.Enum, Instance = roblox.Instance, UDim2 = roblox.UDim2,
		game = fakeGame,
		script = { Parent = folderProxy(parentDir(path)) },
	}
	env.require = function(target: any)
		if type(target) == "table" and target.__name then
			-- Resolved here (not in __index) because fs calls cannot yield inside a metamethod.
			return loadFile(resolveModule(target.__dir, target.__name))
		end
		error("require: unsupported target " .. tostring(target))
	end
	return env
end

loadFile = function(path: string): any
	local cached = cache[path]
	if cached ~= nil then
		return cached.value
	end
	local source = fs.readFile(path)
	local chunk = luau.load(source, { debugName = "=" .. path, environment = makeEnv(path) })
	local value = chunk()
	cache[path] = { value = value }
	return value
end

function Loader.setService(name: string, service: any?)
	services[name] = service
end

function Loader.load(path: string): any
	return loadFile(path)
end

return Loader
