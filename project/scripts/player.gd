class_name Player
extends CharacterBody2D
## Player: CharacterBody2D with an articulated side-profile rig (same
## SkeletonDef proportions as the enemies), rifle + flashlight that follow the
## aim, physical bullets. Walking uses the procedural gait; running, the running
## jump and both landings use motion capture (MocapData, CMU database).

const H := SkeletonDef.H
const PPM := SkeletonDef.PPM
const MAX_SPEED := 2.6 * PPM          # brisk walk (m/s -> px/s)
const RUN_SPEED := 4.5 * PPM          # run; mocap stride 2.64 m -> ~1.7 strides/s
const ACCEL := 9.0 * PPM
const STOP_DECEL := 14.0 * PPM        # braking while landing a jump to a stop
const JUMP_V := 5.0 * PPM             # ~1.3 m jump
const FIRE_INTERVAL := 0.1            # 600 rpm
const GUN_LEN := 0.5 * H
const SHOULDER := Vector2(0, -0.8 * H)
const FADE := 0.12                    # s cross-fade between animation states
enum { GROUND, LEAP, LAND_RUN, LAND_STOP }

var facing := 1.0
var aim := Vector2.RIGHT
var phase := 0.0
var run_phase := 0.0
var run_w := 0.0
var amp := 0.0
var fire_cd := 0.0
var recoil := 0.0
var air_t := 0.0
var coyote := 0.0
var state := GROUND
var state_t := 0.0
var stop_w := 0.0                     # leap: blend towards the run>jump>stop flight
var jump_was_up := false
var kills := 0
var autotest := false   # demo/QA bot: walks to the nearest enemy and shoots it
var muzzle_pos := Vector2.ZERO
var cam_focus := Vector2.INF   # QA lab: fixed camera offset

var rig := PlayerRig.new()
var cam := Camera2D.new()
var flashlight := PointLight2D.new()
var muzzle_light := PointLight2D.new()
# per-frame input (filled by _read_input)
var _move := 0.0
var _aim_in := Vector2.ZERO
var _fire := false
var _jump := false
var _run := false
var _q := PhysicsRayQueryParameters2D.new()

func _ready() -> void:
	Game.player = self
	collision_layer = Game.LAYER_PLAYER
	collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	floor_snap_length = 8.0
	floor_max_angle = deg_to_rad(50)
	_q.collision_mask = Game.LAYER_WORLD
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 0.06 * H
	cap.height = 0.96 * H
	cs.shape = cap
	cs.position = Vector2(0, -0.48 * H - 1.0)
	add_child(cs)
	rig.z_index = 4
	rig.z_as_relative = false
	add_child(rig)
	var occ := LightOccluder2D.new()
	occ.occluder = Game.make_occluder(Transform2D.IDENTITY.scaled(Vector2(H, H)) * PackedVector2Array([Vector2(-0.05, -0.02), Vector2(-0.06, -0.8), Vector2(-0.03, -0.98),
		Vector2(0.03, -0.98), Vector2(0.06, -0.8), Vector2(0.05, -0.02)]))
	occ.occluder_light_mask = 2
	add_child(occ)
	cam.zoom = Vector2(1.4, 1.4)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 6.0
	cam.position = Vector2(0, -0.6 * H)
	var b := Game.level.bounds
	cam.limit_left = int(b.position.x)
	cam.limit_right = int(b.end.x)
	cam.limit_top = int(b.position.y)
	cam.limit_bottom = int(b.end.y - 260)
	add_child(cam)
	_light(flashlight, Game.cone_texture(256, 15.0), 4.0, Color(1.0, 0.96, 0.85), 1.5, true)
	flashlight.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	_light(muzzle_light, Game.radial_texture(256), 2.2, Color(1.0, 0.75, 0.35), 0.0, true)
	_light(PointLight2D.new(), Game.radial_texture(128), 2.2, Color(0.7, 0.75, 0.9), 0.35, false).position = SHOULDER * 0.75

func _light(l: PointLight2D, tex: Texture2D, scale_: float, col: Color, energy: float, shadows: bool) -> PointLight2D:
	l.texture = tex
	l.texture_scale = scale_
	l.color = col
	l.energy = energy
	l.shadow_enabled = shadows
	l.shadow_item_cull_mask = 1     # ignore the player's own occluder
	add_child(l)
	return l

func _read_input() -> void:
	var hud := Game.hud
	_move = hud.move
	_aim_in = Vector2.ZERO
	if hud.tap:   # tap-to-aim overrides the stick
		_aim_in = (get_canvas_transform().affine_inverse() * hud.tap_pos - global_position - SHOULDER).normalized()
	elif hud.stick.length() > 0.3:
		_aim_in = hud.stick.normalized()
	_fire = hud.firing
	_jump = hud.jump
	_run = hud.running
	var kx := float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) \
		- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
	if kx != 0.0:
		_move = kx
		_run = _run or Input.is_physical_key_pressed(KEY_SHIFT)
	_jump = _jump or Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_UP)
	if hud.mouse_active:
		_aim_in = (get_global_mouse_position() - global_position - SHOULDER).normalized()
		_fire = _fire or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	_fire = _fire or Input.is_physical_key_pressed(KEY_J) or Input.is_physical_key_pressed(KEY_CTRL)
	if autotest:
		_autopilot()

func _autopilot() -> void:
	var best: Enemy = null
	var bd := INF
	for e in Game.enemies:
		var dd := e.root_pos.distance_to(global_position)
		if (e.alive or e.dead_time < 1.5) and dd < bd:
			bd = dd
			best = e
	if best:
		var tgt := best.parts[SkeletonDef.HEAD if randf() < 0.3 else SkeletonDef.CHEST].global_position
		_q.from = global_position + SHOULDER
		_q.to = tgt
		var seen := get_world_2d().direct_space_state.intersect_ray(_q).is_empty()
		_aim_in = (tgt - global_position - SHOULDER).normalized()
		_move = signf(best.root_pos.x - global_position.x) if bd > 380.0 or not seen else 0.0
		_fire = bd < 700.0 and seen
		_run = bd > 900.0
		if _move != 0.0 and is_on_wall():
			_jump = not jump_was_up

func _physics_process(delta: float) -> void:
	_read_input()
	if _aim_in.length() > 0.2:
		aim = _aim_in.normalized()
	elif absf(_move) > 0.2:
		aim = Vector2(signf(_move), aim.y * 0.9).normalized()
	if absf(aim.x) > 0.05:
		facing = signf(aim.x)
	var running := _run and _move * facing > 0.2 and state != LAND_STOP
	var target := 0.0 if state == LAND_STOP else clampf(_move, -1.0, 1.0) * (RUN_SPEED if running else MAX_SPEED)
	velocity.x = move_toward(velocity.x, target, (STOP_DECEL if state == LAND_STOP else ACCEL) * delta)
	var grounded := is_on_floor()
	if grounded:
		coyote = 0.12
		air_t = 0.0
	else:
		coyote -= delta
		air_t += delta
		velocity.y += Game.GRAVITY * delta
	if _jump and not jump_was_up and coyote > 0.0:
		velocity.y = -JUMP_V
		coyote = 0.0
		_event("jump leap=%s" % (run_w > 0.5))
		if run_w > 0.5:   # running jump: mocap leap
			_set_state(LEAP)
			stop_w = 0.0
	jump_was_up = _jump
	move_and_slide()
	for i in get_slide_collision_count():   # push loose props
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody2D
		if rb:
			rb.apply_central_impulse(-c.get_normal() * 20.0)
	_animate(delta, running)
	fire_cd -= delta
	recoil = move_toward(recoil, 0.0, delta * 6.0)
	_update_rig(delta)
	if _fire and fire_cd <= 0.0:
		if fire_cd < -0.3:
			_event("fire")
		fire_cd = FIRE_INTERVAL
		_shoot()
	muzzle_light.energy = move_toward(muzzle_light.energy, 0.0, delta * 30.0)
	cam.offset = cam_focus if cam_focus.is_finite() else cam.offset.lerp(aim * 90.0, clampf(delta * 3.0, 0.0, 1.0))

## QA log line (?status only).
func _event(what: String) -> void:
	if Game.main._status:
		print("[event] ", what, " pos=", global_position.round(), " aim=", aim, " vx=", roundi(velocity.x))

func _set_state(s: int) -> void:
	if s != GROUND:
		_event("state %s" % ["GROUND", "LEAP", "LAND_RUN", "LAND_STOP"][s])
	state = s
	state_t = 0.0
	rig.pose.fade(FADE)

## Gait phases and the GROUND / LEAP / LAND state machine.
func _animate(delta: float, running: bool) -> void:
	var spd := absf(velocity.x)
	state_t += delta
	amp = lerpf(amp, clampf(spd / (1.6 * PPM), 0.0, 1.25), clampf(delta * 8.0, 0.0, 1.0))
	phase += velocity.x * facing * delta / lerpf(0.7 * H, 1.2 * H, clampf(spd / MAX_SPEED, 0.0, 1.0))
	var was := run_w
	run_w = move_toward(run_w, 1.0 if running and is_on_floor() else 0.0, delta * 5.0)
	if was == 0.0 and run_w > 0.0:
		run_phase = fposmod(phase, 1.0)   # both cycles start at right heel strike
		_event("run")
	run_phase += spd * delta / (MocapData.RUN_STRIDE * H)
	match state:
		LEAP:
			stop_w = move_toward(stop_w, 0.0 if _run else 1.0, delta * 4.0)
			if is_on_floor() and state_t > 0.1:
				_set_state(LAND_RUN if _run else LAND_STOP)
		LAND_RUN:
			if state_t >= MocapData.LEAP_LAND_TIME:
				run_phase = MocapData.RUN_EXIT_PHASE
				run_w = 1.0
				_set_state(GROUND)
		LAND_STOP:
			if state_t >= MocapData.STOP_LAND_TIME:
				run_w = 0.0
				_set_state(GROUND)

func _update_rig(delta: float) -> void:
	var aim_r := Vector2(aim.x * facing, aim.y)      # aim in facing-right space
	var down := Vector2(-aim_r.y, aim_r.x)
	var stock := Vector2(0.0, -0.012 * H) - aim_r * recoil * 0.03 * H
	var p := rig.pose
	p.ik = true
	p.hand_r = stock + aim_r * 0.13 * H + down * 0.035 * H
	p.hand_l = stock + aim_r * 0.3 * H + down * 0.02 * H
	p.aim = aim_r
	p.airborne = not is_on_floor() and air_t > 0.08
	p.air_t = clampf(air_t * 3.0, 0.0, 1.0)
	p.lean = aim_r.y * 0.12
	p.head = aim_r.y * 0.35
	p.walk_angles(phase, amp)
	p.lift_w = 0.0
	match state:
		GROUND:
			if run_w > 0.0:
				p.lift = p.clip(MocapData.RUN, run_phase, true, run_w)
				p.lift_w = run_w
		LEAP:   # flight progress from the vertical velocity: take-off -> apex -> touchdown
			var u := clampf((velocity.y + JUMP_V) / (2.0 * JUMP_V), 0.0, 1.0)
			p.lift = p.clip(MocapData.LEAP_AIR, u, false, 1.0)
			if stop_w > 0.0:
				p.lift = lerpf(p.lift, p.clip(MocapData.STOP_AIR, u, false, stop_w), stop_w)
			p.lift_w = 1.0
		LAND_RUN:
			p.lift = p.clip(MocapData.LEAP_LAND, state_t / MocapData.LEAP_LAND_TIME, false, 1.0)
			p.lift_w = 1.0
		LAND_STOP:
			p.lift = p.clip(MocapData.STOP_LAND, state_t / MocapData.STOP_LAND_TIME, false, 1.0)
			p.lift_w = 1.0
	p.finish(facing, delta)
	var sh := p.pos[SkeletonDef.R_ARM]
	var stock_fr := Vector2(sh.x * facing, sh.y) + stock
	var muzzle_fr := stock_fr + aim_r * GUN_LEN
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
	# do not spawn bullets inside walls: trace from shoulder to muzzle first;
	# point blank: an enemy between shoulder and muzzle is shot from the shoulder
	_q.from = global_position + SHOULDER
	_q.to = muzzle_pos
	_q.collision_mask = Game.LAYER_WORLD | Game.LAYER_ENEMY
	var hit := get_world_2d().direct_space_state.intersect_ray(_q)
	_q.collision_mask = Game.LAYER_WORLD
	var b := Bullet.new()
	b.velocity = aim.rotated(randf_range(-0.012, 0.012)) * Bullet.SPEED
	if hit.is_empty():
		b.position = muzzle_pos
	elif hit["collider"] is BodyPart:
		b.position = _q.from
	else:
		b.position = hit["position"] - aim * 2.0
	b.exclude.append(get_rid())
	Game.fx_root.add_child(b)
	recoil = 1.0
	muzzle_light.energy = 2.2
	velocity.x -= aim.x * Bullet.MASS * Bullet.MUZZLE_V / SkeletonDef.BODY_MASS * PPM   # real (tiny) recoil momentum
