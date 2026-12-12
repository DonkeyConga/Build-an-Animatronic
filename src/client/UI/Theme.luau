--!strict
-- Look and feel: navy panels, marquee-yellow accents (night red after dark), an 8-px grid, one
-- UIScale. Heading font Luckiest Guy, body font Builder Sans.
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = {}

Theme.NAVY = Color3.fromHex("#14182B")
Theme.NAVY_LIGHT = Color3.fromHex("#1F2542")
Theme.NAVY_RAISED = Color3.fromHex("#2A3158")
Theme.YELLOW = Color3.fromHex("#FFC83D")
Theme.RED = Color3.fromHex("#FF4D5E")
Theme.TEXT = Color3.fromHex("#F4F1E8")
Theme.TEXT_DIM = Color3.fromHex("#A9AECB")
Theme.GOOD = Color3.fromHex("#6BE3A0")
Theme.LOCKED = Color3.fromHex("#5A6188")

Theme.HEADING = Font.fromEnum(Enum.Font.LuckiestGuy)
Theme.BODY = Font.fromEnum(Enum.Font.BuilderSans)
Theme.BODY_BOLD = Font.fromEnum(Enum.Font.BuilderSansBold)

Theme.UNIT = 8 -- the grid: every padding and gap is a multiple of this
Theme.RADIUS = UDim.new(0, 12)
Theme.IS_TOUCH = UserInputService.TouchEnabled
-- Touch targets are at least 44 real px after the 0.7 minimum scale.
Theme.BUTTON_HEIGHT = if UserInputService.TouchEnabled then 64 else 48

Theme.FAST = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
Theme.POP = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
Theme.SLOW = TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

function Theme.u(n: number): number
	return n * Theme.UNIT
end

-- ---------------------------------------------------------------- accent (day yellow, night red)

type Binding = { instance: Instance, property: string }

local bindings: { Binding } = {}
local night = false

function Theme.accent(): Color3
	return if night then Theme.RED else Theme.YELLOW
end

-- Keeps `instance[property]` equal to the accent colour; unbinds itself when destroyed.
function Theme.bindAccent(instance: Instance, property: string)
	local binding: Binding = { instance = instance, property = property }
	table.insert(bindings, binding)
	;(instance :: any)[property] = Theme.accent()
	instance.Destroying:Once(function()
		local at = table.find(bindings, binding)
		if at then
			table.remove(bindings, at)
		end
	end)
end

function Theme.setNight(isNight: boolean)
	if night == isNight then
		return
	end
	night = isNight
	local color = Theme.accent()
	for _, binding in bindings do
		TweenService:Create(binding.instance, Theme.SLOW, { [binding.property] = color }):Play()
	end
end

function Theme.isNight(): boolean
	return night
end

return Theme
