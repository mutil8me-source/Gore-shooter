class_name Bullet
extends Node2D
## Physical bullet: 5.56x45 mm NATO M855 (62 gr / 4.0 g) at the M4 carbine's
## ~910 m/s muzzle velocity (E = 1/2 m v^2 ~ 1650 J), ray-stepped every physics
## tick with gravity. Inside bodies the path is traced through the anatomy
## (BodyPart.take_hit), which returns the exit point and exit velocity; the
## momentum lost there, m * (v_in - v_out), is applied to the body.

const MASS := 0.004               # kg
const MUZZLE_V := 910.0           # m/s
const SPEED := MUZZLE_V * SkeletonDef.PPM   # px/s (63,700)
## Round 7 (Ben: "bullet impact needs more force"): the momentum a projectile loses in a body is
## applied x3. The real transfer (4 g at 910 m/s = 3.6 kg m/s, ~0.6 m/s on a head) is invisible
## at this scale; x3 reads as a solid hit while a body still only moves a few dm/s per round.
const IMPACT_GAIN := 3.0
const MIN_V := 120.0 * SkeletonDef.PPM
const STREAK := 90.0              # px of visible tracer streak

const ARROW_L := 0.75 * SkeletonDef.PPM   # px (a 30" shaft)
const MAX_STUCK := 12             # arrows left sticking in bodies / walls (oldest removed)

var velocity := Vector2.ZERO
var exclude: Array[RID] = []
var life := 0.12                  # s (~75 m of flight)
var pj := {}                      # Weapons.proj (empty: the 5.56 round)
var mass := MASS
var arrow := false
var hostile := false               # round 8: an enemy's round: it can hit the player (rig segments)
var dmg := 0.0                     # player damage per hit
var _tail := Vector2.ZERO
var _q := PhysicsRayQueryParameters2D.new()

func _ready() -> void:
	mass = pj.get("m", MASS)
	arrow = pj.get("arrow", false)
	if arrow:
		life = 4.0
	z_index = 6
	z_as_relative = false
	_tail = global_position
	_q.collision_mask = Game.LAYER_WORLD | Game.LAYER_ENEMY | Game.LAYER_PROP
	_q.exclude = exclude

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0 or velocity.length() < (3.0 * SkeletonDef.PPM if arrow else MIN_V):
		queue_free()
		return
	_tail = global_position
	velocity.y += Game.GRAVITY * delta
	var from := global_position
	var to := from + velocity * delta
	var space := get_world_2d().direct_space_state
	for guard in 6:
		_q.from = from
		_q.to = to
		var hit := space.intersect_ray(_q)
		if hostile:
			var ph := Game.player.body_hit(from, to)
			if not ph.is_empty() and (hit.is_empty() or from.distance_squared_to(ph["entry"]) < from.distance_squared_to(hit["position"])):
				Game.player.take_hit(ph, velocity.normalized(), dmg, 0, velocity.length() * mass * 0.3)
				to = ph["entry"]
				velocity = Vector2.ZERO
				break
		if hit.is_empty():
			break
		var col: Object = hit["collider"]
		var p: Vector2 = hit["position"]
		var dir := velocity.normalized()
		if col is BodyPart:
			var info: Dictionary = col.enemy.on_part_hit(col, p, velocity, pj)
			exclude.append(col.get_rid())
			_q.exclude = exclude   # (the query copies the array: reassign after every change)
			if not info["stopped"]:
				velocity = info["vel"]
				var left := (to - from).length() - (p - from).length()
				from = info["exit"] + velocity.normalized() * 0.3
				to = from + velocity.normalized() * maxf(left, 1.0)
				continue
			to = p
			if arrow:   # lodged: the shaft stays in the wound
				_stick(col, p + dir * 12.0, dir)
				break
		elif arrow and col is RigidBody2D:   # an arrow sticks in a prop / furniture and shoves it
			(col as RigidBody2D).apply_impulse(velocity * mass * 0.5, p - col.global_position)
			_stick(col, p + dir * 8.0, dir)
			break
		elif col.has_method("on_bullet"):   # wood: the round passes through (and may break it)
			velocity = col.on_bullet(p, velocity)
			exclude.append(col.get_rid())
			_q.exclude = exclude
			var left := (to - from).length() - (p - from).length()
			from = p + velocity.normalized() * 0.3
			to = from + velocity.normalized() * maxf(left, 1.0)
			continue
		elif col is RigidBody2D:   # loose props: the bullet stops and gives up all its momentum
			(col as RigidBody2D).apply_impulse(velocity * mass * IMPACT_GAIN, p - col.global_position)
			Game.blood.sparks(p, -dir)
			to = p
		else:
			var nrm: Vector2 = hit["normal"]
			if arrow:   # into the plaster / wood panelling
				_stick(Game.fx_root, p + dir * 6.0, dir)
				break
			Game.blood.sparks(p, nrm.rotated(randf_range(-0.3, 0.3)))
			Game.blood.add_decal(p, nrm, 1.6, Color(0.05, 0.05, 0.05, 0.85))
			to = p
		velocity = Vector2.ZERO
		break
	if Game.level.dangle:
		Game.level.dangle.shot(global_position, to, velocity * mass * 3.0)
	global_position = to
	if arrow:
		rotation = velocity.angle()
	queue_redraw()

## The arrow stops: a static shaft (tip at `at`) parented to what it hit, so it moves with a body.
func _stick(to: Node, at: Vector2, dir: Vector2) -> void:
	var a := Stuck.new()
	to.add_child(a)
	a.global_position = at
	a.global_rotation = dir.angle()
	var all := get_tree().get_nodes_in_group("stuck")
	if all.size() > MAX_STUCK:
		all[0].queue_free()
	queue_free()

class Stuck extends Node2D:
	func _ready() -> void:
		add_to_group("stuck")
		z_index = 5
		z_as_relative = false
	func _draw() -> void:
		Bullet.draw_arrow(self)

static func draw_arrow(c: CanvasItem) -> void:   # tip at the origin, shaft along -x
	c.draw_line(Vector2(-ARROW_L, 0), Vector2(-4, 0), Color(0.45, 0.33, 0.2), 2.0)
	c.draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(-7, -3), Vector2(-7, 3)]), Color(0.25, 0.25, 0.27))
	c.draw_line(Vector2(-ARROW_L, 0), Vector2(-ARROW_L + 10, 0), Color(0.85, 0.2, 0.15), 5.0)

func _draw() -> void:
	if arrow:
		Bullet.draw_arrow(self)
		return
	var back := (_tail - global_position).limit_length(STREAK)
	draw_line(back, Vector2.ZERO, Color(1.0, 0.85, 0.5, 0.4), 1.5)
	draw_line(back * 0.35, Vector2.ZERO, Color(1.0, 0.95, 0.8, 0.95), 2.0)
