extends Node2D
## Physical bullet: ray-stepped projectile with real travel time and slight
## drop. Penetrates body parts (entry wound + computed exit wound on the far
## side of the segment's collision hull), loses speed each time.

var velocity := Vector2.ZERO
var exclude: Array[RID] = []
var life := 1.6
var _trail := Vector2.ZERO
var _hits := 0

func _ready() -> void:
	z_index = 6
	z_as_relative = false
	_trail = position

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0 or velocity.length() < 300.0:
		queue_free()
		return
	velocity.y += 686.0 * 0.25 * delta
	var from := global_position
	var to := from + velocity * delta
	var space := get_world_2d().direct_space_state
	var guard := 0
	while guard < 4:
		guard += 1
		var q := PhysicsRayQueryParameters2D.create(from, to, Game.LAYER_WORLD | Game.LAYER_ENEMY | Game.LAYER_PROP, exclude)
		q.hit_from_inside = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			break
		var col = hit["collider"]
		var p: Vector2 = hit["position"]
		var dir := velocity.normalized()
		var power := velocity.length()
		if col != null and col.get("enemy") != null:
			var info: Dictionary = col.enemy.on_part_hit(col, p, dir, power)
			_hits += 1
			exclude.append(col.get_rid())
			if info["length"] > 2.0 and power > 900.0 and _hits < 4:
				velocity *= 0.62
				from = info["exit"] + dir * 0.5
				to = from + velocity * delta * 0.5
				continue
			_stop(p)
			return
		elif col != null and col.has_method("bullet_hit"):
			col.bullet_hit(p, dir, power)
			Game.blood.sparks(p, -dir)
			_stop(p)
			return
		else:
			var nrm: Vector2 = hit["normal"]
			Game.blood.sparks(p, nrm.rotated(randf_range(-0.3, 0.3)))
			Game.blood.add_decal(p, nrm, 1.6, Color(0.05, 0.05, 0.05, 0.85))
			_stop(p)
			return
	_trail = global_position
	global_position = to
	queue_redraw()

func _stop(p: Vector2) -> void:
	global_position = p
	queue_free()

func _draw() -> void:
	var back := (_trail - global_position)
	if back.length() > 60.0:
		back = back.normalized() * 60.0
	draw_line(back, Vector2.ZERO, Color(1.0, 0.85, 0.5, 0.45), 1.5)
	draw_line(back * 0.3, Vector2.ZERO, Color(1.0, 0.95, 0.8, 0.95), 2.0)
