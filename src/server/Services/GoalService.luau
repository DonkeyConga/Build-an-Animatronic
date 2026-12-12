--!strict
-- The tutorial goal tracker (spec 5.8). Other services report what happened with
-- GoalService.notify(player, event, data); the profile's goals.index says which goal is next.
-- The rules are pure (advance, check, satisfied, catchUp) so they are unit-tested without a world.
-- Goals can also be satisfied by state the player already has, so a returning player (crates
-- already on the shelf, a star already earned) is caught up and never stalls on a past event.
local Shared = game:GetService("ReplicatedStorage").Shared
local BotRules = require(Shared.BotRules)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)

local DataService = require(script.Parent.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Parent.Data.ProfileSchema)

type Bot = ProfileSchema.Bot

-- The slice of a profile the goal rules read.
export type View = {
	crates: { string },
	stars: number,
	pizzeria: boolean,
	bots: { Bot },
	inventory: { [string]: number },
}

export type Goal = { id: string, text: string, event: string, target: string }

local GoalService = {}

-- `target` is the plot marker the guide beam points at.
GoalService.GOALS = {
	{ id = "crates", text = "Open your starter crates", event = "crate_opened", target = "DeliveryZone" },
	{ id = "frame", text = "Install the frame on the build stand", event = "installed", target = "BuildStand" },
	{ id = "fill", text = "Fill every slot", event = "slots_filled", target = "BuildStand" },
	{ id = "power", text = "Plug in and power on", event = "powered_on", target = "WallSocket" },
	{ id = "pad", text = "Deploy your bot to a display pad", event = "deployed", target = "Pad1" },
	{ id = "buy", text = "Buy your first costume part", event = "bought", target = "Computer" },
	{ id = "star", text = "Reach 1 star", event = "stars", target = "Computer" },
	{ id = "pizzeria", text = "Open your pizzeria", event = "pizzeria_opened", target = "Barrier" },
	{ id = "stage", text = "Put a bot on stage", event = "deployed", target = "Stage1" },
	{ id = "reset", text = "Reset a wanderer at night", event = "wanderer_reset", target = "Stage1" },
	{ id = "set", text = "Complete a full character set", event = "set_complete", target = "BuildStand" },
} :: { Goal }

local DONE_TEXT = "All goals complete!"
local COSTUME_KINDS: { [string]: boolean } = { Head = true, Body = true, Arm = true, Leg = true } -- the prop is not a costume piece (spec 5.4)

local changeListeners: { (Player) -> () } = {}

local function lastIndex(): number
	return #GoalService.GOALS + 1 -- one past the last goal means "all done"
end

local function clampIndex(index: number): number
	if index ~= index then
		return 1
	end
	return math.clamp(math.floor(index), 1, lastIndex())
end

local function startsWith(value: any, prefix: string): boolean
	return type(value) == "string" and string.sub(value, 1, #prefix) == prefix
end

-- A costume piece (head, body, arm, leg, prop) that is not part of the free scrap set.
local function isCostumeBuy(partId: any): boolean
	if type(partId) ~= "string" or startsWith(partId, "scrap_") then
		return false
	end
	local def = PartCatalog.get(partId)
	return def ~= nil and COSTUME_KINDS[def.kind] == true
end

-- Pure: the goal index after `event` happened (ignores conditions; see check). Stays at the end.
function GoalService.advance(index: number, event: string): number
	local current = clampIndex(index)
	local goal = GoalService.GOALS[current]
	if goal ~= nil and goal.event == event then
		return current + 1
	end
	return current
end

-- Pure: does this event (with its data) complete goal `index` for this player?
function GoalService.check(index: number, event: string, data: any, view: View): boolean
	local goal = GoalService.GOALS[index]
	if goal == nil or goal.event ~= event then
		return false
	end
	local id = goal.id
	if id == "crates" then
		return #view.crates == 0
	elseif id == "frame" then
		return data == "Frame"
	elseif id == "pad" then
		return startsWith(data, "Pad")
	elseif id == "buy" then
		return isCostumeBuy(data)
	elseif id == "star" then
		return type(data) == "number" and data >= 1
	elseif id == "stage" then
		return startsWith(data, "Stage")
	end
	return true
end

local function anyBot(bots: { Bot }, test: (Bot) -> boolean): boolean
	for _, bot in bots do
		if test(bot) then
			return true
		end
	end
	return false
end

local function ownsCostume(view: View): boolean
	for _, id in view.crates do
		if isCostumeBuy(id) then
			return true
		end
	end
	for id in view.inventory do
		if isCostumeBuy(id) then
			return true
		end
	end
	return anyBot(view.bots, function(bot: Bot): boolean
		for _, id in bot.parts do
			if isCostumeBuy(id) then
				return true
			end
		end
		return false
	end)
end

-- Pure: is goal `index` already true from the player's saved state? (No night event can be.)
function GoalService.satisfied(index: number, view: View): boolean
	local goal = GoalService.GOALS[index]
	if goal == nil then
		return false
	end
	local id = goal.id
	if id == "crates" then
		return #view.crates == 0
	elseif id == "frame" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return bot.parts.Frame ~= nil
		end)
	elseif id == "fill" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return #BotRules.missing(bot.parts) == 0
		end)
	elseif id == "power" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return bot.powered
		end)
	elseif id == "pad" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return bot.spot ~= "Stand"
		end)
	elseif id == "buy" then
		return ownsCostume(view)
	elseif id == "star" then
		return view.stars >= 1
	elseif id == "pizzeria" then
		return view.pizzeria
	elseif id == "stage" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return startsWith(bot.spot, "Stage")
		end)
	elseif id == "set" then
		return anyBot(view.bots, function(bot: Bot): boolean
			return bot.powered and BotRules.setBonus(bot.parts) > 1
		end)
	end
	return false -- "reset": only a night event can complete it
end

-- Pure: moves forward over every goal the state already satisfies.
function GoalService.catchUp(index: number, view: View): number
	local current = clampIndex(index)
	while current < lastIndex() and GoalService.satisfied(current, view) do
		current += 1
	end
	return current
end

-- Pure: what the HUD shows for goal `index`.
function GoalService.describe(index: number): { index: number, text: string, target: string }
	local current = clampIndex(index)
	local goal = GoalService.GOALS[current]
	if goal == nil then
		return { index = current, text = DONE_TEXT, target = "" }
	end
	return { index = current, text = goal.text, target = goal.target }
end

-- EconomyService listens to push a fresh State when the goal moves (no require cycle).
function GoalService.onChange(fn: (Player) -> ())
	table.insert(changeListeners, fn)
end

local function fireChange(player: Player)
	for _, fn in changeListeners do
		xpcall(fn, function(err: any)
			warn("[GoalService] change listener failed: " .. tostring(err))
		end, player)
	end
end

-- Silent: used on join and after every event. Returns true when the index moved.
local function settle(player: Player, event: string?, data: any): boolean
	local profile = DataService.get(player)
	if profile == nil then
		return false
	end
	local before = clampIndex(profile.goals.index)
	local index = before
	local completed: Goal? = nil
	if event ~= nil and GoalService.check(index, event, data, profile) then
		completed = GoalService.GOALS[index]
		index = GoalService.advance(index, event)
	end
	index = GoalService.catchUp(index, profile)
	if index == profile.goals.index then
		return false
	end
	profile.goals.index = index
	if completed ~= nil then
		Net.ev("Toast"):FireClient(player, "Goal done: " .. completed.text)
	end
	return true
end

-- Never throws (R30): callers report events in the middle of their own state changes.
function GoalService.notify(player: Player, event: string, data: any?)
	local ok, err = pcall(function()
		if settle(player, event, data) then
			fireChange(player)
		end
	end)
	if not ok then
		warn("[GoalService] notify failed: " .. tostring(err))
	end
end

-- Catches a joining player up (call after their crates, bots and stars are in place).
function GoalService.sync(player: Player)
	local ok, err = pcall(function()
		if settle(player, nil, nil) then
			fireChange(player)
		end
	end)
	if not ok then
		warn("[GoalService] sync failed: " .. tostring(err))
	end
end

function GoalService.init() end

function GoalService.start() end

return GoalService
