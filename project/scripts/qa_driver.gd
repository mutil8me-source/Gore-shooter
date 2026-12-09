class_name QaDriver
extends Node
## Scripted native QA scenarios for the round-3 moves (?qa=name, prints
## "[qa] name PASS|FAIL detail" and quits). Drives Player.qa inputs, or real
## touch events for the HUD tests.

var pl: Player
var inp := {}
var detail := ""
var max_spin := 0.0
var max_swing := 0.0
var states := {}

func _ready() -> void:
	pl = Game.player
	_run.call_deferred()

func _physics_process(_d: float) -> void:
	pl.qa = inp if not inp.is_empty() else {"_": 1}
	max_spin = maxf(max_spin, pl.spin)
	if pl.state == Player.HANG:
		max_swing = maxf(max_swing, absf(wrapf(pl.spin, -PI, PI)))
	states[Player.STATE_NAMES[pl.state]] = true

func wait(s: float) -> void:
	await get_tree().create_timer(s, true, true).timeout

func _run() -> void:
	await wait(0.6)   # settle on the floor
	var name := Game.arg("qa")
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
	await _place(Vector2(-2250, -10))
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
	await _place(Vector2(-2250, -10))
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

## ledge: jump + hold grab next to the 2.4 m block in building 1 -> on top
func t_ledge() -> bool:
	await _place(Vector2(1855, -10))
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.15)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(1.6)
	inp = {"aim": Vector2.RIGHT}
	await wait(0.5)
	detail = "pos=%s states=%s" % [pl.global_position.round(), states.keys()]
	return states.has("CLIMB") and absf(pl.global_position.y + 170.0) < 6.0 and _upright()

## hang from a light fixture, swing with the stick, fire one-handed, let go
func t_hang() -> bool:
	await _place(Vector2(1080, -10))
	inp = {"jump": true, "grab": true, "aim": Vector2.RIGHT}
	await wait(0.2)
	for i in 6:   # pump the swing
		inp = {"grab": true, "move": 1.0 if i % 2 == 0 else -1.0, "aim": Vector2(1, 0.3)}
		await wait(0.55)
	var hung := pl.state == Player.HANG
	inp = {"grab": true, "fire": true, "aim": Vector2(1, 0.2)}
	await wait(0.25)
	var shots := pl.fire_cd > -0.2 and pl.state == Player.HANG and not pl.rig.slung
	inp = {}
	await wait(1.5)
	detail = "hung=%s swing=%.2f rad fired=%s states=%s" % [hung, max_swing, shots, states.keys()]
	return hung and max_swing > 0.35 and shots and _upright()

## two-handed crate: pick up, carry, slingshot-throw into the table: it breaks
func t_carry() -> bool:
	await _place(Vector2(760, -10))   # crates at 800/845/822 (building 1)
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
		if Game.flag("dbg"):
			print("dbg hips=", e.parts[0].global_position, " anchor=", pl.grab._anchor.global_position if pl.grab._anchor else Vector2.ZERO, " pl=", pl.global_position)
	await wait(0.44)
	var m1 := pl.grab.mode
	var mass := pl.grab.mass
	inp = {"grab": true, "aim": Vector2.RIGHT, "drag": Vector2(-140, 60)}
	await wait(0.1)
	inp = {"drag": Vector2(-140, 60)}
	await wait(0.05)
	var v := e.parts[0].linear_velocity.length() / Player.PPM
	await wait(1.0)
	await _place(pl.global_position + Vector2(-260, 0))   # step away so only the helmet is in reach
	var helm := Armor.knock_off(e.parts[SkeletonDef.HEAD], Vector2.ZERO)
	helm.global_position = pl.global_position + Vector2(20, -20)
	await wait(0.6)
	inp = {"grab": true, "aim": Vector2.RIGHT}
	await wait(0.4)
	var m2 := pl.grab.mode
	var fire_ok := not pl.slung()
	inp = {}
	detail = "corpse mode=%d mass=%.1f throw=%.2f m/s, helmet mode=%d can_fire=%s" % [m1, mass, v, m2, fire_ok]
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
	await _place(Vector2(150, -10))
	var woods := get_tree().get_nodes_in_group("grabbable").size()
	inp = {"fire": true, "aim": (Vector2(300, -30) - pl.muzzle_pos).normalized()}
	await wait(0.35)
	inp = {}
	await wait(0.5)
	var after := get_tree().get_nodes_in_group("grabbable").size()
	detail = "pieces %d -> %d" % [woods, after]
	return after > woods

## somersault into a grab (hang), then somersault out of it to upright
func t_flipgrab() -> bool:
	await _place(Vector2(1080, -10))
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
