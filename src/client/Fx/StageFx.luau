--!strict
-- By day, while a pizzeria is open and a bot is performing on its stage, the stage lights cycle
-- through colours and the audience bobs along. Everything is put back when the show stops, the
-- night comes, or the player walks out of range. One Heartbeat connection; the "should this plot
-- be running" decision is made a few times a second, the per-frame step only sets colours and poses.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BotAnimator = require(script.Parent.BotAnimator)
local FxMath = require(script.Parent.FxMath)
local Plots = require(script.Parent.Plots)

local StageFx = {}

local RADIUS = 120
local DECIDE_SECONDS = 0.5
local WAIT_SECONDS = 10
local SATURATION = 0.7

type PlotState = {
	model: Model,
	anchor: BasePart,
	spots: { SpotLight },
	spotBase: { Color3 },
	lenses: { BasePart },
	lensBase: { Color3 },
	guests: { Model },
	guestBase: { CFrame },
	guestPhase: { number },
	running: boolean,
}

local states: { PlotState } = {}
local heartbeat: RBXScriptConnection? = nil
local sinceDecide = 0
local cameraPosition = Vector3.zero

local function restore(state: PlotState)
	state.running = false
	for i, spot in state.spots do
		spot.Color = state.spotBase[i]
	end
	for i, lens in state.lenses do
		lens.Color = state.lensBase[i]
	end
	for i, guest in state.guests do
		guest:PivotTo(state.guestBase[i])
	end
end

local function decide()
	local camera = Workspace.CurrentCamera
	if camera then
		cameraPosition = camera.CFrame.Position
	end
	local phase = ReplicatedStorage:GetAttribute("Phase")
	local day = phase ~= "Night"
	for _, state in states do
		local want = day
			and state.model:FindFirstChild("Barrier") == nil
			and (state.anchor.Position - cameraPosition).Magnitude <= RADIUS
			and BotAnimator.performingCount(state.model) > 0
		if want and not state.running then
			state.running = true
		elseif not want and state.running then
			restore(state)
		end
	end
end

local function onHeartbeat(dt: number)
	sinceDecide += dt
	if sinceDecide >= DECIDE_SECONDS then
		sinceDecide = 0
		decide()
	end
	local now = Workspace:GetServerTimeNow()
	for _, state in states do
		if state.running then
			local spots, lenses = state.spots, state.lenses
			for i = 1, #spots do
				spots[i].Color = Color3.fromHSV(FxMath.stageHue(now, i), SATURATION, 1)
			end
			for i = 1, #lenses do
				lenses[i].Color = Color3.fromHSV(FxMath.stageHue(now, i), SATURATION, 1)
			end
			local guests, base, phase = state.guests, state.guestBase, state.guestPhase
			for i = 1, #guests do
				guests[i]:PivotTo(base[i] * CFrame.new(0, FxMath.bobOffset(now, phase[i]), 0))
			end
		end
	end
end

local function setupPlot(plot: Model)
	local lightsFolder = plot:WaitForChild("StageLights", WAIT_SECONDS)
	local audience = plot:WaitForChild("Audience", WAIT_SECONDS)
	if lightsFolder == nil or audience == nil then
		return
	end
	local anchor: BasePart? = nil
	local state: PlotState = {
		model = plot,
		anchor = nil :: any,
		spots = {},
		spotBase = {},
		lenses = {},
		lensBase = {},
		guests = {},
		guestBase = {},
		guestPhase = {},
		running = false,
	}
	-- Light1..N are fixtures with a Spot; Lens1..N are the glowing discs under them (same index).
	for i = 1, 16 do
		local fixture = lightsFolder:FindFirstChild("Light" .. i)
		if fixture == nil then
			break
		end
		if anchor == nil and fixture:IsA("BasePart") then
			anchor = fixture
		end
		local spot = fixture:FindFirstChildWhichIsA("SpotLight")
		if spot then
			table.insert(state.spots, spot)
			table.insert(state.spotBase, spot.Color)
		end
		local lens = lightsFolder:FindFirstChild("Lens" .. i)
		if lens and lens:IsA("BasePart") then
			table.insert(state.lenses, lens)
			table.insert(state.lensBase, lens.Color)
		end
	end
	if anchor == nil then
		return
	end
	state.anchor = anchor
	for _, guest in audience:GetChildren() do
		if guest:IsA("Model") then
			table.insert(state.guests, guest)
			table.insert(state.guestBase, guest:GetPivot())
			local phase = guest:GetAttribute("BobPhase")
			table.insert(state.guestPhase, if type(phase) == "number" then phase else 0)
		end
	end
	table.insert(states, state)
end

function StageFx.start()
	if heartbeat ~= nil then
		return
	end
	Plots.each(setupPlot)
	heartbeat = RunService.Heartbeat:Connect(onHeartbeat)
end

return StageFx
