class_name Grab
extends RefCounted
## One generic rule for picking things up: any loose RigidBody2D in the
## "grabbable" group (furniture, wood pieces, knocked-off helmets) or any
## un-driven BodyPart (corpses, severed parts) within reach of the hands.
## What you get depends only on the connected mass:
##   < 6 kg          ONE hand  - dangles from the free hand on a pin joint; the
##                               rifle stays in the trigger hand (aim + fire);
##   ragdoll >= 6 kg SHOULDER  - fireman's carry: hips pinned to the shoulder,
##                               the rest drapes and flops; rifle slung;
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

var player: Player
var mode := NONE
var body: RigidBody2D             # the body that was grabbed (pinned / carried)
var bodies: Array[RigidBody2D] = []   # everything that moves with it (ragdoll)
var mass := 0.0
var _anchor: StaticBody2D
var _pin: PinJoint2D
var _lift := 0.0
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
		return not bp.driven and (not bp.enemy.alive or not bp.attached)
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
	if mode == TWO:
		body.freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
		body.freeze = true
	else:
		_anchor = StaticBody2D.new()
		_anchor.collision_layer = 0
		_anchor.collision_mask = 0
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
		var t := body.global_transform
		body.global_transform = Transform2D(lerp_angle(t.get_rotation(), 0.0, k), t.origin.lerp(target, k))
	else:
		_anchor.global_position = _anchor.global_position.lerp(target, k)

## Lets go; with dir/strength (0..1) it is a throw.
func release(dir := Vector2.ZERO, strength := 0.0) -> void:
	if mode == NONE:
		return
	var v := Vector2.ZERO
	if strength > 0.0:
		v = dir.normalized() * minf(sqrt(2.0 * THROW_E * strength / mass) * PPM, THROW_V_MAX)
	var thrown := bodies.duplicate()
	var base := player.velocity
	player._event("%s mass=%.1f v=%.1f m/s" % ["throw" if strength > 0.0 else "drop", mass, v.length() / PPM])
	_release()
	for b in thrown:
		if not is_instance_valid(b):
			continue
		b.linear_velocity = base + v
		if strength > 0.0:
			b.angular_velocity = randf_range(-3.0, 3.0)
			_arm(b)

func _release() -> void:
	if _anchor:
		_anchor.queue_free()
		_anchor = null
		_pin = null
	for b in bodies:
		if is_instance_valid(b):
			b.remove_collision_exception_with(player)
			player.remove_collision_exception_with(b)
			if b == body and mode == TWO:
				b.freeze = false
	mode = NONE
	body = null
	bodies.clear()

## A thrown body hits enemies (blunt impact) for a moment; furniture checks its
## own contact impulses (Wood) so it breaks too.
func _arm(b: RigidBody2D) -> void:
	var was := b.contact_monitor
	b.contact_monitor = true
	b.max_contacts_reported = maxi(b.max_contacts_reported, 2)
	var v0 := b.linear_velocity
	var hit := func(other: Node) -> void:
		if not is_instance_valid(b):
			return
		var v := b.linear_velocity if b.linear_velocity.length() > v0.length() * 0.8 else v0 * 0.8   # pre-impact
		if other is BodyPart and (other as BodyPart).enemy.alive:
			(other as BodyPart).enemy.blunt(other, b.global_position, v * b.mass)
		elif other is Wood and v.length() * b.mass > Wood.BREAK_J:   # thrown things smash furniture
			(other as Wood).break_at.call_deferred((other as Wood).to_local(b.global_position), v.normalized())
	b.body_entered.connect(hit)
	var id := b.get_instance_id()   # the body may be destroyed (broken) before the timer ends
	player.get_tree().create_timer(HIT_WINDOW).timeout.connect(func() -> void:
		var o := instance_from_id(id) as RigidBody2D
		if o:
			o.body_entered.disconnect(hit)
			o.contact_monitor = was)
