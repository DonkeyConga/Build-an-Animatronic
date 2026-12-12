--!strict
-- THE server entry point: create remotes, require services, init all, start all, then
-- handle players. DataService hooks BindToClose itself; Main owns the PlayerRemoving teardown.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)
local DataService = require(script.Parent.Data.DataService)
local ProfileSchema = require(script.Parent.Data.ProfileSchema)
local PartVisuals = require(script.Parent.Visuals.PartVisuals)

Net.server()
PartVisuals.init()

local Services = script.Parent.Services
local PlotService = require(Services.PlotService)
local GoalService = require(Services.GoalService)
local ShopService = require(Services.ShopService)
local DeliveryService = require(Services.DeliveryService)
local CarryService = require(Services.CarryService)
local BotService = require(Services.BotService)
local BuildService = require(Services.BuildService)
local EconomyService = require(Services.EconomyService)
local NightService = require(Services.NightService)
local VisitService = require(Services.VisitService)
local ordered: { { init: () -> (), start: () -> () } } = {
	PlotService,
	GoalService,
	ShopService,
	DeliveryService,
	CarryService,
	BotService,
	BuildService,
	EconomyService,
	NightService,
	VisitService,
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
	if not spawn:IsA("BasePart") then
		return
	end
	-- CharacterAdded can fire before the character is parented; wait (bounded) for it to reach the
	-- world. A character that never arrives (destroyed or replaced) is skipped after the wait.
	task.defer(function()
		local deadline = os.clock() + 5
		while character.Parent == nil and os.clock() < deadline do
			task.wait()
		end
		if character.Parent == nil then
			return
		end
		local root = character:WaitForChild("HumanoidRootPart", 5)
		if root == nil or not character:IsDescendantOf(workspace) then
			return
		end
		character:PivotTo(spawn.CFrame + Vector3.new(0, 4, 0))
	end)
end

local function onPlayerAdded(player: Player)
	local profile = DataService.load(player)
	if player.Parent == nil then
		return
	end
	-- Studio test mode: a Studio session that never saves (e.g. an unpublished place) starts with
	-- test cash and every star, so every part and model can be tried at once. Live games and
	-- Studio sessions that save are untouched.
	if RunService:IsStudio() and not DataService.isSaving(player) then
		ProfileSchema.applyTestKit(profile)
		print(`[Studio test mode] {player.Name}: progress isn't saved, so you start with ${profile.cash} and every star.`)
	end
	local handle = PlotService.assign(player) -- nil only if all plots are taken (cannot happen at MaxPlayers 6)
	if handle then
		-- Each step is isolated (R35 style): one failure warns with a traceback and never skips the rest.
		local function step(name: string, fn: () -> ())
			xpcall(fn, function(err: any)
				warn(`[Main] join step {name} failed for {player.Name}: {tostring(err)}\n{debug.traceback()}`)
			end)
		end
		step("updateSign", function()
			PlotService.updateSign(player, profile.stars, #profile.bots)
		end)
		step("CarryService.watch", function()
			CarryService.watch(player)
		end)
		step("DeliveryService.load", function()
			DeliveryService.load(player) -- a visible crate for every profile.crates entry
		end)
		step("BotService.spawnAll", function()
			BotService.spawnAll(player) -- every saved bot at its stand or spot
		end)
		step("EconomyService.join", function()
			EconomyService.join(player) -- offline pay, Barrier, stars and goals caught up, first State
		end)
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

-- One ordered teardown (R23/R23a). DataService.release runs every onRelease hook (carried part,
-- undelivered crates, bot models) synchronously before it yields, then saves in its own
-- thread; the plot is freed last so a new owner never inherits the old owner's crates or bots.
Players.PlayerRemoving:Connect(function(player)
	task.spawn(DataService.release, player)
	PlotService.release(player)
end)
