class_name BodyPart
extends RigidBody2D
## One anatomical segment of an enemy - or a piece of one after a fracture or
## amputation (pieces share the segment's local frame and keep the axial
## interval [lo, hi] of it). Kinematic while driven by the living enemy's
## animation, dynamic otherwise.
##
## Frames: "segment" coordinates (facing right, origin = the segment's proximal
## joint) describe all geometry; the rigid body's own origin sits at the piece's
## centroid (`shift` in segment coordinates) so it is the centre of mass, which
## Godot's joint solver assumes.
##
## Damage is local and procedural: each bullet is traced through the segment's
## anatomy (Anatomy.trace): soft tissue slows it a little, bone absorbs energy,
## deflects it and fractures (25% shatter), organs behind intact bone are only
## reached once that bone gives way. Wounds are precomputed polygons (entry/exit
## holes, or a torn channel) clipped to the silhouette, drawn only on change.

const PPM := SkeletonDef.PPM
const STOP_V := 120.0           # m/s: below this the bullet lodges in tissue
const SHATTER_P := 0.25
const CHANNEL_P := 0.5          # torn channel vs through-and-through holes
const SOAK := Color(0.3, 0.0, 0.02, 0.55)   # blood soaking the clothes / skin around a wound

var idx := 0
var kind := ""
var enemy: Enemy
var palette := {}
var shade := 1.0
var facing := 1.0
var axis := 1.0                 # +1 limbs (distal = +y), -1 head
var lo := -INF                  # kept axial interval (px, s = y * axis)
var hi := INF
var cut_lo := false             # amputation / fracture faces at lo / hi
var cut_hi := false
var driven := true              # posed by the enemy animation (kinematic)
var attached := true            # still connected to the torso of its owner
var organs_hit := 0             # bitmask of Anatomy organs torn
var breaks := PackedVector3Array()   # fractures: x, y (facing-right local px), radius
var channels: Array[PackedVector2Array] = []   # torn channels [a, b] (for amputation)
var shift := Vector2.ZERO       # body origin (centroid) in segment coordinates
var _shape := PackedVector2Array()   # clipped silhouette, facing right
var _raw: Array = []            # wound draw list [poly, colour] before clipping
var _decor: Array = []          # clipped draw list
var _cs := CollisionShape2D.new()
var _occ := LightOccluder2D.new()

func setup(i: int, enemy_: Enemy, palette_: Dictionary) -> void:
	var d: Array = SkeletonDef.SEG[i]
	idx = i
	name = d[0]
	kind = d[8]
	axis = -1.0 if kind == "head" else 1.0
	enemy = enemy_
	palette = palette_
	shade = 0.6 if d[7] < 0 else 1.0
	z_index = 3 + d[7]
	z_as_relative = false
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
	_refresh()

## Segment-frame point <-> world.
func seg_global(p: Vector2) -> Vector2:
	return to_global((p - shift) * Vector2(facing, 1.0))

func seg_local(w: Vector2) -> Vector2:
	return to_local(w) * Vector2(facing, 1.0) + shift

## World transform of the segment frame (origin at the proximal joint).
func seg_xform() -> Transform2D:
	return global_transform * Transform2D(0.0, -shift * Vector2(facing, 1.0))

## Places the body so its segment frame is t.
func place(t: Transform2D) -> void:
	global_transform = t * Transform2D(0.0, shift * Vector2(facing, 1.0))

func set_facing(f: float) -> void:
	if f != facing:
		facing = f
		_apply_shapes()
		queue_redraw()

## Recomputes silhouette, proportional mass and the clipped wound list.
func _refresh() -> void:
	_shape = BodyDraw.clipped(kind, lo, hi, axis)
	shift = _centroid(_shape)
	mass = SkeletonDef.mass(idx) * BodyDraw.area(_shape) / BodyDraw.area(BodyDraw.outline(kind))
	_decor.clear()
	for w in _raw:
		for p in Geometry2D.intersect_polygons(w[0], _shape):
			_decor.append([p, w[1]])
	if cut_lo or cut_hi:
		_add_stumps()
	_apply_shapes()
	queue_redraw()

func _apply_shapes() -> void:
	var h := Geometry2D.convex_hull(_shape)
	h.remove_at(h.size() - 1)
	for i in h.size():
		h[i] -= shift
	var pts := BodyDraw.mirror(h, facing)
	var shp := ConvexPolygonShape2D.new()
	shp.points = pts
	_cs.shape = shp
	_occ.occluder = Game.make_occluder(pts)

static func _centroid(p: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	var a := 0.0
	for i in p.size():
		var q := p[(i + 1) % p.size()]
		var k := p[i].cross(q)
		a += k
		c += (p[i] + q) * k
	return c / (3.0 * a) if absf(a) > 0.001 else p[0]

func _draw() -> void:
	draw_set_transform(-shift * Vector2(facing, 1.0), 0.0, Vector2(facing, 1.0))
	var sh := Color(shade, shade, shade)
	BodyDraw.draw_body(self, kind, _shape, palette, sh)
	for d in _decor:
		draw_colored_polygon(d[0], d[1] * sh)

## Bullet impact. vel in px/s (world). Returns {exit, vel, stopped, energy (J deposited),
## organs (bitmask), bones (Array of [local point, bone index]), shatter, spine, channel}.
func take_hit(point: Vector2, vel: Vector2) -> Dictionary:
	var fl := Vector2(facing, 1.0)
	var a := seg_local(point)
	var u := (vel.rotated(-global_rotation) * fl).normalized()
	var b := a
	var span := 0.0
	var hull := Geometry2D.convex_hull(_shape)
	for i in hull.size() - 1:
		var x = Geometry2D.segment_intersects_segment(a + u * 0.3, a + u * 400.0, hull[i], hull[i + 1])
		if x != null and (x - a).dot(u) > span:
			span = (x - a).dot(u)
			b = x
	var v := vel.length() / PPM
	var e0 := 0.5 * Bullet.MASS * v * v
	var bl := Anatomy.bones(kind)
	var out := {"organs": 0, "bones": [], "shatter": false, "spine": false, "stopped": false}
	var s := 0.0
	var lung := false
	var stop_s := -1.0
	var turn := 0.0
	var z := float(Game.arg("lat")) if Game.arg("lat") != "" else randf_range(-1.0, 1.0)
	for e in Anatomy.trace(kind, a, b, z):
		v *= exp(-(e[0] - s) / PPM / (Anatomy.LUNG_L if lung else Anatomy.FLESH_L))
		s = e[0]
		if e[1] == Anatomy.ORGAN:
			if e[3]:
				out["organs"] |= 1 << e[2]
			if e[2] == Anatomy.LUNG:
				lung = e[3]
			continue
		var p: Vector2 = e[3]
		if _broken_at(p):
			continue   # passes through the existing fracture
		var bone: Array = bl[e[2]]
		var absorb: float = bone[-2]
		var energy := 0.5 * Bullet.MASS * v * v
		var shatter := Game.roll("shatter", SHATTER_P)
		breaks.append(Vector3(p.x, p.y, 3.5 if shatter else 2.0))
		out["bones"].append([p, e[2]])
		out["shatter"] = out["shatter"] or shatter
		out["spine"] = out["spine"] or bone[-1]
		if energy <= absorb:
			stop_s = s   # cracks the bone and lodges in it
			v = 0.0
			break
		v = sqrt(2.0 * (energy - absorb) / Bullet.MASS)
		turn += randf_range(-1.0, 1.0) * 0.6 * absorb / energy   # bone deflects the bullet
	if stop_s < 0.0:
		v *= exp(-(span - s) / PPM / (Anatomy.LUNG_L if lung else Anatomy.FLESH_L))
		if v < STOP_V:
			stop_s = span
			v = 0.0
	var exited := stop_s < 0.0 and span > 1.0
	var channel := exited and Game.roll("channel", CHANNEL_P)
	out["stopped"] = not exited
	out["energy"] = e0 - 0.5 * Bullet.MASS * v * v
	out["exit"] = seg_global(b)
	out["vel"] = (u.rotated(turn) * fl).rotated(global_rotation) * v * PPM
	out["channel"] = channel
	organs_hit |= out["organs"]
	_wound(a, b if exited else a + u * maxf(stop_s, 0.0), exited, channel, out)
	# real momentum transfer: what the bullet lost (kg * px/s)
	apply_impulse((vel - (out["vel"] as Vector2)) * Bullet.MASS * Bullet.IMPACT_GAIN, point - global_position)
	return out

func _broken_at(p: Vector2) -> bool:
	for k in breaks:
		if p.distance_to(Vector2(k.x, k.y)) < k.z + 1.5:
			return true
	return false

## Builds the wound polygons (facing-right local) and clips them to the silhouette.
func _wound(a: Vector2, b: Vector2, exited: bool, channel: bool, info: Dictionary) -> void:
	var clothed := BodyDraw.is_clothed(kind, palette)
	var skin: Color = palette["skin"]
	var core: Color = Anatomy.ORGAN_COLOR[_core_organ(info["organs"])]
	var dE: float = info["energy"]
	var bone_hit: bool = not info["bones"].is_empty()
	var r_in := 1.3
	var r_out := 1.5 + dE / 800.0 + (1.2 if bone_hit else 0.0) + (1.0 if info["organs"] else 0.0)
	var seed_ := randf() * TAU
	var add := func(poly: PackedVector2Array, c: Color) -> void:
		_raw.append([poly, c])
		for p in Geometry2D.intersect_polygons(poly, _shape):
			_decor.append([p, c])
	if channel:
		channels.append(PackedVector2Array([a, b]))
		var w := r_out * 0.6   # torn channel half-width
		add.call(BodyDraw.capsule(a, b, w * 1.6), SOAK)
		add.call(BodyDraw.capsule(a, b, w), BodyDraw.MUSCLE)
		add.call(BodyDraw.capsule(a, b, w * 0.45), core)
	else:
		add.call(BodyDraw.ragged(a, r_in * 2.6, seed_), SOAK)
		if clothed:
			add.call(BodyDraw.ragged(a, r_in * 1.4, seed_), skin.darkened(0.2))
		add.call(BodyDraw.circle(a, r_in, 8), BodyDraw.MUSCLE)
		add.call(BodyDraw.circle(a, r_in * 0.55, 6), BodyDraw.WOUND)
		if exited:
			add.call(BodyDraw.ragged(b, r_out * 2.0, seed_ + 4.0), SOAK)
			if clothed:
				add.call(BodyDraw.ragged(b, r_out * 1.25, seed_ + 1.0), skin.darkened(0.2))
			add.call(BodyDraw.ragged(b, r_out, seed_ + 2.0), BodyDraw.MUSCLE)
			add.call(BodyDraw.ragged(b, r_out * 0.6, seed_ + 3.0), core)
	for bp in info["bones"]:   # exposed fractured bone where the wound opens onto it
		var p: Vector2 = bp[0]
		if channel or p.distance_to(b) < r_out * 1.6 or p.distance_to(a) < r_in * 2.0:
			add.call(BodyDraw.ragged(p, 1.4 if info["shatter"] else 1.0, seed_ + p.x, 5), BodyDraw.BONE)
	queue_redraw()

static func _core_organ(mask: int) -> int:
	for o in [Anatomy.BRAIN, Anatomy.HEART, Anatomy.GUT, Anatomy.LUNG]:
		if mask & (1 << o):
			return o
	return Anatomy.NONE

## Axial coordinate (s) of a local point, and whether a torn channel crosses the
## segment there (flesh destroyed all the way across).
func axial(p: Vector2) -> float:
	return p.y * axis

func cut_across(s: float) -> bool:
	for c in channels:
		var s0 := axial(c[0])
		var s1 := axial(c[1])
		if s >= minf(s0, s1) - 2.0 and s <= maxf(s0, s1) + 2.0:
			return true
	return false

## Splits off everything beyond axial s into a new piece (same local frame).
func split(s: float) -> BodyPart:
	var piece := BodyPart.new()
	piece.setup(idx, enemy, palette)
	piece.facing = facing
	piece.lo = s
	piece.hi = hi
	piece.cut_lo = true
	piece.cut_hi = cut_hi
	piece.breaks = breaks.duplicate()
	piece.channels = channels.duplicate()
	piece._raw = _raw.duplicate()
	piece.organs_hit = organs_hit
	piece.driven = false
	piece.freeze = false
	var t := seg_xform()
	hi = s
	cut_hi = true
	_refresh()
	place(t)
	piece._refresh()
	return piece

func _add_stumps() -> void:
	var bone: Array = Anatomy.bones(kind)[-1 if kind == "head" else 0]
	for k in 2:
		if not (cut_lo if k == 0 else cut_hi):
			continue
		var s := lo if k == 0 else hi
		var inward := 1.8 if k == 0 else -1.8
		var y0 := s * axis
		var y1 := (s + inward) * axis
		for p in Geometry2D.intersect_polygons(_shape, PackedVector2Array([Vector2(-99, y0), Vector2(99, y0), Vector2(99, y1), Vector2(-99, y1)])):
			_decor.append([p, BodyDraw.MUSCLE])
		# bone stub: the bone axis point at s, protruding past the cut with a jagged tip
		var t := clampf((y0 - bone[1].y) / maxf(0.001, bone[2].y - bone[1].y), 0.0, 1.0)
		var c: Vector2 = bone[1].lerp(bone[2], t)
		var tip := Vector2(0.0, -inward * axis * 1.4)
		_decor.append([PackedVector2Array([c + Vector2(-bone[3], -tip.y * 0.3), c + Vector2(bone[3], -tip.y * 0.3),
			c + tip + Vector2(bone[3] * 0.4, 0.0), c + tip * 0.6, c + tip + Vector2(-bone[3] * 0.6, 0.0)]), BodyDraw.BONE])
