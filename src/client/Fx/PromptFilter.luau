--!strict
-- Shows OwnerOnly prompts to the plot owner and VisitorOnly prompts to everyone else, and
-- forwards prompts with an OpenUI attribute to the UI through Hooks.openUI.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Hooks = require(script.Parent.Parent.Hooks)

local PromptFilter = {}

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

local function attach(prompt: Instance)
	if not prompt:IsA("ProximityPrompt") then
		return
	end
	local plot = plotOf(prompt)
	local function refresh()
		local ownerOnly = CollectionService:HasTag(prompt, "OwnerOnly")
		prompt.Enabled = if ownerOnly then isOwner(plot) else not isOwner(plot)
	end
	refresh()
	if plot then
		plot:GetAttributeChangedSignal("OwnerUserId"):Connect(refresh)
	end
end

local function watch(tag: string)
	for _, prompt in CollectionService:GetTagged(tag) do
		attach(prompt)
	end
	CollectionService:GetInstanceAddedSignal(tag):Connect(attach)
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
