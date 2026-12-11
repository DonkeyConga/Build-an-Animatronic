--!strict
-- Usage: rojo build default.project.json -o dist/map-check.rbxlx && lune run tools/check_map.luau
-- Deserializes the built place and asserts every Workspace.Map marker the services rely on.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Vector3 = roblox.Vector3

local game = roblox.deserializePlace(fs.readFile("dist/map-check.rbxlx"))
local workspace = game:GetService("Workspace")
local lighting = game:GetService("Lighting")

local failures = 0
local function check(cond: boolean, msg: string)
	if not cond then
		failures += 1
		print("FAIL: " .. msg)
	end
end

local function child(parent: any, name: string, class: string?): any
	local c = parent:FindFirstChild(name)
	check(c ~= nil, `{parent:GetFullName()}.{name} missing`)
	if c and class then
		check(c:IsA(class), `{c:GetFullName()} is {c.ClassName}, expected {class}`)
	end
	return c
end

local function isMarker(p: any): boolean
	return p.Transparency == 1 and p.CanCollide == false and p.CanQuery == false and p.Anchored == true
end

-- {minX, maxX, minY, maxY, minZ, maxZ}
local function aabb(d: any): { number }
	local ext, cf = d.Size, d.CFrame
	local function e(axis: string): number
		return math.abs(cf.RightVector[axis]) * ext.X / 2
			+ math.abs(cf.UpVector[axis]) * ext.Y / 2
			+ math.abs(cf.LookVector[axis]) * ext.Z / 2
	end
	local ex, ey, ez = e("X"), e("Y"), e("Z")
	return { cf.X - ex, cf.X + ex, cf.Y - ey, cf.Y + ey, cf.Z - ez, cf.Z + ez }
end

local function worldLook(part: any, att: any): any
	return (part.CFrame * att.CFrame).LookVector
end

local map = child(workspace, "Map", "Folder")
local plots = child(map, "Plots", "Folder")
child(map, "Square", "Folder")
local sq = map.Square
local spawnLoc = child(sq, "SquareSpawn", "SpawnLocation")
check(spawnLoc ~= nil and spawnLoc.Neutral == true, "SquareSpawn must be Neutral")
check(lighting.ClockTime == 14, "Lighting.ClockTime == 14")
check(lighting:FindFirstChildOfClass("Atmosphere") ~= nil, "Lighting has an Atmosphere")

local totalParts = 0
for _, d in workspace:GetDescendants() do
	if d:IsA("BasePart") then
		totalParts += 1
	end
end

local boxes: { { name: string, minX: number, maxX: number, minZ: number, maxZ: number } } = {}
for i = 1, 6 do
	local plot = child(plots, "Plot" .. i, "Model")
	if not plot then
		continue
	end
	check(plot:GetAttribute("PlotIndex") == i, `Plot{i} PlotIndex`)

	-- plot footprint from every part of the plot (for the no-overlap check)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, d in plot:GetDescendants() do
		if d:IsA("BasePart") then
			local ext = d.Size
			local cf = d.CFrame
			local ex = math.abs(cf.RightVector.X) * ext.X / 2
				+ math.abs(cf.UpVector.X) * ext.Y / 2
				+ math.abs(cf.LookVector.X) * ext.Z / 2
			local ez = math.abs(cf.RightVector.Z) * ext.X / 2
				+ math.abs(cf.UpVector.Z) * ext.Y / 2
				+ math.abs(cf.LookVector.Z) * ext.Z / 2
			minX, maxX = math.min(minX, cf.X - ex), math.max(maxX, cf.X + ex)
			minZ, maxZ = math.min(minZ, cf.Z - ez), math.max(maxZ, cf.Z + ez)
		end
	end
	table.insert(boxes, { name = plot.Name, minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ })

	-- invisible markers
	for _, name in { "Spawn", "DeliveryZone" } do
		local m = child(plot, name, "BasePart")
		if m then
			check(isMarker(m), `{plot.Name}.{name} must be an invisible, non-colliding, anchored marker`)
		end
	end
	-- the plot's own centre: marker must lie inside the plot footprint
	local function inside(p: any): boolean
		return p.CFrame.Position.X >= minX and p.CFrame.Position.X <= maxX and p.CFrame.Position.Z >= minZ and p.CFrame.Position.Z <= maxZ
	end

	-- workshop centre in world space (workshop floor) and pizzeria hall centre
	local wsFloor = plot.Floors.WorkshopFloor
	local pzFloor = plot.Floors.PizzeriaFloor
	local function within(p: any, floor: any): boolean
		local rel = floor.CFrame:PointToObjectSpace(p.CFrame.Position)
		return math.abs(rel.X) <= floor.Size.X / 2 and math.abs(rel.Z) <= floor.Size.Z / 2
	end

	for _, name in { "Spawn", "DeliveryZone", "BuildStand", "Shelf", "Computer", "FuseBox", "WallSocket", "Lever" } do
		local m = child(plot, name, "BasePart")
		if m then
			check(inside(m) and within(m, wsFloor), `{plot.Name}.{name} must sit inside the workshop`)
		end
	end

	local stand = child(plot, "BuildStand", "BasePart")
	if stand then
		check(stand.Anchored and stand.Transparency == 0, "BuildStand visible and anchored")
		child(stand, "StandPoint", "Attachment")
		child(stand, "CablePoint", "Attachment")
	end
	for _, name in { "Shelf", "Computer", "FuseBox", "WallSocket", "Lever" } do
		local m = plot:FindFirstChild(name)
		if m then
			check(m.Anchored == true and m.Transparency < 1, `{plot.Name}.{name} visible and anchored`)
		end
	end

	-- pads face the workshop's open floor (towards the BuildStand side)
	for n = 1, 4 do
		local pad = child(plot, "Pad" .. n, "BasePart")
		if pad then
			check(isMarker(pad), `{plot.Name}.Pad{n} marker flags`)
			check(within(pad, wsFloor), `{plot.Name}.Pad{n} inside workshop`)
			local att = child(pad, "SpotPoint", "Attachment")
			if att then
				local toFloor = (stand.CFrame.Position - pad.CFrame.Position) * Vector3.new(1, 0, 1)
				local d = worldLook(pad, att).Unit:Dot(toFloor.Unit)
				check(d > 0.7, `{plot.Name}.Pad{n} SpotPoint must face the open floor (dot {d})`)
			end
		end
	end
	-- stage spots face the dining hall
	for n = 1, 3 do
		local st = child(plot, "Stage" .. n, "BasePart")
		if st then
			check(isMarker(st), `{plot.Name}.Stage{n} marker flags`)
			check(within(st, pzFloor), `{plot.Name}.Stage{n} inside pizzeria`)
			local att = child(st, "SpotPoint", "Attachment")
			if att then
				-- the hall point straight in front of this spot (same lateral position, 8 studs
				-- past the middle of the hall): the stage-to-audience direction
				local lateral = pzFloor.CFrame:PointToObjectSpace(st.CFrame.Position).X
				local ahead = pzFloor.CFrame:PointToWorldSpace(Vector3.new(lateral, 0, 8))
				local toHall = (ahead - st.CFrame.Position) * Vector3.new(1, 0, 1)
				local d = worldLook(st, att).Unit:Dot(toHall.Unit)
				check(d > 0.99, `{plot.Name}.Stage{n} SpotPoint must face the hall (dot {d})`)
			end
		end
	end

	-- no marker footprint intersects a collidable, visible solid
	for _, m in plot:GetDescendants() do
		if m:IsA("BasePart") and isMarker(m) then
			local mb = aabb(m)
			for _, o in plot:GetDescendants() do
				if o:IsA("BasePart") and o ~= m and o.CanCollide and o.Transparency < 1 then
					local ob = aabb(o)
					local hit = mb[1] < ob[2] - 0.01 and ob[1] < mb[2] - 0.01
						and mb[3] < ob[4] - 0.01 and ob[3] < mb[4] - 0.01
						and mb[5] < ob[6] - 0.01 and ob[5] < mb[6] - 0.01
					check(not hit, `{plot.Name}.{m.Name} marker intersects solid {o.Name}`)
				end
			end
		end
	end

	-- barrier
	local barrier = child(plot, "Barrier", "Model")
	if barrier then
		local back = child(barrier, "BarrierGate", "BasePart")
		local front = child(barrier, "BarrierFrontGate", "BasePart")
		if back and front then
			check(back.CanCollide and front.CanCollide, `{plot.Name} barrier gates must collide`)
			-- backstage gate: in the shared-wall doorway (workshop side of the hall, near z 7)
			local rb = pzFloor.CFrame:PointToObjectSpace(back.CFrame.Position)
			check(rb.X < -28 and math.abs(rb.Z - (7 - 25)) < 3, `{plot.Name} BarrierGate must sit in the backstage doorway`)
			-- front gate: in the street-facing wall doorway, nearer to the street axis than the hall centre
			local rf = pzFloor.CFrame:PointToObjectSpace(front.CFrame.Position)
			check(rf.Z > 22 and math.abs(rf.X) < 5, `{plot.Name} BarrierFrontGate must sit in the front doorway`)
			check(math.abs(front.CFrame.Position.Z) < math.abs(pzFloor.CFrame.Position.Z), `{plot.Name} front door must open onto the street side`)
			check(math.abs(front.CFrame.Position.Z) - 20 < 2, `{plot.Name} front gate must be at the street edge`)
		end
		local fs2 = child(barrier, "FrontSign", "BasePart")
		if fs2 then
			check(fs2:FindFirstChildOfClass("SurfaceGui") ~= nil, "FrontSign SurfaceGui")
			-- street side: outside the pizzeria wall
			check(math.abs(fs2.CFrame.Position.Z) < math.abs(front.CFrame.Position.Z), `{plot.Name} FrontSign faces the street`)
		end
		local bs = child(barrier, "BarrierSign", "BasePart")
		if bs then
			check(bs:FindFirstChildOfClass("SurfaceGui") ~= nil, "BarrierSign SurfaceGui")
		end
	end
	-- sign
	local sign = child(plot, "Sign", "BasePart")
	if sign then
		child(sign, "OwnerLabel", "SurfaceGui")
	end
	-- waypoints
	local wps = child(plot, "Waypoints", "Folder")
	local wsWaypoints = 0
	if wps then
		check(#wps:GetChildren() == 8, `{plot.Name} Waypoints count {#wps:GetChildren()}`)
		for _, w in wps:GetChildren() do
			check(w:IsA("BasePart") and isMarker(w), `{plot.Name} waypoint {w.Name} marker`)
			local inWs = w:IsA("BasePart") and within(w, wsFloor)
			local inPz = w:IsA("BasePart") and within(w, pzFloor)
			check(inWs or inPz, `{plot.Name} waypoint {w.Name} inside workshop or pizzeria`)
			if inWs then
				wsWaypoints += 1
			end
		end
		check(wsWaypoints >= 3, `{plot.Name} needs >= 3 workshop waypoints (has {wsWaypoints})`)
	end
	-- hall lights
	local hl = child(plot, "HallLights", "Folder")
	if hl then
		local n = 0
		for _, p in hl:GetChildren() do
			if p:FindFirstChildOfClass("PointLight") then
				n += 1
			end
		end
		check(n >= 4 and n == #hl:GetChildren(), `{plot.Name} HallLights PointLights ({n})`)
	end
	-- audience
	local aud = child(plot, "Audience", "Folder")
	if aud then
		local n = 0
		for _, m in aud:GetChildren() do
			if m:IsA("Model") then
				n += 1
			end
		end
		check(n >= 4 and n == #aud:GetChildren(), `{plot.Name} Audience models ({n})`)
	end
	local sl = child(plot, "StageLights", "Folder")
	if sl then
		check(#sl:GetChildren() > 0, `{plot.Name} StageLights not empty`)
	end
end

-- no two plots overlap
for a = 1, #boxes do
	for b = a + 1, #boxes do
		local A, B = boxes[a], boxes[b]
		local overlap = A.minX < B.maxX - 0.01
			and B.minX < A.maxX - 0.01
			and A.minZ < B.maxZ - 0.01
			and B.minZ < A.maxZ - 0.01
		check(not overlap, `{A.name} overlaps {B.name}`)
	end
end

print(`Workspace parts: {totalParts}`)
if failures > 0 then
	error(`{failures} map check(s) failed`)
end
print("map check OK: 6 plots, all markers present")
