--!strict
-- Crates. Every entry in profile.crates is one undelivered or unopened crate; the runtime records
-- here map one-to-one onto those entries. A crate is in transit (timer), waiting for a free
-- stack slot, visible (Open prompt), or an opened box (Recycle prompt). Leaving returns every
-- remaining entry to the inventory through the DataService release hook.
local CollectionService = game:GetService("CollectionService")
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local CarryService = require(script.Parent.CarryService)
local GoalService = require(script.Parent.GoalService)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Status = "transit" | "waiting" | "visible" | "box" | "gone"

type Crate = {
	partId: string,
	status: Status,
	slot: number?,
	seq: number,
	model: Model?,
}

type PlayerState = {
	player: Player,
	crates: { Crate },
	slots: { [number]: Crate },
	nextSeq: number,
	alive: boolean,
}

export type SlotEntry = { kind: string, seq: number }

local DeliveryService = {}

local CELL = 2.6
local CRATE_SIZE = Vector3.new(2.4, 2, 2.4)
local BOX_SIZE = Vector3.new(2.4, 0.4, 2.4)
local COLUMNS = 3
local PER_LAYER = 6

local limiter = Validate.RateLimiter.new(5, 5)
local states: { [Player]: PlayerState } = {}

-- Pure slot choice. `slots` maps slot number -> what sits there ("crate" or "box", with an
-- ascending seq). Returns the lowest free slot, else the slot of the oldest opened box (the
-- caller sweeps it away), else nil (every slot holds a live crate, so the crate keeps waiting).
function DeliveryService.pickSlot(slots: { [number]: SlotEntry }, max: number): (number?, boolean)
	for i = 1, max do
		if slots[i] == nil then
			return i, false
		end
	end
	local oldest: number? = nil
	for i = 1, max do
		local entry = slots[i]
		if entry.kind == "box" and (oldest == nil or entry.seq < slots[oldest].seq) then
			oldest = i
		end
	end
	return oldest, oldest ~= nil
end

-- Offset of slot i from the centre of the zone's top surface, as (column, row, layer).
function DeliveryService.slotCell(i: number): (number, number, number)
	local layer = (i - 1) // PER_LAYER
	local rem = (i - 1) % PER_LAYER
	return rem % COLUMNS, rem // COLUMNS, layer
end

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

function DeliveryService.accepting(player: Player): boolean
	local st = states[player]
	return st ~= nil and st.alive
end

local function plotFolder(player: Player): Instance?
	local handle = PlotService.get(player)
	if handle == nil then
		return nil
	end
	local existing = handle.model:FindFirstChild("Crates")
	if existing then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Crates"
	folder.Parent = handle.model
	return folder
end

local function slotCFrame(player: Player, slot: number, height: number): CFrame?
	local handle = PlotService.get(player)
	local zone = handle and handle.marker("DeliveryZone")
	if zone == nil or not zone:IsA("BasePart") then
		return nil
	end
	local col, row, layer = DeliveryService.slotCell(slot)
	local x = (col - 1) * CELL
	local z = (row - 0.5) * CELL
	local y = zone.Size.Y / 2 + layer * CRATE_SIZE.Y + height / 2
	return zone.CFrame * CFrame.new(x, y, z)
end

local function makePrompt(part: BasePart, action: string, object: string): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = object
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = part
	CollectionService:AddTag(prompt, "OwnerOnly")
	return prompt
end

local function makeModel(player: Player, slot: number, size: Vector3, color: Color3, name: string): (Model?, BasePart?)
	local folder = plotFolder(player)
	local cf = slotCFrame(player, slot, size.Y)
	if folder == nil or cf == nil then
		return nil, nil
	end
	local model = Instance.new("Model")
	model.Name = name
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = size
	body.Color = color
	body.Material = Enum.Material.Wood
	body.Anchored = true
	body.CFrame = cf
	body.Parent = model
	model.PrimaryPart = body
	model.Parent = folder
	return model, body
end

local function destroyModel(crate: Crate)
	if crate.model then
		crate.model:Destroy()
		crate.model = nil
	end
end

local function freeSlot(st: PlayerState, crate: Crate)
	local slot = crate.slot
	if slot ~= nil and st.slots[slot] == crate then
		st.slots[slot] = nil
	end
	crate.slot = nil
end

local pump: (st: PlayerState) -> ()
local showCrate: (st: PlayerState, crate: Crate, slot: number) -> ()

local function recycle(st: PlayerState, crate: Crate, player: Player)
	-- Server-side checks: the live record, the owning plot, and a one-shot status flip.
	if not st.alive or crate.status ~= "box" or crate.model == nil then
		return
	end
	if player ~= st.player or not PlotService.owns(player, crate.model) then
		return
	end
	if not limiter:allow(player.UserId, "Recycle") then
		return
	end
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	crate.status = "gone"
	profile.cash += Config.RECYCLE_CASH
	destroyModel(crate)
	freeSlot(st, crate)
	local i = table.find(st.crates, crate)
	if i then
		table.remove(st.crates, i)
	end
	pump(st)
end

local function openCrate(st: PlayerState, crate: Crate, player: Player)
	-- A second trigger in the same frame finds the status already changed and stops here.
	if not st.alive or crate.status ~= "visible" or crate.model == nil then
		return
	end
	if player ~= st.player or not PlotService.owns(player, crate.model) then
		return
	end
	if not limiter:allow(player.UserId, "Open") then
		return
	end
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	local index = table.find(profile.crates, crate.partId)
	if index == nil then
		return -- no matching entry: never hand out a part the profile does not owe
	end
	local slot = crate.slot
	crate.status = "box" -- claimed before anything else; there is no yield from here on
	if not CarryService.give(player, crate.partId) then
		crate.status = "visible" -- hands full or no character: toast already sent
		return
	end
	table.remove(profile.crates, index)
	GoalService.notify(player, "crate_opened")

	destroyModel(crate)
	if slot ~= nil then
		local model, body = makeModel(player, slot, BOX_SIZE, Color3.fromRGB(150, 110, 70), "EmptyBox")
		if model and body then
			crate.model = model
			local prompt = makePrompt(body, `Recycle (+${Config.RECYCLE_CASH})`, "Empty box")
			prompt.Triggered:Connect(function(who: Player)
				recycle(st, crate, who)
			end)
		else
			-- No plot geometry: drop the box rather than leave a dead slot.
			crate.status = "gone"
			freeSlot(st, crate)
			local i = table.find(st.crates, crate)
			if i then
				table.remove(st.crates, i)
			end
		end
	end
	pump(st)
end

showCrate = function(st: PlayerState, crate: Crate, slot: number)
	local def = PartCatalog.get(crate.partId)
	local model, body = makeModel(st.player, slot, CRATE_SIZE, Color3.fromRGB(196, 150, 90), "Crate")
	if model == nil or body == nil then
		return -- plot not ready; the entry stays in profile.crates and shows next join
	end
	crate.model = model
	crate.slot = slot
	crate.status = "visible"
	st.slots[slot] = crate
	local prompt = makePrompt(body, "Open", if def then def.name else "Crate")
	prompt.Triggered:Connect(function(who: Player)
		openCrate(st, crate, who)
	end)
end

-- Shows waiting crates in arrival order while a slot (or an old opened box) is available.
pump = function(st: PlayerState)
	if not st.alive then
		return
	end
	for _, crate in table.clone(st.crates) do -- snapshot: sweeping a box edits st.crates
		if crate.status ~= "waiting" then
			continue
		end
		local entries: { [number]: SlotEntry } = {}
		for i, c in st.slots do
			entries[i] = { kind = if c.status == "box" then "box" else "crate", seq = c.seq }
		end
		local slot, evict = DeliveryService.pickSlot(entries, Config.CRATE_MAX_VISIBLE)
		if slot == nil then
			return
		end
		if evict then
			local old = st.slots[slot]
			if old then
				old.status = "gone"
				destroyModel(old)
				freeSlot(st, old)
				local i = table.find(st.crates, old)
				if i then
					table.remove(st.crates, i)
				end
			end
		end
		showCrate(st, crate, slot)
	end
end

local function addCrate(st: PlayerState, partId: string, status: Status): Crate
	st.nextSeq += 1
	local crate: Crate = { partId = partId, status = status, slot = nil, seq = st.nextSeq, model = nil }
	table.insert(st.crates, crate)
	return crate
end

-- Schedules a crate for a part ShopService just paid for and appended to profile.crates.
function DeliveryService.enqueue(player: Player, partId: string)
	local st = states[player]
	if st == nil or not st.alive or PartCatalog.get(partId) == nil then
		return
	end
	local crate = addCrate(st, partId, "transit")
	task.delay(Config.DELIVERY_SECONDS, function()
		if st.alive and crate.status == "transit" then
			crate.status = "waiting"
			pump(st)
		end
	end)
end

-- On join: every profile.crates entry gets a crate at once (this also restores crates left by a
-- crash or autosave); entries beyond the visible limit wait for space.
function DeliveryService.load(player: Player)
	if states[player] ~= nil then
		return
	end
	local profile = DataService.get(player)
	if profile == nil then
		return
	end
	local st: PlayerState = { player = player, crates = {}, slots = {}, nextSeq = 0, alive = true }
	states[player] = st
	for _, partId in profile.crates do
		addCrate(st, partId, "waiting")
	end
	pump(st)
end

function DeliveryService.init() end

function DeliveryService.start()
	-- Runs inside DataService.release before the final save: no yields, idempotent. Every entry
	-- still in profile.crates (in transit, waiting, or visible) goes back to the inventory.
	DataService.onRelease(function(player: Player, profile: Profile)
		ProfileSchema.reconcileInPlace(profile, nil, table.clone(profile.crates))
		local st = states[player]
		if st then
			st.alive = false
			states[player] = nil
			for _, crate in st.crates do
				crate.status = "gone"
				destroyModel(crate)
			end
			table.clear(st.crates)
			table.clear(st.slots)
		end
		limiter:forget(player.UserId)
	end)
end

return DeliveryService
