--!strict
-- Shared type definitions. No runtime values.
export type Size = "Small" | "Standard" | "Giant"

export type Kind = "Frame" | "Core" | "Motor" | "Eyes" | "Voice" | "Head" | "Body" | "Arm" | "Leg" | "Prop"

export type Slot =
	"Frame" | "Core" | "Motor" | "Eyes" | "Voice" | "Head" | "Body" | "ArmL" | "ArmR" | "LegL" | "LegR" | "Prop"

export type PartDef = {
	id: string,
	name: string,
	kind: Kind,
	size: Size?,
	character: string?,
	price: number,
	sp: number,
	watts: number,
	capacity: number?,
	stars: number,
	description: string,
}

export type Parts = { [Slot]: string }

return {}
