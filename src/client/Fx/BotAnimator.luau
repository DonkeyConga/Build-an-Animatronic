--!strict
-- Animates bot models on the client by moving their Motor6D C0 offsets from a cached base:
--   Dance  - a powered bot on a stage: arms swing, head bobs, torso sways.
--   Idle   - a powered bot on a pad or the stand: slow sway.
--   Wander - a wandering bot: eyes turn red and the head follows the local player (+-70 deg).
--   Boot   - the {kind="boot"} Fx: a head turn and an eye flicker (on top of the mode above).
-- One Heartbeat connection serves every bot. Bots further than ANIMATE_RADIUS from the camera
-- are left alone (and put back to their rest pose once). Classification (mode, distance, red
-- eyes) runs a few times a second; the per-frame step only multiplies numbers and sets C0.
-- Models are rebuilt by the server on every change, so an entry lives exactly as long as its
-- model sits in the plot's Bots folder.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage").Shared

local Config = require(Shared.Config)
local Net = require(Shared.Net)
local FxMath = require(script.Parent.FxMath)
local Plots = require(script.Parent.Plots)

local BotAnimator = {}

local ANIMATE_RADIUS = 120
local CLASSIFY_SECONDS = 0.25
local STAGE_RADIUS_SQ = 4 * 4 -- horizontal distance from a Stage part that counts as "on stage"
local MAX_EYE_SCANS = 8
local RED = Color3.fromRGB(255, 40, 40)
local EYES_OFF_TRANSPARENCY = 0.85

local MODE_NONE = 0
local MODE_IDLE = 1
local MODE_DANCE = 2
local MODE_WANDER = 3

type PlotInfo = {
	model: Model,
	stages: { BasePart },
	performing: number,
}

type Entry = {
	model: Model,
	plot: PlotInfo,
	botId: string,
	phase: number,
	scale: number,
	ready: boolean,
	root: BasePart?,
	torso: BasePart?,
	neck: Motor6D?,
	shoulderL: Motor6D?,
	shoulderR: Motor6D?,
	rootJoint: Motor6D?,
	neckBase: CFrame,
	shoulderLBase: CFrame,
	shoulderRBase: CFrame,
	rootBase: CFrame,
	eyes: { BasePart },
	eyeLights: { PointLight },
	eyeColors: { Color3 },
	eyeScans: number,
	active: boolean,
	mode: number,
	posed: boolean,
	yaw: number,
	bootStart: number,
	eyesLit: boolean,
	red: boolean,
}

local plots: { [Model]: PlotInfo } = {}
local entries: { Entry } = {}
local byModel: { [Model]: Entry } = {}
local byId: { [string]: Entry } = {}
local heartbeat: RBXScriptConnection? = nil
local sinceClassify = 0
local cameraPosition = Vector3.zero
local targetPart: BasePart? = nil
local danceAllowed = true

-- ---------------------------------------------------------------- setup

local function plotInfo(plot: Model): PlotInfo
	local info = plots[plot]
	if info == nil then
		local stages: { BasePart } = {}
		for i = 1, 3 do
			local stage = plot:FindFirstChild("Stage" .. i, true)
			if stage and stage:IsA("BasePart") then
				table.insert(stages, stage)
			end
		end
		info = { model = plot, stages = stages, performing = 0 }
		plots[plot] = info
	end
	return info :: PlotInfo
end

local function scanEyes(entry: Entry)
	entry.eyeScans += 1
	table.clear(entry.eyes)
	table.clear(entry.eyeLights)
	table.clear(entry.eyeColors)
	for _, d in entry.model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("EyeGlow") then
			table.insert(entry.eyes, d)
			table.insert(entry.eyeColors, d.Color)
			for _, child in d:GetChildren() do
				if child:IsA("PointLight") then
					table.insert(entry.eyeLights, child)
				end
			end
		end
	end
end

local function motor(parent: Instance?, name: string): Motor6D?
	local found = parent and parent:FindFirstChild(name)
	if found and found:IsA("Motor6D") then
		return found
	end
	return nil
end

-- Caches the skeleton once; false while the model has not fully arrived.
local function trySetup(entry: Entry): boolean
	local model = entry.model
	local root = model:FindFirstChild("Root")
	local torso = model:FindFirstChild("Torso")
	if root == nil or torso == nil or not root:IsA("BasePart") or not torso:IsA("BasePart") then
		return false
	end
	local neck = motor(torso, "Neck")
	local shoulderL = motor(torso, "ShoulderL")
	local shoulderR = motor(torso, "ShoulderR")
	local rootJoint = motor(root, "RootJoint")
	if neck == nil or shoulderL == nil or shoulderR == nil or rootJoint == nil then
		return false
	end
	entry.root = root
	entry.torso = torso
	entry.neck = neck
	entry.shoulderL = shoulderL
	entry.shoulderR = shoulderR
	entry.rootJoint = rootJoint
	entry.neckBase = neck.C0
	entry.shoulderLBase = shoulderL.C0
	entry.shoulderRBase = shoulderR.C0
	entry.rootBase = rootJoint.C0
	scanEyes(entry)
	entry.ready = true
	return true
end

local function resetPose(entry: Entry)
	local neck, shoulderL, shoulderR, rootJoint = entry.neck, entry.shoulderL, entry.shoulderR, entry.rootJoint
	if neck and shoulderL and shoulderR and rootJoint then
		neck.C0 = entry.neckBase
		shoulderL.C0 = entry.shoulderLBase
		shoulderR.C0 = entry.shoulderRBase
		rootJoint.C0 = entry.rootBase
	end
	entry.posed = false
	entry.yaw = 0
end

-- ---------------------------------------------------------------- eyes

local function setEyesLit(entry: Entry, lit: boolean)
	if entry.eyesLit == lit then
		return
	end
	entry.eyesLit = lit
	for _, eye in entry.eyes do
		eye.Transparency = if lit then 0 else EYES_OFF_TRANSPARENCY
	end
	for _, light in entry.eyeLights do
		light.Enabled = lit
	end
end

local function setRed(entry: Entry, red: boolean)
	if entry.red == red then
		return
	end
	entry.red = red
	if red then
		for i, eye in entry.eyes do
			entry.eyeColors[i] = eye.Color
			eye.Color = RED
		end
		for _, light in entry.eyeLights do
			light.Color = RED
		end
	else
		for i, eye in entry.eyes do
			local original: Color3? = entry.eyeColors[i]
			if original ~= nil and eye.Color == RED then
				eye.Color = original
				for _, child in eye:GetChildren() do
					if child:IsA("PointLight") then
						child.Color = original
					end
				end
			end
		end
	end
end

-- ---------------------------------------------------------------- classification (slow tick)

local function onStage(info: PlotInfo, position: Vector3): boolean
	for _, stage in info.stages do
		local p = stage.Position
		local dx, dz = p.X - position.X, p.Z - position.Z
		if dx * dx + dz * dz <= STAGE_RADIUS_SQ then
			return true
		end
	end
	return false
end

local function refreshWorld()
	local phase = ReplicatedStorage:GetAttribute("Phase")
	danceAllowed = FxMath.danceAllowed(if type(phase) == "string" then phase else nil)
	local camera = Workspace.CurrentCamera
	if camera then
		cameraPosition = camera.CFrame.Position
	end
	local character = Players.LocalPlayer.Character
	local part = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
	targetPart = if part and part:IsA("BasePart") then part else nil
end

local function classify(entry: Entry)
	local root = entry.root :: BasePart
	local model = entry.model
	local rootPosition = root.Position
	local powered = model:GetAttribute("Powered") == true
	local wandering = model:GetAttribute("Wandering") == true
	local mode = MODE_NONE
	if wandering then
		mode = MODE_WANDER
	elseif powered then
		if danceAllowed and (model:GetAttribute("Performing") == true or onStage(entry.plot, rootPosition)) then
			mode = MODE_DANCE
		else
			mode = MODE_IDLE
		end
	end
	entry.mode = mode
	if mode == MODE_DANCE then
		entry.plot.performing += 1
	end
	if #entry.eyes == 0 and entry.eyeScans < MAX_EYE_SCANS then
		scanEyes(entry)
	end
	setRed(entry, wandering)
	entry.active = (rootPosition - cameraPosition).Magnitude <= ANIMATE_RADIUS
	if (not entry.active or mode == MODE_NONE) and entry.posed and entry.bootStart < 0 then
		resetPose(entry)
	end
end

local function classifyAll()
	refreshWorld()
	for _, info in plots do
		info.performing = 0
	end
	for i = 1, #entries do
		local entry = entries[i]
		if entry.ready or trySetup(entry) then
			classify(entry)
		end
	end
end

-- ---------------------------------------------------------------- per frame

local function step(entry: Entry, now: number, dt: number)
	local booting = false
	local bootElapsed = 0
	if entry.bootStart >= 0 then
		bootElapsed = now - entry.bootStart
		if bootElapsed < FxMath.BOOT_SECONDS then
			booting = true
		else
			entry.bootStart = -1
			setEyesLit(entry, true)
		end
	end
	local mode = entry.mode
	if not entry.active or (mode == MODE_NONE and not booting) then
		return
	end
	local root = entry.root :: BasePart
	local torso = entry.torso :: BasePart
	local phase = entry.phase

	local yawTarget = 0
	if mode == MODE_WANDER then
		local target = targetPart
		if target then
			local look = root.CFrame.LookVector
			local from = torso.Position
			local to = target.Position
			yawTarget = FxMath.trackYaw(look.X, look.Z, to.X - from.X, to.Z - from.Z)
		end
	elseif mode ~= MODE_DANCE then
		yawTarget = FxMath.idleHeadYaw(now, phase)
	end
	entry.yaw = FxMath.approach(entry.yaw, yawTarget, dt, FxMath.TRACK_RATE)
	local yaw = entry.yaw
	if booting then
		yaw += FxMath.bootYaw(bootElapsed)
		setEyesLit(entry, FxMath.bootEyesOn(bootElapsed))
	end

	local arm, bob, sway
	if mode == MODE_DANCE then
		arm = FxMath.danceArm(now, phase)
		bob = FxMath.danceHeadBob(now, phase) * entry.scale
		sway = FxMath.danceSway(now, phase)
	else
		arm = FxMath.idleArm(now, phase)
		bob = 0
		sway = FxMath.idleSway(now, phase)
	end
	(entry.neck :: Motor6D).C0 = entry.neckBase * CFrame.new(0, bob, 0) * CFrame.Angles(0, yaw, 0);
	(entry.shoulderL :: Motor6D).C0 = entry.shoulderLBase * CFrame.Angles(arm, 0, 0);
	(entry.shoulderR :: Motor6D).C0 = entry.shoulderRBase * CFrame.Angles(-arm, 0, 0);
	(entry.rootJoint :: Motor6D).C0 = entry.rootBase * CFrame.Angles(0, 0, sway)
	entry.posed = true
end

local function onHeartbeat(dt: number)
	local count = #entries
	if count == 0 then
		return
	end
	sinceClassify += dt
	if sinceClassify >= CLASSIFY_SECONDS then
		sinceClassify = 0
		classifyAll()
	end
	local now = Workspace:GetServerTimeNow()
	for i = 1, count do
		local entry = entries[i]
		if entry.ready then
			step(entry, now, dt)
		end
	end
end

-- ---------------------------------------------------------------- tracking

local function idOf(model: Model): string
	local id = model:GetAttribute("BotId")
	if type(id) == "string" then
		return id
	end
	return model.Name
end

local function track(plot: Model, model: Model)
	if byModel[model] then
		return
	end
	local id = idOf(model)
	local size = model:GetAttribute("FrameSize")
	local entry: Entry = {
		model = model,
		plot = plotInfo(plot),
		botId = id,
		phase = FxMath.phaseOf(id),
		scale = (type(size) == "string" and Config.SIZE_SCALE[size]) or 1,
		ready = false,
		root = nil,
		torso = nil,
		neck = nil,
		shoulderL = nil,
		shoulderR = nil,
		rootJoint = nil,
		neckBase = CFrame.new(),
		shoulderLBase = CFrame.new(),
		shoulderRBase = CFrame.new(),
		rootBase = CFrame.new(),
		eyes = {},
		eyeLights = {},
		eyeColors = {},
		eyeScans = 0,
		active = false,
		mode = MODE_NONE,
		posed = false,
		yaw = 0,
		bootStart = -1,
		eyesLit = true,
		red = false,
	}
	byModel[model] = entry
	byId[id] = entry
	table.insert(entries, entry)
	trySetup(entry)
end

local function forget(model: Model)
	local entry = byModel[model]
	if entry == nil then
		return
	end
	byModel[model] = nil
	if byId[entry.botId] == entry then
		byId[entry.botId] = nil
	end
	local index = table.find(entries, entry)
	if index then
		local last = #entries
		entries[index] = entries[last]
		entries[last] = nil :: any
	end
end

-- ---------------------------------------------------------------- public

-- How many bots on `plot` are dancing (read by StageFx). Valid to within one classify tick.
function BotAnimator.performingCount(plot: Model): number
	local info = plots[plot]
	return if info then info.performing else 0
end

function BotAnimator.start()
	if heartbeat ~= nil then
		return
	end
	Plots.each(function(plot: Model)
		plotInfo(plot)
		Plots.watchBots(plot, function(model: Model)
			track(plot, model)
		end, forget)
	end)
	Net.ev("Fx").OnClientEvent:Connect(function(payload: unknown)
		if type(payload) ~= "table" then
			return
		end
		local data = payload :: { [string]: unknown }
		local botId = data.botId
		if data.kind == "boot" and type(botId) == "string" then
			local entry = byId[botId]
			if entry then
				entry.bootStart = Workspace:GetServerTimeNow()
			end
		end
	end)
	heartbeat = RunService.Heartbeat:Connect(onHeartbeat)
end

return BotAnimator
