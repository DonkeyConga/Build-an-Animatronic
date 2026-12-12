--!strict
-- Where to put the bot on the build stand: 4 display pads and 3 stage spots. Taken spots show the
-- bot's name; stage spots stay grey until the pizzeria is open.
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Toasts = require(script.Parent.Toasts)
local Widgets = require(script.Parent.Widgets)

local DeployPicker = {}

local u = Theme.u

local grid: ScrollingFrame
local status: TextLabel
local isOpen = false
local pending = false
local built: { Frame } = {}
local lastSignature = ""

local function pick(spot: string)
	if pending then
		return
	end
	pending = true
	task.spawn(function()
		local result = State.invoke("Deploy", spot)
		pending = false
		if result.ok then
			Modals.close()
		elseif result.reason then
			Toasts.push(result.reason)
		end
	end)
end

local function refresh()
	local snapshot = State.get()
	if snapshot == nil or not isOpen then
		return
	end
	local signature = Logic.deploySignature(snapshot)
	if signature == lastSignature then
		return -- same bots and pizzeria: keep the buttons (and any tap in progress)
	end
	lastSignature = signature
	for _, frame in built do
		frame:Destroy()
	end
	table.clear(built)
	local bot = Logic.standBot(snapshot)
	status.Text = if bot then "Sending " .. bot.name .. " to..." else "Put a bot on the build stand first."
	for index, option in Logic.deployOptions(snapshot) do
		local frame = Widgets.card(grid, if option.free then Theme.NAVY_RAISED else Theme.NAVY_LIGHT)
		frame.Name = option.spot
		frame.LayoutOrder = index
		Widgets.padding(frame, 1)
		Widgets.list(frame, 0.5)
		Widgets.label(frame, { text = option.label, size = 22, heading = true, color = if option.free then Theme.TEXT else Theme.LOCKED, name = "Label", order = 1 })
		Widgets.label(frame, { text = option.note or (if option.free then "Free" else ""), size = 16, color = if option.free then Theme.GOOD else Theme.TEXT_DIM, name = "Note", order = 2 })
		local go = Widgets.button(frame, { text = "Deploy here", onClick = function()
			pick(option.spot)
		end, size = 18, order = 3 })
		go.setEnabled(option.free and bot ~= nil)
		table.insert(built, frame)
	end
end

function DeployPicker.start(layer: Instance)
	local modal = Widgets.modal(layer, "Deploy your bot", 100, 62, Modals.close)
	local body = modal.body
	Widgets.list(body, 1)
	status = Widgets.label(body, { text = "", size = 20, bold = true, name = "Status", order = 1 })
	grid = Instance.new("ScrollingFrame")
	grid.Name = "Spots"
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollBarThickness = 6
	grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
	grid.CanvasSize = UDim2.new()
	grid.Size = UDim2.new(1, 0, 1, -u(5))
	grid.LayoutOrder = 2
	grid.Parent = body
	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(u(21), u(18))
	layout.CellPadding = UDim2.fromOffset(u(1), u(1))
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	State.changed:Connect(refresh)
	Modals.register("Deploy", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function()
			isOpen = true
			lastSignature = ""
			refresh()
		end,
		onClose = function()
			isOpen = false
		end,
	})
end

return DeployPicker
