class_name SkeletonDef
extends RefCounted
## Anthropometric side-profile skeleton shared by the player rig, the enemy
## ragdolls and the damage renderer.
##
## Table units are fractions of standing height H (Drillis & Contini / Winter
## segment ratios), converted to pixels with PPM. Local frame of every segment
## (facing RIGHT, +x = anterior, +y = down): origin = proximal joint; limbs
## extend along +y, spine/head along -y. Facing LEFT mirrors x and negates
## rotations. Segment names follow Mixamo bone naming. With the character
## facing right, anatomical RIGHT is the near side (towards the camera).

const PPM := 70.0                 # pixels per metre
const HEIGHT_M := 1.78            # adult male stature
const H := HEIGHT_M * PPM         # stature in px (~124.6)
const HIP_HEIGHT := 0.53          # H above the floor
const STEP_LENGTH := 0.40         # one walking step = 0.4 H, one gait cycle = 2 steps

enum { HIPS, SPINE, CHEST, HEAD, R_ARM, R_FORE, R_HAND, L_ARM, L_FORE, L_HAND,
	R_THIGH, R_SHIN, R_FOOT, L_THIGH, L_SHIN, L_FOOT }
const COUNT := 16

## name, parent, joint, joint offset in parent frame (H), length (H),
## limits (child-parent rotation, deg, facing right), mass (kg), side (1 near, -1 far), kind
const SEG := [
	["Hips", -1, "Hips", Vector2(0.0, 0.0), 0.07, Vector2(0, 0), 10.6, 0, "pelvis"],
	["Spine", HIPS, "Spine", Vector2(-0.01, -0.07), 0.10, Vector2(-30, 45), 10.4, 0, "abdomen"],
	["Spine1", SPINE, "Spine1", Vector2(0.0, -0.10), 0.15, Vector2(-20, 30), 16.2, 0, "chest"],
	["Head", CHEST, "Neck", Vector2(0.01, -0.15), 0.15, Vector2(-45, 60), 6.1, 0, "head"],
	["RightArm", CHEST, "RightShoulder", Vector2(-0.015, -0.118), 0.186, Vector2(-180, 60), 2.1, 1, "upperarm"],
	["RightForeArm", R_ARM, "RightElbow", Vector2(0.0, 0.186), 0.146, Vector2(-145, 0), 1.6, 1, "forearm"],
	["RightHand", R_FORE, "RightWrist", Vector2(0.0, 0.146), 0.108, Vector2(-70, 70), 1.0, 1, "hand"],
	["LeftArm", CHEST, "LeftShoulder", Vector2(-0.012, -0.118), 0.186, Vector2(-180, 60), 2.1, -1, "upperarm"],
	["LeftForeArm", L_ARM, "LeftElbow", Vector2(0.0, 0.186), 0.146, Vector2(-145, 0), 1.6, -1, "forearm"],
	["LeftHand", L_FORE, "LeftWrist", Vector2(0.0, 0.146), 0.108, Vector2(-70, 70), 1.0, -1, "hand"],
	["RightUpLeg", HIPS, "RightHip", Vector2(0.0, 0.0), 0.245, Vector2(-120, 30), 7.5, 1, "thigh"],
	["RightLeg", R_THIGH, "RightKnee", Vector2(0.0, 0.245), 0.246, Vector2(0, 150), 3.5, 1, "shin"],
	["RightFoot", R_SHIN, "RightAnkle", Vector2(0.0, 0.246), 0.039, Vector2(-20, 45), 1.4, 1, "foot"],
	["LeftUpLeg", HIPS, "LeftHip", Vector2(0.004, 0.0), 0.245, Vector2(-120, 30), 7.5, -1, "thigh"],
	["LeftLeg", L_THIGH, "LeftKnee", Vector2(0.0, 0.245), 0.246, Vector2(0, 150), 3.5, -1, "shin"],
	["LeftFoot", L_SHIN, "LeftAnkle", Vector2(0.0, 0.246), 0.039, Vector2(-20, 45), 1.4, -1, "foot"],
]
## Back-to-front draw order for side profile (far limbs behind the body).
const DRAW_ORDER := [L_ARM, L_FORE, L_HAND, L_THIGH, L_SHIN, L_FOOT, HIPS, SPINE, CHEST, HEAD,
	R_THIGH, R_SHIN, R_FOOT, R_ARM, R_FORE, R_HAND]

static var OFF := PackedVector2Array()     # joint offsets in px
static var PARENT := PackedInt32Array()

static func _static_init() -> void:
	for s in SEG:
		OFF.append((s[3] as Vector2) * H)
		PARENT.append(s[1])

static func is_limb(i: int) -> bool:
	return i >= R_ARM
