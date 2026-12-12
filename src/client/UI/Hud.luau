--!strict
-- Always-on HUD. Top centre: cash (count-up), $/min, stars with progress, save notice.
-- Top right: day/night clock. Bottom centre: the carried part with a Store button (G also stores).
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local DayNight = require(Shared.DayNight)
local Net = require(Shared.Net)
local PartCatalog = require(Shared.PartCatalog)

local Logic = require(script.Parent.Logic)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Hud = {}

local u = Theme.u
local MAX_POPS = 8
local STAR_COUNT = 5

local cashLabel: TextLabel
local rateLabel: TextLabel
local starsText: TextLabel
local starBar: Widgets.Bar
local starFilled: { TextLabel } = {}
local starEmpty: { TextLabel } = {}
local noticeLabel: TextLabel
local clockLabel: TextLabel
local clockDot: Frame
local carryCard: Frame
local carryName: TextLabel
local carryKind: TextLabel
local popLayer: Frame
local activePops = 0
local displayed = Instance.new("NumberValue")
local countTween: Tween? = nil

local latest: Logic.Snapshot? = nil
local latestAt = 0

local function carriedId(): string?
	local snapshot = State.get()
	return if snapshot then snapshot.carried else nil
end

local function storeCarried()
	if carriedId() ~= nil then
		Net.ev("StoreCarried"):FireServer()
	end
end

local function buildTop(layer: Instance)
	local column = Instance.new("Frame")
	column.Name = "TopCentre"
	column.BackgroundTransparency = 1
	column.AnchorPoint = Vector2.new(0.5, 0)
	column.Position = UDim2.new(0.5, 0, 0, u(1))
	column.Size = UDim2.fromOffset(u(36), 0)
	column.AutomaticSize = Enum.AutomaticSize.Y
	column.Parent = layer
	local layout = Widgets.list(column, 0.5)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local card = Widgets.card(column, Theme.NAVY)
	card.Name = "CashCard"
	card.Size = UDim2.new(1, 0, 0, 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundTransparency = 0.08
	card.LayoutOrder = 1
	Widgets.padding(card, 1.5)
	local inner = Widgets.list(card, 0.5)
	inner.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local stroke = Widgets.stroke(card, Theme.YELLOW, 2)
	Theme.bindAccent(stroke, "Color")

	cashLabel = Widgets.label(card, { text = "$0", size = 40, heading = true, align = Enum.TextXAlignment.Center, name = "Cash", order = 1 })
	Theme.bindAccent(cashLabel, "TextColor3")
	rateLabel = Widgets.label(card, { text = "$0 / min", size = 18, bold = true, color = Theme.TEXT_DIM, align = Enum.TextXAlignment.Center, name = "Rate", order = 2 })

	local starRow = Instance.new("Frame")
	starRow.Name = "Stars"
	starRow.BackgroundTransparency = 1
	starRow.Size = UDim2.new(1, 0, 0, u(3))
	starRow.LayoutOrder = 3
	starRow.Parent = card
	local rowLayout = Widgets.list(starRow, 0.5, true)
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	for i = 1, STAR_COUNT do
		local slot = Instance.new("Frame")
		slot.Name = "Star" .. i
		slot.BackgroundTransparency = 1
		slot.Size = UDim2.fromOffset(u(3), u(3))
		slot.LayoutOrder = i
		slot.Parent = starRow
		local off = Widgets.label(slot, { text = "★", size = 24, bold = true, color = Theme.LOCKED, align = Enum.TextXAlignment.Center, name = "Off" })
		off.Size = UDim2.fromScale(1, 1)
		local on = Widgets.label(slot, { text = "★", size = 24, bold = true, align = Enum.TextXAlignment.Center, name = "On" })
		on.Size = UDim2.fromScale(1, 1)
		on.Visible = false
		Theme.bindAccent(on, "TextColor3")
		starEmpty[i] = off
		starFilled[i] = on
	end
	starBar = Widgets.progressBar(card, u(1))
	starBar.frame.LayoutOrder = 4
	starsText = Widgets.label(card, { text = "", size = 14, color = Theme.TEXT_DIM, align = Enum.TextXAlignment.Center, name = "StarsText", order = 5 })

	noticeLabel = Widgets.label(column, { text = "", size = 14, bold = true, color = Theme.NAVY, align = Enum.TextXAlignment.Center, name = "SaveNotice", order = 2, wrap = true })
	noticeLabel.BackgroundTransparency = 0
	noticeLabel.BackgroundColor3 = Theme.YELLOW
	noticeLabel.AutomaticSize = Enum.AutomaticSize.Y
	noticeLabel.Size = UDim2.new(1, 0, 0, 0)
	local noticePad = Instance.new("UIPadding")
	noticePad.PaddingTop = UDim.new(0, u(0.5))
	noticePad.PaddingBottom = UDim.new(0, u(0.5))
	noticePad.PaddingLeft = UDim.new(0, u(1))
	noticePad.PaddingRight = UDim.new(0, u(1))
	noticePad.Parent = noticeLabel
	noticeLabel.Visible = false
	Widgets.corner(noticeLabel, UDim.new(0, u(1.5)))

	popLayer = Instance.new("Frame")
	popLayer.Name = "Pops"
	popLayer.BackgroundTransparency = 1
	popLayer.AnchorPoint = Vector2.new(0.5, 0)
	popLayer.Position = UDim2.new(0.5, 0, 0, u(14))
	popLayer.Size = UDim2.fromOffset(u(30), u(10))
	popLayer.ZIndex = 20
	popLayer.Parent = layer
end

local function buildClock(layer: Instance)
	local pill = Widgets.card(layer, Theme.NAVY)
	pill.Name = "Clock"
	pill.AnchorPoint = Vector2.new(1, 0)
	pill.Position = UDim2.new(1, -u(1), 0, u(1))
	pill.Size = UDim2.fromOffset(u(16), u(5))
	pill.BackgroundTransparency = 0.08
	clockDot = Instance.new("Frame")
	clockDot.Name = "Sun"
	clockDot.AnchorPoint = Vector2.new(0, 0.5)
	clockDot.Position = UDim2.new(0, u(1.5), 0.5, 0)
	clockDot.Size = UDim2.fromOffset(u(3), u(3))
	clockDot.BackgroundColor3 = Theme.YELLOW
	clockDot.BorderSizePixel = 0
	clockDot.Parent = pill
	Widgets.corner(clockDot, UDim.new(0.5, 0))
	clockLabel = Widgets.label(pill, { text = "Day 0:00", size = 20, heading = true, align = Enum.TextXAlignment.Left, name = "Time" })
	clockLabel.Position = UDim2.new(0, u(5.5), 0, 0)
	clockLabel.Size = UDim2.new(1, -u(6), 1, 0)
end

local function buildCarry(layer: Instance)
	carryCard = Widgets.card(layer, Theme.NAVY)
	carryCard.Name = "Carrying"
	carryCard.AnchorPoint = Vector2.new(0.5, 1)
	carryCard.Position = UDim2.new(0.5, 0, 1, -u(2))
	carryCard.Size = UDim2.fromOffset(u(44), Theme.BUTTON_HEIGHT + u(3))
	carryCard.BackgroundTransparency = 0.08
	carryCard.Visible = false
	Widgets.padding(carryCard, 1)
	local stroke = Widgets.stroke(carryCard, Theme.YELLOW, 2)
	Theme.bindAccent(stroke, "Color")
	carryKind = Widgets.badge(carryCard, "Part", Theme.YELLOW)
	carryKind.Position = UDim2.fromOffset(0, 0)
	Theme.bindAccent(carryKind, "BackgroundColor3")
	carryName = Widgets.label(carryCard, { text = "", size = 20, heading = true, name = "Name" })
	carryName.Position = UDim2.fromOffset(0, u(3.5))
	carryName.Size = UDim2.new(0.55, 0, 0, u(3))
	local store = Widgets.button(carryCard, { text = "Store (G)", onClick = storeCarried, width = u(18), height = Theme.BUTTON_HEIGHT, size = 20 })
	store.instance.AnchorPoint = Vector2.new(1, 0.5)
	store.instance.Position = UDim2.new(1, 0, 0.5, 0)
	if Theme.IS_TOUCH then
		store.setText("Store")
	end
end

local function spawnPop(amount: number)
	if activePops >= MAX_POPS then
		return
	end
	activePops += 1
	local pop = Widgets.label(popLayer, { text = "+" .. Logic.money(amount), size = 26, heading = true, align = Enum.TextXAlignment.Center, name = "Pop" })
	pop.AnchorPoint = Vector2.new(0.5, 0)
	pop.Size = UDim2.new(1, 0, 0, u(4))
	pop.Position = UDim2.new(0.5, math.random(-u(4), u(4)), 0, 0)
	pop.TextColor3 = Theme.GOOD
	pop.TextStrokeTransparency = 0.5
	local goal = { Position = pop.Position - UDim2.fromOffset(0, u(6)), TextTransparency = 1, TextStrokeTransparency = 1 }
	local tween = TweenService:Create(pop, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	tween.Completed:Once(function()
		pop:Destroy()
		activePops -= 1
	end)
	tween:Play()
end

local function render(snapshot: Logic.Snapshot)
	latest = snapshot
	latestAt = os.clock()
	if countTween then
		countTween:Cancel()
	end
	countTween = TweenService:Create(displayed, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = snapshot.cash })
	;(countTween :: Tween):Play()
	rateLabel.Text = Logic.money(snapshot.rate) .. " / min"
	for i = 1, STAR_COUNT do
		starFilled[i].Visible = i <= snapshot.stars
	end
	starBar.set(Logic.starProgress(snapshot.lifetime, snapshot.stars, snapshot.nextThreshold))
	starsText.Text = if snapshot.nextThreshold then Logic.money(snapshot.lifetime) .. " of " .. Logic.money(snapshot.nextThreshold) .. " earned for the next star" else "Top rating reached"
	local notice = Logic.saveNotice(snapshot.memoryOnly, snapshot.saving)
	noticeLabel.Visible = notice ~= nil
	noticeLabel.Text = notice or ""
	local carried = snapshot.carried
	carryCard.Visible = carried ~= nil
	if carried then
		local def = PartCatalog.get(carried)
		carryName.Text = if def then def.name else carried
		carryKind.Text = if def then def.kind else "Part"
	end
end

-- Day/night from the shared server clock (CycleStart), falling back to the snapshot's phase.
local function updateClock()
	local start = ReplicatedStorage:GetAttribute("CycleStart")
	local phase: string
	local left: number
	if type(start) == "number" then
		local p, _, l = DayNight.phase(workspace:GetServerTimeNow() - start)
		phase, left = p, l
	elseif latest then
		phase = latest.phase
		left = math.max(0, latest.phaseLeft - (os.clock() - latestAt))
	else
		return
	end
	local night = phase == "Night"
	Theme.setNight(night)
	clockDot.BackgroundColor3 = if night then Color3.fromHex("#C9D4FF") else Theme.YELLOW
	local text = phase .. " " .. Logic.clock(left)
	if clockLabel.Text ~= text then
		clockLabel.Text = text
	end
end

function Hud.start(layer: Instance)
	buildTop(layer)
	buildClock(layer)
	buildCarry(layer)

	displayed.Changed:Connect(function(value: number)
		cashLabel.Text = Logic.money(value)
	end)
	State.changed:Connect(render)
	local existing = State.get()
	if existing then
		displayed.Value = existing.cash
		render(existing)
	end

	Net.ev("Fx").OnClientEvent:Connect(function(event: unknown)
		local kind = if type(event) == "table" then (event :: any).kind else nil
		if kind == "income" or kind == "applause" then
			local amount = (event :: any).amount
			if type(amount) == "number" and amount >= 1 then
				spawnPop(amount)
			end
		end
	end)

	-- G (or the left trigger on a gamepad) stores the carried part, unless a text box has focus or nothing is carried.
	ContextActionService:BindAction("StoreCarried", function(_name: string, inputState: Enum.UserInputState): Enum.ContextActionResult
		if inputState ~= Enum.UserInputState.Begin or UserInputService:GetFocusedTextBox() ~= nil or carriedId() == nil then
			return Enum.ContextActionResult.Pass
		end
		storeCarried()
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.G, Enum.KeyCode.ButtonL2)

	local sinceClock = 0
	RunService.Heartbeat:Connect(function(dt: number)
		sinceClock += dt
		if sinceClock >= 0.25 then
			sinceClock = 0
			updateClock()
		end
	end)
end

return Hud
