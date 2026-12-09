class_name Level
extends Node2D
## Test level (~4x the round-2 area: 9560 x 3600 px = 137 x 51 m): moonlit
## yard -> brick building with mezzanine -> alley -> three-storey warehouse ->
## yard -> ten-storey tower. Every rise between walkable surfaces is at most
## CLIMB_MAX (jump + ledge grab), checked by qa/passable.py. Storeys are linked
## by 2 m climbing blocks (jump/climb) instead of long stairs.
## Geometry is a rect list -> StaticBody2D + LightOccluder2D each; the same list
## drives the cheap blood-droplet collision. Surfaces use procedural textures.

const CLIMB_MAX := 231.0          # px a ledge grab can climb from where the feet stand (3.3 m)
const TINT := {"ground": Color(0.55, 0.5, 0.45), "rock": Color(0.45, 0.43, 0.42), "concrete": Color(0.85, 0.85, 0.85),
	"slab": Color(0.8, 0.8, 0.82), "block": Color(0.75, 0.74, 0.72), "brick": Color(0.95, 0.9, 0.88),
	"rust": Color(0.9, 0.9, 0.9), "beam": Color(1, 1, 1), "dirt": Color(0.5, 0.4, 0.3)}
const TEXTURE := {"ground": "concrete", "rock": "concrete", "concrete": "concrete", "slab": "concrete",
	"block": "concrete", "brick": "brick", "rust": "rust", "beam": "beam", "dirt": "concrete"}
const TOWER_FLOORS := 9
const CHUNK := 1024.0
const STOREY := 300.0

var rects: Array[Rect2] = []
var kinds: PackedStringArray = []
var roofs: Array[Rect2] = []      # tops nobody needs to reach (excluded from the passability check)
var hang_points := PackedVector2Array()   # light fixtures you can hang from
var player_spawn := Vector2(-1500, -10)
var enemy_spawns: Array[Vector2] = []
var furniture: Array = []         # [kind, floor point]
var buildings: Array[Rect2] = [Rect2(0, -640, 2260, 640), Rect2(3000, -1280, 2600, 1280), Rect2(5900, -3040, 1000, 3040)]
var bounds := Rect2(-2460, -3200, 9560, 3600)
var _lights: Array = []           # [pos, colour, energy, scale, shadows, flicker, hanging]
var _alarm: PointLight2D

func _init() -> void:
	_build()

func _r(x: float, y: float, w: float, h: float, kind: String) -> void:
	rects.append(Rect2(x, y, w, h))
	kinds.append(kind)

func _build() -> void:
	_r(-2460, 0, 9560, 400, "ground")
	_r(-2460, -3200, 60, 3200, "rock")
	_r(7040, -3200, 60, 3200, "rock")
	roofs.append_array([Rect2(-2460, -3200, 60, 3200), Rect2(7040, -3200, 60, 3200)])
	# yard
	_r(-1650, -26, 240, 26, "dirt")
	_r(-1000, -60, 110, 60, "concrete")                    # jersey barrier
	_r(-880, -125, 230, 125, "rust")                        # shed
	_r(-880, -137, 250, 12, "rust")
	_lights.append([Vector2(-1303, -292), Color(1.0, 0.72, 0.4), 2.2, 4.0, true, false, false])
	# building 1: two floors, mezzanine, stairs, catwalk
	_r(0, -600, 30, 440, "brick")
	_r(0, -640, 2260, 40, "concrete")
	_r(2230, -600, 30, 440, "brick")
	_r(30, -290, 1370, 20, "slab")                          # mezzanine (gap above the stairs)
	_r(700, -600, 26, 150, "brick")
	for k in 4:
		_r(1750 - 100 * k, -55 * (k + 1), 100, 55 * (k + 1), "slab")
	_r(420, -40, 90, 40, "block")
	_r(1870, -170, 100, 170, "block")
	_r(1980, -390, 250, 16, "beam")                          # catwalk
	roofs.append(Rect2(0, -640, 2260, 40))
	_lights.append_array([[Vector2(330, -205), Color(1.0, 0.8, 0.55), 2.0, 3.2, true, false, true],
		[Vector2(1080, -205), Color(0.75, 0.92, 1.0), 1.8, 3.4, true, true, true],
		[Vector2(380, -585), Color(1.0, 0.85, 0.65), 1.8, 3.2, true, false, false],
		[Vector2(1880, -585), Color(1.0, 0.78, 0.5), 2.0, 4.6, true, false, false],
		[Vector2(2210, -350), Color(1.0, 0.1, 0.05), 0.0, 3.0, false, false, false]])
	# alley
	_r(2480, -170, 380, 170, "rust")                        # shipping container
	_lights.append([Vector2(2700, -330), Color(1.0, 0.7, 0.4), 1.6, 3.5, true, false, false])
	# warehouse: three floors linked by climbing blocks, steel beams under the roof
	_r(3000, -1240, 40, 1080, "brick")
	_r(5560, -1240, 40, 1080, "brick")
	_r(3000, -1280, 2600, 40, "rust")
	roofs.append(Rect2(3000, -1280, 2600, 40))
	_r(3040, -300, 2120, 20, "slab")
	_r(3440, -600, 2120, 20, "slab")
	_r(3040, -900, 2120, 20, "slab")
	_r(5200, -140, 120, 140, "block")
	_r(3280, -440, 120, 140, "block")
	_r(5200, -740, 120, 140, "block")
	_r(3300, -1100, 500, 14, "beam")
	_r(4300, -1100, 500, 14, "beam")
	for f in 4:
		_lights.append([Vector2(4100 + 300 * (f % 2), -300 * f - 200), Color(1.0, 0.82, 0.6), 1.9, 3.6, true, f == 1, true])
	# outside
	_r(5680, -90, 140, 90, "rust")
	# tower: storeys alternate their gap side; a 2 m block on the floor below
	# leads up through each gap
	_r(5900, -3000, 40, 2840, "concrete")
	_r(6860, -3000, 40, 2840, "concrete")
	_r(5900, -3040, 1000, 40, "concrete")
	roofs.append(Rect2(5900, -3040, 1000, 40))
	for k in range(1, TOWER_FLOORS + 1):
		var y := -STOREY * k
		var odd := k % 2 == 1
		_r(5940.0 if odd else 6160.0, y, 700, 20, "slab")
		_r(6680.0 if odd else 6000.0, y + STOREY - 140.0, 120, 140, "block")
	for k in TOWER_FLOORS + 1:
		_lights.append([Vector2(6400.0 if k % 2 else 6300.0, -STOREY * k - 200.0), Color(0.85, 0.9, 1.0) if k % 3 else Color(1.0, 0.8, 0.55),
			1.7, 3.2, true, k == 4, true])
	# enemies (floor points)
	for p in [Vector2(-1800, 0), Vector2(-1150, 0), Vector2(-420, 0), Vector2(900, 0), Vector2(600, -290), Vector2(2000, 0),
			Vector2(2100, -390), Vector2(2700, -170), Vector2(3400, 0), Vector2(4600, 0), Vector2(3700, -300), Vector2(4800, -300),
			Vector2(4000, -600), Vector2(5200, -600), Vector2(3600, -900), Vector2(4500, -900), Vector2(5750, 0),
			Vector2(6300, 0), Vector2(6500, -600), Vector2(6500, -1200), Vector2(6500, -1800), Vector2(6500, -2400)]:
		enemy_spawns.append(p + Vector2(0, -10))
	# breakable wooden furniture
	furniture = [["table", Vector2(300, 0)], ["chair", Vector2(245, 0)], ["chair", Vector2(360, 0)], ["crate", Vector2(800, 0)],
		["crate", Vector2(845, 0)], ["crate", Vector2(822, -40)], ["shelf", Vector2(480, -290)], ["crate", Vector2(1000, -290)],
		["chair", Vector2(1150, -290)], ["crate", Vector2(2330, 0)], ["crate", Vector2(2400, 0)], ["crate", Vector2(2700, -170)],
		["shelf", Vector2(3300, 0)], ["shelf", Vector2(3375, 0)], ["crate", Vector2(3800, 0)], ["crate", Vector2(3845, 0)],
		["crate", Vector2(3822, -40)], ["table", Vector2(4400, 0)], ["chair", Vector2(4340, 0)], ["chair", Vector2(4460, 0)],
		["table", Vector2(4000, -300)], ["chair", Vector2(4060, -300)], ["shelf", Vector2(4700, -300)], ["crate", Vector2(4200, -600)],
		["crate", Vector2(4245, -600)], ["shelf", Vector2(5000, -600)], ["table", Vector2(3600, -900)], ["chair", Vector2(3540, -900)],
		["crate", Vector2(4700, -900)], ["crate", Vector2(5750, -90)]]
	for k in TOWER_FLOORS + 1:
		var fx := 6350.0 if k % 2 else 6500.0
		furniture.append(["table" if k % 3 == 0 else ("crate" if k % 3 == 1 else "shelf"), Vector2(fx, -STOREY * k)])
		furniture.append(["chair", Vector2(fx + 70.0, -STOREY * k)])

func _ready() -> void:
	_add_chunks()
	var sky_layer := CanvasLayer.new()
	sky_layer.layer = -10
	sky_layer.add_child(NightSky.new())
	add_child(sky_layer)
	for r in rects:
		_add_rect(r)
	var moon := DirectionalLight2D.new()   # overhead moonlight, shadows from the buildings
	moon.color = Color(0.55, 0.65, 1.0)
	moon.energy = 0.55
	moon.rotation_degrees = 25.0
	moon.height = 0.4
	moon.shadow_enabled = true
	moon.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	moon.shadow_color = Color(0, 0, 0, 1)
	moon.max_distance = 1400.0
	moon.visible = not Game.flag("nomoon")
	moon.add_to_group("shadow_lights")
	add_child(moon)
	for l in _lights:
		var pl := _point_light(l[0], l[1], l[2], l[3], l[4], l[5])
		if l[6]:
			hang_points.append(l[0])
		if l[2] == 0.0:
			_alarm = pl
	for f in furniture:
		add_child(Wood.furniture(f[0], f[1]))

func _add_rect(r: Rect2) -> void:
	var body := StaticBody2D.new()
	body.collision_layer = Game.LAYER_WORLD
	body.collision_mask = 0
	body.position = r.get_center()
	var cs := CollisionShape2D.new()
	cs.shape = RectangleShape2D.new()
	cs.shape.size = r.size
	body.add_child(cs)
	var occ := LightOccluder2D.new()
	occ.occluder = Game.make_occluder(Game.rect_points(r.size))
	body.add_child(occ)
	add_child(body)

func _point_light(pos: Vector2, col: Color, energy: float, scale_: float, shadows: bool, flicker: bool) -> PointLight2D:
	var l: PointLight2D = FlickerLight.new() if flicker else PointLight2D.new()
	l.texture = Game.radial_texture(256)
	l.texture_scale = scale_
	l.color = col
	l.energy = energy
	l.position = pos
	l.shadow_enabled = shadows and not Game.flag("noshadow")
	l.shadow_filter = Light2D.SHADOW_FILTER_PCF5
	l.shadow_filter_smooth = 1.5
	l.shadow_item_cull_mask = 1 | 2
	add_child(l)
	if shadows:
		l.add_to_group("shadow_lights")
	return l

func _process(_delta: float) -> void:
	if _alarm:
		_alarm.energy = maxf(0.0, sin(Time.get_ticks_msec() * 0.004)) * 1.2

## The level is drawn as vertical strips (CHUNK px wide canvas items) so each
## light only re-renders the strips it touches (lights cost a pass per item).
func _add_chunks() -> void:
	var x := bounds.position.x
	while x < bounds.end.x:
		var c := Node2D.new()
		c.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
		c.draw.connect(_draw_chunk.bind(c, Rect2(x, bounds.position.y, CHUNK, bounds.size.y)))
		add_child(c)
		x += CHUNK

## World-aligned tiling (seamless across strips): the texture region is the rect itself.
func _tex_rect(ci: CanvasItem, r: Rect2, kind: String, tint: Color) -> void:
	var s := 2.0 if kind == "brick" else 1.0   # bricks at real size (~23 x 11 cm)
	ci.draw_texture_rect_region(Tex.get_tex(TEXTURE.get(kind, kind)), r, Rect2(r.position * s, r.size * s), tint)

func _draw_chunk(ci: CanvasItem, cr: Rect2) -> void:
	# interior back walls (lit by the lights, shadowed by occluders => depth)
	for b in [[Rect2(30, -600, 2200, 600), "brick", Color(0.55, 0.5, 0.48)], [Rect2(3040, -1240, 2520, 1240), "rust", Color(0.45, 0.45, 0.47)],
			[Rect2(5940, -3000, 920, 3000), "concrete", Color(0.42, 0.42, 0.45)]]:
		var r := cr.intersection(b[0])
		if r.has_area():
			_tex_rect(ci, r, b[1], b[2])
	var w := cr.intersection(Rect2(30, -60, 1420, 60))   # wainscot
	if w.has_area():
		ci.draw_rect(w, Color(0.25, 0.27, 0.27))
	for wx in [200.0, 1000.0, 1900.0]:   # windows
		if cr.has_point(Vector2(wx, -200)):
			ci.draw_rect(Rect2(wx, -230, 120, 110), Color(0.12, 0.14, 0.2))
			ci.draw_rect(Rect2(wx, -230, 120, 110), Color(0.2, 0.18, 0.16), false, 4.0)
	for fx in range(-2380, -60, 40):     # outdoor fence
		if fx >= cr.position.x and fx < cr.end.x:
			ci.draw_rect(Rect2(fx, -95, 8, 95), Color(0.22, 0.2, 0.18))
	for y in [-80.0, -40.0]:
		var rail := cr.intersection(Rect2(-2400, y, 2340, 6))
		if rail.has_area():
			ci.draw_rect(rail, Color(0.2, 0.18, 0.16))
	if cr.has_point(Vector2(-1306, -100)):   # street lamp pole
		ci.draw_rect(Rect2(-1306, -300, 6, 300), Color(0.15, 0.15, 0.16))
		ci.draw_rect(Rect2(-1320, -306, 30, 8), Color(0.2, 0.2, 0.2))
	for l in _lights:   # fixtures; hanging ones on chains from the ceiling
		var p: Vector2 = l[0]
		if p.x < cr.position.x or p.x >= cr.end.x:
			continue
		if l[6]:
			ci.draw_line(p + Vector2(0, -2), Vector2(p.x, _ceiling_above(p)), Color(0.15, 0.15, 0.15), 2.0)
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-12, -6), p + Vector2(12, -6), p + Vector2(7, 2), p + Vector2(-7, 2)]),
			(l[1] as Color).lightened(0.6))
	for i in rects.size():
		var full := rects[i]
		var r := cr.intersection(full)
		if not r.has_area():
			continue
		var k := kinds[i]
		_tex_rect(ci, r, k, TINT.get(k, Color.WHITE))
		ci.draw_rect(Rect2(r.position.x, full.position.y, r.size.x, minf(3.0, full.size.y)), Color(1, 1, 1, 0.12))
		for ex in [full.position.x, full.end.x]:   # outline only on the rect's own edges
			if ex >= cr.position.x and ex <= cr.end.x:
				ci.draw_line(Vector2(ex, r.position.y), Vector2(ex, r.end.y), Color(0, 0, 0, 0.35), 2.0)
		ci.draw_line(Vector2(r.position.x, full.position.y), Vector2(r.end.x, full.position.y), Color(0, 0, 0, 0.35), 2.0)
		if k == "beam":   # I-beam flanges
			ci.draw_line(Vector2(r.position.x, r.position.y + 2), Vector2(r.end.x, r.position.y + 2), Color(0.2, 0.2, 0.22), 2.0)
			ci.draw_line(Vector2(r.position.x, r.end.y - 2), Vector2(r.end.x, r.end.y - 2), Color(0.2, 0.2, 0.22), 2.0)
	for gx in range(-2390, 0, 23):       # grass tufts
		if gx >= cr.position.x and gx < cr.end.x:
			ci.draw_line(Vector2(gx, 0), Vector2(gx + 3, -4.0 - float((gx * 7919) % 9)), Color(0.18, 0.26, 0.14), 2.0)

func _ceiling_above(p: Vector2) -> float:
	var best := p.y - 120.0
	var bd := INF
	for r in rects:
		if r.position.x <= p.x and r.end.x >= p.x and r.end.y < p.y and p.y - r.end.y < bd:
			bd = p.y - r.end.y
			best = r.end.y
	return best

## 0 = outdoors, 1 = inside a building (smooth near the doors).
func indoor_amount(pos: Vector2) -> float:
	for b in buildings:
		if b.grow_individual(100, 0, 100, 0).has_point(pos):
			return clampf(minf(pos.x - b.position.x, b.end.x - pos.x) / 140.0 + 0.5, 0.0, 1.0)
	return 0.0

## QA: JSON of the geometry for qa/passable.py.
func dump() -> String:
	var out := {"rects": [], "roofs": [], "spawn": [player_spawn.x, player_spawn.y], "climb": CLIMB_MAX, "enemies": enemy_spawns.size(),
		"furniture": furniture.size(), "bounds": [bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]}
	for i in rects.size():
		out["rects"].append([rects[i].position.x, rects[i].position.y, rects[i].size.x, rects[i].size.y, kinds[i]])
	for r in roofs:
		out["roofs"].append([r.position.x, r.position.y, r.size.x, r.size.y])
	return JSON.stringify(out)
