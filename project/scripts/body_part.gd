extends RigidBody2D
## One anatomical segment of an enemy (RigidBody2D). Kinematic (frozen) while
## the enemy is alive and animated, fully dynamic once it ragdolls.
## Holds the layered damage state: clothing -> skin -> muscle -> bone.

var seg_name := ""
var kind := ""
var length_h := 0.1
var facing := 1.0
var palette := {}
var shade := 1.0
var enemy: Node = null
var state := {"hp": [0.0, 0.0, 0.0, 0.0], "wounds": []}
var severed := false
var _cs: CollisionShape2D
var _occ: LightOccluder2D
var _hull := PackedVector2Array()

func setup(name_: String, enemy_: Node, palette_: Dictionary) -> void:
	seg_name = name_
	name = name_
	enemy = enemy_
	palette = palette_
	var d: Dictionary = SkeletonDef.SEGMENTS[name_]
	kind = d["kind"]
	length_h = d["len"]
	mass = d["mass"]
	var side: int = d["side"]
	shade = 0.6 if side < 0 else 1.0
	z_index = 3 + side
	z_as_relative = false
	state["hp"] = (BodyDraw.LAYER_HP[kind] as Array).duplicate()
	collision_layer = Game.LAYER_ENEMY
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	freeze_mode = RigidBody2D.FREEZE_MODE_KINEMATIC
	freeze = true
	gravity_scale = 1.0
	linear_damp = 0.15
	angular_damp = 1.5
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.05
	physics_material_override = pm
	_hull = BodyDraw.hull(kind, length_h)
	_cs = CollisionShape2D.new()
	add_child(_cs)
	_occ = LightOccluder2D.new()
	_occ.occluder_light_mask = 1
	add_child(_occ)
	_apply_shapes()

func set_facing(f: float) -> void:
	if f == facing:
		return
	facing = f
	_apply_shapes()
	queue_redraw()

func _apply_shapes() -> void:
	var pts := BodyDraw.mirror(_hull, facing)
	var shp := ConvexPolygonShape2D.new()
	shp.points = pts
	_cs.shape = shp
	_occ.occluder = Game.make_occluder(pts)

func _draw() -> void:
	BodyDraw.draw_segment(self, kind, length_h, facing, palette, state, shade)

## Applies layered damage. Returns true if the bone layer is destroyed.
func apply_layer_damage(amount: float) -> bool:
	var hp: Array = state["hp"]
	for i in range(4):
		if amount <= 0.0:
			break
		var take: float = min(hp[i], amount)
		hp[i] -= take
		amount -= take
	queue_redraw()
	return hp[3] <= 0.0

func muscle_gone() -> bool:
	return state["hp"][2] <= 0.0

## Bullet impact. Returns {"exit": Vector2 world, "length": float (px through the part)}.
func take_hit(point: Vector2, dir: Vector2, power: float) -> Dictionary:
	var lp := to_local(point)
	var ld := dir.rotated(-global_rotation).normalized()
	var pts := BodyDraw.mirror(_hull, facing)
	var far := lp
	var best := 0.0
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var hit = Geometry2D.segment_intersects_segment(lp + ld * 0.5, lp + ld * 400.0, a, b)
		if hit != null:
			var t: float = ((hit as Vector2) - lp).dot(ld)
			if t > best:
				best = t
				far = hit
	var bone_hit := muscle_gone() or randf() < 0.25
	_add_wound(lp, 2.2 + power * 0.0004, false, bone_hit)
	var broke := apply_layer_damage(power * 0.006)
	var exit_world := to_global(far)
	if best > 2.0:
		_add_wound(far, 2.6, true, bone_hit)
		broke = apply_layer_damage(power * 0.004) or broke
	return {"exit": exit_world, "length": best, "broke": broke, "bone": bone_hit}

func _add_wound(local_p: Vector2, r: float, is_exit: bool, bone: bool) -> void:
	var w: Array = state["wounds"]
	if w.size() > 14:
		w.pop_front()
	w.append({"pos": Vector2(local_p.x * facing, local_p.y), "r": r, "exit": is_exit, "bone": bone, "seed": randf() * TAU})
	queue_redraw()
