--!strict
-- Visuals for one installed part. Costume parts and props use the imported Meshy mesh when it
-- is in the game (found by name, scaled to the slot box) and fall back to a stand-in otherwise.
-- Frames, cores, motors, eyes and voice boxes are always built parts.
--
-- Every visual Model is laid out in pivot space (the slot's joint is the origin). Parts may carry
-- a "Pivot" attribute naming a different pivot (Torso, HeadPivot, ArmL, ArmR, LegL, LegR);
-- PartVisuals.mount moves them onto the live skeleton and welds them.
local Shared = game:GetService("ReplicatedStorage").Shared
local Characters = require(Shared.Characters)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)
local MeshResolver = require(script.Parent.MeshResolver)
local Rig = require(script.Parent.Rig)
local StandIns = require(script.Parent.StandIns)

type Size = Types.Size
type Slot = Types.Slot

export type Options = {
	character: string?, -- character of the installed head (places the eyes)
	headIsStandIn: boolean?, -- eyes sit on the front face of a stand-in head box
	eyeColor: Color3?,
}

local PartVisuals = {}

local PACK_NAME = "AnimatronicParts"
local initialized = false

-- Moves a pack imported into Workspace over to ServerStorage (once). Never errors.
function PartVisuals.init()
	if initialized then
		return
	end
	initialized = true
	pcall(function()
		local storage = game:GetService("ServerStorage")
		local workspaceService = game:GetService("Workspace")
		local stray = workspaceService:FindFirstChild(PACK_NAME)
		if stray and not storage:FindFirstChild(PACK_NAME) then
			stray.Parent = storage
		end
	end)
end

-- Containers to search, ServerStorage first, then Workspace (if the move did not happen).
local function packRoots(): { any }
	PartVisuals.init()
	local roots: { any } = {}
	pcall(function()
		for _, serviceName in { "ServerStorage", "Workspace" } do
			local pack = game:GetService(serviceName):FindFirstChild(PACK_NAME)
			if pack then
				table.insert(roots, pack)
			end
		end
	end)
	return roots
end

local function findMesh(partId: string, slot: Slot): MeshPart?
	local name = PartCatalog.meshName(partId, slot)
	if name == nil then
		return nil
	end
	return MeshResolver.find(packRoots(), name)
end

function PartVisuals.hasMesh(partId: string, slot: Slot): boolean
	return findMesh(partId, slot) ~= nil
end

local METAL = Color3.fromRGB(150, 156, 168)
local DARK_METAL = Color3.fromRGB(62, 64, 72)

local function setPivot(part: Instance, pivot: string)
	part:SetAttribute("Pivot", pivot)
end

-- Where the mesh's bounding-box centre goes, in the slot's pivot space.
local function slotCenter(slot: Slot, size: Size, boxes: { [string]: Vector3 }): CFrame
	if slot == "Head" then
		return CFrame.new(0, boxes.Head.Y / 2, 0)
	elseif slot == "Body" then
		return CFrame.new()
	elseif slot == "ArmL" or slot == "ArmR" then
		return CFrame.new(0, -boxes.Arm.Y / 2, 0)
	elseif slot == "LegL" or slot == "LegR" then
		return CFrame.new(0, -boxes.Leg.Y / 2, 0)
	end
	return StandIns.propCenter(size)
end

local function slotBox(slot: Slot, boxes: { [string]: Vector3 }): Vector3
	if slot == "Head" or slot == "Body" or slot == "Prop" then
		return boxes[slot]
	elseif slot == "ArmL" or slot == "ArmR" then
		return boxes.Arm
	end
	return boxes.Leg
end

local function buildMesh(template: MeshPart, partId: string, slot: Slot, size: Size): Model
	local boxes = Rig.boxes(size) :: any
	local box = slotBox(slot, boxes)
	local native = template.Size
	local scale = math.min(box.X / native.X, box.Y / native.Y, box.Z / native.Z)
	local mesh = template:Clone()
	mesh.Name = "Mesh"
	mesh.Size = native * scale
	mesh.CFrame = slotCenter(slot, size, boxes)
	mesh.Anchored = false
	mesh.CanCollide = false
	mesh.Massless = true
	local model = Instance.new("Model")
	model.Name = partId
	mesh.Parent = model
	return model
end

local function buildFrame(size: Size): Model
	local m = Instance.new("Model")
	m.Name = "Frame"
	local s = Rig.scale(size)
	local j = Rig.joints(size)
	local part, vcyl = StandIns.part, StandIns.vcylinder
	local function on(p: Instance, pivot: string)
		setPivot(p, pivot)
	end
	on(vcyl(m, "Spine", 3.2 * s, 0.35 * s, CFrame.new(), METAL, Enum.Material.Metal), "Torso")
	on(part(m, "ShoulderBar", Vector3.new(3.9 * s, 0.25 * s, 0.25 * s), j.ShoulderL * CFrame.new(1.95 * s, 0, 0), DARK_METAL, Enum.Material.Metal), "Torso")
	on(part(m, "HipBar", Vector3.new(1.5 * s, 0.25 * s, 0.25 * s), j.HipL * CFrame.new(0.75 * s, 0, 0), DARK_METAL, Enum.Material.Metal), "Torso")
	on(part(m, "Rib", Vector3.new(1.8 * s, 0.15 * s, 0.15 * s), CFrame.new(0, 0.4 * s, 0), METAL, Enum.Material.Metal), "Torso")
	on(vcyl(m, "NeckRod", 1.0 * s, 0.4 * s, CFrame.new(0, 0.5 * s, 0), METAL, Enum.Material.Metal), "HeadPivot")
	for _, side in { "L", "R" } do
		on(vcyl(m, "ArmRod" .. side, 2.6 * s, 0.3 * s, CFrame.new(0, -1.3 * s, 0), METAL, Enum.Material.Metal), "Arm" .. side)
		on(vcyl(m, "LegRod" .. side, 2.8 * s, 0.4 * s, CFrame.new(0, -1.4 * s, 0), METAL, Enum.Material.Metal), "Leg" .. side)
	end
	return m
end

local MOTOR_POINTS = {
	{ pivot = "HeadPivot", vertical = true, dia = 0.8, len = 0.4 },
	{ pivot = "ArmL", vertical = false, dia = 0.7, len = 0.5 },
	{ pivot = "ArmR", vertical = false, dia = 0.7, len = 0.5 },
	{ pivot = "LegL", vertical = false, dia = 0.8, len = 0.5 },
	{ pivot = "LegR", vertical = false, dia = 0.8, len = 0.5 },
}

local function buildMotors(partId: string, size: Size): Model
	local m = Instance.new("Model")
	m.Name = partId
	local s = Rig.scale(size)
	local color = if partId:find("turbo") then Color3.fromRGB(235, 120, 45) else Color3.fromRGB(86, 92, 104)
	for _, point in MOTOR_POINTS do
		local p
		if point.vertical then
			p = StandIns.vcylinder(m, "Motor", point.len * s, point.dia * s, CFrame.new(), color, Enum.Material.Metal)
		else
			p = StandIns.part(m, "Motor", Vector3.new(point.len * s, point.dia * s, point.dia * s), CFrame.new(), color, Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		setPivot(p, point.pivot)
	end
	return m
end

local CORE_STYLE: { [string]: { tier: number, color: Color3 } } = {
	core_pocket = { tier = 0, color = Color3.fromRGB(90, 200, 255) },
	core_ember = { tier = 1, color = Color3.fromRGB(255, 140, 50) },
	core_volt = { tier = 2, color = Color3.fromRGB(255, 235, 80) },
	core_titan = { tier = 3, color = Color3.fromRGB(220, 90, 255) },
}

local function buildCore(partId: string, size: Size): Model
	local m = Instance.new("Model")
	m.Name = partId
	local s = Rig.scale(size)
	local style = CORE_STYLE[partId] or CORE_STYLE.core_pocket
	local back = Rig.joints(size).Back
	local k = (0.6 + 0.2 * style.tier) * s
	local housing = StandIns.part(m, "CoreHousing", Vector3.new(1.3 * k + 0.3 * s, 1.5 * k + 0.3 * s, 0.35 * s), back, DARK_METAL, Enum.Material.Metal)
	local glow = StandIns.part(m, "CoreGlow", Vector3.new(0.3 * s, 1.1 * k, 1.1 * k), back * CFrame.new(0, 0, 0.25 * s) * CFrame.Angles(0, math.pi / 2, 0), style.color, Enum.Material.Neon, Enum.PartType.Cylinder)
	glow:SetAttribute("CoreGlow", true)
	local light = Instance.new("PointLight")
	light.Color = style.color
	light.Range = 8 + 2 * style.tier
	light.Brightness = 0.8
	light.Parent = glow
	setPivot(housing, "Torso")
	setPivot(glow, "Torso")
	return m
end

local EYE_STYLE: { [string]: { radius: number, range: number, brightness: number } } = {
	eyes_bulb = { radius = 0.07, range = 0, brightness = 0 },
	eyes_glow = { radius = 0.09, range = 6, brightness = 0.5 },
	eyes_spot = { radius = 0.11, range = 14, brightness = 1.5 },
}

-- Default eye placement (fractions of the head box from its centre) for heads with no data, e.g. Scrap.
local DEFAULT_EYE_OFFSET = { x = 0.16, y = 0.1, z = -0.25 }

local function buildEyes(partId: string, size: Size, opts: Options?): Model
	local m = Instance.new("Model")
	m.Name = partId
	local style = EYE_STYLE[partId] or EYE_STYLE.eyes_bulb
	local head = Rig.boxes(size).Head
	local char = opts and opts.character and Characters.get(opts.character)
	local off = (char and char.eyeOffset) or DEFAULT_EYE_OFFSET
	local color = (opts and opts.eyeColor) or Color3.fromRGB(255, 255, 255)
	local diameter = style.radius * 2 * head.X
	local z = off.z * head.Z
	if opts and opts.headIsStandIn then
		z = -head.Z / 2 - diameter * 0.1 -- on the front face of the stand-in box
	end
	for _, sx in { -1, 1 } do
		local eye = StandIns.part(m, sx < 0 and "EyeL" or "EyeR", Vector3.new(diameter, diameter, diameter),
			CFrame.new(sx * off.x * head.X, head.Y / 2 + off.y * head.Y, z), color, Enum.Material.Neon, Enum.PartType.Ball)
		eye:SetAttribute("EyeGlow", true)
		setPivot(eye, "HeadPivot")
		if style.range > 0 then
			local light = Instance.new("PointLight")
			light.Color = color
			light.Range = style.range
			light.Brightness = style.brightness
			light.Parent = eye
		end
	end
	return m
end

local VOICE_SCALE: { [string]: number } = { voice_squeak = 0.7, voice_crooner = 1.0, voice_stadium = 1.4 }

local function buildVoice(partId: string, size: Size): Model
	local m = Instance.new("Model")
	m.Name = partId
	local s = Rig.scale(size)
	local v = (VOICE_SCALE[partId] or 1) * s
	local front = CFrame.new(0, -0.4 * s, -(Rig.boxes(size).Body.Z / 2 + 0.05 * s))
	local box = StandIns.part(m, "VoiceBox", Vector3.new(0.9 * v, 0.7 * v, 0.14 * v), front, DARK_METAL, Enum.Material.Metal)
	setPivot(box, "Torso")
	for i = -1, 1 do
		local slit = StandIns.part(m, "Slit", Vector3.new(0.7 * v, 0.06 * v, 0.04 * v), front * CFrame.new(0, i * 0.18 * v, -0.08 * v), METAL, Enum.Material.Metal)
		setPivot(slit, "Torso")
	end
	return m
end

-- Builds the visual for a part in a slot, in pivot space. Never errors for a missing mesh.
function PartVisuals.build(partId: string, slot: Slot, size: Size, opts: Options?): Model
	local def = PartCatalog.get(partId)
	if def == nil then
		local empty = Instance.new("Model")
		empty.Name = partId
		return empty
	end
	local kind = def.kind
	if kind == "Frame" then
		return buildFrame(size)
	elseif kind == "Core" then
		return buildCore(partId, size)
	elseif kind == "Motor" then
		return buildMotors(partId, size)
	elseif kind == "Eyes" then
		return buildEyes(partId, size, opts)
	elseif kind == "Voice" then
		return buildVoice(partId, size)
	end
	local template = findMesh(partId, slot)
	if template ~= nil then
		return buildMesh(template, partId, slot, size)
	end
	return StandIns.build(partId, slot, size)
end

local SLOT_PIVOT: { [string]: string } = {
	Head = "HeadPivot", Body = "Torso", ArmL = "ArmL", ArmR = "ArmR", LegL = "LegL", LegR = "LegR", Prop = "ArmR",
	Frame = "Torso", Core = "Torso", Motor = "Torso", Eyes = "HeadPivot", Voice = "Torso",
}

-- Moves every part of a visual onto the live skeleton: converts pivot-space CFrames to world,
-- welds each part to its pivot, and makes it unanchored, massless and non-colliding.
-- pivots maps pivot names (Torso, HeadPivot, ArmL, ...) to the skeleton's parts.
function PartVisuals.mount(visual: Model, slot: Slot, pivots: { [string]: BasePart }, container: Instance)
	for _, d in visual:GetDescendants() do
		if d:IsA("BasePart") then
			local part = d :: BasePart
			local pivot: BasePart? = pivots[(part:GetAttribute("Pivot") :: string?) or SLOT_PIVOT[slot]]
			if pivot ~= nil then
				part.CFrame = pivot.CFrame * part.CFrame
				part.Anchored = false
				part.Massless = true
				part.CanCollide = false
				part:SetAttribute("Slot", slot)
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = pivot
				weld.Part1 = part
				weld.Parent = part
				part.Parent = container
			end
		end
	end
	visual:Destroy()
end

return PartVisuals
