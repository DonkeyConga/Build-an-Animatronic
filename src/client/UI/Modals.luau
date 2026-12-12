--!strict
-- One modal screen open at a time. Screens register an overlay and callbacks; opening one closes
-- the other. Escape (or gamepad B) and each screen's X button close it.
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Modals = {}

export type Screen = {
	overlay: Frame,
	popIn: () -> (),
	onOpen: (prompt: Instance?) -> (),
	onClose: (() -> ())?,
}

local screens: { [string]: Screen } = {}
local openName: string? = nil

function Modals.register(name: string, screen: Screen)
	screens[name] = screen
end

function Modals.current(): string?
	return openName
end

function Modals.close()
	local name = openName
	if name == nil then
		return
	end
	openName = nil
	local screen = screens[name]
	screen.overlay.Visible = false
	if screen.onClose then
		screen.onClose()
	end
end

function Modals.open(name: string, prompt: Instance?)
	local screen = screens[name]
	if screen == nil then
		return
	end
	if openName ~= nil then
		Modals.close()
	end
	openName = name
	screen.onOpen(prompt)
	screen.overlay.Visible = true
	screen.popIn()
end

function Modals.start()
	-- Roblox keeps Escape for its own menu, so the key may never arrive; close with the menu instead.
	GuiService.MenuOpened:Connect(Modals.close)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if openName == nil then
			return
		end
		if input.KeyCode == Enum.KeyCode.Escape or input.KeyCode == Enum.KeyCode.ButtonB then
			Modals.close()
		end
	end)
end

return Modals
