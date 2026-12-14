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
var jump_u := -1.0                # round 7: standing-jump flight 0 takeoff .. 0.5 apex .. 1 touchdown (-1: air_t shape)
var ik := false                  # arms reach for hand_r / hand_l (offsets from the near shoulder, facing-right space)
var hand_r := Vector2.ZERO
var hand_l := Vector2.ZERO
var hand_rot := PackedFloat32Array([NAN, NAN])   # round 8: near / far hand angle (facing-right) for a grip; NAN = default
var ik_l := true                  # the far (left) arm follows hand_l (off: its angles come from a clip)
var hand_abs := false             # hand_r / hand_l are rig-space points (facing right, needs lift_w = 1)
var aim := Vector2.RIGHT          # facing-right space
var react := PackedFloat32Array() # per-segment hit-reaction offsets (rad), cumulative down the chain
var lift := NAN                   # hip height override (px, negative = up); NAN = feet on the floor
var lift_w := 0.0                 # weight of lift vs. grounding
var crouch := 0.0                 # round 7: crouch / kneel weight 0..1 (hips + knees flex, trunk forward)
var slope := 0.0                  # stairs under the feet: rise per px forward (facing-right, + = up)
var grip_seg := PackedInt32Array([-1, -1])                 # near / far hand grips a body point:
var grip_loc := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])   # segment and local point (facing right)
var grip_w := PackedFloat32Array([0.0, 0.0])               # weight
var foot_to := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])   # round 7: rig-space foot targets (climbing: feet on the wall,
var foot_w := PackedFloat32Array([0.0, 0.0])                      # a knee onto the ledge); weight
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
func walk(phase: float, amp: float, facing: float, delta := 0.0) -> void:
	walk_angles(phase, amp)
	_finish(facing, -S.HIP_HEIGHT * H if airborne else NAN, delta)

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
	if airborne and jump_u >= 0.0:   # trunk: drives up and forward off the floor, upright at the apex, leans in for the landing
		l += 0.12 * (1.0 - smoothstep(0.0, 0.25, jump_u)) + 0.1 * smoothstep(0.7, 1.0, jump_u)
	rot[S.HIPS] = 0.03 * amp + l * 0.3
	rot[S.SPINE] = rot[S.HIPS] + l * 0.4 + sin(phase * TAU * 2.0) * 0.015 * amp
	rot[S.CHEST] = rot[S.SPINE] + l * 0.3 + breath
	rot[S.HEAD] = rot[S.CHEST] * -0.6 + head
	for k in 2:
		var ph := phase + 0.5 * k
		var hip: float
		var knee: float
		var ank := -10.0
		if airborne and jump_u >= 0.0:   # push-off extension (toes pointed) -> knees drawn up over the apex -> legs reach down for the floor
			var u := jump_u
			var tuck := smoothstep(0.05, 0.4, u) * (1.0 - smoothstep(0.55, 0.9, u))
			var ext := 1.0 - smoothstep(0.0, 0.18, u)
			hip = lerpf(lerpf(18.0, 8.0, k), lerpf(62.0, 34.0, k), tuck) + lerpf(-6.0, 0.0, 1.0 - ext)
			knee = lerpf(lerpf(22.0, 14.0, k), lerpf(95.0, 70.0, k), tuck) * (1.0 - 0.7 * ext)
			ank = lerpf(-12.0 + 5.0 * k, -38.0, ext)
		elif airborne:
			hip = (35.0 if k == 0 else 8.0) * air_t + 4.0
			knee = (70.0 if k == 0 else 35.0) * air_t + 6.0
		else:
			hip = lerpf(2.0, curve(HIP, ph), amp)
			knee = lerpf(4.0, curve(KNEE, ph), clampf(amp * 1.6, 0.0, maxf(amp, 1.0)))   # (a slow walk still lifts the swing foot)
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
	_layers(delta)
	_finish(facing, -S.HIP_HEIGHT * H if airborne and lift_w <= 0.0 else NAN, delta)

func _leg(i: int, hip: float, knee: float, ank: float) -> void:
	rot[i] = -hip
	rot[i + 1] = rot[i] + knee
	rot[i + 2] = rot[i + 1] - ank

## FK + optional arm IK + grounding (lowest heel/toe on y = 0 unless hip_y is given) + mirroring.
func _finish(facing: float, hip_y: float, delta := 0.0) -> void:
	if react.size() == S.COUNT:
		for i in S.COUNT:
			_acc[i] = react[i] + (_acc[S.PARENT[i]] if i > 0 else 0.0)
			rot[i] += _acc[i]
	if crouch > 0.0:   # round 8: the trunk stays nearly upright (the pelvis tips forward, the spine straightens over it)
		rot[S.HIPS] += 0.32 * crouch
		rot[S.SPINE] += 0.14 * crouch
		rot[S.CHEST] += 0.06 * crouch
		rot[S.HEAD] -= 0.05 * crouch
	if slope != 0.0:   # stairs: the trunk leans into the climb, the swing knee lifts higher
		var up := slope   # + = climbing (facing-right space: rise per px forward)
		rot[S.SPINE] += 0.25 * clampf(up, -0.3, 0.8)
		rot[S.CHEST] += 0.2 * clampf(up, -0.3, 0.8)
		if up > 0.0:   # the leading (swing) leg is lifted over the next steps
			for k in 2:
				var t := S.R_THIGH + 3 * k
				var fwd := clampf(rot[S.HIPS] - rot[t], 0.0, 0.7)
				rot[t] -= fwd * 0.9 * up
				rot[t + 1] += fwd * 0.5 * up
	pos[S.HIPS] = Vector2.ZERO
	_fk()
	if crouch > 0.0:   # legs: the feet keep their clip / gait path, raised CROUCH_D under the pelvis (leg IK,
		# knees forward); weight onto the lead foot (a little forward), the trail foot back on its ball
		for k in 2:
			if k == 0 and kick_leg:
				continue
			var f := S.R_FOOT + 3 * k
			_leg_ik(f, pos[f] + Vector2((0.05 if k == 0 else -0.07) * H * crouch, -CROUCH_D * crouch))
			if k == 1:
				rot[f] += 0.35 * crouch   # heel up
	if ik:
		var near := pos[S.R_ARM]
		for k in (2 if ik_l else 1):
			var a := S.R_ARM + 3 * k
			_arm_ik(a, (hand_l if k else hand_r) - Vector2(0.0, lift) if hand_abs else near + (hand_l if k else hand_r))
			rot[a + 2] = rot_down(aim) + (0.9 if k else 0.5) if is_nan(hand_rot[k]) else hand_rot[k]
	for k in 2:   # round 7: a hand grips a point on the body (guarding, clutching a wound)
		if grip_w[k] > 0.0:
			var a := S.R_ARM + 3 * k
			var g := grip_seg[k]
			_arm_ik(a, pos[a + 2].lerp(pos[g] + grip_loc[k].rotated(rot[g]), grip_w[k]))
			rot[a + 2] = rot[a + 1]
	var y := hip_y
	if is_nan(y):
		var lowest := -INF
		for k in 2:
			var f := S.R_FOOT + 3 * k
			var hl := pos[f] + HEEL.rotated(rot[f])
			var tl := pos[f] + TOE.rotated(rot[f])
			lowest = maxf(lowest, maxf(hl.y + slope * hl.x, tl.y + slope * tl.x))   # (on stairs: the floor line rises ahead)
		y = -lowest
		if lift_w > 0.0:
			y = lerpf(y, lift, lift_w)
	if _fade_t > 0.0:
		y = lerpf(y, _snap_y, smoothstep(0.0, 1.0, _fade_t / _fade))
	if delta > 0.0 and (plant or _plant_w[0] > 0.0 or _plant_w[1] > 0.0):
		if plant:
			y += squash * SQUASH_DEPTH
		_plant(y, delta, facing)
	for k in 2:
		if foot_w[k] > 0.0:
			var f := S.R_FOOT + 3 * k
			_leg_ik(f, pos[f].lerp(foot_to[k] - Vector2(0.0, y), foot_w[k]))
			rot[f] = lerpf(rot[f], rot[f - 1] - 0.3, foot_w[k])   # toes / ball of the foot against the wall
	_last_y = y
	for i in S.COUNT:
		_last[i] = rot[i]
	for i in S.COUNT:
		var p := pos[i] + Vector2(0.0, y)
		pos[i] = Vector2(p.x * facing, p.y)
		rot[i] *= facing

# ---- procedural layers over the clips (round 6b). All in facing-right space, before FK;
# the caller sets the inputs every frame. Cheap: a few adds per segment, 2 leg IKs.
const PLANT_MAX := 0.17 * H       # px a planted ankle may lag its clip position before the foot lets go
const SOLE_SNAP := 4.0            # px: a sole this close above the floor is put on it
const SQUASH_DEPTH := 0.16 * H
const CROUCH_D := 0.25 * H        # round 8: hip drop of a full crouch (px)    # px hip drop at squash 1
const LAND_K := 170.0             # landing compression spring (1/s^2) ...
const LAND_C := 15.0              # ... and damping (1/s): ~0.25 s dip, one small rebound
const SMOOTH_W := 16.0            # 1/s spring that eases out a snap (~0.15 s)
const SNAP_W := 30.0              # rad/s: a clip segment turning faster than this is a snap
const L_THIGH := 0.245 * H
const L_SHIN := 0.246 * H
var plant := false                # feet may plant (upright on the ground)
var kick_leg := false             # the right leg is kicking: never planted
var _plant_f := 1.0
var ground_dx := 0.0              # body travel this frame (px): planted feet stay put in the world
var tilt := 0.0                   # extra trunk lean (rad): speed + acceleration
var coil := 0.0                   # trunk coil (-) / whip (+) of a punch, kick or throw (rad)
var stab := 0.0                   # head stabilisation weight (keeps the gaze level on the aim)
var smooth := false               # spring-damper on the clip segments
var squash := 0.0                 # landing compression (0..~0.7, x SQUASH_DEPTH of hip drop)
var _squash_v := 0.0
var _plant_x := PackedFloat32Array([0.0, 0.0])
var _lock := PackedByteArray([0, 0])
var _plant_w := PackedFloat32Array([0.0, 0.0])
var _sm := PackedFloat32Array()
var _sm_v := PackedFloat32Array()
var _sm_t := PackedFloat32Array()

## Touchdown at vertical speed v (px/s): kicks the compression spring.
func land(v: float) -> void:
	_squash_v += clampf(v / (5.0 * S.PPM), 0.0, 1.6) * 16.0

## Trunk/leg layers on top of the clip angles (called by finish() before FK).
func _layers(delta: float) -> void:
	if squash != 0.0 or _squash_v != 0.0:
		_squash_v += (-LAND_K * squash - LAND_C * _squash_v) * delta
		squash = clampf(squash + _squash_v * delta, -0.06, 0.7)
		if absf(squash) < 0.002 and absf(_squash_v) < 0.02:
			squash = 0.0
			_squash_v = 0.0
	var t := tilt + 0.5 * maxf(squash, 0.0)   # (the hips drop in _finish; the planted legs bend to it)
	rot[S.HIPS] += t * 0.5 - (0.0 if kick_leg else 0.25 * coil)   # (a kick keeps its hip line: the reach stays the clip's)
	rot[S.SPINE] += t * 0.8 + 0.5 * coil
	rot[S.CHEST] += t + coil
	if stab > 0.0:
		rot[S.HEAD] = lerp_angle(rot[S.HEAD], head + 0.25 * rot[S.CHEST], stab)
	if smooth:   # snaps only: a target jumping faster than SNAP_W is absorbed into an offset that
		# springs back (critically damped); ordinary clip motion passes through untouched (no lag)
		if _sm.is_empty():
			_sm.resize(CLIP_SEG.size())
			_sm_v.resize(CLIP_SEG.size())
			_sm_t.resize(CLIP_SEG.size())
			for k in CLIP_SEG.size():
				_sm_t[k] = rot[CLIP_SEG[k]]
		var lim := SNAP_W * delta
		for k in CLIP_SEG.size():
			var i: int = CLIP_SEG[k]
			var d := angle_difference(_sm_t[k], rot[i])
			_sm_t[k] = rot[i]
			_sm[k] -= d - clampf(d, -lim, lim)
			_sm_v[k] += (-SMOOTH_W * SMOOTH_W * _sm[k] - 2.0 * SMOOTH_W * _sm_v[k]) * delta
			_sm[k] += _sm_v[k] * delta
			rot[i] += _sm[k]

## Planted feet (after FK, before mirroring; y = the grounding shift): the supporting foot stays
## where it touched down (it slides back by ground_dx each frame) with its sole on the floor; the
## leg reaches it by two-bone IK over the clip's leg. It lets go (blending back over ~80 ms) when the
## foot lifts or the clip leg has moved too far away, and re-plants at its next contact.
func _plant(y: float, delta: float, facing: float) -> void:
	if facing != _plant_f:   # turned round: the old footholds are on the wrong side
		_plant_f = facing
		_lock[0] = 0
		_lock[1] = 0
		_plant_w[0] = 0.0
		_plant_w[1] = 0.0
	var sole := [0.0, 0.0]
	for k in 2:
		var f := S.R_FOOT + 3 * k
		sole[k] = maxf((pos[f] + HEEL.rotated(rot[f])).y, (pos[f] + TOE.rotated(rot[f])).y) + y + slope * pos[f].x
	for k in 2:
		var f := S.R_FOOT + 3 * k
		var on: bool = plant and sole[k] > -SOLE_SNAP and sole[k] >= sole[1 - k] - 1.0 and not (k == 0 and kick_leg)
		if _plant_w[k] > 0.0:
			_plant_x[k] -= ground_dx
		if _lock[k] and (not on or absf(_plant_x[k] - pos[f].x) > PLANT_MAX):
			_lock[k] = 0
		elif not _lock[k] and on and _plant_w[k] == 0.0:
			_lock[k] = 1
			_plant_x[k] = pos[f].x
			if squash > 0.05:   # touchdown: the feet hold at once while the hips sink
				_plant_w[k] = 1.0
		_plant_w[k] = move_toward(_plant_w[k], float(_lock[k]), delta * (25.0 if _lock[k] else 12.0))
		var w := _plant_w[k]
		if w <= 0.0:
			continue
		var to := Vector2(lerpf(pos[f].x, _plant_x[k], w), pos[f].y - (sole[k] if on else 0.0) * w)
		to.y -= slope * (to.x - pos[f].x)
		_leg_ik(f, to)

## Two-bone leg IK: the ankle of foot f to `to` (facing-right, after FK), knee forward.
func _leg_ik(f: int, to: Vector2) -> void:
	var hip := pos[f - 2]
	var d := clampf(hip.distance_to(to), 4.0, L_THIGH + L_SHIN - 0.2)
	var base := (to - hip).angle()
	var c := acos(clampf((L_THIGH * L_THIGH + d * d - L_SHIN * L_SHIN) / (2.0 * L_THIGH * d), -1.0, 1.0))
	var k1 := hip + Vector2.from_angle(base + c) * L_THIGH
	var k2 := hip + Vector2.from_angle(base - c) * L_THIGH
	var knee := k1 if k1.x > k2.x else k2   # knees bend forward
	var ankle := hip + (to - hip).normalized() * d
	rot[f - 2] = rot_down(knee - hip)
	rot[f - 1] = rot_down(ankle - knee)
	pos[f - 1] = knee
	pos[f] = ankle

static var _travel := PackedFloat32Array()
## Gait cycle length (px) at walk amplitude amp: how far the supporting foot sweeps back in one
## cycle of walk_angles (measured once). Advancing the phase by distance / stride keeps it planted.
static func stride(amp: float) -> float:
	if _travel.is_empty():
		var p := Pose.new()
		for a in 17:
			var tot := 0.0
			var prev := NAN
			var prev_k := -1
			for i in 100:
				p.walk_angles(i / 100.0, a * 0.125)
				p._fk()
				var k := 0 if p._sole(S.R_FOOT) >= p._sole(S.L_FOOT) else 1
				var x := p.pos[S.R_FOOT + 3 * k].x
				if k == prev_k:
					tot += prev - x
				prev = x
				prev_k = k
			_travel.append(maxf(tot, 0.3 * H))
	var u := clampf(amp / 0.125, 0.0, 15.999)
	return lerpf(_travel[int(u)], _travel[int(u) + 1], u - int(u))

## Two-bone arm IK: segment a (upper arm) reaches the hand to `to` (facing-right space), elbow down.
func _arm_ik(a: int, to_abs: Vector2) -> void:
	var sh := pos[a]
	var to := to_abs - sh
	var d := clampf(to.length(), 4.0, L1 + L2 - 0.5)
	var base := to.angle()
	var c := acos(clampf((L1 * L1 + d * d - L2 * L2) / (2.0 * L1 * d), -1.0, 1.0))
	var e1 := sh + Vector2.from_angle(base + c) * L1
	var e2 := sh + Vector2.from_angle(base - c) * L1
	var elbow := e1 if e1.y > e2.y else e2
	var hand := sh + to.normalized() * d
	rot[a] = rot_down(elbow - sh)
	rot[a + 1] = rot_down(hand - elbow)
	pos[a + 1] = elbow
	pos[a + 2] = hand

func _fk() -> void:
	for i in range(1, S.COUNT):
		pos[i] = pos[S.PARENT[i]] + S.OFF[i].rotated(rot[S.PARENT[i]])

func _sole(f: int) -> float:
	return maxf((pos[f] + HEEL.rotated(rot[f])).y, (pos[f] + TOE.rotated(rot[f])).y)

func xform(i: int) -> Transform2D:
	return Transform2D(rot[i], pos[i])
