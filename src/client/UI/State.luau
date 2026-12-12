--!strict
-- The client's copy of the server snapshot. Fetches it with GetState (retrying while the server
-- answers nil or is not reachable yet) and follows the State event. Also wraps RemoteFunction calls.
local Logic = require(script.Parent.Logic)
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)

local State = {}

export type Snapshot = Logic.Snapshot
export type Result = { ok: boolean, reason: string? }

local changed = Instance.new("BindableEvent")
State.changed = changed.Event
local current: Snapshot? = nil

local RETRY_SECONDS = 1.5

function State.get(): Snapshot?
	return current
end

local function accept(value: unknown)
	if type(value) == "table" and type((value :: any).cash) == "number" then
		current = value :: any
		changed:Fire(current)
	end
end

function State.start()
	Net.ev("State").OnClientEvent:Connect(accept)
	task.spawn(function()
		local remote = Net.fn("GetState")
		while current == nil do
			local ok, result = pcall(function(): any
				return remote:InvokeServer()
			end)
			if ok and result ~= nil then
				accept(result)
			end
			if current == nil then
				task.wait(RETRY_SECONDS)
			end
		end
	end)
end

-- Calls a RemoteFunction with an intent; always returns a result (never throws, never nil).
function State.invoke(name: string, arg: any?): Result
	local ok, result = pcall(function(): any
		return Net.fn(name):InvokeServer(arg)
	end)
	if not ok or type(result) ~= "table" then
		return { ok = false, reason = "Could not reach the server" }
	end
	local data: any = result
	if data.ok == true then
		return { ok = true }
	end
	local reason = if type(data.reason) == "string" then data.reason else "That didn't work"
	return { ok = false, reason = reason }
end

return State
