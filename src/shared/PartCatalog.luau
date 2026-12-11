--!strict
-- Part catalog. Prices, SP and watts are tuned by tools/sim/pacing.luau.
-- Starter-kit parts cost cash in the shop (a new bot needs its own); the kit itself is free.
local Types = require(script.Parent.Types)
local Characters = require(script.Parent.Characters)

type PartDef = Types.PartDef
type Kind = Types.Kind
type Slot = Types.Slot
type Size = Types.Size

local PartCatalog = {}

local list: { PartDef } = {}
local byId: { [string]: PartDef } = {}

local function add(def: PartDef)
	assert(byId[def.id] == nil, "duplicate part id " .. def.id)
	table.insert(list, def)
	byId[def.id] = def
end

local function cap(s: string): string
	return s:sub(1, 1):upper() .. s:sub(2)
end

-- Frames
add({ id = "frame_small", name = "Small Frame", kind = "Frame", size = "Small", price = 60, sp = 0, watts = 0, stars = 0, description = "A compact frame. Fits Small shells and motors." })
add({ id = "frame_standard", name = "Standard Frame", kind = "Frame", size = "Standard", price = 400, sp = 0, watts = 0, stars = 1, description = "Full-size frame for Standard bots." })
add({ id = "frame_giant", name = "Giant Frame", kind = "Frame", size = "Giant", price = 24000, sp = 0, watts = 0, stars = 4, description = "A towering frame for Giant bots." })

-- Power cores (watts field is 0; capacity is the circuit limit)
add({ id = "core_pocket", name = "Pocket Core", kind = "Core", price = 80, sp = 0, watts = 0, capacity = 120, stars = 0, description = "Starter power core. 120W." })
add({ id = "core_ember", name = "Ember Core", kind = "Core", price = 300, sp = 0, watts = 0, capacity = 300, stars = 1, description = "A warm, steady core. 300W." })
add({ id = "core_volt", name = "Volt Core", kind = "Core", price = 14000, sp = 0, watts = 0, capacity = 700, stars = 3, description = "Crackling with power. 700W." })
add({ id = "core_titan", name = "Titan Core", kind = "Core", price = 120000, sp = 0, watts = 0, capacity = 1600, stars = 5, description = "Runs the biggest bots. 1600W." })

-- Motors (size-locked)
add({ id = "motor_small", name = "Small Servo", kind = "Motor", size = "Small", price = 40, sp = 1, watts = 30, stars = 0, description = "Gentle motion for Small bots." })
add({ id = "motor_small_turbo", name = "Small Turbo", kind = "Motor", size = "Small", price = 250, sp = 4, watts = 60, stars = 1, description = "Snappier moves for Small bots." })
add({ id = "motor_standard", name = "Standard Servo", kind = "Motor", size = "Standard", price = 500, sp = 5, watts = 90, stars = 1, description = "Reliable motion for Standard bots." })
add({ id = "motor_standard_turbo", name = "Standard Turbo", kind = "Motor", size = "Standard", price = 16000, sp = 20, watts = 220, stars = 3, description = "Fast, strong moves for Standard bots." })
add({ id = "motor_giant", name = "Giant Hydraulics", kind = "Motor", size = "Giant", price = 36000, sp = 50, watts = 450, stars = 4, description = "Hydraulic muscle for Giant bots." })
add({ id = "motor_giant_turbo", name = "Giant Turbo", kind = "Motor", size = "Giant", price = 160000, sp = 140, watts = 900, stars = 5, description = "The strongest motor around." })

-- Eyes (universal)
add({ id = "eyes_bulb", name = "Bulb Eyes", kind = "Eyes", price = 30, sp = 1, watts = 5, stars = 0, description = "Simple glowing bulbs." })
add({ id = "eyes_glow", name = "Glow Eyes", kind = "Eyes", price = 200, sp = 3, watts = 15, stars = 1, description = "Bright, colorful glow." })
add({ id = "eyes_spot", name = "Spotlight Eyes", kind = "Eyes", price = 12000, sp = 12, watts = 40, stars = 3, description = "Eyes that light up the stage." })

-- Voice boxes (universal)
add({ id = "voice_squeak", name = "Squeaker", kind = "Voice", price = 100, sp = 2, watts = 10, stars = 0, description = "A cheerful squeak." })
add({ id = "voice_crooner", name = "Crooner", kind = "Voice", price = 6000, sp = 8, watts = 30, stars = 2, description = "A smooth singing voice." })
add({ id = "voice_stadium", name = "Stadium Box", kind = "Voice", price = 48000, sp = 30, watts = 80, stars = 4, description = "Fills the whole venue." })

-- Costumes: scrap (starter, cheap) then characters. Per piece: head, body, arm, leg.
local COSTUMES: { { id: string, name: string, size: Size, stars: number, price: number, sp: number, watts: number, character: string? } } = {
	{ id = "scrap", name = "Scrap", size = "Small", stars = 0, price = 10, sp = 1, watts = 5, character = nil },
	{ id = "pip", name = "Pip", size = "Small", stars = 0, price = 60, sp = 6, watts = 8, character = "pip" },
	{ id = "tinker", name = "Tinker", size = "Small", stars = 1, price = 120, sp = 6, watts = 10, character = "tinker" },
	{ id = "bramble", name = "Bramble", size = "Standard", stars = 1, price = 300, sp = 10, watts = 20, character = "bramble" },
	{ id = "lulu", name = "Lulu", size = "Standard", stars = 2, price = 3200, sp = 16, watts = 25, character = "lulu" },
	{ id = "ollie", name = "Ollie", size = "Standard", stars = 3, price = 8000, sp = 28, watts = 30, character = "ollie" },
	{ id = "bruno", name = "Big Bruno", size = "Giant", stars = 4, price = 24000, sp = 60, watts = 60, character = "bruno" },
}
-- Relative cost of each piece within a set (body costs most).
local PIECES = {
	{ suffix = "head", kind = "Head" :: Kind, label = "Head", weight = 1.0 },
	{ suffix = "body", kind = "Body" :: Kind, label = "Body", weight = 1.4 },
	{ suffix = "arm", kind = "Arm" :: Kind, label = "Arm", weight = 0.7 },
	{ suffix = "leg", kind = "Leg" :: Kind, label = "Leg", weight = 0.7 },
}
for _, c in COSTUMES do
	for _, piece in PIECES do
		add({
			id = c.id .. "_" .. piece.suffix,
			name = c.name .. " " .. piece.label,
			kind = piece.kind,
			size = c.size,
			character = c.character,
			price = math.floor(c.price * piece.weight + 0.5),
			sp = math.max(0, math.floor(c.sp * piece.weight + 0.5)),
			watts = math.floor(c.watts * piece.weight + 0.5),
			stars = c.stars,
			description = c.name .. " costume " .. piece.label:lower() .. ".",
		})
	end
end

-- Props (universal)
add({ id = "prop_cane", name = "Tap Cane", kind = "Prop", price = 60, sp = 2, watts = 2, stars = 0, description = "Pip's tap cane." })
add({ id = "prop_key", name = "Wind-Up Key", kind = "Prop", price = 200, sp = 5, watts = 3, stars = 1, description = "Tinker's wind-up key." })
add({ id = "prop_banjo", name = "Banjo", kind = "Prop", price = 450, sp = 8, watts = 5, stars = 1, description = "Bramble's banjo." })
add({ id = "prop_mic", name = "Microphone", kind = "Prop", price = 4400, sp = 13, watts = 8, stars = 2, description = "Lulu's microphone." })
add({ id = "prop_tophat", name = "Magic Top Hat", kind = "Prop", price = 11200, sp = 22, watts = 10, stars = 3, description = "Ollie's magic top hat." })
add({ id = "prop_tuba", name = "Tuba", kind = "Prop", price = 32000, sp = 45, watts = 15, stars = 4, description = "Big Bruno's tuba." })

PartCatalog.STARTER_KIT = {
	"frame_small", "core_pocket", "motor_small", "eyes_bulb",
	"scrap_head", "scrap_body", "scrap_arm", "scrap_arm", "scrap_leg", "scrap_leg",
} :: { string }

local SLOTS_FOR: { [Kind]: { Slot } } = {
	Frame = { "Frame" },
	Core = { "Core" },
	Motor = { "Motor" },
	Eyes = { "Eyes" },
	Voice = { "Voice" },
	Head = { "Head" },
	Body = { "Body" },
	Arm = { "ArmL", "ArmR" },
	Leg = { "LegL", "LegR" },
	Prop = { "Prop" },
}

function PartCatalog.get(id: string): PartDef?
	return byId[id]
end

-- Shop order.
function PartCatalog.list(): { PartDef }
	return list
end

function PartCatalog.slotsFor(kind: Kind): { Slot }
	return table.clone(SLOTS_FOR[kind] or {})
end

-- Name of the model-pack mesh for a part in a slot, or nil (scrap and mechanical parts use stand-ins).
function PartCatalog.meshName(id: string, slot: Slot): string?
	local def = byId[id]
	if def == nil then
		return nil
	end
	if def.kind == "Prop" then
		if slot ~= "Prop" then
			return nil
		end
		for _, charId in Characters.ORDER do
			local c = Characters.get(charId)
			if c and c.propId == id then
				return "Prop_" .. cap(charId)
			end
		end
		return nil
	end
	if def.character == nil then
		return nil
	end
	local allowed = SLOTS_FOR[def.kind]
	if def.kind ~= "Head" and def.kind ~= "Body" and def.kind ~= "Arm" and def.kind ~= "Leg" then
		return nil
	end
	if not table.find(allowed, slot) then
		return nil
	end
	return slot .. "_" .. cap(def.character)
end

return PartCatalog
