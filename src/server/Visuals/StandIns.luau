--!strict
-- Built stand-in costume shapes, used when a part's Meshy mesh is not in the game.
-- Every shape is laid out in "pivot space": the slot's joint is the origin, the head sits above
-- it, arms and legs hang down -Y, the body is centred, the prop sits at the right hand.
-- Colors come from the character; scrap parts are rusty grey metal. Original shapes only.
local Shared = game:GetService("ReplicatedStorage").Shared
local Characters = require(Shared.Characters)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)
local Rig = require(script.Parent.Rig)

type Size = Types.Size
type Slot = Types.Slot

local StandIns = {}

local SCRAP = {
	primary = { 118, 114, 110 },
	secondary = { 150, 92, 58 },
	accent = { 74, 76, 82 },
}

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- Shared part builder (also used for the always-built mechanical parts).
function StandIns.part(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = false
	p.CanCollide = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A cylinder whose axis points up (Roblox cylinders run along X, so rotate).
function StandIns.vcylinder(parent: Instance, name: string, length: number, diameter: number, cf: CFrame, color: Color3, material: Enum.Material?): Part
	return StandIns.part(parent, name, Vector3.new(length, diameter, diameter), cf * CFrame.Angles(0, 0, math.pi / 2), color, material, Enum.PartType.Cylinder)
end

local function palette(partId: string): ({ primary: { number }, secondary: { number }, accent: { number } }, any?, Enum.Material)
	local def = PartCatalog.get(partId)
	local char = def and def.character and Characters.get(def.character)
	if char then
		return char.colors, char.features, Enum.Material.SmoothPlastic
	end
	return SCRAP, nil, Enum.Material.Metal
end

local function buildHead(m: Model, box: Vector3, colors: any, features: any, mat: Enum.Material)
	local primary, secondary, accent = rgb(colors.primary), rgb(colors.secondary), rgb(colors.accent)
	local w, h, d = box.X, box.Y, box.Z
	local c = CFrame.new(0, h / 2, 0)
	StandIns.part(m, "Skull", box, c, primary, mat)
	if features == nil then
		-- Scrap: a dented plate and a bent antenna.
		StandIns.part(m, "Plate", Vector3.new(0.5 * w, 0.3 * h, 0.05 * d), c * CFrame.new(0.15 * w, 0.2 * h, -0.5 * d), secondary, mat)
		StandIns.part(m, "Antenna", Vector3.new(0.04 * w, 0.3 * h, 0.04 * w), c * CFrame.new(0.25 * w, 0.65 * h, 0), accent, mat)
		return
	end
	local snout = features.snout
	if snout == "beak" then
		StandIns.part(m, "Beak", Vector3.new(0.3 * w, 0.14 * h, 0.28 * d), c * CFrame.new(0, -0.08 * h, -0.62 * d), accent, mat)
	elseif snout == "muzzle" then
		StandIns.part(m, "Muzzle", Vector3.new(0.45 * w, 0.3 * h, 0.2 * d), c * CFrame.new(0, -0.2 * h, -0.55 * d), secondary, mat)
	elseif snout == "long" then
		StandIns.part(m, "Snout", Vector3.new(0.4 * w, 0.28 * h, 0.45 * d), c * CFrame.new(0, -0.2 * h, -0.65 * d), secondary, mat)
	elseif snout == "tusks" then
		StandIns.part(m, "Muzzle", Vector3.new(0.6 * w, 0.3 * h, 0.2 * d), c * CFrame.new(0, -0.2 * h, -0.55 * d), primary, mat)
		for _, sx in { -1, 1 } do
			StandIns.part(m, "Tusk", Vector3.new(0.1 * w, 0.32 * h, 0.1 * d), c * CFrame.new(sx * 0.18 * w, -0.38 * h, -0.58 * d), secondary, mat)
		end
	end
	local ears = features.ears
	for _, sx in { -1, 1 } do
		if ears == "round" then
			StandIns.part(m, "Ear", Vector3.new(0.3 * w, 0.3 * w, 0.3 * w), c * CFrame.new(sx * 0.38 * w, 0.55 * h, 0), secondary, mat, Enum.PartType.Ball)
		elseif ears == "tall" then
			StandIns.part(m, "Ear", Vector3.new(0.16 * w, 0.5 * h, 0.16 * d), c * CFrame.new(sx * 0.25 * w, 0.75 * h, 0), primary, mat)
		elseif ears == "tuft" then
			StandIns.part(m, "Tuft", Vector3.new(0.18 * w, 0.22 * h, 0.18 * d), c * CFrame.new(sx * 0.36 * w, 0.58 * h, 0), accent, mat)
		end
	end
end

local function buildBody(m: Model, box: Vector3, colors: any, mat: Enum.Material)
	local w, h, d = box.X, box.Y, box.Z
	StandIns.part(m, "Torso", box, CFrame.new(), rgb(colors.primary), mat)
	StandIns.part(m, "Belly", Vector3.new(0.6 * w, 0.55 * h, 0.06 * d), CFrame.new(0, -0.05 * h, -0.5 * d), rgb(colors.secondary), mat)
	StandIns.part(m, "Collar", Vector3.new(0.5 * w, 0.08 * h, 0.08 * d), CFrame.new(0, 0.4 * h, -0.5 * d), rgb(colors.accent), mat)
end

local function buildArm(m: Model, box: Vector3, colors: any, mat: Enum.Material)
	local w, h, d = box.X, box.Y, box.Z
	StandIns.part(m, "Sleeve", Vector3.new(w, 0.75 * h, d), CFrame.new(0, -0.375 * h, 0), rgb(colors.primary), mat)
	StandIns.part(m, "Glove", Vector3.new(1.08 * w, 0.25 * h, 1.08 * d), CFrame.new(0, -0.875 * h, 0), rgb(colors.secondary), mat)
end

local function buildLeg(m: Model, box: Vector3, colors: any, mat: Enum.Material)
	local w, h, d = box.X, box.Y, box.Z
	StandIns.part(m, "Shin", Vector3.new(w, 0.85 * h, d), CFrame.new(0, -0.425 * h, 0), rgb(colors.primary), mat)
	StandIns.part(m, "Foot", Vector3.new(1.08 * w, 0.15 * h, 1.3 * d), CFrame.new(0, -0.925 * h, -0.15 * d), rgb(colors.accent), mat)
end

-- Props: centred on `center` (a CFrame in ArmR space), fitted into the prop box height.
local function buildProp(m: Model, propId: string, box: Vector3, center: CFrame)
	local char
	for _, id in Characters.ORDER do
		local c = Characters.get(id)
		if c and c.propId == propId then
			char = c
		end
	end
	local accent = char and rgb(char.colors.accent) or Color3.fromRGB(200, 200, 200)
	local primary = char and rgb(char.colors.primary) or Color3.fromRGB(90, 90, 90)
	local secondary = char and rgb(char.colors.secondary) or Color3.fromRGB(230, 230, 230)
	local metal = Enum.Material.Metal
	local plastic = Enum.Material.SmoothPlastic
	local u = box.Y / 2.2 -- unit: 1 stud at Standard
	local part = StandIns.part
	if propId == "prop_cane" then
		StandIns.vcylinder(m, "Shaft", 2.0 * u, 0.14 * u, center, accent, metal)
		part(m, "Hook", Vector3.new(0.4 * u, 0.14 * u, 0.14 * u), center * CFrame.new(0.15 * u, 1.0 * u, 0), accent, metal)
		part(m, "Tip", Vector3.new(0.18 * u, 0.2 * u, 0.18 * u), center * CFrame.new(0, -1.0 * u, 0), primary, plastic)
	elseif propId == "prop_key" then
		StandIns.vcylinder(m, "Shaft", 1.5 * u, 0.14 * u, center * CFrame.new(0, -0.1 * u, 0), accent, metal)
		part(m, "Ring", Vector3.new(0.12 * u, 0.7 * u, 0.7 * u), center * CFrame.new(0, 0.85 * u, 0), accent, metal, Enum.PartType.Cylinder)
		part(m, "Tooth1", Vector3.new(0.3 * u, 0.15 * u, 0.12 * u), center * CFrame.new(0.2 * u, -0.7 * u, 0), accent, metal)
		part(m, "Tooth2", Vector3.new(0.3 * u, 0.15 * u, 0.12 * u), center * CFrame.new(0.2 * u, -0.45 * u, 0), accent, metal)
	elseif propId == "prop_banjo" then
		part(m, "Neck", Vector3.new(0.16 * u, 1.3 * u, 0.12 * u), center * CFrame.new(0, 0.65 * u, 0), primary, plastic)
		part(m, "Pot", Vector3.new(0.2 * u, 1.0 * u, 1.0 * u), center * CFrame.new(0, -0.5 * u, 0) * CFrame.Angles(0, math.pi / 2, 0), accent, plastic, Enum.PartType.Cylinder)
		part(m, "Skin", Vector3.new(0.05 * u, 0.8 * u, 0.8 * u), center * CFrame.new(0, -0.5 * u, -0.1 * u) * CFrame.Angles(0, math.pi / 2, 0), secondary, plastic, Enum.PartType.Cylinder)
	elseif propId == "prop_mic" then
		StandIns.vcylinder(m, "Handle", 1.3 * u, 0.14 * u, center * CFrame.new(0, -0.3 * u, 0), Color3.fromRGB(60, 60, 66), metal)
		part(m, "Head", Vector3.new(0.6 * u, 0.6 * u, 0.6 * u), center * CFrame.new(0, 0.55 * u, 0), accent, metal, Enum.PartType.Ball)
	elseif propId == "prop_tophat" then
		StandIns.vcylinder(m, "Brim", 0.1 * u, 1.3 * u, center * CFrame.new(0, -0.35 * u, 0), primary, plastic)
		StandIns.vcylinder(m, "Crown", 0.9 * u, 0.85 * u, center * CFrame.new(0, 0.15 * u, 0), primary, plastic)
		StandIns.vcylinder(m, "Band", 0.16 * u, 0.88 * u, center * CFrame.new(0, -0.15 * u, 0), accent, plastic)
	elseif propId == "prop_tuba" then
		StandIns.vcylinder(m, "Tube", 1.4 * u, 0.7 * u, center * CFrame.new(0, -0.2 * u, 0), accent, metal)
		StandIns.vcylinder(m, "Bell", 0.4 * u, 1.3 * u, center * CFrame.new(0, 0.7 * u, 0), accent, metal)
		part(m, "Mouthpiece", Vector3.new(0.3 * u, 0.2 * u, 0.2 * u), center * CFrame.new(0.4 * u, -0.7 * u, 0), secondary, metal)
	else
		part(m, "Prop", box * 0.5, center, accent, plastic)
	end
end

-- Where the right hand is, in ArmR pivot space.
function StandIns.propCenter(size: Size): CFrame
	local joints = Rig.joints(size)
	local hand = joints.ShoulderR:Inverse() * joints.HandR
	return hand * CFrame.new(0, 0.5 * Rig.scale(size), 0)
end

-- Costume stand-in for a part in a slot, in pivot space. Unknown parts give an empty model.
function StandIns.build(partId: string, slot: Slot, size: Size): Model
	local m = Instance.new("Model")
	m.Name = partId
	local def = PartCatalog.get(partId)
	if def == nil then
		return m
	end
	local boxes = Rig.boxes(size)
	local colors, features, mat = palette(partId)
	if def.kind == "Head" then
		buildHead(m, boxes.Head, colors, features, mat)
	elseif def.kind == "Body" then
		buildBody(m, boxes.Body, colors, mat)
	elseif def.kind == "Arm" then
		buildArm(m, boxes.Arm, colors, mat)
	elseif def.kind == "Leg" then
		buildLeg(m, boxes.Leg, colors, mat)
	elseif def.kind == "Prop" and slot == "Prop" then
		buildProp(m, partId, boxes.Prop, StandIns.propCenter(size))
	end
	return m
end

return StandIns
