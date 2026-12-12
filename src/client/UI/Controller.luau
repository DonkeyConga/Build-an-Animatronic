--!strict
-- Builds the one ScreenGui, applies the UIScale and starts every screen. Opening prompts reach the
-- screens through Hooks.openUI.
local Players = game:GetService("Players")

local Hooks = require(script.Parent.Parent.Hooks)

local Away = require(script.Parent.Away)
local DeployPicker = require(script.Parent.DeployPicker)
local EyeColor = require(script.Parent.EyeColor)
local FuseBox = require(script.Parent.FuseBox)
local Goals = require(script.Parent.Goals)
local Hud = require(script.Parent.Hud)
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local Rename = require(script.Parent.Rename)
local Shelf = require(script.Parent.Shelf)
local Shop = require(script.Parent.Shop)
local State = require(script.Parent.State)
local Toasts = require(script.Parent.Toasts)

local Controller = {}

function Controller.start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "AnimatronicUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.DisplayOrder = 5
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	-- One UIScale for everything: the root is enlarged by 1/scale so it still fills the screen.
	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = root
	local function resize()
		local size = gui.AbsoluteSize
		local factor = Logic.uiScale(size.X, size.Y)
		scale.Scale = factor
		root.Size = UDim2.fromScale(1 / factor, 1 / factor)
	end
	resize()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)

	State.start()
	Toasts.start(root)
	Hud.start(root)
	Goals.start(root)
	Shop.start(root)
	Shelf.start(root)
	DeployPicker.start(root)
	EyeColor.start(root)
	Rename.start(root)
	FuseBox.start(root)
	Away.start(root)
	Modals.start()

	Hooks.openUI.Event:Connect(function(screen: string, prompt: Instance)
		Modals.open(screen, prompt)
	end)
end

return Controller
