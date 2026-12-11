--!strict
-- Geometry of the animatronic and the jointed skeleton every bot is built on.
-- Axes: front is -Z, right is +X (a bot facing -Z has its right arm on +X), up is +Y.
-- All measurements are Standard-frame studs scaled by Config.SIZE_SCALE.
local Shared = game:GetService("ReplicatedStorage").Shared
local Config = require(Shared.Config)
local Types = require(Shared.Types)

type Size = Types.Size
type Kind = Types.Kind

local Rig = {}

local BASE_BOXES: { [string]: Vector3 } = {
	Head = Vector3.new(2.4, 2.4, 2.4),
	Body = Vector3.new(3, 3.4, 2.2),
	Arm = Vector3.new(0.9, 2.8, 0.9),
	Leg = Vector3.new(1.1, 3, 1.2),
	Prop = Vector3.new(1.4, 2.2, 1.4),
}

-- Joint translations relative to the Torso centre (Standard size).
local BASE_JOINTS: { [string]: Vector3 } = {
	Neck = Vector3.new(0, 1.7, 0),
	ShoulderL = Vector3.new(-1.95, 1.3, 0),
	ShoulderR = Vector3.new(1.95, 1.3, 0),
	HipL = Vector3.new(-0.75, -1.7, 0),
	HipR = Vector3.new(0.75, -1.7, 0),
	Back = Vector3.new(0, 0.3, 1.1),
	HandR = Vector3.new(1.95, -1.3, 0),
	HeadTop = Vector3.new(0, 4.1, 0),
}

-- Height of the Torso centre above the ground (leg length plus half the body).
local BASE_TORSO_HEIGHT = 4.7

function Rig.scale(size: Size): number
	return Config.SIZE_SCALE[size] or 1
end

-- Costume slot boxes (Head, Body, Arm, Leg) plus the Prop box, for a frame size.
function Rig.boxes(size: Size): { [Kind]: Vector3 }
	local s = Rig.scale(size)
	local out: { [Kind]: Vector3 } = {}
	for kind, box in BASE_BOXES do
		out[kind :: Kind] = box * s
	end
	return out
end

-- Joint frames relative to the Torso centre.
function Rig.joints(size: Size): { [string]: CFrame }
	local s = Rig.scale(size)
	local out: { [string]: CFrame } = {}
	for name, offset in BASE_JOINTS do
		out[name] = CFrame.new(offset * s)
	end
	return out
end

-- Root (on the ground) to Torso centre.
function Rig.torsoOffset(size: Size): CFrame
	return CFrame.new(0, BASE_TORSO_HEIGHT * Rig.scale(size), 0)
end

-- Pivot part name -> the joint (and Motor6D) that carries it.
Rig.PIVOTS = {
	{ pivot = "HeadPivot", joint = "Neck" },
	{ pivot = "ArmL", joint = "ShoulderL" },
	{ pivot = "ArmR", joint = "ShoulderR" },
	{ pivot = "LegL", joint = "HipL" },
	{ pivot = "LegR", joint = "HipR" },
} :: { { pivot: string, joint: string } }

local function invisible(part: Part, name: string, size: Vector3, cf: CFrame, anchored: boolean)
	part.Name = name
	part.Size = size
	part.CFrame = cf
	part.Transparency = 1
	part.Anchored = anchored
	part.CanCollide = false
	part.CanTouch = false
	part.Massless = not anchored
end

-- Builds the bare skeleton: Root (anchored) -RootJoint-> Torso, and Motor6D joints from the
-- Torso to HeadPivot, ArmL, ArmR, LegL, LegR. Services animate by changing a joint's C0
-- from its cached base (the C0 set here). PrimaryPart is Root.
function Rig.build(size: Size): Model
	local s = Rig.scale(size)
	local model = Instance.new("Model")

	local root = Instance.new("Part")
	invisible(root, "Root", Vector3.new(1, 1, 1) * s, CFrame.new(), true)
	root.Parent = model

	local torso = Instance.new("Part")
	local torsoCF = Rig.torsoOffset(size)
	invisible(torso, "Torso", Vector3.new(1, 1, 1) * s, torsoCF, false)
	torso.Parent = model

	local rootJoint = Instance.new("Motor6D")
	rootJoint.Name = "RootJoint"
	rootJoint.Part0 = root
	rootJoint.Part1 = torso
	rootJoint.C0 = torsoCF
	rootJoint.Parent = root

	local joints = Rig.joints(size)
	for _, def in Rig.PIVOTS do
		local pivot = Instance.new("Part")
		invisible(pivot, def.pivot, Vector3.new(0.4, 0.4, 0.4) * s, torsoCF * joints[def.joint], false)
		pivot.Parent = model

		local motor = Instance.new("Motor6D")
		motor.Name = def.joint
		motor.Part0 = torso
		motor.Part1 = pivot
		motor.C0 = joints[def.joint]
		motor.Parent = torso
	end

	model.PrimaryPart = root
	return model
end

return Rig
