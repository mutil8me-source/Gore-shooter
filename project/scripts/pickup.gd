class_name Pickup
extends RigidBody2D
## Round 8: a weapon lying loose (dropped by a man who is killed or knocked out). Enemies
## without a weapon go and pick it up.

var wpn := 0
var _a := Vector2.ZERO
var _b := Vector2.ZERO

static func make(w: int, a: Vector2, b: Vector2, v: Vector2) -> Pickup:
	var p := Pickup.new()
	p.wpn = w
	var c := (a + b) * 0.5
	p.position = c
	p._a = a - c
	p._b = b - c
	p.collision_layer = Game.LAYER_DEBRIS
	p.collision_mask = Game.LAYER_WORLD
	p.mass = 2.0
	p.linear_velocity = v
	p.angular_velocity = randf_range(-6.0, 6.0)
	p.z_index = 3
	p.z_as_relative = false
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 3.0
	cap.height = maxf(a.distance_to(b), 7.0)
	cs.shape = cap
	cs.rotation = (b - a).angle() + PI * 0.5
	p.add_child(cs)
	p.add_to_group("pickup")
	return p

func _draw() -> void:
	PlayerRig.draw_weapon(self, wpn, _a, _b, 1.0, 0.0, 0.0, false)
