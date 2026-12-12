--!strict
-- Eye colour picker: 12 swatches. The ring marks the stand bot's colour from the snapshot; a pick
-- shows at once and is replaced by the server's value at the next State push.
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)

local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Toasts = require(script.Parent.Toasts)
local Widgets = require(script.Parent.Widgets)

local EyeColor = {}

local u = Theme.u

local picked: { [string]: number } = {} -- bot id -> optimistic pick, dropped at the next State push
local rings: { UIStroke } = {}
local dots: { Frame } = {}
local status: TextLabel
local pending = false

local function standBot(): Logic.BotInfo?
	local snapshot = State.get()
	return if snapshot then Logic.standBot(snapshot) else nil
end

local function paintRings()
	local bot = standBot()
	local current = if bot then (picked[bot.id] or bot.eyeColor) else nil
	for index, ring in rings do
		ring.Enabled = index == current
		dots[index].Visible = index == current
	end
end

local function pick(index: number)
	if pending then
		return
	end
	local bot = standBot()
	if bot == nil then
		Toasts.push("Put a bot on the build stand first")
		return
	end
	local id = bot.id
	pending = true
	task.spawn(function()
		local result = State.invoke("SetEyeColor", index)
		pending = false
		if result.ok then
			picked[id] = index
			status.Text = "Eyes updated"
			status.TextColor3 = Theme.GOOD
			paintRings()
		elseif result.reason then
			status.Text = result.reason
			status.TextColor3 = Theme.RED
		end
	end)
end

function EyeColor.start(layer: Instance)
	local modal = Widgets.modal(layer, "Eye color", 70, 48, Modals.close)
	local body = modal.body
	Widgets.list(body, 1)
	status = Widgets.label(body, { text = "", size = 18, bold = true, name = "Status", order = 1 })

	local grid = Instance.new("Frame")
	grid.Name = "Swatches"
	grid.BackgroundTransparency = 1
	grid.LayoutOrder = 2
	grid.Size = UDim2.new(1, 0, 1, -u(4))
	grid.Parent = body
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(u(8), u(8))
	layout.CellPadding = UDim2.fromOffset(u(1.5), u(1.5))
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	for index, rgb in Config.EYE_COLORS do
		local swatch = Instance.new("TextButton")
		swatch.Name = "Swatch" .. index
		swatch.Text = ""
		swatch.AutoButtonColor = false
		swatch.BorderSizePixel = 0
		swatch.BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
		swatch.LayoutOrder = index
		swatch.Parent = grid
		Widgets.corner(swatch, UDim.new(0.5, 0))
		local ring = Widgets.stroke(swatch, Theme.YELLOW, 5)
		Theme.bindAccent(ring, "Color")
		ring.Enabled = false
		rings[index] = ring
		-- A dark dot inside the selected swatch, so the mark also shows on the white one.
		local dot = Instance.new("Frame")
		dot.Name = "Selected"
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(0.5, 0.5)
		dot.Size = UDim2.fromScale(0.28, 0.28)
		dot.BackgroundColor3 = Theme.NAVY
		dot.BorderSizePixel = 0
		dot.Visible = false
		dot.Parent = swatch
		Widgets.corner(dot, UDim.new(0.5, 0))
		dots[index] = dot
		swatch.Activated:Connect(function()
			pick(index)
		end)
	end

	State.changed:Connect(function()
		table.clear(picked) -- the server's colour is authoritative again
		if modal.overlay.Visible then
			paintRings()
		end
	end)
	Modals.register("EyeColor", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function()
			status.Text = if standBot() then "Pick a color for your bot's eyes." else "Put a bot on the build stand first."
			status.TextColor3 = Theme.TEXT_DIM
			paintRings()
		end,
	})
end

return EyeColor
