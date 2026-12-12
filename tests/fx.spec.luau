--!strict
local loader = require("./loader")
local check = require("./check")

local FxMath = loader.load("src/client/Fx/FxMath.luau")

local function near(a: number, b: number, eps: number?, msg: string?)
	if math.abs(a - b) > (eps or 1e-6) then
		error(string.format("%sexpected %f, got %f", msg and (msg .. ": ") or "", b, a), 2)
	end
end

local DEG = math.pi / 180

return {
	["dance arms swing at most 35 degrees at 2 Hz and alternate"] = function()
		near(FxMath.danceArm(0, 0), 0)
		near(FxMath.danceArm(0.125, 0), 35 * DEG) -- quarter period of 2 Hz
		near(FxMath.danceArm(0.375, 0), -35 * DEG)
		near(FxMath.danceArm(0.5, 0), 0, 1e-9) -- one full period
		for i = 0, 200 do
			check.truthy(math.abs(FxMath.danceArm(i * 0.0137, 1.3)) <= 35 * DEG + 1e-9)
		end
	end,
	["dance head bob and sway are bounded and periodic"] = function()
		for i = 0, 200 do
			local t = i * 0.031
			local bob = FxMath.danceHeadBob(t, 0.7)
			check.truthy(bob >= 0 and bob <= FxMath.HEAD_BOB_STUDS + 1e-9)
			check.truthy(math.abs(FxMath.danceSway(t, 0.7)) <= FxMath.TORSO_SWAY + 1e-9)
		end
		near(FxMath.danceHeadBob(0.3, 0), FxMath.danceHeadBob(0.8, 0), 1e-9) -- bob repeats every 0.5 s
		near(FxMath.danceSway(0.3, 0), FxMath.danceSway(1.3, 0), 1e-9) -- sway repeats every 1 s
	end,
	["idle offsets are small and slow"] = function()
		for i = 0, 200 do
			local t = i * 0.5
			check.truthy(math.abs(FxMath.idleArm(t, 0.2)) <= FxMath.IDLE_ARM + 1e-9)
			check.truthy(math.abs(FxMath.idleSway(t, 0.2)) <= FxMath.IDLE_TORSO + 1e-9)
			check.truthy(math.abs(FxMath.idleHeadYaw(t, 0.2)) <= FxMath.IDLE_HEAD_YAW + 1e-9)
		end
		near(FxMath.idleArm(0, 0), 0)
		near(FxMath.idleArm(4, 0.5), FxMath.idleArm(0, 0.5), 1e-9) -- 0.25 Hz: period 4 s
		check.truthy(FxMath.IDLE_ARM < FxMath.ARM_AMPLITUDE / 5)
	end,
	["phaseOf is stable and spreads ids"] = function()
		near(FxMath.phaseOf("bot_1"), FxMath.phaseOf("bot_1"))
		check.truthy(FxMath.phaseOf("bot_1") ~= FxMath.phaseOf("bot_2"))
		local p = FxMath.phaseOf("anything")
		check.truthy(p >= 0 and p < math.pi * 2)
	end,
	["clampYaw limits to 70 degrees both ways"] = function()
		near(FxMath.clampYaw(0.3), 0.3)
		near(FxMath.clampYaw(math.pi), 70 * DEG)
		near(FxMath.clampYaw(-math.pi), -70 * DEG)
		near(FxMath.clampYaw(70 * DEG), 70 * DEG)
	end,
	["trackYaw turns toward the target and clamps"] = function()
		-- facing -Z; target straight ahead
		near(FxMath.trackYaw(0, -1, 0, -5), 0)
		-- target 45 degrees to the left (-X): positive yaw
		near(FxMath.trackYaw(0, -1, -5, -5), 45 * DEG)
		-- target 45 degrees to the right (+X): negative yaw
		near(FxMath.trackYaw(0, -1, 5, -5), -45 * DEG)
		-- target behind: clamped
		near(FxMath.trackYaw(0, -1, -1, 5), 70 * DEG)
		near(FxMath.trackYaw(0, -1, 1, 5), -70 * DEG)
		-- exactly sideways is 90 degrees: clamped to 70
		near(FxMath.trackYaw(0, -1, -3, 0), 70 * DEG)
		-- facing +X, target at +Z: rotate about Y by -90 (clamped -70)
		near(FxMath.trackYaw(1, 0, 3, 3), -45 * DEG)
		-- degenerate input looks straight ahead
		near(FxMath.trackYaw(0, -1, 0, 0), 0)
	end,
	["approach converges without overshoot"] = function()
		local v = 0
		for _ = 1, 100 do
			v = FxMath.approach(v, 1, 1 / 60, FxMath.TRACK_RATE)
			check.truthy(v <= 1)
		end
		check.truthy(v > 0.99)
		near(FxMath.approach(0.5, 0.5, 0.1, 6), 0.5)
	end,
	["boot head turn starts and ends at rest"] = function()
		near(FxMath.bootYaw(0), 0)
		near(FxMath.bootYaw(FxMath.BOOT_SECONDS), 0)
		near(FxMath.bootYaw(-1), 0)
		local peak = 0
		for i = 0, 160 do
			peak = math.max(peak, math.abs(FxMath.bootYaw(i * 0.01)))
		end
		check.truthy(peak > 0.2 and peak <= FxMath.BOOT_YAW)
	end,
	["boot eyes flicker early then stay on"] = function()
		local off = 0
		for i = 0, 100 do
			if not FxMath.bootEyesOn(i * 0.01) then
				off += 1
			end
		end
		check.truthy(off > 0, "flickers at least once")
		check.truthy(FxMath.bootEyesOn(FxMath.BOOT_SECONDS * 0.7 + 0.01))
		check.truthy(FxMath.bootEyesOn(FxMath.BOOT_SECONDS + 5))
	end,
	["flicker triggers only when LastMove changes"] = function()
		check.eq(FxMath.flickerTrigger(nil, 10), true) -- first stamp
		check.eq(FxMath.flickerTrigger(10, 10), false)
		check.eq(FxMath.flickerTrigger(10, 12.5), true)
		check.eq(FxMath.flickerTrigger(10, nil), false)
		check.eq(FxMath.flickerTrigger(10, "x"), false)
	end,
	["flicker lasts 0.6 s and dips below full"] = function()
		near(FxMath.FLICKER_SECONDS, 0.6)
		check.eq(FxMath.flickerFactor(0.6), 1)
		check.eq(FxMath.flickerFactor(2), 1)
		check.eq(FxMath.flickerFactor(-1), 1)
		local dipped = false
		for i = 0, 59 do
			local f = FxMath.flickerFactor(i * 0.01)
			check.truthy(f >= 0 and f <= 1)
			if f < 1 then
				dipped = true
			end
		end
		check.truthy(dipped)
	end,
	["stage bots dance by day only"] = function()
		check.eq(FxMath.danceAllowed("Day"), true)
		check.eq(FxMath.danceAllowed(nil), true)
		check.eq(FxMath.danceAllowed("Night"), false)
	end,
	["night dims, day does not"] = function()
		check.eq(FxMath.nightLevel("Day"), 1)
		check.eq(FxMath.nightLevel(nil), 1)
		check.eq(FxMath.nightLevel("Night"), FxMath.NIGHT_DIM)
	end,
	["stage hue cycles through 0..1 and offsets lights"] = function()
		near(FxMath.stageHue(0, 1), 0)
		near(FxMath.stageHue(0, 2), 0.25)
		near(FxMath.stageHue(0, 5), 0) -- wraps
		near(FxMath.stageHue(FxMath.STAGE_CYCLE_SECONDS, 1), 0, 1e-9)
		near(FxMath.stageHue(FxMath.STAGE_CYCLE_SECONDS / 2, 1), 0.5)
		for i = 0, 100 do
			local h = FxMath.stageHue(i * 0.7, 3)
			check.truthy(h >= 0 and h < 1)
		end
	end,
	["audience bob stays above rest height"] = function()
		for i = 0, 100 do
			local b = FxMath.bobOffset(i * 0.1, 1.4)
			check.truthy(b >= 0 and b <= FxMath.BOB_STUDS + 1e-9)
		end
	end,
}
