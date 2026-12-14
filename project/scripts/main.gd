class_name Main
extends Node2D
## Scene root: assembles the house (Level loads one room at a time), blood
## system, player, enemies and HUD. Restart reloads the scene.
## QA: --room=Name starts in that room, --at=x,y places the player.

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

var level := Level.new()
var player := Player.new()
var _status := Game.flag("status")
var _status_t := 0.0
var _lab: Array = LAB.get(Game.arg("lab"), [])
var _lab_t := 0.0
var _lab_shots := 0

func _ready() -> void:
	Game.main = self
	Game.player = player
	if Game.flag("dumplevel"):   # QA: geometry for qa/passable.py
		print(Level.dump())
		get_tree().quit()
		return
	if Game.flag("house"):   # room list with sizes and offsets (m)
		for r in Level.house_report():
			print("[house] ", r)
		get_tree().quit()
		return
	Game.enemies.clear()
	EnemyAI.enabled = (Game.arg("qa") == "" or Game.arg("qa").begins_with("ai")) and not Game.flag("legacyai") and not Game.flag("controls")   # (other QA scenarios and the touch-control checks: the old walk-up men)
	Pose.stride(1.0)   # (builds the gait stride table once, at load)
	Game.level = level
	add_child(level)
	Game.blood = Blood.new()
	add_child(Game.blood)
	add_child(Gore.new())
	Game.fx_root = Node2D.new()
	Game.fx_root.name = "FX"
	add_child(Game.fx_root)
	add_child(Hud.new())
	if _lab:
		for k in _lab[2]:
			if Game.arg(k) == "":
				Game.set_arg(k, _lab[2][k])
	var start := Game.arg("room") if Game.arg("room") != "" and not _lab else "Lobby"
	level.load_room(start)
	player.position = level.player_spawn
	if _lab:
		player.position = Vector2(Rooms.ROOMS["Lobby"].qa.lab[0] * SkeletonDef.PPM, -10)
	if Game.arg("at") != "":   # QA: start at x,y
		var at := Game.arg("at").split(",")
		player.position = Vector2(at[0].to_float(), at[1].to_float())
	player.autotest = Game.flag("autotest")
	add_child(player)
	if _lab:
		spawn_enemy(player.position + Vector2(230, 0), "")
	for i in Game.arg("bench").to_int():   # perf/memory bench: extra idle enemies
		spawn_enemy(player.position + Vector2(300 + 60 * i, 0), "")
	var zoom := Game.arg("zoom").to_float()
	if zoom > 0.0:
		player.cam.zoom = Vector2(zoom, zoom)
	level.apply_camera(player.cam)
	if Game.arg("qa") != "":
		add_child(QaDriver.new())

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
	if _status:
		_status_t += delta
		if _status_t > 1.0:
			_status_t = 0.0
			_print_status()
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

func spawn_enemy(at: Vector2, id: String) -> Enemy:
	var e := Enemy.new()
	e.root_pos = at
	e.spawn_id = id
	e.ai = _lab.is_empty()
	add_child(e)
	Game.enemies.append(e)
	return e

func on_enemy_killed(e: Enemy) -> void:
	player.kills += 1
	level.on_enemy_killed(e)
	if player.autotest:
		print("[autotest] enemy killed at ", e.root_pos, " kills=", player.kills, " t=", Time.get_ticks_msec())

func restart() -> void:
	get_tree().reload_current_scene.call_deferred()
