extends CharacterBody2D
## Player: CharacterBody2D with an articulated side-profile rig (same
## SkeletonDef proportions as the enemies), rifle + flashlight that follow the
## aim, procedural gait, physical bullets.

const Bullet := preload("res://scripts/bullet.gd")
const Rig := preload("res://scripts/player_rig.gd")

const PPM := SkeletonDef.PPM
const H := SkeletonDef.H
const MAX_SPEED := 2.6 * PPM          # brisk walk / jog (m/s -> px/s)
const ACCEL := 9.0 * PPM
const JUMP_V := 5.0 * PPM             # ~1.3 m jump
const GRAVITY := 9.8 * PPM
const FIRE_INTERVAL := 0.1            # 600 rpm
const MUZZLE_SPEED := 2600.0          # gameplay speed (real rifle ~900 m/s) so tracers are visible
const GUN_LEN := 0.5                  # H

var facing := 1.0
var aim := Vector2.RIGHT
var phase := 0.0
var amp := 0.0
var fire_cd := 0.0
var recoil := 0.0
var air_t := 0.0
var coyote := 0.0
var jump_was_up := false
var mouse_mode := false
var kills := 0
var autotest := false   # demo/QA bot: walks to the nearest enemy and shoots it

var rig: Rig
var cam: Camera2D
var flashlight: PointLight2D
var muzzle_light: PointLight2D
var glow: PointLight2D
var muzzle_pos := Vector2.ZERO

func _ready() -> void:
	Game.player = self
	collision_layer = Game.LAYER_PLAYER
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	floor_snap_length = 8.0
	floor_max_angle = deg_to_rad(50)
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 0.06 * H
	cap.height = 0.96 * H
	cs.shape = cap
	cs.position = Vector2(0, -0.48 * H - 1.0)
	add_child(cs)
	rig = Rig.new()
	rig.z_index = 4
	rig.z_as_relative = false
	add_child(rig)
	var occ := LightOccluder2D.new()
	var op := Game.make_occluder(PackedVector2Array([Vector2(-0.05 * H, -0.02 * H), Vector2(-0.06 * H, -0.8 * H), Vector2(-0.03 * H, -0.98 * H),
		Vector2(0.03 * H, -0.98 * H), Vector2(0.06 * H, -0.8 * H), Vector2(0.05 * H, -0.02 * H)]))
	occ.occluder = op
	occ.occluder_light_mask = 2
	add_child(occ)
	cam = Camera2D.new()
	cam.zoom = Vector2(1.4, 1.4)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 6.0
	cam.position = Vector2(0, -0.6 * H)
	var b: Rect2 = Game.level.bounds
	cam.limit_left = int(b.position.x)
	cam.limit_right = int(b.end.x)
	cam.limit_top = int(b.position.y)
	cam.limit_bottom = int(b.end.y - 260)
	add_child(cam)
	flashlight = PointLight2D.new()
	flashlight.texture = Game.cone_texture(256, 15.0)
	flashlight.texture_scale = 4.0
	flashlight.color = Color(1.0, 0.96, 0.85)
	flashlight.energy = 1.5
	flashlight.shadow_enabled = true
	flashlight.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	flashlight.shadow_item_cull_mask = 1     # ignore the player's own occluder
	add_child(flashlight)
	muzzle_light = PointLight2D.new()
	muzzle_light.texture = Game.radial_texture(256)
	muzzle_light.texture_scale = 2.2
	muzzle_light.color = Color(1.0, 0.75, 0.35)
	muzzle_light.energy = 0.0
	muzzle_light.shadow_enabled = true
	muzzle_light.shadow_item_cull_mask = 1
	add_child(muzzle_light)
	glow = PointLight2D.new()
	glow.texture = Game.radial_texture(128)
	glow.texture_scale = 2.2
	glow.color = Color(0.7, 0.75, 0.9)
	glow.energy = 0.35
	glow.position = Vector2(0, -0.6 * H)
	add_child(glow)

func _input_vectors() -> Dictionary:
	var hud = Game.hud
	var move := Vector2.ZERO
	var aim_v := Vector2.ZERO
	var fire := false
	var jump := false
	if hud != null:
		move = hud.move
		aim_v = hud.aim
		fire = hud.firing
		jump = move.y < -0.65
	var kx := 0.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		kx -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		kx += 1.0
	if kx != 0.0:
		move.x = kx
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_UP):
		jump = true
	if hud != null and hud.mouse_active:
		var mp := get_global_mouse_position()
		var from := global_position + Vector2(0, -0.8 * H)
		aim_v = (mp - from).normalized()
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			fire = true
	if Input.is_physical_key_pressed(KEY_J) or Input.is_physical_key_pressed(KEY_CTRL):
		fire = true
	if autotest:
		var best = null
		var bd := INF
		for e in Game.enemies:
			if is_instance_valid(e):
				var dd: float = e.root_pos.distance_to(global_position)
				if (e.alive or e._dead_time < 1.5) and dd < bd:
					bd = dd
					best = e
		if best != null:
			var tgt: Vector2 = best.parts["Head" if randf() < 0.3 else "Spine1"].global_position
			aim_v = (tgt - (global_position + Vector2(0, -0.8 * H))).normalized()
			move.x = signf(best.root_pos.x - global_position.x) if bd > 380.0 else 0.0
			fire = bd < 700.0
			if move.x != 0.0 and is_on_wall():
				jump = not jump_was_up
	return {"move": move, "aim": aim_v, "fire": fire, "jump": jump}

func _physics_process(delta: float) -> void:
	var iv := _input_vectors()
	var move: Vector2 = iv["move"]
	var aim_in: Vector2 = iv["aim"]
	if aim_in.length() > 0.2:
		aim = aim_in.normalized()
	elif abs(move.x) > 0.2:
		aim = Vector2(signf(move.x), aim.y * 0.9).normalized()
	if abs(aim.x) > 0.05:
		facing = signf(aim.x)
	# horizontal
	var target := clampf(move.x, -1.0, 1.0) * MAX_SPEED
	velocity.x = move_toward(velocity.x, target, ACCEL * delta)
	# vertical
	if is_on_floor():
		coyote = 0.12
		air_t = 0.0
	else:
		coyote -= delta
		air_t += delta
		velocity.y += GRAVITY * delta
	var jump: bool = iv["jump"]
	if jump and not jump_was_up and coyote > 0.0:
		velocity.y = -JUMP_V
		coyote = 0.0
	jump_was_up = jump
	move_and_slide()
	# push loose props
	for i in range(get_slide_collision_count()):
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody2D
		if rb != null:
			rb.apply_central_impulse(-c.get_normal() * 20.0)
	# gait
	var spd: float = abs(velocity.x)
	amp = lerp(amp, clampf(spd / (1.6 * PPM), 0.0, 1.25), clampf(delta * 8.0, 0.0, 1.0))
	var cycle_len: float = lerp(0.7 * H, 1.2 * H, clampf(spd / MAX_SPEED, 0.0, 1.0))
	phase += velocity.x * facing * delta / cycle_len
	# shooting
	fire_cd -= delta
	recoil = move_toward(recoil, 0.0, delta * 6.0)
	_update_rig()
	if iv["fire"] and fire_cd <= 0.0:
		fire_cd = FIRE_INTERVAL
		_shoot()
	muzzle_light.energy = move_toward(muzzle_light.energy, 0.0, delta * 30.0)
	cam.offset = cam.offset.lerp(aim * 90.0, clampf(delta * 3.0, 0.0, 1.0))

func _update_rig() -> void:
	var aim_r := Vector2(aim.x * facing, aim.y)      # aim in facing-right space
	var down := Vector2(-aim_r.y, aim_r.x)
	var kick := -aim_r * recoil * 0.03 * H
	var stock := Vector2(0.0, -0.012 * H) + kick
	var targets := {
		"RightHand": stock + aim_r * 0.13 * H + down * 0.035 * H,
		"LeftHand": stock + aim_r * 0.3 * H + down * 0.02 * H,
	}
	var opts := {"arm_targets": targets, "aim": aim_r, "airborne": not is_on_floor() and air_t > 0.08,
		"air_t": clampf(air_t * 3.0, 0.0, 1.0), "lean": aim_r.y * 0.12, "head": aim_r.y * 0.35}
	var pose := Gait.solve(phase, amp, facing, opts)
	var sh: Vector2 = (pose["RightArm"] as Transform2D).origin
	var sh_fr := Vector2(sh.x * facing, sh.y)
	var stock_fr := sh_fr + stock
	var muzzle_fr := stock_fr + aim_r * GUN_LEN * H
	rig.pose = pose
	rig.facing = facing
	rig.gun_from = Vector2(stock_fr.x * facing, stock_fr.y)
	rig.gun_to = Vector2(muzzle_fr.x * facing, muzzle_fr.y)
	rig.flash = muzzle_light.energy
	rig.queue_redraw()
	muzzle_pos = global_position + rig.gun_to
	flashlight.position = rig.gun_to - aim * 4.0
	flashlight.rotation = aim.angle()
	muzzle_light.position = rig.gun_to + aim * 6.0

func _shoot() -> void:
	# do not spawn bullets inside walls: trace from shoulder to muzzle first
	var space := get_world_2d().direct_space_state
	var from := global_position + Vector2(0, -0.8 * H)
	var q := PhysicsRayQueryParameters2D.create(from, muzzle_pos, Game.LAYER_WORLD)
	var start := muzzle_pos
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		start = hit["position"] - aim * 2.0
	var b := Bullet.new()
	var spread := randf_range(-0.012, 0.012)
	b.velocity = aim.rotated(spread) * MUZZLE_SPEED
	b.position = start
	b.exclude.append(get_rid())
	Game.fx_root.add_child(b)
	recoil = 1.0
	muzzle_light.energy = 2.2
	velocity.x -= aim.x * 12.0
