extends CanvasLayer
## Touch HUD: floating left stick (walk, push up = jump), right aim stick,
## shoot button in the bottom-right cluster (press = fire, drag from it = aim
## while firing), restart / auto-fire / fullscreen buttons, FPS counter.
## Fully multi-touch: every finger is tracked by its touch index.
## Mouse + keyboard fallback: mouse aims, LMB fires, A/D walk, W/Space jump.

const STICK_R := 85.0
const SHOOT_R := 62.0

var move := Vector2.ZERO
var aim := Vector2.ZERO
var firing := false
var mouse_active := false
var auto_fire := false

var _left_idx := -1
var _right_idx := -1
var _shoot_idx := -1
var _left_origin := Vector2.ZERO
var _left_pos := Vector2.ZERO
var _right_origin := Vector2.ZERO
var _right_pos := Vector2.ZERO
var _shoot_pos := Vector2.ZERO
var _mouse_fire := false
var _overlay: Control
var _msg_t := 6.0
var _fps_t := 0.0
var _fps := 0

func _ready() -> void:
	layer = 10
	Game.hud = self
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.draw.connect(_on_draw)

func _vs() -> Vector2:
	return get_viewport().get_visible_rect().size

func _right_rest() -> Vector2:
	var s := _vs()
	return Vector2(s.x - 165.0, s.y - 175.0)

func _shoot_center() -> Vector2:
	var s := _vs()
	return Vector2(s.x - 330.0, s.y - 95.0)

func _left_rest() -> Vector2:
	var s := _vs()
	return Vector2(165.0, s.y - 175.0)

func _btn_restart() -> Rect2:
	return Rect2(16, 14, 150, 50)

func _btn_auto() -> Rect2:
	var s := _vs()
	return Rect2(s.x - 330, 14, 170, 50)

func _btn_fx() -> Rect2:
	return Rect2(176, 14, 130, 50)

func _btn_full() -> Rect2:
	var s := _vs()
	return Rect2(s.x - 146, 14, 130, 50)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		mouse_active = false
		if Game.main._status:
			print("[touch] idx=", e.index, " pressed=", e.pressed, " pos=", e.position, " vs=", _vs())
		if e.pressed:
			_touch_down(e.index, e.position)
		else:
			_touch_up(e.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touch_move(d.index, d.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		mouse_active = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		mouse_active = true
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if _button_at(mb.position):
				get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).physical_keycode == KEY_R:
			Game.main.restart()

func _button_at(p: Vector2) -> bool:
	if _btn_restart().has_point(p):
		Game.main.restart()
		return true
	if _btn_fx().has_point(p):
		Game.main.set_high_fx(not Game.main.high_fx)
		return true
	if _btn_auto().has_point(p):
		auto_fire = not auto_fire
		return true
	if _btn_full().has_point(p):
		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return true
	return false

func _touch_down(idx: int, p: Vector2) -> void:
	var s := _vs()
	if _button_at(p):
		return
	if p.distance_to(_shoot_center()) < SHOOT_R * 1.25 and _shoot_idx == -1:
		_shoot_idx = idx
		_shoot_pos = p
		return
	if p.x < s.x * 0.45 and _left_idx == -1:
		_left_idx = idx
		_left_origin = p
		_left_pos = p
		return
	if p.x >= s.x * 0.5 and _right_idx == -1:
		_right_idx = idx
		# floating stick: base appears under the finger (no sudden aim jump)
		_right_origin = p
		_right_pos = p

func _touch_move(idx: int, p: Vector2) -> void:
	if idx == _left_idx:
		_left_pos = p
	elif idx == _right_idx:
		_right_pos = p
	elif idx == _shoot_idx:
		_shoot_pos = p

func _touch_up(idx: int) -> void:
	if idx == _left_idx:
		_left_idx = -1
	elif idx == _right_idx:
		_right_idx = -1
	elif idx == _shoot_idx:
		_shoot_idx = -1

func _process(delta: float) -> void:
	# left stick
	if _left_idx != -1:
		move = ((_left_pos - _left_origin) / STICK_R).limit_length(1.0)
		if abs(move.x) < 0.12:
			move.x = 0.0
	else:
		move = Vector2.ZERO
	# aim: right stick, or dragging from the shoot button
	var aim_v := Vector2.ZERO
	var fire := false
	if _right_idx != -1:
		var v := ((_right_pos - _right_origin) / STICK_R).limit_length(1.0)
		if v.length() > 0.2:
			aim_v = v
		if auto_fire and v.length() > 0.85:
			fire = true
	if _shoot_idx != -1:
		fire = true
		var dv := _shoot_pos - _shoot_center()
		if dv.length() > 24.0 and _right_idx == -1:
			aim_v = dv.normalized()
	if not mouse_active:
		aim = aim_v
		firing = fire
	else:
		aim = Vector2.ZERO
		firing = false
	_msg_t -= delta
	_fps_t += delta
	if _fps_t > 0.5:
		_fps_t = 0.0
		_fps = Engine.get_frames_per_second()
	_overlay.queue_redraw()

func _on_draw() -> void:
	var c := _overlay
	var s := _vs()
	var font := ThemeDB.fallback_font
	# portrait warning
	if s.y > s.x:
		c.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.85))
		c.draw_string(font, Vector2(0, s.y * 0.5), "Rotate your phone to landscape", HORIZONTAL_ALIGNMENT_CENTER, s.x, 36)
		return
	# left stick
	var lo := _left_origin if _left_idx != -1 else _left_rest()
	var lk := lo + ((_left_pos - _left_origin).limit_length(STICK_R) if _left_idx != -1 else Vector2.ZERO)
	_stick(c, lo, lk, _left_idx != -1, Color(0.6, 0.8, 1.0))
	# right stick
	var ro := _right_origin if _right_idx != -1 else _right_rest()
	var rk := ro + ((_right_pos - _right_origin).limit_length(STICK_R) if _right_idx != -1 else Vector2.ZERO)
	_stick(c, ro, rk, _right_idx != -1, Color(1.0, 0.75, 0.5))
	# shoot button
	var sc := _shoot_center()
	var pressed := _shoot_idx != -1 or firing
	c.draw_circle(sc, SHOOT_R, Color(0.75, 0.05, 0.05, 0.55 if pressed else 0.32))
	c.draw_arc(sc, SHOOT_R, 0, TAU, 40, Color(1, 0.3, 0.3, 0.9), 3.0)
	c.draw_arc(sc, 18, 0, TAU, 24, Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(sc - Vector2(30, 0), sc + Vector2(30, 0), Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(sc - Vector2(0, 30), sc + Vector2(0, 30), Color(1, 1, 1, 0.8), 2.0)
	c.draw_string(font, sc + Vector2(-SHOOT_R, SHOOT_R + 20), "FIRE", HORIZONTAL_ALIGNMENT_CENTER, SHOOT_R * 2, 18, Color(1, 0.8, 0.8, 0.8))
	# buttons
	_button(c, _btn_restart(), "RESTART", font)
	_button(c, _btn_auto(), "AUTO-FIRE: " + ("ON" if auto_fire else "OFF"), font)
	_button(c, _btn_full(), "FULLSCREEN", font)
	_button(c, _btn_fx(), "FX: " + ("HIGH" if Game.main.high_fx else "LOW"), font)
	var kills: int = Game.player.kills if Game.player != null else 0
	c.draw_string(font, Vector2(0, 40), "FPS %d   |   kills %d" % [_fps, kills], HORIZONTAL_ALIGNMENT_CENTER, s.x, 20, Color(1, 1, 1, 0.85))
	if _msg_t > 0.0:
		var a := clampf(_msg_t, 0.0, 1.0)
		c.draw_string(font, Vector2(0, 90), "Left stick: walk (push up = jump)   Right stick: aim   FIRE: shoot (drag it to aim too)",
			HORIZONTAL_ALIGNMENT_CENTER, s.x, 18, Color(1, 1, 1, 0.8 * a))

func _stick(c: Control, o: Vector2, k: Vector2, active: bool, col: Color) -> void:
	c.draw_circle(o, STICK_R, Color(col.r, col.g, col.b, 0.12 if not active else 0.2))
	c.draw_arc(o, STICK_R, 0, TAU, 40, Color(col.r, col.g, col.b, 0.5), 2.5)
	c.draw_circle(k, STICK_R * 0.42, Color(col.r, col.g, col.b, 0.45 if active else 0.25))

func _button(c: Control, r: Rect2, label: String, font: Font) -> void:
	c.draw_rect(r, Color(0, 0, 0, 0.45))
	c.draw_rect(r, Color(1, 1, 1, 0.5), false, 2.0)
	c.draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 7), label, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 18, Color(1, 1, 1, 0.9))
