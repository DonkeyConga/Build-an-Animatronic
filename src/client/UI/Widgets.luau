--!strict
-- Reusable pieces: text, buttons with pressed/disabled states, cards, tab bar, progress bar,
-- modal panel. Everything is built from code; layouts use UIListLayout/UIGridLayout + UIPadding.
local TweenService = game:GetService("TweenService")

local Logic = require(script.Parent.Logic)
local Theme = require(script.Parent.Theme)

local Widgets = {}

local u = Theme.u

export type LabelProps = {
	text: string?,
	size: number?,
	heading: boolean?,
	bold: boolean?,
	color: Color3?,
	align: Enum.TextXAlignment?,
	name: string?,
	height: number?, -- offset height; nil = fills the parent via the caller's layout
	wrap: boolean?,
	order: number?,
}

function Widgets.label(parent: Instance, props: LabelProps): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = props.name or "Label"
	label.BackgroundTransparency = 1
	label.Text = props.text or ""
	label.TextSize = props.size or 18
	label.FontFace = if props.heading then Theme.HEADING elseif props.bold then Theme.BODY_BOLD else Theme.BODY
	label.TextColor3 = props.color or Theme.TEXT
	label.TextXAlignment = props.align or Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextWrapped = props.wrap == true
	label.TextTruncate = if props.wrap then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd
	label.Size = UDim2.new(1, 0, 0, props.height or math.ceil((props.size or 18) * 1.3))
	label.LayoutOrder = props.order or 0
	label.Parent = parent
	return label
end

function Widgets.padding(parent: Instance, units: number)
	local pad = Instance.new("UIPadding")
	local px = UDim.new(0, u(units))
	pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = px, px, px, px
	pad.Parent = parent
end

function Widgets.list(parent: Instance, gapUnits: number, horizontal: boolean?): UIListLayout
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, u(gapUnits))
	layout.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	layout.Parent = parent
	return layout
end

function Widgets.corner(parent: Instance, radius: UDim?)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or Theme.RADIUS
	corner.Parent = parent
end

function Widgets.stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
	return stroke
end

-- A navy rounded panel.
function Widgets.card(parent: Instance, color: Color3?): Frame
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.BackgroundColor3 = color or Theme.NAVY_LIGHT
	card.BorderSizePixel = 0
	card.Parent = parent
	Widgets.corner(card)
	return card
end

-- A small rounded tag ("Small", "Standard"...).
function Widgets.badge(parent: Instance, text: string, color: Color3): TextLabel
	local badge = Widgets.label(parent, { text = text, size = 14, bold = true, color = Theme.NAVY, align = Enum.TextXAlignment.Center, name = "Badge" })
	badge.BackgroundTransparency = 0
	badge.BackgroundColor3 = color
	badge.AutomaticSize = Enum.AutomaticSize.X
	badge.Size = UDim2.fromOffset(0, u(3))
	Widgets.corner(badge, UDim.new(0, u(1.5)))
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, u(1))
	pad.PaddingRight = UDim.new(0, u(1))
	pad.Parent = badge
	return badge
end

-- ---------------------------------------------------------------- button

export type ButtonProps = {
	text: string,
	kind: ("primary" | "secondary" | "danger")?,
	onClick: () -> (),
	width: number?, -- offset width; nil = full width of the parent slot
	height: number?,
	order: number?,
	size: number?,
}

export type Button = {
	instance: TextButton,
	setText: (text: string) -> (),
	setEnabled: (enabled: boolean) -> (),
}

function Widgets.button(parent: Instance, props: ButtonProps): Button
	local kind = props.kind or "primary"
	local button = Instance.new("TextButton")
	button.Name = "Button"
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Text = props.text
	button.FontFace = Theme.HEADING
	button.TextSize = props.size or 20
	button.TextColor3 = Theme.NAVY
	button.LayoutOrder = props.order or 0
	button.Size = UDim2.new(if props.width then UDim.new(0, props.width) else UDim.new(1, 0), UDim.new(0, props.height or Theme.BUTTON_HEIGHT))
	button.Parent = parent
	Widgets.corner(button)
	if kind == "primary" then
		Theme.bindAccent(button, "BackgroundColor3")
	elseif kind == "danger" then
		button.BackgroundColor3 = Theme.RED
	else
		button.BackgroundColor3 = Theme.NAVY_RAISED
		button.TextColor3 = Theme.TEXT
	end

	local scale = Instance.new("UIScale")
	scale.Parent = button
	local enabled = true
	local tween: Tween? = nil
	local function pop(target: number, info: TweenInfo)
		if tween then
			tween:Cancel()
		end
		tween = TweenService:Create(scale, info, { Scale = target })
		;(tween :: Tween):Play()
	end
	button.InputBegan:Connect(function(input: InputObject)
		if enabled and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			pop(0.94, Theme.FAST)
		end
	end)
	button.InputEnded:Connect(function()
		pop(1, Theme.POP)
	end)
	button.Activated:Connect(function()
		if enabled then
			props.onClick()
		end
	end)

	local self: Button = {
		instance = button,
		setText = function(text: string)
			button.Text = text
		end,
		setEnabled = function(value: boolean)
			enabled = value
			button.TextTransparency = if value then 0 else 0.45
			button.BackgroundTransparency = if value then 0 else 0.6
			button.Active = value
		end,
	}
	return self
end

-- ---------------------------------------------------------------- tab bar

export type TabBar = {
	frame: Frame,
	height: number,
	select: (id: string) -> (),
}

local TAB_PER_ROW = 5
local TAB_GAP = 8

-- Tabs wrap into rows of TAB_PER_ROW so every one stays on screen at the 0.7 minimum UI scale;
-- each is as tall as a button, so it keeps the 44 px touch target. Calls onSelect(id) on a pick.
function Widgets.tabBar(parent: Instance, ids: { string }, onSelect: (id: string) -> ()): TabBar
	local rows = Logic.tabRows(#ids, TAB_PER_ROW)
	local height = rows * Theme.BUTTON_HEIGHT + (rows - 1) * TAB_GAP
	local bar = Instance.new("Frame")
	bar.Name = "Tabs"
	bar.BackgroundTransparency = 1
	bar.BorderSizePixel = 0
	bar.Size = UDim2.new(1, 0, 0, height)
	bar.Parent = parent
	local grid = Instance.new("UIGridLayout")
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.CellPadding = UDim2.fromOffset(TAB_GAP, TAB_GAP)
	grid.CellSize = UDim2.new(1 / TAB_PER_ROW, -TAB_GAP * (TAB_PER_ROW - 1) / TAB_PER_ROW, 0, Theme.BUTTON_HEIGHT)
	grid.Parent = bar

	local buttons: { [string]: TextButton } = {}
	local current = ""
	local function paint()
		for id, button in buttons do
			local active = id == current
			button.BackgroundColor3 = if active then Theme.accent() else Theme.NAVY_RAISED
			button.TextColor3 = if active then Theme.NAVY else Theme.TEXT
		end
	end
	for index, id in ids do
		local tab = Instance.new("TextButton")
		tab.Name = id
		tab.AutoButtonColor = false
		tab.BorderSizePixel = 0
		tab.Text = id
		tab.FontFace = Theme.HEADING
		tab.TextSize = 18
		tab.LayoutOrder = index
		tab.Parent = bar
		Widgets.corner(tab, UDim.new(0, u(1.5)))
		buttons[id] = tab
		tab.Activated:Connect(function()
			current = id
			paint()
			onSelect(id)
		end)
	end
	local self: TabBar = {
		frame = bar,
		height = height,
		select = function(id: string)
			current = id
			paint()
			onSelect(id)
		end,
	}
	return self
end

-- ---------------------------------------------------------------- progress bar

export type Bar = { frame: Frame, set: (fraction: number, color: Color3?) -> () }

function Widgets.progressBar(parent: Instance, height: number): Bar
	local track = Instance.new("Frame")
	track.Name = "Bar"
	track.BackgroundColor3 = Theme.NAVY
	track.BorderSizePixel = 0
	track.Size = UDim2.new(1, 0, 0, height)
	track.Parent = parent
	Widgets.corner(track, UDim.new(0, height // 2))
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0, 1)
	fill.Parent = track
	Widgets.corner(fill, UDim.new(0, height // 2))
	Theme.bindAccent(fill, "BackgroundColor3")
	local self: Bar = {
		frame = track,
		set = function(fraction: number, color: Color3?)
			TweenService:Create(fill, Theme.FAST, { Size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1) }):Play()
			if color then
				fill.BackgroundColor3 = color
			end
		end,
	}
	return self
end

-- ---------------------------------------------------------------- modal

export type Modal = {
	overlay: Frame, -- full-screen dim; Visible toggled by the modal manager
	panel: Frame,
	body: Frame, -- content area under the title bar
	popIn: () -> (),
}

-- A centred navy panel with a title and a close button. `onClose` is wired to the X button.
function Widgets.modal(parent: Instance, title: string, widthUnits: number, heightUnits: number, onClose: () -> ()): Modal
	local overlay = Instance.new("Frame")
	overlay.Name = title .. "Modal"
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0.45
	overlay.BorderSizePixel = 0
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.Visible = false
	overlay.Active = true -- swallow clicks so the world behind does not react
	overlay.ZIndex = 10
	overlay.Parent = parent

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.94, 0.94) -- capped below so small screens shrink it
	panel.BackgroundColor3 = Theme.NAVY
	panel.BorderSizePixel = 0
	panel.Parent = overlay
	Widgets.corner(panel, UDim.new(0, u(2)))
	local stroke = Widgets.stroke(panel, Theme.YELLOW, 3)
	Theme.bindAccent(stroke, "Color")
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(u(widthUnits), u(heightUnits))
	limit.Parent = panel
	local scale = Instance.new("UIScale")
	scale.Parent = panel

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, Theme.BUTTON_HEIGHT + u(2))
	header.Parent = panel
	local headPad = Instance.new("UIPadding")
	headPad.PaddingLeft = UDim.new(0, u(3))
	headPad.PaddingRight = UDim.new(0, u(1))
	headPad.Parent = header
	local titleLabel = Widgets.label(header, { text = title, size = 30, heading = true, name = "Title" })
	titleLabel.Size = UDim2.new(1, -(Theme.BUTTON_HEIGHT + u(1)), 1, 0)
	Theme.bindAccent(titleLabel, "TextColor3")
	local close = Widgets.button(header, { text = "X", kind = "secondary", onClick = onClose, width = Theme.BUTTON_HEIGHT, height = Theme.BUTTON_HEIGHT, size = 22 })
	close.instance.Name = "Close"
	close.instance.AnchorPoint = Vector2.new(1, 0.5)
	close.instance.Position = UDim2.new(1, 0, 0.5, 0)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.BackgroundTransparency = 1
	body.Position = UDim2.fromOffset(0, Theme.BUTTON_HEIGHT + u(2))
	body.Size = UDim2.new(1, 0, 1, -(Theme.BUTTON_HEIGHT + u(2)))
	body.Parent = panel
	local bodyPad = Instance.new("UIPadding")
	bodyPad.PaddingLeft = UDim.new(0, u(3))
	bodyPad.PaddingRight = UDim.new(0, u(3))
	bodyPad.PaddingBottom = UDim.new(0, u(3))
	bodyPad.Parent = body

	local tween: Tween? = nil
	local self: Modal = {
		overlay = overlay,
		panel = panel,
		body = body,
		popIn = function()
			if tween then
				tween:Cancel()
			end
			scale.Scale = 0.9
			tween = TweenService:Create(scale, Theme.POP, { Scale = 1 })
			;(tween :: Tween):Play()
		end,
	}
	return self
end

return Widgets
