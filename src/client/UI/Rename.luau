--!strict
-- Name the bot on the stand: a TextBox limited to 20 characters. The server filters the name and
-- its refusal reason is shown right under the box.
local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local State = require(script.Parent.State)
local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Rename = {}

local u = Theme.u

local box: TextBox
local status: TextLabel
local pending = false

local function submit()
	if pending then
		return
	end
	local text = Logic.clampName(box.Text)
	if text == "" then
		status.Text = "Type a name first"
		status.TextColor3 = Theme.RED
		return
	end
	pending = true
	status.Text = "Checking the name..."
	status.TextColor3 = Theme.TEXT_DIM
	task.spawn(function()
		local result = State.invoke("RenameBot", text)
		pending = false
		if result.ok then
			Modals.close()
		else
			status.Text = result.reason or "That name didn't work"
			status.TextColor3 = Theme.RED
		end
	end)
end

function Rename.start(layer: Instance)
	local modal = Widgets.modal(layer, "Name your bot", 70, 40, Modals.close)
	local body = modal.body
	Widgets.list(body, 1.5)

	local field = Widgets.card(body, Theme.NAVY_LIGHT)
	field.Name = "Field"
	field.LayoutOrder = 1
	field.Size = UDim2.new(1, 0, 0, Theme.BUTTON_HEIGHT)
	Widgets.stroke(field, Theme.NAVY_RAISED, 2)
	box = Instance.new("TextBox")
	box.Name = "NameBox"
	box.BackgroundTransparency = 1
	box.Size = UDim2.new(1, -u(3), 1, 0)
	box.Position = UDim2.fromOffset(u(1.5), 0)
	box.ClearTextOnFocus = false
	box.PlaceholderText = "Up to 20 letters"
	box.PlaceholderColor3 = Theme.TEXT_DIM
	box.Text = ""
	box.TextSize = 24
	box.FontFace = Theme.BODY_BOLD
	box.TextColor3 = Theme.TEXT
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Parent = field
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local clamped = Logic.clampName(box.Text)
		if clamped ~= box.Text then
			box.Text = clamped
		end
	end)
	box.FocusLost:Connect(function(enterPressed: boolean)
		if enterPressed then
			submit()
		end
	end)

	status = Widgets.label(body, { text = "", size = 16, bold = true, color = Theme.TEXT_DIM, name = "Status", order = 2, wrap = true })
	status.Size = UDim2.new(1, 0, 0, u(4))
	Widgets.button(body, { text = "Save name", onClick = submit, order = 3 })

	Modals.register("Rename", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function()
			box.Text = ""
			status.Text = "Names are filtered, so keep it friendly."
			status.TextColor3 = Theme.TEXT_DIM
		end,
	})
end

return Rename
