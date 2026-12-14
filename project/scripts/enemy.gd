class_name Enemy
extends Node2D
## Humanoid enemy built from 16 BodyPart RigidBody2Ds (SkeletonDef), plus any
## pieces split off by fractures / amputations.
## Alive: parts are frozen-kinematic and driven by the procedural gait (FK) with
## hit-reaction springs layered on top. Parts cut loose from that chain (a broken
## arm, everything after death) are dynamic, held by PinJoint2Ds whose angular
## limits are enforced here (PinJoint2D has no relative rotation limit, so it is
## done as a velocity-level constraint).

const S := preload("res://scripts/skeleton_def.gd")
const WALK_SPEED := 1.25 * S.PPM     # m/s -> px/s
const DMG_PER_J := 0.03              # health per joule deposited in the body (x HEALTH_MULT)
const HEALTH_MULT := {"head": 5.0, "chest": 1.4, "abdomen": 1.15, "pelvis": 1.0,
	"upperarm": 0.45, "forearm": 0.35, "hand": 0.25, "thigh": 0.6, "shin": 0.45, "foot": 0.3}
## All parts physically joined to p (through the joint graph).
func connected(p: BodyPart) -> Array[BodyPart]:
	var out: Array[BodyPart] = [p]
	var i := 0
	while i < out.size():
		for j in joints:
			if is_instance_valid(j.pin):
				var o: BodyPart = j.b if j.a == out[i] else (j.a if j.b == out[i] else null)
				if o and is_instance_valid(o) and not o.driven and not out.has(o):
					out.append(o)
		i += 1
	return out

## Blunt impact (thrown object, punch, kick, hammer): momentum j in kg px/s from a
## striker of mass m kg. Hurts by momentum, flinches, and (round 7) dazes: blows add up
## (the head counts most) and knock the man OUT (limp ragdoll, still alive) instead of
## killing him; he comes round and gets up after a while. A very hard impact knocks him
## down the same way. A heavy / fast impact (kinetic energy p^2 / 2m) splits the skin
## (bleeding wound) and can break a limb bone. melee = a punch / kick / hammer blow
## (MELEE_DMG per kg m/s); thrown things keep BLUNT_DMG.
func blunt(part: BodyPart, point: Vector2, j: Vector2, m := 10.0, melee := false) -> void:
	if not alive:
		return
	var p := j.length() / S.PPM   # kg m/s
	if p < 3.0:
		return
	var e := p * p / (2.0 * maxf(m, 0.5))   # J
	if brain:
		brain.hurt()
	health -= p * (MELEE_DMG if melee else BLUNT_DMG)
	daze += p * float(DAZE_K.get(part.kind, 0.3)) / DAZE_P
	if OS.is_debug_build() and (Game.main._status or Game.arg("qa") != ""):
		print("[event] blunt hit ", part.name, " p=", snappedf(p, 0.1), " kg m/s E=", roundi(e), " J hp=", roundi(health), " daze=", snappedf(daze, 0.01))
	var dir := j.normalized()
	if e > WOUND_E:   # laceration over the impact
		Game.blood.spray(point, -dir.rotated(randf_range(-0.6, 0.6)), 0.5, 6)
		Game.blood.add_bleeder(part, point, (point - part.global_position).normalized(), 5.0, 3.0)
	if e > FRACTURE_E and S.is_limb(part.idx) and part.kind in Anatomy.SPLITTABLE and Game.roll("blunt_break", 0.5):
		_fracture.call_deferred(part, clampf(part.axial(part.seg_local(point)), part.lo + 3.0, part.hi - 3.0), false, dir)
	if health <= 0.0:
		die(part, point, j)
	elif ko > 0.0:
		part.apply_impulse(j * 0.5, point - part.global_position)   # limp: the body just takes it
	elif daze >= 1.0 or p > KNOCKDOWN_P:
		knock_out(part, point, j)
	else:
		_flinch(part, point, j * BLUNT_FLINCH)
		if part.kind == "head":   # punched in the face: forearms up, head down
			_guard(G_FACE, 1.3, part, point)
		elif melee and (part.kind == "pelvis" or (part.kind == "thigh" and part.seg_local(point).y < 0.09 * S.H)):
			_guard(G_GROIN, 1.8, part, point)   # kicked low: doubled over, hands to the groin
		elif part.kind in ["chest", "abdomen"]:
			_guard(G_CLUTCH, 1.0, part, point)

## ---- round 7: knock-outs and getting up, guarding / clutching reactions layered on the gait
const KO_T := Vector2(7.0, 12.0)     # s unconscious
const GETUP_T := 1.8                 # s from lying to standing (half to a crouch, half up)
const DAZE_K := {"head": 2.0, "chest": 0.6, "abdomen": 0.8, "pelvis": 0.8}   # (other segments 0.3)
const DAZE_P := 75.0                 # kg m/s of blows (x DAZE_K) that knock a man out
const DAZE_DECAY := 0.06             # 1/s: he shakes it off slowly
const MELEE_DMG := 0.35              # health per kg m/s of a punch / kick / hammer
enum { G_NONE, G_THROAT, G_FACE, G_GROIN, G_CLUTCH }
var ko := 0.0                        # > 0: knocked out, seconds left
var daze := 0.0
var _gu_t := -1.0                    # >= 0: getting up
var _gu_from: Array[Transform2D] = []
var _ko_mask := PackedByteArray()
var guard := G_NONE
var guard_t := 0.0
var _guard_w := 0.0
var _guard_seg := 0
var _guard_loc := Vector2.ZERO
var _kneel_t := 0.0                  # s down on a knee (leg wound)
var _kneel := 0.0

func _guard(g: int, t: float, part: BodyPart, point: Vector2) -> void:
	if g < guard and guard_t > 0.3:
		return   # a throat / face / groin reaction outranks a clutch
	if guard != g:
		_guard_w = minf(_guard_w, 0.3)
	guard = g
	guard_t = t
	_guard_seg = part.idx
	_guard_loc = part.seg_local(point)

## A wound from a projectile or blade (non-lethal): grab the throat, cover the face or
## clutch the wound.
func _wound_guard(part: BodyPart, point: Vector2) -> void:
	if part.kind == "head":
		var l := part.seg_local(point)
		_guard(G_THROAT if l.y > -0.05 * S.H else G_FACE, randf_range(2.5, 4.0) if l.y > -0.05 * S.H else 1.5, part, point)
	elif part.kind == "pelvis":
		_guard(G_GROIN, 2.0, part, point)
	else:
		_guard(G_CLUTCH, randf_range(1.8, 3.5), part, point)

## Knocked out: every driven part goes limp (a ragdoll, joints in range), he stays alive.
func knock_out(part: BodyPart, point: Vector2, j: Vector2) -> void:
	if ko > 0.0 or not alive:
		return
	ko = randf_range(KO_T.x, KO_T.y)
	_gu_t = -1.0
	_drop()
	_ko_mask.resize(S.COUNT)
	for i in S.COUNT:
		_ko_mask[i] = 1 if parts[i].driven else 0
	for p in _all_parts():
		if p.driven:
			_release(p)
	for i in range(1, S.COUNT):
		_link(i)
	if part:
		part.apply_impulse(j * 0.5, point - part.global_position)
	guard = G_NONE
	_guard_w = 0.0
	if OS.is_debug_build() and (Game.main._status or Game.arg("qa") != ""):
		print("[event] knocked out for %.1f s" % ko)

func _ko_step(delta: float) -> void:
	root_pos.x = parts[S.HIPS].global_position.x
	for p in parts:
		if is_instance_valid(p) and not p.freeze:
			p.angular_velocity = clampf(p.angular_velocity, -RAGDOLL_W_MAX, RAGDOLL_W_MAX)
			p.linear_velocity = p.linear_velocity.limit_length(RAGDOLL_V_MAX)
	ko -= delta
	if ko <= 0.0:
		var g := Game.player.grab if Game.player else null
		if (g and g.mode != Grab.NONE and g.bodies.has(parts[S.HIPS])) or parts[S.HIPS].linear_velocity.length() > 60.0:
			ko = 0.5   # carried or still moving: later
		else:
			_get_up()

## Comes round: the limp segments are driven again, blended from where they lie to a crouch, then up.
func _get_up() -> void:
	ko = 0.0
	for k in range(joints.size() - 1, -1, -1):   # drop the ragdoll links of the segments that stand up again
		var jn := joints[k]
		if not jn.hinge and jn.b.attached and _ko_mask[jn.b.idx] and jn.b == parts[jn.b.idx]:
			if jn.pin.is_inside_tree():
				jn.pin.get_parent().remove_child(jn.pin)
			jn.pin.queue_free()
			joints.remove_at(k)
	_gu_from.resize(S.COUNT)
	for i in S.COUNT:
		var p := parts[i]
		if not _ko_mask[i] or not p.attached:
			continue
		_linked[i] = 0
		_gu_from[i] = p.global_transform
		p.driven = true
		p.collision_mask = 0
		p.freeze = true
		_prev[i] = p.global_transform
	root_pos = Vector2(parts[S.HIPS].global_position.x, parts[S.HIPS].global_position.y)
	if _cast(get_world_2d().direct_space_state, Vector2(0, -10), Vector2(0, 160)):
		root_pos.y = _hit_y
	vy = 0.0
	kb = 0.0
	amp = 0.0
	daze = 0.3
	_gu_t = 0.0
	if OS.is_debug_build() and (Game.main._status or Game.arg("qa") != ""):
		print("[event] comes round, getting up")

## Hands for the guard reactions (Pose grips) + trunk / knee layers; called between the gait angles and FK.
func _react_pose(delta: float) -> void:
	guard_t -= delta
	_guard_w = move_toward(_guard_w, 1.0 if guard_t > 0.0 and guard != G_NONE else 0.0, delta * (7.0 if guard_t > 0.0 else 3.0))
	if _guard_w <= 0.0:
		guard = G_NONE
	_kneel_t -= delta
	_kneel = move_toward(_kneel, 0.85 if _kneel_t > 0.0 else 0.0, delta * 3.0)
	var w := smoothstep(0.0, 1.0, _guard_w)
	_pose.grip_w[0] = 0.0
	_pose.grip_w[1] = 0.0
	var crouch := maxf(_kneel, 0.35 * minf(stagger / STAGGER, 1.0))
	match guard:
		G_THROAT:   # both hands to the throat, chin down
			_grip(0, S.HEAD, Vector2(0.045, -0.025), w)
			_grip(1, S.HEAD, Vector2(0.035, -0.005), w)
			_lean(0.18 * w, 0.25 * w)
		G_FACE:     # forearms up in front of the face
			_grip(0, S.HEAD, Vector2(0.085, -0.085), w)
			_grip(1, S.HEAD, Vector2(0.08, -0.05), w)
			_lean(0.1 * w, 0.3 * w)
		G_GROIN:    # doubled over, hands to the groin, knees in
			_grip(0, S.HIPS, Vector2(0.06, 0.055), w)
			_grip(1, S.HIPS, Vector2(0.05, 0.075), w)
			_lean(0.55 * w, -0.2 * w)
			crouch = maxf(crouch, 0.35 * w)
		G_CLUTCH:   # the free hand presses the wound (the other arm's hand for an arm wound)
			var k := 1 if _guard_seg in [S.R_ARM, S.R_FORE, S.R_HAND] else 0
			_pose.grip_seg[k] = _guard_seg
			_pose.grip_loc[k] = _guard_loc
			_pose.grip_w[k] = w
			_lean(0.15 * w, 0.0)
	_pose.crouch = crouch

func _grip(k: int, seg: int, loc_h: Vector2, w: float) -> void:
	_pose.grip_seg[k] = seg
	_pose.grip_loc[k] = loc_h * S.H
	_pose.grip_w[k] = w

func _lean(trunk: float, head: float) -> void:
	_pose.rot[S.SPINE] += trunk * 0.5
	_pose.rot[S.CHEST] += trunk
	_pose.rot[S.HEAD] += trunk + head

## Living hit reaction. The real momentum of a 4 g bullet barely moves a limb
## (~1 rad/s on the chest, ~0.02 m/s on the whole body); the visible flinch is the
## neuromuscular startle/balance response, modelled as damped angular springs per
## segment kicked by the real angular impulse r x J (the base), then AMPLIFIED for
## readability (documented, deliberate): limbs get at least REACT_MIN rad/s at the
## hit segment, the trunk + head jolt away from the shot by TRUNK_KICK, and the
## body steps back STEP_BACK and staggers (slowed) for STAGGER s.
const REACT_GAIN := 4.0
const REACT_K := 70.0                # 1/s^2 spring stiffness (slower, bigger jolt)
const REACT_C := 10.0                # 1/s damping
const REACT_MAX := 0.9               # rad
const REACT_W_MAX := 9.0             # rad/s
const REACT_MIN := 3.5               # rad/s minimum kick on the hit segment
const TRUNK_KICK := 2.4              # rad/s trunk + head thrown back from the shot
const STEP_BACK := 1.5 * S.PPM       # reflexive step away from the hit (px/s)
const STAGGER := 0.55                # s slowed after a hit
const WOUND_E := 150.0               # J blunt impact that splits the skin
const FRACTURE_E := 185.0            # J blunt impact that can break a limb bone
const BLUNT_FLINCH := 0.05           # blunt momentum -> reaction scale (blows are ~1000x a bullet)
## On a lethal hit the body loses postural tone while the upper body keeps moving
## away from the shot; this documented shove (m/s on the trunk + head) adds the
## "falls back a bit" on top of the real bullet momentum.
const SLEEP_MARGIN := 500.0         # px beyond the view before an enemy sleeps
const BLUNT_DMG := 1.6              # health per kg m/s of thrown-object momentum
const KNOCKDOWN_P := 70.0            # kg m/s: knocked off the feet (ragdoll)
const DEATH_SHOVE := 1.1 * S.PPM          # (round 7: was 0.7 - more visible impact)
const BROKEN_LIMIT := 2.6            # rad either way: a fractured bone flops
const SKINS := [Color(0.78, 0.6, 0.5), Color(0.6, 0.43, 0.32), Color(0.45, 0.3, 0.22), Color(0.85, 0.7, 0.6)]
const SHIRTS := [Color(0.3, 0.33, 0.2), Color(0.35, 0.3, 0.22), Color(0.22, 0.25, 0.28), Color(0.4, 0.12, 0.1)]

## Ragdoll joint: pin + angular limits; rel/prev track the unwrapped relative angle.
## la = anchor in a's facing-right local frame; at = its axial coordinate in a.
class Joint:
	var pin: PinJoint2D
	var a: BodyPart
	var b: BodyPart
	var la: Vector2
	var lo: float
	var hi: float
	var hinge: bool
	var rel: float
	var prev: float
	func at() -> float:
		return a.axial(la)

var root_pos := Vector2.ZERO     # ground point under the hips
var facing := -1.0
var phase := 0.0
var amp := 0.0
var alive := true
var ai := true
var health := 100.0
var stagger := 0.0
var kb := 0.0
var vy := 0.0
var dead_time := 0.0
var heart_stop := randf_range(2.0, 3.0)   # s after death the heart keeps beating (arterial jets)
var spawn_id := ""                # Level persistence id ("Room#k")
var heart_t := 0.0               # >0: heart torn, seconds until collapse
var helmet := false
var asleep := false
var _cull_t := randf() * 0.25
var guts := 0                    # intestine ropes spilled
var parts: Array[BodyPart] = []  # proximal part of each segment
var tip: Array[BodyPart] = []    # distal-most piece of each segment (children pin to it)
var pieces: Array[BodyPart] = [] # extra pieces from splits
var joints: Array[Joint] = []
var _linked := PackedByteArray()
var _react_w := PackedFloat32Array()
var _pose := Pose.new()
var _prev: Array[Transform2D] = []
var _lin := PackedVector2Array()
var _ang := PackedFloat32Array()
var _breath := 0.0
var _last_root_x := 0.0
var _ray := PhysicsRayQueryParameters2D.new()

func _ready() -> void:
	var palette := {"skin": SKINS.pick_random(), "shirt": SHIRTS.pick_random(),
		"pants": Color(0.18, 0.18, 0.2).lerp(Color(0.25, 0.22, 0.16), randf()),
		"boots": Color(0.07, 0.06, 0.05), "hair": Color(0.1, 0.07, 0.05).lerp(Color(0.35, 0.25, 0.12), randf()),
		"gloves": Color(0.1, 0.1, 0.1)}
	helmet = Game.roll("helmet", 0.5)
	for i in S.COUNT:
		var p := BodyPart.new()
		p.setup(i, self, palette)
		add_child(p)
		parts.append(p)
	tip = parts.duplicate()
	_pose.react.resize(S.COUNT)
	_react_w.resize(S.COUNT)
	_ang.resize(S.COUNT)
	_lin.resize(S.COUNT)
	_linked.resize(S.COUNT)
	_prev.resize(S.COUNT)
	_ray.collision_mask = Game.LAYER_WORLD
	_block_q.collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	phase = randf()
	if ai and EnemyAI.enabled:
		brain = EnemyAI.new(self)
		var f := Game.arg("foewpn")
		var r := float(absi(hash(spawn_id)) % 1000) / 1000.0 if spawn_id != "" else randf()
		var w := int(f) if f != "" else (-1 if r < 0.34 else (Weapons.KNIFE + int(r * 1000.0) % 4 if r < 0.56 else
			(Weapons.HANDGUN if r < 0.8 else (Weapons.RIFLE if r < 0.9 else (Weapons.SHOTGUN if r < 0.96 else Weapons.BOW)))))
		if w >= 0:
			give_weapon(w)
	_apply_pose(0.0)

## Off-screen culling: enemies well outside the view stop thinking/animating;
## settled off-screen corpses are frozen (no physics cost) until seen again.
static var _view_frame := -1
static var _view := Rect2()
func _update_sleep() -> void:
	if _view_frame != Engine.get_physics_frames():   # one camera rect shared by all enemies of this tick
		_view_frame = Engine.get_physics_frames()
		var cam := Game.player.cam
		var half := get_viewport().get_visible_rect().size / cam.zoom * 0.5 + Vector2(SLEEP_MARGIN, SLEEP_MARGIN)
		_view = Rect2(cam.get_screen_center_position() - half, half * 2.0)
	var view := _view
	var at := root_pos if alive else parts[0].global_position
	var far := not view.has_point(at)
	if alive:
		asleep = far
	elif far != asleep and (not far or dead_time > 3.0):
		asleep = far
		for p in _all_parts():
			if not p.driven:
				p.freeze = far

func _physics_process(delta: float) -> void:
	_cull_t -= delta
	if _cull_t <= 0.0 and Game.player:
		_cull_t = 0.25
		_update_sleep()
	if asleep:
		return
	if alive:
		daze = maxf(0.0, daze - DAZE_DECAY * delta)
		if ko > 0.0:
			_ko_step(delta)
		else:
			_think(delta)
			_react_step(delta)
			_apply_pose(delta)
		if heart_t > 0.0:
			heart_t -= delta
			if heart_t <= 0.0:
				die(null, Vector2.ZERO, Vector2.ZERO)
	else:
		dead_time += delta
		for p in parts:   # safety net: a jointed ragdoll must never run away (a solver blow-up ends in NaN)
			if is_instance_valid(p) and not p.freeze:
				p.angular_velocity = clampf(p.angular_velocity, -RAGDOLL_W_MAX, RAGDOLL_W_MAX)
				p.linear_velocity = p.linear_velocity.limit_length(RAGDOLL_V_MAX)
	if alive or _limits_needed():
		_enforce_limits()

func heart_beating() -> bool:
	return alive or dead_time < heart_stop

func _think(delta: float) -> void:
	var space := get_world_2d().direct_space_state
	if brain and ai:
		_body_step(space, delta)
		return
	var target_speed := 0.0
	var pl := Game.player
	if pl and ai and _gu_t < 0.0 and _kneel < 0.3:
		var d := pl.global_position - root_pos
		if absf(d.x) < 950.0 and absf(d.y) < 220.0 and absf(d.x) > 55.0:
			_set_facing(signf(d.x))
			# walk unless blocked by a wall or a ledge
			if not _walk_blocked(space) and _cast(space, Vector2(facing * 30.0, -10), Vector2(facing * 30.0, 70)):
				target_speed = WALK_SPEED * (0.35 if guard_t > 0.0 else 1.0)
			if pl.exposure < 0.25 and absf(d.x) > 3.0 * S.PPM:   # the player is in cover: he hangs back
				target_speed = 0.0
	var speed := lerpf(amp * WALK_SPEED, target_speed, clampf(delta * 4.0, 0.0, 1.0)) * (0.3 if stagger > 0.0 else 1.0)
	amp = speed / WALK_SPEED
	var dx := facing * speed * delta + kb * delta
	kb = move_toward(kb, 0.0, 300.0 * delta)
	stagger = move_toward(stagger, 0.0, delta)
	if kb != 0.0 and _blocked(space, signf(kb)):
		kb = 0.0
	root_pos.x += dx
	phase += speed * delta / Pose.stride(amp)   # (the supporting foot moves with the floor)
	# ground snap / fall
	if _cast(space, Vector2(0, -30), Vector2(0, 40)) and vy >= 0.0:
		root_pos.y = _hit_y
		vy = 0.0
	else:
		vy += Game.GRAVITY * delta
		root_pos.y += vy * delta
	_breath += delta

var _hit_y := 0.0
const BLOCK_REACH := 30.0
const BLOCK_Y := [-18.0, -45.0, -75.0]   # knee, waist, chest
const BLOCK_MIN_MASS := 5.0   # kg: a prop this heavy (table, crate, shelf) stops an enemy; a stray plank doesn't
var _block_q := PhysicsRayQueryParameters2D.new()
var _blk := false
var _blk_t := -1000
var _blk_dir := 0.0
## Something in the way ahead (a wall, a fixture or a piece of furniture at knee, waist or chest
## height)? The enemy then stops walking and stands (it neither walks in place nor shoves it).
## _blocked() for the walking direction. A standing enemy (not moving, no knockback) re-checks only
## every 0.1 s instead of 3 rays every tick; a walking one checks every tick.
func _walk_blocked(space: PhysicsDirectSpaceState2D) -> bool:
	var t := Time.get_ticks_msec()
	if amp > 0.02 or kb != 0.0 or facing != _blk_dir or t - _blk_t > 100:
		_blk_t = t
		_blk_dir = facing
		_blk = _blocked(space, facing)
	return _blk

func _blocked(space: PhysicsDirectSpaceState2D, dir: float) -> bool:
	for y in BLOCK_Y:
		_block_q.from = root_pos + Vector2(0, y)
		_block_q.to = root_pos + Vector2(dir * BLOCK_REACH, y)
		var hit := space.intersect_ray(_block_q)
		if hit.is_empty():
			continue
		var c: Object = hit["collider"]
		if c is RigidBody2D and (c as RigidBody2D).mass < BLOCK_MIN_MASS:
			continue
		return true
	return false

## Ray from root_pos + a to root_pos + b against the level; stores the hit y.
func _cast(space: PhysicsDirectSpaceState2D, a: Vector2, b: Vector2) -> bool:
	_ray.from = root_pos + a
	_ray.to = root_pos + b
	var hit := space.intersect_ray(_ray)
	if hit.is_empty():
		return false
	_hit_y = hit["position"].y
	return true

func _react_step(delta: float) -> void:
	for i in S.COUNT:
		var th := _pose.react[i]
		_react_w[i] += (-REACT_K * th - REACT_C * _react_w[i]) * delta
		_pose.react[i] = clampf(th + _react_w[i] * delta, -REACT_MAX, REACT_MAX)

func _apply_pose(delta: float) -> void:
	_pose.breath = sin(_breath * 1.6) * 0.02
	_pose.plant = vy == 0.0   # feet planted while walking (no skating); kb shoves slide them
	_pose.ground_dx = (root_pos.x - _last_root_x) * facing if absf(root_pos.x - _last_root_x) < 40.0 else 0.0
	_last_root_x = root_pos.x
	_pose.airborne = air
	_pose.jump_u = clampf((vy + Player.JUMP_V) / (2.0 * Player.JUMP_V), 0.0, 1.0) if air else -1.0
	_pose.walk_angles(phase, amp)
	if delta > 0.0:
		_react_pose(delta)
	var hip_y := _moves_pose() if brain else NAN
	var gu := -1.0
	if _gu_t >= 0.0:   # getting up: from where the limbs lay to a crouch, then up out of the crouch
		_gu_t += delta
		var u := _gu_t / GETUP_T
		_pose.crouch = maxf(_pose.crouch, 1.0 - smoothstep(0.5, 1.0, u))
		gu = smoothstep(0.0, 0.5, u)
		if u >= 1.0:
			_gu_t = -1.0
			gu = -1.0
	_pose._finish(facing, hip_y, delta)
	var fr := Transform2D.IDENTITY   # tucked front flip: the body turns about the hips
	if flip != 0.0:
		var piv := root_pos + Vector2(0.0, Player.HIP_Y)
		fr = Transform2D(flip * facing, piv - piv.rotated(flip * facing))
	if brain:
		_weapon_line(fr)
	for i in S.COUNT:
		var p := parts[i]
		if not p.driven:
			continue
		p.set_facing(facing)
		var t := fr * Transform2D(_pose.rot[i], root_pos + _pose.pos[i])
		p.place(t if gu < 0.0 else (_gu_from[i] * Transform2D(0.0, -p.shift * Vector2(p.facing, 1.0))).interpolate_with(t, gu))
		var bt := p.global_transform
		if delta > 0.0:
			_lin[i] = (bt.origin - _prev[i].origin) / delta
			_ang[i] = wrapf(bt.get_rotation() - _prev[i].get_rotation(), -PI, PI) / delta
		_prev[i] = bt

## Turning around while a broken limb dangles: mirror the loose pieces about the
## body and rebuild their pins (PinJoint2D anchors are fixed at creation).
func _set_facing(f: float) -> void:
	if f == facing:
		return
	facing = f
	var loose := false
	for p in _all_parts():
		if not p.driven and p.attached:
			loose = true
			var t := p.global_transform
			p.set_facing(f)
			p.global_transform = Transform2D(-t.get_rotation(), Vector2(2.0 * root_pos.x - t.origin.x, t.origin.y))
	if loose:
		_apply_pose(0.0)
		for j in joints:
			_pin(j)

## Mirrors a corpse (all loose parts) about the vertical line x: the fireman's
## carry turns it to face the carrier's back. Pins are rebuilt (their anchors are fixed).
func mirror_corpse(x: float) -> void:
	facing = -facing
	for p in _all_parts():
		if not is_instance_valid(p) or p.driven:
			continue
		var t := p.global_transform
		p.set_facing(facing)
		p.global_transform = Transform2D(-t.get_rotation(), Vector2(2.0 * x - t.origin.x, t.origin.y))
		p.linear_velocity.x = -p.linear_velocity.x
		p.angular_velocity = -p.angular_velocity
	for j in joints:
		_pin(j)

func _all_parts() -> Array[BodyPart]:
	var all := parts.duplicate()
	all.append_array(pieces)
	return all

## Called by bullets (vel in px/s). Returns BodyPart.take_hit's info.
## pj: projectile / blade parameters (Weapons.proj; empty = the 5.56 bullet), plus dmg = hemorrhage
## factor for edged hits (an arrow or a blade deposits little energy but cuts: it bleeds).
func on_part_hit(part: BodyPart, point: Vector2, vel: Vector2, pj: Dictionary = {}) -> Dictionary:
	var info := part.take_hit(point, vel, pj)
	var pm: float = pj.get("m", Bullet.MASS)
	var gain: float = pj.get("gain", Bullet.IMPACT_GAIN)
	var dir := vel.normalized()
	var hm: int = info["helmet"]
	if hm != Armor.NONE:
		Game.blood.sparks(point, -dir)
		var jh: Vector2 = (vel - (info["vel"] as Vector2)) * pm
		if hm != Armor.PIERCE and Game.roll("knock", Armor.KNOCK_P):
			helmet = false
			part.queue_redraw()
			Armor.knock_off(part, jh)
		if OS.is_debug_build() and Game.flag("lab"):
			print("[autotest] helmet ", ["none", "stop", "glance", "pierce"][hm], " on=", helmet)
		if hm != Armor.PIERCE:
			if alive:
				_flinch(part, point, jh)
			return info
	var exited: bool = not info["stopped"]
	var exit_p: Vector2 = info["exit"]
	var organs: int = info["organs"]
	var blood := Game.blood
	# entry: small back-spatter; exit: bigger spray along travel direction
	blood.spray(point, -dir.rotated(randf_range(-0.4, 0.4)), 0.35, 4)
	blood.add_bleeder(part, point, -dir, 8.0, 3.0)
	if exited:
		blood.spray(exit_p, dir, 1.0, 16)
		blood.add_bleeder(part, exit_p, dir.rotated(randf_range(-0.6, 0.6)), 14.0, 4.0)
	if organs & (1 << Anatomy.BRAIN):
		blood.add_bleeder(part, point, Vector2.DOWN, 5.0, 9.0, Blood.BRAIN, 0.25)
		if exited:   # brain matter sprays out along the bullet, then oozes
			blood.spray(exit_p, dir, 1.0, 14, Blood.BRAIN)
			blood.add_bleeder(part, exit_p, dir, 6.0, 10.0, Blood.BRAIN, 0.3)
	if organs & (1 << Anatomy.HEART):
		blood.spray(exit_p if exited else point, dir if exited else -dir, 1.0, 18)
		blood.add_bleeder(part, point, -dir, 32.0, 9.0, Blood.BLOOD, 2.4, self)
		if exited:
			blood.add_bleeder(part, exit_p, dir, 36.0, 9.0, Blood.BLOOD, 2.6, self)
	if organs & (1 << Anatomy.LUNG):
		blood.spray(exit_p if exited else point, dir, 0.6, 8, Blood.FROTH)
		blood.add_bleeder(part, point, -dir, 10.0, 7.0, Blood.FROTH, 0.6)
		if exited:
			blood.add_bleeder(part, exit_p, dir, 12.0, 7.0, Blood.FROTH, 0.7)
	if organs & (1 << Anatomy.GUT) and guts < 2 and (info["channel"] or Game.roll("spill", 0.5)):
		if Game.gore.spill(part, exit_p if exited else point, dir):
			guts += 1
	var collapse := false
	for bh in info["bones"]:
		var lp: Vector2 = bh[0]
		Game.gore.fragments(part.seg_global(lp), (info["vel"] as Vector2).normalized() if exited else -dir,
			10 if info["shatter"] else 3, info["shatter"])
		var axial_bone: bool = bh[1] == (1 if part.kind == "head" else 0)
		if axial_bone and part.kind in Anatomy.SPLITTABLE:
			_fracture.call_deferred(part, part.axial(lp), info["channel"], dir)
		collapse = collapse or part.kind == "pelvis"
		if part.kind in ["thigh", "shin"]:   # round 7: a broken leg buckles (down on a knee), not a collapse
			_kneel_t = maxf(_kneel_t, randf_range(1.5, 2.5))
	if info["spine"] or organs & (1 << Anatomy.BRAIN):
		collapse = true
	_check_sever(part, dir)
	if alive and brain:
		brain.hurt()
	if alive and part.attached:
		health -= float(info["energy"]) * DMG_PER_J * HEALTH_MULT[part.kind] * float(pj.get("dmg", 1.0))
		if organs & (1 << Anatomy.HEART) and heart_t <= 0.0:
			heart_t = randf_range(0.6, 1.5)   # seconds of consciousness after a torn heart
		var j: Vector2 = (vel - (info["vel"] as Vector2)) * pm * gain
		if collapse or health <= 0.0:
			die(part, point, j)
		elif ko > 0.0:
			pass   # (unconscious: the ragdoll took the momentum)
		else:
			_flinch(part, point, j)
			_wound_guard(part, point)
	if OS.is_debug_build() and (Game.player.autotest or Game.flag("lab")):
		print("[autotest] hit ", part.name, " E=", roundi(info["energy"]), "J exit=", exited, " channel=", info["channel"],
			" bones=", info["bones"].size(), " shatter=", info["shatter"], " organs=", organs, " hp=", roundi(health))
	return info

## Living hit reaction: angular impulse r x J on the segment (I = m L^2 / 3 about
## its joint), 30% passed to the parent, plus a reflexive step back.
func _flinch(part: BodyPart, point: Vector2, j: Vector2) -> void:
	var i := part.idx
	var r := point - part.seg_global(Vector2.ZERO)
	var len := maxf(8.0, float(S.SEG[i][4]) * S.H)
	var gain := 1.0 if S.is_limb(i) else REACT_GAIN   # limbs: real angular impulse; trunk/head: + startle flinch
	var real := r.cross(j) / (S.mass(i) * len * len / 3.0) * gain * facing   # world -> rig sense
	# trunk + head thrown away from the shot (rig sense: + = backwards when hit from the front)
	var back := -signf(j.x) * facing * TRUNK_KICK
	# limbs turn the real way (r x J); a trunk/head hit always reads as a recoil away from the
	# shot, so a hit above or below the centre can't cancel the startle kick
	var sense := signf(real if real != 0.0 else 1.0) if S.is_limb(i) else signf(back if back != 0.0 else 1.0)
	var dw := sense * clampf(maxf(absf(real), REACT_MIN), 0.0, REACT_W_MAX)
	_react_w[i] += dw
	if i > 0:
		_react_w[S.PARENT[i]] += dw * 0.3   # the joint passes some of it to the parent
	for k in [S.SPINE, S.CHEST, S.HEAD]:
		_react_w[k] += back * (0.5 if k == S.SPINE else 1.0)
	var k := clampf(j.length() / (11.0 * S.PPM), 0.6, 2.5)   # (1 = a 5.56 round with IMPACT_GAIN)
	kb = clampf(kb + signf(j.x) * STEP_BACK * k, -4.0 * S.PPM, 4.0 * S.PPM)
	stagger = STAGGER * clampf(k, 1.0, 2.0)
	if OS.is_debug_build() and Game.arg("qa") != "":
		print("[event] flinch ", part.name, " dw=", snappedf(dw, 0.01), " kb=", roundi(kb))

func die(hit_part: BodyPart, point: Vector2, j: Vector2) -> void:
	if not alive:
		return
	alive = false
	ko = 0.0
	_gu_t = -1.0
	_drop()
	for p in _all_parts():
		if p.driven:
			_release(p)
	for i in range(1, S.COUNT):
		_link(i)
	if hit_part:
		hit_part.apply_impulse(j, point - hit_part.global_position)   # the real bullet momentum
		var away := Vector2(signf(j.x), 0.0)
		for i in [S.CHEST, S.HEAD, S.SPINE]:
			parts[i].apply_central_impulse(away * DEATH_SHOVE * parts[i].mass)
	Game.main.on_enemy_killed(self)

## Hands a driven part to physics with its animated velocity.
func _release(p: BodyPart) -> void:
	p.driven = false
	p.freeze = false
	p.collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	p.linear_velocity = _lin[p.idx] + Vector2(kb, 0.0)
	p.angular_velocity = _ang[p.idx]

## Pins segment i to the distal piece of its parent (once).
func _link(i: int) -> void:
	if _linked[i]:
		return
	_linked[i] = 1
	var lim: Vector2 = S.SEG[i][5] * (PI / 180.0)
	_joint(tip[S.PARENT[i]], parts[i], S.OFF[i], lim.x, lim.y, false)

func _joint(a: BodyPart, b: BodyPart, la: Vector2, lo: float, hi: float, hinge: bool) -> Joint:
	var j := Joint.new()
	j.a = a
	j.b = b
	j.la = la
	j.lo = lo
	j.hi = hi
	j.hinge = hinge
	_pin(j)
	joints.append(j)
	return j

func _pin(j: Joint) -> void:
	if j.pin:   # out of the physics space now (a queued pin would act one more step with stale anchors)
		if j.pin.is_inside_tree():
			j.pin.get_parent().remove_child(j.pin)
		j.pin.queue_free()
	j.prev = j.b.global_rotation - j.a.global_rotation
	j.rel = wrapf(j.prev, -PI, PI)
	# an arm swung right round sits at +-180 deg: take the turn that is inside its range
	var lo := j.lo if facing > 0.0 or j.hinge else -j.hi
	var hi := j.hi if facing > 0.0 or j.hinge else -j.lo
	if j.rel > hi and j.rel - TAU >= lo - 0.3:
		j.rel -= TAU
	elif j.rel < lo and j.rel + TAU <= hi + 0.3:
		j.rel += TAU
	j.pin = PinJoint2D.new()
	j.pin.global_position = j.a.seg_global(j.la)
	j.pin.disable_collision = true
	add_child(j.pin)
	j.pin.node_a = j.pin.get_path_to(j.a)
	j.pin.node_b = j.pin.get_path_to(j.b)

## Bone broken at axial s of part: split the segment there. The distal piece
## hangs on a floppy hinge (broken bone), or falls free when the flesh is
## destroyed across the whole cut (amputation / decapitation).
func _fracture(part: BodyPart, s: float, channel: bool, dir: Vector2) -> void:
	if not is_instance_valid(part):
		return
	var length := float(S.SEG[part.idx][4]) * S.H
	if s <= maxf(part.lo, 0.0) + 2.5 or s >= minf(part.hi, length) - 2.5:
		return   # too close to a joint or an existing cut: just a crack
	if not Game.gore.claim_piece():
		return
	var piece := part.split(s)
	piece.name = "%s_piece" % part.name
	add_child(piece)
	piece.place(part.seg_xform())
	piece.linear_velocity = _lin[part.idx] if part.driven else part.linear_velocity
	piece.angular_velocity = _ang[part.idx] if part.driven else part.angular_velocity
	pieces.append(piece)
	Game.gore.track_piece(piece)
	_prev[part.idx] = part.global_transform   # its centroid moved: no fake velocity spike
	for j in joints:   # joints beyond the cut now hold the new piece; the rest re-anchor (part's centroid moved)
		if j.a == part and j.at() > s:
			j.a = piece
		if j.a == piece or j.a == part or j.b == part:
			_pin(j)
	if tip[part.idx] == part:
		tip[part.idx] = piece
	var la := Vector2(0.0, s * part.axis)
	_joint(part, piece, la, -BROKEN_LIMIT, BROKEN_LIMIT, true)
	piece.attached = part.attached
	if part.kind == "head" and alive:
		die(part, piece.global_position, Vector2.ZERO)
	# everything distal of the break is no longer animated
	var sub := PackedByteArray()
	sub.resize(S.COUNT)
	sub[part.idx] = 1
	for i in range(part.idx + 1, S.COUNT):
		if sub[S.PARENT[i]]:
			sub[i] = 1
			parts[i].attached = piece.attached
			if parts[i].driven:
				_release(parts[i])
			_link(i)
	if channel and part.cut_across(s):
		_check_sever(part, dir)

## A heavy edge (sword, axe) with enough energy goes through a limb / the neck: the bone
## breaks at the contact and the cut channel severs it (J needed per segment, a rough
## fit of the real figures: a hand ~60 J, a neck ~200 J, a thigh beyond any hand-swung blade).
const CHOP_J := {"hand": 60.0, "forearm": 140.0, "upperarm": 220.0, "shin": 230.0, "head": 200.0, "thigh": 450.0}
func chop(part: BodyPart, point: Vector2, dir: Vector2, e: float) -> bool:
	if not part.kind in CHOP_J or e < float(CHOP_J[part.kind]) or not part.attached:
		return false
	var s := part.axial(part.seg_local(point))
	if part.kind == "head":   # through the neck
		s = 0.04 * S.H
	_fracture.call_deferred(part, clampf(s, maxf(part.lo, 0.0) + 3.0, minf(part.hi, float(S.SEG[part.idx][4]) * S.H) - 3.0), true, dir)
	return true

## Severs any broken joint of part whose cut is crossed by a torn channel.
func _check_sever(part: BodyPart, dir: Vector2) -> void:
	for k in range(joints.size() - 1, -1, -1):
		var j := joints[k]
		if not j.hinge or (j.a != part and j.b != part):
			continue
		var s := j.at()
		if not j.a.cut_across(s) and not j.b.cut_across(j.b.lo):
			continue
		var stump := j.a.seg_global(j.la)
		j.pin.queue_free()
		joints.remove_at(k)
		_detach(j.b)
		Game.blood.spray(stump, dir.rotated(-0.5), 1.0, 22)
		Game.blood.add_bleeder(j.a, stump, (stump - j.a.global_position).normalized(), 26.0, 6.0)
		Game.blood.add_bleeder(j.b, stump, (stump - j.b.global_position).normalized(), 18.0, 3.0)
		j.b.apply_central_impulse(dir * 0.5 * S.PPM * j.b.mass)
		if j.b.kind == "head" and alive:
			die(j.a, stump, Vector2.ZERO)

## Marks a severed piece and everything still pinned beyond it as detached.
func _detach(p: BodyPart) -> void:
	p.attached = false
	for j in joints:
		if j.a == p and j.b.attached:
			_detach(j.b)

## Called by Gore when the global piece cap recycles one of ours.
func remove_piece(p: BodyPart) -> void:
	for k in range(joints.size() - 1, -1, -1):
		if joints[k].a == p or joints[k].b == p:
			joints[k].pin.queue_free()
			joints.remove_at(k)
	pieces.erase(p)
	for i in S.COUNT:
		if tip[i] == p:
			tip[i] = parts[i]
	p.queue_free()

const RAGDOLL_W_MAX := 40.0   # rad/s
const RAGDOLL_V_MAX := 2500.0  # px/s (36 m/s: far above anything a body reaches here)
const LIMIT_GAIN := 14.0
const LIMITS_FREE_T := 2.5      # s after death; below this the falling body keeps its joints in range
const LIMITS_FREE_V := 250.0    # px/s: a corpse slower than this is just lying there (see _limits_needed)
const LIMIT_W := 12.0   # rad/s: fastest a joint limit pushes back (stiffer = unstable on the web's float32)

## Joint limits on a ragdoll are a hand-made velocity/position controller. It is right while the body
## falls, is carried or flies, but against a floor contact it never settles: it pumps energy into a lying
## corpse (and, with the contact friction, drags it across the floor for ever, and it can't sleep).
## So once a corpse has fallen (LIMITS_FREE_T) and is slow (LIMITS_FREE_V), and nobody holds it, only
## gravity, contacts and the pin joints act: it comes to rest and the physics engine puts it to sleep.
func _limits_needed() -> bool:
	if dead_time < LIMITS_FREE_T:
		return true
	var g := Game.player.grab if Game.player else null
	for p in parts:
		if not is_instance_valid(p):
			continue
		if p.linear_velocity.length_squared() > LIMITS_FREE_V * LIMITS_FREE_V or (g and g.mode != Grab.NONE and g.bodies.has(p)):
			return true
	return false

func _enforce_limits() -> void:
	for j in joints:
		var a := j.a
		var b := j.b
		if (a.freeze or a.sleeping) and (b.freeze or b.sleeping):
			continue
		# unwrapped relative angle: a limb swung past +-180 deg is still pushed back the short way
		var now := b.global_rotation - a.global_rotation
		j.rel += wrapf(now - j.prev, -PI, PI)
		j.prev = now
		var lo := j.lo if facing > 0.0 or j.hinge else -j.hi
		var hi := j.hi if facing > 0.0 or j.hinge else -j.lo
		var relw := b.angular_velocity - a.angular_velocity
		var target := relw * (0.97 if j.hinge else 0.94)   # passive muscle/ligament damping
		var err := 0.0
		if j.rel > hi:
			err = j.rel - hi
			target = minf(target, maxf(-err * LIMIT_GAIN, -LIMIT_W))
		elif j.rel < lo:
			err = j.rel - lo
			target = maxf(target, minf(-err * LIMIT_GAIN, LIMIT_W))
		var dw := target - relw
		if (absf(dw) > 0.02 or err != 0.0):   # (a deadband: bodies at rest must be left alone so they can sleep)
			# spin both bodies about the joint (not their centres of mass) so the pin is not fought
			var anchor := a.seg_global(j.la)
			if a.freeze:
				_spin(b, dw, anchor)
			else:
				var wb := dw * a.mass / (a.mass + b.mass)
				var va := a.linear_velocity
				var vb := b.linear_velocity
				_spin(b, wb, anchor)
				_spin(a, wb - dw, anchor)
				# an internal torque must not push the pair anywhere: take back the net linear momentum
				# it created (spinning each about the joint moves both centres of mass, a ratchet that
				# slowly dragged lying corpses across the floor)
				var dp := (a.linear_velocity - va) * a.mass + (b.linear_velocity - vb) * b.mass
				var dv := dp / (a.mass + b.mass)
				a.linear_velocity -= dv
				b.linear_velocity -= dv
		# position-level projection for large violations: rotate the child about its joint back towards range
		# (capped per step: a big jump would tear the child's own pins and the chain can blow up)
		if absf(err) > 0.15:
			var lb := _anchor_b(j)
			var pa := b.seg_global(lb)
			var c := clampf(err * 0.3, -0.06, 0.06)
			var mid0 := (a.global_position * a.mass + b.global_position * b.mass) / (a.mass + b.mass)
			b.global_rotation -= c
			b.global_position += pa - b.seg_global(lb)
			if not a.freeze:   # keep the pair's centre of mass where it was
				var shift := mid0 - (a.global_position * a.mass + b.global_position * b.mass) / (a.mass + b.mass)
				a.global_position += shift
				b.global_position += shift
			j.rel -= c
			j.prev -= c

## Adds angular velocity dw to body b about world point p (keeps p's velocity).
static func _spin(b: RigidBody2D, dw: float, p: Vector2) -> void:
	var r := p - b.global_position
	b.angular_velocity += dw
	b.linear_velocity += Vector2(dw * r.y, -dw * r.x)

## QA helper: worst joint separation (px) and worst limit violation (deg).
func joint_report() -> Vector2:
	var sep := 0.0
	var viol := 0.0
	for j in joints:
		var lo := j.lo if facing > 0.0 or j.hinge else -j.hi
		var hi := j.hi if facing > 0.0 or j.hinge else -j.lo
		sep = maxf(sep, j.a.seg_global(j.la).distance_to(j.b.seg_global(_anchor_b(j))))
		viol = maxf(viol, maxf(j.rel - hi, lo - j.rel))
	return Vector2(sep, rad_to_deg(viol))

static func _anchor_b(j: Joint) -> Vector2:
	return Vector2(0.0, j.b.lo * j.b.axis) if j.hinge else Vector2.ZERO

# ---- Round 8: the player's moves for the AI. EnemyAI (brain) thinks at ~10 Hz and leaves intents
# here (mv, running, crouching, face, look, fire_on, drop_ok); the body carries them out every frame
# with the same mocap / procedural layers the player uses: walk, run (RUN clip), jump with a tucked
# front flip (TUCK), ledge climb (CLIMB clip, hands on the edge, feet up the wall), crouch, punch
# and kick (CMU 86_01), weapon swings and gunfire with the fists on the grips (Armory.hold), a
# grab-and-throw, picking up dropped weapons. Knock-outs and hit reactions as before.
const RUN_SPEED := 3.4 * S.PPM        # (the player runs 4.5 m/s: he can get away)
const CLIMB_T := 1.1
const STRIKE_DMG := [0.0, 9.0, 14.0]  # punch, kick (the player has 100)
const WPN_DMG := [12.0, 10.0, 5.0, 22.0, 16.0, 22.0, 26.0, 20.0]   # per hit, by Weapons index (shotgun: per pellet)
const AI_FIRE_SLOW := 2.4             # x the weapon's interval between an enemy's shots
const AI_SPREAD := 0.075              # rad of extra scatter
const GRAB_T := 1.0
var brain: EnemyAI
var mv := 0.0                         # intents (set by the brain)
var running := false
var crouching := false
var face := 0.0
var look := Vector2.INF
var fire_on := false
var drop_ok := false
var arms: Armory                      # weapon (null: fists)
var wpn := -1
var aim := Vector2.LEFT               # world, unit
var melee := 0                        # 1 punch, 2 kick, 3 weapon swing, 4 grab + throw
var melee_t := 0.0
var air := false
var flip := 0.0                       # front flip angle (rad)
var climb_t := -1.0
var stuck := false                    # walking into something too tall to hop
var holding := false                  # has the player in a grab
var shots := 0                        # QA
var hits := 0                         # QA: blows / swings that landed on the player
var _flip_w := 0.0
var _vx := 0.0
var _run_w := 0.0
var _run_ph := 0.0
var _crouch_w := 0.0
var _struck := false
var _cl_from := Vector2.ZERO
var _cl_edge := Vector2.ZERO
var _held := {}
var _gun: Node2D
var _gfrom := Vector2.ZERO
var _gto := Vector2.ZERO
var _tip_was := Vector2.INF
var _flash := 0.0
var _recoil := 0.0

func give_weapon(w: int) -> void:
	wpn = w
	arms = Armory.new(null)
	arms.cur = w
	arms.cd = 0.3
	if _gun == null:
		_gun = Node2D.new()
		_gun.z_index = 3
		_gun.z_as_relative = false
		_gun.draw.connect(func() -> void: PlayerRig.draw_weapon(_gun, wpn, _gfrom, _gto, facing, arms.draw if arms else 0.0, _flash, false))
		add_child(_gun)
	_gun.visible = true
	_gun.queue_redraw()

func take_pickup(p: Pickup) -> void:
	give_weapon(p.wpn)
	p.queue_free()

## Lets go of the weapon (killed / knocked out): it falls as a Pickup.
func _drop() -> void:
	parts[S.R_HAND].fist = false
	parts[S.L_HAND].fist = false
	holding = false
	if arms == null or _gun == null:
		return
	if Game.level and Game.level.props:
		Game.level.props.add_child(Pickup.make(wpn, _gfrom, _gto, Vector2(kb, -60.0)))
	arms = null
	wpn = -1
	_gun.visible = false

func muzzle_pos() -> Vector2:
	return _gto if arms else root_pos

func weapon_kind() -> String:
	return arms.w()["kind"] if arms else ""

## Player feet while held in a grab.
func hold_point() -> Vector2:
	return root_pos + Vector2(facing * 0.4 * S.H, -2.0)

func jump(flip_it: bool) -> void:
	if air or climb_t >= 0.0:
		return
	air = true
	vy = -Player.JUMP_V
	root_pos.y -= 2.0
	if flip_it and (arms == null or weapon_kind() == "melee"):
		_flip_w = TAU / (2.0 * Player.JUMP_V / Game.GRAVITY * 0.9)
		flip = 0.001

func start_climb(edge: Vector2) -> void:
	if climb_t >= 0.0 or air:
		return
	_set_facing(signf(edge.x - root_pos.x))
	climb_t = 0.0
	melee = 0
	_cl_from = root_pos
	_cl_edge = edge
	_vx = 0.0
	if OS.is_debug_build() and Game.arg("qa") != "":
		print("[event] enemy climbs at ", edge.round())

## 1 punch, 2 kick, 3 swing the melee weapon, 4 grab and throw.
func start_melee(k: int) -> void:
	if melee != 0 or air or climb_t >= 0.0:
		return
	melee = k
	melee_t = 0.0
	_struck = false
	if k == 3 and arms:
		arms.swing_t = 0.0
		_tip_was = Vector2.INF

func _body_step(space: PhysicsDirectSpaceState2D, delta: float) -> void:
	_flash = maxf(0.0, _flash - delta * 12.0)
	_recoil = move_toward(_recoil, 0.0, delta * 6.0)
	stagger = move_toward(stagger, 0.0, delta)
	if _gu_t < 0.0:
		brain.step(delta)
	var v := 0.0
	if climb_t >= 0.0:
		_climb_step(delta)
	elif _gu_t < 0.0 and _kneel < 0.3:
		var f := face if face != 0.0 else signf(mv)
		if f != 0.0 and melee == 0 and not air:
			_set_facing(f)
		_crouch_w = move_toward(_crouch_w, 1.0 if crouching and not running and melee == 0 else 0.0, delta * 4.0)
		if melee != 0:
			_melee_step(delta)
		_weapon_step(delta)
		stuck = false
		if mv != 0.0 and melee != 2 and melee != 4 and not holding:
			var dir := signf(mv)
			v = mv * (RUN_SPEED if running else WALK_SPEED) * (1.0 - 0.6 * _crouch_w)
			if not air:
				if _blocked(space, dir):
					if _low(space, dir):
						jump(false)
					elif not _vault(space, dir):
						v = 0.0
						stuck = true
				elif not drop_ok and not _cast(space, Vector2(dir * 30.0, -10), Vector2(dir * 30.0, 70)):
					v = 0.0   # a drop ahead
	_vx = lerpf(_vx, v, clampf(delta * (2.0 if air else 6.0), 0.0, 1.0)) * (0.4 if stagger > 0.0 else 1.0)
	amp = minf(absf(_vx) / WALK_SPEED, 1.0)
	_run_w = move_toward(_run_w, 1.0 if absf(_vx) > 1.6 * WALK_SPEED and not air else 0.0, delta * 5.0)
	var dx := _vx * delta + kb * delta
	kb = move_toward(kb, 0.0, 300.0 * delta)
	if (kb != 0.0 and _blocked(space, signf(kb))) or (_vx != 0.0 and air and _blocked(space, signf(_vx))):
		kb = 0.0
		dx = 0.0
	if climb_t < 0.0:
		root_pos.x += dx
	phase += _vx * facing * delta / Pose.stride(amp)
	_run_ph += absf(_vx) * delta / (MocapData.RUN_STRIDE * S.H)
	if climb_t < 0.0:
		var fall := vy
		if vy >= 0.0 and _cast(space, Vector2(0, -12 if air else -30), Vector2(0, 40)):
			root_pos.y = _hit_y
			vy = 0.0
			if air:
				air = false
				flip = 0.0
				_pose.land(fall)
		else:
			air = true
			vy += Game.GRAVITY * delta
			root_pos.y += vy * delta
			if flip != 0.0:
				flip = minf(flip + _flip_w * delta, TAU)
	_breath += delta

## Something at knee height only (a crate, a step, a low table): hop it.
func _low(space: PhysicsDirectSpaceState2D, dir: float) -> bool:
	for y in [-45.0, -75.0, -110.0]:
		_block_q.from = root_pos + Vector2(0, y)
		_block_q.to = root_pos + Vector2(dir * BLOCK_REACH * 2.0, y)
		if not space.intersect_ray(_block_q).is_empty():
			return false
	return true

## Something waist to head high in the way (a planter, a desk, a counter) with room on top: climb
## onto it (as a ledge).
func _vault(space: PhysicsDirectSpaceState2D, dir: float) -> bool:
	var x := root_pos.x + dir * (BLOCK_REACH + 8.0)
	_ray.from = Vector2(x, root_pos.y - Level.CLIMB_MAX)
	_ray.to = Vector2(x, root_pos.y - 4.0)
	var top := space.intersect_ray(_ray)
	if top.is_empty() or (top["normal"] as Vector2).y > -0.7:
		return false
	var ty: float = top["position"].y
	_ray.from = Vector2(root_pos.x, ty + 6.0)
	_ray.to = Vector2(x + dir * 8.0, ty + 6.0)
	var face := space.intersect_ray(_ray)
	_ray.from = Vector2(x, ty - 4.0)
	_ray.to = Vector2(x, ty - 0.95 * S.H)
	if face.is_empty() or not space.intersect_ray(_ray).is_empty():
		return false
	start_climb(Vector2(face["position"].x, ty))
	return true

func _climb_step(delta: float) -> void:
	climb_t += delta
	var u := clampf(climb_t / CLIMB_T, 0.0, 1.0)
	var to := Vector2(_cl_edge.x + facing * 16.0, _cl_edge.y)
	root_pos = Vector2(lerpf(_cl_from.x, to.x, smoothstep(0.45, 1.0, u)), lerpf(_cl_from.y, to.y, smoothstep(0.0, 0.62, u)))
	if u >= 1.0:
		climb_t = -1.0
		vy = 0.0
		air = false

## Rig-space (facing right, from root_pos) point of a world point.
func _rp(w: Vector2) -> Vector2:
	return Vector2((w.x - root_pos.x) * facing, w.y - root_pos.y)

func _melee_step(delta: float) -> void:
	melee_t += delta
	var pl := Game.player
	match melee:
		1, 2:
			var dur := Player.PUNCH_T if melee == 1 else Player.KICK_T
			var st: float = (MocapData.PUNCH_STRIKE if melee == 1 else MocapData.KICK_STRIKE) * dur
			if not _struck and melee_t >= st:
				_struck = true
				var tip: Vector2
				if melee == 1:
					tip = root_pos + _pose.pos[S.L_HAND]
				else:
					var f := S.R_FOOT
					tip = root_pos + _pose.pos[f] + Vector2(Pose.TOE.x * facing, Pose.TOE.y).rotated(_pose.rot[f])
				var dir := Vector2(facing, -0.15 if melee == 1 else -0.3).normalized()
				var h := pl.body_hit(tip - dir * 0.12 * S.H, tip + dir * 0.05 * S.H, 0.05 * S.H)
				if not h.is_empty():
					hits += 1
					pl.take_hit(h, dir, STRIKE_DMG[melee], 2, 90.0 if melee == 1 else 220.0)
				_event("%s hit=%s" % ["punch" if melee == 1 else "kick", not h.is_empty()])
			if melee_t >= dur:
				melee = 0
		3:
			if arms == null or arms.swing_t < 0.0:
				melee = 0
		4:
			var reach := melee_t >= 0.35 and melee_t - delta < 0.35
			if reach and not holding:
				var d := pl.global_position - root_pos
				if d.x * facing > 0.0 and absf(d.x) < 0.6 * S.H and absf(d.y) < 30.0 and pl.state <= Player.LAND_STOP and pl.dead_t < 0.0:
					holding = true
					pl.held_by = self
					pl.stun_t = GRAB_T
					_event("grab hold")
			if holding and melee_t >= 0.85:
				holding = false
				hits += 1
				pl.thrown(Vector2(facing * 420.0, -330.0), 0.7)
				pl.take_hit({"seg": S.CHEST, "kind": "chest", "entry": pl.global_position + Vector2(-facing * 0.05 * S.H, -0.7 * S.H)}, Vector2(facing, -0.5).normalized(), 8.0, 2)
				_event("grab throw")
			if melee_t >= GRAB_T:
				holding = false
				melee = 0

func _event(what: String) -> void:
	if OS.is_debug_build() and (Game.main._status or Game.arg("qa") != ""):
		print("[event] enemy ", what, " at=", root_pos.round())

func _weapon_step(delta: float) -> void:
	var sh := root_pos + _pose.pos[S.R_ARM]
	var want := (look - sh).normalized() if look.is_finite() else Vector2(facing, 0.05).normalized()
	if want.x * facing < 0.15:   # (aim stays on the side he faces)
		want = Vector2(facing * 0.15, signf(want.y) * 0.99).normalized()
	aim = Vector2.from_angle(lerp_angle(aim.angle(), want.angle(), clampf(delta * 8.0, 0.0, 1.0)))
	if arms == null:
		return
	var x := arms.w()
	arms.cd -= delta
	var aimed: bool = absf(angle_difference(aim.angle(), want.angle())) < 0.12 and look.is_finite() and (x["kind"] == "melee" or not _ally_in_line())
	match x["kind"]:
		"gun":
			if arms.reload_t > 0.0:
				arms.reload_t -= delta
				if arms.reload_t <= 0.0:
					arms.ammo[arms.cur] = int(x["mag"])
				return
			if fire_on and arms.cd <= 0.0 and aimed and melee == 0:
				if arms.ammo[arms.cur] <= 0:
					arms.reload_t = float(x["reload"]) * (1.3 if not x.get("per_round", false) else 4.0)
					return
				_shoot(x, 1.0)
				arms.ammo[arms.cur] -= 1
				arms.cd = float(x["interval"]) * AI_FIRE_SLOW * (1.0 if x["auto"] else 1.5)
		"bow":
			if fire_on and arms.cd <= 0.0:
				arms.draw = minf(1.0, arms.draw + delta / 0.9)
				if arms.draw >= 1.0 and aimed:
					_shoot(x, 1.0)
					arms.draw = 0.0
					arms.cd = 1.2
			else:
				arms.draw = move_toward(arms.draw, 0.0, delta * 2.0)
		"melee":
			if arms.swing_t >= 0.0:
				arms.swing_t += delta
				var u := arms.swing_t / float(x["t"])
				if u >= 0.3 and u <= 0.72 and not _struck:
					var h := Game.player.body_hit(_gfrom, _gto, 3.0)
					if h.is_empty() and _tip_was.is_finite():
						h = Game.player.body_hit(_tip_was, _gto, 3.0)
					if not h.is_empty():
						_struck = true
						hits += 1
						Game.player.take_hit(h, (_gto - _tip_was).normalized() if _tip_was.is_finite() else Vector2(facing, 0.3), WPN_DMG[wpn],
							2 if x["blade"] == "blunt" else 1, 140.0)
						_event("%s hit" % x["name"])
				_tip_was = _gto
				if u >= 1.0:
					arms.swing_t = -1.0
					melee = 0

## Another living man in the line of fire (he holds fire rather than shoot his mate).
func _ally_in_line() -> bool:
	var end := _gto + aim * _gto.distance_to(look)
	for o in Game.enemies:
		if o != self and o.alive and o.ko <= 0.0 and absf(o.root_pos.x - root_pos.x) < absf(look.x - root_pos.x) + 20.0:
			var q := Geometry2D.get_closest_points_between_segments(_gto, end, o.root_pos, o.root_pos - Vector2(0.0, S.H))
			if q[0].distance_to(q[1]) < 0.4 * S.H:
				return true
	return false

## Fires along the barrel (or looses an arrow): the rounds can hit the player, the shooter's own
## body is excluded; other men are not (they can hit each other).
func _shoot(x: Dictionary, k: float) -> void:
	var dir := (_gto - _gfrom).normalized()
	var sh := root_pos + _pose.pos[S.R_ARM]
	_ray.from = sh
	_ray.to = _gto
	var wall := get_world_2d().direct_space_state.intersect_ray(_ray)
	var from := _gto if wall.is_empty() else (wall["position"] as Vector2) - dir * 2.0
	var ex: Array[RID] = []
	for p in _all_parts():
		ex.append(p.get_rid())
	var pj := Weapons.proj(x) if wpn != Weapons.RIFLE else {}
	for i in int(x["n"]):
		var b := Bullet.new()
		b.pj = pj
		b.hostile = true
		b.dmg = WPN_DMG[wpn]
		b.velocity = dir.rotated(randf_range(-1.0, 1.0) * (float(x["spread"]) + AI_SPREAD)) * float(x["v"]) * k * S.PPM
		b.position = from
		b.exclude = ex.duplicate()
		Game.fx_root.add_child(b)
	shots += 1
	if x["kind"] == "gun":
		_flash = 1.0
		_recoil = 1.2
		arms.rise = 0.0
	EnemyAI.noise(from)
	_event("fires %s" % x["name"])

## Pose layers for the moves (after the gait + reactions, before FK). Returns the hip height
## override for _finish (NAN: feet on the floor).
func _moves_pose() -> float:
	var p := _pose
	var hip_y := -S.HIP_HEIGHT * S.H if air else NAN
	p.lift_w = 0.0
	p.ik = false
	p.hand_abs = false
	p.ik_l = true
	p.kick_leg = false
	p.hand_rot[0] = NAN
	p.hand_rot[1] = NAN
	p.foot_w[0] = 0.0
	p.foot_w[1] = 0.0
	var fist_r := false
	var fist_l := false
	if _run_w > 0.0 and not air:
		p.lift = p.clip(MocapData.RUN, _run_ph, true, _run_w)
		p.lift_w = _run_w
	p.crouch = maxf(p.crouch, _crouch_w * (1.0 - _run_w))
	var aim_r := Vector2(aim.x * facing, aim.y)
	if climb_t >= 0.0:   # (as the player's CLIMB)
		var u := clampf(climb_t / CLIMB_T, 0.0, 1.0)
		p.clip_rel(MocapData.CLIMB, u, false, 1.0, 0.0, true)
		p.lift = Player.HIP_Y
		p.lift_w = 1.0
		p.crouch = 0.0
		hip_y = NAN
		if u < 0.7:
			p.ik = true
			p.hand_abs = true
			p.hand_r = _rp(_cl_edge + Vector2(-facing * 3.0, -2.0))
			p.hand_l = _rp(_cl_edge + Vector2(-facing * 6.0, -2.0))
			fist_r = true
			fist_l = true
		var wall := _cl_edge.x - facing * 5.0
		var scr := 1.0 - smoothstep(0.4, 0.58, u)
		for k in 2:
			var ph := u / 0.55 * 2.0 + 0.5 * k
			var dy := lerpf(0.78, 0.32, clampf(u / 0.55, 0.0, 1.0)) * S.H - 0.1 * S.H * absf(sin(PI * ph))
			p.foot_to[k] = _rp(Vector2(wall, _cl_edge.y + dy))
			p.foot_w[k] = scr
	elif flip != 0.0:   # tucked, opening out over the last fifth
		var fu := flip / TAU
		p.clip_rel(MocapData.TUCK, 0.45 if fu < 0.8 else lerpf(0.45, 0.75, (fu - 0.8) / 0.2), false, 1.0)
		for k in 2:
			var a := S.R_ARM + 3 * k
			p.rot[a] = p.rot[S.CHEST] - 1.9
			p.rot[a + 1] = p.rot[S.R_SHIN + 3 * k] - 0.6
			p.rot[a + 2] = p.rot[a + 1]
		hip_y = Player.HIP_Y
	else:
		var stock := Vector2(0.0, -0.012 * S.H) - aim_r * _recoil * 0.03 * S.H
		if arms:   # fists on the grips (Armory.hold, as the player)
			_held = arms.hold(stock, aim_r, Vector2.ZERO)
			var hw: Array = _held["w"]
			p.ik = true
			p.hand_r = hw[0]
			p.hand_l = hw[1] if hw[1] != null else stock + Vector2(0.07 * S.H, 0.11 * S.H)
			p.hand_rot[0] = _held["r"][0]
			p.hand_rot[1] = _held["r"][1]
			fist_r = true
			fist_l = hw[1] != null
		elif brain.engaged():   # boxer's guard
			p.ik = true
			p.hand_r = Vector2(0.13 * S.H, 0.03 * S.H)
			p.hand_l = Vector2(0.17 * S.H, -0.02 * S.H)
			fist_r = true
			fist_l = true
		p.aim = aim_r
		match melee:
			1, 2:
				var dur := Player.PUNCH_T if melee == 1 else Player.KICK_T
				var u := melee_t / dur
				var w := smoothstep(0.0, Player.MELEE_BLEND, u) * (1.0 - smoothstep(1.0 - Player.MELEE_BLEND, 1.0, u))
				if melee == 1:
					p.melee(MocapData.PUNCH, u, w, 0, true)
					p.ik_l = w < 0.05
					fist_l = true
				else:
					p.melee(MocapData.KICK, u, w, 1 if absf(_vx) < 0.3 * WALK_SPEED else 2, false)
					p.kick_leg = true
					if p.lift_w > 0.0:
						p.lift_w *= 1.0 - w
			4:   # both hands out to the chest, then the heave
				var u := melee_t / GRAB_T
				var w := smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.85, 1.0, u))
				p.ik = true
				p.ik_l = true
				p.hand_r = p.hand_r.lerp(Vector2(0.3 * S.H, 0.12 * S.H - 0.12 * S.H * smoothstep(0.6, 0.85, u)), w)
				p.hand_l = p.hand_l.lerp(Vector2(0.32 * S.H, 0.08 * S.H - 0.12 * S.H * smoothstep(0.6, 0.85, u)), w)
				p.hand_rot[0] = NAN
				p.hand_rot[1] = NAN
				fist_r = false
				fist_l = false
				p.crouch = maxf(p.crouch, 0.3 * w)
	parts[S.R_HAND].fist = fist_r
	parts[S.L_HAND].fist = fist_l
	return hip_y

## Weapon line in the world after FK: the near grip sits in the near fist (as the player's).
func _weapon_line(fr: Transform2D) -> void:
	if arms == null or _held.is_empty() or _gun == null:
		return
	var fl := Vector2(facing, 1.0)
	var sh := root_pos + _pose.pos[S.R_ARM]
	var want := sh + (_held["g"][0] as Vector2) * fl
	var fist := root_pos + _pose.pos[S.R_HAND] + Vector2(0.0, BodyDraw.FIST_C).rotated(_pose.rot[S.R_HAND])
	var sft := fist - want if _pose.ik else Vector2.ZERO
	_gfrom = fr * (sh + (_held["from"] as Vector2) * fl + sft)
	_gto = fr * (sh + (_held["to"] as Vector2) * fl + sft)
	_gun.queue_redraw()
