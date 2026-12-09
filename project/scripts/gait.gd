class_name Gait
extends RefCounted
## Curve-based "mocap-like" side-profile gait + forward kinematics pose solver.
##
## Joint-angle curves are sampled every 10% of a gait cycle (heel strike = 0%)
## and approximate published normal-gait sagittal kinematics (Winter, 2009):
## hip flexion ~+25 deg at heel strike to ~-12 deg at toe-off, double-hump knee
## (loading response ~18 deg, swing peak ~58 deg), ankle plantarflexion at
## push-off. They are interpolated with periodic Catmull-Rom splines.
## TODO(mocap): replace these tables with curves extracted from a Mixamo/BVH
## clip retargeted through SkeletonDef.MIXAMO_MAP.

const H := SkeletonDef.H
const HIP := [25.0, 22.0, 15.0, 6.0, -2.0, -9.0, -12.0, -2.0, 15.0, 24.0]
const KNEE := [3.0, 15.0, 18.0, 10.0, 5.0, 8.0, 35.0, 58.0, 50.0, 20.0]
const ANKLE := [0.0, -6.0, 2.0, 8.0, 10.0, 5.0, -15.0, -10.0, 2.0, 2.0]   # + = dorsiflexion

const HEEL := Vector2(-0.032, 0.039)
const TOE := Vector2(0.112, 0.036)

static func curve(table: Array, phase: float) -> float:
	var n := table.size()
	var x := fposmod(phase, 1.0) * n
	var i := int(floor(x))
	var t := x - i
	var p0: float = table[(i - 1 + n) % n]
	var p1: float = table[i % n]
	var p2: float = table[(i + 1) % n]
	var p3: float = table[(i + 2) % n]
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t * t + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t * t * t)

static func rot_down(d: Vector2) -> float:
	return atan2(-d.x, d.y)

static func _off(name: String) -> Vector2:
	return (SkeletonDef.SEGMENTS[name]["offset"] as Vector2) * H

## Returns {segment_name: Transform2D} in rig space (origin = ground point under
## the hips, y down) for the given facing (+1 right / -1 left).
## opts: lean (rad), airborne (bool), air_t, arm_targets {"RightHand": Vector2, "LeftHand": Vector2} (facing-right space,
## offsets from the near (right) shoulder), aim (Vector2 facing-right space), stagger (rad), breath.
static func solve(phase: float, amp: float, facing: float, opts: Dictionary = {}) -> Dictionary:
	var deg := PI / 180.0
	var lean: float = opts.get("lean", 0.0) + 0.06 * amp + opts.get("stagger", 0.0)
	var breath: float = opts.get("breath", 0.0)
	var airborne: bool = opts.get("airborne", false)
	var R := {}
	var P := {}
	R["Hips"] = 0.03 * amp + lean * 0.3
	P["Hips"] = Vector2.ZERO
	R["Spine"] = R["Hips"] + lean * 0.4 + sin(phase * TAU * 2.0) * 0.015 * amp
	R["Spine1"] = R["Spine"] + lean * 0.3 + breath
	R["Head"] = R["Spine1"] * -0.6 + opts.get("head", 0.0)
	# legs
	for side in [["Right", 0.0], ["Left", 0.5]]:
		var s: String = side[0]
		var ph: float = phase + side[1]
		var hip: float
		var knee: float
		var ank: float
		if airborne:
			var tuck: float = opts.get("air_t", 0.5)
			hip = (35.0 if s == "Right" else 8.0) * tuck + 4.0
			knee = (70.0 if s == "Right" else 35.0) * tuck + 6.0
			ank = -10.0
		else:
			hip = lerp(2.0, curve(HIP, ph), amp)
			knee = lerp(4.0, curve(KNEE, ph), amp)
			ank = lerp(2.0, curve(ANKLE, ph), amp)
		R[s + "UpLeg"] = -hip * deg
		R[s + "Leg"] = R[s + "UpLeg"] + knee * deg
		R[s + "Foot"] = R[s + "Leg"] - ank * deg
	# arms (counter-swing: right arm follows left leg)
	var targets: Dictionary = opts.get("arm_targets", {})
	for side in [["Right", "Left"], ["Left", "Right"]]:
		var s: String = side[0]
		var opp: String = side[1]
		if targets.has(s + "Hand"):
			continue
		var opp_ph: float = phase + (0.5 if opp == "Left" else 0.0)
		var sh_flex := 0.7 * (curve(HIP, opp_ph) - 6.0) * amp + 3.0
		var elbow := 12.0 + 22.0 * amp + maxf(0.0, sh_flex) * 0.5
		R[s + "Arm"] = R["Spine1"] * 0.4 - sh_flex * deg + opts.get("arm_bias", 0.0)
		R[s + "ForeArm"] = R[s + "Arm"] - elbow * deg
		R[s + "Hand"] = R[s + "ForeArm"] - 6.0 * deg
	# FK positions
	for name in SkeletonDef.ORDER:
		if name == "Hips":
			continue
		var par: String = SkeletonDef.SEGMENTS[name]["parent"]
		if not R.has(name):
			continue
		P[name] = P[par] + _off(name).rotated(R[par])
	# IK arms toward targets
	for s in ["Right", "Left"]:
		if not targets.has(s + "Hand"):
			continue
		var sh: Vector2 = P["Spine1"] + _off(s + "Arm").rotated(R["Spine1"])
		P[s + "Arm"] = sh
		var near_sh: Vector2 = P["Spine1"] + _off("RightArm").rotated(R["Spine1"])
		var target: Vector2 = near_sh + (targets[s + "Hand"] as Vector2)
		var l1 := 0.186 * H
		var l2 := 0.146 * H
		var to := target - sh
		var d: float = clamp(to.length(), 4.0, l1 + l2 - 0.5)
		var base := to.angle()
		var a := acos(clamp((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0))
		var e1 := sh + Vector2.from_angle(base + a) * l1
		var e2 := sh + Vector2.from_angle(base - a) * l1
		var elbow_p := e1 if e1.y > e2.y else e2
		var hand_p := sh + to.normalized() * d
		R[s + "Arm"] = rot_down(elbow_p - sh)
		R[s + "ForeArm"] = rot_down(hand_p - elbow_p)
		P[s + "ForeArm"] = elbow_p
		P[s + "Hand"] = hand_p
		var aim: Vector2 = opts.get("aim", Vector2.RIGHT)
		R[s + "Hand"] = rot_down(aim) + (0.5 if s == "Right" else 0.9)
	# grounding: lowest heel/toe touches y = 0
	var lowest := -INF
	for s in ["Right", "Left"]:
		var ap: Vector2 = P[s + "Foot"]
		for lp in [HEEL, TOE]:
			var w: Vector2 = ap + ((lp as Vector2) * H).rotated(R[s + "Foot"])
			lowest = max(lowest, w.y)
	var shift := Vector2(0.0, -lowest)
	if airborne:
		shift = Vector2(0.0, -SkeletonDef.HIP_HEIGHT * H)
	var out := {}
	for name in R.keys():
		var p: Vector2 = P[name] + shift
		var r: float = R[name]
		if facing < 0.0:
			p.x = -p.x
			r = -r
		out[name] = Transform2D(r, p)
	return out
