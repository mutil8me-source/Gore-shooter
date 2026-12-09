class_name NightSky
extends Node2D
## Screen-space night sky on its own CanvasLayer (not darkened by CanvasModulate).
## The skyline scrolls slowly with the camera for parallax.

var _stars := PackedVector3Array()
var _sky_x := PackedVector3Array()   # x, w, h

func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(160):
		_stars.append(Vector3(rng.randf_range(0, 4000), rng.randf_range(0, 0.7), rng.randf_range(0.6, 1.6)))
	var x := 0.0
	while x < 4000.0:
		var w := rng.randf_range(40, 120)
		_sky_x.append(Vector3(x, w, rng.randf_range(60, 220)))
		x += w + rng.randf_range(0, 30)

var _last := Vector3.INF

func _process(_d: float) -> void:   # redraw only when the camera or screen changes
	var cam := get_viewport().get_camera_2d()
	var k := Vector3(cam.get_screen_center_position().x if cam else 0.0, get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y)
	if k != _last:
		_last = k
		queue_redraw()

func _draw() -> void:
	var s := get_viewport().get_visible_rect().size
	var cam := get_viewport().get_camera_2d()
	var cx := cam.get_screen_center_position().x if cam else 0.0
	var top := Color(0.03, 0.04, 0.09)
	var bot := Color(0.13, 0.14, 0.22)
	var bands := 16
	for i in range(bands):
		draw_rect(Rect2(0, s.y * i / bands, s.x, s.y / bands + 1), top.lerp(bot, float(i) / (bands - 1)))
	for st in _stars:
		var px := fposmod(st.x - cx * 0.03, 4000.0) * s.x / 2000.0
		if px < s.x:
			draw_circle(Vector2(px, st.y * s.y), st.z, Color(1, 1, 1, 0.7))
	var mx := fposmod(s.x * 0.7 - cx * 0.05, s.x * 2.0)
	draw_circle(Vector2(mx, s.y * 0.18), 26, Color(0.85, 0.88, 0.95))
	draw_circle(Vector2(mx + 9, s.y * 0.18 - 5), 23, Color(0.74, 0.77, 0.85))
	var base := s.y * 0.72
	for b in _sky_x:
		var px := fposmod(b.x - cx * 0.12, 4000.0) - 200.0
		if px > s.x or px + b.y < 0:
			continue
		draw_rect(Rect2(px, base - b.z * 0.8, b.y, s.y), Color(0.05, 0.05, 0.08))
	draw_rect(Rect2(0, base, s.x, s.y), Color(0.04, 0.04, 0.06))
