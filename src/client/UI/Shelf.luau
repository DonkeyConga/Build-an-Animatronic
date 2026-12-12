--!strict
-- The parts shelf (Shelf prompt): every stored part with a count, Take and Sell. Sell shows the
-- price the server pays (50%); taking a part closes the shelf so the player can carry it.
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Toasts = require(script.Parent.Toasts)
local Widgets = require(script.Parent.Widgets)

local Shelf = {}

local u = Theme.u

local CONFIRM_SECONDS = 3

local list: ScrollingFrame
local emptyLabel: TextLabel
local hint: TextLabel
local isOpen = false
local pending = false
local rows: { [string]: Frame } = {}
local lastSignature = ""

local function act(remote: string, id: string, closeAfter: boolean)
	if pending then
		return
	end
	pending = true
	task.spawn(function()
		local result = State.invoke(remote, id)
		pending = false
		if not result.ok and result.reason then
			Toasts.push(result.reason)
		elseif closeAfter then
			Modals.close()
		end
	end)
end

local function buildRow(row: Logic.ShelfRow, order: number): Frame
	local frame = Widgets.card(list)
	frame.Name = row.id
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -u(1), 0, Theme.BUTTON_HEIGHT + u(2))
	Widgets.padding(frame, 1)

	local name = Widgets.label(frame, { text = row.name, size = 20, heading = true, name = "Name" })
	name.Size = UDim2.new(0.38, 0, 0.55, 0)
	local meta = Widgets.label(frame, { text = row.kind .. (if row.size then " / " .. row.size else ""), size = 14, color = Theme.TEXT_DIM, name = "Meta" })
	meta.Position = UDim2.fromScale(0, 0.55)
	meta.Size = UDim2.new(0.38, 0, 0.4, 0)
	local count = Widgets.label(frame, { text = "x" .. row.count, size = 24, heading = true, align = Enum.TextXAlignment.Center, name = "Count" })
	count.Position = UDim2.fromScale(0.38, 0)
	count.Size = UDim2.new(0.1, 0, 1, 0)
	Theme.bindAccent(count, "TextColor3")

	local take = Widgets.button(frame, { text = "Take", onClick = function()
		act("TakeFromShelf", row.id, true)
	end, width = u(13), size = 20 })
	take.instance.Name = "Take"
	take.instance.AnchorPoint = Vector2.new(1, 0.5)
	take.instance.Position = UDim2.new(1, -u(15), 0.5, 0)
	take.setEnabled(row.canTake)
	-- Selling needs a second tap within CONFIRM_SECONDS ("Sell $X" -> "Sure? $X", then back).
	local sellText = "Sell " .. Logic.money(row.sellPrice)
	local armedAt = 0
	local sell: Widgets.Button
	sell = Widgets.button(frame, { text = sellText, kind = "secondary", onClick = function()
		local now = os.clock()
		if armedAt > 0 and now - armedAt <= CONFIRM_SECONDS then
			armedAt = 0
			sell.setText(sellText)
			act("SellPart", row.id, false)
			return
		end
		armedAt = now
		sell.setText("Sure? " .. Logic.money(row.sellPrice))
		task.delay(CONFIRM_SECONDS, function()
			if armedAt == now then
				armedAt = 0
				sell.setText(sellText)
			end
		end)
	end, width = u(14), size = 18 })
	sell.instance.Name = "Sell"
	sell.instance.AnchorPoint = Vector2.new(1, 0.5)
	sell.instance.Position = UDim2.new(1, 0, 0.5, 0)
	return frame
end

local function refresh()
	local snapshot = State.get()
	if snapshot == nil or not isOpen then
		return
	end
	local signature = Logic.shelfSignature(snapshot.inventory, snapshot.carried)
	if signature == lastSignature then
		return -- nothing on the shelf changed; keep the rows (and any tap in progress)
	end
	lastSignature = signature
	for _, frame in rows do
		frame:Destroy()
	end
	table.clear(rows)
	local data = Logic.shelfRows(snapshot.inventory, snapshot.carried)
	emptyLabel.Visible = #data == 0
	hint.Text = if snapshot.carried then "Your hands are full. Store the part you carry first." else "Take a part to carry it to the build stand."
	for index, row in data do
		rows[row.id] = buildRow(row, index)
	end
end

function Shelf.start(layer: Instance)
	local modal = Widgets.modal(layer, "Parts shelf", 90, 64, Modals.close)
	local body = modal.body
	Widgets.list(body, 1)
	hint = Widgets.label(body, { text = "", size = 16, color = Theme.TEXT_DIM, name = "Hint", order = 1 })

	local holder = Instance.new("Frame")
	holder.Name = "Holder"
	holder.BackgroundTransparency = 1
	holder.LayoutOrder = 2
	holder.Size = UDim2.new(1, 0, 1, -u(5))
	holder.Parent = body
	list = Instance.new("ScrollingFrame")
	list.Name = "Rows"
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Size = UDim2.fromScale(1, 1)
	list.Parent = holder
	Widgets.list(list, 1)
	emptyLabel = Widgets.label(holder, { text = "The shelf is empty. Buy parts at the computer.", size = 20, color = Theme.TEXT_DIM, align = Enum.TextXAlignment.Center, name = "Empty", wrap = true })
	emptyLabel.Size = UDim2.fromScale(1, 1)
	emptyLabel.Visible = false

	State.changed:Connect(refresh)
	Modals.register("Shelf", {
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

return Shelf
