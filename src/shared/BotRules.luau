--!strict
-- Pure build rules: size lock, power, completeness, Showpower.
local Types = require(script.Parent.Types)
local Config = require(script.Parent.Config)
local PartCatalog = require(script.Parent.PartCatalog)
local Characters = require(script.Parent.Characters)

type Size = Types.Size
type Slot = Types.Slot
type Parts = Types.Parts

local BotRules = {}

BotRules.REQUIRED = { "Frame", "Core", "Motor", "Eyes", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" } :: { Slot }

local SIZE_LOCKED = { Motor = true, Head = true, Body = true, Arm = true, Leg = true }
local SIZE_LOCKED_SLOTS: { Slot } = { "Motor", "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" }
local COSTUME_SLOTS: { Slot } = { "Head", "Body", "ArmL", "ArmR", "LegL", "LegR" }

function BotRules.frameSize(parts: Parts): Size?
	local id = parts.Frame
	if id == nil then
		return nil
	end
	local def = PartCatalog.get(id)
	return def and def.size
end

function BotRules.missing(parts: Parts): { Slot }
	local out: { Slot } = {}
	for _, slot in BotRules.REQUIRED do
		if parts[slot] == nil then
			table.insert(out, slot)
		end
	end
	return out
end

function BotRules.powerDraw(parts: Parts): number
	local total = 0
	for _, id in parts do
		local def = PartCatalog.get(id)
		if def then
			total += def.watts
		end
	end
	return total
end

function BotRules.capacity(parts: Parts): number
	local id = parts.Core
	local def = id and PartCatalog.get(id)
	return def and def.capacity or 0
end

function BotRules.checkBoot(parts: Parts): (boolean, string?)
	local missing = BotRules.missing(parts)
	if #missing > 0 then
		return false, "Missing: " .. table.concat(missing, ", ")
	end
	local draw, cap = BotRules.powerDraw(parts), BotRules.capacity(parts)
	if draw > cap then
		return false, string.format("Core overloaded: needs %dW, core gives %dW", draw, cap)
	end
	return true, nil
end

function BotRules.canInstall(parts: Parts, partId: string): (boolean, Slot?, string?, string?)
	local def = PartCatalog.get(partId)
	if def == nil then
		return false, nil, "Unknown part", nil
	end
	local frameSize = BotRules.frameSize(parts)

	if def.kind == "Frame" then
		if parts.Frame ~= nil then
			for _, slot in SIZE_LOCKED_SLOTS do
				if parts[slot] ~= nil then
					return false, nil, "Remove costume and motors first", nil
				end
			end
		end
		return true, "Frame", nil, parts.Frame
	end

	if frameSize == nil then
		return false, nil, "Install a frame first", nil
	end
	if SIZE_LOCKED[def.kind] and def.size ~= frameSize then
		return false, nil, string.format("Wrong size: %s part, %s frame", tostring(def.size), frameSize), nil
	end

	local slots: { Slot } = PartCatalog.slotsFor(def.kind)
	if #slots == 0 then
		return false, nil, "Unknown part", nil
	end
	for _, slot: Slot in slots do
		if parts[slot] == nil then
			return true, slot, nil, nil
		end
	end
	local target: Slot = slots[1]
	return true, target, nil, parts[target]
end

function BotRules.canRemove(parts: Parts, slot: Slot, powered: boolean, deployed: boolean): (boolean, string?)
	if powered then
		return false, "Power off first"
	end
	if deployed then
		return false, "Bring it back to the stand first"
	end
	if parts[slot] == nil then
		return false, "Nothing installed there"
	end
	if slot == "Frame" then
		for other in parts do
			if other ~= "Frame" then
				return false, "Remove the other parts first"
			end
		end
	end
	return true, nil
end

-- 1, 1.5 (full set from one character) or 1.75 (with that character's prop).
function BotRules.setBonus(parts: Parts): (number, string?)
	local character: string? = nil
	for _, slot in COSTUME_SLOTS do
		local id = parts[slot]
		local def = id and PartCatalog.get(id)
		local who = def and def.character
		if who == nil or (character ~= nil and who ~= character) then
			return 1, nil
		end
		character = who
	end
	local info = character and Characters.get(character)
	if info == nil then
		return 1, nil
	end
	if parts.Prop == info.propId then
		return Config.SET_BONUS_WITH_PROP, character
	end
	return Config.SET_BONUS, character
end

function BotRules.showpower(parts: Parts, glitched: boolean): number
	local sp = 0
	for _, id in parts do
		local def = PartCatalog.get(id)
		if def then
			sp += def.sp
		end
	end
	local bonus = BotRules.setBonus(parts)
	local total = sp * bonus * (if glitched then Config.GLITCHED_MULT else 1)
	return math.floor(total * 10 + 0.5) / 10
end

return BotRules
