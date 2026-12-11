--!strict
-- Builds the in-world Model for a bot: the Rig skeleton, every installed part's visual welded
-- onto it, a nameplate and the attributes services read and write.
--
-- Size: the `size` argument, else the installed frame's size, else the size of the first
-- size-locked part, else Standard. With no frame installed the endoskeleton is simply absent:
-- the costume parts that are installed still show, so the build stand can display progress.
-- A bot with no parts at all is just the invisible rig plus its nameplate.
local Shared = game:GetService("ReplicatedStorage").Shared
local BotRules = require(Shared.BotRules)
local Config = require(Shared.Config)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)
local PartVisuals = require(script.Parent.PartVisuals)
local Rig = require(script.Parent.Rig)

type Size = Types.Size
type Slot = Types.Slot

export type Bot = {
	id: string,
	name: string,
	parts: Types.Parts,
	eyeColor: number,
	spot: string,
	plugged: boolean,
	powered: boolean,
	glitched: boolean,
}

local BotModel = {}

-- Frame first so the skeleton is behind the costume; then mechanics; then costume and prop.
local SLOT_ORDER: { Slot } = {
	"Frame", "Core", "Motor", "Eyes", "Voice", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR", "Prop",
}

local function eyeRgb(index: number): Color3
	local c = Config.EYE_COLORS[index] or Config.EYE_COLORS[1]
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function sizeOf(parts: Types.Parts): Size
	local frame: Size? = BotRules.frameSize(parts)
	if frame then
		return frame
	end
	for _, slot: Slot in SLOT_ORDER do
		local id = parts[slot]
		local def = id and PartCatalog.get(id)
		local defSize: Size? = def and def.size
		if defSize then
			return defSize
		end
	end
	return "Standard"
end

local function formatStats(sp: number, ratePerMin: number): string
	return string.format("%d SP  |  $%d/min", math.floor(sp + 0.5), math.floor(ratePerMin + 0.5))
end

local function addNameplate(model: Model, torso: BasePart, size: Size, name: string, sp: number, rate: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Nameplate"
	gui.Size = UDim2.fromOffset(200, 54)
	gui.StudsOffset = Vector3.new(0, (Rig.boxes(size).Body.Y / 2 + Rig.boxes(size).Head.Y + 1.5), 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 70
	gui.Adornee = torso
	gui.Parent = model

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Size = UDim2.new(1, 0, 0.6, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextScaled = true
	nameLabel.TextColor3 = Color3.new(1, 1, 1)
	nameLabel.TextStrokeTransparency = 0.4
	nameLabel.Text = name
	nameLabel.Parent = gui

	local stats = Instance.new("TextLabel")
	stats.Name = "StatsLabel"
	stats.Position = UDim2.new(0, 0, 0.6, 0)
	stats.Size = UDim2.new(1, 0, 0.4, 0)
	stats.BackgroundTransparency = 1
	stats.Font = Enum.Font.Gotham
	stats.TextScaled = true
	stats.TextColor3 = Color3.fromRGB(255, 220, 90)
	stats.TextStrokeTransparency = 0.5
	stats.Text = formatStats(sp, rate)
	stats.Parent = gui
end

function BotModel.build(bot: Bot, size: Size?): Model
	PartVisuals.init()
	local frameSize: Size = size or sizeOf(bot.parts)
	local model = Rig.build(frameSize)
	model.Name = "Bot_" .. bot.id

	local pivots: { [string]: BasePart } = {}
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") then
			pivots[child.Name] = child :: BasePart
		end
	end
	pivots.Torso = pivots.Torso :: BasePart

	local headDef = bot.parts.Head and PartCatalog.get(bot.parts.Head)
	local opts: PartVisuals.Options = {
		character = headDef and headDef.character,
		headIsStandIn = bot.parts.Head ~= nil and not PartVisuals.hasMesh(bot.parts.Head, "Head"),
		eyeColor = eyeRgb(bot.eyeColor),
	}
	for _, slot: Slot in SLOT_ORDER do
		local partId = bot.parts[slot]
		if partId ~= nil and PartCatalog.get(partId) ~= nil then
			local visual = PartVisuals.build(partId, slot, frameSize, opts)
			PartVisuals.mount(visual, slot, pivots, model)
		end
	end

	local sp = BotRules.showpower(bot.parts, bot.glitched)
	model:SetAttribute("BotId", bot.id)
	model:SetAttribute("OwnerUserId", 0)
	model:SetAttribute("Showpower", sp)
	model:SetAttribute("Powered", bot.powered)
	model:SetAttribute("Wandering", false)
	model:SetAttribute("Glitched", bot.glitched)
	model:SetAttribute("Performing", false)
	model:SetAttribute("FrameSize", frameSize)

	addNameplate(model, pivots.Torso, frameSize, bot.name, sp, 0)
	return model
end

-- Updates the nameplate text (services call this whenever name, SP or income changes).
function BotModel.setNameplate(model: Model, name: string, sp: number, ratePerMin: number)
	local gui = model:FindFirstChild("Nameplate")
	if gui == nil then
		return
	end
	local nameLabel = gui:FindFirstChild("NameLabel")
	local stats = gui:FindFirstChild("StatsLabel")
	if nameLabel then
		(nameLabel :: TextLabel).Text = name
	end
	if stats then
		(stats :: TextLabel).Text = formatStats(sp, ratePerMin)
	end
end

-- Recolors every glowing eye part (and the eye lights) to an {r, g, b} 0-255 color.
function BotModel.setEyeColor(model: Model, rgb: { number })
	local color = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("EyeGlow") then
			(d :: BasePart).Color = color
			for _, child in d:GetChildren() do
				if child:IsA("PointLight") then
					(child :: PointLight).Color = color
				end
			end
		end
	end
end

return BotModel
