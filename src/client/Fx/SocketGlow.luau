--!strict
-- Ruling R33 (spec 5.3 step 3): while the owner carries a part that fits the stand bot, the
-- matching socket glows. The server sets StandPrompt.InstallSlot (slot name or nil); this draws
-- a soft pulsing teal ball at that slot on the stand bot, or on the stand's four sockets when
-- there is no frame yet. Local to the owner and nothing runs per frame (the pulse is a tween).
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")
local Shared = game:GetService("ReplicatedStorage").Shared

local Config = require(Shared.Config)
local Plots = require(script.Parent.Plots)

local SocketGlow = {}

local GLOW_COLOR = Color3.fromRGB(80, 230, 210)
local PULSE = TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local STAND_RADIUS = 5
local SOCKET_COUNT = 4
local WAIT_SECONDS = 10

-- Slot -> the skeleton part its parts hang from, and the offset (Standard studs) to the slot's middle.
local SLOT_PIVOT: { [string]: string } = {
	Head = "HeadPivot", Eyes = "HeadPivot", Body = "Torso", Core = "Torso", Motor = "Torso", Voice = "Torso",
	ArmL = "ArmL", ArmR = "ArmR", LegL = "LegL", LegR = "LegR", Prop = "ArmR",
}
local SLOT_DROP: { [string]: number } = {
	Head = 1.2, Eyes = 1.2, ArmL = -1.4, ArmR = -1.4, Prop = -1.4, LegL = -1.5, LegR = -1.5,
}

type Glow = { parts: { Part }, tweens: { Tween } }

local glows: { [Model]: Glow } = {}
local pending: { [Model]: boolean } = {}
local folder: Folder? = nil

local function clear(plot: Model)
	local glow = glows[plot]
	if glow == nil then
		return
	end
	glows[plot] = nil
	for _, tween in glow.tweens do
		tween:Cancel()
		tween:Destroy()
	end
	for _, part in glow.parts do
		part:Destroy()
	end
end

local function addGlow(glow: Glow, position: Vector3, diameter: number)
	local root = folder
	if root == nil then
		return
	end
	local part = Instance.new("Part")
	part.Name = "SocketGlow"
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(diameter, diameter, diameter)
	part.Position = position
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = GLOW_COLOR
	part.Transparency = 0.55
	local light = Instance.new("PointLight")
	light.Color = GLOW_COLOR
	light.Range = 8
	light.Brightness = 1
	light.Shadows = false
	light.Parent = part
	part.Parent = root
	local tween = TweenService:Create(part, PULSE, { Transparency = 0.85 })
	tween:Play()
	table.insert(glow.parts, part)
	table.insert(glow.tweens, tween)
end

-- The stand bot is the model standing on the BuildStand.
local function standBot(plot: Model, stand: BasePart): Model?
	local bots = plot:FindFirstChild("Bots")
	if bots == nil then
		return nil
	end
	local origin = stand.Position
	for _, model in bots:GetChildren() do
		if model:IsA("Model") then
			local pivot = model:GetPivot().Position
			local dx, dz = pivot.X - origin.X, pivot.Z - origin.Z
			if dx * dx + dz * dz <= STAND_RADIUS * STAND_RADIUS then
				return model
			end
		end
	end
	return nil
end

local function slotPosition(model: Model, slot: string): (Vector3, number)
	local size = model:GetAttribute("FrameSize")
	local scale = (type(size) == "string" and Config.SIZE_SCALE[size]) or 1
	local filled: BasePart? = nil
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") and d:GetAttribute("Slot") == slot then
			filled = d
			break
		end
	end
	if filled then
		return filled.Position, 2.4 * scale
	end
	local pivot = model:FindFirstChild(SLOT_PIVOT[slot] or "Torso")
	local base = if pivot and pivot:IsA("BasePart") then pivot.Position else model:GetPivot().Position
	return base + Vector3.new(0, (SLOT_DROP[slot] or 0) * scale, 0), 2.4 * scale
end

local function refresh(plot: Model, prompt: Instance)
	clear(plot)
	local slot = prompt:GetAttribute("InstallSlot")
	if type(slot) ~= "string" or plot:GetAttribute("OwnerUserId") ~= Players.LocalPlayer.UserId then
		return
	end
	local glow: Glow = { parts = {}, tweens = {} }
	glows[plot] = glow
	local stand = plot:FindFirstChild("BuildStand")
	local bot = if stand and stand:IsA("BasePart") then standBot(plot, stand) else nil
	if bot == nil or slot == "Frame" then
		for i = 0, SOCKET_COUNT - 1 do
			local socket = plot:FindFirstChild("StandSocket" .. i, true)
			if socket and socket:IsA("BasePart") then
				addGlow(glow, socket.Position + Vector3.new(0, 0.4, 0), 1.8)
			end
		end
	else
		local position, diameter = slotPosition(bot, slot)
		addGlow(glow, position, diameter)
	end
end

local function watchPlot(plot: Model, prompt: Instance)
	local function queue()
		if pending[plot] then
			return
		end
		pending[plot] = true
		task.defer(function()
			pending[plot] = nil
			refresh(plot, prompt)
		end)
	end
	prompt:GetAttributeChangedSignal("InstallSlot"):Connect(queue)
	plot:GetAttributeChangedSignal("OwnerUserId"):Connect(queue)
	Plots.watchBots(plot, queue, queue)
	prompt.Destroying:Connect(function()
		clear(plot)
	end)
	queue()
end

local function setupPlot(plot: Model)
	local existing = plot:FindFirstChild("StandPrompt", true)
	if existing then
		watchPlot(plot, existing)
		return
	end
	local connection: RBXScriptConnection? = nil
	connection = plot.DescendantAdded:Connect(function(d: Instance)
		if d.Name == "StandPrompt" and d:IsA("ProximityPrompt") then
			if connection then
				connection:Disconnect()
			end
			watchPlot(plot, d)
		end
	end)
end

function SocketGlow.start()
	if folder ~= nil then
		return
	end
	local root = Instance.new("Folder")
	root.Name = "SocketGlow"
	root.Parent = Workspace
	folder = root
	Plots.each(setupPlot)
end

return SocketGlow
