class_name QaDriver
extends Node
## Scripted native QA scenarios (?qa=name, prints "[qa] name PASS|FAIL detail"
## and quits). Drives Player.qa inputs, or real touch events for the HUD tests.
## Positions are room points (Rooms qa dicts, metres).

var pl: Player
var inp := {}
var detail := ""
var max_spin := 0.0
var max_swing := 0.0
var states := {}
var _nan_seen := false

func _ready() -> void:
	pl = Game.player
	_run.call_deferred()

func _physics_process(_d: float) -> void:
	pl.qa = inp if not inp.is_empty() else {"_": 1}
	max_spin = maxf(max_spin, pl.spin)
	if pl.state == Player.HANG:
		max_swing = maxf(max_swing, absf(wrapf(pl.spin, -PI, PI)))
	states[Player.STATE_NAMES[pl.state]] = true
	if not _nan_seen:   # a physics blow-up anywhere fails loudly (it once hid in the web build only)
		for e in Game.enemies:
			for bp in e._all_parts():
				if is_instance_valid(bp) and not bp.global_position.is_finite():
					_nan_seen = true
					print("[qa] NAN in ", e.name, " ", bp.name, " dead_t=%.2f" % e.dead_time)
					break

func wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout

func _run() -> void:
	await wait(0.6)   # settle on the floor
	var name := Game.arg("qa")
	pl.god = not name.begins_with("ai") or name == "aiperf"   # (scenarios that test other things: hits do no harm)
	if Game.arg("slowmo") != "":   # screenshots: slow motion
		Engine.time_scale = Game.arg("slowmo").to_float()
	print("[qa] start ", name)
	var ok: bool = await call("t_" + name)
	print("[qa] ", name, " ", "PASS" if ok else "FAIL", " ", detail)
	if not Game.flag("hold"):
		get_tree().quit()

func _place(p: Vector2) -> void:
	pl.global_position = p
	pl.velocity = Vector2.ZERO
	await wait(0.4)

## Loads room `name` (if needed) and stands at its qa point `key`.
func _go(room: String, key: String) -> void:
	if Game.level.room != room:
		Game.level.load_room(room)
	var q: Array = Rooms.ROOMS[room].qa[key]
	await _place(Vector2(q[0] * Player.PPM, -q[1] * Player.PPM - 10.0))

func _upright() -> bool:
	return pl.state == Player.GROUND and pl.spin == 0.0 and pl.is_on_floor()

## jump, tap jump again mid-air, let go: one full flip, finishes upright
func t_flip() -> bool:
	inp = {"jump": true}
	await wait(0.12)
	inp = {}
	await wait(0.08)
	inp = {"jump": true}
	await wait(0.06)
	inp = {}
	await wait(2.0)
	detail = "max_spin=%.2f states=%s" % [max_spin, states.keys()]
	return states.has("FLIP") and max_spin >= TAU * 0.95 and _upright()

## holding the mid-air jump keeps flipping (> 1 turn), lands in a roll, stands up
func t_fliphold() -> bool:
	await _go("Garage", "flip")
	inp = {"jump": true}
	await wait(0.12)
	inp = {}
	await wait(0.05)
	inp = {"jump": true}
	await wait(1.2)
	inp = {}
	await wait(2.5)
	detail = "max_spin=%.2f states=%s" % [max_spin, states.keys()]
	return max_spin > TAU * 1.2 and states.has("ROLL") and _upright()

## a late flip lands mid-rotation: rolls on the ground until upright, then stands
func t_roll() -> bool:
	await _go("Lobby", "lab")
	inp = {"jump": true, "move": 1.0}
	await wait(0.12)
	inp = {"move": 1.0}
	await wait(0.62)
	inp = {"jump": true, "move": 1.0}
	await wait(0.05)
	inp = {}
	await wait(2.5)
	detail = "max_spin=%.2f states=%s x=%d" % [max_spin, states.keys(), roundi(pl.global_position.x)]
	return states.has("ROLL") and _upright()

## ledge: jump + hold grab under the garage loft (2.43 m) -> on top
func t_ledge() -> bool:
	await _go("Garage", "ledge")
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.15)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(1.6)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.5)
	detail = "pos=%s states=%s grab=%d" % [pl.global_position.round(), states.keys(), pl.grab.mode]
	return states.has("CLIMB") and absf(pl.global_position.y + 2.1 * Player.PPM) < 6.0 and _upright()

## hang from a light fixture, swing with the stick, fire one-handed, let go
func t_hang() -> bool:
	await _go("Garage", "hang")
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.2)
	for i in 6:   # pump the swing
		inp = {"grab": true, "move": 1.0 if i % 2 == 0 else -1.0, "aim": Vector2(1, 0.3)}
		await wait(0.55)
	var hung := pl.state == Player.HANG
	var n0 := pl.arms.shots
	inp = {"grab": true, "fire": true, "aim": Vector2(1, 0.2)}
	await wait(0.25)
	var shots := pl.arms.shots > n0 and pl.state == Player.HANG and not pl.rig.slung
	inp = {}
	await wait(1.5)
	detail = "hung=%s swing=%.2f rad fired=%s states=%s" % [hung, max_swing, shots, states.keys()]
	return hung and max_swing > 0.35 and shots and _upright()

## two-handed crate: pick up, carry, slingshot-throw into the table: it breaks
func t_carry() -> bool:
	await _go("Garage", "carry")   # crates stacked just right of here, table + chairs to the left
	var woods := get_tree().get_nodes_in_group("grabbable").size()
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.5)
	var mode := pl.grab.mode
	var crate := pl.grab.body
	inp = {"grab": true, "move": -1.0, "aim": Vector2.LEFT}
	await wait(1.3)
	inp = {"grab": true, "aim": Vector2.LEFT, "drag": Vector2(140, 0)}   # drag right -> throw left, into the chair/table
	await wait(0.1)
	inp = {"drag": Vector2(140, 0)}
	await wait(1.5)
	var after := get_tree().get_nodes_in_group("grabbable").size()
	detail = "mode=%d mass=%s pieces %d -> %d" % [mode, crate.mass if is_instance_valid(crate) else -1.0, woods, after]
	return mode == Grab.TWO and after > woods

## the GRAB button: dead zone (1.2 r) belongs to it, outside is tap-aim; works
## while another finger holds the stick (multi-touch)
func t_grabbutton() -> bool:
	var h := Game.hud
	_touch(0, h._rest, true)          # stick finger
	_touch(1, h._grab_c + Vector2(Hud.GRAB_R * 1.15, 0), true)
	await wait(0.1)
	var a := h.grab and not h.tap and h._stick_i == 0
	_touch(1, Vector2.ZERO, false)
	_touch(2, h._grab_c + Vector2(0, -Hud.GRAB_R * 1.3), true)
	await wait(0.1)
	var b := not h.grab and h.tap
	_touch(2, Vector2.ZERO, false)
	_touch(3, h._grab_c, true)
	_drag(3, h._grab_c + Vector2(80, 30))
	await wait(0.1)
	var c := h.grab and h.grab_drag == Vector2(80, 30)
	_touch(3, Vector2.ZERO, false)
	_touch(0, Vector2.ZERO, false)
	await wait(0.1)
	detail = "inside_dead_zone=%s outside=tap:%s drag=%s" % [a, b, c]
	return a and b and c and not h.grab

## corpse = fireman's carry (heavy, short throw); a helmet = one hand
func t_bodies() -> bool:
	var e: Enemy = Game.enemies[0]
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(2.0)
	await _place(e.parts[0].global_position + Vector2(-25, -10))
	inp = {"grab": true, "aim": Vector2.RIGHT}
	for k in 8:
		await wait(0.02)
	await wait(0.44)
	var m1 := pl.grab.mode
	var mass := pl.grab.mass
	inp = {"grab": true, "aim": Vector2.RIGHT, "drag": Vector2(-140, 60)}
	await wait(0.1)
	inp = {"drag": Vector2(-140, 60)}
	await wait(0.05)
	var v := e.parts[0].linear_velocity.length() / Player.PPM
	await wait(1.0)
	for bp in e._all_parts():   # put the corpse away (frozen, far above) so only the helmet is in reach
		bp.freeze = true
		bp.global_position += Vector2(0, -4000)
	await _place(Vector2(250.0, -10))   # clear floor of the Lobby
	var helm := Armor.knock_off(e.parts[SkeletonDef.HEAD], Vector2.ZERO)
	helm.global_position = pl.global_position + Vector2(20, -20)
	helm.linear_velocity = Vector2.ZERO   # (a knocked-off helmet flies off with the bullet's momentum)
	helm.angular_velocity = 0.0
	for g in get_tree().get_nodes_in_group("grabbable"):   # only the helmet in reach (furniture stands here)
		if g != helm and g is Node2D and g.global_position.distance_to(pl.global_position) < 200.0:
			g.queue_free()
	await wait(0.6)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.4)
	var m2 := pl.grab.mode
	var fire_ok := not pl.slung()
	inp = {}
	detail = "corpse mode=%d mass=%.1f throw=%.2f m/s, helmet mode=%d can_fire=%s held=%s room=%s pl=%s helm=%s" % [m1, mass, v, m2, fire_ok, pl.grab.body.name if pl.grab.body else "-", Game.level.room, pl.global_position.round(), helm.global_position.round() if is_instance_valid(helm) else "freed"]
	return m1 == Grab.SHOULDER and v < 3.0 and m2 == Grab.ONE and fire_ok

func _touch(i: int, p: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = i
	ev.position = p
	ev.pressed = down
	Game.hud._input(ev)   # straight to the HUD (headless window scaling would distort positions)

func _drag(i: int, p: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = i
	ev.position = p
	Game.hud._input(ev)   # straight to the HUD (headless window scaling would distort positions)

## shooting furniture: bullets pass through the wood and thin members snap
func t_shootwood() -> bool:
	await _go("Garage", "shoot")
	var woods := get_tree().get_nodes_in_group("grabbable").size()
	inp = {"fire": true, "aim": (Vector2(7.0 * Player.PPM, -30) - pl.muzzle_pos).normalized()}
	await wait(0.35)
	inp = {}
	await wait(0.5)
	var after := get_tree().get_nodes_in_group("grabbable").size()
	detail = "pieces %d -> %d" % [woods, after]
	return after > woods

## somersault into a grab (hang), then somersault out of it to upright
func t_flipgrab() -> bool:
	await _go("Garage", "hang")
	inp = {"jump": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.05)
	inp = {"jump": true, "aim": Vector2.RIGHT}
	await wait(0.08)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.6)
	var hung := pl.state == Player.HANG
	inp = {"grab": true, "jump": true, "aim": Vector2.RIGHT}
	await wait(0.05)
	inp = {"aim": Vector2.RIGHT}
	await wait(2.0)
	detail = "hung=%s states=%s" % [hung, states.keys()]
	return hung and states.has("FLIP") and _upright()

## ---- round 4

## doors: walk out of the garage into the workshop and back. Persistence: a
## killed enemy stays dead, broken furniture stays gone; the carried crate comes along.
func t_rooms() -> bool:
	Game.level.load_room("Garage")
	await wait(0.3)
	var foes0 := Game.enemies.size()
	Game.enemies[0].die(null, Vector2.ZERO, Vector2.ZERO)
	var table: Wood = Game.level._woods["Garage#0"]
	table.break_at(Vector2.ZERO, Vector2.RIGHT)
	await wait(0.3)
	await _go("Garage", "carry")
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.5)
	var carried := pl.grab.body
	var objs0 := Performance.get_monitor(Performance.OBJECT_COUNT)
	inp = {"grab": true, "move": 1.0, "aim": Vector2.RIGHT}
	var t := 0.0
	while Game.level.room == "Garage" and t < 6.0:
		await wait(0.1)
		t += 0.1
	var in_ws := Game.level.room == "Workshop"
	await wait(0.6)
	var kept := is_instance_valid(carried) and pl.grab.body == carried and carried.global_position.distance_to(pl.global_position) < 120.0
	var ws_foes := Game.enemies.size()
	inp = {"move": -1.0, "aim": Vector2.LEFT}   # drop it, walk back
	t = 0.0
	while Game.level.room == "Workshop" and t < 8.0:
		await wait(0.1)
		t += 0.1
	await wait(0.6)
	inp = {}
	var back := Game.level.room == "Garage"
	var foes1 := Game.enemies.size()
	var table_gone := not Game.level._woods.has("Garage#0")
	var crate_gone := Game.level.gone.size()
	var objs1 := Performance.get_monitor(Performance.OBJECT_COUNT)
	detail = "workshop=%s carried=%s ws_foes=%d back=%s foes %d -> %d table_gone=%s gone=%d objs %d -> %d" % [in_ws, kept, ws_foes, back, foes0, foes1,
		table_gone, crate_gone, objs0, objs1]
	return in_ws and kept and back and foes1 == foes0 - 1 and table_gone and crate_gone >= 2

## fireman's carry: the corpse lies over the shoulder (pelvis kinematic, belly
## down), head/torso down the back, legs down the front, and never spins while
## standing, walking, running or turning round.
func t_carrystable() -> bool:
	Game.level.load_room("Hallway")   # no solid fixtures to snag the carried legs
	await _place(Vector2(40, -10))
	var e := Game.main.spawn_enemy(Vector2(80, -10), "")
	e.ai = false
	await wait(0.2)
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(2.0)
	await _place(e.parts[0].global_position + Vector2(-25, -10))
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.6)
	var ok_mode := pl.grab.mode == Grab.SHOULDER
	var worst_w := 0.0
	var worst_hip := 0.0
	var max_turn := 0.0
	var turn_info := ""
	var layout := []
	for phase in [[0.0, false, 1.0], [1.0, false, 1.2], [1.0, true, 0.8], [-1.0, false, 1.2], [-1.0, true, 1.0]]:
		inp = {"grab": true, "move": phase[0], "aim": Vector2.RIGHT if phase[0] >= 0.0 else Vector2.LEFT}
		pl.qa_run = phase[1]
		var t := 0.0
		var turn_parts := [SkeletonDef.HIPS, SkeletonDef.SPINE, SkeletonDef.CHEST, SkeletonDef.HEAD, SkeletonDef.R_THIGH, SkeletonDef.L_THIGH]
		var prev := {}
		var last_cf := 0.0
		var acc := {}
		var hx := 0.0
		var fx := 0.0
		var hy := -INF
		var n := 0
		while t < phase[2]:
			await wait(0.05)
			t += 0.05
			if t < 0.4:
				continue   # turning round / settling
			var cf: float = e.parts[SkeletonDef.HIPS].facing
			if cf != last_cf:   # the mirror on a turn flips every angle at once: not a spin, restart the count
				prev.clear()
				last_cf = cf
			for k in turn_parts:   # unwrapped rotation since the phase started (a spin = a full turn)
				var r: float = e.parts[k].global_rotation
				if prev.has(k):
					acc[k] += wrapf(r - prev[k], -PI, PI)
					if absf(acc[k]) > max_turn:
						max_turn = absf(acc[k])
						turn_info = "%s in phase %s t=%.2f" % [e.parts[k].name, phase, t]
				else:
					acc[k] = 0.0
				prev[k] = r
			var f := pl.facing
			var hips := e.parts[SkeletonDef.HIPS]
			worst_w = maxf(worst_w, absf(hips.angular_velocity))
			for k in [SkeletonDef.SPINE, SkeletonDef.CHEST, SkeletonDef.HEAD]:
				worst_w = maxf(worst_w, absf(e.parts[k].angular_velocity))
			worst_hip = maxf(worst_hip, hips.global_position.distance_to(pl._hold_point()))
			hx += (e.parts[SkeletonDef.HEAD].global_position.x - pl.global_position.x) * f
			fx += (e.parts[SkeletonDef.R_FOOT].global_position.x + e.parts[SkeletonDef.L_FOOT].global_position.x - 2.0 * pl.global_position.x) * 0.5 * f
			hy = maxf(hy, e.parts[SkeletonDef.HEAD].global_position.y - pl.global_position.y)
			n += 1
		hx /= n
		fx /= n
		print("[qa] carry phase room=", Game.level.room, " x=", roundi(pl.global_position.x), " move=%s run=%s head_x=%.1f feet_x=%.1f head_y_max=%.0f (px, + = in front)" % [phase[0], phase[1], hx, fx, hy])
		var ok_layout := hx < -4.0 and fx > 2.0 and hy < -40.0
		layout.append(ok_layout)
	pl.qa_run = false
	inp = {}
	detail = "mode=%s layout(stand,walk,run,turn,run)=%s max_turn=%.0f deg (%s) max_w=%.1f rad/s hip_off=%.0f px" % [ok_mode, layout, rad_to_deg(max_turn), turn_info, worst_w, worst_hip]
	return not _nan_seen and ok_mode and not layout.has(false) and max_turn < deg_to_rad(180.0) and worst_hip < 20.0

## a thrown crate hits a living enemy: blunt damage + flinch / knock-down
func t_throwhit() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	var crate := Wood.furniture("crate", pl.global_position + Vector2(30, 0))
	Game.level.props.add_child(crate)
	await wait(0.4)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.5)
	var mode := pl.grab.mode
	inp = {"grab": true, "aim": Vector2.RIGHT, "drag": Vector2(-140, 25)}
	await wait(0.1)
	inp = {"drag": Vector2(-140, 25)}
	await wait(1.2)
	inp = {}
	detail = "mode=%d hp=%d alive=%s stagger_or_dead=%s" % [mode, roundi(e.health), e.alive, e.stagger > 0.0 or not e.alive]
	return mode == Grab.TWO and (e.health < 100.0 or not e.alive)

## a thrown corpse (body parts) also hits a living enemy
func t_throwbody() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	var d := Game.main.spawn_enemy(pl.global_position + Vector2(40, -10), "")
	d.ai = false
	await wait(0.2)
	d.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(1.5)
	await _place(d.parts[0].global_position + Vector2(-25, -10))
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.6)
	inp = {"grab": true, "aim": Vector2.RIGHT, "move": 1.0}
	while e.root_pos.x - pl.global_position.x > 70.0:
		await wait(0.05)
	inp = {"grab": true, "aim": Vector2.RIGHT, "drag": Vector2(-140, 10)}
	await wait(0.1)
	inp = {"drag": Vector2(-140, 10)}
	await wait(1.2)
	inp = {}
	detail = "hp=%d alive=%s" % [roundi(e.health), e.alive]
	return e.health < 100.0 or not e.alive

## bullets visibly rock a LIVING enemy: segment jolt, trunk kick, step back, stagger
func t_flinch() -> bool:
	var ok := false
	for attempt in 3:   # a shot through the arm can carry on into the spine or heart (an instant kill): retry
		var e: Enemy = Game.enemies[Game.enemies.size() - 1]
		if not e.alive:
			e = Game.main.spawn_enemy(e.root_pos + Vector2(0, -2), "qa%d" % attempt)
			await wait(0.6)
		ok = await _flinch_once(e)
		if ok or e.alive:
			break
	return ok

func _flinch_once(e: Enemy) -> bool:
	e.ai = false
	var x0 := e.root_pos.x
	var tgt := e.parts[SkeletonDef.R_ARM].global_position
	inp = {"fire": true, "aim": (tgt - pl.muzzle_pos).normalized()}
	await wait(0.05)
	inp = {}
	var max_react := 0.0
	var max_stagger := 0.0
	for k in 20:
		await wait(0.02)
		for i in SkeletonDef.COUNT:
			max_react = maxf(max_react, absf(e._pose.react[i]))
		max_stagger = maxf(max_stagger, e.stagger)
	await wait(0.3)
	var dx := e.root_pos.x - x0
	detail = "alive=%s react=%.2f rad step_back=%.1f px stagger=%.2f" % [e.alive, max_react, dx, max_stagger]
	return e.alive and max_react > 0.2 and dx > 6.0 and max_stagger > 0.3

## arterial spray stops 2-3 s after death (the heart stops)
func t_spray() -> bool:
	var e: Enemy = Game.enemies[0]
	var t := 0.0
	while e.alive and t < 6.0:
		await wait(0.02)
		t += 0.02
	var first := -1.0
	var last := -1.0
	while e.dead_time < 6.0 and t < 20.0:   # times are the enemy's own physics clock since death
		await wait(0.02)
		t += 0.02
		if Game.blood.jets > 0:
			if first < 0.0:
				first = e.dead_time
			last = e.dead_time
	detail = "jets from %.2f to %.2f s after death (heart_stop=%.2f)" % [first, last, e.heart_stop]
	return not e.alive and first >= 0.0 and first < 0.3 and last > 1.9 and last < 3.1 and absf(last - e.heart_stop) < 0.1

## PUNCH: the far fist meets a living enemy in front -> blunt hit + flinch; a
## punch into a crate shoves it (does not break it)
func t_punch() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	await _place(Vector2(e.root_pos.x - 0.42 * SkeletonDef.H, -10))
	inp = {"punch": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.6)
	var hp := e.health
	detail = "hp=%d alive=%s stagger=%.2f states=%s" % [roundi(hp), e.alive, e.stagger, states.keys()]
	return hp < 100.0

## KO (round 7): repeated punches to the head knock a man out (limp, alive), he comes round
## and stands up again (blended from where he lies); a kick low makes him guard the groin.
func t_ko() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	await _place(Vector2(e.root_pos.x - 0.42 * SkeletonDef.H, -10))
	var n := 0
	var guards := {}
	while e.ko <= 0.0 and e.alive and n < 12:
		await _place(Vector2(e.root_pos.x - 0.42 * SkeletonDef.H, -10))
		inp = {"punch": true, "aim": Vector2(1, -0.35).normalized()}
		await wait(0.1)
		inp = {"aim": Vector2(1, -0.35).normalized()}
		for k in 6:
			await wait(0.1)
			if e.guard != Enemy.G_NONE:
				guards[e.guard] = 1
		n += 1
	var ko_ok := e.ko > 0.0 and e.alive
	var hips_down := 0.0
	for k in 20:
		await wait(0.1)
		hips_down = maxf(hips_down, e.parts[SkeletonDef.HIPS].global_position.y - (e.root_pos.y - 0.53 * SkeletonDef.H))
	e.ko = minf(e.ko, 0.5)   # (skip the rest of the nap)
	await wait(1.0)
	var getting := e._gu_t >= 0.0
	await wait(Enemy.GETUP_T + 0.5)
	var head_y := e.parts[SkeletonDef.HEAD].global_position.y - e.root_pos.y
	var up := e.alive and e.ko <= 0.0 and e._gu_t < 0.0 and head_y < -0.8 * SkeletonDef.H
	detail = "KO after %d punches (hp=%d daze=%.2f) guards seen=%s, getting up=%s, standing=%s head %.2fH alive=%s" % [n, roundi(e.health), e.daze, guards.keys(), getting, up, head_y / SkeletonDef.H, e.alive]
	return ko_ok and getting and up and guards.has(Enemy.G_FACE)

## WEAPONS (round 7): each gun into a fresh man 4 m away for 1.6 s of held trigger: rounds per
## second vs the weapon's interval (semi-auto: one per press - QA presses every frame), pellets
## per shot, muzzle energy 1/2 m v^2 against the table, recoil momentum, magazine -> reload.
func t_weapons() -> bool:
	var ok := true
	var out := []
	var x0 := pl.global_position.x
	for wi in [Weapons.RIFLE, Weapons.HANDGUN, Weapons.SHOTGUN]:
		var e: Enemy = Game.main.spawn_enemy(Vector2(x0 + 4.0 * Player.PPM, 0.0), "qa%d" % wi)
		await _place(Vector2(x0, -10))
		pl.arms.select(wi)
		var x: Dictionary = Weapons.W[wi]
		await wait(0.3)
		var n0 := pl.arms.shots
		var pellets := 0
		var aim := (e.parts[SkeletonDef.CHEST].global_position - pl.global_position - Player.SHOULDER).normalized()
		inp = {"fire": true, "autofire": true, "aim": aim}
		var t := 0.0
		var reloaded := false
		while t < 1.6:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			if pellets == 0 and pl.arms.shots > n0:
				for b in Game.fx_root.get_children():
					if b is Bullet and not b.is_queued_for_deletion():
						pellets += 1
			reloaded = reloaded or pl.arms.reload_t > 0.0
		inp = {}
		var n := pl.arms.shots - n0
		var rate := n / 1.6
		var e_ok := absf(float(pl.arms.last["e"]) - Weapons.energy(x)) < 1.0
		var want := minf(1.0 / float(x["interval"]), float(x["mag"]) / 1.6)
		var r_ok := rate > want * 0.6 and rate < want * 1.2
		var p_ok := pellets == int(x["n"])
		ok = ok and e_ok and r_ok and p_ok
		out.append("%s: %.1f rounds/s (max %.1f) pellets %d E=%d J p=%.1f kg m/s reload=%s man alive=%s hp=%d" % [x["name"], rate, 1.0 / float(x["interval"]), pellets, roundi(pl.arms.last["e"]), pl.arms.last["p"], reloaded, e.alive, roundi(e.health)])
		await wait(0.5)
	detail = " | ".join(out)
	return ok

## BOW: full draw by dragging FIRE (aim = opposite the drag), loose, track the arrow against
## the analytic parabola (80 m/s, g = 9.8); it sticks where it lands.
func t_bow() -> bool:
	pl.arms.select(Weapons.BOW)
	await wait(0.4)
	var aim := Vector2(cos(-0.08), sin(-0.08))
	inp = {"fire": true, "fdrag": -aim * 160.0}
	await wait(0.4)
	var drawn := pl.arms.draw
	var stuck0 := get_tree().get_nodes_in_group("stuck").size()
	inp = {"fdrag": -aim * 160.0}
	var arrow: Bullet = null
	for k in 10:
		await get_tree().physics_frame
		for b in Game.fx_root.get_children():
			if b is Bullet and b.arrow:
				arrow = b
		if arrow:
			break
	if arrow == null:
		detail = "no arrow (draw %.2f)" % drawn
		return false
	var p0 := arrow.global_position
	var v0 := arrow.velocity
	var t := 0.0
	var dev := 0.0
	var last := p0
	while is_instance_valid(arrow) and not arrow.is_queued_for_deletion() and t < 3.0:
		await get_tree().physics_frame
		if not is_instance_valid(arrow) or arrow.is_queued_for_deletion():
			break
		t += get_physics_process_delta_time()
		var want := p0 + v0 * t + Vector2(0.0, 0.5 * Game.GRAVITY * t * t)
		dev = maxf(dev, arrow.global_position.distance_to(want))
		last = arrow.global_position
	await wait(0.1)
	var stuck := get_tree().get_nodes_in_group("stuck").size() - stuck0
	detail = "draw %.2f, v0 %.1f m/s at %.1f deg, flew %.2f s %.1f m, drop %.2f m, max deviation from the parabola %.1f px, stuck %d" % [drawn, v0.length() / Player.PPM,
		rad_to_deg(-v0.angle()), t, (last.x - p0.x) / Player.PPM, (last.y - p0.y) / Player.PPM, dev, stuck]
	return drawn > 0.95 and absf(v0.length() / Player.PPM - 80.0) < 1.0 and dev < 3.0 and stuck == 1 and t > 0.1

## MELEE WEAPONS: knife, sword, axe, hammer each swung at a fresh man: the swing lands
## (contact through the hilt-tip sweep), energy / bones per weapon; the hammer is blunt.
func t_blades() -> bool:
	var ok := true
	var out := []
	var x0 := pl.global_position.x - 2.5 * Player.PPM
	for wi in [Weapons.KNIFE, Weapons.SWORD, Weapons.AXE, Weapons.HAMMER]:
		var x: Dictionary = Weapons.W[wi]
		x0 += 2.5 * Player.PPM   # (clear of the last man)
		var e: Enemy = Game.main.spawn_enemy(Vector2(x0 + (0.32 + float(x["reach"]) * 0.6) * SkeletonDef.H, 0.0), "qa%d" % wi)
		await _place(Vector2(x0, -10))
		pl.arms.select(wi)
		await wait(0.4)
		var n0 := pl.arms.shots
		var hp := e.health
		var aim := (e.parts[SkeletonDef.CHEST].global_position - pl.global_position - Player.SHOULDER).normalized()
		inp = {"fire": true, "aim": aim}
		await wait(0.1)
		inp = {"aim": aim}
		await wait(float(x["t"]) + 0.3)
		var landed := pl.arms.shots > n0
		ok = ok and landed
		out.append("%s: landed=%s %s hp %d -> %d alive=%s ko=%s" % [x["name"], landed, pl.arms.last, roundi(hp), roundi(e.health), e.alive, e.ko > 0.0])
	# the axe edge straight through a forearm and a neck (the chop path the swing takes): does it sever?
	x0 += 2.5 * Player.PPM
	var m: Enemy = Game.main.spawn_enemy(Vector2(x0, 0.0), "qa_chop")
	m.ai = false
	await wait(0.5)
	var ax: Dictionary = Weapons.W[Weapons.AXE]
	var pj := {"m": ax["em"], "stop": ax["stop"], "flesh": ax["flesh"], "cut": true, "dmg": ax["dmg"], "gain": 1.0}
	var sev := []
	for seg in [SkeletonDef.R_FORE, SkeletonDef.HEAD]:
		var part: BodyPart = m.parts[seg]
		var at := part.seg_global(Vector2(0.0, 0.07 * SkeletonDef.H * part.axis if seg == SkeletonDef.R_FORE else 0.04 * SkeletonDef.H * part.axis))
		var att := part.attached
		m.on_part_hit(part, at - Vector2(0.0, 6.0), Vector2(0.15, 1.0).normalized() * float(ax["tv"]) * Player.PPM, pj)
		m.chop(part, at, Vector2(0.15, 1.0).normalized(), 0.5 * float(ax["em"]) * float(ax["tv"]) ** 2)
		await wait(0.3)
		sev.append("%s severed=%s" % [part.kind, m.pieces.any(func(q: BodyPart) -> bool: return is_instance_valid(q) and q.kind == part.kind and not q.attached)])
	out.append("axe chop: " + ", ".join(sev))
	ok = ok and not ", ".join(sev).contains("false")
	detail = " | ".join(out)
	return ok

## CROUCH (round 7): the crouch layer drops the hips with the feet on the floor, blends with
## walking (slower, no run), firing and punching; behind two stacked crates it hides the
## body from a man 5 m away (exposure: share of 5 body points he can see).
func t_crouch() -> bool:
	var p := pl.rig.pose
	var x0 := pl.global_position.x
	await _place(Vector2(x0, -10))
	inp = {"aim": Vector2.RIGHT}
	await wait(0.5)
	var hip0 := p.pos[SkeletonDef.HIPS].y
	var head0 := p.pos[SkeletonDef.HEAD].y
	inp = {"aim": Vector2.RIGHT, "crouch": true}
	await wait(0.7)
	var drop := p.pos[SkeletonDef.HIPS].y - hip0
	var hdrop := p.pos[SkeletonDef.HEAD].y - head0
	var sole := maxf(p._sole(SkeletonDef.R_FOOT), p._sole(SkeletonDef.L_FOOT))
	inp = {"aim": Vector2.RIGHT, "crouch": true, "move": 1.0}
	var xs := pl.global_position.x
	var worst_sole := 0.0
	var max_hip := 0.0
	for k in 60:
		await get_tree().physics_frame
		worst_sole = maxf(worst_sole, absf(maxf(p._sole(SkeletonDef.R_FOOT), p._sole(SkeletonDef.L_FOOT))))
		max_hip = maxf(max_hip, hip0 - p.pos[SkeletonDef.HIPS].y)
	var v := (pl.global_position.x - xs) / 1.0 / Player.PPM
	var n0 := pl.arms.shots
	inp = {"aim": Vector2.RIGHT, "crouch": true, "fire": true}
	await wait(0.5)
	var fired := pl.arms.shots - n0
	inp = {"aim": Vector2.RIGHT, "crouch": true, "punch": true}
	await wait(0.15)
	var punched := pl.melee == 1 and pl.crouch_w > 0.9
	inp = {"aim": Vector2.RIGHT, "crouch": true}
	await wait(0.6)
	# cover: two crates stacked 1 m in front, a man 5 m away
	var at := pl.global_position + Vector2(0.9 * Player.PPM, 0.0)
	for k in 2:
		var c := Wood.furniture("crate", at + Vector2(0.0, -41.0 * k))
		Game.level.props.add_child(c)
	var e: Enemy = Game.main.spawn_enemy(Vector2(pl.global_position.x + 5.0 * Player.PPM, 0.0), "qa_cover")
	e.ai = false
	inp = {"aim": Vector2.RIGHT, "crouch": true}
	await wait(1.0)
	var low := pl.exposure
	inp = {"aim": Vector2.RIGHT}
	await wait(1.0)
	var high := pl.exposure
	detail = "hips drop %.1f px (%.0f%% of H), head drop %.1f px, feet on the floor (sole %.1f px, while walking worst %.1f px), crouch-walk %.2f m/s (walk %.1f), shots while crouched %d, punch while crouched=%s, exposure behind crates crouched %.1f / standing %.1f" % [drop, 100.0 * drop / SkeletonDef.H, hdrop, sole, worst_sole, v, Player.MAX_SPEED / Player.PPM, fired, punched, low, high]
	return drop > 0.15 * SkeletonDef.H and absf(sole) < 2.0 and worst_sole < 4.0 and v > 0.6 and v < 1.5 and fired >= 3 and punched and low < high and low <= 0.4

## STAIRS (round 7): walk up a flight and back down: the soles follow the treads line (stance
## foot on the ramp, no sinking / floating), the trunk leans into the climb, the leading knee
## lifts higher than on the flat, and he reaches the landing.
func t_stairs() -> bool:
	Game.level.load_room("Main stairs")
	await _place(Vector2(0.5 * Player.PPM, -10))
	var p := pl.rig.pose
	var rp: Array = Game.level.ramps[0]
	var a: Vector2 = rp[0]
	var b: Vector2 = rp[1]
	var worst := 0.0
	var lean := 0.0
	var knee := 0.0
	var top := 0.0
	var n := 0
	var sum_gap := 0.0
	var wtxt := ""
	var bad := 0
	for dir in [1.0, -1.0]:
		inp = {"move": dir, "aim": Vector2(dir, 0)}
		for k in 240:
			await get_tree().physics_frame
			top = minf(top, pl.global_position.y)
			if absf(p.slope) < 0.5 or not pl.is_on_floor() or pl.global_position.x < a.x + 40.0 or pl.global_position.x > b.x - 40.0:
				continue
			n += 1
			var gap := INF   # the sole point nearest its tread line (+ = floating, - = sunk): ~0 when a foot stands on it
			for f in [SkeletonDef.R_FOOT, SkeletonDef.L_FOOT]:
				for q in [Pose.HEEL, Pose.TOE]:
					var w := pl.global_position + pl.rig.transform * (p.pos[f] + ((q as Vector2) * Vector2(pl.facing, 1.0)).rotated(p.rot[f]))
					var gy := minf(0.0, lerpf(a.y, b.y, clampf((w.x - a.x) / (b.x - a.x), 0.0, 1.0)))
					gap = minf(gap, gy - w.y)
			if absf(gap) > 6.0:
				bad += 1
			if absf(gap) > worst:
				wtxt = "dir %d frame %d slope %.2f gap %.1f" % [dir, k, p.slope, gap]
			worst = maxf(worst, absf(gap))
			sum_gap += absf(gap)
			if dir > 0.0:
				lean = maxf(lean, (p.rot[SkeletonDef.CHEST]) * pl.facing)
				for t in [SkeletonDef.R_THIGH, SkeletonDef.L_THIGH]:
					knee = maxf(knee, absf(p.rot[t]))
	inp = {}
	detail = "frames on the flight %d, mean sole gap %.1f px, worst sole gap to the treads %.1f px, max chest lean %.2f rad, max thigh lift %.2f rad, highest point %.2f m (landing 3.3 m) [worst: %s] frames over 6 px: %d" % [n, sum_gap / maxf(n, 1), worst, lean, knee, -top / Player.PPM, wtxt, bad]
	return n > 60 and worst < 8.0 and -top / Player.PPM > 3.2

## GRIPS (round 8): every weapon idle, firing / drawing / swinging and reloading: the near fist
## reaches its grip (IK shortfall, the weapon follows the fist) and the far fist sits on the far
## grip (px), sampled every frame. Also walking with the rifle and crouched with the axe.
func t_grips() -> bool:
	var ok := true
	var out := []
	for wi in Weapons.W.size():
		pl.arms.select(wi)
		await wait(0.35)
		var e := Vector2.ZERO
		var x: Dictionary = Weapons.W[wi]
		var acts := [{"aim": Vector2(1, -0.1).normalized()}, {"fire": true, "autofire": true, "aim": Vector2(1, 0.1).normalized()},
			{"aim": Vector2(1, -0.4).normalized(), "move": 0.6}, {"aim": Vector2.RIGHT, "crouch": true, "fire": true}]
		if x["kind"] == "bow":
			acts[1] = {"fire": true, "fdrag": Vector2(-150, 30)}
		for a in acts:
			inp = a
			for k in 40:
				await get_tree().physics_frame
				e = Vector2(maxf(e.x, pl.grip_err.x), maxf(e.y, pl.grip_err.y))
		if x["kind"] == "gun":   # empty the magazine: the reload hand
			pl.arms.ammo[wi] = 1
			inp = {"fire": true, "autofire": true}
			for k in 50:
				await get_tree().physics_frame
				e = Vector2(maxf(e.x, pl.grip_err.x), maxf(e.y, pl.grip_err.y))
		inp = {}
		await wait(0.3)
		var good := e.x < 2.5 and e.y < 3.0
		ok = ok and good
		out.append("%s near %.1f far %.1f px" % [x["name"], e.x, e.y])
	detail = ", ".join(out)
	return ok

## GRIPSHOW (screenshots): each weapon 0.6 s idle then 0.6 s firing / drawing / swinging.
func t_gripshow() -> bool:
	pl.cam_focus = Vector2(0, -0.1 * SkeletonDef.H)
	for wi in Weapons.W.size():
		pl.arms.select(wi)
		pl.arms.cd = 0.0
		inp = {"aim": Vector2(1, -0.15).normalized()}
		await wait(0.6)
		inp = {"fire": true, "autofire": true, "aim": Vector2(1, -0.15).normalized()}
		if Weapons.W[wi]["kind"] == "bow":
			inp = {"fire": true, "fdrag": Vector2(-150, 25)}
		await wait(0.6)
		inp = {}
	return true

## CROUCHWALL (round 8): crouch-walk into a solid wall: no body point (knees, toes, head, hands)
## goes into it; under a low ceiling the crouch won't straighten (and the head stays below it)
## until he walks out from under, then he stands.
func t_crouchwall() -> bool:
	var room := ""
	for r in Rooms.ROOMS:
		if not 0.0 in Rooms.wall_doors(r, -1):
			room = r
			break
	Game.level.load_room(room)
	await _place(Vector2(1.2 * Player.PPM, -10))
	var p := pl.rig.pose
	inp = {"crouch": true, "move": -1.0, "aim": Vector2.LEFT}
	await wait(2.0)
	_q_probe.from = pl.global_position + Vector2(0, -20)
	_q_probe.to = _q_probe.from + Vector2(-200, 0)
	_q_probe.collision_mask = Game.LAYER_WORLD
	var hit := pl.get_world_2d().direct_space_state.intersect_ray(_q_probe)
	var wall_x: float = hit["position"].x if not hit.is_empty() else -INF
	var wtxt := ""
	var worst := -INF   # how far the most advanced body point is past the wall face (+ = inside it)
	for k in 30:
		await get_tree().physics_frame
		for i in SkeletonDef.COUNT:
			if i == SkeletonDef.R_HAND or i == SkeletonDef.L_HAND or i == SkeletonDef.R_FORE or i == SkeletonDef.L_FORE:
				continue   # (the arms hold the weapon: the muzzle clearance handles them)
			var w := pl.global_position + pl.rig.transform * p.pos[i]
			if wall_x - w.x > worst:
				wtxt = SkeletonDef.SEG[i][0]
			worst = maxf(worst, wall_x - w.x)
		for f in [SkeletonDef.R_FOOT, SkeletonDef.L_FOOT]:
			var toe := pl.global_position + pl.rig.transform * (p.pos[f] + (Pose.TOE * Vector2(pl.facing, 1.0)).rotated(p.rot[f]))
			if wall_x - toe.x > worst:
				wtxt = "toe"
			worst = maxf(worst, wall_x - toe.x)
	var wall_ok := worst < -3.0   # (the knee point is the joint centre: its outline is ~3 px thick)
	# a low ceiling over open floor
	await _place(Vector2(5.0 * Player.PPM, -10))
	inp = {"crouch": true, "aim": Vector2.RIGHT}
	await wait(0.8)
	var ceil_y := pl.global_position.y - (0.96 * SkeletonDef.H - Player.CROUCH_DROP) - 5.0
	var lid := StaticBody2D.new()
	lid.collision_layer = Game.LAYER_WORLD
	var cs := CollisionShape2D.new()
	cs.shape = RectangleShape2D.new()
	cs.shape.size = Vector2(2.0 * Player.PPM, 20.0)
	cs.position = Vector2(pl.global_position.x, ceil_y - 10.0)
	lid.add_child(cs)
	Game.level.add_child(lid)
	await wait(0.2)
	inp = {"aim": Vector2.RIGHT}
	await wait(1.0)
	var stayed := pl.crouch_w > 0.85 and pl.head_blocked
	var head_top := INF
	for k in 20:
		await get_tree().physics_frame
		head_top = minf(head_top, (pl.global_position + pl.rig.transform * p.pos[SkeletonDef.HEAD]).y - 0.15 * SkeletonDef.H)
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	await wait(1.5)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.6)
	var stood := pl.crouch_w < 0.05
	lid.queue_free()
	detail = "room %s: deepest body point (%s) vs the wall face %.1f px (+ = inside), under a %.0f px ceiling: stayed crouched=%s (w %.2f), head top %.1f px below it, walked out and stood=%s" % [room, wtxt, worst, pl.global_position.y - ceil_y, stayed, pl.crouch_w, head_top - ceil_y, stood]
	return wall_ok and stayed and head_top > ceil_y and stood

var _q_probe := PhysicsRayQueryParameters2D.new()

## AXE (round 8): the bit faces forward / away from the player at rest and leads the swing.
func t_axe() -> bool:
	pl.arms.select(Weapons.AXE)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.5)
	var r := pl.rig
	var dir := (r.gun_to - r.gun_from).normalized()
	var bit := Vector2(-dir.y, dir.x) * r.facing
	var rest_ok := bit.x * pl.facing > 0.0
	var lead := 1.0
	var tip_was := r.gun_to
	inp = {"aim": Vector2.RIGHT, "fire": true}
	for k in 45:
		await get_tree().physics_frame
		inp = {"aim": Vector2.RIGHT}
		var d := (r.gun_to - r.gun_from).normalized()
		var v := r.gun_to - tip_was
		tip_was = r.gun_to
		var u := pl.arms.swing_t / float(Weapons.W[Weapons.AXE]["t"])
		if u > 0.32 and u < 0.62 and v.length() > 1.0:
			lead = minf(lead, (Vector2(-d.y, d.x) * r.facing).dot(v.normalized()))
	detail = "bit at rest points %s (x %.2f), bit vs swing direction min dot %.2f" % ["forward" if rest_ok else "BACK", bit.x * pl.facing, lead]
	return rest_ok and lead > 0.5

## KICK: front kick into a living enemy (blunt hit) and into a chair (smashes it)
func t_kick() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	await _place(Vector2(e.root_pos.x - 0.5 * SkeletonDef.H, -10))
	inp = {"kick": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.9)
	var hp := e.health
	var chair := Wood.furniture("chair", pl.global_position + Vector2(-0.5 * SkeletonDef.H, 0))
	Game.level.props.add_child(chair)
	await wait(0.5)
	var woods := get_tree().get_nodes_in_group("grabbable").size()
	inp = {"kick": true, "aim": Vector2.LEFT}
	await wait(0.1)
	inp = {"aim": Vector2.LEFT}
	await wait(0.9)
	var after := get_tree().get_nodes_in_group("grabbable").size()
	detail = "enemy hp=%d alive=%s chair pieces %d -> %d" % [roundi(hp), e.alive, woods, after]
	return hp < 100.0 and after > woods

## PUNCH / KICK buttons: own dead zones (1.2 r), outside = tap-aim, work with
## the stick and FIRE held (multi-touch)
func t_meleebuttons() -> bool:
	var h := Game.hud
	_touch(0, h._rest, true)
	_touch(1, h._fire_c, true)
	_touch(2, h._punch_c + Vector2(Hud.MELEE_R * 1.15, 0), true)
	await wait(0.1)
	var a := h.punch and h.firing and h._stick_i == 0 and not h.tap
	_touch(2, Vector2.ZERO, false)
	_touch(3, h._kick_c + Vector2(0, Hud.MELEE_R * 1.15), true)
	await wait(0.1)
	var b := h.kick and not h.punch and not h.tap
	_touch(3, Vector2.ZERO, false)
	_touch(4, h._kick_c + Vector2(-Hud.MELEE_R * 1.3, 0), true)
	await wait(0.1)
	var c := not h.kick and h.tap
	_touch(4, Vector2.ZERO, false)
	_touch(1, Vector2.ZERO, false)
	_touch(0, Vector2.ZERO, false)
	await wait(0.1)
	detail = "punch+fire+stick=%s kick=%s outside=tap:%s" % [a, b, c]
	return a and b and c and not h.punch and not h.kick

## carrying a corpse through a door: it arrives on the shoulder, intact (no NaN / fling)
func t_carrydoor() -> bool:
	Game.level.load_room("Hallway")
	Game.level._woods["Hallway#0"].queue_free()   # the bench would be grabbed first
	await _place(Vector2(250, -10))
	var e := Game.main.spawn_enemy(Vector2(290, -10), "")
	e.ai = false
	await wait(0.2)
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(1.5)
	await _place(e.parts[0].global_position + Vector2(-25, -10))
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.6)
	inp = {"grab": true, "move": 1.0, "aim": Vector2.RIGHT}
	var t := 0.0
	while Game.level.room == "Hallway" and t < 6.0:
		await wait(0.05)
		t += 0.05
	await wait(1.0)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.5)
	var hips := e.parts[SkeletonDef.HIPS]
	var off := hips.global_position.distance_to(pl._hold_point())
	var sep := e.joint_report()
	inp = {}
	detail = "room=%s mode=%d hip_off=%.0f px joint_sep=%.1f px valid=%s" % [Game.level.room, pl.grab.mode, off, sep.x, hips.global_position.is_finite()]
	return Game.level.room == "Living room" and pl.grab.mode == Grab.SHOULDER and off < 20.0 and sep.x < 6.0

## A corpse left alone comes to rest: no force moves it once it has fallen. One in the open
## (killed by a shot) and one lying against a table; after settling (6 s) the hips drift < 6 px
## over 10 s and nothing is still moving fast.
func t_corpserest() -> bool:
	var e1: Enemy = Game.enemies[0]
	e1.ai = false
	var e2 := Game.main.spawn_enemy(e1.root_pos + Vector2(260, 0), "rest2")
	e2.ai = false
	var table := Wood.furniture("table", e2.root_pos + Vector2(40, 0))
	Game.level.props.add_child(table)
	await wait(0.5)
	var tgt := e1.parts[SkeletonDef.CHEST].global_position
	await _place(Vector2(e1.root_pos.x - 150.0, -10))
	inp = {"fire": true, "aim": (tgt - pl.muzzle_pos).normalized()}
	var n := 0
	while e1.alive and n < 40:   # shoot until down
		await wait(0.1)
		n += 1
	inp = {}
	if e1.alive:
		e1.die(null, Vector2.ZERO, Vector2.ZERO)
	e2.die(null, Vector2(e2.facing * 200.0, 0), e2.parts[SkeletonDef.CHEST].global_position)
	await wait(6.0)
	var a1 := _hips_all(e1)
	var a2 := _hips_all(e2)
	var worst := 0.0
	var vmax := 0.0
	for k in 25:
		await wait(0.4)
		var b1 := _hips_all(e1)
		var b2 := _hips_all(e2)
		for i in a1.size():
			worst = maxf(worst, maxf(b1[i].distance_to(a1[i]), b2[i].distance_to(a2[i])))
		for e in [e1, e2]:
			for bp in e._all_parts():
				vmax = maxf(vmax, bp.linear_velocity.length())
				if k == 24 and "--v" in OS.get_cmdline_user_args():
					print("V ", bp.name, " v=", bp.linear_velocity.round(), " w=%.2f" % bp.angular_velocity)
	detail = "max part drift over 10 s = %.1f px, max speed = %.1f px/s, sleeping=%d/%d" % [worst, vmax, _sleepers(e1) + _sleepers(e2), e1._all_parts().size() + e2._all_parts().size()]
	return not e1.alive and not e2.alive and worst < 6.0 and vmax < 25.0

func _hips_all(e: Enemy) -> Array:
	var out := []
	for bp in e._all_parts():
		out.append(bp.global_position)
	return out

func _sleepers(e: Enemy) -> int:
	var c := 0
	for bp in e._all_parts():
		c += 1 if bp.sleeping else 0
	return c

## melee on the move: a running kick keeps the other leg running (the support thigh still swings),
## a running punch does not slow you, and both work in the air (jump) without breaking the landing.
func t_runmelee() -> bool:
	Game.level.load_room("Attic")
	await _place(Vector2(150, -10))
	pl.qa_run = true
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	await wait(0.9)
	var v0 := pl.velocity.x
	inp = {"move": 1.0, "kick": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	var lo := 9.0
	var hi := -9.0
	var vmin := 9999.0
	var t := 0.0
	var kicked := pl.melee == 2
	while pl.melee == 2 and t < 1.0:
		await wait(0.02)
		t += 0.02
		var r: float = pl.rig.pose.rot[SkeletonDef.L_THIGH]
		lo = minf(lo, r)
		hi = maxf(hi, r)
		vmin = minf(vmin, pl.velocity.x)
	var run_kick := kicked and hi - lo > 0.25 and vmin > 0.7 * v0
	await wait(0.4)
	if pl.global_position.x > 800.0:
		await _place(Vector2(150, -10))
		inp = {"move": 1.0, "aim": Vector2.RIGHT}
		await wait(0.7)
	inp = {"move": 1.0, "punch": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	var vmin2 := 9999.0
	var punched := pl.melee == 1
	t = 0.0
	while pl.melee == 1 and t < 1.0:
		await wait(0.02)
		t += 0.02
		vmin2 = minf(vmin2, pl.velocity.x)
	var run_punch := punched and vmin2 > 0.8 * v0
	await wait(0.4)
	# in the air
	await _place(Vector2(150, -10))
	inp = {"move": 1.0, "jump": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"move": 1.0, "kick": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	var air_kick := pl.melee == 2 and not pl.is_on_floor()
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	await wait(1.6)   # land, kick over
	await _place(Vector2(150, -10))
	inp = {"move": 1.0, "jump": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"move": 1.0, "punch": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	var air_punch := pl.melee == 1 and not pl.is_on_floor()
	inp = {}
	pl.qa_run = false
	await wait(1.5)
	var ok_land := pl.state == Player.GROUND and pl.is_on_floor() and pl.global_position.is_finite()
	detail = "run kick=%s (support thigh swing %.2f rad, speed kept %.0f%%) run punch=%s (%.0f%%) air kick=%s air punch=%s landed=%s" % [run_kick, hi - lo, 100.0 * vmin / v0, run_punch, 100.0 * vmin2 / v0, air_kick, air_punch, ok_land]
	return run_kick and run_punch and air_kick and air_punch and ok_land

## kick while hanging from a fixture: legs kick (one hand stays on the bar, the rifle hand is free),
## the kick breaks a crate that is in reach and the swing reacts
func t_hangkick() -> bool:
	await _go("Garage", "hang")
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.2)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.8)
	if pl.state != Player.HANG:
		detail = "never hung"
		return false
	inp = {"grab": true, "kick": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	var kicking := pl.melee == 2
	var tip := Vector2.ZERO
	var t := 0.0
	var vx0 := pl._swing.linear_velocity.x
	while pl.melee == 2 and t < 1.0:   # measure where the foot is at the strike
		await wait(0.02)
		t += 0.02
	await wait(0.8)
	# second kick against a crate floating at the foot's reach
	tip = pl.global_position + Vector2(pl.facing * 64.0, -60.0)   # where the foot is at the strike (seen in the events)
	var crate := Wood.furniture("crate", tip)
	crate.gravity_scale = 0.0
	Game.level.props.add_child(crate)
	var pieces0 := get_tree().get_nodes_in_group("grabbable").size()
	var vx1 := pl._swing.linear_velocity.x
	inp = {"grab": true, "kick": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.9)
	var still := pl.state == Player.HANG
	var pieces1 := get_tree().get_nodes_in_group("grabbable").size()
	var dv := absf(pl._swing.linear_velocity.x - vx1)
	inp = {}
	detail = "kicking=%s still hanging=%s crate pieces %d -> %d swing dv=%.0f px/s (foot at %s)" % [kicking, still, pieces0, pieces1, dv, tip.round()]
	return kicking and still and pieces1 > pieces0

## an enemy walking at the player stops at a table in the way: it stands (no walking in place),
## it does not push the table, and it carries on once the table is gone
func t_enemyblock() -> bool:
	var e := Game.main.spawn_enemy(Vector2(700.0, 0), "blk")
	await _place(Vector2(370.0, -10))
	var table := Wood.furniture("table", Vector2(e.root_pos.x - 90.0, 0))
	Game.level.props.add_child(table)
	await wait(0.2)
	var tx0 := table.global_position.x
	var x0 := e.root_pos.x
	await wait(3.0)
	var x1 := e.root_pos.x
	var amp1 := e.amp
	var pushed := absf(table.global_position.x - tx0)
	var stopped := absf(x1 - x0) < 20.0 and amp1 < 0.1 and e.root_pos.x > table.global_position.x
	table.queue_free()
	await wait(1.5)
	var resumed := e.root_pos.x < x1 - 25.0
	detail = "moved %.0f px in 3 s at the table (amp %.2f), table pushed %.1f px, after removing it moved %.0f px" % [x1 - x0, amp1, pushed, x1 - e.root_pos.x]
	return stopped and pushed < 3.0 and resumed

## Head decor follows the head: sever the head at the neck, let it fly and roll; the flying piece
## shows hair + eye + mouth rigidly attached (inside its own shape, constant offset from the piece),
## the neck stump shows none. Severe damage: a skull cut through twice keeps each feature on exactly
## one piece, inside that piece's shape.
func t_headdecor() -> bool:
	var e: Enemy = Game.enemies[0]
	e.ai = false
	var head: BodyPart = e.parts[SkeletonDef.HEAD]
	e._fracture(head, 5.0, false, Vector2.RIGHT)   # at the neck
	var piece: BodyPart = e.pieces[e.pieces.size() - 1]
	for k in range(e.joints.size() - 1, -1, -1):   # cut the remaining flesh: a decapitation
		var j: Enemy.Joint = e.joints[k]
		if j.a == head and j.b == piece:
			j.pin.get_parent().remove_child(j.pin)
			j.pin.queue_free()
			e.joints.remove_at(k)
	e._detach(piece)
	piece.apply_central_impulse(Vector2(150.0, -260.0) * piece.mass)   # tossed
	piece.apply_torque_impulse(2000.0)
	var sf := BodyDraw.head_features(head._shape)
	var ff := BodyDraw.head_features(piece._shape)
	var stump_clean: bool = not sf["eye"] and not sf["mouth"] and sf["hair"].is_empty()
	var flying_has: bool = ff["eye"] and ff["mouth"] and not ff["hair"].is_empty()
	var pts := {"eye": BodyDraw.EYE, "mouth": BodyDraw.MOUTH[0], "hair": BodyDraw.centroid(ff["hair"][0]) if not ff["hair"].is_empty() else Vector2.ZERO}
	var d0 := {}
	for k in pts:
		d0[k] = piece.seg_global(pts[k]) - piece.global_position
	var worst := 0.0
	var inside := true
	for i in 100:   # 2 s of flight, bounce and roll
		await wait(0.02)
		for k in pts:
			var w: Vector2 = piece.seg_global(pts[k])
			worst = maxf(worst, absf((w - piece.global_position).length() - (d0[k] as Vector2).length()))
			if k != "hair" and not Geometry2D.is_point_in_polygon(piece.seg_local(w), piece._shape):
				inside = false
	var away := piece.seg_global(pts["eye"]).distance_to(head.seg_global(Vector2.ZERO)) > 15.0
	# severe damage: through the skull twice
	var e2 := Game.main.spawn_enemy(e.root_pos + Vector2(120, 0), "hd2")
	e2.ai = false
	await wait(0.4)
	var h2: BodyPart = e2.parts[SkeletonDef.HEAD]
	e2._fracture(h2, 14.0, false, Vector2.RIGHT)
	e2._fracture(h2, 8.0, false, Vector2.RIGHT)
	await wait(0.5)
	var eyes := 0
	var mouths := 0
	var area := 0.0
	var full := 0.0
	for p in e2._all_parts():
		if p.kind != "head":
			continue
		var f := BodyDraw.head_features(p._shape)
		eyes += 1 if f["eye"] else 0
		mouths += 1 if f["mouth"] else 0
		for poly in f["hair"]:
			area += BodyDraw.area(poly)
	full = BodyDraw.area(BodyDraw.outline("hair"))
	var severe := eyes == 1 and mouths <= 1 and area <= full * 1.02 and area > 0.0
	detail = "neck stump bare=%s flying head has hair+eye+mouth=%s, feature offset drift %.2f px over 2 s, inside shape=%s, flew %s from the neck; skull cut in 3: eye on %d piece, mouth on %d, hair area %.0f%% of the original" % [stump_clean, flying_has, worst, inside, away, eyes, mouths, 100.0 * area / full]
	return stump_clean and flying_has and worst < 3.0 and inside and away and severe

## Picks up a corpse, slingshots it, and records the flight per physics frame until it rests (or 6 s):
## the thrown bodies' centre-of-mass velocity, the biggest |w| and per-frame velocity change of any
## bone, and whether anything touches the floor yet.
func _throw_corpse(e: Enemy, drag: Vector2) -> Dictionary:
	await _place(e.parts[0].global_position + Vector2(-26, -10))
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.9)
	inp = {"grab": true, "aim": Vector2.RIGHT, "drag": drag}
	await wait(0.1)
	var out := {"mode": pl.grab.mode, "mass": pl.grab.mass, "com": [], "wmax": [], "dv": [], "air": [], "dvpart": ""}
	inp = {"drag": drag}
	var bodies: Array = pl.grab.bodies.duplicate()
	for p in bodies:
		p.contact_monitor = true
		p.max_contacts_reported = 2
	var prev := {}
	var released := false
	var t := 0.0
	while t < 6.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not released:
			released = pl.grab.mode == Grab.NONE
			if not released:
				continue
			inp = {}
		var wmax := 0.0
		var dvmax := 0.0
		var com := Vector2.ZERO
		var m := 0.0
		var touching := false
		for p in bodies:
			wmax = maxf(wmax, absf(p.angular_velocity))
			com += p.linear_velocity * p.mass
			m += p.mass
			touching = touching or p.get_contact_count() > 0
			if prev.has(p):
				var dv: float = (p.linear_velocity - prev[p]).length()
				if dv > dvmax:
					dvmax = dv
					out["dvpart"] = p.name
			prev[p] = p.linear_velocity
		out["com"].append(com / m)
		out["wmax"].append(wmax)
		out["dv"].append(dvmax)
		out["air"].append(not touching)   # nothing touches anything yet
		out["hips"] = e.parts[0].global_position
	return out

## Checks one recorded throw; returns [ok, text].
func _check_flight(r: Dictionary) -> Array:
	var com: Array = r["com"]
	var n := com.size()
	var v0: Vector2 = com[0]
	var air := 0
	var dev := 0.0
	var wair := 0.0
	var dvair := 0.0
	var reversed := false
	for i in n:
		if not r["air"][i]:
			break
		air = i
		if i + 2 < n and not r["air"][i + 2]:
			break   # (contacts are reported a step late: the last two airborne frames are the touchdown)
		var ballistic := v0 + Vector2(0, Game.GRAVITY * i / 60.0)
		dev = maxf(dev, (com[i] - ballistic).length())
		wair = maxf(wair, r["wmax"][i])
		if i > 3:   # (the first frames carry the release itself)
			dvair = maxf(dvair, r["dv"][i])
		if signf((com[i] as Vector2).x) != signf(v0.x) and absf((com[i] as Vector2).x) > 8.0:
			reversed = true
	var wall := 0.0
	var dvall := 0.0
	for i in n:
		wall = maxf(wall, r["wmax"][i])
		dvall = maxf(dvall, r["dv"][i])
	var rest: float = (com[n - 1] as Vector2).length()
	var ok: bool = r["mode"] == Grab.SHOULDER and air > 5 and dev < 40.0 and not reversed and wair < 12.0 and dvair < 60.0 \
		and wall < 400.0 and dvall < 1500.0 and rest < 3.0
	var txt := "mass %.0f kg: v0=%.0f px/s, %d frames in the air, COM off the ballistic arc by max %.0f px/s, reversal=%s, air |w| max %.1f rad/s, air dv max %.0f, whole flight |w| max %.0f, dv max %.0f (%s), at rest=%.1f px/s" % [r["mass"], v0.length(), air, dev, reversed, wair, dvair, wall, dvall, r["dvpart"], rest]
	return [ok, txt]

## A thrown corpse (whole body, then the upper half of one) follows a believable ballistic arc:
## smooth tumble, no velocity spikes, no mid-air reversals, lands and rests; lighter things go further.
func t_throwcorpse() -> bool:
	var e: Enemy = Game.enemies[0]
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(2.5)
	var full := await _throw_corpse(e, Vector2(-300, 160))
	var c1 := _check_flight(full)
	for p in e.parts:   # (put the first corpse away so it is not in the way)
		p.freeze = true
		p.global_position += Vector2(0, -4000)
	var e2 := Game.main.spawn_enemy(Vector2(500, 0), "half")
	e2.ai = false
	await wait(0.3)
	e2.die(null, Vector2.ZERO, Vector2.ZERO)
	for i in [SkeletonDef.R_THIGH, SkeletonDef.L_THIGH]:   # cut both legs off at mid-thigh
		var th: BodyPart = e2.parts[i]
		e2._fracture(th, 22.0, false, Vector2.RIGHT)
		var piece: BodyPart = e2.pieces[e2.pieces.size() - 1]
		for k in range(e2.joints.size() - 1, -1, -1):
			var j: Enemy.Joint = e2.joints[k]
			if j.a == th and j.b == piece:
				j.pin.get_parent().remove_child(j.pin)
				j.pin.queue_free()
				e2.joints.remove_at(k)
		e2._detach(piece)
		piece.freeze = true   # (the legs are put away so only the upper body is in reach)
		piece.global_position += Vector2(0, -4000)
	await wait(2.5)
	var half := await _throw_corpse(e2, Vector2(-300, 160))
	var c2 := _check_flight(half)
	var lighter: bool = (half["com"][0] as Vector2).length() > (full["com"][0] as Vector2).length() * 1.1
	detail = "FULL " + c1[1] + " || HALF " + c2[1] + " || lighter flies faster=%s" % lighter
	return c1[0] and c2[0] and lighter

## Perf bench (no pass criteria beyond finishing): idle enemies, a burst of gunfire into a crowd,
## melee, corpses and blood ropes settling. Prints the mean script cost per frame (ms).
func t_perf() -> bool:
	var ph := 0.0
	var pr := 0.0
	var n := 0
	for i in 6:
		Game.main.spawn_enemy(pl.global_position + Vector2(260 + 70 * i, 0), "")
	var t := 0.0
	var phases := [["idle", 3.0, {"aim": Vector2.RIGHT}], ["fire", 4.0, {"fire": true, "aim": Vector2.RIGHT}], ["melee", 2.0, {"punch": true, "aim": Vector2.RIGHT, "move": 1.0}], ["corpses", 6.0, {"aim": Vector2.RIGHT}]]
	var out := []
	for ph_i in phases:
		inp = ph_i[2]
		var s_ph := 0.0
		var s_pr := 0.0
		var k := 0
		var end := Time.get_ticks_msec() + int(ph_i[1] * 1000.0)
		while Time.get_ticks_msec() < end:
			await get_tree().process_frame
			s_pr += Performance.get_monitor(Performance.TIME_PROCESS)
			s_ph += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
			k += 1
		out.append("%s proc %.2f phys %.2f" % [ph_i[0], 1000.0 * s_pr / k, 1000.0 * s_ph / k])
		ph += s_ph
		pr += s_pr
		n += k
	detail = "mean per frame: proc %.3f ms, phys %.3f ms | %s" % [1000.0 * pr / n, 1000.0 * ph / n, " | ".join(out)]
	var g: Gore = Game.gore
	var live := 0
	var asleep := 0
	for r in Gore.MAX_ROPES:
		live += 1 if g._n[r] > 0 else 0
		asleep += 1 if g._n[r] > 0 and g._rest[r] >= Gore.ROPE_REST else 0
	detail += " | ropes %d, asleep %d" % [live, asleep]
	return n > 100

## AIPERF (round 8): 4 live AI enemies in the Lobby around a player who doesn't fight back
## (invulnerable) for 10 s: frame cost with the AI thinking, moving and attacking, plus the
## dangling-object count of the room.
func t_aiperf() -> bool:
	pl.god = true
	await _place(Vector2(7.0 * Player.PPM, -10.0))   # mid-lobby: blows can't knock him out through a door (a room load would swamp the figure)
	var x0 := pl.global_position.x
	for i in 4:
		var e: Enemy = Game.main.spawn_enemy(Vector2(x0 + (3.0 + 1.5 * i) * Player.PPM * (1.0 if i % 2 == 0 else -0.6), 0.0), "aiperf%d" % i)
		e.ai = true
	inp = {"aim": Vector2.RIGHT}
	await wait(1.0)
	var s_ph := 0.0
	var s_pr := 0.0
	var k := 0
	var end := Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		s_pr += Performance.get_monitor(Performance.TIME_PROCESS)
		s_ph += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)
		k += 1
	var d: Dangle = Game.level.dangle
	detail = "room %s, men %d, " % [Game.level.room, Game.enemies.size()] + "4 AI enemies, 10 s: proc %.3f ms, phys %.3f ms per frame, dangling here %d" % [1000.0 * s_pr / k, 1000.0 * s_ph / k, d.count() if d else 0]
	return k > 100

## DANGLES (round 8): every room 1.2 s with the player walking through its hanging things:
## frame cost and the house total of dangling objects (chains), awake count.
func t_dangles() -> bool:
	var total := 0
	var v := Vector2.ZERO
	var k := 0
	var hung := 0
	for room in Rooms.ROOMS:
		Game.level.load_room(room)
		await _place(Vector2(1.5 * Player.PPM, -10))
		var d: Dangle = Game.level.dangle
		total += d.count()
		inp = {"move": 1.0, "aim": Vector2.RIGHT}
		var end := Time.get_ticks_msec() + 1200
		while Time.get_ticks_msec() < end:
			await get_tree().physics_frame
			v += Vector2(Performance.get_monitor(Performance.TIME_PROCESS), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
			k += 1
		inp = {}
	v *= 1000.0 / k
	detail = "house dangling objects %d over %d rooms, tour proc %.3f phys %.3f ms" % [total, Rooms.ROOMS.size(), v.x, v.y]
	return total <= 8   # round 8: 20% of the 39 before

## Intestine ropes sleep once they are still (no verlet / rect scans) and wake when needed:
## the body they hang from moves, or the anchor is removed (then the rope falls).
func t_ropes() -> bool:
	var e: Enemy = Game.enemies[0]
	var g: Gore = Game.gore
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	await wait(3.0)
	var hips: BodyPart = e.parts[SkeletonDef.HIPS]
	g.spill(hips, hips.global_position, Vector2.DOWN)
	await wait(0.5)
	var r := (g._rope_i + Gore.MAX_ROPES - 1) % Gore.MAX_ROPES
	var t := 0.0
	while g._rest[r] < Gore.ROPE_REST and t < 12.0:
		await wait(0.25)
		t += 0.25
	var slept := g._rest[r] >= Gore.ROPE_REST
	var tail: Vector2 = g._p[r * Gore.ROPE_N + g._n[r] - 1]
	await wait(1.0)
	var still: float = tail.distance_to(g._p[r * Gore.ROPE_N + g._n[r] - 1])
	var h0 := hips.global_position
	hips.apply_impulse(Vector2(9000, -9000))   # the body is moved: the rope must follow
	await wait(0.6)
	var moved := hips.global_position.distance_to(h0)
	var woke: bool = g._rest[r] < Gore.ROPE_REST or g._p[r * Gore.ROPE_N + g._n[r] - 1].distance_to(tail) > 2.0
	var anchor_ok: bool = g._p[r * Gore.ROPE_N].distance_to(hips.to_global(g._local[r])) < 3.0
	detail = "slept after %.2f s, drift while asleep %.3f px, woke when the body moved=%s, root follows the wound %s (hips moved %.0f px)" % [t, still, woke, anchor_ok, moved]
	return slept and still < 0.5 and woke and anchor_ok

## Foot contact quality of the player's walk / run and an enemy's walk: per stance frame, how far
## the planted ankle slides (px) and how deep the sole sinks below the floor (px).
func _feet(p: Pose, origin: Vector2, acc: Dictionary) -> void:
	var soles := [0.0, 0.0]
	for k in 2:
		var f := SkeletonDef.R_FOOT + 3 * k
		var r := p.rot[f]
		soles[k] = maxf((p.pos[f] + _mir(Pose.HEEL, acc["f"]).rotated(r)).y, (p.pos[f] + _mir(Pose.TOE, acc["f"]).rotated(r)).y)
	acc["low"] = maxf(acc.get("low", -INF), maxf(soles[0], soles[1]))
	var hr: float = p.rot[SkeletonDef.HEAD] * acc["f"]   # head pitch range (gaze steadiness)
	acc["h0"] = minf(acc.get("h0", INF), hr)
	acc["h1"] = maxf(acc.get("h1", -INF), hr)
	for k in 2:   # the supporting foot: the lower one, on the floor (a skimming swing foot is not a stance)
		var key := "s%d" % k
		var ank: float = origin.x + p.pos[SkeletonDef.R_FOOT + 3 * k].x
		if soles[k] > -2.0 and soles[k] >= soles[1 - k] - 0.5:
			acc["sink"] = maxf(acc["sink"], soles[k])
			if acc.has(key):
				acc["slip"] += absf(ank - acc[key])
				acc["n"] += 1
			acc[key] = ank
		else:
			acc.erase(key)

func _mir(v: Vector2, f: float) -> Vector2:
	return Vector2(v.x * f, v.y)

func _stance_run(secs: float, enemy: Enemy) -> Dictionary:
	var acc := {"slip": 0.0, "n": 0, "sink": -INF, "f": 1.0}
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if t < 0.8:
			continue   # (gait spin-up)
		if enemy:
			acc["f"] = enemy.facing
			_feet(enemy._pose, enemy.root_pos, acc)
		else:
			acc["f"] = pl.facing
			_feet(pl.rig.pose, pl.global_position, acc)
	acc["mean"] = acc["slip"] / maxf(1.0, acc["n"])
	return acc

func t_footslip() -> bool:
	Game.level.load_room("Attic")
	var start := Vector2(2.0 * Player.PPM, -10.0)
	await _place(start)
	pl.qa_run = false
	inp = {"move": 1.0, "aim": Vector2.RIGHT}
	var walk := await _stance_run(2.6, null)
	pl.qa_run = true
	await _place(start)
	var run := await _stance_run(1.8, null)
	run["v"] = pl.velocity.x
	pl.qa_run = false
	inp = {"aim": Vector2.RIGHT}
	await wait(1.0)
	var stand := await _stance_run(1.5, null)
	await _place(start)
	var e: Enemy = Game.main.spawn_enemy(start + Vector2(420, 0), "")
	await wait(0.3)
	var ex := e.root_pos.x
	var ew := await _stance_run(3.0, e)
	ew["moved"] = e.root_pos.x - ex
	var txt := []
	for x in [["walk", walk], ["run", run], ["stand", stand], ["enemy walk", ew]]:
		txt.append("%s slip %.2f px/frame (%d stance frames), sink %.1f px, lowest sole %.1f, head pitch range %.1f deg" % [x[0], x[1]["mean"], x[1]["n"], x[1]["sink"], x[1].get("low", -99.0), rad_to_deg(x[1]["h1"] - x[1]["h0"])])
	detail = ", ".join(txt) + ", enemy moved %.0f px, run speed %.0f px/s" % [ew["moved"], run["v"]]
	return walk["mean"] < 0.6 and run["mean"] < 1.2 and stand["mean"] < 0.2 and ew["mean"] < 0.6 and walk["sink"] < 1.5 and run["sink"] < 2.5

## A plain jump landing (not the mocap leap) compresses the legs: hip drop below the standing height.
func t_landing() -> bool:
	inp = {"aim": Vector2.RIGHT}
	await wait(0.6)
	var p := pl.rig.pose
	var stand_y: float = p.pos[SkeletonDef.HIPS].y
	inp = {"jump": true, "aim": Vector2.RIGHT}
	await wait(0.1)
	inp = {"aim": Vector2.RIGHT}
	var drop := 0.0
	var landed := false
	var t_land := 0.0
	var t := 0.0
	var settle := 0.0
	while t < 2.0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not landed and pl.is_on_floor() and t > 0.2:
			landed = true
			t_land = t
		if landed:
			var d: float = p.pos[SkeletonDef.HIPS].y - stand_y
			drop = maxf(drop, d)
			if t - t_land > 0.9:
				settle = maxf(settle, absf(d))
	detail = "landing hip drop %.1f px (%.0f%% of leg), still off %.2f px 0.9 s after touchdown" % [drop, 100.0 * drop / (0.49 * SkeletonDef.H), settle]
	return landed and drop > 3.0 and settle < 0.5

## Furniture perf (round 7): every room with wooden furniture, 1 s each (mean ms per frame),
## then the attic with its furniture shot to pieces (4 s of fire, 3 s of settling debris).
func _measure(s: float) -> Vector2:
	var a := Vector2.ZERO
	var k := 0
	var end := Time.get_ticks_msec() + int(s * 1000.0)
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		a += Vector2(Performance.get_monitor(Performance.TIME_PROCESS), Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
		k += 1
	return a * 1000.0 / maxf(k, 1)

func t_woodperf() -> bool:
	var tour := Vector2.ZERO
	var rooms := 0
	var woods := 0
	for n in Rooms.ROOMS:
		if Rooms.ROOMS[n].get("wd", []).is_empty():
			continue
		Game.level.load_room(n)
		await _place(Game.level.player_spawn)
		woods += Game.level._woods.size()
		tour += await _measure(1.0)
		rooms += 1
	tour /= maxf(rooms, 1)
	Game.level.load_room("Attic")
	await _place(Vector2(4.0 * Player.PPM, -10))
	inp = {"fire": true, "aim": Vector2(1, 0.12).normalized()}
	var shoot := await _measure(4.0)
	inp = {"aim": Vector2.RIGHT}
	var settle := await _measure(3.0)
	detail = "tour %d rooms, %d furniture: proc %.3f phys %.3f ms | attic shot up: proc %.3f phys %.3f | debris settling: proc %.3f phys %.3f | wood bodies %d" % [
		rooms, woods, tour.x, tour.y, shoot.x, shoot.y, settle.x, settle.y, Wood._pieces.size()]
	return rooms > 0

## Round 7 doors: a back door (stick up) into a side room and back out through its side door,
## then the lobby balcony's upper door up to the first floor.
func t_doors() -> bool:
	Game.level.load_room("Lobby")
	await _place(Vector2(3.4 * Player.PPM, -10))
	inp = {"up": true}
	var t := 0.0
	while Game.level.room == "Lobby" and t < 3.0:
		await wait(0.1)
		t += 0.1
	inp = {}
	await wait(0.4)
	var side_room := Game.level.room
	inp = {"move": -1.0}
	t = 0.0
	while Game.level.room == side_room and t < 6.0:
		await wait(0.1)
		t += 0.1
	inp = {}
	await wait(0.5)
	var back := Game.level.room
	var bx := pl.global_position.x / Player.PPM
	await _place(Vector2(13.0 * Player.PPM, -3.3 * Player.PPM - 10))
	inp = {"move": 1.0}
	t = 0.0
	while Game.level.room == "Lobby" and t < 4.0:
		await wait(0.1)
		t += 0.1
	inp = {}
	await wait(0.4)
	detail = "back door -> %s, its side door -> %s at x=%.1f m (the back door), balcony door -> %s; house: %d links" % [side_room, back, bx, Game.level.room, Rooms.LINKS.size()]
	return side_room == "Music room" and back == "Lobby" and absf(bx - 3.4) < 0.5 and Game.level.room == "Landing"

## Round 8: jump, catch the garage chain and swing on it about its ceiling mount; the chain
## stays taut to the hand, the swing is a pendulum of chain + arm, letting go flings the
## player off and the chain swings on.
func t_chaingrab() -> bool:
	await _go("Garage", "spawn")
	var d: Dangle = Game.level.dangle
	await _place(Vector2(d.top(0).x - 6.0, -10))
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.3)
	var on_chain := pl.state == Player.HANG and pl._rope > 0.0
	var err := 0.0
	var rope_err := 0.0
	var ang := 0.0
	for i in 8:   # pump
		inp = {"grab": true, "move": 1.0 if i % 2 == 0 else -1.0, "aim": Vector2(1, 0.3)}
		var end := Time.get_ticks_msec() + 600
		while Time.get_ticks_msec() < end and pl.state == Player.HANG:
			await get_tree().physics_frame
			err = maxf(err, d.point(0, pl._chain.y).distance_to(pl.hang_point))
			rope_err = maxf(rope_err, absf(pl._swing.global_position.distance_to(pl._pivot) - pl._rope - 0.63 * Player.H))
			ang = maxf(ang, absf(pl._swing.rotation))
	var hung := pl.state == Player.HANG
	var rope := pl._rope
	inp = {}
	await wait(0.1)
	var awake := d.awake() > 0 and d.held_c < 0
	await wait(1.4)
	detail = "caught chain=%s (rope %.0f px) still hanging=%s swing %.2f rad, chain-to-hand %.1f px, pendulum length err %.1f px, released: chain swinging=%s player %s" % [on_chain, rope, hung, ang, err, rope_err, awake, Player.STATE_NAMES[pl.state]]
	return on_chain and hung and ang > 0.35 and err < 4.0 and rope_err < 2.0 and awake and pl.state == Player.GROUND

# ---- Round 8 enemy AI scenarios (EnemyAI on; the player takes damage unless noted)
func _foe(x_m: float, w: int, id: String, y_m := 0.0) -> Enemy:
	Game.set_arg("foewpn", str(w))
	var e := Game.main.spawn_enemy(Vector2(x_m * Player.PPM, -y_m * Player.PPM - 10.0), id)
	return e

func _until(cond: Callable, t: float) -> float:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < t * 1000.0:
		if cond.call():
			return (Time.get_ticks_msec() - t0) / 1000.0
		await get_tree().physics_frame
	return -1.0

## Unseen behind his back and quiet: he stays put. A gunshot: he turns, sees, and comes.
func t_aidetect() -> bool:
	await _go("Garage", "spawn")
	pl.god = true
	var e := _foe(pl.global_position.x / Player.PPM + 5.0, -1, "qadet")
	await get_tree().physics_frame
	e._set_facing(1.0)
	e.brain._wait = 9.0
	inp = {"aim": Vector2.RIGHT}
	await wait(1.5)
	var quiet := not e.brain.seen and e.brain.state == EnemyAI.PATROL
	inp = {"aim": Vector2(0.2, -1.0).normalized(), "fire": true}
	await wait(0.12)
	inp = {"aim": Vector2.RIGHT}
	var t := await _until(func() -> bool: return e.brain.state in [EnemyAI.FIGHT, EnemyAI.CHASE], 4.0)
	var d0 := absf(e.root_pos.x - pl.global_position.x)
	await wait(1.5)
	var d1 := absf(e.root_pos.x - pl.global_position.x)
	detail = "behind his back + quiet: unseen=%s; after a shot: engaged in %.2f s (states %s), closes %.0f -> %.0f px" % [quiet, t, e.brain.states.keys(), d0, d1]
	return quiet and t >= 0.0 and d1 < d0

## Player on the lobby balcony (3.3 m up, no stairs): he climbs the edge to get at him.
func t_aiclimb() -> bool:
	Game.level.load_room("Lobby")
	await _place(Vector2(12.0 * Player.PPM, -3.3 * Player.PPM - 10.0))
	pl.god = true
	var e := _foe(4.0, -1, "qaclimb")
	await wait(0.5)
	inp = {"aim": Vector2(0.3, -1.0).normalized(), "fire": true}   # (out of his sight up there: a shot gives him away)
	await wait(0.12)
	inp = {"aim": Vector2.LEFT}
	var t := await _until(func() -> bool: return e.root_pos.y < -3.0 * Player.PPM, 16.0)
	var climbed := e.climb_t >= 0.0 or t >= 0.0
	await wait(1.5)
	detail = "on the balcony after %.1f s (y %.0f), states %s, now %.0f px from the player" % [t, e.root_pos.y, e.brain.states.keys(), e.root_pos.distance_to(pl.global_position)]
	return t >= 0.0 and climbed

## Player on the stair landing: he takes the flight.
func t_aistairs() -> bool:
	Game.level.load_room("Main stairs")
	await _place(Vector2(7.4 * Player.PPM, -3.3 * Player.PPM - 10.0))
	pl.god = true
	var e := _foe(0.6, Weapons.KNIFE, "qastair")
	var mid := false
	var t0 := Time.get_ticks_msec()
	var t := -1.0
	while Time.get_ticks_msec() - t0 < 14000:
		await get_tree().physics_frame
		mid = mid or (e.root_pos.y < -1.0 * Player.PPM and e.root_pos.y > -2.5 * Player.PPM and e.climb_t < 0.0)
		if e.root_pos.y < -3.0 * Player.PPM:
			t = (Time.get_ticks_msec() - t0) / 1000.0
			break
	detail = "up the flight (seen mid-flight walking=%s) in %.1f s, states %s" % [mid, t, e.brain.states.keys()]
	return t >= 0.0 and mid

## He follows the player through a door (arrives by the same door) and keeps after him.
func t_aidoor() -> bool:
	await _go("Garage", "spawn")
	pl.god = true
	pl.global_position.x = 8.5 * Player.PPM   # clear of the car (it blocks his view of the spawn)
	var ds := Rooms.doors("Garage")
	var di := -1
	for i in ds.size():
		if ds[i].side != 0 and ds[i].y == 0.0:
			di = i
	var side: int = ds[di].side
	var e := _foe(pl.global_position.x / Player.PPM - side * 2.5, -1, "Garage#qa")
	await get_tree().physics_frame
	e._set_facing(float(side))
	await wait(1.0)
	var hunting: bool = e.brain.hunting()
	pl.qa_run = true
	inp = {"move": float(side), "aim": Vector2(side, 0)}
	var t := await _until(func() -> bool: return Game.level.room != "Garage", 8.0)
	pl.qa_run = false
	inp = {"aim": Vector2(-side, 0)}
	var room := Game.level.room
	var t2 := await _until(func() -> bool:
		for f in Game.enemies:
			if f.spawn_id == "Garage#qa":
				return true
		return false, 8.0)
	var f: Enemy = null
	for x in Game.enemies:
		if x.spawn_id == "Garage#qa":
			f = x
	var d0 := f.root_pos.distance_to(pl.global_position) if f else -1.0
	await wait(1.5)
	var d1 := f.root_pos.distance_to(pl.global_position) if f else -1.0
	detail = "hunting=%s, player out to %s after %.1f s; he came through the door %.1f s later, %.0f -> %.0f px from the player" % [hunting, room, t, t2, d0, d1]
	return hunting and t >= 0.0 and t2 >= 0.0 and d1 < 1.5 * Player.PPM

## Fists and feet, then an axe: blows land on the player's body (wounds, health down).
func t_aimelee() -> bool:
	await _go("Garage", "spawn")
	var x := pl.global_position.x / Player.PPM
	var e := _foe(x + 2.0, -1, "qamel")
	inp = {"aim": Vector2.RIGHT}
	await wait(6.0)
	var h0 := pl.health
	var fists := e.hits
	var moves := e.brain.states.keys()
	e.health = 0.0
	e.die(null, Vector2.ZERO, Vector2.ZERO)
	pl.health = 100.0
	var a := _foe(x - 2.0, Weapons.AXE, "qaaxe")
	inp = {"aim": Vector2.LEFT}
	await wait(5.0)
	detail = "fists: %d blows landed, hp 100 -> %.0f (states %s); axe: %d hits, hp -> %.0f; wounds on the rig %d, deaths %d" % [fists, h0, moves, a.hits, pl.health, pl.rig.wounds.size(), pl.deaths]
	return fists > 0 and h0 < 100.0 and a.hits > 0 and pl.rig.wounds.size() > 0

## A gunman: holds his range, fires; rounds hit the player's segments.
func t_aigun() -> bool:
	await _go("Garage", "spawn")
	var e := _foe(pl.global_position.x / Player.PPM + 6.0, Weapons.HANDGUN, "qagun")
	inp = {"aim": Vector2.RIGHT}
	await wait(7.0)
	detail = "handgun: %d shots, %d hits on the player, hp %.0f, dist %.1f m, states %s" % [e.shots, pl.hits_taken, pl.health, absf(e.root_pos.x - pl.global_position.x) / Player.PPM, e.brain.states.keys()]
	return e.shots > 0 and pl.hits_taken > 0 and pl.health < 100.0

## Wounded rifleman with a crate nearby: gets behind it, crouches, pops up to fire.
func t_aicover() -> bool:
	await _go("Garage", "spawn")
	pl.god = true
	var x := pl.global_position.x / Player.PPM
	var e := _foe(x + 6.0, Weapons.RIFLE, "qacov")
	e.health = 50.0
	var crate := Wood.furniture("crate", Vector2((x + 5.0) * Player.PPM, 0.0))
	Game.level.props.add_child(crate)
	inp = {"aim": Vector2.RIGHT}
	var crouched := false
	var behind := false
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 7000:
		await get_tree().physics_frame
		if e.brain.state == EnemyAI.COVER and e._crouch_w > 0.7:
			crouched = true
			behind = behind or e.root_pos.x > crate.global_position.x
	detail = "states %s, crouched in cover=%s (on the far side of the crate=%s), shots %d" % [e.brain.states.keys(), crouched, behind, e.shots]
	return crouched and behind and e.shots > 0

## Badly hurt: he runs.
func t_aiflee() -> bool:
	await _go("Garage", "spawn")
	pl.god = true
	var e := _foe(pl.global_position.x / Player.PPM + 2.5, -1, "qaflee")
	e.health = 20.0
	inp = {"aim": Vector2.RIGHT}
	await wait(0.6)
	var d0 := absf(e.root_pos.x - pl.global_position.x)
	await wait(2.0)
	var d1 := absf(e.root_pos.x - pl.global_position.x)
	detail = "states %s, distance %.0f -> %.0f px" % [e.brain.states.keys(), d0, d1]
	return e.brain.states.has("FLEE") and d1 > d0 + 60.0

## Unarmed, a pistol on the floor nearby: he picks it up and uses it.
func t_aipickup() -> bool:
	await _go("Garage", "spawn")
	pl.god = true
	var x := pl.global_position.x / Player.PPM
	var e := _foe(x + 7.0, -1, "qapick")
	Game.level.props.add_child(Pickup.make(Weapons.HANDGUN, Vector2((x + 8.6) * Player.PPM, -6), Vector2((x + 8.9) * Player.PPM, -6), Vector2.ZERO))
	inp = {"aim": Vector2.RIGHT}
	var t := await _until(func() -> bool: return e.wpn == Weapons.HANDGUN, 6.0)
	await wait(2.5)
	detail = "picked up the pistol after %.1f s (states %s), shots %d" % [t, e.brain.states.keys(), e.shots]
	return t >= 0.0 and e.shots > 0

## Killed: he goes down, then is back at the door he came in by, healed, the room reset.
func t_aideath() -> bool:
	await _go("Garage", "spawn")
	var x := pl.global_position.x / Player.PPM
	_foe(x + 5.0, Weapons.RIFLE, "Garage#qd1")
	_foe(x - 2.0, -1, "Garage#qd2")
	pl.health = 30.0
	inp = {"aim": Vector2.RIGHT}
	var t := await _until(func() -> bool: return pl.deaths > 0, 20.0)
	var down := pl.dead_t >= 0.0
	await wait(Player.RESPAWN_T + 0.6)
	detail = "died after %.1f s (down=%s), respawned: hp %.0f at %s in %s, men in the room %d" % [t, down, pl.health, pl.global_position.round(), Game.level.room, Game.enemies.size()]
	return t >= 0.0 and down and pl.dead_t < 0.0 and pl.health > 90.0
