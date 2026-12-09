class_name Pose
extends RefCounted
## Side-profile pose solver: walk-cycle joint curves + forward kinematics +
## two-bone arm IK. Output arrays are indexed by SkeletonDef segment index and
## are in rig space (origin = ground point under the hips, y down, facing applied).
##
## Walk curves are sampled every 10% of a gait cycle (heel strike = 0%) and
## approximate published normal-gait sagittal kinematics (Winter, 2009),
## interpolated with periodic Catmull-Rom splines. Running, leaping and landing
## use motion-capture clips (MocapData) for the trunk, head and legs; arms stay
## on IK for the rifle. Transitions cross-fade from a snapshot of the last pose.

const S := preload("res://scripts/skeleton_def.gd")
const H := S.H
const HIP := [25.0, 22.0, 15.0, 6.0, -2.0, -9.0, -12.0, -2.0, 15.0, 24.0]
const KNEE := [3.0, 15.0, 18.0, 10.0, 5.0, 8.0, 35.0, 58.0, 50.0, 20.0]
const ANKLE := [0.0, -6.0, 2.0, 8.0, 10.0, 5.0, -15.0, -10.0, 2.0, 2.0]   # + = dorsiflexion
const HEEL := Vector2(-0.032, 0.039) * H
const TOE := Vector2(0.112, 0.036) * H
const L1 := 0.186 * H            # upper arm
const L2 := 0.146 * H            # forearm

var rot := PackedFloat32Array()
var pos := PackedVector2Array()
# inputs
var lean := 0.0
var breath := 0.0
var head := 0.0
var airborne := false
var air_t := 0.5
var ik := false                  # arms reach for hand_r / hand_l (offsets from the near shoulder, facing-right space)
var hand_r := Vector2.ZERO
var hand_l := Vector2.ZERO
var ik_l := true                  # the far (left) arm follows hand_l (off: its angles come from a clip)
var hand_abs := false             # hand_r / hand_l are rig-space points (facing right, needs lift_w = 1)
var aim := Vector2.RIGHT          # facing-right space
var react := PackedFloat32Array() # per-segment hit-reaction offsets (rad), cumulative down the chain
var lift := NAN                   # hip height override (px, negative = up); NAN = feet on the floor
var lift_w := 0.0                 # weight of lift vs. grounding
var _snap := PackedFloat32Array() # last finished pose (facing right) for cross-fades
var _snap_y := 0.0
var _fade := 0.0
var _fade_t := 0.0
var _last := PackedFloat32Array()
var _last_y := 0.0
var _acc := PackedFloat32Array()
## Mocap key slot -> segment index.
const CLIP_SEG := [S.HIPS, S.SPINE, S.CHEST, S.HEAD, S.R_THIGH, S.R_SHIN, S.R_FOOT, S.L_THIGH, S.L_SHIN, S.L_FOOT]

func _init() -> void:
	rot.resize(S.COUNT)
	pos.resize(S.COUNT)
	_snap.resize(S.COUNT)
	_last.resize(S.COUNT)
	_acc.resize(S.COUNT)

static func curve(t: Array, phase: float) -> float:
	var n := t.size()
	var x := fposmod(phase, 1.0) * n
	var i := int(x)
	var u := x - i
	var p0: float = t[(i + n - 1) % n]
	var p1: float = t[i % n]
	var p2: float = t[(i + 1) % n]
	var p3: float = t[(i + 2) % n]
	return 0.5 * (2.0 * p1 + (p2 - p0) * u + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * u * u + (3.0 * (p1 - p2) + p3 - p0) * u * u * u)

static func rot_down(d: Vector2) -> float:
	return atan2(-d.x, d.y)

## Walk/idle pose. amp 0 = standing, 1 = normal walk.
func walk(phase: float, amp: float, facing: float) -> void:
	walk_angles(phase, amp)
	_finish(facing, -S.HIP_HEIGHT * H if airborne else NAN)

## Blends a mocap clip (flat MocapData array) at normalised time u into the
## current angles with weight w; returns the clip's hip lift in px.
func clip(data: Array, u: float, loop: bool, w: float) -> float:
	var n := data.size() / MocapData.STRIDE
	var x := (fposmod(u, 1.0) if loop else clampf(u, 0.0, 1.0)) * (n if loop else n - 1)
	var i0 := mini(int(x), n - 1)
	var i1 := (i0 + 1) % n if loop else mini(i0 + 1, n - 1)
	var f := x - int(x)
	var a := i0 * MocapData.STRIDE
	var b := i1 * MocapData.STRIDE
	for k in CLIP_SEG.size():
		var r := deg_to_rad(lerpf(data[a + k], data[b + k], f))
		rot[CLIP_SEG[k]] = lerp_angle(rot[CLIP_SEG[k]], r, w)
	return lerpf(data[a + 10], data[b + 10], f) * H

## Melee clip (MocapData.PUNCH / KICK, MELEE_STRIDE keys) at normalised time u
## blended with weight w: the trunk always, the legs if `legs`, and the striking
## arm (mocap right arm) onto the far arm L_ARM / L_FORE if `arm`. Returns the hip lift (px).
func melee(data: Array, u: float, w: float, legs: int, arm: bool, trunk_w := 1.0) -> float:
	# legs: 0 trunk only, 1 both legs, 2 the kicking (right) leg only, so the other leg keeps running / flying
	var st := MocapData.MELEE_STRIDE
	var n := data.size() / st
	var x := clampf(u, 0.0, 1.0) * (n - 1)
	var i0 := mini(int(x), n - 1)
	var i1 := mini(i0 + 1, n - 1)
	var f := x - int(x)
	var a := i0 * st
	var b := i1 * st
	for k in (7 if legs == 2 else (CLIP_SEG.size() if legs == 1 else 4)):
		var wk := w * (trunk_w if k < 4 else 1.0)
		rot[CLIP_SEG[k]] = lerp_angle(rot[CLIP_SEG[k]], deg_to_rad(lerpf(data[a + k], data[b + k], f)), wk)
	if arm:
		rot[S.L_ARM] = lerp_angle(rot[S.L_ARM], deg_to_rad(lerpf(data[a + 10], data[b + 10], f)), w)
		rot[S.L_FORE] = lerp_angle(rot[S.L_FORE], deg_to_rad(lerpf(data[a + 11], data[b + 11], f)), w)
		rot[S.L_HAND] = rot[S.L_FORE]
	return lerpf(data[a + 12], data[b + 12], f) * H

## Body-relative clip (MocapData TUCK/ROLL/CLIMB/HANG): the clip gives the body
## SHAPE relative to the hips; base = hips angle (rad) supplied by the caller
## (with use_pitch the clip's own body pitch is added).
func clip_rel(data: Array, u: float, loop: bool, w: float, base := 0.0, use_pitch := false) -> void:
	var n := data.size() / MocapData.STRIDE
	var x := (fposmod(u, 1.0) if loop else clampf(u, 0.0, 1.0)) * (n if loop else n - 1)
	var i0 := mini(int(x), n - 1)
	var i1 := (i0 + 1) % n if loop else mini(i0 + 1, n - 1)
	var f := x - int(x)
	var a := i0 * MocapData.STRIDE
	var b := i1 * MocapData.STRIDE
	var hips := base + (deg_to_rad(lerpf(data[a], data[b], f)) if use_pitch else 0.0)
	rot[S.HIPS] = lerp_angle(rot[S.HIPS], hips, w)
	for k in range(1, CLIP_SEG.size()):
		rot[CLIP_SEG[k]] = lerp_angle(rot[CLIP_SEG[k]], hips + deg_to_rad(lerpf(data[a + k], data[b + k], f)), w)

## Starts a cross-fade from the last finished pose over t seconds.
func fade(t: float) -> void:
	for i in S.COUNT:
		_snap[i] = _last[i]
	_snap_y = _last_y
	_fade = t
	_fade_t = t

## Leg/trunk angles of the walk cycle (no FK yet).
func walk_angles(phase: float, amp: float) -> void:
	var l := lean + 0.06 * amp
	rot[S.HIPS] = 0.03 * amp + l * 0.3
	rot[S.SPINE] = rot[S.HIPS] + l * 0.4 + sin(phase * TAU * 2.0) * 0.015 * amp
	rot[S.CHEST] = rot[S.SPINE] + l * 0.3 + breath
	rot[S.HEAD] = rot[S.CHEST] * -0.6 + head
	for k in 2:
		var ph := phase + 0.5 * k
		var hip: float
		var knee: float
		var ank := -10.0
		if airborne:
			hip = (35.0 if k == 0 else 8.0) * air_t + 4.0
			knee = (70.0 if k == 0 else 35.0) * air_t + 6.0
		else:
			hip = lerpf(2.0, curve(HIP, ph), amp)
			knee = lerpf(4.0, curve(KNEE, ph), amp)
			ank = lerpf(2.0, curve(ANKLE, ph), amp)
		_leg(S.R_THIGH + 3 * k, deg_to_rad(hip), deg_to_rad(knee), deg_to_rad(ank))
		# counter-swing: right arm follows the left leg
		var sh := 0.7 * (curve(HIP, phase + 0.5 - 0.5 * k) - 6.0) * amp + 3.0
		var a := S.R_ARM + 3 * k
		rot[a] = rot[S.CHEST] * 0.4 - deg_to_rad(sh)
		rot[a + 1] = rot[a] - deg_to_rad(12.0 + 22.0 * amp + maxf(0.0, sh) * 0.5)
		rot[a + 2] = rot[a + 1] - deg_to_rad(6.0)

## FK + IK + grounding with the clip lift / cross-fade applied (used by the player).
func finish(facing: float, delta: float) -> void:
	if _fade_t > 0.0:
		_fade_t = maxf(0.0, _fade_t - delta)
		var k := smoothstep(0.0, 1.0, _fade_t / _fade)
		for i in S.COUNT:
			rot[i] = lerp_angle(rot[i], _snap[i], k)
	_finish(facing, -S.HIP_HEIGHT * H if airborne and lift_w <= 0.0 else NAN)

func _leg(i: int, hip: float, knee: float, ank: float) -> void:
	rot[i] = -hip
	rot[i + 1] = rot[i] + knee
	rot[i + 2] = rot[i + 1] - ank

## FK + optional arm IK + grounding (lowest heel/toe on y = 0 unless hip_y is given) + mirroring.
func _finish(facing: float, hip_y: float) -> void:
	if react.size() == S.COUNT:
		for i in S.COUNT:
			_acc[i] = react[i] + (_acc[S.PARENT[i]] if i > 0 else 0.0)
			rot[i] += _acc[i]
	pos[S.HIPS] = Vector2.ZERO
	for i in range(1, S.COUNT):
		var p := S.PARENT[i]
		pos[i] = pos[p] + S.OFF[i].rotated(rot[p])
	if ik:
		var near := pos[S.R_ARM]
		for k in (2 if ik_l else 1):
			var a := S.R_ARM + 3 * k
			var sh := pos[a]
			var to := ((hand_l if k else hand_r) - Vector2(0.0, lift) if hand_abs else near + (hand_l if k else hand_r)) - sh
			var d := clampf(to.length(), 4.0, L1 + L2 - 0.5)
			var base := to.angle()
			var c := acos(clampf((L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d), -1.0, 1.0))
			var e1 := sh + Vector2.from_angle(base + c) * L1
			var e2 := sh + Vector2.from_angle(base - c) * L1
			var elbow := e1 if e1.y > e2.y else e2
			var hand := sh + to.normalized() * d
			rot[a] = rot_down(elbow - sh)
			rot[a + 1] = rot_down(hand - elbow)
			rot[a + 2] = rot_down(aim) + (0.9 if k else 0.5)
			pos[a + 1] = elbow
			pos[a + 2] = hand
	var y := hip_y
	if is_nan(y):
		var lowest := -INF
		for k in 2:
			var f := S.R_FOOT + 3 * k
			lowest = maxf(lowest, maxf((pos[f] + HEEL.rotated(rot[f])).y, (pos[f] + TOE.rotated(rot[f])).y))
		y = -lowest
		if lift_w > 0.0:
			y = lerpf(y, lift, lift_w)
	if _fade_t > 0.0:
		y = lerpf(y, _snap_y, smoothstep(0.0, 1.0, _fade_t / _fade))
	_last_y = y
	for i in S.COUNT:
		_last[i] = rot[i]
	for i in S.COUNT:
		var p := pos[i] + Vector2(0.0, y)
		pos[i] = Vector2(p.x * facing, p.y)
		rot[i] *= facing

func xform(i: int) -> Transform2D:
	return Transform2D(rot[i], pos[i])
