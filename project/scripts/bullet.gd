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
const IMPACT_GAIN := 1.0          # 1 = physically real momentum transfer (tuning hook, kept real)
const MIN_V := 120.0 * SkeletonDef.PPM
const STREAK := 90.0              # px of visible tracer streak

var velocity := Vector2.ZERO
var exclude: Array[RID] = []
var life := 0.12                  # s (~75 m of flight)
var _tail := Vector2.ZERO
var _q := PhysicsRayQueryParameters2D.new()

func _ready() -> void:
	z_index = 6
	z_as_relative = false
	_tail = global_position
	_q.collision_mask = Game.LAYER_WORLD | Game.LAYER_ENEMY | Game.LAYER_PROP
	_q.exclude = exclude

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0 or velocity.length() < MIN_V:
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
		if hit.is_empty():
			break
		var col: Object = hit["collider"]
		var p: Vector2 = hit["position"]
		var dir := velocity.normalized()
		if col is BodyPart:
			var info: Dictionary = col.enemy.on_part_hit(col, p, velocity)
			exclude.append(col.get_rid())
			_q.exclude = exclude   # (the query copies the array: reassign after every change)
			if not info["stopped"]:
				velocity = info["vel"]
				var left := (to - from).length() - (p - from).length()
				from = info["exit"] + velocity.normalized() * 0.3
				to = from + velocity.normalized() * maxf(left, 1.0)
				continue
			to = p
		elif col.has_method("on_bullet"):   # wood: the round passes through (and may break it)
			velocity = col.on_bullet(p, velocity)
			exclude.append(col.get_rid())
			_q.exclude = exclude
			var left := (to - from).length() - (p - from).length()
			from = p + velocity.normalized() * 0.3
			to = from + velocity.normalized() * maxf(left, 1.0)
			continue
		elif col is RigidBody2D:   # loose props: the bullet stops and gives up all its momentum
			(col as RigidBody2D).apply_impulse(velocity * MASS * IMPACT_GAIN, p - col.global_position)
			Game.blood.sparks(p, -dir)
			to = p
		else:
			var nrm: Vector2 = hit["normal"]
			Game.blood.sparks(p, nrm.rotated(randf_range(-0.3, 0.3)))
			Game.blood.add_decal(p, nrm, 1.6, Color(0.05, 0.05, 0.05, 0.85))
			to = p
		velocity = Vector2.ZERO
		break
	if Game.level.dangle:
		Game.level.dangle.shot(global_position, to, velocity * MASS * 3.0)
	global_position = to
	queue_redraw()

func _draw() -> void:
	var back := (_tail - global_position).limit_length(STREAK)
	draw_line(back, Vector2.ZERO, Color(1.0, 0.85, 0.5, 0.4), 1.5)
	draw_line(back * 0.35, Vector2.ZERO, Color(1.0, 0.95, 0.8, 0.95), 2.0)
