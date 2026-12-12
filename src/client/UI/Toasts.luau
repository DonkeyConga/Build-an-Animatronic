--!strict
-- Stacked messages, at most three visible, each gone after ~3 s. Server Toast events and the
-- refusal reasons the UI gets back from remotes both land here.
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Logic = require(script.Parent.Logic)
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)
local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Toasts = {}

local queue = Logic.newToastQueue()
local container: Frame? = nil
local frames: { [number]: Frame } = {}

local function show(id: number, text: string)
	local holder = container
	if holder == nil then
		return
	end
	local card = Widgets.card(holder, Theme.NAVY)
	card.Name = "Toast" .. id
	card.LayoutOrder = id
	card.Size = UDim2.new(1, 0, 0, Theme.u(6))
	local stroke = Widgets.stroke(card, Theme.YELLOW, 2)
	Theme.bindAccent(stroke, "Color")
	local label = Widgets.label(card, { text = text, size = 18, bold = true, align = Enum.TextXAlignment.Center, wrap = true })
	label.Size = UDim2.fromScale(1, 1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, Theme.u(2))
	pad.PaddingRight = UDim.new(0, Theme.u(2))
	pad.Parent = label
	card.BackgroundTransparency = 1
	TweenService:Create(card, Theme.POP, { BackgroundTransparency = 0.05 }):Play()
	frames[id] = card
end

local function hide(id: number)
	local card = frames[id]
	frames[id] = nil
	if card then
		TweenService:Create(card, Theme.FAST, { BackgroundTransparency = 1 }):Play()
		task.delay(0.15, function()
			card:Destroy()
		end)
	end
end

-- Call after start().
function Toasts.push(text: string)
	if type(text) ~= "string" or text == "" then
		return
	end
	local ids = Logic.toastPush(queue, text, os.clock())
	for _, id in ids do
		for _, entry in queue.visible do
			if entry.id == id then
				show(id, entry.text)
			end
		end
	end
end

function Toasts.start(layer: Instance)
	local holder = Instance.new("Frame")
	holder.Name = "Toasts"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 1)
	holder.Position = UDim2.new(0.5, 0, 1, -Theme.u(14))
	holder.Size = UDim2.new(0, Theme.u(45), 0, Theme.u(22))
	holder.ZIndex = 50
	holder.Parent = layer
	local layout = Widgets.list(holder, 1)
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	container = holder

	Net.ev("Toast").OnClientEvent:Connect(function(text: unknown)
		if type(text) == "string" then
			Toasts.push(text)
		end
	end)

	local sinceCheck = 0
	RunService.Heartbeat:Connect(function(dt: number)
		sinceCheck += dt
		if sinceCheck < 0.25 or #queue.visible == 0 then
			return
		end
		sinceCheck = 0
		local gone, promoted = Logic.toastExpire(queue, os.clock())
		for _, id in gone do
			hide(id)
		end
		for _, id in promoted do
			for _, entry in queue.visible do
				if entry.id == id then
					show(id, entry.text)
				end
			end
		end
	end)
end

return Toasts
