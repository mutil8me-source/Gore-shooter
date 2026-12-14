class_name Hud
extends CanvasLayer
## Touch HUD (fully multi-touch, every finger tracked by its touch index):
##  * left stick (floating, bottom-left zone): x walks, direction aims 360 deg;
##    double-tap and hold the second tap to run;
##  * right thumb cluster (each button has its own tap-aim dead zone):
##    JUMP bottom right, FIRE left of it, GRAB above JUMP, PUNCH and KICK in an
##    arc to the left of GRAB. GRAB: hold = carry / hang / climb, let go = drop;
##    drag the GRAB finger and let go = throw OPPOSITE to the drag (slingshot);
##  * any other touch is tap-to-aim: aims at the finger and fires while held,
##    the aim follows the finger as it drags (overrides the stick aim);
##  * round 7: FIRE drag = the bow (aims opposite the drag like a throw, draw = drag length,
##    loose on release); weapon arrows top centre (< NAME ammo >); CROUCH toggle bottom
##    centre-left (between the stick zone and the button cluster);
##  * restart / fullscreen buttons, FPS + frame-time readout (top-left corner),
##    room-change fade. The overlay only redraws when something on it changed.
## Mouse + keyboard fallback: mouse aims, LMB fires, A/D walk, Shift runs, W/Space jump.

const STICK_R := 85.0
const ZONE_R := 190.0             # stick touch zone around the rest position
const FIRE_R := 72.0
const JUMP_R := 62.0
const GRAB_R := 52.0
const MELEE_R := 48.0
const CROUCH_R := 46.0
const DEAD := 1.2                 # button dead zone = radius * DEAD
const DOUBLE_TAP := 0.3           # s
const FONT_COL := Color(1, 1, 1, 0.9)

var move := 0.0                   # walk input -1..1
var stick := Vector2.ZERO         # raw stick vector (length 0..1)
var running := false
var tap := false                  # a tap-aim finger is down
var tap_pos := Vector2.ZERO       # its screen position
var firing := false
var jump := false
var grab := false
var punch := false
var kick := false
var grab_drag := Vector2.ZERO     # GRAB finger offset from where it pressed (screen px)
var fire_drag := Vector2.ZERO     # FIRE finger offset (the bow)
var crouch := false               # toggled by CROUCH (or C)
var mouse_active := false

var _stick_i := -1
var _fire_i := -1
var _jump_i := -1
var _grab_i := -1
var _punch_i := -1
var _kick_i := -1
var _grab_o := Vector2.ZERO
var _fire_o := Vector2.ZERO
var _crouch_c := Vector2.ZERO
var _sig_c := ""
var _tap_i := -1
var _origin := Vector2.ZERO
var _pos := Vector2.ZERO
var _down_t := -9.0
var _up_t := -9.0
var _touch_ms := -100000         # last touch event (ms)
var _short := false               # last stick touch was a quick tap
var _size := Vector2.ZERO
var _rest := Vector2.ZERO
var _fire_c := Vector2.ZERO
var _jump_c := Vector2.ZERO
var _grab_c := Vector2.ZERO
var _punch_c := Vector2.ZERO
var _kick_c := Vector2.ZERO
var _fade_t := 0.0
var _fade_len := 0.0
var _sig_a := 0   # change signature of the overlay state (see _signature)
var _sig_b := 0
var _sig_room := ""
var _fps_ver := 0
var _ms := 16.7
var _btn: Array[Rect2] = []
var _overlay := Control.new()
var _msg_t := 8.0
var _fps_t := 0.0
var _fps_str := ""

func _ready() -> void:
	layer = 10
	Game.hud = self
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.draw.connect(_on_draw)
	_btn.resize(4)   # 0 restart, 1 fullscreen, 2 / 3 previous / next weapon
	_layout()

## Recomputes control positions (only when the visible size changes).
func _layout() -> void:
	var s := get_viewport().get_visible_rect().size
	if s == _size:
		return
	_size = s
	_rest = Vector2(185.0, s.y - 190.0)
	_jump_c = Vector2(s.x - 110.0, s.y - 130.0)
	_fire_c = Vector2(s.x - 290.0, s.y - 140.0)
	_grab_c = Vector2(s.x - 110.0, s.y - 310.0)
	_punch_c = Vector2(s.x - 250.0, s.y - 320.0)
	_kick_c = Vector2(s.x - 395.0, s.y - 280.0)
	_crouch_c = Vector2(clampf(s.x * 0.5 - 20.0, 430.0, s.x - 520.0), s.y - 80.0)
	_btn[0] = Rect2(s.x - 292, 14, 130, 50)
	_btn[1] = Rect2(s.x - 146, 14, 130, 50)
	var cx := minf(s.x * 0.5, s.x - 520.0)
	_btn[2] = Rect2(cx - 200, 10, 64, 56)   # previous / next weapon
	_btn[3] = Rect2(cx + 136, 10, 64, 56)
	_sig_a = -1

func _press_button(p: Vector2) -> bool:
	for k in _btn.size():
		if _btn[k].has_point(p):
			if k == 0:
				Game.main.restart()
			elif k == 1:
				_toggle_fullscreen()
			else:
				Game.player.arms.select(Game.player.arms.cur + (1 if k == 3 else -1))
			return true
	return false

func _toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)

func _input(event: InputEvent) -> void:
	var now := Time.get_ticks_msec()
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_ms = now
		mouse_active = false
	if event is InputEventScreenTouch:
		if Game.main._status:
			print("[touch] idx=", event.index, " pressed=", event.pressed, " pos=", event.position, " vs=", _size)
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_touch_move(event.index, event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouse:
		if now - _touch_ms < 1500:
			return   # browsers synthesise mouse events after touches: ignore them
		mouse_active = true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and _press_button(event.position):
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_R: Game.main.restart()
			KEY_C: crouch = not crouch
			KEY_Q: Game.player.arms.select(Game.player.arms.cur - 1)
			KEY_TAB: Game.player.arms.select(Game.player.arms.cur + 1)

func _touch_down(idx: int, p: Vector2) -> void:
	_layout()
	var now := Time.get_ticks_msec() * 0.001
	if _press_button(p):
		return
	if p.distance_to(_fire_c) < FIRE_R * DEAD:
		_fire_i = idx
		_fire_o = p
		fire_drag = Vector2.ZERO
	elif p.distance_to(_crouch_c) < CROUCH_R * DEAD:
		crouch = not crouch
	elif p.distance_to(_jump_c) < JUMP_R * DEAD:
		_jump_i = idx
	elif p.distance_to(_grab_c) < GRAB_R * DEAD:
		_grab_i = idx
		_grab_o = p
		grab_drag = Vector2.ZERO
	elif p.distance_to(_punch_c) < MELEE_R * DEAD:
		_punch_i = idx
	elif p.distance_to(_kick_c) < MELEE_R * DEAD:
		_kick_i = idx
	elif p.distance_to(_rest) < ZONE_R and _stick_i == -1:
		_stick_i = idx
		_origin = p
		_pos = p
		running = _short and now - _up_t < DOUBLE_TAP   # double-tap, hold the second tap
		_down_t = now
	else:
		_tap_i = idx   # latest tap wins
		tap_pos = p

func _touch_move(idx: int, p: Vector2) -> void:
	if idx == _stick_i:
		_pos = p
	elif idx == _tap_i:
		tap_pos = p
	elif idx == _grab_i:
		grab_drag = p - _grab_o
	elif idx == _fire_i:
		fire_drag = p - _fire_o

func _touch_up(idx: int) -> void:
	if idx == _stick_i:
		_stick_i = -1
		_up_t = Time.get_ticks_msec() * 0.001
		_short = _up_t - _down_t < DOUBLE_TAP and not running
		running = false
	elif idx == _fire_i:
		_fire_i = -1
		fire_drag = Vector2.ZERO
	elif idx == _jump_i:
		_jump_i = -1
	elif idx == _grab_i:
		_grab_i = -1
	elif idx == _punch_i:
		_punch_i = -1
	elif idx == _kick_i:
		_kick_i = -1
	elif idx == _tap_i:
		_tap_i = -1

func _process(delta: float) -> void:
	_layout()
	stick = ((_pos - _origin) / STICK_R).limit_length(1.0) if _stick_i != -1 else Vector2.ZERO
	move = signf(stick.x) * clampf((absf(stick.x) - 0.15) / 0.5, 0.0, 1.0)
	tap = _tap_i != -1 and not mouse_active
	firing = (tap or _fire_i != -1) and not mouse_active
	jump = _jump_i != -1
	grab = _grab_i != -1
	punch = _punch_i != -1 or Input.is_physical_key_pressed(KEY_F)
	kick = _kick_i != -1 or Input.is_physical_key_pressed(KEY_V)
	_msg_t -= delta
	_fps_t += delta
	_ms = lerpf(_ms, delta * 1000.0, 0.1)
	if _fps_t > 0.5:
		_fps_t = 0.0
		_fps_str = "%d fps  %.1f ms  kills %d" % [Engine.get_frames_per_second(), _ms, Game.player.kills]
		_fps_ver += 1
	if _fade_t > 0.0:
		_fade_t -= delta
	# redraw only on change (the HUD used to redraw every frame); _size changes reset _sig_a in _layout
	var a := _xy(_pos if _stick_i != -1 else Vector2.ZERO) | _xy(tap_pos if tap else Vector2.ZERO) << 32
	var b := _xy(grab_drag if grab else Vector2.ZERO) | (_fps_ver & 0xFFFF) << 32 | (int(running) | int(tap) << 1 | int(jump) << 2 | int(grab) << 3 | int(punch) << 4 | int(kick) << 5) << 48 \
		| (_stick_i + 1) << 54 | (_fire_i + 1) << 58
	var pl := Game.player
	var c := "%s%d%d|%d|%d|%d" % [Game.player.arms.label(), int(crouch), _xy(fire_drag), roundi(pl.health), mini(roundi(pl.hurt_t * 10.0), 9), int(pl.dead_t >= 0.0)]
	if a != _sig_a or b != _sig_b or c != _sig_c or Game.level.room != _sig_room or _msg_t > -0.1 or _fade_t > -0.05:
		_sig_a = a
		_sig_b = b
		_sig_c = c
		_sig_room = Game.level.room
		_overlay.queue_redraw()

## A point as 2 x 16 bits (rounded): exact, no allocation (the old per-frame hash([...]) built an Array).
static func _xy(v: Vector2) -> int:
	return (roundi(v.x) & 0xFFFF) | (roundi(v.y) & 0xFFFF) << 16

## Room change: black fade out over t, back in over t.
func fade(t: float) -> void:
	_fade_len = t
	_fade_t = 2.0 * t

func _on_draw() -> void:
	var c := _overlay
	var s := _size
	var font := ThemeDB.fallback_font
	if s.y > s.x:   # portrait warning
		c.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.85))
		c.draw_string(font, Vector2(0, s.y * 0.5), "Rotate your phone to landscape", HORIZONTAL_ALIGNMENT_CENTER, s.x, 36)
		return
	# stick
	var on := _stick_i != -1
	var o := _origin if on else _rest
	var col := Color(1.0, 0.75, 0.4) if running else Color(0.6, 0.8, 1.0)
	c.draw_circle(o, STICK_R, Color(col, 0.2 if on else 0.12))
	c.draw_arc(o, STICK_R, 0, TAU, 40, Color(col, 0.5), 2.5)
	c.draw_circle(o + stick * STICK_R, STICK_R * 0.42, Color(col, 0.45 if on else 0.25))
	if running:
		c.draw_string(font, o + Vector2(-STICK_R, -STICK_R - 10), "RUN", HORIZONTAL_ALIGNMENT_CENTER, STICK_R * 2, 18, Color(col, 0.9))
	# fire + jump
	c.draw_circle(_fire_c, FIRE_R, Color(0.75, 0.05, 0.05, 0.55 if _fire_i != -1 else 0.32))
	c.draw_arc(_fire_c, FIRE_R, 0, TAU, 40, Color(1, 0.3, 0.3, 0.9), 3.0)
	c.draw_arc(_fire_c, 18, 0, TAU, 24, Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(_fire_c - Vector2(30, 0), _fire_c + Vector2(30, 0), Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(_fire_c - Vector2(0, 30), _fire_c + Vector2(0, 30), Color(1, 1, 1, 0.8), 2.0)
	c.draw_string(font, _fire_c + Vector2(-FIRE_R, FIRE_R + 20), "FIRE", HORIZONTAL_ALIGNMENT_CENTER, FIRE_R * 2, 18, Color(1, 0.8, 0.8, 0.8))
	c.draw_circle(_jump_c, JUMP_R, Color(0.1, 0.5, 0.9, 0.5 if jump else 0.28))
	c.draw_arc(_jump_c, JUMP_R, 0, TAU, 40, Color(0.5, 0.8, 1.0, 0.9), 3.0)
	c.draw_line(_jump_c + Vector2(0, 22), _jump_c - Vector2(0, 22), Color(1, 1, 1, 0.85), 3.0)
	c.draw_line(_jump_c - Vector2(0, 22), _jump_c + Vector2(-14, -8), Color(1, 1, 1, 0.85), 3.0)
	c.draw_line(_jump_c - Vector2(0, 22), _jump_c + Vector2(14, -8), Color(1, 1, 1, 0.85), 3.0)
	c.draw_string(font, _jump_c + Vector2(-JUMP_R, JUMP_R + 20), "JUMP", HORIZONTAL_ALIGNMENT_CENTER, JUMP_R * 2, 18, Color(0.8, 0.9, 1, 0.8))
	var gc := Color(0.3, 0.85, 0.45)
	c.draw_circle(_grab_c, GRAB_R, Color(gc, 0.5 if grab else 0.25))
	c.draw_arc(_grab_c, GRAB_R, 0, TAU, 40, Color(gc.lightened(0.4), 0.9), 3.0)
	for k in 4:   # open hand
		c.draw_line(_grab_c + Vector2(-15 + 10 * k, 4), _grab_c + Vector2(-15 + 10 * k, -18 + absf(k - 1.5) * 3.0), Color(1, 1, 1, 0.85), 4.0)
	c.draw_line(_grab_c + Vector2(-18, 16), _grab_c + Vector2(15, 16), Color(1, 1, 1, 0.85), 8.0)
	c.draw_string(font, _grab_c + Vector2(-GRAB_R, -GRAB_R - 8), "GRAB", HORIZONTAL_ALIGNMENT_CENTER, GRAB_R * 2, 18, Color(0.8, 1, 0.85, 0.8))
	if grab and grab_drag.length() > 30.0:   # slingshot: band to the finger, arrow = throw direction
		var f := _grab_c + grab_drag
		c.draw_line(_grab_c, f, Color(1, 1, 1, 0.6), 2.0)
		var th := -grab_drag.normalized() * minf(grab_drag.length(), 140.0)
		c.draw_line(_grab_c, _grab_c + th, Color(1, 0.9, 0.3, 0.9), 4.0)
		c.draw_circle(_grab_c + th, 7, Color(1, 0.9, 0.3, 0.9))
	if _fire_i != -1 and fire_drag.length() > 30.0 and Game.player.arms.w()["kind"] == "bow":   # bow: string to the finger, arrow = shot
		c.draw_line(_fire_c, _fire_c + fire_drag, Color(1, 1, 1, 0.6), 2.0)
		var sh := -fire_drag.normalized() * minf(fire_drag.length(), 140.0)
		c.draw_line(_fire_c, _fire_c + sh, Color(1, 0.9, 0.3, 0.9), 4.0)
		c.draw_circle(_fire_c + sh, 7, Color(1, 0.9, 0.3, 0.9))
	# crouch toggle
	var cc := Color(0.55, 0.75, 0.55)
	c.draw_circle(_crouch_c, CROUCH_R, Color(cc, 0.5 if crouch else 0.22))
	c.draw_arc(_crouch_c, CROUCH_R, 0, TAU, 32, Color(cc.lightened(0.4), 0.9), 3.0)
	c.draw_line(_crouch_c + Vector2(-16, -6), _crouch_c + Vector2(0, 8), Color(1, 1, 1, 0.85), 4.0)
	c.draw_line(_crouch_c + Vector2(16, -6), _crouch_c + Vector2(0, 8), Color(1, 1, 1, 0.85), 4.0)
	c.draw_string(font, _crouch_c + Vector2(-CROUCH_R - 10, -CROUCH_R - 8), "COVER" if crouch else "CROUCH", HORIZONTAL_ALIGNMENT_CENTER, CROUCH_R * 2 + 20, 16, Color(cc.lightened(0.5), 0.85))
	if tap:   # tap-aim marker
		c.draw_arc(tap_pos, 26, 0, TAU, 24, Color(1, 0.4, 0.3, 0.8), 2.0)
		c.draw_circle(tap_pos, 3, Color(1, 0.4, 0.3, 0.9))
	# top buttons
	for k in _btn.size():
		var r := _btn[k]
		c.draw_rect(r, Color(0, 0, 0, 0.45))
		c.draw_rect(r, Color(1, 1, 1, 0.5), false, 2.0)
		var label: String = ["RESTART", "FULLSCREEN", "<", ">"][k]
		c.draw_string(font, Vector2(r.position.x, r.get_center().y + 7), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 18, FONT_COL)
	c.draw_rect(Rect2(_btn[2].end.x + 4, 10, _btn[3].position.x - _btn[2].end.x - 8, 56), Color(0, 0, 0, 0.35))
	c.draw_string(font, Vector2(_btn[2].end.x, 45), Game.player.arms.label(), HORIZONTAL_ALIGNMENT_CENTER, _btn[3].position.x - _btn[2].end.x, 18, FONT_COL)
	_melee_btn(c, font, _punch_c, punch, "PUNCH", Color(0.95, 0.6, 0.15))
	_melee_btn(c, font, _kick_c, kick, "KICK", Color(0.75, 0.4, 0.95))
	c.draw_rect(Rect2(0, 0, 230, 26), Color(0, 0, 0, 0.4))
	c.draw_string(font, Vector2(8, 19), _fps_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.9))
	c.draw_string(font, Vector2(8, 44), Game.level.room, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.6))
	# round 8: health bar, hurt vignette, death
	var pl := Game.player
	var hp := clampf(pl.health / Player.HP_MAX, 0.0, 1.0)
	c.draw_rect(Rect2(8, 54, 164, 14), Color(0, 0, 0, 0.5))
	c.draw_rect(Rect2(10, 56, 160 * hp, 10), Color(0.85, 0.1, 0.1).lerp(Color(0.25, 0.8, 0.3), hp))
	var vg := maxf(0.6 * (1.0 - pl.hurt_t / 0.9), 0.35 * (1.0 - hp / 0.35))
	if vg > 0.0 or pl.dead_t >= 0.0:
		if pl.dead_t >= 0.0:
			vg = 0.7
		for k in 6:
			var m := 14.0 * k
			c.draw_rect(Rect2(m, m, s.x - 2.0 * m, s.y - 2.0 * m), Color(0.6, 0.0, 0.0, vg * (1.0 - k / 6.0)), false, 14.0)
	if pl.dead_t >= 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, clampf(pl.dead_t / Player.RESPAWN_T, 0.0, 0.7)))
		c.draw_string(font, Vector2(0, s.y * 0.45), "YOU DIED", HORIZONTAL_ALIGNMENT_CENTER, s.x, 48, Color(0.9, 0.1, 0.1))
	if _fade_t > 0.0 and _fade_len > 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, clampf(1.0 - absf(_fade_t - _fade_len) / _fade_len, 0.0, 1.0)))
	if _msg_t > 0.0:
		c.draw_string(font, Vector2(0, 90), "Stick: walk + aim (double-tap & hold = run)   Tap: aim + fire   JUMP in the air: flip   GRAB: hold = carry/climb/hang, drag + let go = throw   PUNCH / KICK: melee   < >: weapons (bow: drag FIRE)   Doors: walk in / stick up",
			HORIZONTAL_ALIGNMENT_CENTER, s.x, 18, Color(1, 1, 1, 0.8 * clampf(_msg_t, 0.0, 1.0)))

func _melee_btn(c: Control, font: Font, at: Vector2, on: bool, label: String, col: Color) -> void:
	c.draw_circle(at, MELEE_R, Color(col, 0.5 if on else 0.25))
	c.draw_arc(at, MELEE_R, 0, TAU, 36, Color(col.lightened(0.4), 0.9), 3.0)
	if label == "PUNCH":   # fist
		c.draw_rect(Rect2(at + Vector2(-14, -12), Vector2(26, 22)), Color(1, 1, 1, 0.85))
		c.draw_rect(Rect2(at + Vector2(-20, -4), Vector2(8, 14)), Color(1, 1, 1, 0.85))
	else:   # boot
		c.draw_line(at + Vector2(-6, -20), at + Vector2(-6, 8), Color(1, 1, 1, 0.85), 9.0)
		c.draw_line(at + Vector2(-10, 10), at + Vector2(18, 10), Color(1, 1, 1, 0.85), 10.0)
	c.draw_string(font, at + Vector2(-MELEE_R, -MELEE_R - 8), label, HORIZONTAL_ALIGNMENT_CENTER, MELEE_R * 2, 16, Color(col.lightened(0.5), 0.85))
