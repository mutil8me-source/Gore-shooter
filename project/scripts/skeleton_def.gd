class_name SkeletonDef
extends RefCounted
## Anthropometric side-profile skeleton shared by the player rig, the enemy
## ragdolls and the layered-damage renderer.
##
## Units: everything in this table is a fraction of standing height H
## (Drillis & Contini / Winter segment ratios). Converted to pixels with PPM.
## Local frame of every segment (character facing RIGHT, +x = anterior/front,
## +y = down, Godot screen convention): origin = proximal joint (the joint to
## the parent). Limbs extend along +y, the spine/head extend along -y.
## Facing LEFT is produced by mirroring x and negating rotations.
##
## Segment names follow Mixamo bone naming so BVH / FBX mocap can be retargeted
## later (see MIXAMO_MAP). In profile view with the character facing right, the
## anatomical RIGHT side is the near side (towards the camera); LEFT is far.

const PPM := 70.0                 # pixels per metre
const HEIGHT_M := 1.78            # adult male stature
const H := HEIGHT_M * PPM         # stature in px (~124.6)

# name: parent, joint offset in parent local frame (H), length (H), dir (+1 down / -1 up),
# limits = relative rotation child-parent in degrees for facing right
# (positive = distal end swings backward / top swings forward for upward segments),
# mass in kg (Dempster fractions of 75 kg, small parts clamped for solver stability),
# side: 0 centre, 1 near, -1 far.  kind = drawing / bone template.
const SEGMENTS := {
	"Hips":          {"parent": "",          "joint": "Hips",          "offset": Vector2(0.0, 0.0),      "len": 0.07,  "dir": -1, "limits": Vector2(0, 0),      "mass": 10.6, "side": 0,  "kind": "pelvis"},
	"Spine":         {"parent": "Hips",      "joint": "Spine",         "offset": Vector2(-0.01, -0.07),  "len": 0.10,  "dir": -1, "limits": Vector2(-30, 45),   "mass": 10.4, "side": 0,  "kind": "abdomen"},
	"Spine1":        {"parent": "Spine",     "joint": "Spine1",        "offset": Vector2(0.0, -0.10),    "len": 0.15,  "dir": -1, "limits": Vector2(-20, 30),   "mass": 16.2, "side": 0,  "kind": "chest"},
	"Head":          {"parent": "Spine1",    "joint": "Neck",          "offset": Vector2(0.01, -0.15),   "len": 0.15,  "dir": -1, "limits": Vector2(-45, 60),   "mass": 6.1,  "side": 0,  "kind": "head"},
	"RightArm":      {"parent": "Spine1",    "joint": "RightShoulder", "offset": Vector2(-0.015, -0.118),"len": 0.186, "dir": 1,  "limits": Vector2(-180, 60),  "mass": 2.1,  "side": 1,  "kind": "upperarm"},
	"RightForeArm":  {"parent": "RightArm",  "joint": "RightElbow",    "offset": Vector2(0.0, 0.186),    "len": 0.146, "dir": 1,  "limits": Vector2(-145, 0),   "mass": 1.6,  "side": 1,  "kind": "forearm"},
	"RightHand":     {"parent": "RightForeArm","joint": "RightWrist",  "offset": Vector2(0.0, 0.146),    "len": 0.108, "dir": 1,  "limits": Vector2(-70, 70),   "mass": 1.0,  "side": 1,  "kind": "hand"},
	"LeftArm":       {"parent": "Spine1",    "joint": "LeftShoulder",  "offset": Vector2(-0.012, -0.118),"len": 0.186, "dir": 1,  "limits": Vector2(-180, 60),  "mass": 2.1,  "side": -1, "kind": "upperarm"},
	"LeftForeArm":   {"parent": "LeftArm",   "joint": "LeftElbow",     "offset": Vector2(0.0, 0.186),    "len": 0.146, "dir": 1,  "limits": Vector2(-145, 0),   "mass": 1.6,  "side": -1, "kind": "forearm"},
	"LeftHand":      {"parent": "LeftForeArm","joint": "LeftWrist",    "offset": Vector2(0.0, 0.146),    "len": 0.108, "dir": 1,  "limits": Vector2(-70, 70),   "mass": 1.0,  "side": -1, "kind": "hand"},
	"RightUpLeg":    {"parent": "Hips",      "joint": "RightHip",      "offset": Vector2(0.0, 0.0),      "len": 0.245, "dir": 1,  "limits": Vector2(-120, 30),  "mass": 7.5,  "side": 1,  "kind": "thigh"},
	"RightLeg":      {"parent": "RightUpLeg","joint": "RightKnee",     "offset": Vector2(0.0, 0.245),    "len": 0.246, "dir": 1,  "limits": Vector2(0, 150),    "mass": 3.5,  "side": 1,  "kind": "shin"},
	"RightFoot":     {"parent": "RightLeg",  "joint": "RightAnkle",    "offset": Vector2(0.0, 0.246),    "len": 0.039, "dir": 1,  "limits": Vector2(-20, 45),   "mass": 1.4,  "side": 1,  "kind": "foot"},
	"LeftUpLeg":     {"parent": "Hips",      "joint": "LeftHip",       "offset": Vector2(0.004, 0.0),    "len": 0.245, "dir": 1,  "limits": Vector2(-120, 30),  "mass": 7.5,  "side": -1, "kind": "thigh"},
	"LeftLeg":       {"parent": "LeftUpLeg", "joint": "LeftKnee",      "offset": Vector2(0.0, 0.245),    "len": 0.246, "dir": 1,  "limits": Vector2(0, 150),    "mass": 3.5,  "side": -1, "kind": "shin"},
	"LeftFoot":      {"parent": "LeftLeg",   "joint": "LeftAnkle",     "offset": Vector2(0.0, 0.246),    "len": 0.039, "dir": 1,  "limits": Vector2(-20, 45),   "mass": 1.4,  "side": -1, "kind": "foot"},
}

# Hierarchy order (parents before children).
const ORDER := ["Hips", "Spine", "Spine1", "Head", "RightArm", "RightForeArm", "RightHand",
	"LeftArm", "LeftForeArm", "LeftHand", "RightUpLeg", "RightLeg", "RightFoot",
	"LeftUpLeg", "LeftLeg", "LeftFoot"]

# Back-to-front draw order for side profile (far limbs behind the body).
const DRAW_ORDER := ["LeftArm", "LeftForeArm", "LeftHand", "LeftUpLeg", "LeftLeg", "LeftFoot",
	"Hips", "Spine", "Spine1", "Head", "RightUpLeg", "RightLeg", "RightFoot",
	"RightArm", "RightForeArm", "RightHand"]

# Mixamo bone -> our segment (Mixamo has extra bones that we fold in).
const MIXAMO_MAP := {
	"mixamorig:Hips": "Hips", "mixamorig:Spine": "Spine", "mixamorig:Spine1": "Spine1",
	"mixamorig:Spine2": "Spine1", "mixamorig:Neck": "Head", "mixamorig:Head": "Head",
	"mixamorig:RightArm": "RightArm", "mixamorig:RightForeArm": "RightForeArm", "mixamorig:RightHand": "RightHand",
	"mixamorig:LeftArm": "LeftArm", "mixamorig:LeftForeArm": "LeftForeArm", "mixamorig:LeftHand": "LeftHand",
	"mixamorig:RightUpLeg": "RightUpLeg", "mixamorig:RightLeg": "RightLeg", "mixamorig:RightFoot": "RightFoot",
	"mixamorig:LeftUpLeg": "LeftUpLeg", "mixamorig:LeftLeg": "LeftLeg", "mixamorig:LeftFoot": "LeftFoot",
}

# Key heights (fraction of H above the floor) used by the pose solver.
const HIP_HEIGHT := 0.53
const SHOULDER_HEIGHT := 0.818
const STEP_LENGTH := 0.40          # one step = 0.4 H, one gait cycle = 2 steps

static func seg(name: String) -> Dictionary:
	return SEGMENTS[name]

static func px(v: float) -> float:
	return v * H

static func is_limb(name: String) -> bool:
	return name.contains("Arm") or name.contains("Hand") or name.contains("Leg") or name.contains("Foot")
