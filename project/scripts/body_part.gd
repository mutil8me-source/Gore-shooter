class_name BodyPart
extends RigidBody2D
## One anatomical segment of an enemy. Kinematic (frozen) while the enemy is
## alive and animated, fully dynamic once it ragdolls.
## Holds the layered damage state: clothing -> skin -> muscle -> bone.

var idx := 0
var kind := ""
var facing := 1.0
var palette := {}
var shade := 1.0
var enemy: Enemy
var state := {"hp": [], "wounds": []}
var severed := false
var _cs := CollisionShape2D.new()
var _occ := LightOccluder2D.new()

func setup(i: int, enemy_: Enemy, palette_: Dictionary) -> void:
	var d: Array = SkeletonDef.SEG[i]
	idx = i
	name = d[0]
	kind = d[8]
	mass = d[6]
	enemy = enemy_
	palette = palette_
	shade = 0.6 if d[7] < 0 else 1.0
	z_index = 3 + d[7]
	z_as_relative = false
	state["hp"] = (BodyDraw.LAYER_HP[kind] as Array).duplicate()
	collision_layer = Game.LAYER_ENEMY
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	freeze = true
	linear_damp = 0.15
	angular_damp = 1.5
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	physics_material_override = Game.flesh_material()
	add_child(_cs)
	_occ.occluder_light_mask = 1
	add_child(_occ)
	_apply_shapes()

func set_facing(f: float) -> void:
	if f != facing:
		facing = f
		_apply_shapes()
		queue_redraw()

func hull() -> PackedVector2Array:
	return BodyDraw.mirror(BodyDraw.hull(kind), facing)

func _apply_shapes() -> void:
	var pts := hull()
	var shp := ConvexPolygonShape2D.new()
	shp.points = pts
	_cs.shape = shp
	_occ.occluder = Game.make_occluder(pts)

func _draw() -> void:
	BodyDraw.draw_segment(self, kind, facing, palette, state, shade)

## Applies layered damage. Returns true if the bone layer is destroyed.
func apply_layer_damage(amount: float) -> bool:
	var hp: Array = state["hp"]
	for i in 4:
		var take := minf(hp[i], amount)
		hp[i] -= take
		amount -= take
	queue_redraw()
	return hp[3] <= 0.0

## Bullet impact. Returns {exit: world, length: px through the part, broke, bone}.
func take_hit(point: Vector2, dir: Vector2, power: float) -> Dictionary:
	var lp := to_local(point)
	var ld := dir.rotated(-global_rotation).normalized()
	var pts := hull()
	var far := lp
	var best := 0.0
	for i in pts.size():
		var hit = Geometry2D.segment_intersects_segment(lp + ld * 0.5, lp + ld * 400.0, pts[i], pts[(i + 1) % pts.size()])
		if hit != null and (hit - lp).dot(ld) > best:
			best = (hit - lp).dot(ld)
			far = hit
	var bone_hit: bool = state["hp"][2] <= 0.0 or randf() < 0.25
	_add_wound(lp, 2.2 + power * 0.0004, false, bone_hit)
	var broke := apply_layer_damage(power * 0.006)
	if best > 2.0:
		_add_wound(far, 2.6, true, bone_hit)
		broke = apply_layer_damage(power * 0.004) or broke
	return {"exit": to_global(far), "length": best, "broke": broke, "bone": bone_hit}

func _add_wound(local_p: Vector2, r: float, is_exit: bool, bone: bool) -> void:
	var w: Array = state["wounds"]
	if w.size() > 14:
		w.pop_front()
	w.append({"pos": Vector2(local_p.x * facing, local_p.y), "r": r, "exit": is_exit, "bone": bone, "seed": randf() * TAU})
	queue_redraw()
