--!strict
-- Local signals between client modules. UI controllers (Tasks 14/15) connect to
-- Hooks.openUI.Event and receive (screen: string, prompt: ProximityPrompt).
local Hooks = {
	openUI = Instance.new("BindableEvent"),
}
return Hooks
