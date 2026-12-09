extends Node2D
## Scene root: assembles level, lighting ambience, blood system, player,
## enemies and HUD. Restart reloads the scene.

const Level := preload("res://scripts/level.gd")
const Blood := preload("res://scripts/blood.gd")
const Player := preload("res://scripts/player.gd")
const Enemy := preload("res://scripts/enemy.gd")
const Hud := preload("res://scripts/hud.gd")

const AMBIENT_OUT := Color(0.3, 0.32, 0.45)
const AMBIENT_IN := Color(0.08, 0.08, 0.1)

var ambient: CanvasModulate
var level
var player
var _status := false
var _dbg_dark := false
var _dbg_zoom := 0.0
var high_fx := true
var _low_fps_t := 0.0
var _auto_quality := true
var _status_t := 0.0

func _ready() -> void:
	Game.main = self
	Game.enemies = []
	ambient = CanvasModulate.new()
	ambient.color = AMBIENT_OUT
	var zq = JavaScriptBridge.eval("(new URLSearchParams(location.search)).get('zoom')||''", true) if OS.has_feature("web") else ""
	if zq is String and (zq as String).is_valid_float():
		_dbg_zoom = (zq as String).to_float()
	add_child(ambient)
	level = Level.new()
	Game.level = level
	add_child(level)
	var blood := Blood.new()
	Game.blood = blood
	add_child(blood)
	var fx := Node2D.new()
	fx.name = "FX"
	Game.fx_root = fx
	add_child(fx)
	player = Player.new()
	player.position = level.player_spawn
	if _query_has("indoor"):
		player.position = Vector2(150, -10)
	player.autotest = _query_has("autotest")
	_status = _query_has("status")
	_dbg_dark = _query_has("dark")
	add_child(player)
	for sp in level.enemy_spawns:
		var e := Enemy.new()
		e.root_pos = sp
		add_child(e)
		Game.enemies.append(e)
	if _dbg_zoom > 0.0:
		player.cam.zoom = Vector2(_dbg_zoom, _dbg_zoom)
	var hud := Hud.new()
	add_child(hud)
	if _query_has("lowfx"):
		set_high_fx(false)
	if _query_has("highfx"):
		_auto_quality = false

## Quality scaling for weaker phones: LOW turns off shadows on the level lights
## (the gun flashlight keeps its shadows) and the GPU blood mist.
func set_high_fx(on: bool) -> void:
	high_fx = on
	_auto_quality = false if not on else _auto_quality
	for l in get_tree().get_nodes_in_group("shadow_lights"):
		(l as Light2D).shadow_enabled = on
	Game.blood.use_gpu = on

func _process(delta: float) -> void:
	if player == null:
		return
	if _auto_quality and high_fx and Time.get_ticks_msec() > 6000:
		if Engine.get_frames_per_second() < 28:
			_low_fps_t += delta
			if _low_fps_t > 4.0:
				set_high_fx(false)
				print("[quality] low fps -> switched to LOW FX")
		else:
			_low_fps_t = 0.0
	if _status:
		_status_t += delta
		if _status_t > 1.0:
			_status_t = 0.0
			for e in Game.enemies:
				if is_instance_valid(e) and not e.alive:
					print("[ragdoll] ", e.name, " joints=", e.joints.size(), " sep/limit=", e.joint_report(), " hips=", e.parts["Hips"].global_position.round())
			var h = Game.hud
			print("[status] pos=", player.global_position.round(), " aim=", player.aim, " move=", h.move, " firing=", h.firing, " kills=", player.kills, " fps=", Engine.get_frames_per_second(), " bullets=", Game.fx_root.get_child_count(), " phys_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01), " proc_ms=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01), " drops=", Game.blood._count, " decals=", Game.blood._decals.size(), " bodies=", Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS))
	var t: float = level.indoor_amount(player.global_position)
	if _dbg_dark:
		ambient.color = Color(0.02, 0.02, 0.02)
		return
	ambient.color = ambient.color.lerp(AMBIENT_OUT.lerp(AMBIENT_IN, t), clampf(delta * 3.0, 0.0, 1.0))

func on_enemy_killed(_e) -> void:
	if player != null:
		player.kills += 1
		if player.autotest:
			print("[autotest] enemy killed at ", _e.root_pos, " kills=", player.kills, " t=", Time.get_ticks_msec())

func restart() -> void:
	get_tree().reload_current_scene.call_deferred()

func _query_has(flag: String) -> bool:
	if ("--" + flag) in OS.get_cmdline_user_args():
		return true
	if OS.has_feature("web"):
		var q = JavaScriptBridge.eval("window.location.search", true)
		return q is String and (q as String).contains(flag)
	return false
