--!strict
-- THE client entry point. Controllers only render state and send intents.
local PromptFilter = require(script.Parent.Fx.PromptFilter)
local UIController = require(script.Parent.UI.Controller)

PromptFilter.start()
UIController.start()

-- Task 15 adds its controllers (bot visuals, effects) here, then starts them.
