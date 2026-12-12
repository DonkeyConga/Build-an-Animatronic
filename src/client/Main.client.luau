--!strict
-- THE client entry point. Controllers only render state and send intents.
local PromptFilter = require(script.Parent.Fx.PromptFilter)
local UIController = require(script.Parent.UI.Controller)
local BotAnimator = require(script.Parent.Fx.BotAnimator)
local NightFx = require(script.Parent.Fx.NightFx)
local SocketGlow = require(script.Parent.Fx.SocketGlow)
local StageFx = require(script.Parent.Fx.StageFx)

PromptFilter.start()
UIController.start()

BotAnimator.start()
StageFx.start()
NightFx.start()
SocketGlow.start()
