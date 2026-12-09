class_name Game
extends RefCounted
## Global service locator (static) + shared constants/helpers.

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 4
const LAYER_PROP := 8

static var main
static var level
static var blood
static var player
static var hud
static var fx_root
static var enemies: Array = []

static var _tex := {}
static var occluder_cull := OccluderPolygon2D.CULL_COUNTER_CLOCKWISE

## One-sided occluder: edges facing the light are culled, so the object itself
## stays lit while still casting a shadow behind it (no self-shadowing).
static func make_occluder(poly: PackedVector2Array) -> OccluderPolygon2D:
	var pts := poly.duplicate()
	var area := 0.0
	for i in range(pts.size()):
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		area += a.x * b.y - b.x * a.y
	if area < 0.0:
		pts.reverse()   # normalise to clockwise on screen (y down)
	var op := OccluderPolygon2D.new()
	op.polygon = pts
	op.cull_mode = occluder_cull
	return op

static func radial_texture(size: int = 256, falloff: float = 1.0) -> Texture2D:
	var key := "r%d_%f" % [size, falloff]
	if _tex.has(key):
		return _tex[key]
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25 * falloff, Color(1, 1, 1, 0.75))
	g.add_point(0.6 * falloff, Color(1, 1, 1, 0.25))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = size
	t.height = size
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	_tex[key] = t
	return t

## Cone texture for the flashlight: light origin at the left-centre, pointing +x.
static func cone_texture(size: int = 256, half_angle_deg: float = 16.0) -> Texture2D:
	var key := "cone%d_%f" % [size, half_angle_deg]
	if _tex.has(key):
		return _tex[key]
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size * 0.5, size * 0.5)
	var ha := deg_to_rad(half_angle_deg)
	for y in range(size):
		for x in range(size):
			var d := Vector2(x, y) - c
			var a := 0.0
			var v := 0.0
			if d.x > 0.0:
				a = abs(atan2(d.y, d.x))
				var edge := clampf(1.0 - (a - ha * 0.6) / (ha * 0.6), 0.0, 1.0)
				var dist := clampf(1.0 - d.length() / (size * 0.5), 0.0, 1.0)
				v = edge * pow(dist, 0.7)
			if d.length() < 6.0:
				v = max(v, 0.6)
			img.set_pixel(x, y, Color(1, 1, 1, v))
	var tex := ImageTexture.create_from_image(img)
	_tex[key] = tex
	return tex

static func droplet_texture() -> Texture2D:
	if _tex.has("drop"):
		return _tex["drop"]
	var img := Image.create(16, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(16):
			var dx := (x - 7.5) / 7.5
			var dy := (y - 15.5) / 15.5
			var r := dx * dx + dy * dy
			var a := clampf(1.0 - r, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, pow(a, 0.6)))
	var tex := ImageTexture.create_from_image(img)
	_tex["drop"] = tex
	return tex
