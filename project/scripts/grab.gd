class_name Grab
extends RefCounted
## One generic rule for picking things up: any loose RigidBody2D in the
## "grabbable" group (furniture, wood pieces, knocked-off helmets) or any
## un-driven BodyPart (corpses, severed parts) within reach of the hands.
## What you get depends only on the connected mass:
##   < 6 kg          ONE hand  - dangles from the free hand on a pin joint; the
##                               rifle stays in the trigger hand (aim + fire);
##   ragdoll >= 6 kg SHOULDER  - fireman's carry: the pelvis lies across the
##                               shoulder, held (kinematic) belly-down with its
##                               spine pointing behind you, so the torso and arms
##                               hang down your back and the legs down your front
##                               (the hip and spine joints fold the body over).
##                               It cannot spin; the limbs swing with your gait.
##                               The corpse is mirrored to face your back, and again
##                               whenever you turn round. Rifle slung;
##   object >= 6 kg  TWO hands - held in front (kinematic); rifle slung.
## Throwing is limited by real human throwing work (THROW_E): v = sqrt(2E/m),
## so a 5 kg head flies ~9 m/s while an 80 kg body manages ~2 m/s.

enum { NONE, ONE, TWO, SHOULDER }
const H := SkeletonDef.H
const PPM := SkeletonDef.PPM
const ONE_HAND_MAX := 6.0         # kg
const CARRY_MAX := 95.0           # kg
const REACH := 0.42 * H           # px around the hands
const THROW_E := 200.0            # J at full draw (strong overarm/whole-body throw)
const THROW_V_MAX := 18.0 * PPM   # px/s
const LIFT_T := 0.3               # s to bring a body up to the hand / shoulder
const HIT_WINDOW := 1.5           # s a thrown body counts as a projectile
const CARRY_W_MAX := 25.0         # rad/s and px/s caps on carried limbs (relative to the carrier)
const CARRY_V_MAX := 700.0
const ARM_MIN_MASS := 4.0         # kg: heavier thrown parts hit enemies on their own
const CARRY_BACK := 0.02          # (x H) pelvis behind the shoulder line, so the trunk hangs down the back
const CARRY_TILT := 0.5           # rad the carried pelvis tips down behind you
const CARRY_DAMP := 6.0           # angular damping on carried limbs (they swing, not flail)
const HOLD_K := 14.0              # 1/s: the carrier's arm round the legs / back steadies the drape
## carried drape (direction of each segment, facing-forward space: +x = in front of the carrier)
## (only the legs: the trunk just hangs by gravity within its joint limits)
const DRAPE := {SkeletonDef.R_THIGH: Vector2(0.45, 1.0), SkeletonDef.L_THIGH: Vector2(0.55, 1.0),
	SkeletonDef.R_SHIN: Vector2(0.0, 1.0), SkeletonDef.L_SHIN: Vector2(0.05, 1.0)}

var player: Player
var mode := NONE
var body: RigidBody2D             # the body that was grabbed (pinned / carried)
var bodies: Array[RigidBody2D] = []   # everything that moves with it (ragdoll)
var mass := 0.0
var _anchor: StaticBody2D
var _pin: PinJoint2D
var _lift := 0.0
var _damp := {}                   # body -> [linear_damp, angular_damp] before the carry
var _side := 0.0                  # facing the carry was arranged for
var _q := PhysicsShapeQueryParameters2D.new()
var _circle := CircleShape2D.new()

func _init(p: Player) -> void:
	player = p
	_circle.radius = REACH
	_q.shape = _circle
	_q.collision_mask = Game.LAYER_PROP | Game.LAYER_ENEMY

static func can_grab(c: Object) -> bool:
	if c is BodyPart:   # corpses and severed pieces (not a living enemy's dangling limb)
		var bp := c as BodyPart
		return not bp.driven and (not bp.enemy.alive or bp.enemy.ko > 0.0 or not bp.attached)
	return c is RigidBody2D and (c as Node).is_in_group("grabbable")

## Everything physically joined to b (a corpse, a limb with its hand...).
static func connected(b: RigidBody2D) -> Array[RigidBody2D]:
	var out: Array[RigidBody2D] = [b]
	if b is BodyPart:
		for p in (b as BodyPart).enemy.connected(b as BodyPart):
			if p != b:
				out.append(p)
	return out

## Tries to pick up the nearest grabbable body around world point hand.
func try_grab(hand: Vector2) -> bool:
	_q.transform = Transform2D(0.0, hand)
	var best: RigidBody2D = null
	var bd := INF
	for r in player.get_world_2d().direct_space_state.intersect_shape(_q, 16):
		var c: Object = r["collider"]
		if can_grab(c):
			var d := (c as Node2D).global_position.distance_to(hand)
			if d < bd:
				bd = d
				best = c
	if best == null:
		return false
	var group := connected(best)
	var m := 0.0
	for b in group:
		m += b.mass
	if m > CARRY_MAX:
		return false
	body = best
	bodies = group
	mass = m
	if best is BodyPart and m >= ONE_HAND_MAX:   # carry a ragdoll by the hips
		mode = SHOULDER
		var hips := _hips(group)
		if hips:
			body = hips
	else:
		mode = ONE if m < ONE_HAND_MAX else TWO
	for b in bodies:
		b.add_collision_exception_with(player)
		player.add_collision_exception_with(b)
		b.freeze = false
		b.sleeping = false
	_lift = 0.0
	if mode == TWO or mode == SHOULDER:
		body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
		body.freeze = true
		if mode == SHOULDER:
			_side = 0.0
			for b in bodies:
				_damp[b] = [b.linear_damp, b.angular_damp]
				b.angular_damp = CARRY_DAMP
				b.linear_damp = 0.5
	else:
		_anchor = StaticBody2D.new()
		_anchor.collision_layer = 0
		_anchor.collision_mask = 0
		_anchor.add_to_group("persist")
		Game.fx_root.add_child(_anchor)
		_anchor.global_position = body.global_position
		_pin = PinJoint2D.new()
		_pin.disable_collision = true
		_pin.softness = 0.0
		_anchor.add_child(_pin)
		_pin.node_a = _pin.get_path_to(_anchor)
		_pin.node_b = _pin.get_path_to(body)
	player._event("grab mode=%s mass=%.1f" % [["none", "one-hand", "two-hand", "shoulder"][mode], mass])
	return true

static func _hips(group: Array[RigidBody2D]) -> BodyPart:
	for b in group:
		if b is BodyPart and (b as BodyPart).idx == SkeletonDef.HIPS:
			return b
	return null

## Each physics frame: target = where the hand / shoulder / chest hold is (world).
func update(target: Vector2, delta: float) -> void:
	if mode == NONE:
		return
	if not is_instance_valid(body):
		_release()
		return
	_lift = minf(1.0, _lift + delta / LIFT_T)
	var k := smoothstep(0.0, 1.0, _lift)
	if mode == TWO:
		body.freeze = true
		var t := body.global_transform
		body.global_transform = Transform2D(lerp_angle(t.get_rotation(), 0.0, k), t.origin.lerp(target, k))
	elif mode == SHOULDER:
		_carry(target, k)
	else:
		_anchor.global_position = _anchor.global_position.lerp(target, k)

## Room change: everything held was translated by shift.
## The held kinematic body is dynamic for one step (a teleported kinematic body
## would get the jump as velocity and fling whatever is pinned to it).
func moved(shift: Vector2) -> void:
	if _anchor:
		_anchor.global_position += shift
	if body and body.freeze:
		body.freeze = false
		body.linear_velocity = Vector2.ZERO
		body.angular_velocity = 0.0

## Fireman's carry: the pelvis frame goes to the shoulder, belly down, its up
## axis (towards the spine) pointing behind the carrier and tipped down a little.
func _carry(target: Vector2, k: float) -> void:
	var f := player.facing
	var bp := body as BodyPart
	if bp == null or bp.idx != SkeletonDef.HIPS:   # a torso piece etc.: just held still on the shoulder
		var t := body.global_transform
		body.global_transform = Transform2D(t.get_rotation(), t.origin.lerp(target, k))
		return
	var up := Vector2(-f * cos(CARRY_TILT), sin(CARRY_TILT))
	var rot := atan2(up.x, -up.y)
	# the belly (between the hip joint and the spine) rests on the shoulder
	var at := target + Vector2(-f * CARRY_BACK * H, -0.045 * H)
	if f != _side:   # face the carrier's back (belly on the shoulder, jackknifed over it)
		_side = f
		if bp.facing != -f:   # mirror about the line that takes the pelvis to its new place: nothing jumps
			# (dynamic for this step: a kinematic body teleported through 180 deg would get a huge
			# spin from the solver and fling the chain)
			bp.freeze = false
			bp.enemy.mirror_corpse(0.5 * (bp.seg_xform().origin.x + at.x))
			bp.linear_velocity = Vector2.ZERO
			bp.angular_velocity = 0.0
			return
	if not bp.freeze:
		bp.freeze = true
	var cur := bp.seg_xform()
	bp.place(Transform2D(lerp_angle(cur.get_rotation(), rot, k), cur.origin.lerp(at, k)))
	for i in DRAPE:   # steady the drape (legs held, trunk down the back): angular velocity towards it
		var p: BodyPart = bp.enemy.parts[i]
		if not bodies.has(p):
			continue
		var d: Vector2 = DRAPE[i] * Vector2(f, 1.0)
		var err := wrapf(atan2(-d.x, d.y) - p.global_rotation, -PI, PI)
		p.angular_velocity = lerpf(p.angular_velocity, clampf(err * HOLD_K, -8.0, 8.0), 0.35 * k)
	for p in bodies:   # safety net: the jointed chain must never run away (a blow-up turns into NaN)
		if p != bp and p is RigidBody2D:
			p.angular_velocity = clampf(p.angular_velocity, -CARRY_W_MAX, CARRY_W_MAX)
			p.linear_velocity = player.velocity + (p.linear_velocity - player.velocity).limit_length(CARRY_V_MAX)
	var head: BodyPart = bp.enemy.parts[SkeletonDef.HEAD]   # neck muscle tone: the head follows the chest, no flopping
	var chest: BodyPart = bp.enemy.parts[SkeletonDef.CHEST]
	if bodies.has(head) and bodies.has(chest):
		var e2 := wrapf(chest.global_rotation - head.global_rotation, -PI, PI)
		head.angular_velocity = lerpf(head.angular_velocity, chest.angular_velocity + clampf(e2 * 6.0, -6.0, 6.0), 0.25 * k)

## Lets go; with dir/strength (0..1) it is a throw.
func release(dir := Vector2.ZERO, strength := 0.0) -> void:
	if mode == NONE:
		return
	var v := Vector2.ZERO
	if strength > 0.0:
		v = dir.normalized() * minf(sqrt(2.0 * THROW_E * strength / mass) * PPM, THROW_V_MAX)
	var thrown := bodies.duplicate()
	var base := player.velocity
	var com := Vector2.ZERO   # the whole thrown mass tumbles about its centre of mass
	var total := 0.0
	for b in thrown:
		if is_instance_valid(b):
			com += b.global_position * b.mass
			total += b.mass
	com /= maxf(total, 0.001)
	var spin := signf(v.x) * randf_range(1.0, 3.0) if strength > 0.0 else 0.0   # tumbles forward (clockwise when thrown right)
	player._event("%s mass=%.1f v=%.1f m/s" % ["throw" if strength > 0.0 else "drop", mass, v.length() / PPM])
	_release()
	for b in thrown:
		if not is_instance_valid(b):
			continue
		var r: Vector2 = b.global_position - com
		b.linear_velocity = base + v + Vector2(-spin * r.y, spin * r.x)   # one rigid tumble, not a spin per bone
		b.angular_velocity = spin
		if strength > 0.0 and (b.mass >= ARM_MIN_MASS or thrown.size() == 1):
			_arm(b, thrown)

func _release() -> void:
	if _anchor:
		_anchor.queue_free()
		_anchor = null
		_pin = null
	for b in bodies:
		if is_instance_valid(b):
			b.remove_collision_exception_with(player)
			player.remove_collision_exception_with(b)
			if b == body and (mode == TWO or mode == SHOULDER):
				b.freeze = false
			if _damp.has(b):
				b.linear_damp = _damp[b][0]
				b.angular_damp = _damp[b][1]
	_damp.clear()
	mode = NONE
	body = null
	bodies.clear()

## A thrown body hits living enemies for HIT_WINDOW s: it collides with them
## (ENEMY added to its mask) and each enemy struck takes one blunt hit from the
## pre-impact momentum (damage, flinch / knock-down, wounds if heavy or fast);
## furniture checks its own contact impulses (Wood) so it breaks too.
func _arm(b: RigidBody2D, mates: Array) -> void:
	# The parts of one ragdoll are all on the ENEMY layer: without exceptions, adding ENEMY to the mask
	# made every bone collide with its own body (overlapping limbs were shoved apart with huge impulses:
	# up to 350 rad/s, the "erratic" flight). Only the heavy parts are armed, and not against their mates.
	for o in mates:
		if o != b and is_instance_valid(o):
			b.add_collision_exception_with(o)
	var was := b.contact_monitor
	var mask := b.collision_mask
	b.contact_monitor = true
	b.max_contacts_reported = maxi(b.max_contacts_reported, 2)
	b.collision_mask = mask | Game.LAYER_ENEMY
	var v0 := b.linear_velocity
	var struck := {}
	var m := mass
	var hit := func(other: Node) -> void:
		if not is_instance_valid(b):
			return
		var v := b.linear_velocity if b.linear_velocity.length() > v0.length() * 0.8 else v0 * 0.8   # pre-impact
		if other is BodyPart and (other as BodyPart).enemy.alive and not bodies.has(other):
			var e := (other as BodyPart).enemy
			if not struck.has(e) and not (b is BodyPart and (b as BodyPart).enemy == e):
				struck[e] = true
				e.blunt(other, b.global_position, v * m, m)
		elif other is Wood and v.length() * b.mass > Wood.BREAK_J:   # thrown things smash furniture
			(other as Wood).break_at.call_deferred((other as Wood).to_local(b.global_position), v.normalized())
	b.body_entered.connect(hit)
	var id := b.get_instance_id()   # the body may be destroyed (broken) before the timer ends
	player.get_tree().create_timer(HIT_WINDOW).timeout.connect(func() -> void:
		var o := instance_from_id(id) as RigidBody2D
		if o:
			o.body_entered.disconnect(hit)
			o.contact_monitor = was
			o.collision_mask = mask
			for mt in mates:
				if mt != o and is_instance_valid(mt):
					o.remove_collision_exception_with(mt))
