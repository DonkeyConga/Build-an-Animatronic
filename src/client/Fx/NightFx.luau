--!strict
-- Night look of each plot's hall: the HallLights dim when the phase is Night, and flicker for
-- ~0.6 s whenever a wanderer's LastMove attribute changes. Event driven: the Heartbeat
-- connection exists only while some plot is flickering or fading, and is dropped when idle.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local FxMath = require(script.Parent.FxMath)
local Plots = require(script.Parent.Plots)

local NightFx = {}

local FADE_RATE = 2
local SETTLE = 0.005
local WAIT_SECONDS = 10

type PlotState = {
	lights: { PointLight },
	base: { number },
	level: number, -- current dim multiplier, eases toward the phase's level
	flickerStart: number, -- server time, or -1
	animating: boolean,
}

local states: { PlotState } = {}
local animating: { PlotState } = {}
local heartbeat: RBXScriptConnection? = nil
local targetLevel = 1
local lastSeen: { [Model]: number } = {}
local botConnections: { [Model]: RBXScriptConnection } = {}

local function apply(state: PlotState, factor: number)
	local lights, base = state.lights, state.base
	local scale = state.level * factor
	for i = 1, #lights do
		lights[i].Brightness = base[i] * scale
	end
end

local function stop()
	if heartbeat and #animating == 0 then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

local function onHeartbeat(dt: number)
	local now = Workspace:GetServerTimeNow()
	local i = 1
	while i <= #animating do
		local state = animating[i]
		state.level = FxMath.approach(state.level, targetLevel, dt, FADE_RATE)
		local fading = math.abs(state.level - targetLevel) > SETTLE
		if not fading then
			state.level = targetLevel
		end
		local factor = 1
		if state.flickerStart >= 0 then
			local elapsed = now - state.flickerStart
			if elapsed >= FxMath.FLICKER_SECONDS then
				state.flickerStart = -1
			else
				factor = FxMath.flickerFactor(elapsed)
			end
		end
		apply(state, factor)
		if fading or state.flickerStart >= 0 then
			i += 1
		else
			state.animating = false
			animating[i] = animating[#animating]
			animating[#animating] = nil :: any
		end
	end
	stop()
end

local function wake(state: PlotState)
	if not state.animating then
		state.animating = true
		table.insert(animating, state)
	end
	if heartbeat == nil then
		heartbeat = RunService.Heartbeat:Connect(onHeartbeat)
	end
end

local function currentPhase(): string?
	local phase = ReplicatedStorage:GetAttribute("Phase")
	return if type(phase) == "string" then phase else nil
end

local function setupPlot(plot: Model)
	local folder = plot:WaitForChild("HallLights", WAIT_SECONDS)
	if folder == nil then
		return
	end
	local state: PlotState = { lights = {}, base = {}, level = targetLevel, flickerStart = -1, animating = false }
	for _, part in folder:GetChildren() do
		local light = part:FindFirstChildWhichIsA("PointLight")
		if light then
			table.insert(state.lights, light)
			table.insert(state.base, light.Brightness)
		end
	end
	table.insert(states, state)
	apply(state, 1)

	Plots.watchBots(plot, function(model: Model)
		local previous = model:GetAttribute("LastMove")
		if type(previous) == "number" then
			lastSeen[model] = previous
		end
		botConnections[model] = model:GetAttributeChangedSignal("LastMove"):Connect(function()
			local value = model:GetAttribute("LastMove")
			if FxMath.flickerTrigger(lastSeen[model], value) then
				lastSeen[model] = value :: number
				state.flickerStart = Workspace:GetServerTimeNow()
				wake(state)
			end
		end)
	end, function(model: Model)
		lastSeen[model] = nil
		local connection = botConnections[model]
		if connection then
			botConnections[model] = nil
			connection:Disconnect()
		end
	end)
end

function NightFx.start()
	targetLevel = FxMath.nightLevel(currentPhase())
	ReplicatedStorage:GetAttributeChangedSignal("Phase"):Connect(function()
		local level = FxMath.nightLevel(currentPhase())
		if level == targetLevel then
			return
		end
		targetLevel = level
		for _, state in states do
			wake(state)
		end
	end)
	Plots.each(setupPlot)
end

return NightFx
