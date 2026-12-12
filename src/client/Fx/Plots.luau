--!strict
-- Finds the plots in Workspace.Map.Plots and the bot models in each plot's Bots folder, for the
-- effect modules. Plots are permanent; bot models come and go (the server rebuilds one on every
-- install, removal and deploy), so watchers get an added and a removed callback per model.
local Workspace = game:GetService("Workspace")

local Plots = {}

local WAIT_SECONDS = 30

-- Calls fn(plot) for every plot now and for any that appear later. Returns at once.
function Plots.each(fn: (Model) -> ())
	task.spawn(function()
		local map = Workspace:WaitForChild("Map", WAIT_SECONDS)
		local folder = map and map:WaitForChild("Plots", WAIT_SECONDS)
		if folder == nil then
			return
		end
		local function consider(child: Instance)
			if child:IsA("Model") and child:GetAttribute("PlotIndex") ~= nil then
				task.spawn(fn, child) -- independent: one plot's WaitForChild must not stall the rest
			end
		end
		for _, child in folder:GetChildren() do
			consider(child)
		end
		folder.ChildAdded:Connect(consider)
	end)
end

-- Reports every model in the plot's Bots folder (created by the server on first use) as it is
-- added and removed. Connections live as long as the plot, which never goes away.
function Plots.watchBots(plot: Model, onAdded: (Model) -> (), onRemoved: (Model) -> ())
	local function attach(folder: Instance)
		for _, child in folder:GetChildren() do
			if child:IsA("Model") then
				onAdded(child)
			end
		end
		folder.ChildAdded:Connect(function(child: Instance)
			if child:IsA("Model") then
				onAdded(child)
			end
		end)
		folder.ChildRemoved:Connect(function(child: Instance)
			if child:IsA("Model") then
				onRemoved(child)
			end
		end)
	end
	local existing = plot:FindFirstChild("Bots")
	if existing then
		attach(existing)
		return
	end
	local connection: RBXScriptConnection? = nil
	connection = plot.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Bots" then
			if connection then
				connection:Disconnect()
			end
			attach(child)
		end
	end)
end

return Plots
