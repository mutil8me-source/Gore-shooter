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
			var search := str(JavaScriptBridge.eval("window.location.search", true)).trim_prefix("?")
			if not search.is_empty():   # (an empty search must not become a dummy "" flag)
				tokens.append_array(search.split("&", false))
		for t in tokens:
			var clean := t.trim_prefix("--")
			if clean.is_empty():
				continue
			var kv := clean.split("=", true, 1)   # (a value may itself contain "=")
			_args[kv[0]] = kv[1].uri_decode() if kv.size() > 1 else "1"
	return _args.get(name, "")

## Sets a flag/value (QA labs and presets) without touching the private table.
static func set_arg(name: String, value: String) -> void:
	arg(name)
	_args[name] = value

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
