class_name Main
extends Node2D
## Scene root: assembles level, lighting ambience, blood system, player,
## enemies and HUD. Restart reloads the scene.

const AMBIENT_OUT := Color(0.3, 0.32, 0.45)
const AMBIENT_IN := Color(0.08, 0.08, 0.1)
## QA lab scenes (?lab=name): one stationary enemy, the player fires `shots` at a
## point of a segment (local, H units); outcome dice can be forced via flags.
const LAB := {
	"controls": [-1, Vector2.ZERO, {}, 0],
	"one": [-1, Vector2.ZERO, {}, 0],
	"tnt": [SkeletonDef.SPINE, Vector2(0.0, -0.05), {"channel": "0", "spill": "0", "lat": "0.6"}, 1],
	"channel": [SkeletonDef.SPINE, Vector2(0.0, -0.05), {"channel": "1", "spill": "0", "lat": "0.6"}, 1],
	"bone": [SkeletonDef.R_SHIN, Vector2(0.0, 0.12), {"channel": "0", "shatter": "0", "lat": "0"}, 1],
	"shatter": [SkeletonDef.R_THIGH, Vector2(0.0, 0.14), {"channel": "0", "shatter": "1", "lat": "0"}, 1],
	"sever": [SkeletonDef.R_FORE, Vector2(0.0, 0.07), {"channel": "1", "shatter": "0", "lat": "0"}, 1],
	"entrails": [SkeletonDef.SPINE, Vector2(0.02, -0.035), {"channel": "1", "spill": "1", "lat": "0.5"}, 2],
	"brain": [SkeletonDef.HEAD, Vector2(0.0, -0.1), {"channel": "0", "shatter": "0", "lat": "0.5"}, 1],
	"heart": [SkeletonDef.CHEST, Vector2(0.03, -0.06), {"channel": "0", "shatter": "0", "lat": "0.3"}, 1],
	"helmet": [SkeletonDef.HEAD, Vector2(0.0, -0.135), {"helmet": "1", "pierce": "0", "knock": "1", "lat": "0"}, 1],
	"pierce": [SkeletonDef.HEAD, Vector2(0.0, -0.135), {"helmet": "1", "pierce": "1", "knock": "0", "channel": "0", "lat": "0"}, 1],
}

var ambient := CanvasModulate.new()
var level := Level.new()
var player := Player.new()
var high_fx := true
var _auto_quality := not Game.flag("highfx")
var _status := Game.flag("status")
var _dark := Game.flag("dark")
var _low_fps_t := 0.0
var _status_t := 0.0
var _lab: Array = LAB.get(Game.arg("lab"), [])
var _lab_t := 0.0
var _lab_shots := 0

func _ready() -> void:
	Game.main = self
	if Game.flag("dumplevel"):   # QA: geometry for qa/passable.py
		print(level.dump())
		get_tree().quit()
		return
	Game.enemies.clear()
	ambient.color = AMBIENT_OUT
	add_child(ambient)
	Game.level = level
	add_child(level)
	Game.blood = Blood.new()
	add_child(Game.blood)
	add_child(Gore.new())
	Game.fx_root = Node2D.new()
	Game.fx_root.name = "FX"
	add_child(Game.fx_root)
	player.position = Vector2(150, -10) if Game.flag("indoor") else level.player_spawn
	if Game.arg("at") != "":   # QA: start at x,y
		var at := Game.arg("at").split(",")
		player.position = Vector2(at[0].to_float(), at[1].to_float())
	player.autotest = Game.flag("autotest")
	add_child(player)
	var spawns := level.enemy_spawns
	if _lab:
		for k in _lab[2]:
			if Game.arg(k) == "":
				Game._args[k] = _lab[2][k]
		spawns = [player.position + Vector2(230, 0)]
	for i in Game.arg("bench").to_int():   # perf/memory bench: extra idle enemies
		spawns.append(level.enemy_spawns[0] + Vector2(60 * i, 0))
	if Game.flag("noenemies"):
		spawns = []
	for sp in spawns:
		var e := Enemy.new()
		e.root_pos = sp
		e.ai = _lab.is_empty()
		add_child(e)
		Game.enemies.append(e)
	var zoom := Game.arg("zoom").to_float()
	if zoom > 0.0:
		player.cam.zoom = Vector2(zoom, zoom)
	add_child(Hud.new())
	if Game.arg("qa") != "":
		add_child(QaDriver.new())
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

func _physics_process(delta: float) -> void:
	if _lab.is_empty() or _lab[0] < 0:
		return
	_lab_t += delta
	var e := Game.enemies[0]
	player.cam_focus = e.parts[SkeletonDef.SPINE].global_position - player.global_position - player.cam.position
	if _lab_shots < _lab[3] and _lab_t > 1.0 + 0.6 * _lab_shots:
		var part := e.parts[_lab[0]]
		var tgt := part.seg_global((_lab[1] as Vector2) * SkeletonDef.H)
		player.aim = (tgt - player.muzzle_pos).normalized()
		player.facing = signf(player.aim.x)
		var b := Bullet.new()
		b.velocity = player.aim * Bullet.SPEED
		b.position = player.muzzle_pos
		b.exclude.append(player.get_rid())
		for p in e.parts:   # the lab shot only meets the chosen segment
			if p != part:
				b.exclude.append(p.get_rid())
		Game.fx_root.add_child(b)
		if _lab_shots == 0:
			print("[qa] lab start")
		_lab_shots += 1
		if Game.arg("slowmo") != "":   # QA photos: slow motion after the shot
			Engine.time_scale = Game.arg("slowmo").to_float()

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
		" grab=", h.grab, " state=", Player.STATE_NAMES[player.state], " kills=", player.kills, " fps=", Engine.get_frames_per_second(), " bullets=", Game.fx_root.get_child_count(),
		" phys_ms=", snappedf(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.01),
		" proc_ms=", snappedf(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, 0.01),
		" drops=", Game.blood.drop_count, " decals=", Game.blood.decal_count(), " bodies=", Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		" mem_kb=", roundi(Performance.get_monitor(Performance.MEMORY_STATIC) / 1024.0), " objs=", Performance.get_monitor(Performance.OBJECT_COUNT))

func on_enemy_killed(e: Enemy) -> void:
	player.kills += 1
	if player.autotest:
		print("[autotest] enemy killed at ", e.root_pos, " kills=", player.kills, " t=", Time.get_ticks_msec())

func restart() -> void:
	get_tree().reload_current_scene.call_deferred()
