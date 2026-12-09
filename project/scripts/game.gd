class_name Game
extends RefCounted
## Global service locator (static) + shared constants/helpers.

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 4
const LAYER_PROP := 8
const LAYER_DEBRIS := 16
const GRAVITY := 9.8 * SkeletonDef.PPM   # px/s^2

static var main: Main
static var level: Level
static var blood: Blood
static var gore: Gore
static var player: Player
static var hud: Hud
static var fx_root: Node2D
static var enemies: Array[Enemy] = []

static var _tex := {}
static var _args := {}
static var _flesh: PhysicsMaterial

## URL query flags (?flag&key=value) on the web, or `-- --flag --key=value` user args natively.
static func flag(name: String) -> bool:
	return arg(name) != ""

static func arg(name: String) -> String:
	if _args.is_empty():
		_args["_"] = "1"
		var tokens := OS.get_cmdline_user_args()
		if OS.has_feature("web"):
			tokens.append_array(str(JavaScriptBridge.eval("window.location.search", true)).trim_prefix("?").split("&"))
		for t in tokens:
			var kv := t.trim_prefix("--").split("=")
			_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	return _args.get(name, "")

## Random outcome with probability p; QA can force it with ?name=1 / ?name=0.
static func roll(name: String, p: float) -> bool:
	var f := arg(name)
	return f == "1" if f != "" else randf() < p

static func flesh_material() -> PhysicsMaterial:
	if _flesh == null:
		_flesh = PhysicsMaterial.new()
		_flesh.friction = 0.9
		_flesh.bounce = 0.05
	return _flesh

static func rect_points(size: Vector2) -> PackedVector2Array:
	var h := size * 0.5
	return PackedVector2Array([-h, Vector2(h.x, -h.y), h, Vector2(-h.x, h.y)])

## One-sided occluder: edges facing the light are culled, so the object itself
## stays lit while still casting a shadow behind it (no self-shadowing).
static func make_occluder(poly: PackedVector2Array) -> OccluderPolygon2D:
	var area := 0.0
	for i in poly.size():
		area += poly[i].cross(poly[(i + 1) % poly.size()])
	var op := OccluderPolygon2D.new()
	op.polygon = poly
	if area < 0.0:   # normalise to clockwise on screen (y down)
		var r := poly.duplicate()
		r.reverse()
		op.polygon = r
	op.cull_mode = OccluderPolygon2D.CULL_COUNTER_CLOCKWISE
	return op

static func radial_texture(size: int) -> Texture2D:
	var key := "r%d" % size
	if not _tex.has(key):
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.25, Color(1, 1, 1, 0.75))
		g.add_point(0.6, Color(1, 1, 1, 0.25))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.width = size
		t.height = size
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		_tex[key] = t
	return _tex[key]

## Cone texture for the flashlight: light origin at the left-centre, pointing +x.
static func cone_texture(size: int, half_angle_deg: float) -> Texture2D:
	var key := "cone%d_%f" % [size, half_angle_deg]
	if not _tex.has(key):
		_tex[key] = _image_texture(size, size, func(x: int, y: int) -> float:
			var d := Vector2(x - size * 0.5, y - size * 0.5)
			var ha := deg_to_rad(half_angle_deg) * 0.6
			var v := 0.0
			if d.x > 0.0:
				v = clampf(1.0 - (absf(d.angle()) - ha) / ha, 0.0, 1.0) * pow(clampf(1.0 - d.length() / (size * 0.5), 0.0, 1.0), 0.7)
			return maxf(v, 0.6) if d.length() < 6.0 else v)
	return _tex[key]

static func droplet_texture() -> Texture2D:
	if not _tex.has("drop"):
		_tex["drop"] = _image_texture(16, 32, func(x: int, y: int) -> float:
			var dx := (x - 7.5) / 7.5
			var dy := (y - 15.5) / 15.5
			return pow(clampf(1.0 - dx * dx - dy * dy, 0.0, 1.0), 0.6))
	return _tex["drop"]

static func _image_texture(w: int, h: int, alpha: Callable) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in h:
		for x in w:
			img.set_pixel(x, y, Color(1, 1, 1, alpha.call(x, y)))
	return ImageTexture.create_from_image(img)
