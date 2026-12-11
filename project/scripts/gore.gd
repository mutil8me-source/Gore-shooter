class_name Gore
extends Node2D
## Pooled, capped gore physics:
##  * bone fragments - small RigidBody2Ds (2-20 g) thrown out of fractures,
##    recycled oldest-first;
##  * intestine ropes - verlet chains that pay out of abdominal wounds, hang
##    from the wound, swing and pile up on the floor;
##  * the global cap on split-off body pieces (oldest is removed).

const MAX_FRAGS := 36
const FRAG_LIFE := 9.0
const MAX_ROPES := 4
const ROPE_N := 22                # points per intestine
const ROPE_SEG := 2.4             # px between points
const ROPE_PAYOUT := 0.07         # s per new point leaving the wound
const ROPE_W := 4.0
const ROPE_REST := 20             # quiet frames before a rope sleeps (wakes if its anchor moves or it pays out)
const ROPE_QUIET := 0.0004        # px^2 per step
const MAX_PIECES := 24
const GUT := Color(0.78, 0.4, 0.36)

var _frags: Array[RigidBody2D] = []
var _frag_t := PackedFloat32Array()
var _frag_i := 0
var _pieces: Array[BodyPart] = []
# ropes: flat point arrays [rope * ROPE_N + k]
var _p := PackedVector2Array()
var _o := PackedVector2Array()
var _n := PackedInt32Array()      # active points per rope (0 = free)
var _pay := PackedFloat32Array()
var _rest := PackedByteArray()    # frames a rope has been (nearly) motionless; >= ROPE_REST = asleep, skipped
var _held := PackedByteArray()    # 1 while the rope hangs from a live anchor
var _anchor: Array[BodyPart] = []
var _local := PackedVector2Array()
var _rope_i := 0
var _line := PackedVector2Array() # reused draw buffer

func _ready() -> void:
	Game.gore = self
	z_index = 4
	z_as_relative = false
	for i in MAX_FRAGS:
		var f := RigidBody2D.new()
		f.collision_layer = Game.LAYER_DEBRIS
		f.collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
		f.continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
		f.angular_damp = 1.0
		var cs := CollisionShape2D.new()
		cs.shape = ConvexPolygonShape2D.new()
		f.add_child(cs)
		f.draw.connect(_draw_frag.bind(f))
		f.process_mode = Node.PROCESS_MODE_DISABLED
		f.visible = false
		add_child(f)
		_frags.append(f)
	_frag_t.resize(MAX_FRAGS)
	_p.resize(MAX_ROPES * ROPE_N)
	_o.resize(MAX_ROPES * ROPE_N)
	_n.resize(MAX_ROPES)
	_pay.resize(MAX_ROPES)
	_rest.resize(MAX_ROPES)
	_held.resize(MAX_ROPES)
	_local.resize(MAX_ROPES)
	_anchor.resize(MAX_ROPES)
	_line.resize(ROPE_N)

## Bone fragments from a fracture at pos, flying roughly along dir.
func fragments(pos: Vector2, dir: Vector2, count: int, shatter: bool, col := BodyDraw.BONE) -> void:
	for i in count:
		var f := _frags[_frag_i]
		_frag_t[_frag_i] = FRAG_LIFE
		_frag_i = (_frag_i + 1) % MAX_FRAGS
		var sz := randf_range(0.6, 2.2 if shatter else 1.4)
		var pts := PackedVector2Array()
		for k in 3 + randi() % 2:
			pts.append(Vector2.from_angle(TAU * k / 4.0 + randf_range(-0.5, 0.5)) * sz * Vector2(randf_range(1.0, 2.2), 1.0))
		(f.get_child(0) as CollisionShape2D).shape.points = pts
		f.set_meta("poly", pts)
		f.set_meta("col", col)
		f.mass = clampf(sz * sz * 0.004, 0.002, 0.02)   # 2-20 g
		f.process_mode = Node.PROCESS_MODE_INHERIT
		f.visible = true
		f.global_position = pos
		f.rotation = randf() * TAU
		f.linear_velocity = dir.rotated(randf_range(-0.9, 0.9)) * randf_range(2.0, 9.0) * SkeletonDef.PPM
		f.angular_velocity = randf_range(-30.0, 30.0)
		f.queue_redraw()

func _draw_frag(f: RigidBody2D) -> void:
	var pts: PackedVector2Array = f.get_meta("poly", PackedVector2Array())
	if pts.size() >= 3:
		f.draw_colored_polygon(pts, f.get_meta("col", BodyDraw.BONE))

## Room change: frees ropes, hides fragments, forgets pieces.
func clear() -> void:
	for r in MAX_ROPES:
		_n[r] = 0
	for i in MAX_FRAGS:
		_frag_t[i] = 0.0
		_frags[i].process_mode = Node.PROCESS_MODE_DISABLED
		_frags[i].visible = false
	_pieces.clear()
	queue_redraw()

## Starts an intestine rope paying out of the wound at world pos (oldest rope reused).
func spill(part: BodyPart, pos: Vector2, dir: Vector2) -> bool:
	var r := _rope_i
	_rope_i = (_rope_i + 1) % MAX_ROPES
	_anchor[r] = part
	_local[r] = part.to_local(pos)
	_n[r] = 1
	_pay[r] = 0.0
	_rest[r] = 0
	_p[r * ROPE_N] = pos
	_o[r * ROPE_N] = pos - dir * 1.5
	return true

## Global cap on split-off pieces: frees the oldest piece when full.
func claim_piece() -> bool:
	while _pieces.size() >= MAX_PIECES:
		var old := _pieces.pop_front() as BodyPart
		if is_instance_valid(old):
			old.enemy.remove_piece(old)
	return true

func track_piece(p: BodyPart) -> void:
	_pieces.append(p)

func _physics_process(delta: float) -> void:
	for i in MAX_FRAGS:
		if _frag_t[i] > 0.0:
			_frag_t[i] -= delta
			if _frag_t[i] <= 0.0:
				_frags[i].process_mode = Node.PROCESS_MODE_DISABLED
				_frags[i].visible = false
	var g := Vector2(0.0, Game.GRAVITY * delta * delta)
	var rects := Game.level.rects
	var moved := false
	for r in MAX_ROPES:
		var n := _n[r]
		if n == 0:
			continue
		var base := r * ROPE_N
		var a := _anchor[r]
		var held := is_instance_valid(a)
		var asleep := _rest[r] >= ROPE_REST
		if held:
			var ap := a.to_global(_local[r])
			if asleep and ap.distance_squared_to(_p[base]) > 0.01:   # the body it hangs from moved
				asleep = false
			_pay[r] += delta
			if _pay[r] > ROPE_PAYOUT and n < ROPE_N:
				_pay[r] = 0.0
				asleep = false
				# new loop squeezes out of the wound: shift the chain outward
				for k in range(n, 0, -1):
					_p[base + k] = _p[base + k - 1]
					_o[base + k] = _o[base + k - 1]
				n += 1
				_n[r] = n
			_p[base] = ap
			_o[base] = ap
		elif _held[r] != 0:   # the anchor is gone (piece removed): fall
			asleep = false
		_held[r] = 1 if held else 0
		if asleep:
			continue
		moved = true
		# verlet integration
		for k in range(1 if held else 0, n):
			var i := base + k
			var cur := _p[i]
			_p[i] = cur + (cur - _o[i]) * 0.985 + g
			_o[i] = cur
		# distance constraints
		for it in 4:
			for k in n - 1:
				var i := base + k
				var d := _p[i + 1] - _p[i]
				var l := d.length()
				if l < 0.001:
					continue
				var c := d * (0.5 * (l - ROPE_SEG) / l)
				if k == 0 and held:
					_p[i + 1] -= c * 2.0
				else:
					_p[i] += c
					_p[i + 1] -= c
		# level collision: push out of solid rects (top surface), with friction
		var shift := 0.0
		for k in n:
			var i := base + k
			for rc in rects:
				if rc.has_point(_p[i]):
					_p[i].y = rc.position.y - 0.1
					_o[i].x = lerpf(_o[i].x, _p[i].x, 0.6)
					break
			shift = maxf(shift, _p[i].distance_squared_to(_o[i]) if k > 0 or not held else 0.0)
		# a full-length rope that barely moved for a while goes to sleep
		_rest[r] = _rest[r] + 1 if n == ROPE_N and shift < ROPE_QUIET and _rest[r] < 255 else 0
	if moved:
		queue_redraw()

func _draw() -> void:
	for r in MAX_ROPES:
		var n := _n[r]
		if n < 2:
			continue
		_line.resize(n)
		for k in n:   # small sideways wiggle reads as coiled loops of bowel
			var i := r * ROPE_N + k
			var t := _p[mini(i + 1, r * ROPE_N + n - 1)] - _p[maxi(i - 1, r * ROPE_N)]
			_line[k] = _p[i] + Vector2(-t.y, t.x).normalized() * sin(k * 1.1) * 1.1
		draw_polyline(_line, GUT.darkened(0.45), ROPE_W + 1.2)
		draw_polyline(_line, GUT, ROPE_W)
		draw_polyline(_line, GUT.lightened(0.3), 0.8)
	_line.resize(ROPE_N)
