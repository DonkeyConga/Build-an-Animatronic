--!strict
-- "While you were away": time and cash earned offline, shown once after joining.
local Net = require(game:GetService("ReplicatedStorage").Shared.Net)

local Logic = require(script.Parent.Logic)
local Modals = require(script.Parent.Modals)
local Theme = require(script.Parent.Theme)
local Widgets = require(script.Parent.Widgets)

local Away = {}

function Away.start(layer: Instance)
	local modal = Widgets.modal(layer, "While you were away", 60, 36, Modals.close)
	local body = modal.body
	Widgets.list(body, 1.5)
	local timeLabel = Widgets.label(body, { text = "", size = 20, color = Theme.TEXT_DIM, name = "Time", order = 1, wrap = true })
	timeLabel.AutomaticSize = Enum.AutomaticSize.Y
	timeLabel.Size = UDim2.new(1, 0, 0, 0)
	local cashLabel = Widgets.label(body, { text = "", size = 40, heading = true, name = "Cash", order = 2 })
	Theme.bindAccent(cashLabel, "TextColor3")
	Widgets.button(body, { text = "Nice!", onClick = Modals.close, order = 3 })

	Modals.register("Away", {
		overlay = modal.overlay,
		popIn = modal.popIn,
		onOpen = function() end,
	})
	Net.ev("Away").OnClientEvent:Connect(function(data: unknown)
		if type(data) ~= "table" then
			return
		end
		local seconds, cash = (data :: any).seconds, (data :: any).cash
		if type(seconds) ~= "number" or type(cash) ~= "number" then
			return
		end
		timeLabel.Text = "Your bots kept working for " .. Logic.duration(seconds) .. " and earned"
		cashLabel.Text = "+" .. Logic.money(cash)
		-- Wait for the player to finish with another screen instead of replacing it.
		task.spawn(function()
			local waited = 0
			while Modals.current() ~= nil and waited < 60 do
				task.wait(1)
				waited += 1
			end
			Modals.open("Away")
		end)
	end)
end

return Away
