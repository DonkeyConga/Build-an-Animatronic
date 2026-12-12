--!strict
-- Goal card (top left) plus a guide Beam from the character to the goal's marker on the player's
-- own plot. Hidden when every goal is done (target "").
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Logic = require(script.Parent.Logic)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Goals = {}

local u = Theme.u
local POLL_SECONDS = 0.5

local card: Frame
local textLabel: TextLabel
local beam: Beam? = nil
local fromAttachment: Attachment? = nil
local toAttachment: Attachment? = nil
local plot: Model? = nil
local target = ""

local function findPlot(): Model?
	if plot and plot.Parent then
		return plot
	end
	plot = nil
	local map = workspace:FindFirstChild("Map")
	local plots = if map then map:FindFirstChild("Plots") else nil
	if plots == nil then
		return nil
	end
	local userId = Players.LocalPlayer.UserId
	for _, child in plots:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("OwnerUserId") == userId then
			plot = child
			return child
		end
	end
	return nil
end

local function anchorPart(marker: Instance): BasePart?
	if marker:IsA("BasePart") then
		return marker
	end
	if marker:IsA("Model") then
		return marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function hideBeam()
	if beam then
		beam.Enabled = false
	end
end

local function ensureBeam(): Beam
	if beam and beam.Parent then
		return beam
	end
	local created = Instance.new("Beam")
	created.Name = "GoalGuide"
	created.Width0 = 0.6
	created.Width1 = 0.6
	created.FaceCamera = true
	created.LightEmission = 1
	created.LightInfluence = 0
	created.Segments = 20
	created.Transparency = NumberSequence.new(0.25)
	created.Texture = ""
	created.Color = ColorSequence.new(Theme.accent())
	created.Enabled = false
	beam = created
	return created
end

-- Points the beam at the current goal's marker; runs about twice a second.
local function updateBeam()
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local myPlot = findPlot()
	if target == "" or root == nil or not root:IsA("BasePart") or myPlot == nil then
		hideBeam()
		return
	end
	local marker = myPlot:FindFirstChild(target, true)
	local part = if marker then anchorPart(marker) else nil
	if part == nil then
		hideBeam()
		return
	end
	local from = fromAttachment
	if from == nil or from.Parent ~= root then
		if from then
			from:Destroy()
		end
		from = Instance.new("Attachment")
		;(from :: Attachment).Name = "GoalGuideFrom"
		;(from :: Attachment).Parent = root
		fromAttachment = from
	end
	local to = toAttachment
	if to == nil or to.Parent ~= part then
		if to then
			to:Destroy()
		end
		to = Instance.new("Attachment")
		;(to :: Attachment).Name = "GoalGuideTo"
		;(to :: Attachment).Parent = part
		toAttachment = to
	end
	local b = ensureBeam()
	b.Attachment0 = from
	b.Attachment1 = to
	b.Color = ColorSequence.new(Theme.accent())
	b.Parent = root
	b.Enabled = true
end

local function render(snapshot: Logic.Snapshot)
	local active = Logic.goalActive(snapshot.goal)
	card.Visible = active
	target = if active then snapshot.goal.target else ""
	if active then
		textLabel.Text = snapshot.goal.text
	else
		hideBeam()
	end
end

function Goals.start(layer: Instance)
	card = Widgets.card(layer, Theme.NAVY)
	card.Name = "Goal"
	card.Position = UDim2.fromOffset(u(1), u(1))
	card.Size = UDim2.fromOffset(u(30), 0)
	card.AutomaticSize = Enum.AutomaticSize.Y
	card.BackgroundTransparency = 0.08
	card.Visible = false
	Widgets.padding(card, 1.5)
	Widgets.list(card, 0.5)
	local stroke = Widgets.stroke(card, Theme.YELLOW, 2)
	Theme.bindAccent(stroke, "Color")
	local title = Widgets.label(card, { text = "Goal", size = 16, heading = true, name = "Title", order = 1 })
	Theme.bindAccent(title, "TextColor3")
	textLabel = Widgets.label(card, { text = "", size = 20, bold = true, name = "Text", order = 2, wrap = true })
	textLabel.AutomaticSize = Enum.AutomaticSize.Y
	textLabel.Size = UDim2.new(1, 0, 0, 0)

	State.changed:Connect(render)
	local existing = State.get()
	if existing then
		render(existing)
	end

	local since = 0
	RunService.Heartbeat:Connect(function(dt: number)
		since += dt
		if since < POLL_SECONDS then
			return
		end
		since = 0
		updateBeam()
	end)
end

return Goals
