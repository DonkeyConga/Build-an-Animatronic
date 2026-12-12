--!strict
-- The one part a player can hold. The hand state lives here; the carried model is welded in front
-- of the HumanoidRootPart at CARRY_SCALE. A part in hand is never lost: respawn and leaving both
-- return it (leaving through the DataService release hook, before the final save).
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)
local Types = require(Shared.Types)
local Validate = require(Shared.Validate)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)
local PartVisuals = require(script.Parent.Parent.Visuals.PartVisuals)
local PlotService = require(script.Parent.PlotService)

type Profile = ProfileSchema.Profile
type Hand = { partId: string, model: Model? }
export type Result = { ok: boolean, reason: string? }

local CarryService = {}

local HANDS_FULL = "Hands full — store it first"
local CARRY_OFFSET = CFrame.new(0, 0, -2.4) -- in front of the root part (forward is -Z)

local limiter = Validate.RateLimiter.new(5, 5)
local hands: { [Player]: Hand } = {}
local changeListeners: { (Player) -> () } = {}
local watchers: { [Player]: { RBXScriptConnection } } = {}

local function toast(player: Player, message: string)
	Net.ev("Toast"):FireClient(player, message)
end

-- Listeners run synchronously after the hands change (never yield in one).
function CarryService.onChanged(fn: (Player) -> ())
	table.insert(changeListeners, fn)
end

local function fireChanged(player: Player)
	for _, fn in changeListeners do
		xpcall(fn, function(err: any)
			warn("[CarryService] change listener failed: " .. tostring(err))
		end, player)
	end
end

function CarryService.peek(player: Player): string?
	local hand = hands[player]
	return if hand then hand.partId else nil
end

local function buildCarried(partId: string, character: Model, root: BasePart): Model?
	local def = PartCatalog.get(partId)
	if def == nil then
		return nil
	end
	local slot: Types.Slot = PartCatalog.slotsFor(def.kind)[1]
	local size: Types.Size = def.size or "Standard"
	local model = PartVisuals.build(partId, slot, size)
	model:ScaleTo(Config.CARRY_SCALE)
	model:PivotTo(root.CFrame * CARRY_OFFSET)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.Massless = true
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = root
			weld.Part1 = d
			weld.Parent = d
		end
	end
	model.Name = "Carried_" .. partId
	model.Parent = character
	return model
end

-- Puts a part in the player's hands. Returns false (and tells the player why) if the hands are
-- full or there is no live character. Never yields.
function CarryService.give(player: Player, partId: string): boolean
	if hands[player] ~= nil then
		toast(player, HANDS_FULL)
		return false
	end
	if PartCatalog.get(partId) == nil or DataService.get(player) == nil then
		return false -- unknown part, or the player is leaving (release has started)
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or root == nil or not root:IsA("BasePart") or humanoid == nil or humanoid.Health <= 0 then
		toast(player, "You can't carry that right now")
		return false
	end
	local hand: Hand = { partId = partId, model = nil }
	hands[player] = hand -- claim first: nothing below can leave a half-given hand
	local ok, model = pcall(buildCarried, partId, character, root)
	if ok then
		hand.model = model
	else
		warn("[CarryService] could not build carried model: " .. tostring(model))
	end
	fireChanged(player)
	return true
end

-- Empties the hands and returns what was held (the caller decides where it goes).
function CarryService.take(player: Player): string?
	local hand = hands[player]
	if hand == nil then
		return nil
	end
	hands[player] = nil
	if hand.model then
		hand.model:Destroy()
	end
	fireChanged(player)
	return hand.partId
end

-- Hands -> inventory. Used by StoreCarried and respawn. No-op if the hands are empty.
function CarryService.store(player: Player): boolean
	local profile = DataService.get(player)
	if profile == nil then
		return false
	end
	local partId = CarryService.take(player)
	if partId == nil then
		return false
	end
	ProfileSchema.addPart(profile, partId, 1)
	return true
end

function CarryService.handleTake(player: Player, arg: unknown): Result
	if not limiter:allow(player.UserId, "TakeFromShelf") then
		return { ok = false, reason = "Slow down" }
	end
	local partId = Validate.partId(arg)
	if partId == nil then
		return { ok = false, reason = "Unknown part" }
	end
	local profile = DataService.get(player)
	if profile == nil or PlotService.get(player) == nil then
		return { ok = false, reason = "Not ready" }
	end
	if hands[player] ~= nil then
		toast(player, HANDS_FULL)
		return { ok = false, reason = HANDS_FULL }
	end
	local have = profile.inventory[partId]
	if have == nil or have < 1 then
		return { ok = false, reason = "You don't have that part" }
	end
	-- give and removePart have no yield between them, so a repeat call cannot slip in.
	if not CarryService.give(player, partId) then
		return { ok = false, reason = "You can't carry that right now" }
	end
	ProfileSchema.removePart(profile, partId)
	return { ok = true }
end

-- Called by Main for each joining player: respawn returns the part to the inventory.
function CarryService.watch(player: Player)
	if watchers[player] then
		return
	end
	local list: { RBXScriptConnection } = {}
	watchers[player] = list
	table.insert(list, player.CharacterRemoving:Connect(function()
		CarryService.store(player)
	end))
end

function CarryService.init() end

function CarryService.start()
	Net.fn("TakeFromShelf").OnServerInvoke = function(player: Player, arg: unknown): any
		return CarryService.handleTake(player, arg)
	end
	Net.ev("StoreCarried").OnServerEvent:Connect(function(player: Player)
		if limiter:allow(player.UserId, "StoreCarried") then
			CarryService.store(player) -- takes no arguments; anything sent is ignored
		end
	end)
	-- Autosaves include the part in hand (once), in the snapshot copy only. After the release hook
	-- below has taken the hand, this adds nothing.
	DataService.onSnapshot(function(player: Player, copy: Profile)
		ProfileSchema.reconcileInPlace(copy, CarryService.peek(player), {})
	end)
	-- Runs inside DataService.release before the final save: no yields, idempotent.
	DataService.onRelease(function(player: Player, profile: Profile)
		local carried = CarryService.take(player)
		ProfileSchema.reconcileInPlace(profile, carried, {})
		local list = watchers[player]
		if list then
			watchers[player] = nil
			for _, connection in list do
				connection:Disconnect()
			end
		end
		limiter:forget(player.UserId)
	end)
end

return CarryService
