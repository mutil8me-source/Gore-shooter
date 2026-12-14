class_name Wood
extends RigidBody2D
## Wooden furniture and its broken pieces: one rigid body made of planks
## (polygons in body space, each with its grain direction). Wood is strong
## along the grain and weak across it, so it fails like a bone does: when a
## bullet or an impact beats a plank, the body falls apart - every plank
## becomes its own Wood piece and the struck plank snaps ACROSS the grain at
## the hit point (jagged, splintered ends plus a long sliver), or a wide board
## hit by a bullet SPLITS along the grain. Pieces are grabbable and can break
## again while they are big enough.

const PPM := SkeletonDef.PPM
const BREAK_J := 28.0 * PPM       # kg px/s: impulse from a moving body that breaks a plank
const STATIC_V := 9.0 * PPM       # px/s: speed needed to break against the level (a ~4 m fall)
const THIN := 9.0                 # px: members this thin snap when shot; thicker boards split 35%
const MIN_AREA := 50.0            # px^2: smaller pieces do not break further
const MAX_PIECES := 40               # (round 7: was 70)
const COLOR := Color(0.52, 0.35, 0.19)
## name: [mass kg, planks: [rect (px, origin = floor point under the centre), grain is the long side]]
const TYPES := {
	"table": [22.0, [Rect2(-48, -54, 96, 7), Rect2(-44, -47, 6, 47), Rect2(38, -47, 6, 47)]],
	"chair": [6.5, [Rect2(-17, -32, 34, 5), Rect2(12, -72, 5, 72), Rect2(-17, -27, 4, 27)]],
	"shelf": [28.0, [Rect2(-34, -126, 5, 126), Rect2(29, -126, 5, 126), Rect2(-29, -124, 58, 5),
		Rect2(-29, -84, 58, 5), Rect2(-29, -44, 58, 5), Rect2(-29, -8, 58, 5)]],
	"crate": [12.0, [Rect2(-20, -40, 40, 12), Rect2(-20, -27, 40, 12), Rect2(-20, -14, 40, 14),
		Rect2(-20, -40, 5, 40), Rect2(15, -40, 5, 40)]],
	"bed": [45.0, [Rect2(-72, -66, 7, 66), Rect2(-65, -32, 130, 10), Rect2(65, -46, 7, 46), Rect2(-65, -22, 6, 22), Rect2(59, -22, 6, 22)]],
	"desk": [30.0, [Rect2(-52, -53, 104, 6), Rect2(-50, -47, 32, 47), Rect2(44, -47, 6, 47)]],
	"bookcase": [40.0, [Rect2(-40, -136, 5, 136), Rect2(35, -136, 5, 136), Rect2(-35, -134, 70, 5), Rect2(-35, -100, 70, 5),
		Rect2(-35, -66, 70, 5), Rect2(-35, -32, 70, 5), Rect2(-35, -5, 70, 5)]],
	"wardrobe": [60.0, [Rect2(-42, -140, 6, 140), Rect2(36, -140, 6, 140), Rect2(-36, -140, 72, 6), Rect2(-36, -134, 35, 128),
		Rect2(1, -134, 35, 128), Rect2(-36, -6, 72, 6)]],
	"stool": [3.0, [Rect2(-12, -46, 24, 5), Rect2(-11, -41, 4, 41), Rect2(7, -41, 4, 41)]],
	"nightstand": [8.0, [Rect2(-18, -40, 36, 5), Rect2(-18, -35, 36, 30), Rect2(-18, -5, 5, 5), Rect2(13, -5, 5, 5)]],
	"bench": [14.0, [Rect2(-55, -30, 110, 6), Rect2(-50, -24, 6, 24), Rect2(44, -24, 6, 24)]],
	"barrel": [30.0, [Rect2(-24, -62, 16, 62), Rect2(-8, -62, 16, 62), Rect2(8, -62, 16, 62)]],
	"crib": [15.0, [Rect2(-42, -62, 84, 5), Rect2(-42, -26, 84, 5), Rect2(-44, -66, 5, 66), Rect2(39, -66, 5, 66)]],
	"coffee": [10.0, [Rect2(-40, -28, 80, 6), Rect2(-36, -22, 5, 22), Rect2(31, -22, 5, 22)]],
}
static var _pieces: Array[Wood] = []

var planks: Array[PackedVector2Array] = []
var grains := PackedVector2Array()
var mpa := 0.01                   # kg per px^2 of plank area
var life := -1.0                  # > 0: small splinter that fades
var _broken := false
var _cool := 0.4
var _v_prev := Vector2.ZERO

## Furniture of a TYPES kind standing on the floor at pos.
static func furniture(kind: String, pos: Vector2) -> Wood:
	var w := Wood.new()
	var area := 0.0
	for r: Rect2 in TYPES[kind][1]:
		w.planks.append(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]))
		w.grains.append(Vector2.RIGHT if r.size.x >= r.size.y else Vector2.DOWN)
		area += r.get_area()
	w.mpa = TYPES[kind][0] / area
	w.position = pos
	w._recentre()
	return w

## Moves the body origin to the centre of mass (Godot assumes COM = origin).
func _recentre() -> void:
	var c := Vector2.ZERO
	var a := 0.0
	for p in planks:
		var k := BodyDraw.area(p)
		c += BodyDraw.centroid(p) * k
		a += k
	c /= a
	for i in planks.size():
		var p := planks[i]
		for j in p.size():
			p[j] -= c
		planks[i] = p
	position += c.rotated(rotation)
	mass = a * mpa

func _ready() -> void:
	collision_layer = Game.LAYER_PROP
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP | Game.LAYER_ENEMY
	continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
	contact_monitor = true
	max_contacts_reported = 3
	add_to_group("grabbable")
	for p in planks:
		var cs := CollisionShape2D.new()
		var shp := ConvexPolygonShape2D.new()
		shp.set_point_cloud(p)
		cs.shape = shp
		add_child(cs)
	_pieces.append(self)
	while _pieces.size() > MAX_PIECES:   # cap: oldest small piece goes
		var old: Wood = _pieces.pop_front()
		if is_instance_valid(old):
			old.queue_free()

func _exit_tree() -> void:
	_pieces.erase(self)

func _physics_process(delta: float) -> void:
	if life > 0.0:
		life -= delta
		modulate.a = clampf(life, 0.0, 1.0)
		if life <= 0.0:
			queue_free()

func _integrate_forces(state: PhysicsDirectBodyState2D) -> void:
	_cool -= state.step
	var v := _v_prev
	_v_prev = state.linear_velocity
	if _cool > 0.0 or _broken:
		return
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i)
		var j := state.get_contact_impulse(i).length()
		var hard := other is StaticBody2D
		if other is RigidBody2D and (other as RigidBody2D).freeze:
			continue   # carried / animated (kinematic) bodies push, they do not strike
		if (hard and v.length() > STATIC_V and j > BREAK_J * 0.5) or (not hard and j > BREAK_J):
			var p := state.get_contact_local_position(i)
			break_at.call_deferred(to_local(p), -state.get_contact_local_normal(i), false)
			return

## Bullet through the wood (px/s): returns the exit velocity. Wood barely slows a
## rifle round (~3% energy per cm); thin members snap, wide boards may split.
func on_bullet(point: Vector2, vel: Vector2) -> Vector2:
	var lp := to_local(point)
	var k := _plank_at(lp)
	var t := _thickness(k)
	var keep := maxf(0.5, 1.0 - 0.03 * t / PPM * 100.0)
	var out := vel * sqrt(keep)
	apply_impulse((vel - out) * Bullet.MASS, point - global_position)
	Game.gore.fragments(point, vel.normalized(), 4, false, COLOR.lightened(0.25))
	if BodyDraw.area(planks[k]) > MIN_AREA and (t <= THIN or Game.roll("split", 0.35)):
		break_at.call_deferred(lp, vel.normalized(), t > THIN, k)
	return out

func _plank_at(lp: Vector2) -> int:
	var best := 0
	var bd := INF
	for i in planks.size():
		if Geometry2D.is_point_in_polygon(lp, planks[i]):
			return i
		var d := lp.distance_to(BodyDraw.centroid(planks[i]))
		if d < bd:
			bd = d
			best = i
	return best

## Plank size across its grain (px).
func _thickness(k: int) -> float:
	var g := grains[k].rotated(PI * 0.5)
	var lo := INF
	var hi := -INF
	for p in planks[k]:
		lo = minf(lo, p.dot(g))
		hi = maxf(hi, p.dot(g))
	return hi - lo

## Breaks the body apart at local point lp; plank k (nearest if -1) snaps across
## the grain, or splits along it when lengthwise.
func break_at(lp: Vector2, dir: Vector2, lengthwise := false, k := -1) -> void:
	if _broken or not is_inside_tree():
		return
	_broken = true
	if k < 0:
		k = _plank_at(lp)
	var parts: Array = []
	for i in planks.size():
		if i != k:
			parts.append([planks[i], grains[i], -1.0])
	var g := grains[k]
	var cut := g.rotated(PI * 0.5) if lengthwise else g   # the fracture runs across `cut`
	for piece in _split(planks[k], lp, cut, 1.2 if lengthwise else 3.5):
		parts.append([piece, g, -1.0])
	if not lengthwise:   # a long sliver peels off along the grain at the break
		var s := PackedVector2Array([lp - g * 9.0 + cut.rotated(PI * 0.5) * 0.6, lp + g * 7.0, lp - g * 9.0 - cut.rotated(PI * 0.5) * 0.6])
		parts.append([s, g, 6.0])
	Game.gore.fragments(to_global(lp), dir, 6, true, COLOR.lightened(0.25))
	for pr in parts:
		var poly: PackedVector2Array = pr[0]
		if BodyDraw.area(poly) < 4.0:
			continue
		var w := Wood.new()
		w.planks.append(poly)
		w.grains.append(pr[1])
		w.mpa = mpa
		w.life = pr[2]
		w.transform = transform
		w._recentre()
		get_parent().add_child(w)
		var r := w.global_position - global_position
		w.linear_velocity = linear_velocity + Vector2(-angular_velocity * r.y, angular_velocity * r.x) + dir * randf_range(0.3, 1.5) * PPM
		w.angular_velocity = angular_velocity + randf_range(-3.0, 3.0)
	queue_free()

## Cuts poly along a jagged line through c, perpendicular to `across` (the
## zig-zag teeth, amplitude amp px, are the splinters).
static func _split(poly: PackedVector2Array, c: Vector2, across: Vector2, amp: float) -> Array:
	var line := across.rotated(PI * 0.5)
	var half := PackedVector2Array([c - line * 400.0])
	for i in 21:
		half.append(c + line * (i - 10) * 4.0 + across * amp * (1.0 if i % 2 else -1.0) * randf_range(0.3, 1.0))
	half.append_array([c + line * 400.0, c + line * 400.0 + across * 400.0, c - line * 400.0 + across * 400.0])
	var out: Array = []
	out.append_array(Geometry2D.intersect_polygons(poly, half))
	out.append_array(Geometry2D.clip_polygons(poly, half))
	return out

func _draw() -> void:
	for i in planks.size():
		var p := planks[i]
		var c := COLOR.darkened(0.08 * (i % 3))
		draw_colored_polygon(p, c)
		var g := grains[i]
		var n := g.rotated(PI * 0.5)
		var ctr := BodyDraw.centroid(p)
		var t := _thickness(i)
		for k in [-0.25, 0.2]:   # grain lines
			for seg in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([ctr + n * t * k - g * 200.0, ctr + n * t * k + g * 200.0]), p):
				draw_polyline(seg, c.darkened(0.25), 1.0)
		draw_polyline(p + PackedVector2Array([p[0]]), c.darkened(0.45), 1.0)
