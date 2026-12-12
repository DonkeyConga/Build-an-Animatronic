--!strict
-- Fuse box: venue wattage now and after the next upgrade, the cost, and a bar showing how much
-- of the circuit the powered bots draw. The server charges and upgrades.
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Toasts = require(script.Parent.Toasts)
local Widgets = require(script.Parent.Widgets)

local FuseBox = {}

local u = Theme.u

local levelLabel: TextLabel
local nextLabel: TextLabel
local drawLabel: TextLabel
local drawBar: Widgets.Bar
local upgrade: Widgets.Button
local isOpen = false
local pending = false

local function refresh()
	local snapshot = State.get()
	if snapshot == nil or not isOpen then
		return
	end
	local view = Logic.fuseView(snapshot)
	levelLabel.Text = "Level " .. view.level .. ": " .. Logic.formatNumber(view.capacity) .. " W"
	drawLabel.Text = "Drawing " .. Logic.formatNumber(snapshot.circuitDraw) .. " of " .. Logic.formatNumber(view.capacity) .. " W"
	drawBar.set(view.drawFraction, if view.overloaded then Theme.RED else Theme.GOOD)
	if view.cost and view.nextCapacity then
		nextLabel.Text = "Next level: " .. Logic.formatNumber(view.nextCapacity) .. " W for " .. Logic.money(view.cost)
		upgrade.setText("Upgrade " .. Logic.money(view.cost))
		upgrade.setEnabled(snapshot.cash >= view.cost and not pending)
	else
		nextLabel.Text = "Top level reached"
		upgrade.setText("Maxed out")
		upgrade.setEnabled(false)
	end
end

local function doUpgrade()
	if pending then
		return
	end
	pending = true
	refresh()
	task.spawn(function()
		local result = State.invoke("UpgradeFuse")
		pending = false
		if not result.ok and result.reason then
			Toasts.push(result.reason)
		end
		refresh()
	end)
end

function FuseBox.start(layer: Instance)
	local modal = Widgets.modal(layer, "Fuse box", 64, 46, Modals.close)
	local body = modal.body
	Widgets.list(body, 1.5)
	levelLabel = Widgets.label(body, { text = "", size = 26, heading = true, name = "Level", order = 1 })
	Theme.bindAccent(levelLabel, "TextColor3")
	drawLabel = Widgets.label(body, { text = "", size = 18, bold = true, name = "Draw", order = 2 })
	drawBar = Widgets.progressBar(body, u(2))
	drawBar.frame.LayoutOrder = 3
	nextLabel = Widgets.label(body, { text = "", size = 18, color = Theme.TEXT_DIM, name = "Next", order = 4, wrap = true })
	nextLabel.Size = UDim2.new(1, 0, 0, u(4))
	upgrade = Widgets.button(body, { text = "Upgrade", onClick = doUpgrade, order = 5 })

	State.changed:Connect(refresh)
	Modals.register("FuseBox", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function()
			isOpen = true
			refresh()
		end,
		onClose = function()
			isOpen = false
		end,
	})
end

return FuseBox
