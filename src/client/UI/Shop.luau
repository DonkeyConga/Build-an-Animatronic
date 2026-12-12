--!strict
-- The part shop (Computer prompt): tabs by kind, a grid of cards per tab. Each card shows size
-- badge, Showpower, watts, price and a star lock. The server decides every purchase.
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Toasts = require(script.Parent.Toasts)
local Widgets = require(script.Parent.Widgets)

local Shop = {}

local u = Theme.u

type CardView = {
	def: Logic.PartDef,
	frame: Frame,
	buy: Widgets.Button,
	note: TextLabel,
	name: TextLabel,
}

local grids: { [string]: ScrollingFrame } = {}
local cards: { [string]: { CardView } } = {}
local currentKind = Logic.KINDS[1]
local cashLabel: TextLabel
local content: Frame
local pending = false
local isOpen = false

local function updateCard(view: CardView, snapshot: Logic.Snapshot)
	local state = Logic.cardState(view.def, snapshot.stars, snapshot.cash)
	view.buy.setText(state.buttonText)
	view.buy.setEnabled(state.canBuy and not pending)
	view.note.Text = state.note or ""
	view.note.TextColor3 = if state.locked then Theme.RED else Theme.TEXT_DIM
	view.name.TextColor3 = if state.locked then Theme.TEXT_DIM else Theme.TEXT
	view.frame.BackgroundTransparency = if state.locked then 0.5 else 0
end

local function refresh()
	local snapshot = State.get()
	if snapshot == nil or not isOpen then
		return
	end
	cashLabel.Text = "Cash " .. Logic.money(snapshot.cash)
	local visible: { CardView } = cards[currentKind] or ({} :: { CardView })
	for _, view in visible do
		updateCard(view, snapshot)
	end
end

local function buy(def: Logic.PartDef)
	if pending then
		return
	end
	pending = true
	refresh()
	task.spawn(function()
		local result = State.invoke("BuyPart", def.id)
		pending = false
		if not result.ok and result.reason then
			Toasts.push(result.reason)
		end
		refresh()
	end)
end

local function buildCard(grid: Instance, def: Logic.PartDef, order: number): CardView
	local frame = Widgets.card(grid)
	frame.Name = def.id
	frame.LayoutOrder = order
	Widgets.padding(frame, 1)
	Widgets.list(frame, 0.5)

	local name = Widgets.label(frame, { text = def.name, size = 20, heading = true, name = "Name", order = 1 })

	local meta = Instance.new("Frame")
	meta.Name = "Meta"
	meta.BackgroundTransparency = 1
	meta.Size = UDim2.new(1, 0, 0, u(3))
	meta.LayoutOrder = 2
	meta.Parent = frame
	Widgets.list(meta, 1, true)
	local badgeText = Logic.sizeBadge(def)
	if badgeText then
		Widgets.badge(meta, badgeText, Theme.TEXT_DIM)
	end
	local character = Logic.characterName(def)
	if character then
		Widgets.label(meta, { text = character, size = 16, bold = true, color = Theme.TEXT_DIM, name = "Character" }).Size = UDim2.new(0, u(14), 1, 0)
	end

	Widgets.label(frame, { text = Logic.statLine(def), size = 16, color = Theme.TEXT, name = "Stats", order = 3 })
	local note = Widgets.label(frame, { text = "", size = 14, color = Theme.TEXT_DIM, name = "Note", order = 4 })
	local button = Widgets.button(frame, { text = Logic.money(def.price), order = 5, onClick = function()
		buy(def)
	end, size = 20 })
	return { def = def, frame = frame, buy = button, note = note, name = name }
end

local function showKind(kind: string)
	currentKind = kind
	for id, grid in grids do
		grid.Visible = id == kind
	end
	if (grids[kind] :: ScrollingFrame?) == nil then
		local grid = Instance.new("ScrollingFrame")
		grid.Name = kind
		grid.BackgroundTransparency = 1
		grid.BorderSizePixel = 0
		grid.ScrollBarThickness = 6
		grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
		grid.CanvasSize = UDim2.new()
		grid.Size = UDim2.fromScale(1, 1)
		grid.Parent = content
		local layout = Instance.new("UIGridLayout")
		layout.CellSize = UDim2.fromOffset(u(29), u(23))
		layout.CellPadding = UDim2.fromOffset(u(1), u(1))
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = grid
		local list: { CardView } = {}
		for index, def in Logic.partsOfKind(kind) do
			table.insert(list, buildCard(grid, def, index))
		end
		grids[kind] = grid
		cards[kind] = list
	end
	grids[kind].Visible = true
	refresh()
end

function Shop.start(layer: Instance)
	local modal = Widgets.modal(layer, "Parts shop", 100, 68, Modals.close)
	local body = modal.body
	Widgets.list(body, 1)

	local tabs = Widgets.tabBar(body, Logic.KINDS, showKind)
	tabs.frame.LayoutOrder = 1
	cashLabel = Widgets.label(body, { text = "", size = 20, heading = true, name = "Cash", order = 2 })
	Theme.bindAccent(cashLabel, "TextColor3")

	content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.LayoutOrder = 3
	content.Size = UDim2.new(1, 0, 1, -(Theme.BUTTON_HEIGHT + u(2) + 28))
	content.Parent = body

	State.changed:Connect(refresh)
	Modals.register("Shop", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function()
			isOpen = true
			tabs.select(currentKind)
		end,
		onClose = function()
			isOpen = false
		end,
	})
end

return Shop
