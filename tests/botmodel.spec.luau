--!strict
-- Smoke test: builds a starter bot (stand-ins only, no model pack) and checks the rig.
local loader = require("./loader")
local check = require("./check")

local BotModel = loader.load("src/server/Visuals/BotModel.luau")
local PartCatalog = loader.load("src/shared/PartCatalog.luau")
local Config = loader.load("src/shared/Config.luau")

local function starterBot(): any
	local parts = {
		Frame = "frame_small", Core = "core_pocket", Motor = "motor_small", Eyes = "eyes_bulb",
		Head = "scrap_head", Body = "scrap_body", ArmL = "scrap_arm", ArmR = "scrap_arm",
		LegL = "scrap_leg", LegR = "scrap_leg",
	}
	return { id = "bot1", name = "Rusty", parts = parts, eyeColor = 4, spot = "Stand", plugged = false, powered = false, glitched = false }
end

local function motors(model: any): { [string]: any }
	local out = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			out[d.Name] = d
		end
	end
	return out
end

return {
	["starter kit parts all exist"] = function()
		for _, id in PartCatalog.STARTER_KIT do
			check.truthy(PartCatalog.get(id) ~= nil, id)
		end
	end,
	["builds the rig hierarchy"] = function()
		local model = BotModel.build(starterBot())
		check.truthy(model:IsA("Model"), "model")
		local root = model:FindFirstChild("Root")
		local torso = model:FindFirstChild("Torso")
		check.truthy(root ~= nil and root.Anchored == true, "Root anchored")
		check.truthy(torso ~= nil and torso.Anchored == false, "Torso free")
		check.truthy(model.PrimaryPart == root, "PrimaryPart is Root")
		local m = motors(model)
		check.truthy(m.RootJoint ~= nil and m.RootJoint.Part0 == root and m.RootJoint.Part1 == torso, "RootJoint")
		for _, pair in { { "Neck", "HeadPivot" }, { "ShoulderL", "ArmL" }, { "ShoulderR", "ArmR" }, { "HipL", "LegL" }, { "HipR", "LegR" } } do
			local motor = m[pair[1]]
			check.truthy(motor ~= nil, pair[1] .. " motor")
			check.truthy(motor.Part0 == torso, pair[1] .. " Part0")
			check.truthy(motor.Part1 == model:FindFirstChild(pair[2]), pair[1] .. " Part1")
		end
	end,
	["sets the bot attributes"] = function()
		local model = BotModel.build(starterBot())
		check.eq(model:GetAttribute("BotId"), "bot1")
		check.eq(model:GetAttribute("OwnerUserId"), 0)
		check.truthy(model:GetAttribute("Showpower") > 0, "Showpower")
		check.eq(model:GetAttribute("Powered"), false)
		check.eq(model:GetAttribute("Wandering"), false)
		check.eq(model:GetAttribute("Glitched"), false)
		check.eq(model:GetAttribute("Performing"), false)
	end,
	["welds every visual part, massless and non-colliding"] = function()
		local model = BotModel.build(starterBot())
		local visuals = 0
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("Slot") ~= nil then
				visuals += 1
				check.truthy(d.Anchored == false and d.Massless == true and d.CanCollide == false, d.Name)
				check.truthy(d:FindFirstChildOfClass("WeldConstraint") ~= nil, d.Name .. " weld")
			end
		end
		check.truthy(visuals > 20, "starter bot has many parts")
	end,
	["builds two eye parts that setEyeColor recolors"] = function()
		local model = BotModel.build(starterBot())
		local eyes = {}
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("EyeGlow") then
				table.insert(eyes, d)
			end
		end
		check.eq(#eyes, 2)
		BotModel.setEyeColor(model, { 255, 80, 80 })
		for _, e in eyes do
			check.eq(math.floor(e.Color.R * 255 + 0.5), 255)
			check.eq(math.floor(e.Color.G * 255 + 0.5), 80)
		end
		check.truthy(Config.EYE_COLORS[4] ~= nil, "palette")
	end,
	["nameplate shows and updates name, SP and rate"] = function()
		local model = BotModel.build(starterBot())
		local gui = model:FindFirstChild("Nameplate")
		check.truthy(gui ~= nil, "nameplate")
		check.eq(gui:FindFirstChild("NameLabel").Text, "Rusty")
		BotModel.setNameplate(model, "Sparky", 12, 216.4)
		check.eq(gui:FindFirstChild("NameLabel").Text, "Sparky")
		check.eq(gui:FindFirstChild("StatsLabel").Text, "12 SP  |  $216/min")
	end,
	["a bot with no parts is just the rig"] = function()
		local bot = starterBot()
		bot.parts = {}
		local model = BotModel.build(bot)
		check.truthy(model:FindFirstChild("Torso") ~= nil and model:FindFirstChild("Nameplate") ~= nil, "bare rig")
	end,
	["character costume and prop build as stand-ins"] = function()
		local bot = starterBot()
		bot.parts = {
			Frame = "frame_giant", Core = "core_titan", Motor = "motor_giant", Eyes = "eyes_spot", Voice = "voice_stadium",
			Head = "bruno_head", Body = "bruno_body", ArmL = "bruno_arm", ArmR = "bruno_arm",
			LegL = "bruno_leg", LegR = "bruno_leg", Prop = "prop_tuba",
		}
		local model = BotModel.build(bot)
		check.eq(model:GetAttribute("FrameSize"), "Giant")
		check.truthy(model:FindFirstChild("Tube", true) ~= nil, "tuba")
	end,
	["an imported mesh is fitted to its slot and a missing one falls back"] = function()
		local roblox = require("@lune/roblox")
		local pack = roblox.Instance.new("Model")
		pack.Name = "AnimatronicParts"
		local mesh = roblox.Instance.new("MeshPart")
		mesh.Name = "Head_Pip"
		mesh.Size = roblox.Vector3.new(1, 1, 1)
		mesh.Parent = pack
		local storage = roblox.Instance.new("Folder")
		pack.Parent = storage
		loader.setService("ServerStorage", storage)
		local PartVisuals = loader.load("src/server/Visuals/PartVisuals.luau")
		check.truthy(PartVisuals.hasMesh("pip_head", "Head"), "pip head found")
		check.truthy(not PartVisuals.hasMesh("pip_body", "Body"), "pip body missing")
		local head = PartVisuals.build("pip_head", "Head", "Small")
		local fitted = head:FindFirstChild("Mesh")
		check.truthy(fitted ~= nil, "mesh used")
		check.truthy(math.abs(fitted.Size.X - 1.8) < 1e-4, "fits 1.8 box, got " .. tostring(fitted.Size))
		check.truthy(math.abs(fitted.CFrame.Position.Y - 0.9) < 1e-4, "sits above the neck")
		local body = PartVisuals.build("pip_body", "Body", "Small")
		check.truthy(body:FindFirstChild("Torso") ~= nil, "stand-in body")
		loader.setService("ServerStorage", nil)
	end,
}
