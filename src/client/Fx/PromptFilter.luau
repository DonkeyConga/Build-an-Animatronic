--!strict
-- Shows OwnerOnly prompts to the plot owner and VisitorOnly prompts to everyone else (never on
-- an unowned plot), and forwards prompts with an OpenUI attribute to the UI through Hooks.openUI.
-- Cosmetic only: servers re-check ownership on every Triggered. Services never write Enabled on
-- tagged prompts; they set the boolean attribute Active (nil = true) and this module combines it
-- with the ownership rule.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Hooks = require(script.Parent.Parent.Hooks)

local PromptFilter = {}

local connections: { [Instance]: { RBXScriptConnection } } = {}

local function plotOf(instance: Instance): Model?
	local current: Instance? = instance
	while current do
		if current:IsA("Model") and current:GetAttribute("PlotIndex") ~= nil then
			return current
		end
		current = current.Parent
	end
	return nil
end

local function isOwner(plot: Model?): boolean
	return plot ~= nil and plot:GetAttribute("OwnerUserId") == Players.LocalPlayer.UserId
end

local function detach(prompt: Instance)
	local list = connections[prompt]
	if not list then
		return
	end
	connections[prompt] = nil
	for _, connection in list do
		connection:Disconnect()
	end
end

-- Idempotent: a prompt carrying both tags, or tagged again, is attached once.
local function attach(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") or connections[prompt] then
		return
	end
	local plot = plotOf(prompt)
	local function refresh()
		local ownerOnly = CollectionService:HasTag(prompt, "OwnerOnly")
		local ownerRule: boolean
		if ownerOnly then
			ownerRule = isOwner(plot)
		else
			ownerRule = not isOwner(plot) and (plot == nil or plot:GetAttribute("OwnerUserId") ~= 0)
		end
		prompt.Enabled = prompt:GetAttribute("Active") ~= false and ownerRule
	end
	refresh()
	local list: { RBXScriptConnection } = {}
	connections[prompt] = list
	if plot then
		table.insert(list, plot:GetAttributeChangedSignal("OwnerUserId"):Connect(refresh))
	end
	table.insert(list, prompt:GetAttributeChangedSignal("Active"):Connect(refresh))
	table.insert(list, prompt.Destroying:Connect(function()
		detach(prompt)
	end))
end

-- Only detach when neither tag remains.
local function onUntagged(prompt: Instance)
	if not CollectionService:HasTag(prompt, "OwnerOnly") and not CollectionService:HasTag(prompt, "VisitorOnly") then
		detach(prompt)
	end
end

local function watch(tag: string)
	for _, prompt in CollectionService:GetTagged(tag) do
		attach(prompt)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(attach)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(onUntagged)
end

function PromptFilter.start()
	watch("OwnerOnly")
	watch("VisitorOnly")
	game:GetService("ProximityPromptService").PromptTriggered:Connect(function(prompt, _player)
		local screen = prompt:GetAttribute("OpenUI")
		if type(screen) == "string" then
			Hooks.openUI:Fire(screen, prompt)
		end
	end)
end

return PromptFilter
