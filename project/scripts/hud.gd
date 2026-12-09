class_name Hud
extends CanvasLayer
## Touch HUD: floating left stick (walk, push up = jump), right aim stick,
## shoot button in the bottom-right cluster (press = fire, drag from it = aim
## while firing), restart / auto-fire / fullscreen buttons, FPS counter.
## Fully multi-touch: every finger is tracked by its touch index.
## Mouse + keyboard fallback: mouse aims, LMB fires, A/D walk, W/Space jump.

const STICK_R := 85.0
const SHOOT_R := 62.0
const FONT_COL := Color(1, 1, 1, 0.9)

var move := Vector2.ZERO
var aim := Vector2.ZERO
var firing := false
var mouse_active := false
var auto_fire := false

var _left := -1      # touch indices
var _right := -1
var _shoot := -1
var _left_origin := Vector2.ZERO
var _left_pos := Vector2.ZERO
var _right_origin := Vector2.ZERO
var _right_pos := Vector2.ZERO
var _shoot_pos := Vector2.ZERO
var _overlay := Control.new()
var _msg_t := 6.0
var _fps_t := 0.0
var _fps := 0

func _ready() -> void:
	layer = 10
	Game.hud = self
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.draw.connect(_on_draw)

func _vs() -> Vector2:
	return get_viewport().get_visible_rect().size

func _shoot_center() -> Vector2:
	return _vs() - Vector2(330.0, 95.0)

## Top buttons: [rect, label, action]
func _buttons() -> Array:
	var w := _vs().x
	return [[Rect2(16, 14, 150, 50), "RESTART", Game.main.restart],
		[Rect2(176, 14, 130, 50), "FX: " + ("HIGH" if Game.main.high_fx else "LOW"), func(): Game.main.set_high_fx(not Game.main.high_fx)],
		[Rect2(w - 330, 14, 170, 50), "AUTO-FIRE: " + ("ON" if auto_fire else "OFF"), func(): auto_fire = not auto_fire],
		[Rect2(w - 146, 14, 130, 50), "FULLSCREEN", _toggle_fullscreen]]

func _toggle_fullscreen() -> void:
	var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)

func _button_at(p: Vector2) -> bool:
	for b in _buttons():
		if (b[0] as Rect2).has_point(p):
			(b[2] as Callable).call()
			return true
	return false

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		mouse_active = false
		if Game.main._status:
			print("[touch] idx=", event.index, " pressed=", event.pressed, " pos=", event.position, " vs=", _vs())
		if event.pressed:
			_touch_down(event.index, event.position)
		else:
			_touch_up(event.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		_touch_move(event.index, event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouse:
		mouse_active = true
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and _button_at(event.position):
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		Game.main.restart()

func _touch_down(idx: int, p: Vector2) -> void:
	if _button_at(p):
		return
	if p.distance_to(_shoot_center()) < SHOOT_R * 1.25 and _shoot == -1:
		_shoot = idx
		_shoot_pos = p
	elif p.x < _vs().x * 0.45 and _left == -1:
		_left = idx
		_left_origin = p
		_left_pos = p
	elif p.x >= _vs().x * 0.5 and _right == -1:
		_right = idx   # floating stick: base appears under the finger (no sudden aim jump)
		_right_origin = p
		_right_pos = p

func _touch_move(idx: int, p: Vector2) -> void:
	if idx == _left:
		_left_pos = p
	elif idx == _right:
		_right_pos = p
	elif idx == _shoot:
		_shoot_pos = p

func _touch_up(idx: int) -> void:
	if idx == _left:
		_left = -1
	elif idx == _right:
		_right = -1
	elif idx == _shoot:
		_shoot = -1

func _process(delta: float) -> void:
	move = Vector2.ZERO
	if _left != -1:
		move = ((_left_pos - _left_origin) / STICK_R).limit_length(1.0)
		if absf(move.x) < 0.12:
			move.x = 0.0
	var aim_v := Vector2.ZERO
	var fire := false
	if _right != -1:
		var v := ((_right_pos - _right_origin) / STICK_R).limit_length(1.0)
		if v.length() > 0.2:
			aim_v = v
		fire = auto_fire and v.length() > 0.85
	if _shoot != -1:
		fire = true
		var dv := _shoot_pos - _shoot_center()
		if dv.length() > 24.0 and _right == -1:
			aim_v = dv.normalized()
	aim = Vector2.ZERO if mouse_active else aim_v
	firing = fire and not mouse_active
	_msg_t -= delta
	_fps_t += delta
	if _fps_t > 0.5:
		_fps_t = 0.0
		_fps = int(Engine.get_frames_per_second())
	_overlay.queue_redraw()

func _on_draw() -> void:
	var c := _overlay
	var s := _vs()
	var font := ThemeDB.fallback_font
	if s.y > s.x:   # portrait warning
		c.draw_rect(Rect2(Vector2.ZERO, s), Color(0, 0, 0, 0.85))
		c.draw_string(font, Vector2(0, s.y * 0.5), "Rotate your phone to landscape", HORIZONTAL_ALIGNMENT_CENTER, s.x, 36)
		return
	_stick(c, _left, _left_origin, _left_pos, Vector2(165.0, s.y - 175.0), Color(0.6, 0.8, 1.0))
	_stick(c, _right, _right_origin, _right_pos, s - Vector2(165.0, 175.0), Color(1.0, 0.75, 0.5))
	var sc := _shoot_center()
	c.draw_circle(sc, SHOOT_R, Color(0.75, 0.05, 0.05, 0.55 if _shoot != -1 or firing else 0.32))
	c.draw_arc(sc, SHOOT_R, 0, TAU, 40, Color(1, 0.3, 0.3, 0.9), 3.0)
	c.draw_arc(sc, 18, 0, TAU, 24, Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(sc - Vector2(30, 0), sc + Vector2(30, 0), Color(1, 1, 1, 0.8), 2.0)
	c.draw_line(sc - Vector2(0, 30), sc + Vector2(0, 30), Color(1, 1, 1, 0.8), 2.0)
	c.draw_string(font, sc + Vector2(-SHOOT_R, SHOOT_R + 20), "FIRE", HORIZONTAL_ALIGNMENT_CENTER, SHOOT_R * 2, 18, Color(1, 0.8, 0.8, 0.8))
	for b in _buttons():
		var r: Rect2 = b[0]
		c.draw_rect(r, Color(0, 0, 0, 0.45))
		c.draw_rect(r, Color(1, 1, 1, 0.5), false, 2.0)
		c.draw_string(font, Vector2(r.position.x, r.get_center().y + 7), b[1], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 18, FONT_COL)
	c.draw_string(font, Vector2(0, 40), "FPS %d   |   kills %d" % [_fps, Game.player.kills], HORIZONTAL_ALIGNMENT_CENTER, s.x, 20, Color(1, 1, 1, 0.85))
	if _msg_t > 0.0:
		c.draw_string(font, Vector2(0, 90), "Left stick: walk (push up = jump)   Right stick: aim   FIRE: shoot (drag it to aim too)",
			HORIZONTAL_ALIGNMENT_CENTER, s.x, 18, Color(1, 1, 1, 0.8 * clampf(_msg_t, 0.0, 1.0)))

func _stick(c: Control, idx: int, origin: Vector2, pos: Vector2, rest: Vector2, col: Color) -> void:
	var active := idx != -1
	var o := origin if active else rest
	var k := o + ((pos - origin).limit_length(STICK_R) if active else Vector2.ZERO)
	c.draw_circle(o, STICK_R, Color(col, 0.2 if active else 0.12))
	c.draw_arc(o, STICK_R, 0, TAU, 40, Color(col, 0.5), 2.5)
	c.draw_circle(k, STICK_R * 0.42, Color(col, 0.45 if active else 0.25))
