--!strict
-- THE server entry point: create remotes, require services, init all, start all, then
-- handle players. DataService hooks PlayerRemoving and BindToClose itself, so Main only loads.
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local DataService = require(script.Parent.Data.DataService)
local PartVisuals = require(script.Parent.Visuals.PartVisuals)

Net.server()
PartVisuals.init()

local Services = script.Parent.Services
local PlotService = require(Services.PlotService)
local GoalService = require(Services.GoalService)
-- Tasks 10-13 add their services here, in this order:
-- ShopService, DeliveryService, CarryService, BuildService, BotService,
-- EconomyService, NightService, VisitService
local ordered: { { init: () -> (), start: () -> () } } = {
	PlotService,
	GoalService,
}

for _, service in ordered do
	service.init()
end
for _, service in ordered do
	task.spawn(service.start)
end

local function teleportToSpawn(player: Player, character: Model)
	local handle = PlotService.get(player)
	if not handle then
		return
	end
	local spawn = handle.marker("Spawn")
	if spawn:IsA("BasePart") then
		character:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
	end
end

local function onPlayerAdded(player: Player)
	local profile = DataService.load(player)
	if player.Parent == nil then
		return
	end
	local handle = PlotService.assign(player) -- nil only if all plots are taken (cannot happen at MaxPlayers 6)
	if handle then
		PlotService.updateSign(player, profile.stars, #profile.bots)
	end
	player.CharacterAdded:Connect(function(character)
		teleportToSpawn(player, character)
	end)
	if player.Character then
		teleportToSpawn(player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
	PlotService.release(player)
end)
