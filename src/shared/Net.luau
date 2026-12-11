--!strict
-- Remote definitions. The server creates every remote under ReplicatedStorage.Remotes from
-- these two lists; the client only ever looks them up. Clients send intents, never state.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

local FOLDER_NAME = "Remotes"
local WAIT_SECONDS = 15

Net.FUNCTIONS = {
	"BuyPart",
	"TakeFromShelf",
	"SellPart",
	"Deploy",
	"SetEyeColor",
	"RenameBot",
	"UpgradeFuse",
	"BuyPizzeria",
	"GetState",
}

Net.EVENTS = {
	"State",
	"Toast",
	"Away",
	"Fx",
	"StoreCarried",
}

local function contains(list: { string }, name: string): boolean
	return table.find(list, name) ~= nil
end

local function folder(): Instance
	if RunService:IsServer() then
		local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if existing then
			return existing
		end
		error("Net.server() has not been called")
	end
	local found = ReplicatedStorage:WaitForChild(FOLDER_NAME, WAIT_SECONDS)
	if not found then
		error("Remotes folder did not replicate")
	end
	return found
end

-- Server only: creates all remotes. Safe to call once at startup.
function Net.server()
	assert(RunService:IsServer(), "Net.server() is server-only")
	if ReplicatedStorage:FindFirstChild(FOLDER_NAME) then
		return
	end
	local root = Instance.new("Folder")
	root.Name = FOLDER_NAME
	for _, name in Net.FUNCTIONS do
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.Parent = root
	end
	for _, name in Net.EVENTS do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = root
	end
	root.Parent = ReplicatedStorage
end

function Net.fn(name: string): RemoteFunction
	assert(contains(Net.FUNCTIONS, name), "unknown remote function " .. name)
	local found = folder():WaitForChild(name, WAIT_SECONDS)
	assert(found and found:IsA("RemoteFunction"), "missing remote function " .. name)
	return found
end

function Net.ev(name: string): RemoteEvent
	assert(contains(Net.EVENTS, name), "unknown remote event " .. name)
	local found = folder():WaitForChild(name, WAIT_SECONDS)
	assert(found and found:IsA("RemoteEvent"), "missing remote event " .. name)
	return found
end

return Net
