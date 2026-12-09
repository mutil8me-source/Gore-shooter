class_name Chunk
extends RigidBody2D
## Loose physics chunk: knocked-off helmet, wood splinter, broken furniture
## piece. Convex polygon collision, flat colour, grabbable. Pieces of wood
## keep their grain direction (x axis) so they can split again.

var poly := PackedVector2Array()
var color := Color.WHITE
var kind := ""
var life := -1.0                 # > 0: fades out (small splinters)

func setup(p: PackedVector2Array, c: Color, m: float, k: String) -> void:
	poly = p
	color = c
	kind = k
	mass = m
	collision_layer = Game.LAYER_PROP
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP | Game.LAYER_ENEMY
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	add_to_group("grabbable")
	var cs := CollisionShape2D.new()
	var shp := ConvexPolygonShape2D.new()
	shp.set_point_cloud(p)
	cs.shape = shp
	add_child(cs)
	if Geometry2D.convex_hull(p).size() > 3 and m > 0.3:
		var occ := LightOccluder2D.new()
		occ.occluder = Game.make_occluder(shp.points)
		add_child(occ)

func _physics_process(delta: float) -> void:
	if life > 0.0:
		life -= delta
		if life <= 0.0:
			queue_free()

func _draw() -> void:
	draw_colored_polygon(poly, color)
	draw_polyline(poly + PackedVector2Array([poly[0]]), color.darkened(0.35), 1.0)
