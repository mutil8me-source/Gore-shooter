class_name Main
extends Node2D
## Scene root: assembles level, lighting ambience, blood system, player,
## enemies and HUD. Restart reloads the scene.

const AMBIENT_OUT := Color(0.3, 0.32, 0.45)
const AMBIENT_IN := Color(0.08, 0.08, 0.1)

var ambient := CanvasModulate.new()
var level := Level.new()
var player := Player.new()
var high_fx := true
var _auto_quality := not Game.flag("highfx")
var _status := Game.flag("status")
var _dark := Game.flag("dark")
var _low_fps_t := 0.0
var _status_t := 0.0

func _ready() -> void:
	Game.main = self
	Game.enemies.clear()
	ambient.color = AMBIENT_OUT
	add_child(ambient)
	Game.level = level
	add_child(level)
	Game.blood = Blood.new()
	add_child(Game.blood)
	Game.fx_root = Node2D.new()
	Game.fx_root.name = "FX"
	add_child(Game.fx_root)
	player.position = Vector2(150, -10) if Game.flag("indoor") else level.player_spawn
	player.autotest = Game.flag("autotest")
	add_child(player)
	for sp in level.enemy_spawns:
		var e := Enemy.new()
		e.root_pos = sp
		add_child(e)
		Game.enemies.append(e)
	var zoom := Game.arg("zoom").to_float()
	if zoom > 0.0:
		player.cam.zoom = Vector2(zoom, zoom)
	add_child(Hud.new())
	if Game.flag("lowfx"):
		set_high_fx(false)

## Quality scaling for weaker phones: LOW turns off shadows on the level lights
## (the gun flashlight keeps its shadows) and the GPU blood mist.
func set_high_fx(on: bool) -> void:
	high_fx = on
	_auto_quality = _auto_quality and on
	for l in get_tree().get_nodes_in_group("shadow_lights"):
		(l as Light2D).shadow_enabled = on
	Game.blood.use_gpu = on

func _process(delta: float) -> void:
	if _auto_quality and high_fx and Time.get_ticks_msec() > 6000:
		_low_fps_t = _low_fps_t + delta if Engine.get_frames_per_second() < 28 else 0.0
		if _low_fps_t > 4.0:
			set_high_fx(false)
			print("[quality] low fps -> switched to LOW FX")
	if _status:
		_status_t += delta
		if _status_t > 1.0:
			_status_t = 0.0
			_print_status()
	if _dark:
		ambient.color = Color(0.02, 0.02, 0.02)
	else:
		ambient.color = ambient.color.lerp(AMBIENT_OUT.lerp(AMBIENT_IN, level.indoor_amount(player.global_position)), clampf(delta * 3.0, 0.0, 1.0))

func _print_status() -> void:
	for e in Game.enemies:
		if not e.alive:
			print("[ragdoll] ", e.name, " joints=", e.joints.size(), " sep/limit=", e.joint_report(), " hips=", e.parts[0].global_position.round())
	var h := Game.hud
	print("[status] pos=", player.global_position.round(), " aim=", player.aim, " move=", h.move, " firing=", h.firing,
		" kills=", player.kills, " fps=", Engine.get_frames_per_second(), " bullets=", Game.fx_root.get_child_count(),
		" phys_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
		" proc_ms=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		" drops=", Game.blood.drop_count, " decals=", Game.blood.decal_count(), " bodies=", Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS))

func on_enemy_killed(e: Enemy) -> void:
	player.kills += 1
	if player.autotest:
		print("[autotest] enemy killed at ", e.root_pos, " kills=", player.kills, " t=", Time.get_ticks_msec())

func restart() -> void:
	get_tree().reload_current_scene.call_deferred()
