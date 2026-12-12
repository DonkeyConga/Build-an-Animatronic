--!strict
-- Assigns each player one of the six plots in Workspace.Map.Plots, marks it with OwnerUserId
-- and keeps the plot sign up to date.
local Workspace = game:GetService("Workspace")
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

export type PlotHandle = {
	index: number,
	model: Model,
	owner: Player,
	marker: (name: string) -> Instance, -- asserts the marker exists
	findMarker: (name: string) -> Instance?, -- nil when the marker is missing
}

local PlotService = {}

local PLOT_COUNT = Config.PLOT_COUNT
local FREE_TEXT = "For rent"

local plots: { Model } = {}
local byPlayer: { [Player]: PlotHandle } = {}
local byIndex: { [number]: PlotHandle } = {}
local releaseListeners: { (PlotHandle) -> () } = {}

local function findPlots()
	plots = {}
	local map = Workspace:FindFirstChild("Map")
	local folder = map and map:FindFirstChild("Plots")
	if not folder then
		warn("PlotService: Workspace.Map.Plots is missing")
		return
	end
	for _, child in folder:GetChildren() do
		local index = child:GetAttribute("PlotIndex")
		if child:IsA("Model") and type(index) == "number" and index >= 1 and index <= PLOT_COUNT then
			plots[index] = child
		end
	end
end

local function signLabel(model: Model): TextLabel?
	local sign = model:FindFirstChild("Sign")
	local gui = sign and sign:FindFirstChild("OwnerLabel")
	local label = gui and gui:FindFirstChild("Label")
	if label and label:IsA("TextLabel") then
		return label
	end
	return nil
end

local function setSign(model: Model, text: string)
	local label = signLabel(model)
	if label then
		label.Text = text
	end
end

function PlotService.init()
	findPlots()
	for _, model in plots do
		model:SetAttribute("OwnerUserId", 0)
		setSign(model, FREE_TEXT)
	end
end

function PlotService.start() end

-- Gives the player the lowest free plot. Returns nil (never errors) if every plot is taken,
-- which cannot happen with MaxPlayers = 6; callers must tolerate nil.
function PlotService.assign(player: Player): PlotHandle?
	local existing = byPlayer[player]
	if existing then
		return existing
	end
	for index = 1, PLOT_COUNT do
		local model = plots[index]
		if model and not byIndex[index] then
			local handle: PlotHandle = {
				index = index,
				model = model,
				owner = player,
				marker = function(name: string): Instance
					local found = model:FindFirstChild(name, true)
					assert(found, "plot " .. index .. " has no marker " .. name)
					return found
				end,
				findMarker = function(name: string): Instance?
					return model:FindFirstChild(name, true)
				end,
			}
			byPlayer[player] = handle
			byIndex[index] = handle
			model:SetAttribute("OwnerUserId", player.UserId)
			PlotService.updateSign(player, 0, 0)
			return handle
		end
	end
	warn("PlotService: no free plot for " .. player.Name)
	return nil
end

-- Every plot model, owned or not (copy; index order).
function PlotService.allPlots(): { Model }
	local out: { Model } = {}
	for index = 1, PLOT_COUNT do
		local model = plots[index]
		if model then
			table.insert(out, model)
		end
	end
	return out
end

function PlotService.get(player: Player): PlotHandle?
	return byPlayer[player]
end

-- Listeners run synchronously after a plot is freed, so a service can reset the plot's world
-- state (the pizzeria Barrier) for the next owner. They must not yield.
function PlotService.onRelease(fn: (PlotHandle) -> ())
	table.insert(releaseListeners, fn)
end

function PlotService.release(player: Player)
	local handle = byPlayer[player]
	if not handle then
		return
	end
	byPlayer[player] = nil
	byIndex[handle.index] = nil
	handle.model:SetAttribute("OwnerUserId", 0)
	setSign(handle.model, FREE_TEXT)
	for _, fn in releaseListeners do
		xpcall(fn, function(err: any)
			warn("[PlotService] release listener failed: " .. tostring(err))
		end, handle)
	end
end

-- The plot model an instance sits in (walks up to the Model carrying PlotIndex), or nil.
local function plotModelOf(instance: Instance): Model?
	local current: Instance? = instance
	while current do
		if current:IsA("Model") and current:GetAttribute("PlotIndex") ~= nil then
			return current
		end
		current = current.Parent
	end
	return nil
end

-- The player who currently owns the plot containing `instance`; nil for unowned plots or
-- instances outside every plot. Server-side truth: use it in every handler, never trust the client.
function PlotService.ownerOf(instance: Instance): Player?
	local model = plotModelOf(instance)
	if model == nil then
		return nil
	end
	local userId = model:GetAttribute("OwnerUserId")
	if type(userId) ~= "number" or userId == 0 then
		return nil
	end
	for player in byPlayer do
		if player.UserId == userId then
			return player
		end
	end
	return nil
end

function PlotService.owns(player: Player, instance: Instance): boolean
	return PlotService.ownerOf(instance) == player
end

-- Spec 5.1: the sign shows the owner, stars and bot count.
function PlotService.updateSign(player: Player, stars: number, botCount: number)
	local handle = byPlayer[player]
	if not handle then
		return
	end
	local noun = if botCount == 1 then "bot" else "bots"
	setSign(handle.model, `{player.DisplayName}'s Pizzeria · ★{stars} · {botCount} {noun}`)
end

return PlotService
