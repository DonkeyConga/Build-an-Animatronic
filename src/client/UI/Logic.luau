--!strict
-- Pure UI helpers (no Instances): number formatting, shop card state, shelf rows, deploy options,
-- UI scale and the toast queue. The client only formats what the server says; money rules and
-- results always come from the server (these helpers just explain why a button is disabled).
local Shared = game:GetService("ReplicatedStorage").Shared
local Characters = require(Shared.Characters)
local Config = require(Shared.Config)
local Economy = require(Shared.Economy)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)

local Logic = {}

export type BotInfo = {
	id: string,
	name: string,
	spot: string,
	sp: number,
	rate: number,
	powered: boolean,
	glitched: boolean,
	eyeColor: number,
}

-- Mirrors EconomyService.Snapshot (the server sends this table through State / GetState).
export type Snapshot = {
	cash: number,
	rate: number,
	stars: number,
	nextThreshold: number?,
	lifetime: number,
	inventory: { [string]: number },
	carried: string?,
	fuseLevel: number,
	fuseCapacity: number,
	fuseCost: number?,
	circuitDraw: number,
	pizzeria: boolean,
	bots: { BotInfo },
	goal: { index: number, text: string, target: string },
	memoryOnly: boolean,
	saving: boolean,
	phase: string,
	phaseLeft: number,
}

export type PartDef = Types.PartDef

-- Rows needed to lay `count` tabs out `perRow` to a row (the shop wraps its 10 tabs into two).
function Logic.tabRows(count: number, perRow: number): number
	return math.max(1, math.ceil(count / perRow))
end

-- Width of one tab when `perRow` share a bar `barWidth` wide with `gap` between them.
function Logic.tabWidth(barWidth: number, perRow: number, gap: number): number
	return (barWidth - gap * (perRow - 1)) / perRow
end

Logic.KINDS = { "Frame", "Core", "Motor", "Eyes", "Voice", "Head", "Body", "Arm", "Leg", "Prop" } :: { string }
Logic.NAME_MAX = 20
Logic.MAX_TOASTS = 3
Logic.TOAST_SECONDS = 3

-- 12345678 -> "12,345,678"; fractions and negatives are floored/kept sensibly.
function Logic.formatNumber(n: number): string
	if n ~= n then
		return "0"
	end
	local whole = math.floor(math.abs(n) + 1e-9)
	local text = tostring(whole)
	local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if out:sub(1, 1) == "," then
		out = out:sub(2)
	end
	return (if n < 0 and whole > 0 then "-" else "") .. out
end

function Logic.money(n: number): string
	return "$" .. Logic.formatNumber(n)
end

-- 272 -> "4:32"
function Logic.clock(seconds: number): string
	local s = math.max(0, math.floor(seconds + 0.5))
	return string.format("%d:%02d", s // 60, s % 60)
end

-- "Away" text: 7380 -> "2 h 3 min", 90 -> "1 min 30 s".
function Logic.duration(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	if s >= 3600 then
		return string.format("%d h %d min", s // 3600, (s % 3600) // 60)
	end
	if s >= 60 then
		return string.format("%d min %d s", s // 60, s % 60)
	end
	return string.format("%d s", s)
end

-- Progress toward the next star, 0..1 (1 at max stars).
function Logic.starProgress(lifetime: number, stars: number, nextThreshold: number?): number
	if nextThreshold == nil then
		return 1
	end
	local base = if stars > 0 then (Config.STAR_THRESHOLDS[stars] or 0) else 0
	local span = nextThreshold - base
	if span <= 0 then
		return 1
	end
	return math.clamp((lifetime - base) / span, 0, 1)
end

-- One UIScale for the whole UI: reference 960x540, never smaller than 0.7 so touch targets stay big.
function Logic.uiScale(width: number, height: number): number
	if width <= 0 or height <= 0 then
		return 1
	end
	return math.clamp(math.min(width / 960, height / 540), 0.7, 1.6)
end

-- ---------------------------------------------------------------- shop

export type CardState = {
	locked: boolean,
	canBuy: boolean,
	buttonText: string,
	note: string?,
}

-- Display state of a shop card. The server still decides on Buy.
function Logic.cardState(def: PartDef, stars: number, cash: number): CardState
	local price = Logic.money(def.price)
	if stars < def.stars then
		return { locked = true, canBuy = false, buttonText = "Needs ★" .. def.stars .. "   " .. price, note = "Reach " .. def.stars .. " star" .. (if def.stars == 1 then "" else "s") .. " to unlock" }
	end
	if cash < def.price then
		return { locked = false, canBuy = false, buttonText = price, note = "Need " .. Logic.money(def.price - cash) .. " more" }
	end
	return { locked = false, canBuy = true, buttonText = "Buy " .. price, note = nil }
end

function Logic.partsOfKind(kind: string): { PartDef }
	local out: { PartDef } = {}
	for _, def in PartCatalog.list() do
		if def.kind == kind then
			table.insert(out, def)
		end
	end
	return out
end

-- Small / Standard / Giant for size-locked parts; nil for universal parts.
function Logic.sizeBadge(def: PartDef): string?
	return def.size
end

function Logic.characterName(def: PartDef): string?
	if def.character == nil then
		return nil
	end
	local c = Characters.get(def.character)
	return if c then c.name else nil
end

-- "SP 6   8 W" (cores show their capacity instead of draw).
function Logic.statLine(def: PartDef): string
	if def.kind == "Core" and def.capacity then
		return def.capacity .. " W capacity"
	end
	if def.kind == "Frame" then
		return "Holds the bot together"
	end
	return "SP " .. def.sp .. "   " .. def.watts .. " W"
end

-- ---------------------------------------------------------------- shelf

export type ShelfRow = {
	id: string,
	name: string,
	count: number,
	kind: string,
	size: Types.Size?,
	sellPrice: number,
	canTake: boolean,
	takeNote: string?,
}

function Logic.shelfRows(inventory: { [string]: number }, carried: string?): { ShelfRow }
	local rows: { ShelfRow } = {}
	for id, count in inventory do
		local def = PartCatalog.get(id)
		if def and count > 0 then
			table.insert(rows, {
				id = id,
				name = def.name,
				count = count,
				kind = def.kind :: string,
				size = def.size,
				sellPrice = Economy.sellPrice(id),
				canTake = carried == nil,
				takeNote = if carried == nil then nil else "Hands full",
			})
		end
	end
	local order: { [string]: number } = {}
	for i, kind in Logic.KINDS do
		order[kind] = i
	end
	table.sort(rows, function(a: ShelfRow, b: ShelfRow): boolean
		if a.kind ~= b.kind then
			return (order[a.kind] or 99) < (order[b.kind] or 99)
		end
		return a.name < b.name
	end)
	return rows
end

-- Text that changes exactly when the shelf screen would look different.
function Logic.shelfSignature(inventory: { [string]: number }, carried: string?): string
	local ids: { string } = {}
	for id, count in inventory do
		if count > 0 then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	local parts: { string } = { carried or "-" }
	for _, id in ids do
		table.insert(parts, id .. "=" .. inventory[id])
	end
	return table.concat(parts, "|")
end

-- ---------------------------------------------------------------- deploy

-- Text that changes exactly when the deploy picker would look different.
function Logic.deploySignature(snapshot: Snapshot): string
	local parts: { string } = { if snapshot.pizzeria then "open" else "closed" }
	for _, bot in snapshot.bots do
		table.insert(parts, bot.spot .. "=" .. bot.name)
	end
	return table.concat(parts, "|")
end

export type SpotOption = {
	spot: string,
	label: string,
	free: boolean,
	note: string?,
}

-- Pads then stage spots. Occupied spots show the bot name; stages need the pizzeria.
function Logic.deployOptions(snapshot: Snapshot): { SpotOption }
	local occupant: { [string]: string } = {}
	for _, bot in snapshot.bots do
		occupant[bot.spot] = bot.name
	end
	local out: { SpotOption } = {}
	for i = 1, Config.PAD_COUNT do
		local spot = "Pad" .. i
		local taken = occupant[spot]
		table.insert(out, { spot = spot, label = "Pad " .. i, free = taken == nil, note = taken })
	end
	for i = 1, Config.STAGE_SPOT_COUNT do
		local spot = "Stage" .. i
		local taken = occupant[spot]
		local note = taken
		local free = taken == nil
		if not snapshot.pizzeria then
			free = false
			note = "Open the pizzeria"
		end
		table.insert(out, { spot = spot, label = "Stage " .. i, free = free, note = note })
	end
	return out
end

function Logic.standBot(snapshot: Snapshot): BotInfo?
	for _, bot in snapshot.bots do
		if bot.spot == "Stand" then
			return bot
		end
	end
	return nil
end

-- ---------------------------------------------------------------- fuse box

export type FuseView = { level: number, capacity: number, nextCapacity: number?, cost: number?, drawFraction: number }

function Logic.fuseView(snapshot: Snapshot): FuseView
	local next: number? = nil
	if snapshot.fuseCost ~= nil then
		next = Economy.fuseCapacity(snapshot.fuseLevel + 1)
	end
	local fraction = if snapshot.fuseCapacity > 0 then snapshot.circuitDraw / snapshot.fuseCapacity else 0
	return {
		level = snapshot.fuseLevel,
		capacity = snapshot.fuseCapacity,
		nextCapacity = next,
		cost = snapshot.fuseCost,
		drawFraction = math.clamp(fraction, 0, 1),
	}
end

-- ---------------------------------------------------------------- name

-- Trims to the 20-character limit (by characters, not bytes).
function Logic.clampName(text: string): string
	if utf8.len(text) == nil then
		return ""
	end
	local len = utf8.len(text) :: number
	if len <= Logic.NAME_MAX then
		return text
	end
	local cut = utf8.offset(text, Logic.NAME_MAX + 1)
	return if cut then text:sub(1, cut - 1) else text
end

-- ---------------------------------------------------------------- goals

-- False when every goal is done (target is "") or there is no goal.
function Logic.goalActive(goal: { index: number, text: string, target: string }?): boolean
	return goal ~= nil and goal.target ~= ""
end

-- Which notice, if any, the HUD shows about saving.
function Logic.saveNotice(memoryOnly: boolean, saving: boolean): string?
	if memoryOnly then
		return "Progress isn't being saved right now"
	end
	if not saving then
		return "Saving is paused"
	end
	return nil
end

-- ---------------------------------------------------------------- toast queue

export type ToastQueue = {
	visible: { { id: number, text: string, expires: number }},
	waiting: { string },
	nextId: number,
}

function Logic.newToastQueue(): ToastQueue
	return { visible = {}, waiting = {}, nextId = 1 }
end

-- Adds a message; shown at once while fewer than MAX_TOASTS are visible, otherwise queued.
-- Returns the ids that became visible.
-- A message equal to one already visible (its expiry is refreshed) or waiting is not repeated:
-- the server toasts most refusals and the UI also shows the reason it gets back.
function Logic.toastPush(queue: ToastQueue, text: string, now: number): { number }
	for _, entry in queue.visible do
		if entry.text == text then
			entry.expires = now + Logic.TOAST_SECONDS
			return {}
		end
	end
	if table.find(queue.waiting, text) then
		return {}
	end
	table.insert(queue.waiting, text)
	return Logic.toastPromote(queue, now)
end

function Logic.toastPromote(queue: ToastQueue, now: number): { number }
	local shown: { number } = {}
	while #queue.visible < Logic.MAX_TOASTS and #queue.waiting > 0 do
		local text = table.remove(queue.waiting, 1) :: string
		local id = queue.nextId
		queue.nextId += 1
		table.insert(queue.visible, { id = id, text = text, expires = now + Logic.TOAST_SECONDS })
		table.insert(shown, id)
	end
	return shown
end

-- Removes expired toasts; returns their ids plus the ids promoted from the waiting list.
function Logic.toastExpire(queue: ToastQueue, now: number): ({ number }, { number })
	local gone: { number } = {}
	for i = #queue.visible, 1, -1 do
		if queue.visible[i].expires <= now then
			table.insert(gone, queue.visible[i].id)
			table.remove(queue.visible, i)
		end
	end
	return gone, Logic.toastPromote(queue, now)
end

return Logic
