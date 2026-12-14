class_name Player
extends CharacterBody2D
## Player: CharacterBody2D with an articulated side-profile rig (same
## SkeletonDef proportions as the enemies), rifle that follows the
## aim, physical bullets. Walking uses the procedural gait; running, the running
## jump and both landings use motion capture (MocapData, CMU database).
## Round 3 moves (body-shape mocap + procedural/physical whole-body motion):
##  * FLIP  - jump again in the air: tucked somersault (TUCK shape, procedural
##            spin); held = keeps flipping, released = finishes to upright;
##  * ROLL  - touching down mid-flip: rolls on the ground (rolling without
##            slipping, v = w r) until upright, then stands (ROLL shape);
##  * CLIMB - grab at a ledge: procedural root path + CLIMB shape, hands on the edge;
##  * HANG  - grab a ceiling, beam or light fixture: the body becomes a rigid
##            body on a PinJoint2D hinge at the hand (swing by momentum or the
##            stick); the other hand aims and fires the rifle one-handed;
##  * carrying / throwing things: see Grab.
## The whole rig rotates about the hips (`spin`) for flips, rolls and swings.

const H := SkeletonDef.H
const PPM := SkeletonDef.PPM
const MAX_SPEED := 2.6 * PPM          # brisk walk (m/s -> px/s)
const RUN_SPEED := 4.5 * PPM          # run; mocap stride 2.64 m -> ~1.7 strides/s
const ACCEL := 9.0 * PPM
const STOP_DECEL := 14.0 * PPM        # braking while landing a jump to a stop
const JUMP_V := 5.0 * PPM             # ~1.3 m jump
const GUN_LEN := 0.5 * H
const SHOULDER := Vector2(0, -0.8 * H)
const ZOOM := 1.89                     # camera zoom (x1.35 closer than round 3)
const FADE := 0.12                    # s cross-fade between animation states
const HIP_Y := -0.55 * H              # hips (~ centre of mass) above the feet
const FLIP_W := 11.0                  # rad/s tucked somersault (~0.57 s per turn)
const ROLL_R := 0.2 * H               # tucked body rolling radius (0.36 m)
const ROLL_W_MIN := 4.0               # rad/s: you push through a slow roll
const LEDGE_REACH := 160.0            # px above the feet the hands reach (2.3 m)
const CLIMB_T := 1.0                  # s ledge climb
const HANG_PUMP := 260.0 * PPM        # N (px units): swing effort from the stick
const DRAG_THROW := 30.0              # screen px of grab-drag that makes a release a throw
const DRAG_FULL := 140.0              # screen px for a full-strength throw
enum { GROUND, LEAP, LAND_RUN, LAND_STOP, FLIP, ROLL, CLIMB, HANG }
## Melee (CMU mocap subject 86, take 01, retargeted to the side view by mocap/make_melee.py):
## PUNCH = a right cross thrown with the free far arm (frames 2140-2178 + 2208-2240, the
## held guard cut out); KICK = a right front kick (frames 3592-3700). Played faster than
## the slow demonstration take; the trunk (and for the kick the legs) blend in and out
## over MELEE_BLEND so they layer seamlessly on walk / run / jump.
const PUNCH_T := 0.42                 # s
const KICK_T := 0.68
const MELEE_BLEND := 0.25             # fraction of the move spent blending in / out
const PUNCH_P := 18.0                 # kg m/s delivered by a punch (effective mass ~2.5 kg at ~7 m/s)
const KICK_P := 55.0                  # kg m/s front kick (~8 kg at ~7 m/s)
const MELEE_R := 0.1 * H              # px contact radius at the fist / foot
const STATE_NAMES := ["GROUND", "LEAP", "LAND_RUN", "LAND_STOP", "FLIP", "ROLL", "CLIMB", "HANG"]

var facing := 1.0
var aim := Vector2.RIGHT
var phase := 0.0
var run_phase := 0.0
var run_w := 0.0
var amp := 0.0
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
var qa := {}                   # QA: scripted input overrides
var qa_run := false
# whole-body rotation (flip / roll / swing), rad, forward-positive
var spin := 0.0
var spin_w := 0.0
var spin_to := 0.0                    # flip/roll target (a multiple of TAU = upright)
var spin_dir := 1.0                   # facing when the flip started
var pivot_y := HIP_Y
var _ledge_from := Vector2.ZERO
var _ledge_to := Vector2.ZERO
var _ledge_edge := Vector2.ZERO
var _swing: RigidBody2D
var _hang_pin: PinJoint2D
var _hang_anchor: StaticBody2D
var hang_point := Vector2.ZERO
var _pivot := Vector2.ZERO               # round 8: swing pivot; _rope px of chain to the hand
var _rope := 0.0
var _chain := Vector2i(-1, -1)

var rig := PlayerRig.new()
var cam := Camera2D.new()
var grab: Grab
var arms: Armory
var grip_err := Vector2.ZERO   # QA: px near-fist IK shortfall (the weapon follows the fist), far fist to its grip
## Round 7 crouch / cover: a toggle (CROUCH button, C), blended in with crouch_w (a layer on
## every ground animation: walk, run is off, fire, punch, kick, carry, landings); the body
## capsule shrinks. exposure = share of 5 body points (head, chest, hips, knees) the nearest
## man can see past walls / furniture (rays every 0.25 s); under 0.25 he stops advancing.
const CROUCH_DROP := 0.19 * H   # (round 8: matches the crouched head height)
var crouch_on := false
var crouch_w := 0.0
var head_blocked := false              # crouched because there is no headroom
var _cs_face := 1.0
var _cq := PhysicsShapeQueryParameters2D.new()
var _cq_cap := CapsuleShape2D.new()
var exposure := 1.0
var _exp_t := 0.0
var _fire_drag := Vector2.ZERO
var _cs := CollisionShape2D.new()
# per-frame input (filled by _read_input)
var _move := 0.0
var _aim_in := Vector2.ZERO
var _fire := false
var _jump := false
var _run := false
var _grab := false
var _grab_was := false
var _grab_lock := false              # let go of a swing: grab must be re-pressed to catch again
var _grab_drag := Vector2.ZERO
var _punch := false
var _kick := false
var _melee_was := false
var melee := 0                        # 0 none, 1 punch, 2 kick
var melee_t := 0.0
var _melee_hit := false
var _mq := PhysicsShapeQueryParameters2D.new()   # melee strike query (one reused circle)
var _sq := PhysicsRayQueryParameters2D.new()     # muzzle clearance ray
var _q := PhysicsRayQueryParameters2D.new()
var _anim_t := 0.0                    # procedural layers (round 6b): breathing clock,
var _vx_was := 0.0                    # acceleration lean,
var _accel_lean := 0.0
var _last_x := 0.0                    # foot planting (body travel),
var _on_was := true                   # landing compression,
var _fall_v := 0.0
var throw_t := 9.0                    # and the throw follow-through
var throw_k := 0.0

func _ready() -> void:
	Game.player = self
	grab = Grab.new(self)
	arms = Armory.new(self)
	collision_layer = Game.LAYER_PLAYER
	collision_mask = Game.LAYER_WORLD   # furniture stands against the back wall: you pass in front of it
	floor_snap_length = 8.0
	floor_max_angle = deg_to_rad(50)
	_q.collision_mask = Game.LAYER_WORLD
	_sq.collision_mask = Game.LAYER_WORLD | Game.LAYER_ENEMY
	var circle := CircleShape2D.new()
	circle.radius = MELEE_R
	_mq.shape = circle
	var cap := CapsuleShape2D.new()
	cap.radius = 0.06 * H
	cap.height = 0.96 * H
	_cs.shape = cap
	_cq.shape = _cq_cap
	_cq.collision_mask = Game.LAYER_WORLD
	_cq.margin = 0.0
	_cs.position = Vector2(0, -0.48 * H - 1.0)
	add_child(_cs)
	rig.z_index = 4
	rig.z_as_relative = false
	add_child(rig)
	cam.zoom = Vector2(ZOOM, ZOOM)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 6.0
	cam.position = Vector2(0, -0.6 * H)
	add_child(cam)
	Game.level.apply_camera(cam)
func _read_input() -> void:
	var hud := Game.hud
	_move = hud.move
	_aim_in = Vector2.ZERO
	if hud.tap:   # tap-to-aim overrides the stick
		_aim_in = (get_canvas_transform().affine_inverse() * hud.tap_pos - global_position - SHOULDER).normalized()
	elif hud.stick.length() > 0.3:
		_aim_in = hud.stick.normalized()
	_fire = hud.firing
	crouch_on = hud.crouch
	_fire_drag = hud.fire_drag
	if _fire_drag.length() > DRAG_THROW and arms.w()["kind"] == "bow":   # the bow aims like a throw: opposite the drag
		_aim_in = -_fire_drag.normalized()
	_jump = hud.jump
	_run = hud.running
	_grab = hud.grab or Input.is_physical_key_pressed(KEY_G)
	_grab_drag = hud.grab_drag
	_punch = hud.punch
	_kick = hud.kick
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
	if stun_t > 0.0:   # grabbed / thrown: no control
		_move = 0.0
		_jump = false
		_fire = false
		_punch = false
		_kick = false
		_grab = false
		return
	if not qa.is_empty():   # scripted QA input (QaDriver)
		_move = qa.get("move", 0.0)
		_jump = qa.get("jump", false)
		_grab = qa.get("grab", false) or Game.hud.grab
		_grab_drag = qa.get("drag", _grab_drag)
		_fire = qa.get("fire", false)
		_fire_drag = qa.get("fdrag", Vector2.ZERO)
		crouch_on = qa.get("crouch", false)
		_run = qa_run
		_punch = qa.get("punch", false) or Game.hud.punch
		_kick = qa.get("kick", false) or Game.hud.kick
		if qa.has("aim"):
			_aim_in = qa["aim"]
		if _fire_drag.length() > DRAG_THROW and arms.w()["kind"] == "bow":
			_aim_in = -_fire_drag.normalized()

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

## Stick pushed up (back doors), or qa "up" / E.
func wants_up() -> bool:
	if not qa.is_empty():
		return qa.get("up", false)
	return (Game.hud.stick.y < -0.6 and absf(Game.hud.stick.x) < 0.6) or Input.is_physical_key_pressed(KEY_E)

## Hands busy: the rifle is slung (two-handed carry, fireman's carry, climbing, tuck).
func slung() -> bool:
	return grab.mode == Grab.TWO or grab.mode == Grab.SHOULDER or state == CLIMB or state == FLIP or state == ROLL

func _physics_process(delta: float) -> void:
	if dead_t >= 0.0:
		_dead_step(delta)
		return
	hurt_t += delta
	stun_t -= delta
	if hurt_t > REGEN_DELAY:
		health = minf(HP_MAX, health + REGEN * delta)
	_read_input()
	if stun_t > 0.0 and is_instance_valid(held_by) and held_by.alive:   # in an enemy's grip
		global_position = held_by.hold_point()
		velocity = Vector2.ZERO
		_update_rig(delta)
		return
	if _aim_in.length() > 0.2:
		aim = _aim_in.normalized()
	elif absf(_move) > 0.2:
		aim = Vector2(signf(_move), aim.y * 0.9).normalized()
	if absf(aim.x) > 0.05 and state != FLIP and state != ROLL and state != CLIMB:
		facing = signf(aim.x)
	_grab_lock = _grab_lock and _grab
	var pressed := _grab and not _grab_was
	var released := _grab_was and not _grab
	_grab_was = _grab
	state_t += delta
	match state:
		HANG:
			_hang_step(delta, released)
		CLIMB:
			_climb_step(delta)
		_:
			_move_step(delta, pressed, released)
	recoil = move_toward(recoil, 0.0, delta * 6.0)
	_update_rig(delta)
	grab.update(_hold_point(), delta)
	_melee_step(delta)
	if state != HANG and state != CLIMB and stun_t <= 0.0:   # (not thrown out through a door)
		Game.level.check_doors(self, delta)
	arms.step(delta, _fire, _fire_drag)
	_crouch_step(delta)
	cam.offset = cam_focus if cam_focus.is_finite() else cam.offset.lerp(aim * 90.0, clampf(delta * 3.0, 0.0, 1.0))

## Walking, running, jumping, flips and rolls (CharacterBody2D).
func _move_step(delta: float, pressed: bool, released: bool) -> void:
	var load_k := clampf(1.0 - grab.mass / 160.0, 0.45, 1.0) if grab.mode != Grab.NONE else 1.0
	var running := _run and _move * facing > 0.2 and state != LAND_STOP and crouch_w < 0.3
	if state == ROLL:   # rolling without slipping
		velocity.x = spin_dir * spin_w * ROLL_R
	else:
		var target := 0.0 if state == LAND_STOP else clampf(_move, -1.0, 1.0) * (RUN_SPEED if running else MAX_SPEED) * load_k * (1.0 - 0.55 * crouch_w)
		if melee == 2 and is_on_floor() and run_w < 0.2:   # standing on one leg (a running kick keeps its stride)
			target *= 0.25
		velocity.x = move_toward(velocity.x, target, (STOP_DECEL if state == LAND_STOP else ACCEL) * delta)
	var grounded := is_on_floor()
	if grounded:
		coyote = 0.12
		air_t = 0.0
	else:
		coyote -= delta
		air_t += delta
		velocity.y += Game.GRAVITY * delta
	var jump_pressed := _jump and not jump_was_up
	jump_was_up = _jump
	if jump_pressed and coyote > 0.0 and state != ROLL:
		# legs give the same push; a load makes the jump lower (v ~ sqrt(m / (m + load)))
		velocity.y = -JUMP_V * sqrt(SkeletonDef.BODY_MASS / (SkeletonDef.BODY_MASS + grab.mass))
		coyote = 0.0
		_event("jump leap=%s" % (run_w > 0.5))
		if run_w > 0.5:   # running jump: mocap leap
			_set_state(LEAP)
			stop_w = 0.0
	elif jump_pressed and not grounded and (state == GROUND or state == LEAP) and grab.mode <= Grab.ONE:
		_start_flip(FLIP_W)
	# grab: carry / drop / throw, ledges and hanging
	if grab.mode != Grab.NONE:
		if released:
			if _grab_drag.length() > DRAG_THROW:   # slingshot: throw opposite to the drag
				throw_k = clampf(_grab_drag.length() / DRAG_FULL, 0.2, 1.0)
				throw_t = 0.0
				grab.release(-_grab_drag, throw_k)
			else:
				grab.release()
	elif _grab and not _grab_lock and (pressed or not grounded) and state != ROLL:
		if _try_grab(pressed and not (grounded and jump_pressed), grounded and not jump_pressed):   # jump + grab = reaching up: ledges and bars, not the chair at your feet
			return
	move_and_slide()
	for i in get_slide_collision_count():   # push loose props
		var c := get_slide_collision(i)
		var rb := c.get_collider() as RigidBody2D
		if rb:
			rb.apply_central_impulse(-c.get_normal() * 20.0)
	_spin_step(delta)
	_animate(delta, running)

## Flip / roll progress, and easing back upright after a swing release.
func _spin_step(delta: float) -> void:
	match state:
		FLIP:   # angular momentum is kept: slower while the body is open at takeoff, fast in the tuck
			var left0 := spin_to - spin
			var tk := clampf((state_t - 0.05) * 6.0, 0.0, 1.0) * (clampf(left0 / 1.2, 0.0, 1.0) if not _jump else 1.0)
			spin += spin_w * (0.7 + 0.3 * tk) * delta
			if _jump:   # held: keep somersaulting
				spin_to = ceilf(spin / TAU) * TAU
			if is_on_floor():
				var left := spin_to - spin
				if left < 0.7 or left > TAU - 0.5:   # close enough to upright: land on the feet
					_event("flip landed upright")
					spin = 0.0
					_set_state(LAND_STOP)
				else:
					_event("roll left=%.2f" % left)
					_set_state(ROLL)
					pivot_y = HIP_Y
			elif spin >= spin_to:
				_event("flip upright")
				spin = 0.0
				_set_state(GROUND)
		ROLL:
			spin_w = maxf(ROLL_W_MIN, spin_w - 3.0 * delta)
			spin += spin_w * delta
			pivot_y = move_toward(pivot_y, -ROLL_R, 400.0 * delta)
			if spin >= spin_to:
				_event("stand")
				spin = 0.0
				pivot_y = HIP_Y
				_set_state(GROUND)
		_:
			if spin != 0.0:   # e.g. let go of a swing: the body rights itself in the air
				spin = move_toward(wrapf(spin, -PI, PI), 0.0, 9.0 * delta)
				pivot_y = HIP_Y

func _start_flip(w: float) -> void:
	spin_dir = facing
	spin_w = w
	spin = wrapf(spin, -PI, PI)
	spin_to = ceilf(maxf(spin, 0.001) / TAU) * TAU
	pivot_y = HIP_Y
	_event("flip start")
	_set_state(FLIP)

## Grab press: in the air prefer hanging / ledges, on the ground prefer items.
func _try_grab(pressed: bool, grounded: bool) -> bool:
	if pressed and grounded and grab.try_grab(_hand_world()):
		return false
	if _try_hang() or _try_ledge():
		return true
	if pressed and not grounded:
		grab.try_grab(_hand_world())
	return false

func _hand_world() -> Vector2:
	return global_position + Vector2(facing * 0.25 * H, -0.28 * H)   # reach down to the floor too

## Where the held thing goes (world): free hand, chest (two hands) or shoulder.
func _hold_point() -> Vector2:
	match grab.mode:
		Grab.ONE:
			return global_position + rig.transform * rig.pose.pos[SkeletonDef.L_HAND] + Vector2(0, 4)
		Grab.TWO:
			return global_position + Vector2(facing * 0.3 * H, -0.62 * H)
		Grab.SHOULDER:   # on top of the (animated) right shoulder joint
			return global_position + rig.transform * rig.pose.pos[SkeletonDef.R_ARM]
	return global_position

## Ledge in front within reach with standing room on top -> CLIMB.
func _try_ledge() -> bool:
	var space := get_world_2d().direct_space_state
	var fx := facing * 0.2 * H
	_q.from = global_position + Vector2(fx, -LEDGE_REACH)
	_q.to = global_position + Vector2(fx, -0.25 * H)
	var hit := space.intersect_ray(_q)
	if hit.is_empty() or hit["normal"].y > -0.7:
		return false
	var top: float = hit["position"].y
	var edge := Vector2(hit["position"].x, top)
	# find the edge: step back towards the player until the top surface ends
	for k in 6:
		_q.from = Vector2(edge.x - facing * 4.0, top - 4.0)
		_q.to = Vector2(edge.x - facing * 4.0, top + 4.0)
		if space.intersect_ray(_q).is_empty():
			break
		edge.x -= facing * 4.0
	_q.from = Vector2(edge.x + facing * 14.0, top - 4.0)   # standing room on top
	_q.to = Vector2(edge.x + facing * 14.0, top - 0.95 * H)
	if not space.intersect_ray(_q).is_empty():
		return false
	_ledge_from = global_position
	_ledge_to = Vector2(edge.x + facing * 16.0, top - 1.0)
	_ledge_edge = edge
	spin = 0.0
	velocity = Vector2.ZERO
	_cs.disabled = true
	_event("climb start rise=%d" % roundi(global_position.y - top))
	_set_state(CLIMB)
	return true

func _climb_step(delta: float) -> void:
	var u := clampf(state_t / CLIMB_T, 0.0, 1.0)
	global_position = Vector2(lerpf(_ledge_from.x, _ledge_to.x, smoothstep(0.45, 1.0, u)),
		lerpf(_ledge_from.y, _ledge_to.y, smoothstep(0.0, 0.62, u)))
	if u >= 1.0:
		_cs.disabled = false
		_event("climb done")
		_set_state(GROUND)
	_animate(delta, false)

## Ceiling / beam / light fixture above the hand -> HANG on a hinge.
func _try_hang() -> bool:
	var reach := global_position + Vector2(0, -1.18 * H)
	var d: Dangle = Game.level.dangle
	if d:   # round 8: a hanging chain / rope / ring in reach: swing on it about its ceiling mount
		var g := d.grip_near(reach + Vector2(facing * 0.05 * H, 0.08 * H), 0.3 * H)
		if g.x >= 0:
			_chain = g
			_start_hang(d.top(g.x), null, d.point(g.x, g.y).distance_to(d.top(g.x)))
			return true
	var point := Vector2.INF
	var anchor: StaticBody2D = null
	for p in Game.level.hang_points:
		if p.distance_to(reach) < 0.22 * H:
			point = p + Vector2(0, -3)
	if not point.is_finite():
		_q.from = global_position + Vector2(0, -0.7 * H)
		_q.to = reach + Vector2(0, -0.1 * H)
		var hit := _q_hit()
		if hit.is_empty() or hit["normal"].y < 0.7:
			return false
		point = hit["position"] + Vector2(0, 2)
		anchor = hit["collider"] as StaticBody2D
	_start_hang(point, anchor)
	return true

func _q_hit() -> Dictionary:
	return get_world_2d().direct_space_state.intersect_ray(_q)

## point = the pivot (the gripped bar / hook, or a chain's ceiling mount); rope = px of taut
## chain between the pivot and the hand (0 for a bar).
func _start_hang(point: Vector2, anchor: StaticBody2D, rope := 0.0) -> void:
	_pivot = point
	_rope = rope
	if rope <= 0.0:
		_chain = Vector2i(-1, -1)
	hang_point = point
	_swing = RigidBody2D.new()
	_swing.mass = SkeletonDef.BODY_MASS
	_swing.collision_layer = 0
	_swing.collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	_swing.angular_damp = 0.3
	_swing.linear_damp = 0.05
	var cs := CollisionShape2D.new()
	var cap := CapsuleShape2D.new()
	cap.radius = 0.08 * H
	cap.height = 0.9 * H
	cs.shape = cap
	_swing.add_child(cs)
	var arm := 0.63 * H   # hips to the gripping hand, arm overhead
	_swing.add_to_group("persist")
	Game.fx_root.add_child(_swing)
	var rot := wrapf(spin * spin_dir, -PI, PI) if state == FLIP else 0.0
	if rope > 0.0:   # hanging along the chain as it is now
		var gp: Vector2 = Game.level.dangle.point(_chain.x, _chain.y)
		rot = Pose.rot_down(gp - point)
		hang_point = gp
	_swing.global_transform = Transform2D(rot, point + Vector2(0, rope + arm).rotated(rot))
	_swing.linear_velocity = velocity
	_swing.angular_velocity = spin_w * spin_dir if state == FLIP else 0.0
	if anchor == null:
		_hang_anchor = StaticBody2D.new()
		_hang_anchor.collision_layer = 0
		_hang_anchor.add_to_group("persist")
		Game.fx_root.add_child(_hang_anchor)
		_hang_anchor.global_position = point
		anchor = _hang_anchor
	_hang_pin = PinJoint2D.new()
	_hang_pin.disable_collision = true
	_hang_pin.add_to_group("persist")
	Game.fx_root.add_child(_hang_pin)
	_hang_pin.global_position = point
	_hang_pin.node_a = _hang_pin.get_path_to(anchor)
	_hang_pin.node_b = _hang_pin.get_path_to(_swing)
	_cs.disabled = true
	_event("hang start at=%s" % point.round())
	_set_state(HANG)

func _hang_step(delta: float, released: bool) -> void:
	var jump_pressed := _jump and not jump_was_up
	jump_was_up = _jump
	if not is_instance_valid(_swing):
		_set_state(GROUND)
		return
	_swing.apply_central_force(Vector2(_move * HANG_PUMP, 0.0))   # pumping the swing
	if _rope > 0.0:   # the hand rides the end of the taut chain; a chain does not stretch (the soft pin would)
		var r := _swing.global_position - _pivot
		var u := r.normalized()
		var lv := _swing.linear_velocity
		PhysicsServer2D.body_set_state(_swing.get_rid(), PhysicsServer2D.BODY_STATE_TRANSFORM, Transform2D(_swing.rotation, _pivot + u * (_rope + 0.63 * H)))
		PhysicsServer2D.body_set_state(_swing.get_rid(), PhysicsServer2D.BODY_STATE_LINEAR_VELOCITY, lv - u * minf(lv.dot(u), 0.0) - u * maxf(lv.dot(u), 0.0))
		hang_point = _pivot + Vector2(0.0, _rope).rotated(_swing.rotation)
		if Game.level.dangle:
			Game.level.dangle.hold(_chain.x, _chain.y, hang_point)
	global_position = _swing.global_position - Vector2(0, HIP_Y)
	velocity = _swing.linear_velocity
	spin = _swing.rotation * facing
	spin_dir = facing
	pivot_y = HIP_Y
	if released or jump_pressed:
		_end_hang(jump_pressed)
	_animate(delta, false)

func _end_hang(flip: bool) -> void:
	var w := _swing.angular_velocity * facing
	if _rope > 0.0 and Game.level.dangle:
		Game.level.dangle.release()
	_rope = 0.0
	velocity = _swing.linear_velocity
	if flip:
		velocity.y = minf(velocity.y, 0.0) - JUMP_V * 0.5
	_swing.queue_free()
	_hang_pin.queue_free()
	if _hang_anchor:
		_hang_anchor.queue_free()
		_hang_anchor = null
	_cs.disabled = false
	_grab_lock = true
	air_t = 0.2
	coyote = 0.0
	_event("hang release flip=%s" % flip)
	if flip:   # somersault out of the swing, keeping its rotation
		_start_flip(maxf(FLIP_W, w))
	else:
		_set_state(GROUND)

## QA log line (?status only).
func _event(what: String) -> void:
	if Game.main._status:
		print("[event] ", what, " pos=", global_position.round(), " aim=", aim, " vx=", roundi(velocity.x), " spin=", snappedf(spin, 0.01))

func _set_state(s: int) -> void:
	if s != GROUND:
		_event("state %s" % STATE_NAMES[s])
	state = s
	state_t = 0.0
	rig.pose.fade(FADE)

## Gait phases and the GROUND / LEAP / LAND state machine.
func _animate(delta: float, running: bool) -> void:
	var spd := absf(velocity.x)
	amp = lerpf(amp, clampf(spd / (1.6 * PPM), 0.0, 1.5), clampf(delta * 8.0, 0.0, 1.0))
	phase += velocity.x * facing * delta / Pose.stride(amp)   # the supporting foot moves with the floor
	var was := run_w
	run_w = move_toward(run_w, 1.0 if running and is_on_floor() and state <= LAND_STOP else 0.0, delta * 5.0)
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

## Rig-space (facing right, unrotated) point of a world point.
func _rig_point(w: Vector2) -> Vector2:
	var r := rig.transform.affine_inverse() * (w - global_position)
	return Vector2(r.x * facing, r.y)

func _update_rig(delta: float) -> void:
	var p := rig.pose
	var body_rot := spin * (spin_dir if state == FLIP or state == ROLL else facing)
	if stun_t > 0.0 and not is_on_floor():   # thrown: tumbling
		body_rot = -facing * 0.6 * minf(stun_t, 1.0)
	var pivot := Vector2(0.0, pivot_y)
	rig.transform = Transform2D(body_rot, pivot - pivot.rotated(body_rot))
	var aim_b := aim.rotated(-body_rot)
	var aim_r := Vector2(aim_b.x * facing, aim_b.y)   # aim in facing-right body space
	var down := Vector2(-aim_r.y, aim_r.x)
	var stock := Vector2(0.0, -0.012 * H) - aim_r * recoil * 0.03 * H
	p.ik = true
	p.hand_abs = false
	var held := arms.hold(stock, aim_r, down)   # weapon line + fists on its grips (round 8)
	var hw: Array = held["w"]
	p.hand_r = hw[0]
	p.hand_l = hw[1] if hw[1] != null else stock + Vector2(0.07 * H, 0.11 * H)   # one-handed: the free hand guards the chest
	p.hand_rot[0] = held["r"][0]
	p.hand_rot[1] = held["r"][1]
	rig.fist_r = true
	rig.fist_l = hw[1] != null
	p.aim = aim_r
	p.airborne = not is_on_floor() and air_t > 0.08 and state <= LAND_STOP
	p.air_t = clampf(air_t * 3.0, 0.0, 1.0)
	# stairs: the floor slope under the feet (rise per px forward) for the pose's stair layer
	var sl := 0.0
	if is_on_floor() and state <= LAND_STOP and spin == 0.0:
		var n := get_floor_normal()
		sl = clampf(n.x / n.y * facing, -1.0, 1.0) if absf(n.y) > 0.3 else 0.0
	p.slope = move_toward(p.slope, sl, delta * 4.0)
	p.jump_u = clampf((velocity.y + JUMP_V) / (2.0 * JUMP_V), 0.0, 1.0) if p.airborne and state == GROUND else -1.0
	p.lean = aim_r.y * 0.12
	p.head = aim_r.y * 0.35
	p.walk_angles(phase, amp)
	p.lift_w = 0.0
	if grab.mode != Grab.NONE:   # carrying: open hands round the load
		p.hand_rot[1] = NAN
		rig.fist_l = false
		if grab.mode != Grab.ONE:
			p.hand_rot[0] = NAN
			rig.fist_r = false
	match grab.mode:   # hands for what is carried
		Grab.ONE:
			p.hand_l = Vector2(0.1 * H, 0.3 * H)
		Grab.TWO:
			p.hand_r = Vector2(0.27 * H, 0.16 * H)
			p.hand_l = Vector2(0.29 * H, 0.14 * H)
		Grab.SHOULDER:
			p.hand_r = Vector2(0.1 * H, 0.02 * H)
			p.hand_l = Vector2(0.06 * H, -0.04 * H)
	p.ik_l = true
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
		FLIP:   # tuck in, hold the tuck, open out over the last ~70 degrees
			var left := spin_to - spin
			var u := minf(0.45, maxf(0.0, state_t - 0.05) * 3.2) if left > 1.2 or _jump else lerpf(0.75, 0.45, left / 1.2)   # (a beat of set / push before the tuck)
			p.clip_rel(MocapData.TUCK, u, false, 1.0)
			_tuck_arms(p)
			p.lift = pivot_y
			p.lift_w = 1.0
		ROLL:   # rolling on the back, then the stand-up of the mocap roll
			var u := clampf(1.0 - (spin_to - spin) / (1.5 * PI), 0.25, 1.0)
			p.clip_rel(MocapData.ROLL, u, false, 1.0)
			_tuck_arms(p)
			p.lift = pivot_y
			p.lift_w = 1.0
		CLIMB:
			var u := clampf(state_t / CLIMB_T, 0.0, 1.0)
			p.clip_rel(MocapData.CLIMB, u, false, 1.0, 0.0, true)
			p.lift = HIP_Y
			p.lift_w = 1.0
			p.hand_rot[0] = NAN
			p.hand_rot[1] = NAN
			if u < 0.7:   # both hands on the edge
				rig.fist_l = true
				p.hand_abs = true
				p.hand_r = _rig_point(_ledge_edge + Vector2(-facing * 3.0, -2.0))
				p.hand_l = _rig_point(_ledge_edge + Vector2(-facing * 6.0, -2.0))
			# round 7: the feet scramble up the wall face (alternating steps), then the near knee
			# comes up onto the ledge and the body mantles over it
			var wall := _ledge_edge.x - facing * 5.0
			var scr := 1.0 - smoothstep(0.4, 0.58, u)
			for k in 2:
				var ph := u / 0.55 * 2.0 + 0.5 * k
				var dy := lerpf(0.78, 0.32, clampf(u / 0.55, 0.0, 1.0)) * H - 0.1 * H * absf(sin(PI * ph))
				p.foot_to[k] = _rig_point(Vector2(wall, _ledge_edge.y + dy))
				p.foot_w[k] = scr
			var knee_w := smoothstep(0.45, 0.6, u) * (1.0 - smoothstep(0.82, 0.95, u))
			if knee_w > 0.0:   # near leg: knee onto the top, foot tucked behind it
				p.foot_to[0] = _rig_point(_ledge_edge + Vector2(facing * 0.02 * H, -0.02 * H))
				p.foot_w[0] = knee_w
		HANG:   # mocap swing shape indexed by the swing angle and direction
			var a := clampf(rad_to_deg(spin), -49.0, 49.0)
			var u := 0.56 * (a + 49.0) / 98.0 if _swing.angular_velocity * facing >= 0.0 else 0.56 + 0.44 * (49.0 - a) / 98.0
			p.clip_rel(MocapData.HANG, u, true, 1.0)
			p.lift = HIP_Y
			p.lift_w = 1.0
			p.hand_abs = true   # gripping hand on the hinge; the trigger hand aims the rifle
			p.hand_rot[1] = NAN
			rig.fist_l = true
			var sh := Vector2(SkeletonDef.OFF[SkeletonDef.SPINE].x, HIP_Y) + SkeletonDef.OFF[SkeletonDef.CHEST] + SkeletonDef.OFF[SkeletonDef.R_ARM]
			p.hand_l = _rig_point(hang_point)
			p.hand_r = sh + stock + aim_r * 0.24 * H + down * 0.03 * H
	if melee != 0:
		_melee_pose(p)
	if state != CLIMB:
		p.foot_w[0] = 0.0
		p.foot_w[1] = 0.0
	_layers(p, delta)
	p.crouch = crouch_w * (1.0 - run_w) if state <= LAND_STOP and spin == 0.0 else 0.0
	p.finish(facing, delta)
	var sh := p.pos[SkeletonDef.R_ARM]
	var sh_fr := Vector2(sh.x * facing, sh.y)
	var stock_fr := sh_fr + (held["from"] as Vector2)
	var muzzle_fr := sh_fr + (held["to"] as Vector2)
	# the weapon sits in the near fist where the arm actually put it (IK can fall short at full
	# reach): shift it so its grip is the fist centre; the far fist's residual is the grip error
	grip_err = Vector2.ZERO
	if not slung() and p.ik:
		var want: Vector2 = sh_fr + (held["g"][0] as Vector2)
		var shift := _fist_fr(p, SkeletonDef.R_HAND) - want
		grip_err.x = shift.length()
		stock_fr += shift
		muzzle_fr += shift
		if held["g"][1] != null and p.ik_l and melee != 1 and grab.mode == Grab.NONE and not p.hand_abs:
			grip_err.y = _fist_fr(p, SkeletonDef.L_HAND).distance_to(sh_fr + (held["g"][1] as Vector2) + shift)
	rig.facing = facing
	rig.slung = slung()
	if rig.slung:   # rifle across the back: hip to shoulder blade
		var b := p.pos[SkeletonDef.HIPS] + Vector2(-0.07 * H * facing, -0.02 * H)
		var t := p.pos[SkeletonDef.CHEST] + Vector2.from_angle(p.rot[SkeletonDef.CHEST] - PI * 0.5) * 0.14 * H + Vector2(-0.07 * H * facing, 0.0)
		rig.gun_from = b
		rig.gun_to = b + (t - b).normalized() * maxf((held["to"] as Vector2).distance_to(held["from"]), 0.3 * H)
		rig.fist_r = false
	else:
		rig.gun_from = Vector2(stock_fr.x * facing, stock_fr.y)
		rig.gun_to = Vector2(muzzle_fr.x * facing, muzzle_fr.y)
	rig.flash = maxf(0.0, rig.flash - delta * 12.0)
	rig.weapon = arms.cur
	rig.bow_draw = arms.draw
	rig.fist_l = rig.fist_l or melee == 1   # the cross is thrown with a fist
	rig.queue_redraw()
	var gun_w := rig.transform * rig.gun_to
	muzzle_pos = global_position + gun_w

## Fist centre of hand segment h in facing-right rig space (pose already mirrored by facing).
func _fist_fr(p: Pose, h: int) -> Vector2:
	return Vector2(p.pos[h].x * facing, p.pos[h].y) + Vector2(0.0, BodyDraw.FIST_C).rotated(p.rot[h] * facing)

## Procedural layers over the mocap: landing compression, foot planting, speed / acceleration
## lean, kinetic-chain trunk coil (punch, kick, throw), head stabilisation, breathing, smoothing.
func _layers(p: Pose, delta: float) -> void:
	var upright := state <= LAND_STOP and spin == 0.0
	var on := is_on_floor()
	if on and not _on_was and upright:   # touchdown: the mocap landings already absorb most of it
		p.land(_fall_v * (1.0 if state == GROUND else 0.35))
	if not on:
		_fall_v = velocity.y
	_on_was = on
	_anim_t += delta
	p.breath = sin(_anim_t * 1.7) * 0.025 * (1.0 - clampf(amp, 0.0, 1.0)) if upright else 0.0
	var ax := (velocity.x - _vx_was) / delta * facing
	_vx_was = velocity.x
	_accel_lean = lerpf(_accel_lean, clampf(ax / ACCEL, -1.0, 1.0) * 0.08 if on else 0.0, clampf(delta * 8.0, 0.0, 1.0))
	p.tilt = (_accel_lean + 0.05 * absf(velocity.x) / RUN_SPEED * (1.0 - run_w)) if upright else 0.0
	var c := 0.0
	if melee != 0:   # wind-up, then the whip through the strike (over the 86_01 clip)
		var u := melee_t / (PUNCH_T if melee == 1 else KICK_T)
		var us: float = MocapData.PUNCH_STRIKE if melee == 1 else MocapData.KICK_STRIKE
		c = (-0.12 * sin(PI * u / us) if u < us else 0.2 * sin(PI * (u - us) / (1.0 - us))) * (1.0 if melee == 1 else 0.5) * _melee_w()
	elif grab.mode != Grab.NONE and _grab and _grab_drag.length() > DRAG_THROW:   # throw wind-up with the drag
		c = -0.16 * clampf(_grab_drag.length() / DRAG_FULL, 0.0, 1.0)
	throw_t += delta
	if throw_t < 0.35:   # follow-through after a throw
		c += 0.24 * throw_k * sin(PI * throw_t / 0.35)
	p.coil = c + arms.coil()
	p.stab = 0.65 if upright and state != LEAP else 0.0
	p.smooth = true
	var moved := (global_position.x - _last_x) * facing
	_last_x = global_position.x
	p.plant = upright and on and absf(moved) < 40.0
	p.kick_leg = melee == 2
	p.ground_dx = moved if absf(moved) < 40.0 else 0.0

## PUNCH / KICK buttons: press starts a move (not mid-move, not while flipping,
## rolling, climbing or hanging; punching needs a free hand: not while carrying).
func _melee_step(delta: float) -> void:
	var press := (_punch or _kick) and not _melee_was
	_melee_was = _punch or _kick
	if melee != 0:
		melee_t += delta
		var dur := PUNCH_T if melee == 1 else KICK_T
		var strike: float = (MocapData.PUNCH_STRIKE if melee == 1 else MocapData.KICK_STRIKE) * dur
		if not _melee_hit and melee_t >= strike:
			_melee_hit = true
			_strike()
		if melee_t >= dur or (state >= FLIP and state != HANG) or (melee == 1 and state == HANG):
			melee = 0
		return
	if not press or (state >= FLIP and state != HANG):
		return
	if _kick:
		melee = 2
	elif grab.mode == Grab.NONE and state != HANG:   # hanging: one hand on the bar, one on the rifle
		melee = 1
	else:
		return
	melee_t = 0.0
	_melee_hit = false
	_event("%s" % ["", "punch", "kick"][melee])

## Weight of the melee clip: smooth in, hold, smooth out.
func _melee_w() -> float:
	var u := melee_t / (PUNCH_T if melee == 1 else KICK_T)
	return smoothstep(0.0, MELEE_BLEND, u) * (1.0 - smoothstep(1.0 - MELEE_BLEND, 1.0, u))

func _melee_pose(p: Pose) -> void:
	var u := melee_t / (PUNCH_T if melee == 1 else KICK_T)
	var w := _melee_w()
	if melee == 1:   # the far arm throws the cross; the trigger hand keeps the rifle
		p.melee(MocapData.PUNCH, u, w, 0, true, 0.6 if state != GROUND or run_w > 0.2 else 1.0)   # (less trunk twist while running / flying: the stride's lean stays)
		p.ik_l = w < 0.05
		p.hand_r = Vector2(0.06 * H, 0.1 * H) if w > 0.3 else p.hand_r
	else:
		# standing: both legs from the clip, the support foot stays planted (grounding).
		# running / walking / jumping / hanging: only the kicking leg (and a little trunk) comes from the clip,
		# the other leg keeps running, flying or hanging, so it reads as a running or flying kick and
		# blends back into the stride / landing without a pop
		var moving := state == GROUND and (run_w > 0.2 or absf(velocity.x) > 0.3 * MAX_SPEED)
		if state == GROUND and not moving:
			p.melee(MocapData.KICK, u, w, 1, false)
			if p.lift_w > 0.0:
				p.lift_w *= 1.0 - w
		else:
			p.melee(MocapData.KICK, u, w * (0.8 if state == HANG else 1.0), 2, false, 0.35 if state == HANG else 0.6)

## The fist / foot meets whatever is there: living enemies take a blunt hit
## (damage + flinch, knock-down if strong), corpses / props get the impulse, a
## kick smashes wooden furniture.
func _strike() -> void:
	var p := rig.pose
	var tip: Vector2
	if melee == 1:
		tip = p.pos[SkeletonDef.L_HAND]
	else:
		var f := SkeletonDef.R_FOOT
		tip = p.pos[f] + Vector2(Pose.TOE.x * facing, Pose.TOE.y).rotated(p.rot[f])
	var at := global_position + rig.transform * tip
	at.y += clampf(aim.y, -0.6, 0.6) * 0.25 * H   # aimed up / down: the blow lands higher / lower (the face, the groin)
	var dir := Vector2(facing, -0.15 if melee == 1 else -0.3).normalized()
	var mom := (PUNCH_P if melee == 1 else KICK_P)
	_mq.transform = Transform2D(0.0, at)
	_mq.collision_mask = Game.LAYER_ENEMY | Game.LAYER_PROP
	var hit_e := {}
	var n := 0
	for r in get_world_2d().direct_space_state.intersect_shape(_mq, 12):
		var o: Object = r["collider"]
		if grab.bodies.has(o):
			continue
		if o is BodyPart and (o as BodyPart).enemy.alive and (o as BodyPart).attached:
			var e := (o as BodyPart).enemy   # per man: the segment nearest the fist / foot takes it
			if not hit_e.has(e) or (hit_e[e] as Node2D).global_position.distance_squared_to(at) > (o as Node2D).global_position.distance_squared_to(at):
				hit_e[e] = o
		elif o is Wood and melee == 2 and mom * PPM > Wood.BREAK_J:
			(o as Wood).apply_impulse(dir * mom * PPM * 0.3, at - (o as Wood).global_position)
			(o as Wood).break_at.call_deferred((o as Wood).to_local(at), dir)
			n += 1
		elif o is RigidBody2D and not (o as RigidBody2D).freeze:
			var rb := o as RigidBody2D
			rb.apply_impulse(dir * mom * PPM * 0.5, at - rb.global_position)
			n += 1
	for e: Enemy in hit_e:
		e.blunt(hit_e[e], at, dir * mom * PPM, 2.5 if melee == 1 else 8.0, true)
		n += 1
	if n > 0 and state == HANG and is_instance_valid(_swing):   # the kick pushes you back: the swing reacts
		_swing.apply_impulse(-dir * mom * PPM, at - _swing.global_position)
	_event("%s hit=%d at=%s aim=%s" % [["", "punch", "kick"][melee], n, at.round(), aim.snapped(Vector2(0.01, 0.01))])

## Arms wrapped round the shins in a tuck.
func _tuck_arms(p: Pose) -> void:
	p.ik = false
	for k in 2:
		var a := SkeletonDef.R_ARM + 3 * k
		var shin := SkeletonDef.R_SHIN + 3 * k
		p.rot[a] = p.rot[SkeletonDef.CHEST] - 1.9
		p.rot[a + 1] = p.rot[shin] - 0.6
		p.rot[a + 2] = p.rot[a + 1]

## Round 8 crouched collider: shorter (CROUCH_DROP) and wider / forward (the knees come forward
## ~0.2 H): the body keeps the folded legs out of walls.
func _shape_crouch(cap: CapsuleShape2D, w: float) -> void:
	cap.radius = (0.06 + 0.09 * w) * H
	cap.height = 0.96 * H - CROUCH_DROP * w

func _crouch_off(w: float) -> Vector2:
	return Vector2(0.12 * H * w * facing, -(0.96 * H - CROUCH_DROP * w) * 0.5 - 1.0)

## Would the body at crouch weight w overlap the level (walls / ceilings)?
func _blocked_at(w: float) -> bool:
	_shape_crouch(_cq_cap, w)
	_cq.transform = Transform2D(0.0, global_position + _crouch_off(w) + Vector2(0.0, -1.5))
	return not get_world_2d().direct_space_state.intersect_shape(_cq, 1).is_empty()

func _crouch_step(delta: float) -> void:
	var can := state == GROUND or state == LAND_RUN or state == LAND_STOP
	var w0 := crouch_w
	var want := 1.0 if crouch_on and can else 0.0
	var w1 := move_toward(crouch_w, want, delta * (4.0 if can else 10.0))
	if w1 < crouch_w and _blocked_at(w1):   # no room to straighten up (a low ceiling): stay down
		w1 = crouch_w
	head_blocked = w1 > want
	crouch_w = w1
	if crouch_w != w0 or facing != _cs_face:
		_shape_crouch(_cs.shape as CapsuleShape2D, crouch_w)
		_cs.position = _crouch_off(crouch_w)
		_cs_face = facing
	_exp_t -= delta
	if _exp_t > 0.0:
		return
	_exp_t = 0.25
	var best: Enemy = null
	var bd := 15.0 * PPM
	for e in Game.enemies:
		var d := absf(e.root_pos.x - global_position.x)
		if e.alive and e.ko <= 0.0 and d < bd and absf(e.root_pos.y - global_position.y) < 300.0:
			bd = d
			best = e
	if best == null:
		exposure = 1.0
		return
	var eye := best.parts[SkeletonDef.HEAD].global_position
	var space := get_world_2d().direct_space_state
	_q.collision_mask = Game.LAYER_WORLD | Game.LAYER_PROP
	var seen := 0
	for i in [SkeletonDef.HEAD, SkeletonDef.CHEST, SkeletonDef.HIPS, SkeletonDef.R_SHIN, SkeletonDef.L_SHIN]:
		_q.from = eye
		_q.to = global_position + rig.transform * rig.pose.pos[i]
		if space.intersect_ray(_q).is_empty():
			seen += 1
	_q.collision_mask = Game.LAYER_WORLD
	exposure = seen / 5.0

# ---- Round 8: health, wounds, death and respawn. Enemy bullets, blades, fists and feet land on
# the rig's own segments (body_hit: the same anatomy the enemies have): a head hit counts double,
# limbs less. Each hit leaves a layered wound on that segment (cloth -> skin -> muscle -> core) and
# blood. Out of combat for REGEN_DELAY s the player recovers. At 0 he collapses and, after
# RESPAWN_T, comes back at the door he entered the room by (the room's men reset; the dead stay dead).
const HP_MAX := 100.0
const REGEN_DELAY := 5.0
const REGEN := 5.0                    # hp/s
const RESPAWN_T := 2.6
const SEG_MULT := {"head": 2.0, "chest": 1.0, "abdomen": 1.0, "pelvis": 0.9, "upperarm": 0.5, "forearm": 0.45,
	"hand": 0.35, "thigh": 0.6, "shin": 0.5, "foot": 0.4}
const THICK := {"head": 0.065 * H, "chest": 0.065 * H, "abdomen": 0.055 * H, "pelvis": 0.06 * H, "upperarm": 0.03 * H,
	"forearm": 0.025 * H, "hand": 0.02 * H, "thigh": 0.045 * H, "shin": 0.03 * H, "foot": 0.03 * H}
var health := HP_MAX
var god := false                      # QA: hits register but do no harm
var dead_t := -1.0                    # >= 0: down for this long
var hurt_t := 99.0                    # s since the last hit
var stun_t := 0.0                     # s without control (grabbed, thrown)
var held_by: Enemy = null
var hits_taken := 0
var deaths := 0

## First rig segment the world path a -> b passes within its thickness (+ pad):
## {seg, kind, entry (world)} or {}.
func body_hit(a: Vector2, b: Vector2, pad := 0.0) -> Dictionary:
	if dead_t >= 0.0:
		return {}
	var c := global_position + Vector2(0.0, -0.5 * H)
	if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) > 0.8 * H + pad:
		return {}
	var p := rig.pose
	var best := {}
	var bt := INF
	for i in SkeletonDef.COUNT:
		var kind: String = SkeletonDef.SEG[i][8]
		var ax := Vector2(0.0, (-1.0 if i <= SkeletonDef.HEAD else 1.0) * float(SkeletonDef.SEG[i][4]) * H)
		var s0 := global_position + rig.transform * p.pos[i]
		var s1 := global_position + rig.transform * (p.pos[i] + ax.rotated(p.rot[i]))
		var q := Geometry2D.get_closest_points_between_segments(a, b, s0, s1)
		if q[0].distance_to(q[1]) < THICK[kind] + pad:
			var t := a.distance_squared_to(q[0])
			if t < bt:
				bt = t
				best = {"seg": i, "kind": kind, "entry": q[0].move_toward(q[1], maxf(0.0, q[0].distance_to(q[1]) - THICK[kind]))}
	return best

## A hit h (body_hit) travelling dir: dmg before the segment factor; kind 0 bullet / 1 blade / 2 blow;
## push = px/s of knock-back.
func take_hit(h: Dictionary, dir: Vector2, dmg: float, kind: int, push := 0.0) -> void:
	if dead_t >= 0.0 or h.is_empty():
		return
	var i: int = h["seg"]
	var at: Vector2 = h["entry"]
	var k: float = SEG_MULT[h["kind"]]
	hits_taken += 1
	hurt_t = 0.0
	if not god:
		health -= dmg * k
	var xf := rig.pose.xform(i)
	var inv := (rig.global_transform * xf).affine_inverse()
	var loc := inv * at
	var ld := inv.basis_xform(dir)
	rig.add_wound(i, Vector2(loc.x * facing, loc.y), [2.2, 2.4, 4.0][kind], kind, Vector2(ld.x * facing, ld.y).angle())
	Game.blood.spray(at, -dir.rotated(randf_range(-0.5, 0.5)) if kind == 0 else dir.rotated(randf_range(-0.5, 0.5)), 0.5 if kind == 2 else 0.9, 5 if kind == 2 else 12)
	if kind != 2:
		Game.blood.add_bleeder(rig, at, -dir, 6.0, 2.0)
	velocity += dir * push
	recoil = maxf(recoil, 1.4)   # (flinch: the weapon and the shoulders jolt)
	_event("hurt %s %.0f hp=%.0f" % [h["kind"], dmg * k, health])
	if health <= 0.0:
		_die()

func _die() -> void:
	dead_t = 0.0
	deaths += 1
	health = 0.0
	if state == HANG and is_instance_valid(_swing):
		_end_hang(false)
	_cs.disabled = false
	_set_state(GROUND)
	grab.release()
	melee = 0
	stun_t = 0.0
	Game.blood.spray(global_position + Vector2(0, -0.6 * H), Vector2(-facing, -0.3), 1.0, 20)
	_event("player died")

## Collapsing (falls back about the feet, knees giving), then the respawn.
func _dead_step(delta: float) -> void:
	dead_t += delta
	velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
	velocity.y += Game.GRAVITY * delta
	move_and_slide()
	var u := smoothstep(0.0, 0.8, dead_t)
	spin = -0.5 * PI * u
	pivot_y = 0.0
	crouch_w = maxf(crouch_w, 0.6 * (1.0 - u))
	_fire = false
	_move = 0.0
	_update_rig(delta)
	if dead_t > 0.9 and dead_t - delta <= 0.9:
		Game.blood.add_decal(global_position + Vector2(-facing * 0.4 * H, -2.0), Vector2.UP, 16.0)
	if dead_t >= RESPAWN_T:
		_respawn()

func _respawn() -> void:
	dead_t = -1.0
	health = HP_MAX
	hurt_t = 99.0
	spin = 0.0
	pivot_y = HIP_Y
	crouch_w = 0.0
	velocity = Vector2.ZERO
	rig.clear_wounds()
	Game.level.respawn(self)
	_event("respawn %s" % Game.level.room)

## Thrown by an enemy (grab-throw): v px/s, no control for t s.
func thrown(v: Vector2, t: float) -> void:
	held_by = null
	stun_t = t
	velocity = v
