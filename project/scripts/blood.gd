class_name Blood
extends Node2D
## Blood system:
##  * GPUParticles2D pool for liquid-looking sprays/mist (velocity-aligned,
##    stretched droplet sprites; supported by the Compatibility renderer).
##  * Cheap CPU "droplets" (pooled packed arrays, drawn as velocity streaks)
##    that collide with the level rect list and leave persistent splat decals.
##  * Bleeders: wounds/stumps attached to body parts that drip/spurt over time.
##  * Kinds: BLOOD, SPARK, BRAIN (slow pinkish-grey matter), FROTH (bright,
##    aerated lung blood). Heart bleeders pulse fast while the heart beats.
## Decal count is capped (ring buffer) for mobile performance. Decals belong to
## the room (Level stores and restores them); the droplets redraw only while any fly.
## A dead body's wounds jet only while its heart still beats (Enemy.heart_stop,
## 2-3 s after death), then dribble out within ~1 s.
## SCALE trims every blood budget (caps, particle amounts, spray counts, bleed
## rates) uniformly: 0.7 = 30% less blood per enemy than the previous build.

const SCALE := 0.7
const MAX_DROPS := int(260 * SCALE)
const MAX_DECALS := int(420 * SCALE)
const MAX_BLEEDERS := int(28 * SCALE)
const POOL := 8
const HEART_HZ := 2.4               # ~145 bpm, a heart under extreme stress
enum { BLOOD, SPARK, BRAIN, FROTH }
const COLORS := [Color(0.6, 0.01, 0.035), Color(1.0, 0.85, 0.4), Color(0.66, 0.46, 0.5), Color(0.86, 0.12, 0.12)]
const DECAL_COLORS := [Color(0.4, 0.0, 0.02, 0.92), Color(), Color(0.58, 0.42, 0.45, 0.95), Color(0.62, 0.05, 0.06, 0.9)]

var use_gpu := true
var drop_count := 0
var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _kind := PackedInt32Array()
var _decals: Array = []   # [pos, normal, size, color, seed]
var _decal_head := 0
var _decals_dirty := false
var _decal_layer := Node2D.new()
var _bleeders: Array[Dictionary] = []
var _pool: Array[GPUParticles2D] = []
var _pool_i := 0
var _drawn := 0
var jets := 0                     # QA: arterial jets still pumping from dead bodies

func _ready() -> void:
	z_index = 5
	_pos.resize(MAX_DROPS)
	_vel.resize(MAX_DROPS)
	_life.resize(MAX_DROPS)
	_size.resize(MAX_DROPS)
	_kind.resize(MAX_DROPS)
	_decal_layer.z_index = 1
	_decal_layer.z_as_relative = false
	_decal_layer.draw.connect(_draw_decals)
	get_parent().add_child.call_deferred(_decal_layer)
	var mat := ParticleProcessMaterial.new()
	mat.direction = Vector3(1, 0, 0)
	mat.spread = 22.0
	mat.initial_velocity_min = 120.0
	mat.initial_velocity_max = 520.0
	mat.gravity = Vector3(0, Game.GRAVITY, 0)
	mat.damping_min = 20.0
	mat.damping_max = 60.0
	mat.particle_flag_disable_z = true
	mat.particle_flag_align_y = true
	mat.scale_min = 0.12
	mat.scale_max = 0.38
	var c := Curve.new()
	for p in [Vector2(0, 1.0), Vector2(0.7, 0.8), Vector2(1, 0.2)]:
		c.add_point(p)
	mat.scale_curve = CurveTexture.new()
	mat.scale_curve.curve = c
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.02, 0.03, 1))
	g.set_color(1, Color(0.25, 0.0, 0.01, 0))
	g.add_point(0.6, Color(0.5, 0.0, 0.02, 0.95))
	mat.color_ramp = GradientTexture1D.new()
	mat.color_ramp.gradient = g
	for i in POOL:
		var p := GPUParticles2D.new()
		p.process_material = mat
		p.texture = Game.droplet_texture()
		p.amount = int(48 * SCALE)
		p.lifetime = 0.7
		p.one_shot = true
		p.explosiveness = 0.92
		p.emitting = false
		p.local_coords = false
		p.visibility_rect = Rect2(-600, -600, 1200, 1200)
		add_child(p)
		_pool.append(p)

## Spray at pos travelling along dir (drops are scaled by SCALE).
func spray(pos: Vector2, dir: Vector2, strength := 1.0, drops := 10, kind := BLOOD) -> void:
	if use_gpu and kind == BLOOD:
		var p := _pool[_pool_i]
		_pool_i = (_pool_i + 1) % POOL
		p.global_position = pos
		p.rotation = dir.angle()
		p.amount_ratio = clampf(strength, 0.15, 1.0)
		p.restart()
	var base := dir.normalized()
	var slow := 0.55 if kind == BRAIN else 1.0
	for i in roundi(drops * SCALE):
		spawn_drop(pos, base.rotated(randf_range(-0.45, 0.45)) * randf_range(120.0, 460.0) * (0.6 + strength * 0.5) * slow,
			randf_range(1.6, 3.6) * (0.8 + strength * 0.3) * (1.3 if kind == BRAIN else 1.0), kind)

func sparks(pos: Vector2, normal: Vector2) -> void:
	for i in 6:
		spawn_drop(pos, normal.rotated(randf_range(-1.0, 1.0)) * randf_range(150.0, 400.0), 1.2, SPARK)

func spawn_drop(pos: Vector2, vel: Vector2, size: float, kind := BLOOD) -> void:
	var i := drop_count if drop_count < MAX_DROPS else randi() % MAX_DROPS
	drop_count = mini(drop_count + 1, MAX_DROPS)
	_pos[i] = pos
	_vel[i] = vel
	_life[i] = 0.25 if kind == SPARK else 3.0
	_size[i] = size
	_kind[i] = kind

## Wound that keeps leaking: rate in drops/s (scaled by SCALE), speed = jet speed multiplier.
## heart: the enemy whose beating heart drives a fast arterial pulse while alive.
func add_bleeder(node: Node2D, world_pos: Vector2, world_dir: Vector2, rate: float, life: float,
		kind := BLOOD, speed := 1.0, heart: Enemy = null) -> void:
	if _bleeders.size() >= MAX_BLEEDERS:
		_bleeders.pop_front()
	_bleeders.append({"node": node, "local": node.to_local(world_pos), "dir": world_dir.rotated(-node.global_rotation),
		"rate": rate * SCALE, "t": 0.0, "life": life, "max": life, "kind": kind, "speed": speed, "heart": heart})

func add_decal(pos: Vector2, normal: Vector2, size: float, color: Color = DECAL_COLORS[BLOOD]) -> void:
	var d := [pos, normal, size, color, randf() * 100.0]
	if _decals.size() < MAX_DECALS:
		_decals.append(d)
	else:
		_decals[_decal_head] = d
		_decal_head = (_decal_head + 1) % MAX_DECALS
	_decals_dirty = true

func decal_count() -> int:
	return _decals.size()

## Room change: the decals go with the room (Level keeps them); drops and wounds end.
func take_decals() -> Array:
	var out := _decals
	_decals = []
	_decal_head = 0
	_decals_dirty = true
	return out

func restore(d: Array) -> void:
	_decals = d
	_decal_head = 0
	_decals_dirty = true

func clear() -> void:
	drop_count = 0
	_bleeders.clear()
	for p in _pool:
		p.emitting = false
		p.restart()
		p.emitting = false

func _physics_process(delta: float) -> void:
	_update_bleeders(delta)
	var rects := Game.level.rects
	var i := 0
	while i < drop_count:
		var drag := 0.96 if _kind[i] == BRAIN else 0.995   # viscous matter
		var v := _vel[i] * drag + Vector2(0.0, Game.GRAVITY * delta * drag)
		var old := _pos[i]
		var np := old + v * delta
		_life[i] -= delta
		var dead := _life[i] <= 0.0
		if not dead:
			for r in rects:
				if r.has_point(np):
					dead = true
					if _kind[i] != SPARK:
						var n := _surface_normal(r, old)
						var hp := np
						if n.y != 0.0:
							hp.y = r.position.y if n.y < 0.0 else r.end.y
						else:
							hp.x = r.position.x if n.x < 0.0 else r.end.x
						add_decal(hp, n, _size[i] * randf_range(1.2, 2.4), DECAL_COLORS[_kind[i]])
					break
		if dead:   # swap-remove
			drop_count -= 1
			_pos[i] = _pos[drop_count]
			_vel[i] = _vel[drop_count]
			_life[i] = _life[drop_count]
			_size[i] = _size[drop_count]
			_kind[i] = _kind[drop_count]
			continue
		_pos[i] = np
		_vel[i] = v
		i += 1
	if drop_count > 0 or _drawn > 0:   # redraw only while drops fly (and once to clear)
		queue_redraw()
		_drawn = drop_count
	if _decals_dirty:
		_decals_dirty = false
		_decal_layer.queue_redraw()

static func _surface_normal(r: Rect2, from: Vector2) -> Vector2:
	if from.y <= r.position.y:
		return Vector2.UP
	if from.y >= r.end.y:
		return Vector2.DOWN
	return Vector2.LEFT if from.x <= r.position.x else Vector2.RIGHT

func _update_bleeders(delta: float) -> void:
	var now := Time.get_ticks_msec() * 0.001
	var pulse := 0.6 + 0.4 * sin(now * 7.5)   # venous / passive spurt variation
	var beat := pow(maxf(0.0, sin(now * TAU * HEART_HZ)), 3.0)   # sharp systolic spurts
	jets = 0
	for k in range(_bleeders.size() - 1, -1, -1):
		var b := _bleeders[k]
		var node: Node2D = b["node"] if is_instance_valid(b["node"]) else null
		b["life"] -= delta
		if node == null or b["life"] <= 0.0:
			_bleeders.remove_at(k)
			continue
		# the heart stops 2-3 s after death: jets collapse to a short passive dribble
		var owner_e: Enemy = (node as BodyPart).enemy if node is BodyPart else null
		if owner_e and not owner_e.heart_beating():
			if not b.has("stopped"):
				b["stopped"] = true
				b["heart"] = null
				b["speed"] = minf(b["speed"], 0.15)
				b["rate"] *= 0.3
				b["life"] = minf(b["life"], 1.2)
				b["max"] = maxf(b["life"], 0.01)
		elif owner_e and not owner_e.alive:
			jets += 1
		var frac: float = b["life"] / b["max"]
		var heart: Enemy = b["heart"]
		var beating := heart != null and is_instance_valid(heart) and heart.heart_beating()
		var p := (0.25 + 2.2 * beat) if beating else pulse
		b["t"] += delta * b["rate"] * (0.3 + frac) * (p if beating else 1.0)
		while b["t"] >= 1.0:
			b["t"] -= 1.0
			spawn_drop(node.to_global(b["local"]), (b["dir"] as Vector2).rotated(node.global_rotation + randf_range(-0.2, 0.2)) \
				* randf_range(30.0, 140.0) * p * (0.4 + frac) * b["speed"], randf_range(1.4, 2.8), b["kind"])

func _draw() -> void:
	for i in drop_count:
		var p := _pos[i]
		var k := _kind[i]
		var c: Color = COLORS[k]
		match k:
			SPARK:
				draw_line(p - _vel[i] * 0.02, p, c, 1.5)
			BRAIN:
				draw_circle(p, _size[i] * 0.7, c)
				draw_circle(p + Vector2(_size[i] * 0.3, 0.0), _size[i] * 0.4, c.darkened(0.15))
			_:
				draw_line(p - _vel[i] * 0.018, p, c, _size[i])
				draw_circle(p, _size[i] * 0.55, c.lightened(0.05))
				if k == FROTH:
					draw_circle(p + Vector2(0.4, -0.4), _size[i] * 0.25, Color(1.0, 0.8, 0.8, 0.85))   # air bubbles

func _draw_decals() -> void:
	var l := _decal_layer
	for d in _decals:
		var p: Vector2 = d[0]
		var n: Vector2 = d[1]
		var s: float = d[2]
		var c: Color = d[3]
		l.draw_set_transform(p, Vector2(-n.y, n.x).angle(), Vector2(1.0, 0.35))
		l.draw_circle(Vector2.ZERO, s, c)
		l.draw_circle(Vector2(s * 0.9 * sin(d[4]), 0), s * 0.5, c.darkened(0.2))
		l.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if n.x != 0.0 and fmod(d[4], 3.0) < 1.0:   # wall drip
			l.draw_line(p, p + Vector2(0, s * 4.0), c, s * 0.5)
