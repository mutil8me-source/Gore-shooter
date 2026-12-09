extends Node2D
## Humanoid enemy built from 16 BodyPart RigidBody2Ds (SkeletonDef).
## Alive: parts are frozen-kinematic and driven by the procedural gait (FK).
## Dead: parts are unfrozen, PinJoint2Ds are created at the anatomical joints
## and per-joint angular limits are enforced here (Godot's PinJoint2D limit
## measures the line between body origins, not relative rotation, so we do it
## ourselves as a velocity-level constraint).

const BodyPart := preload("res://scripts/body_part.gd")

const WALK_SPEED := 1.25 * SkeletonDef.PPM     # m/s -> px/s
const HEALTH_MULT := {"head": 5.0, "chest": 1.4, "abdomen": 1.15, "pelvis": 1.0,
	"upperarm": 0.45, "forearm": 0.35, "hand": 0.25, "thigh": 0.6, "shin": 0.45, "foot": 0.3}

var root_pos := Vector2.ZERO     # ground point under the hips
var facing := -1.0
var phase := 0.0
var amp := 0.0
var alive := true
var health := 100.0
var stagger := 0.0
var kb := 0.0
var vy := 0.0
var parts := {}
var palette := {}
var joints := []      # [PinJoint2D, parent_part, child_part, lo, hi]
var _prev := {}
var _vel := {}
var _breath := 0.0
var _dead_time := 0.0

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var skins := [Color(0.78, 0.6, 0.5), Color(0.6, 0.43, 0.32), Color(0.45, 0.3, 0.22), Color(0.85, 0.7, 0.6)]
	var shirts := [Color(0.3, 0.33, 0.2), Color(0.35, 0.3, 0.22), Color(0.22, 0.25, 0.28), Color(0.4, 0.12, 0.1)]
	palette = {"skin": skins[rng.randi() % skins.size()], "shirt": shirts[rng.randi() % shirts.size()],
		"pants": Color(0.18, 0.18, 0.2).lerp(Color(0.25, 0.22, 0.16), rng.randf()),
		"boots": Color(0.07, 0.06, 0.05), "hair": Color(0.1, 0.07, 0.05).lerp(Color(0.35, 0.25, 0.12), rng.randf()),
		"gloves": Color(0.1, 0.1, 0.1)}
	if rng.randf() < 0.5:
		palette["helmet"] = Color(0.25, 0.28, 0.2)
	for n in SkeletonDef.ORDER:
		var p := BodyPart.new()
		p.setup(n, self, palette)
		add_child(p)
		parts[n] = p
	phase = rng.randf()
	_pose(0.0, true)

func _physics_process(delta: float) -> void:
	if alive:
		_think(delta)
		_pose(delta, false)
	else:
		_dead_time += delta
		_enforce_limits()

func _think(delta: float) -> void:
	var space := get_world_2d().direct_space_state
	var target_speed := 0.0
	var pl = Game.player
	if pl != null and is_instance_valid(pl):
		var d: Vector2 = pl.global_position - root_pos
		if abs(d.x) < 950.0 and abs(d.y) < 220.0 and abs(d.x) > 55.0:
			var want := signf(d.x)
			facing = want
			target_speed = WALK_SPEED
			# wall / ledge checks
			var wall := _ray(space, root_pos + Vector2(0, -40), root_pos + Vector2(facing * 28.0, -40))
			var ground := _ray(space, root_pos + Vector2(facing * 30.0, -10), root_pos + Vector2(facing * 30.0, 70))
			if not wall.is_empty() or ground.is_empty():
				target_speed = 0.0
	var speed: float = lerp(amp * WALK_SPEED, target_speed, clampf(delta * 4.0, 0.0, 1.0))
	if stagger > 0.0:
		speed *= 0.3
	amp = speed / WALK_SPEED
	var dx := facing * speed * delta + kb * delta
	kb = move_toward(kb, 0.0, 400.0 * delta)
	stagger = move_toward(stagger, 0.0, delta * 1.2)
	if abs(kb) > 0.0:
		var blk := _ray(space, root_pos + Vector2(0, -40), root_pos + Vector2(signf(kb) * 28.0, -40))
		if not blk.is_empty():
			kb = 0.0
	root_pos.x += dx
	phase += abs(facing * speed * delta) / (SkeletonDef.STEP_LENGTH * 2.0 * SkeletonDef.H)
	# ground snap / fall
	var g := _ray(space, root_pos + Vector2(0, -30), root_pos + Vector2(0, 40))
	if not g.is_empty() and vy >= 0.0:
		root_pos.y = (g["position"] as Vector2).y
		vy = 0.0
	else:
		vy += 686.0 * delta
		root_pos.y += vy * delta
	_breath += delta

func _ray(space: PhysicsDirectSpaceState2D, a: Vector2, b: Vector2) -> Dictionary:
	var q := PhysicsRayQueryParameters2D.create(a, b, Game.LAYER_WORLD)
	return space.intersect_ray(q)

func _pose(delta: float, initial: bool) -> void:
	var opts := {"stagger": stagger * -1.0, "breath": sin(_breath * 1.6) * 0.02}
	var pose := Gait.solve(phase, amp, facing, opts)
	for n in pose.keys():
		var p = parts[n]
		var xf: Transform2D = pose[n]
		var wt := Transform2D(xf.get_rotation(), root_pos + xf.origin)
		if not initial and delta > 0.0:
			var prev: Transform2D = _prev.get(n, wt)
			_vel[n] = [(wt.origin - prev.origin) / delta, wrapf(wt.get_rotation() - prev.get_rotation(), -PI, PI) / delta]
		_prev[n] = wt
		p.set_facing(facing)
		p.global_transform = wt

## Called by bullets. Returns the take_hit info dictionary.
func on_part_hit(part, point: Vector2, dir: Vector2, power: float) -> Dictionary:
	var info: Dictionary = part.take_hit(point, dir, power)
	if Game.player != null and Game.player.autotest and OS.is_debug_build():
		print("[autotest] hit ", part.seg_name, " len=", snappedf(info["length"], 0.1), " broke=", info["broke"], " hp=", part.state["hp"])
	var mult: float = HEALTH_MULT.get(part.kind, 1.0)
	var blood = Game.blood
	# entry: small back-spatter; exit: bigger spray along travel direction
	blood.spray(point, -dir.rotated(randf_range(-0.4, 0.4)), 0.35, 4)
	if info["length"] > 2.0:
		blood.spray(info["exit"], dir, 1.0, 16)
		blood.add_bleeder(part, info["exit"], dir.rotated(randf_range(-0.6, 0.6)), 14.0, 4.0)
	blood.add_bleeder(part, point, -dir, 8.0, 3.0)
	if alive:
		health -= power * 0.0115 * mult
		kb += dir.x * 70.0
		stagger = 0.35
		if health <= 0.0 or (part.kind == "head" and info["broke"]):
			die(part, dir, power)
		elif info["broke"] and SkeletonDef.is_limb(part.seg_name):
			die(part, dir, power)
	else:
		part.apply_central_impulse(dir * power * 0.12)
	if info["broke"] and part.seg_name != "Hips" and part.kind != "chest" and part.kind != "abdomen":
		sever.call_deferred(part, dir)
	return info

func die(hit_part, dir: Vector2, power: float) -> void:
	if not alive:
		return
	alive = false
	for n in SkeletonDef.ORDER:
		var p = parts[n]
		p.freeze = false
		var v: Array = _vel.get(n, [Vector2.ZERO, 0.0])
		p.linear_velocity = v[0] + Vector2(kb, 0)
		p.angular_velocity = v[1]
	for n in SkeletonDef.ORDER:
		var d: Dictionary = SkeletonDef.SEGMENTS[n]
		if d["parent"] == "":
			continue
		var child = parts[n]
		var parent = parts[d["parent"]]
		var j := PinJoint2D.new()
		j.name = "J_" + d["joint"]
		j.global_position = child.global_position
		j.softness = 0.0
		j.disable_collision = true
		add_child(j)
		j.node_a = j.get_path_to(parent)
		j.node_b = j.get_path_to(child)
		var lim: Vector2 = d["limits"]
		var lo := deg_to_rad(lim.x)
		var hi := deg_to_rad(lim.y)
		if facing < 0.0:
			var t := lo
			lo = -hi
			hi = -t
		var rel0 := wrapf(child.global_rotation - parent.global_rotation, -PI, PI)
		joints.append([j, parent, child, lo, hi, rel0, child.global_rotation - parent.global_rotation])
	if hit_part != null:
		hit_part.apply_impulse(dir * power * 0.18, Vector2.ZERO)
		# the whole body gets a share of the momentum
		(parts["Spine1"] as RigidBody2D).apply_central_impulse(dir * power * 0.25)
	Game.main.on_enemy_killed(self)

func sever(part, dir: Vector2) -> void:
	if part.severed:
		return
	for k in range(joints.size()):
		var jd: Array = joints[k]
		if jd[2] == part:
			part.severed = true
			var j: PinJoint2D = jd[0]
			var stump_pos: Vector2 = j.global_position
			j.queue_free()
			joints.remove_at(k)
			var blood = Game.blood
			blood.spray(stump_pos, dir.rotated(-0.5), 1.0, 22)
			blood.add_bleeder(jd[1], stump_pos, (stump_pos - (jd[1] as Node2D).global_position).normalized(), 26.0, 6.0)
			blood.add_bleeder(part, stump_pos, (stump_pos - (part as Node2D).global_position).normalized(), 18.0, 3.0)
			part.apply_central_impulse(dir * 350.0)
			return

func _enforce_limits() -> void:
	for jd in joints:
		var a: RigidBody2D = jd[1]
		var b: RigidBody2D = jd[2]
		if a.sleeping and b.sleeping:
			continue
		var lo: float = jd[3]
		var hi: float = jd[4]
		# unwrapped relative angle (so a limb that swings past +-180 deg is still
		# pushed back the short way, through the allowed range)
		var now := b.global_rotation - a.global_rotation
		var rel: float = jd[5] + wrapf(now - jd[6], -PI, PI)
		jd[5] = rel
		jd[6] = now
		var relw := b.angular_velocity - a.angular_velocity
		var target := relw * 0.94          # passive muscle/ligament damping
		var err := 0.0
		if rel > hi:
			err = rel - hi
			target = min(target, -err * 14.0)
		elif rel < lo:
			err = rel - lo
			target = max(target, -err * 14.0)
		var delta_w := target - relw
		if abs(delta_w) > 0.0001:
			var ma := a.mass
			var mb := b.mass
			b.angular_velocity += delta_w * ma / (ma + mb)
			a.angular_velocity -= delta_w * mb / (ma + mb)
		# position-level projection for large violations: rotate the child about
		# its proximal joint (its origin) part of the way back into range
		if abs(err) > 0.15:
			b.global_rotation -= err * 0.3
			jd[5] = rel - err * 0.3
			jd[6] = now - err * 0.3

## QA helper: worst joint separation (px) and worst limit violation (deg).
func joint_report() -> Vector2:
	var sep := 0.0
	var viol := 0.0
	for jd in joints:
		var a: RigidBody2D = jd[1]
		var b: RigidBody2D = jd[2]
		var off: Vector2 = (SkeletonDef.SEGMENTS[b.name]["offset"] as Vector2) * SkeletonDef.H
		off.x *= facing
		sep = max(sep, (a.global_transform * off).distance_to(b.global_position))
		var rel: float = jd[5]
		var v: float = max(rel - jd[4], jd[3] - rel)
		viol = max(viol, v)
	return Vector2(sep, rad_to_deg(viol))
