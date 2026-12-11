--!strict
local Characters = {}

export type Character = {
	id: string,
	name: string,
	animal: string,
	size: "Small" | "Standard" | "Giant",
	propId: string,
	colors: { primary: { number }, secondary: { number }, accent: { number } },
	features: { ears: string, snout: string },
	-- Eye placement as fractions of the head box from its centre: x per eye (mirrored), y up, z toward
	-- the face (-Z is front). Optional: heads without it (Scrap) use a default placement.
	eyeOffset: { x: number, y: number, z: number }?,
}

Characters.ORDER = { "pip", "tinker", "bramble", "lulu", "ollie", "bruno" }

local DATA: { [string]: Character } = {
	pip = {
		id = "pip", name = "Pip", animal = "Penguin", size = "Small", propId = "prop_cane",
		colors = { primary = { 28, 40, 90 }, secondary = { 245, 238, 215 }, accent = { 255, 140, 40 } },
		features = { ears = "none", snout = "beak" },
		eyeOffset = { x = 0.155, y = 0.08, z = -0.23 },
	},
	tinker = {
		id = "tinker", name = "Tinker", animal = "Clockwork mouse", size = "Small", propId = "prop_key",
		colors = { primary = { 181, 142, 66 }, secondary = { 232, 150, 170 }, accent = { 120, 90, 40 } },
		features = { ears = "round", snout = "muzzle" },
		eyeOffset = { x = 0.1, y = 0.06, z = -0.24 },
	},
	bramble = {
		id = "bramble", name = "Bramble", animal = "Badger", size = "Standard", propId = "prop_banjo",
		colors = { primary = { 54, 56, 60 }, secondary = { 240, 240, 235 }, accent = { 100, 130, 60 } },
		features = { ears = "round", snout = "long" },
		eyeOffset = { x = 0.155, y = 0.17, z = -0.25 },
	},
	lulu = {
		id = "lulu", name = "Lulu", animal = "Llama", size = "Standard", propId = "prop_mic",
		colors = { primary = { 190, 170, 230 }, secondary = { 245, 235, 250 }, accent = { 230, 190, 70 } },
		features = { ears = "tall", snout = "muzzle" },
		eyeOffset = { x = 0.19, y = 0.01, z = -0.23 },
	},
	ollie = {
		id = "ollie", name = "Ollie", animal = "Owl", size = "Standard", propId = "prop_tophat",
		colors = { primary = { 30, 130, 135 }, secondary = { 110, 50, 110 }, accent = { 230, 190, 70 } },
		features = { ears = "tuft", snout = "beak" },
		eyeOffset = { x = 0.175, y = 0.03, z = -0.21 },
	},
	bruno = {
		id = "bruno", name = "Big Bruno", animal = "Walrus", size = "Giant", propId = "prop_tuba",
		colors = { primary = { 95, 115, 145 }, secondary = { 250, 246, 232 }, accent = { 200, 40, 50 } },
		features = { ears = "none", snout = "tusks" },
		eyeOffset = { x = 0.16, y = 0.22, z = -0.26 },
	},
}

function Characters.get(id: string): Character?
	return DATA[id]
end

return Characters
