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

-- A stand-in for a Roblox container; indexing yields child markers or the parent. A marker
-- (a module reference) can itself be indexed to reach a module in a subfolder.
local folderProxy: (dir: string) -> any

local function marker(dir: string, name: string): any
	return setmetatable({ __dir = dir, __name = name }, {
		__index = function(_, child: string)
			return marker(dir .. "/" .. name, child)
		end,
	})
end

folderProxy = function(dir: string): any
	return setmetatable({}, {
		__index = function(_, name: string)
			if name == "Parent" then
				return folderProxy(parentDir(dir))
			end
			return marker(dir, name)
		end,
	})
end

-- Specs may register fake services (e.g. ServerStorage) by name before loading modules.
local services: { [string]: any } = {}

local fakeGame: any = {
	PlaceId = 0, -- unpublished: DataService runs memory-only
	JobId = "test-job",
	GetService = function(_self: any, name: string)
		local service = services[name]
		if service ~= nil then
			if type(service) == "table" and service.Shared == nil then
				service.Shared = folderProxy(SHARED_DIR)
			end
			return service
		end
		return { Shared = folderProxy(SHARED_DIR) }
	end,
	BindToClose = function() end,
}

Loader.game = fakeGame -- specs may set PlaceId to simulate a published place

-- A minimal `task` library: spawn runs a coroutine at once, wait suspends it for good (specs
-- never advance time), delay queues its callback for Loader.runDelayed().
local delayed: { () -> () } = {}
Loader.sleepers = {} :: { thread } -- coroutines suspended in task.wait, resumed by Loader.advance
Loader.clock = 0 -- fake os.clock offset, moved by Loader.advance (modules see os.clock() + Loader.clock)

local fakeTask: any = {
	spawn = function(fn: any, ...: any)
		local co = coroutine.create(fn)
		local ok, err = coroutine.resume(co, ...)
		if not ok then
			error(err, 0)
		end
		return co
	end,
	wait = function()
		table.insert(Loader.sleepers, (coroutine.running()))
		coroutine.yield()
		return 0
	end,
	delay = function(_seconds: number, fn: () -> ())
		table.insert(delayed, fn)
	end,
}

-- Specs may silence module warnings (captured into Loader.warnings) while they run.
Loader.silence = false
Loader.warnings = {} :: { string }

-- ProximityPrompts are fakes (Lune's Instances have no events): every one a module creates is
-- recorded in Loader.prompts and exposes Triggered:Connect plus Loader.fire(prompt, player).
Loader.prompts = {} :: { any }

local function fakeSignal(): any
	local handlers: { (...any) -> () } = {}
	local sig: any = { handlers = handlers }
	function sig.Connect(_self: any, fn: (...any) -> ())
		table.insert(handlers, fn)
		return { Disconnect = function() end }
	end
	return sig
end

function Loader.fire(prompt: any, ...: any)
	for _, fn in prompt.Triggered.handlers do
		fn(...)
	end
end

-- ClickDetectors are fakes too: recorded in Loader.clicks, fired with Loader.click(detector, player).
Loader.clicks = {} :: { any }

function Loader.click(detector: any, ...: any)
	for _, fn in detector.MouseClick.handlers do
		fn(...)
	end
end

local fakeInstance: any = {
	new = function(class: string)
		if class == "ClickDetector" then
			local detector: any = { ClassName = class, MouseClick = fakeSignal(), Destroy = function() end }
			table.insert(Loader.clicks, detector)
			return detector
		end
		if class == "ProximityPrompt" then
			local attrs: { [string]: any } = {}
			local prompt: any = {
				ClassName = class,
				Triggered = fakeSignal(),
				attrs = attrs,
				Destroy = function(_self: any) end,
				SetAttribute = function(_self: any, name: string, value: any)
					attrs[name] = value
				end,
				GetAttribute = function(_self: any, name: string)
					return attrs[name]
				end,
			}
			table.insert(Loader.prompts, prompt)
			return prompt
		end
		return roblox.Instance.new(class :: any)
	end,
}

local function makeEnv(path: string): { [string]: any }
	local env: { [string]: any } = {
		assert = assert, error = error, ipairs = ipairs, next = next, pairs = pairs,
		pcall = pcall, select = select, setmetatable = setmetatable, getmetatable = getmetatable,
		tonumber = tonumber, tostring = tostring, type = type, typeof = typeof, unpack = table.unpack,
		rawget = rawget, rawset = rawset, rawequal = rawequal, xpcall = xpcall,
		print = print,
		warn = function(...: any)
			if Loader.silence then
				table.insert(Loader.warnings, table.concat({ ... }, " "))
			else
				warn(...)
			end
		end,
		math = math, string = string, table = table,
		os = setmetatable({ clock = function() return os.clock() + Loader.clock end }, { __index = os }), bit32 = bit32,
		utf8 = utf8, coroutine = coroutine, buffer = buffer,
		Vector3 = roblox.Vector3, CFrame = roblox.CFrame, Color3 = roblox.Color3,
		Enum = roblox.Enum, Instance = fakeInstance, UDim2 = roblox.UDim2,
		Vector2 = roblox.Vector2, ColorSequence = roblox.ColorSequence,
		game = fakeGame,
		task = fakeTask,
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

-- Moves the fake clock forward in `step` increments, resuming every coroutine suspended in
-- task.wait at each increment (waiters that wait again are resumed at the next one).
function Loader.advance(seconds: number, step: number?)
	local dt = step or 0.1
	local elapsed = 0
	while elapsed < seconds do
		elapsed += dt
		Loader.clock += dt
		local list = Loader.sleepers
		Loader.sleepers = {}
		for _, co in list do
			if coroutine.status(co) == "suspended" then
				coroutine.resume(co)
			end
		end
	end
end

-- Runs (and clears) every callback queued by task.delay.
function Loader.runDelayed()
	local list = delayed
	delayed = {}
	for _, fn in list do
		fn()
	end
end

-- Forgets every loaded module so the next load sees freshly set fake services.
function Loader.reset()
	cache = {}
end

function Loader.load(path: string): any
	return loadFile(path)
end

return Loader
