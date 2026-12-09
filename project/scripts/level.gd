extends Node2D
## Test level: an outdoor moonlit yard (x < 0) and an indoor two-storey
## building (x 0..2260) with a mezzanine, stairs and a tall hall.
## Geometry is a list of rects -> StaticBody2D + LightOccluder2D each, and the
## same rect list is used for cheap blood-droplet collision.

const FlickerLight := preload("res://scripts/flicker_light.gd")
const Prop := preload("res://scripts/prop.gd")

var rects: Array[Rect2] = []
var rect_kinds: Array[String] = []
var player_spawn := Vector2(-1500, -10)
var enemy_spawns: Array[Vector2] = [Vector2(-1150, -10), Vector2(-420, -10), Vector2(900, -10), Vector2(600, -300), Vector2(2000, -10)]
var building := Rect2(0, -640, 2260, 640)
var bounds := Rect2(-2460, -1400, 4780, 1800)

func _ready() -> void:
	_build_backgrounds()
	_add_rect(Rect2(-2460, 0, 4780, 400), "ground")
	_add_rect(Rect2(-2460, -1400, 60, 1400), "rock")
	# outdoor yard
	_add_rect(Rect2(-1650, -26, 240, 26), "dirt")
	_add_rect(Rect2(-1000, -60, 110, 60), "concrete")      # jersey barrier
	_add_rect(Rect2(-880, -125, 230, 125), "shed")        # shed
	_add_rect(Rect2(-880, -137, 250, 12), "roof")
	# building shell
	_add_rect(Rect2(0, -600, 30, 440), "wall")             # left wall, door below
	_add_rect(Rect2(0, -640, 2260, 40), "wall")            # roof slab
	_add_rect(Rect2(2230, -640, 30, 640), "wall")          # right wall
	_add_rect(Rect2(30, -290, 1420, 20), "slab")           # mezzanine
	_add_rect(Rect2(700, -600, 26, 150), "wall")           # soffit / room divider
	_add_rect(Rect2(1750, -55, 100, 55), "stair")
	_add_rect(Rect2(1650, -110, 100, 110), "stair")
	_add_rect(Rect2(1550, -165, 100, 165), "stair")
	_add_rect(Rect2(1450, -220, 100, 220), "stair")
	_add_rect(Rect2(420, -40, 90, 40), "crate_static")     # low cover
	_add_rect(Rect2(1980, -420, 250, 16), "slab")           # high ledge in hall
	queue_redraw()
	_build_lights()
	_build_props()

func _add_rect(r: Rect2, kind: String) -> void:
	rects.append(r)
	rect_kinds.append(kind)
	var body := StaticBody2D.new()
	body.collision_layer = Game.LAYER_WORLD
	body.collision_mask = 0
	body.position = r.get_center()
	var cs := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = r.size
	cs.shape = shape
	body.add_child(cs)
	var occ := LightOccluder2D.new()
	var hs := r.size * 0.5
	occ.occluder = Game.make_occluder(PackedVector2Array([Vector2(-hs.x, -hs.y), Vector2(hs.x, -hs.y), Vector2(hs.x, hs.y), Vector2(-hs.x, hs.y)]))
	occ.occluder_light_mask = 1
	body.add_child(occ)
	add_child(body)

func _draw() -> void:
	# back walls (lit by lights, shadowed by occluders => depth)
	draw_rect(Rect2(30, -600, 2200, 600), Color(0.36, 0.33, 0.3))
	for i in range(0, 2200, 64):
		draw_line(Vector2(30 + i, -600), Vector2(30 + i, 0), Color(0.3, 0.27, 0.25), 1.0)
	for j in range(0, 600, 32):
		draw_line(Vector2(30, -j), Vector2(2230, -j), Color(0.31, 0.28, 0.26), 1.0)
	draw_rect(Rect2(30, -60, 1420, 60), Color(0.25, 0.27, 0.27))  # wainscot
	# windows on the back wall
	for wx in [200.0, 1000.0, 1900.0]:
		draw_rect(Rect2(wx, -230, 120, 110), Color(0.12, 0.14, 0.2))
		draw_rect(Rect2(wx, -230, 120, 110), Color(0.2, 0.18, 0.16), false, 4.0)
	# outdoor fence
	for fx in range(-2380, -60, 40):
		draw_rect(Rect2(fx, -95, 8, 95), Color(0.22, 0.2, 0.18))
	draw_rect(Rect2(-2400, -80, 2340, 6), Color(0.2, 0.18, 0.16))
	draw_rect(Rect2(-2400, -40, 2340, 6), Color(0.2, 0.18, 0.16))
	# street lamp pole
	draw_rect(Rect2(-1306, -300, 6, 300), Color(0.15, 0.15, 0.16))
	draw_rect(Rect2(-1320, -306, 30, 8), Color(0.2, 0.2, 0.2))
	# geometry
	for i in range(rects.size()):
		var r := rects[i]
		var k := rect_kinds[i]
		var c := Color(0.4, 0.4, 0.42)
		match k:
			"ground": c = Color(0.24, 0.22, 0.2)
			"rock": c = Color(0.2, 0.19, 0.18)
			"dirt": c = Color(0.28, 0.22, 0.16)
			"wall": c = Color(0.46, 0.42, 0.38)
			"slab": c = Color(0.5, 0.5, 0.52)
			"stair": c = Color(0.44, 0.44, 0.46)
			"shed": c = Color(0.33, 0.27, 0.2)
			"roof": c = Color(0.25, 0.25, 0.28)
			"crate_static": c = Color(0.42, 0.32, 0.18)
		draw_rect(r, c)
		draw_rect(Rect2(r.position, Vector2(r.size.x, min(4.0, r.size.y))), c.lightened(0.18))
		draw_rect(r, c.darkened(0.35), false, 2.0)
	# outdoor grass tufts
	for gx in range(-2390, 0, 23):
		var h := 4.0 + float((gx * 7919) % 9)
		draw_line(Vector2(gx, 0), Vector2(gx + 3, -h), Color(0.18, 0.26, 0.14), 2.0)

func _build_backgrounds() -> void:
	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -10
	add_child(sky_layer)
	var sky := preload("res://scripts/sky.gd").new()
	sky_layer.add_child(sky)

func _build_lights() -> void:
	# moonlight (outdoor): overhead directional, shadows from the building/shed/roof
	var moon := DirectionalLight2D.new()
	moon.color = Color(0.55, 0.65, 1.0)
	moon.energy = 0.55
	moon.rotation_degrees = 25.0
	moon.height = 0.4
	moon.shadow_enabled = true
	moon.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	moon.shadow_color = Color(0, 0, 0, 1)
	moon.max_distance = 1400.0
	add_child(moon)
	moon.add_to_group("shadow_lights")
	if Game.main._query_has("nomoon"):
		moon.visible = false
	_point_light(Vector2(-1303, -292), Color(1.0, 0.72, 0.4), 2.2, 4.0, true, false)          # street lamp
	_point_light(Vector2(330, -262), Color(1.0, 0.8, 0.55), 2.0, 3.2, true, false)            # ground floor lamp
	_point_light(Vector2(1080, -262), Color(0.75, 0.92, 1.0), 1.8, 3.4, true, true)           # flickering tube
	_point_light(Vector2(380, -585), Color(1.0, 0.85, 0.65), 1.8, 3.2, true, false)           # mezzanine lamp
	_point_light(Vector2(1880, -585), Color(1.0, 0.78, 0.5), 2.0, 4.6, true, false)           # hall lamp
	var alarm := _point_light(Vector2(2210, -350), Color(1.0, 0.1, 0.05), 0.0, 3.0, false, false)
	alarm.set_meta("pulse", true)
	set_meta("alarm", alarm)

func _point_light(pos: Vector2, col: Color, energy: float, scale_: float, shadows: bool, flicker: bool) -> PointLight2D:
	var l: PointLight2D
	if flicker:
		l = FlickerLight.new()
	else:
		l = PointLight2D.new()
	l.texture = Game.radial_texture(256)
	l.texture_scale = scale_
	l.color = col
	l.energy = energy
	l.position = pos
	l.shadow_enabled = shadows and not Game.main._query_has("noshadow")
	l.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	l.shadow_filter_smooth = 1.5
	l.shadow_item_cull_mask = 1 | 2
	add_child(l)
	if shadows:
		l.add_to_group("shadow_lights")
	# fixture
	var fix := Polygon2D.new()
	fix.polygon = PackedVector2Array([Vector2(-10, -6), Vector2(10, -6), Vector2(6, 2), Vector2(-6, 2)])
	fix.color = col.lightened(0.6)
	fix.position = pos
	add_child(fix)
	return l

func _process(_delta: float) -> void:
	if has_meta("alarm"):
		var a: PointLight2D = get_meta("alarm")
		var t := Time.get_ticks_msec() / 1000.0
		a.energy = max(0.0, sin(t * 4.0)) * 1.2

func _build_props() -> void:
	for p in [Vector2(-2000, -20), Vector2(-1990, -60), Vector2(300, -20), Vector2(1250, -20), Vector2(800, -310)]:
		var prop := Prop.new()
		prop.position = p
		add_child(prop)

## 0 = fully outdoors, 1 = fully inside the building (smooth near the door).
func indoor_amount(pos: Vector2) -> float:
	if pos.y < building.position.y or pos.x > building.end.x + 100:
		return 0.0
	return clampf((pos.x - 0.0) / 140.0 + 0.5, 0.0, 1.0)
