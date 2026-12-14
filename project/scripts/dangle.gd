class_name Dangle
extends Node2D
## Things hanging from the ceiling of the current room (round 7): bulbs on their cables,
## chains with hooks, meat hooks, lanterns, pots, hanging plants, a punch bag, gym rings,
## clothes on a line, wind chimes, a cot mobile. Each is a short verlet chain (the same
## integrator as the intestine ropes) with a weight at the end. They are physical: the
## player or an enemy walking through pushes them, bullets, arrows and melee blows knock
## them, and they collide with the room. Like the ropes they SLEEP when still (no verlet,
## no rect scan, no redraw) and wake when something touches them, so a quiet room costs
## a few AABB tests per frame.

const SEG := 9.0                  # px between chain points
const REST := 24                  # quiet frames before a chain sleeps
const QUIET := 0.0009             # px^2 per step
## kind: [end mass kg, cable colour, cable width]
const KINDS := {
	"bulb": [0.15, Color(0.1, 0.1, 0.1), 1.5], "chain": [2.0, Color(0.35, 0.35, 0.37), 2.5],
	"meat": [25.0, Color(0.4, 0.4, 0.42), 2.0], "lantern": [1.5, Color(0.15, 0.13, 0.1), 1.5],
	"pot": [1.2, Color(0.3, 0.3, 0.3), 1.5], "plant": [3.0, Color(0.55, 0.45, 0.3), 1.2],
	"bag": [30.0, Color(0.25, 0.25, 0.25), 3.0], "rings": [1.0, Color(0.6, 0.55, 0.45), 2.0],
	"clothes": [0.5, Color(0.8, 0.8, 0.75), 1.0], "chime": [0.4, Color(0.3, 0.3, 0.3), 1.0],
	"mobile": [0.2, Color(0.9, 0.9, 0.9), 1.0], "wires": [0.3, Color(0.08, 0.08, 0.1), 2.0],
}

var _kind: Array[String] = []
var _start := PackedInt32Array()  # first point of chain c in _p
var _len := PackedInt32Array()
var _mass := PackedFloat32Array()
var _rest := PackedByteArray()
var _p := PackedVector2Array()
var _o := PackedVector2Array()
var _box: Array[Rect2] = []       # reach of each chain (wake test)

## hang = Rooms "hang" list [x m, length m, kind]; h = ceiling height px.
func setup(hang: Array, h: float) -> void:
	z_index = 3
	z_as_relative = false
	for e in hang:
		var n := maxi(2, int(e[1] * SkeletonDef.PPM / SEG) + 1)
		var top := Vector2(e[0] * SkeletonDef.PPM, -h)
		_kind.append(e[2])
		_start.append(_p.size())
		_len.append(n)
		_mass.append(KINDS[e[2]][0])
		_rest.append(0)
		for k in n:
			var q := top + Vector2(0, k * SEG)
			_p.append(q)
			_o.append(q)
		_box.append(Rect2(top - Vector2(n * SEG, 0), Vector2(2 * n * SEG, n * SEG + 30)))

## Round 8: the player hangs on a chain / rope / ring / bag. The cable from the ceiling to the
## grip is taut (a straight line to the hand); below the hand it hangs on as usual.
var held_c := -1
var held_k := 0
var held_at := Vector2.ZERO

## Nearest chain point (not right at the ceiling) within r px of p: Vector2i(chain, point) or (-1, -1).
func grip_near(p: Vector2, r: float) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := r * r
	for c in _len.size():
		if not _box[c].grow(r).has_point(p):
			continue
		for k in range(2, _len[c]):
			var d := _p[_start[c] + k].distance_squared_to(p)
			if d < bd:
				bd = d
				best = Vector2i(c, k)
	return best

func top(c: int) -> Vector2:
	return _p[_start[c]]

func point(c: int, k: int) -> Vector2:
	return _p[_start[c] + k]

func hold(c: int, k: int, at: Vector2) -> void:
	held_c = c
	held_k = k
	held_at = at
	_rest[c] = 0

func release() -> void:
	held_c = -1

## Number of chains (QA).
func count() -> int:
	return _len.size()

func awake() -> int:
	var n := 0
	for c in _len.size():
		n += 1 if _rest[c] < REST else 0
	return n

## Impulse j (kg px/s) at world point p: the nearest point of any chain within r px moves.
func push(p: Vector2, j: Vector2, r := 10.0) -> bool:
	var hit := false
	for c in _len.size():
		if not _box[c].grow(r).has_point(p):
			continue
		var best := -1
		var bd := r * r
		for k in range(1, _len[c]):
			var d := _p[_start[c] + k].distance_squared_to(p)
			if d < bd:
				bd = d
				best = k
		if best > 0:
			var m := 0.3 + _mass[c] * float(best) / _len[c]   # points near the weight carry its mass
			_o[_start[c] + best] -= j / m * get_physics_process_delta_time()
			_rest[c] = 0
			hit = true
	return hit

## A projectile path from a to b (bullet, arrow): knocks any chain it crosses.
func shot(a: Vector2, b: Vector2, j: Vector2) -> void:
	for c in _len.size():
		if not _box[c].intersects(Rect2(a, Vector2.ZERO).expand(b)):
			continue
		for k in range(1, _len[c]):
			var i := _start[c] + k
			var q := Geometry2D.get_closest_point_to_segment(_p[i], a, b)
			if q.distance_squared_to(_p[i]) < 16.0:
				push(_p[i], j, 6.0)
				break

## A body (player, enemy) occupying rect r moving at v (px/s) brushes the chains it overlaps.
func brush(r: Rect2, v: Vector2) -> void:
	for c in _len.size():
		if not _box[c].intersects(r):
			continue
		for k in range(1, _len[c]):
			var i := _start[c] + k
			if r.has_point(_p[i]):
				var side := signf(_p[i].x - r.get_center().x)
				var tgt := _p[i].x + (v.x * get_physics_process_delta_time() if absf(v.x) > 20.0 else side * 1.5)
				_p[i].x = lerpf(_p[i].x, tgt, 0.5)
				_rest[c] = 0

func _physics_process(delta: float) -> void:
	var pl := Game.player
	if pl and pl.is_inside_tree():
		brush(Rect2(pl.global_position + Vector2(-12, -0.95 * SkeletonDef.H), Vector2(24, 0.95 * SkeletonDef.H)), pl.velocity)
	for e in Game.enemies:
		if e.alive and not e.asleep and e.amp > 0.05:
			brush(Rect2(e.root_pos + Vector2(-10, -0.95 * SkeletonDef.H), Vector2(20, 0.95 * SkeletonDef.H)), Vector2(e.facing * Enemy.WALK_SPEED * e.amp, 0))
	var g := Vector2(0.0, Game.GRAVITY * delta * delta)
	var rects := Game.level.rects
	var moved := false
	for c in _len.size():
		if _rest[c] >= REST:
			continue
		moved = true
		var b := _start[c]
		var n := _len[c]
		for k in range(1, n):
			var i := b + k
			var cur := _p[i]
			_p[i] = cur + (cur - _o[i]) * 0.992 + g
			_o[i] = cur
		for it in 4:
			for k in n - 1:
				var i := b + k
				var d := _p[i + 1] - _p[i]
				var l := d.length()
				if l < 0.001:
					continue
				var corr := d * ((l - SEG) / l)
				if k == 0:
					_p[i + 1] -= corr
				else:
					_p[i] += corr * 0.5
					_p[i + 1] -= corr * 0.5
		if c == held_c:   # taut from the ceiling to the hand (keeps its swing velocity for the let-go)
			for k in range(1, held_k + 1):
				var i := b + k
				var q := _p[b].lerp(held_at, float(k) / held_k)
				_o[i] = _p[i] if k > 1 else q
				_p[i] = q
			_rest[c] = 0
		var shift := 0.0
		for k in range(1, n):
			var i := b + k
			for rc in rects:
				if rc.has_point(_p[i]):   # rests on / slides off what it swings into
					_p[i].y = rc.position.y - 0.1
					_o[i].x = lerpf(_o[i].x, _p[i].x, 0.5)
					break
			shift = maxf(shift, _p[i].distance_squared_to(_o[i]))
		_rest[c] = _rest[c] + 1 if shift < QUIET and _rest[c] < 255 else 0
	if moved:
		queue_redraw()

func _draw() -> void:
	for c in _len.size():
		var b := _start[c]
		var n := _len[c]
		var kd: Array = KINDS[_kind[c]]
		var line := _p.slice(b, b + n)
		draw_polyline(line, kd[1], kd[2])
		var end := _p[b + n - 1]
		var dir := (end - _p[b + n - 2]).normalized()
		_draw_end(_kind[c], end, dir)

func _draw_end(kind: String, e: Vector2, dir: Vector2) -> void:
	var t := Transform2D(Vector2(-dir.y, dir.x), dir, e)   # local: +y along the cable, down
	match kind:
		"bulb":
			draw_circle(t * Vector2(0, 5), 4.0, Color(1.0, 0.95, 0.7))
			draw_circle(t * Vector2(0, 5), 9.0, Color(1.0, 0.9, 0.5, 0.15))
		"chain", "rings":
			draw_arc(t * Vector2(0, 7), 6.0 if kind == "chain" else 9.0, 0, TAU, 14, Color(0.45, 0.45, 0.47) if kind == "chain" else Color(0.6, 0.45, 0.3), 2.5)
		"meat":   # a side of meat on a hook
			draw_arc(t * Vector2(0, 4), 4.0, 0.0, PI, 8, Color(0.6, 0.6, 0.62), 2.0)
			draw_colored_polygon(PackedVector2Array([t * Vector2(-9, 8), t * Vector2(9, 8), t * Vector2(13, 40), t * Vector2(0, 58), t * Vector2(-12, 38)]), Color(0.62, 0.16, 0.14))
			draw_colored_polygon(PackedVector2Array([t * Vector2(-4, 12), t * Vector2(5, 12), t * Vector2(6, 40), t * Vector2(-5, 38)]), Color(0.9, 0.82, 0.75))
		"lantern":
			draw_colored_polygon(PackedVector2Array([t * Vector2(-6, 0), t * Vector2(6, 0), t * Vector2(8, 16), t * Vector2(-8, 16)]), Color(0.2, 0.17, 0.12))
			draw_colored_polygon(PackedVector2Array([t * Vector2(-4, 3), t * Vector2(4, 3), t * Vector2(5, 13), t * Vector2(-5, 13)]), Color(1.0, 0.85, 0.5))
		"pot":
			draw_colored_polygon(PackedVector2Array([t * Vector2(-9, 2), t * Vector2(9, 2), t * Vector2(7, 12), t * Vector2(-7, 12)]), Color(0.55, 0.35, 0.2))
		"plant":
			draw_colored_polygon(PackedVector2Array([t * Vector2(-10, 0), t * Vector2(10, 0), t * Vector2(7, 12), t * Vector2(-7, 12)]), Color(0.6, 0.35, 0.25))
			for k in 5:
				draw_line(t * Vector2(-8 + 4 * k, 0), t * Vector2(-14 + 7 * k, 16 + 6 * (k % 2)), Color(0.2, 0.5, 0.2), 3.0)
		"bag":
			draw_colored_polygon(PackedVector2Array([t * Vector2(-11, 0), t * Vector2(11, 0), t * Vector2(11, 62), t * Vector2(-11, 62)]), Color(0.45, 0.12, 0.1))
			draw_line(t * Vector2(-11, 8), t * Vector2(11, 8), Color(0.15, 0.15, 0.15), 2.0)
		"clothes":
			draw_colored_polygon(PackedVector2Array([t * Vector2(-12, 0), t * Vector2(12, 0), t * Vector2(10, 24), t * Vector2(-10, 24)]), Color(0.3, 0.45, 0.65))
		"chime":
			for k in 3:
				draw_line(t * Vector2(-5 + 5 * k, 0), t * Vector2(-5 + 5 * k, 10 + 4 * k), Color(0.75, 0.7, 0.55), 2.0)
		"mobile":
			draw_line(t * Vector2(-14, 0), t * Vector2(14, 0), Color(0.9, 0.9, 0.9), 1.0)
			for k in 3:
				draw_circle(t * Vector2(-14 + 14 * k, 6), 3.0, [Color(1, 0.5, 0.5), Color(0.5, 0.7, 1), Color(1, 0.9, 0.4)][k])
		"wires":
			draw_line(e, t * Vector2(-3, 6), Color(0.08, 0.08, 0.1), 2.0)
			draw_line(e, t * Vector2(3, 7), Color(0.6, 0.1, 0.1), 2.0)
