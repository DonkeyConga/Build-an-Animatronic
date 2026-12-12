--!strict
-- Pure math for the client effects: poses as functions of time, head tracking, flicker timing and
-- the stage colour cycle. No Instances here, so specs run it directly and the per-frame code in
-- BotAnimator / StageFx / NightFx only multiplies numbers it gets back (no tables are created).
local FxMath = {}

local TAU = math.pi * 2

-- Dance (a performing bot on a stage).
FxMath.DANCE_HZ = 2
FxMath.ARM_AMPLITUDE = math.rad(35)
FxMath.HEAD_BOB_STUDS = 0.14 -- Standard frame; callers multiply by the frame scale
FxMath.TORSO_SWAY = math.rad(4)

-- Idle (a powered bot on a pad or the stand): slow and small.
FxMath.IDLE_HZ = 0.25
FxMath.IDLE_ARM = math.rad(3)
FxMath.IDLE_TORSO = math.rad(1.5)
FxMath.IDLE_HEAD_YAW = math.rad(8)

-- Head tracking of a wandering bot.
FxMath.MAX_YAW = math.rad(70)
FxMath.TRACK_RATE = 6 -- per second, exponential approach

-- Boot sequence: a slow head turn and an eye flicker.
FxMath.BOOT_SECONDS = 1.6
FxMath.BOOT_YAW = math.rad(40)

-- Night flicker of the hall lights after a wanderer moves.
FxMath.FLICKER_SECONDS = 0.6
FxMath.NIGHT_DIM = 0.35

-- Stage colour cycle and audience bob.
FxMath.STAGE_CYCLE_SECONDS = 12
FxMath.BOB_STUDS = 0.35

-- Stable 0..TAU offset for a bot id, so two bots never dance in lockstep.
function FxMath.phaseOf(id: string): number
	local sum = 0
	for i = 1, #id do
		sum = (sum * 31 + string.byte(id, i)) % 9973
	end
	return (sum / 9973) * TAU
end

-- Arm swing (radians) for the left arm; the right arm is the negative (they alternate).
function FxMath.danceArm(t: number, phase: number): number
	return FxMath.ARM_AMPLITUDE * math.sin(TAU * FxMath.DANCE_HZ * t + phase)
end

-- Head rise (studs, Standard frame), twice per arm cycle so it bounces on each beat.
function FxMath.danceHeadBob(t: number, phase: number): number
	return FxMath.HEAD_BOB_STUDS * math.abs(math.sin(math.pi * FxMath.DANCE_HZ * t + phase))
end

-- Torso roll (radians), one sway per second.
function FxMath.danceSway(t: number, phase: number): number
	return FxMath.TORSO_SWAY * math.sin(TAU * (FxMath.DANCE_HZ / 2) * t + phase)
end

function FxMath.idleArm(t: number, phase: number): number
	return FxMath.IDLE_ARM * math.sin(TAU * FxMath.IDLE_HZ * t + phase)
end

function FxMath.idleSway(t: number, phase: number): number
	return FxMath.IDLE_TORSO * math.sin(TAU * FxMath.IDLE_HZ * t * 0.8 + phase)
end

function FxMath.idleHeadYaw(t: number, phase: number): number
	return FxMath.IDLE_HEAD_YAW * math.sin(TAU * FxMath.IDLE_HZ * t * 0.5 + phase)
end

function FxMath.clampYaw(yaw: number): number
	return math.clamp(yaw, -FxMath.MAX_YAW, FxMath.MAX_YAW)
end

-- Signed angle (radians, about +Y) that turns the facing (lookX, lookZ) toward the direction
-- (dx, dz), clamped to +-MAX_YAW. Positive turns toward -X (Roblox's CFrame.Angles(0, a, 0)).
-- A zero-length direction means "look straight ahead".
function FxMath.trackYaw(lookX: number, lookZ: number, dx: number, dz: number): number
	if dx * dx + dz * dz < 1e-6 or lookX * lookX + lookZ * lookZ < 1e-6 then
		return 0
	end
	local yaw = math.atan2(lookZ * dx - lookX * dz, lookX * dx + lookZ * dz)
	return FxMath.clampYaw(yaw)
end

-- Frame-rate independent exponential approach of `current` to `target`.
function FxMath.approach(current: number, target: number, dt: number, rate: number): number
	return current + (target - current) * (1 - math.exp(-rate * dt))
end

-- Head turn during boot: out to one side and back, easing at both ends. 0 outside the sequence.
function FxMath.bootYaw(elapsed: number): number
	if elapsed < 0 or elapsed >= FxMath.BOOT_SECONDS then
		return 0
	end
	return FxMath.BOOT_YAW * math.sin(TAU * elapsed / FxMath.BOOT_SECONDS) * math.sin(math.pi * elapsed / FxMath.BOOT_SECONDS)
end

-- Are the eyes lit at `elapsed` seconds into the boot? Flickers in the first part, then steady on.
function FxMath.bootEyesOn(elapsed: number): boolean
	if elapsed < 0 or elapsed >= FxMath.BOOT_SECONDS * 0.7 then
		return true
	end
	return math.floor(elapsed * 12) % 3 ~= 1
end

-- A wanderer moved: flicker only when LastMove really changed (the first value seen is the baseline).
function FxMath.flickerTrigger(lastSeen: number?, current: unknown): boolean
	return type(current) == "number" and current ~= lastSeen
end

-- Light multiplier (0..1) `elapsed` seconds after a flicker started; 1 once it is over.
function FxMath.flickerFactor(elapsed: number): number
	if elapsed < 0 or elapsed >= FxMath.FLICKER_SECONDS then
		return 1
	end
	local step = math.floor(elapsed * 20)
	local r = step % 4
	if r == 1 then
		return 0.1
	elseif r == 2 then
		return 0.6
	elseif r == 3 then
		return 0.25
	end
	return 1
end

-- Stage bots perform by day; at night they rest in the idle pose (spec 5.6).
function FxMath.danceAllowed(phase: string?): boolean
	return phase ~= "Night"
end

-- Base multiplier of the hall lights for the phase.
function FxMath.nightLevel(phase: string?): number
	if phase == "Night" then
		return FxMath.NIGHT_DIM
	end
	return 1
end

-- Hue (0..1) of stage light `index` (1-based) at time t: a slow rainbow, lights offset by a quarter.
function FxMath.stageHue(t: number, index: number): number
	return (t / FxMath.STAGE_CYCLE_SECONDS + (index - 1) * 0.25) % 1
end

-- Audience bob height (studs, never negative) for a guest with `phase`.
function FxMath.bobOffset(t: number, phase: number): number
	return FxMath.BOB_STUDS * math.abs(math.sin(t * 3 + phase))
end

return FxMath
