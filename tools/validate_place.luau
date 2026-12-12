--!strict
-- Usage: lune run tools/validate_place.luau dist/BuildAnAnimatronic.rbxlx
-- Deserializes the built place and asserts the structure the game relies on. Prints OK or exits 1.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local path = process.args[1] or "dist/BuildAnAnimatronic.rbxlx"
local game = roblox.deserializePlace(fs.readFile(path))

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local function find(root: any, dotted: string): any
	local node = root
	for part in string.gmatch(dotted, "[^%.]+") do
		node = node and node:FindFirstChild(part)
	end
	return node
end

-- Plots: every marker from the map (Task 5) on each of the six.
local PLOT_MARKERS = {
	"Spawn", "BuildStand", "Pad1", "Pad2", "Pad3", "Pad4", "Stage1", "Stage2", "Stage3",
	"DeliveryZone", "Shelf", "Computer", "FuseBox", "WallSocket", "Lever", "Barrier", "Sign",
	"Waypoints", "HallLights", "Audience", "StageLights",
}
local workspace = game:GetService("Workspace")
local plots = find(workspace, "Map.Plots")
check(plots ~= nil, "Workspace.Map.Plots missing")
if plots then
	check(#plots:GetChildren() == 6, `expected 6 plots, found {#plots:GetChildren()}`)
	for i = 1, 6 do
		local plot = plots:FindFirstChild("Plot" .. i)
		check(plot ~= nil, `Plot{i} missing`)
		if plot then
			check(plot:GetAttribute("PlotIndex") == i, `Plot{i} PlotIndex attribute`)
			for _, name in PLOT_MARKERS do
				check(plot:FindFirstChild(name) ~= nil, `Plot{i}.{name} missing`)
			end
			-- structure the services and client effects look up by name (recursive where the code is)
			local floors = plot:FindFirstChild("Floors")
			for _, name in { "PizzeriaFloor", "WorkshopFloor" } do
				check(floors ~= nil and floors:FindFirstChild(name) ~= nil, `Plot{i}.Floors.{name} missing`)
			end
			for n = 0, 3 do
				local socket = plot:FindFirstChild("StandSocket" .. n, true)
				check(socket ~= nil and socket:IsA("BasePart"), `Plot{i} StandSocket{n} missing`)
			end
			local barrier = plot:FindFirstChild("Barrier")
			if barrier then
				for _, name in { "BarrierSign", "BarrierGate", "BarrierFrontGate", "FrontSign" } do
					check(barrier:FindFirstChild(name) ~= nil, `Plot{i}.Barrier.{name} missing`)
				end
			end
			local sign = plot:FindFirstChild("Sign")
			local gui = sign and sign:FindFirstChild("OwnerLabel")
			check(gui ~= nil and gui:IsA("SurfaceGui"), `Plot{i}.Sign.OwnerLabel must be a SurfaceGui`)
			local label = gui and gui:FindFirstChild("Label")
			check(label ~= nil and label:IsA("TextLabel"), `Plot{i}.Sign.OwnerLabel.Label must be a TextLabel`)
			local waypoints = plot:FindFirstChild("Waypoints")
			check(waypoints ~= nil and #waypoints:GetChildren() == 8, `Plot{i}.Waypoints must hold 8 parts`)
			for _, name in { "HallLights", "Audience", "StageLights" } do
				local folder = plot:FindFirstChild(name)
				check(folder ~= nil and #folder:GetChildren() > 0, `Plot{i}.{name} must not be empty`)
			end
			local stand = plot:FindFirstChild("BuildStand")
			if stand then
				check(stand:FindFirstChild("StandPoint") ~= nil, `Plot{i}.BuildStand.StandPoint missing`)
				check(stand:FindFirstChild("CablePoint") ~= nil, `Plot{i}.BuildStand.CablePoint missing`)
			end
			for n = 1, 4 do
				local pad = plot:FindFirstChild("Pad" .. n)
				check(pad == nil or pad:FindFirstChild("SpotPoint") ~= nil, `Plot{i}.Pad{n}.SpotPoint missing`)
			end
			for n = 1, 3 do
				local st = plot:FindFirstChild("Stage" .. n)
				check(st == nil or st:FindFirstChild("SpotPoint") ~= nil, `Plot{i}.Stage{n}.SpotPoint missing`)
			end
		end
	end
end
check(find(workspace, "Map.Square") ~= nil, "Workspace.Map.Square missing")

-- Entry scripts.
local main = find(game, "ServerScriptService.Server.Main")
check(main ~= nil and main.ClassName == "Script", "ServerScriptService.Server.Main must be a Script")
local clientMain = find(game, "StarterPlayer.StarterPlayerScripts.Client.Main")
check(clientMain ~= nil and clientMain.ClassName == "LocalScript", "StarterPlayerScripts.Client.Main must be a LocalScript")
check(find(game, "ReplicatedStorage.Shared") ~= nil, "ReplicatedStorage.Shared missing")

-- Every script compiles.
local scripts = 0
for _, d in game:GetDescendants() do
	if d.ClassName == "Script" or d.ClassName == "LocalScript" or d.ClassName == "ModuleScript" then
		scripts += 1
		local ok, err = pcall(luau.compile, (d :: any).Source)
		check(ok, `{d:GetFullName()} does not compile: {tostring(err)}`)
	end
end
check(scripts > 0, "no scripts found")

-- Players.MaxPlayers: Rojo serialises it as MaxPlayersInternal. If a Rojo version ever drops
-- it, this is a manual Studio step (Game Settings > Players), reported rather than failed.
local players = game:GetService("Players")
local okMax, maxPlayers = pcall(function()
	return (players :: any).MaxPlayers
end)
if not okMax or maxPlayers == nil then
	okMax, maxPlayers = pcall(function()
		return (players :: any).MaxPlayersInternal
	end)
end
if okMax and maxPlayers == 6 then
	print("Players.MaxPlayers = 6")
elseif okMax and maxPlayers ~= nil then
	check(false, `Players.MaxPlayers is {maxPlayers}, expected 6`)
else
	print("NOTE: Players.MaxPlayers is not serialised; set it to 6 in Studio Game Settings (manual step)")
end

-- Engine settings the game depends on (client Fx cache their lookups at setup; the map is small).
local okStream, streaming = pcall(function()
	return (workspace :: any).StreamingEnabled
end)
if okStream and streaming == false then
	print("Workspace.StreamingEnabled = false")
elseif okStream and streaming ~= nil then
	check(false, `Workspace.StreamingEnabled is {streaming}, expected false`)
else
	print("NOTE: Workspace.StreamingEnabled is not serialised; turn it off in Studio (manual step)")
end
local okDestroy, destroyBehavior = pcall(function()
	return tostring((workspace :: any).PlayerCharacterDestroyBehavior)
end)
if okDestroy and string.find(destroyBehavior, "Enabled", 1, true) then
	print("Workspace.PlayerCharacterDestroyBehavior = Enabled")
else
	check(false, `Workspace.PlayerCharacterDestroyBehavior is {destroyBehavior}, expected Enabled`)
end

if failures > 0 then
	print(`{failures} validation failure(s)`)
	process.exit(1)
end
print(`OK ({scripts} scripts compiled)`)
