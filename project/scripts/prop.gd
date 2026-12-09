class_name Prop
extends RigidBody2D
## Physics crate: shows bullet impulse/knockback on loose objects.

const SIZE := Vector2(36, 36)

func _ready() -> void:
	collision_layer = Game.LAYER_PROP
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP | Game.LAYER_ENEMY
	mass = 12.0
	var cs := CollisionShape2D.new()
	cs.shape = RectangleShape2D.new()
	cs.shape.size = SIZE
	add_child(cs)
	var occ := LightOccluder2D.new()
	occ.occluder = Game.make_occluder(Game.rect_points(SIZE))
	add_child(occ)

func _draw() -> void:
	var r := Rect2(-SIZE * 0.5, SIZE)
	draw_rect(r, Color(0.45, 0.33, 0.18))
	draw_rect(r, Color(0.25, 0.17, 0.08), false, 3.0)
	draw_line(r.position, r.end, Color(0.3, 0.2, 0.1), 3.0)
	draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), Color(0.3, 0.2, 0.1), 3.0)

func bullet_hit(point: Vector2, dir: Vector2, power: float) -> void:
	apply_impulse(dir * power * 2.0, point - global_position)
