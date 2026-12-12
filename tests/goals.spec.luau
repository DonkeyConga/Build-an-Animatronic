--!strict
-- Goals (spec 5.8): the pure advance/check/satisfied rules, plus the service catching a returning
-- player up so no goal stalls on an event that already happened.
local loader = require("./loader")
local check = require("./check")

local function load(): any
	loader.reset()
	return loader.load("src/server/Services/GoalService.luau")
end

local function bot(parts: any, spot: string, powered: boolean): any
	return { id = "b", name = "Bot", parts = parts, eyeColor = 1, spot = spot, plugged = powered, powered = powered, glitched = false }
end

local FULL = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
	LegL = "scrap_leg", LegR = "scrap_leg",
}

local PIP = {
	Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
	Head = "pip_head", Body = "pip_body", ArmL = "pip_arm", ArmR = "pip_arm",
	LegL = "pip_leg", LegR = "pip_leg",
}

local function view(extra: any?): any
	local v: any = { crates = { "frame_small" }, stars = 0, pizzeria = false, bots = {}, inventory = {} }
	for k, x in extra or {} do
		v[k] = x
	end
	return v
end

return {
	["eleven goals in the spec order with the R28 events"] = function()
		local G = load()
		local events = {}
		for i, goal in G.GOALS do
			check.truthy(goal.id and goal.text and goal.event and goal.target, "goal " .. i .. " is complete")
			table.insert(events, goal.event)
		end
		check.eq(events, {
			"crate_opened", "installed", "slots_filled", "powered_on", "deployed", "bought",
			"stars", "pizzeria_opened", "deployed", "wanderer_reset", "set_complete",
		})
	end,

	["advance: the right event moves one step, a wrong one does nothing"] = function()
		local G = load()
		check.eq(G.advance(1, "crate_opened"), 2)
		check.eq(G.advance(1, "installed"), 1)
		check.eq(G.advance(3, "slots_filled"), 4)
		check.eq(G.advance(3, "powered_on"), 3)
		check.eq(G.advance(5, "deployed"), 6)
	end,

	["advance: stays at the end after the last goal"] = function()
		local G = load()
		local done = #G.GOALS + 1
		check.eq(G.advance(#G.GOALS, "set_complete"), done)
		check.eq(G.advance(done, "set_complete"), done)
		check.eq(G.advance(done, "crate_opened"), done)
		check.eq(G.advance(999, "crate_opened"), done, "a corrupt index clamps to the end")
	end,

	["check: goal conditions beyond the event name"] = function()
		local G = load()
		check.eq(G.check(1, "crate_opened", nil, view()), false, "crates still waiting")
		check.eq(G.check(1, "crate_opened", nil, view({ crates = {} })), true)
		check.eq(G.check(2, "installed", "Core", view()), false)
		check.eq(G.check(2, "installed", "Frame", view()), true)
		check.eq(G.check(5, "deployed", "Stage1", view()), false, "goal 5 wants a pad")
		check.eq(G.check(5, "deployed", "Pad3", view()), true)
		check.eq(G.check(5, "deployed", nil, view()), false)
		check.eq(G.check(6, "bought", "core_ember", view()), false, "not a costume piece")
		check.eq(G.check(6, "bought", "pip_head", view()), true)
		check.eq(G.check(6, "bought", "prop_cane", view()), false, "a prop is not a costume piece")
		check.eq(G.check(6, "bought", "pip_arm", view()), true)
		check.eq(G.check(7, "stars", 0, view()), false)
		check.eq(G.check(7, "stars", 1, view()), true)
		check.eq(G.check(7, "stars", "1", view()), false)
		check.eq(G.check(9, "deployed", "Pad1", view()), false, "goal 9 wants the stage")
		check.eq(G.check(9, "deployed", "Stage2", view()), true)
		check.eq(G.check(8, "stars", 1, view()), false, "wrong event")
		check.eq(G.check(99, "stars", 1, view()), false, "past the end")
	end,

	["satisfied: state a returning player already has"] = function()
		local G = load()
		check.eq(G.satisfied(1, view()), false)
		check.eq(G.satisfied(1, view({ crates = {} })), true)
		check.eq(G.satisfied(2, view({ bots = { bot({ Frame = "frame_small" }, "Stand", false) } })), true)
		check.eq(G.satisfied(3, view({ bots = { bot({ Frame = "frame_small" }, "Stand", false) } })), false)
		check.eq(G.satisfied(3, view({ bots = { bot(FULL, "Stand", false) } })), true)
		check.eq(G.satisfied(4, view({ bots = { bot(FULL, "Stand", false) } })), false)
		check.eq(G.satisfied(4, view({ bots = { bot(FULL, "Stand", true) } })), true)
		check.eq(G.satisfied(5, view({ bots = { bot(FULL, "Stand", true) } })), false)
		check.eq(G.satisfied(5, view({ bots = { bot(FULL, "Pad2", true) } })), true)
		check.eq(G.satisfied(6, view({ inventory = { scrap_head = 1 } })), false, "starter scrap is not a purchase")
		check.eq(G.satisfied(6, view({ inventory = { pip_head = 1 } })), true)
		check.eq(G.satisfied(6, view({ inventory = { prop_cane = 1 } })), false, "a prop alone does not count")
		check.eq(G.satisfied(6, view({ crates = { "pip_head" } })), true, "an unopened crate counts as bought")
		check.eq(G.satisfied(7, view({ stars = 1 })), true)
		check.eq(G.satisfied(8, view({ pizzeria = true })), true)
		check.eq(G.satisfied(9, view({ bots = { bot(FULL, "Pad1", true) } })), false)
		check.eq(G.satisfied(9, view({ bots = { bot(FULL, "Stage1", true) } })), true)
		check.eq(G.satisfied(10, view({ stars = 5, pizzeria = true })), false, "needs a night event")
		check.eq(G.satisfied(11, view({ bots = { bot(FULL, "Stand", true) } })), false, "no set bonus")
		check.eq(G.satisfied(11, view({ bots = { bot(PIP, "Stand", true) } })), true)
		check.eq(G.satisfied(11, view({ bots = { bot(PIP, "Stand", false) } })), false, "set bonus needs power")
	end,

	["catchUp: a returning player skips what they already have, never past a night goal"] = function()
		local G = load()
		-- Goal 7 with a star already earned, pizzeria already open, a bot on stage.
		local v = view({ crates = {}, stars = 2, pizzeria = true, bots = { bot(PIP, "Stage1", true) } })
		check.eq(G.catchUp(7, v), 10, "stops at goal 10: the wanderer reset needs a night")
		check.eq(G.catchUp(1, view()), 1, "a new player starts at the beginning")
		check.eq(G.catchUp(1, view({ crates = {} })), 2, "goal 2 needs a frame on a bot")
		check.eq(G.catchUp(1, view({ crates = {}, bots = { bot(PIP, "Stage1", true) }, stars = 1, pizzeria = true })), 10)
		check.eq(G.catchUp(12, view()), 12)
		check.eq(G.catchUp(0, view()), 1, "index below 1 clamps up")
	end,

	["describe: index, text and beam target; the end has no target"] = function()
		local G = load()
		local d = G.describe(1)
		check.eq(d.index, 1)
		check.eq(d.target, "DeliveryZone")
		check.truthy(#d.text > 0)
		local last = G.describe(#G.GOALS + 1)
		check.eq(last.target, "")
		check.truthy(#last.text > 0)
	end,
}
