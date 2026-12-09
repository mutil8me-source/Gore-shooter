class_name Enemy
extends Node2D
## Humanoid enemy built from 16 BodyPart RigidBody2Ds (SkeletonDef).
## Alive: parts are frozen-kinematic and driven by the procedural gait (FK).
## Dead: parts are unfrozen, PinJoint2Ds are created at the anatomical joints
## and per-joint angular limits are enforced here (PinJoint2D has no relative
## rotation limit, so it is done as a velocity-level constraint).

const S := preload("res://scripts/skeleton_def.gd")
const WALK_SPEED := 1.25 * S.PPM     # m/s -> px/s
const HEALTH_MULT := {"head": 5.0, "chest": 1.4, "abdomen": 1.15, "pelvis": 1.0,
	"upperarm": 0.45, "forearm": 0.35, "hand": 0.25, "thigh": 0.6, "shin": 0.45, "foot": 0.3}
const SKINS := [Color(0.78, 0.6, 0.5), Color(0.6, 0.43, 0.32), Color(0.45, 0.3, 0.22), Color(0.85, 0.7, 0.6)]
const SHIRTS := [Color(0.3, 0.33, 0.2), Color(0.35, 0.3, 0.22), Color(0.22, 0.25, 0.28), Color(0.4, 0.12, 0.1)]

## Ragdoll joint: pin + angular limits; rel/prev track the unwrapped relative angle.
class Joint:
	var pin: PinJoint2D
	var a: BodyPart
	var b: BodyPart
	var lo: float
	var hi: float
	var rel: float
	var prev: float

var root_pos := Vector2.ZERO     # ground point under the hips
var facing := -1.0
var phase := 0.0
var amp := 0.0
var alive := true
var health := 100.0
var stagger := 0.0
var kb := 0.0
var vy := 0.0
var dead_time := 0.0
var parts: Array[BodyPart] = []
var joints: Array[Joint] = []
var _pose := Pose.new()
var _prev: Array[Transform2D] = []
var _lin := PackedVector2Array()
var _ang := PackedFloat32Array()
var _breath := 0.0
var _ray := PhysicsRayQueryParameters2D.new()

func _ready() -> void:
	var palette := {"skin": SKINS.pick_random(), "shirt": SHIRTS.pick_random(),
		"pants": Color(0.18, 0.18, 0.2).lerp(Color(0.25, 0.22, 0.16), randf()),
		"boots": Color(0.07, 0.06, 0.05), "hair": Color(0.1, 0.07, 0.05).lerp(Color(0.35, 0.25, 0.12), randf()),
		"gloves": Color(0.1, 0.1, 0.1)}
	if randf() < 0.5:
		palette["helmet"] = Color(0.25, 0.28, 0.2)
	for i in S.COUNT:
		var p := BodyPart.new()
		p.setup(i, self, palette)
		add_child(p)
		parts.append(p)
	_prev.resize(S.COUNT)
	_lin.resize(S.COUNT)
	_ang.resize(S.COUNT)
	_ray.collision_mask = Game.LAYER_WORLD
	phase = randf()
	_apply_pose(0.0)

func _physics_process(delta: float) -> void:
	if alive:
		_think(delta)
		_apply_pose(delta)
	else:
		dead_time += delta
		_enforce_limits()

func _think(delta: float) -> void:
	var space := get_world_2d().direct_space_state
	var target_speed := 0.0
	var pl := Game.player
	if pl:
		var d := pl.global_position - root_pos
		if absf(d.x) < 950.0 and absf(d.y) < 220.0 and absf(d.x) > 55.0:
			facing = signf(d.x)
			# walk unless blocked by a wall or a ledge
			if not _cast(space, Vector2(0, -40), Vector2(facing * 28.0, -40)) and _cast(space, Vector2(facing * 30.0, -10), Vector2(facing * 30.0, 70)):
				target_speed = WALK_SPEED
	var speed := lerpf(amp * WALK_SPEED, target_speed, clampf(delta * 4.0, 0.0, 1.0)) * (0.3 if stagger > 0.0 else 1.0)
	amp = speed / WALK_SPEED
	var dx := facing * speed * delta + kb * delta
	kb = move_toward(kb, 0.0, 400.0 * delta)
	stagger = move_toward(stagger, 0.0, delta * 1.2)
	if kb != 0.0 and _cast(space, Vector2(0, -40), Vector2(signf(kb) * 28.0, -40)):
		kb = 0.0
	root_pos.x += dx
	phase += speed * delta / (S.STEP_LENGTH * 2.0 * S.H)
	# ground snap / fall
	if _cast(space, Vector2(0, -30), Vector2(0, 40)) and vy >= 0.0:
		root_pos.y = _hit_y
		vy = 0.0
	else:
		vy += Game.GRAVITY * delta
		root_pos.y += vy * delta
	_breath += delta

var _hit_y := 0.0
## Ray from root_pos + a to root_pos + b against the level; stores the hit y.
func _cast(space: PhysicsDirectSpaceState2D, a: Vector2, b: Vector2) -> bool:
	_ray.from = root_pos + a
	_ray.to = root_pos + b
	var hit := space.intersect_ray(_ray)
	if hit.is_empty():
		return false
	_hit_y = hit["position"].y
	return true

func _apply_pose(delta: float) -> void:
	_pose.lean = -stagger
	_pose.breath = sin(_breath * 1.6) * 0.02
	_pose.walk(phase, amp, facing)
	for i in S.COUNT:
		var wt := Transform2D(_pose.rot[i], root_pos + _pose.pos[i])
		if delta > 0.0:
			_lin[i] = (wt.origin - _prev[i].origin) / delta
			_ang[i] = wrapf(wt.get_rotation() - _prev[i].get_rotation(), -PI, PI) / delta
		_prev[i] = wt
		parts[i].set_facing(facing)
		parts[i].global_transform = wt

## Called by bullets. Returns the take_hit info dictionary.
func on_part_hit(part: BodyPart, point: Vector2, dir: Vector2, power: float) -> Dictionary:
	var info := part.take_hit(point, dir, power)
	if Game.player.autotest and OS.is_debug_build():
		print("[autotest] hit ", part.name, " len=", snappedf(info["length"], 0.1), " broke=", info["broke"], " hp=", part.state["hp"])
	var blood := Game.blood
	# entry: small back-spatter; exit: bigger spray along travel direction
	blood.spray(point, -dir.rotated(randf_range(-0.4, 0.4)), 0.35, 4)
	if info["length"] > 2.0:
		blood.spray(info["exit"], dir, 1.0, 16)
		blood.add_bleeder(part, info["exit"], dir.rotated(randf_range(-0.6, 0.6)), 14.0, 4.0)
	blood.add_bleeder(part, point, -dir, 8.0, 3.0)
	if alive:
		health -= power * 0.0115 * HEALTH_MULT[part.kind]
		kb += dir.x * 70.0
		stagger = 0.35
		if health <= 0.0 or (info["broke"] and (part.kind == "head" or S.is_limb(part.idx))):
			die(part, dir, power)
	else:
		part.apply_central_impulse(dir * power * 0.12)
	if info["broke"] and part.idx != S.HIPS and part.idx != S.SPINE and part.idx != S.CHEST:
		sever.call_deferred(part, dir)
	return info

func die(hit_part: BodyPart, dir: Vector2, power: float) -> void:
	if not alive:
		return
	alive = false
	for i in S.COUNT:
		var p := parts[i]
		p.freeze = false
		p.linear_velocity = _lin[i] + Vector2(kb, 0)
		p.angular_velocity = _ang[i]
	for i in range(1, S.COUNT):
		var lim: Vector2 = S.SEG[i][5] * (PI / 180.0)
		var j := Joint.new()
		j.a = parts[S.PARENT[i]]
		j.b = parts[i]
		j.lo = lim.x if facing > 0.0 else -lim.y
		j.hi = lim.y if facing > 0.0 else -lim.x
		j.prev = j.b.global_rotation - j.a.global_rotation
		j.rel = wrapf(j.prev, -PI, PI)
		j.pin = PinJoint2D.new()
		j.pin.name = "J_" + S.SEG[i][2]
		j.pin.global_position = j.b.global_position
		j.pin.disable_collision = true
		add_child(j.pin)
		j.pin.node_a = j.pin.get_path_to(j.a)
		j.pin.node_b = j.pin.get_path_to(j.b)
		joints.append(j)
	if hit_part:
		hit_part.apply_impulse(dir * power * 0.18)
		parts[S.CHEST].apply_central_impulse(dir * power * 0.25)   # the whole body gets a share
	Game.main.on_enemy_killed(self)

func sever(part: BodyPart, dir: Vector2) -> void:
	if part.severed:
		return
	for k in joints.size():
		var j := joints[k]
		if j.b == part:
			part.severed = true
			var stump := j.pin.global_position
			j.pin.queue_free()
			joints.remove_at(k)
			Game.blood.spray(stump, dir.rotated(-0.5), 1.0, 22)
			Game.blood.add_bleeder(j.a, stump, (stump - j.a.global_position).normalized(), 26.0, 6.0)
			Game.blood.add_bleeder(part, stump, (stump - part.global_position).normalized(), 18.0, 3.0)
			part.apply_central_impulse(dir * 350.0)
			return

func _enforce_limits() -> void:
	for j in joints:
		var a := j.a
		var b := j.b
		if a.sleeping and b.sleeping:
			continue
		# unwrapped relative angle: a limb swung past +-180 deg is still pushed back the short way
		var now := b.global_rotation - a.global_rotation
		j.rel += wrapf(now - j.prev, -PI, PI)
		j.prev = now
		var relw := b.angular_velocity - a.angular_velocity
		var target := relw * 0.94          # passive muscle/ligament damping
		var err := 0.0
		if j.rel > j.hi:
			err = j.rel - j.hi
			target = minf(target, -err * 14.0)
		elif j.rel < j.lo:
			err = j.rel - j.lo
			target = maxf(target, -err * 14.0)
		var dw := target - relw
		if absf(dw) > 0.0001:
			var inv := 1.0 / (a.mass + b.mass)
			b.angular_velocity += dw * a.mass * inv
			a.angular_velocity -= dw * b.mass * inv
		# position-level projection for large violations: rotate the child about its joint back towards range
		if absf(err) > 0.15:
			b.global_rotation -= err * 0.3
			j.rel -= err * 0.3
			j.prev -= err * 0.3

## QA helper: worst joint separation (px) and worst limit violation (deg).
func joint_report() -> Vector2:
	var sep := 0.0
	var viol := 0.0
	for j in joints:
		var off := S.OFF[j.b.idx]
		sep = maxf(sep, (j.a.global_transform * Vector2(off.x * facing, off.y)).distance_to(j.b.global_position))
		viol = maxf(viol, maxf(j.rel - j.hi, j.lo - j.rel))
	return Vector2(sep, rad_to_deg(viol))
