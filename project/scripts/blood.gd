class_name Blood
extends Node2D
## Blood system:
##  * GPUParticles2D pool for liquid-looking sprays/mist (velocity-aligned,
##    stretched droplet sprites; supported by the Compatibility renderer).
##  * Cheap CPU "droplets" (pooled packed arrays, drawn as velocity streaks)
##    that collide with the level rect list and leave persistent splat decals.
##  * Bleeders: wounds/stumps attached to body parts that drip/spurt over time.
## Decal count is capped (ring buffer) for mobile performance.

const MAX_DROPS := 260
const MAX_DECALS := 420
const MAX_BLEEDERS := 28
const POOL := 10
enum { BLOOD, SPARK }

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
		p.amount = 48
		p.lifetime = 0.7
		p.one_shot = true
		p.explosiveness = 0.92
		p.emitting = false
		p.local_coords = false
		p.visibility_rect = Rect2(-600, -600, 1200, 1200)
		add_child(p)
		_pool.append(p)

## Spray of blood at pos travelling along dir.
func spray(pos: Vector2, dir: Vector2, strength := 1.0, drops := 10) -> void:
	if use_gpu:
		var p := _pool[_pool_i]
		_pool_i = (_pool_i + 1) % POOL
		p.global_position = pos
		p.rotation = dir.angle()
		p.amount_ratio = clampf(strength, 0.15, 1.0)
		p.restart()
	var base := dir.normalized()
	for i in drops:
		spawn_drop(pos, base.rotated(randf_range(-0.45, 0.45)) * randf_range(120.0, 460.0) * (0.6 + strength * 0.5),
			randf_range(1.6, 3.6) * (0.8 + strength * 0.3))

func sparks(pos: Vector2, normal: Vector2) -> void:
	for i in 6:
		spawn_drop(pos, normal.rotated(randf_range(-1.0, 1.0)) * randf_range(150.0, 400.0), 1.2, SPARK)

func spawn_drop(pos: Vector2, vel: Vector2, size: float, kind := BLOOD) -> void:
	var i := drop_count if drop_count < MAX_DROPS else randi() % MAX_DROPS
	drop_count = mini(drop_count + 1, MAX_DROPS)
	_pos[i] = pos
	_vel[i] = vel
	_life[i] = 3.0 if kind == BLOOD else 0.25
	_size[i] = size
	_kind[i] = kind

func add_bleeder(node: Node2D, world_pos: Vector2, world_dir: Vector2, rate: float, life: float) -> void:
	if _bleeders.size() >= MAX_BLEEDERS:
		_bleeders.pop_front()
	_bleeders.append({"node": node, "local": node.to_local(world_pos), "dir": world_dir.rotated(-node.global_rotation),
		"rate": rate, "t": 0.0, "life": life, "max": life})

func add_decal(pos: Vector2, normal: Vector2, size: float, color := Color(0.4, 0.0, 0.02, 0.92)) -> void:
	var d := [pos, normal, size, color, randf() * 100.0]
	if _decals.size() < MAX_DECALS:
		_decals.append(d)
	else:
		_decals[_decal_head] = d
		_decal_head = (_decal_head + 1) % MAX_DECALS
	_decals_dirty = true

func decal_count() -> int:
	return _decals.size()

func _physics_process(delta: float) -> void:
	_update_bleeders(delta)
	var rects := Game.level.rects
	var i := 0
	while i < drop_count:
		var v := _vel[i] * 0.995 + Vector2(0.0, Game.GRAVITY * delta * 0.995)
		var old := _pos[i]
		var np := old + v * delta
		_life[i] -= delta
		var dead := _life[i] <= 0.0
		if not dead:
			for r in rects:
				if r.has_point(np):
					dead = true
					if _kind[i] == BLOOD:
						var n := _surface_normal(r, old)
						var hp := np
						if n.y != 0.0:
							hp.y = r.position.y if n.y < 0.0 else r.end.y
						else:
							hp.x = r.position.x if n.x < 0.0 else r.end.x
						add_decal(hp, n, _size[i] * randf_range(1.2, 2.4))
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
	queue_redraw()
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
	var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.012)   # pulsing arterial spurt
	for k in range(_bleeders.size() - 1, -1, -1):
		var b := _bleeders[k]
		var node: Node2D = b["node"] if is_instance_valid(b["node"]) else null
		b["life"] -= delta
		if node == null or b["life"] <= 0.0:
			_bleeders.remove_at(k)
			continue
		var frac: float = b["life"] / b["max"]
		b["t"] += delta * b["rate"] * (0.3 + frac)
		while b["t"] >= 1.0:
			b["t"] -= 1.0
			spawn_drop(node.to_global(b["local"]), (b["dir"] as Vector2).rotated(node.global_rotation) * randf_range(30.0, 140.0) * pulse * (0.4 + frac),
				randf_range(1.4, 2.8))

func _draw() -> void:
	for i in drop_count:
		var p := _pos[i]
		if _kind[i] == BLOOD:
			draw_line(p - _vel[i] * 0.018, p, Color(0.55, 0.0, 0.03, 0.95), _size[i])
			draw_circle(p, _size[i] * 0.55, Color(0.62, 0.02, 0.04))
		else:
			draw_line(p - _vel[i] * 0.02, p, Color(1.0, 0.85, 0.4), 1.5)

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
