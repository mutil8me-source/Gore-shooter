class_name Level
extends Node2D
## The house (Rooms): only the room you are in exists. Entering a door frees the
## current room (static geometry, furniture, enemies, loose debris, blood drops)
## and builds the next one, behind a short fade. Cheap state persists per room:
## dead enemies stay dead, broken / carried-off furniture stays gone, blood
## decals stay on the walls. Whatever you carry comes through the door with you.
## Room space = world space: x from the left wall's inner face, floor at y = 0.
## Geometry is a rect list (one StaticBody2D with one shape per rect); the same
## list drives the cheap blood-droplet / intestine collision. Stair flights are
## sloped collision polygons, plus step rects for the blood only.

const PPM := SkeletonDef.PPM
const CLIMB_MAX := 231.0          # px a ledge grab can climb from where the feet stand (3.3 m)
const T := 0.3 * PPM              # wall / slab thickness
const ENTRY := 0.45 * PPM         # spawn distance inside a door
const FADE := 0.22                # s fade out (and again in)
const STAIR_T := 0.25 * PPM       # flight thickness

var rects: Array[Rect2] = []      # current room (world = room space)
var kinds: PackedStringArray = []
var ramps: Array = []             # [Vector2 a, Vector2 b] stair flights (top line)
var hang_points := PackedVector2Array()
var bounds := Rect2()
var room := ""
var dangle: Dangle               # dangling things of the current room
var _up_t := 0.0                  # s the stick has been held up at a back door
var _up_lock := false
var player_spawn := Vector2(2.0 * PPM, -10)
var dead := {}                    # "Room#k" enemy spawn ids that died
var gone := {}                    # "Room#k" furniture ids broken or carried away
var _decals := {}                 # room -> blood decals
var _woods := {}                  # fid -> Wood (current room)
var _geo: Node2D                  # current room's static bodies + drawing
var props: Node2D                 # furniture & debris of the current room
var _lamps: Array = []            # [pos, hanging]
var _fade := 0.0                  # >0 while fading out; then the room swaps
var _pending := []                # [room index, side]
var _cool := 0.0
## Round 8: men chasing the player follow him through a door (room graph: they arrive by the
## same door after the time it would take them to run to it); until he loses them they are
## "away" from their own room.
var away := {}                    # spawn id -> true while following the player
var _followers: Array = []        # [eta s, id, health, helmet]
var _arrive := Vector2.ZERO       # where the player came in (the followers' door)
var _entry := -1                  # door index the player came in by (respawn point)

func _ready() -> void:
	props = Node2D.new()
	props.name = "Props"
	add_child(props)

## Builds room `name`; the player arrives at its door number `door` (-1 = the room's spawn point).
func load_room(name: String, door := -1) -> void:
	_unload()
	room = name
	_entry = door
	var d: Dictionary = Rooms.ROOMS[name]
	var w: float = d.w * PPM
	var h: float = d.h * PPM
	rects.clear()
	kinds.clear()
	ramps.clear()
	hang_points.clear()
	_lamps.clear()
	_r(Rect2(-T, 0, w + 2 * T, T), "floor")
	_r(Rect2(-T, -h - T, w + 2 * T, T), "ceiling")
	for s in [-1, 1]:   # side walls with door openings (one or two per wall) + a stopper beyond each door
		var x := -T if s < 0 else w
		for r in wall_rects(name, s, w, h):
			_r(r, "wall")
		for dy: float in Rooms.wall_doors(name, s):
			_r(Rect2(x - 8.0 if s < 0 else x + T, -(dy + Rooms.DOOR_H) * PPM, 8.0, Rooms.DOOR_H * PPM), "door")
	for s in d.get("s", []):
		_r(Rect2(s[0] * PPM, -s[1] * PPM, s[2] * PPM, s[3] * PPM), "slab")
	for f in d.get("f", []):
		for r in Decor.solid(f):
			_r(r, "fixture")
	_geo = Node2D.new()
	_geo.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var body := StaticBody2D.new()
	body.collision_layer = Game.LAYER_WORLD
	body.collision_mask = 0
	_geo.add_child(body)
	for r in rects:
		var cs := CollisionShape2D.new()
		cs.shape = RectangleShape2D.new()
		cs.shape.size = r.size
		cs.position = r.get_center()
		body.add_child(cs)
	for rp in d.get("ramp", []):
		var a := Vector2(rp[0], -rp[1]) * PPM
		var b := Vector2(rp[2], -rp[3]) * PPM
		ramps.append([a, b])
		var cp := CollisionPolygon2D.new()
		cp.polygon = PackedVector2Array([a, b, b + Vector2(0, STAIR_T), a + Vector2(0, STAIR_T)])
		body.add_child(cp)
		var n := int(absf(b.y - a.y) / (0.18 * PPM))   # blood-only treads
		for k in n:
			var x0 := lerpf(a.x, b.x, float(k) / n)
			var y0 := lerpf(a.y, b.y, float(k + 1) / n)
			rects.append(Rect2(x0, y0, (b.x - a.x) / n, a.y - y0 + STAIR_T * 0.5))
			kinds.append("step")
	for l in d.get("lamps", []):
		var drop: float = l[1]
		var p := Vector2(l[0] * PPM, -h + maxf(drop * PPM, 6.0))
		_lamps.append([p, drop > 0.0])
		if drop > 0.0:
			hang_points.append(p)
	_geo.draw.connect(_draw_room.bind(_geo, d, w, h))
	dangle = Dangle.new()
	dangle.setup(d.get("hang", []), h)
	_geo.add_child(dangle)
	add_child(_geo)
	move_child(_geo, 0)
	# furniture
	var wd: Array = d.get("wd", [])
	for k in wd.size():
		var fid := "%s#%d" % [name, k]
		if gone.has(fid):
			continue
		var f: Array = wd[k]
		var wood := Wood.furniture(f[0], Vector2(f[1] * PPM, -(f[2] if f.size() > 2 else 0.0) * PPM))
		props.add_child(wood)
		_woods[fid] = wood
	# enemies
	var foes: Array = d.get("foes", [])
	if not Game.flag("noenemies") and not Game.main._lab:
		for k in foes.size():
			var id := "%s#%d" % [name, k]
			if dead.has(id) or away.has(id):
				continue
			var fp: Vector2 = Vector2(foes[k] * PPM, 0) if foes[k] is float else Vector2(foes[k][0], -foes[k][1]) * PPM
			Game.main.spawn_enemy(fp + Vector2(0, -10), id)
	Game.blood.restore(_decals.get(name, []))
	bounds = Rect2(-T, -h - T, w + 2 * T, h + 2 * T)
	if door >= 0:
		var dd: Dictionary = Rooms.doors(name)[door]
		var x0: float = dd.x * PPM if dd.side == 0 else (ENTRY if dd.side < 0 else w - ENTRY)
		player_spawn = Vector2(x0, -dd.y * PPM - 4.0)
	elif d.has("qa"):
		player_spawn = Vector2(d.qa.get("spawn", [1.0, 0.0])[0] * PPM, -4.0)
	else:
		player_spawn = Vector2(ENTRY, -4.0)
	_arrive = player_spawn
	_cool = 0.5
	if Game.player:
		apply_camera(Game.player.cam)
	if OS.is_debug_build() and (Game.main._status or Game.arg("qa") != ""):
		print("[room] ", name, " ", d.w, "x", d.h, " m foes=", Game.enemies.size(), " furniture=", _woods.size())

func _r(r: Rect2, kind: String) -> void:
	rects.append(r)
	kinds.append(kind)

## Frees the current room. Carried bodies are kept (the caller moves them).
func _unload() -> void:
	if room == "":
		return
	for fid in _woods:
		var wood: Variant = _woods[fid]   # may be freed (broken)
		if not is_instance_valid(wood) or wood._broken or wood.is_queued_for_deletion() or _carried(wood):
			gone[fid] = true
	_woods.clear()
	_decals[room] = Game.blood.take_decals()
	Game.blood.clear()
	Game.gore.clear()
	var keep := _carried_set()
	for c in props.get_children():
		if not keep.has(c):
			c.queue_free()
	for c in Game.fx_root.get_children():
		if not keep.has(c) and not c.is_in_group("persist"):
			c.queue_free()
	for e in Game.enemies.duplicate():
		if keep.has(e):
			continue
		Game.enemies.erase(e)
		e.queue_free()
	if _geo:
		_geo.queue_free()
		_geo = null

func _carried(n: Node) -> bool:
	return _carried_set().has(n)

## Nodes that travel with the player: carried bodies (and their Enemy).
func _carried_set() -> Dictionary:
	var out := {}
	var g: Grab = Game.player.grab if Game.player else null
	if g and g.mode != Grab.NONE:
		for b in g.bodies:
			if is_instance_valid(b):
				out[b] = true
				if b is BodyPart:
					out[(b as BodyPart).enemy] = true
	return out

## Camera limits = the room; a room smaller than the view is centred in it.
func apply_camera(cam: Camera2D) -> void:
	var view := get_viewport().get_visible_rect().size / cam.zoom
	var r := bounds
	if r.size.x < view.x:
		r = r.grow_individual((view.x - r.size.x) * 0.5, 0, (view.x - r.size.x) * 0.5, 0)
	if r.size.y < view.y:
		r = r.grow_individual(0, (view.y - r.size.y) * 0.5, 0, (view.y - r.size.y) * 0.5)
	cam.limit_left = int(r.position.x)
	cam.limit_right = int(r.end.x)
	cam.limit_top = int(r.position.y)
	cam.limit_bottom = int(r.end.y)
	cam.reset_smoothing()

## Door check (player script calls this each physics frame): walking into a door
## starts the fade; at black the rooms swap and the carried bodies come along.
func check_doors(pl: Player, delta: float) -> void:
	_cool -= delta
	for f in _followers:   # pursuers coming through the door
		f[0] -= delta
		if f[0] <= 0.0 and _fade <= 0.0:
			var e := Game.main.spawn_enemy(_arrive + Vector2(0, -6), f[1])
			e.health = f[2]
			e.helmet = f[3]
			e.brain.pursue(pl.global_position)
			_followers.erase(f)
			break
	if _fade > 0.0:
		_fade -= delta
		if _fade <= 0.0:
			_swap(pl)
		return
	if _cool > 0.0:
		return
	var w := bounds.end.x - T
	var ds := Rooms.doors(room)
	if not pl.wants_up():
		_up_lock = false   # (arriving through a back door with the stick still up does not go straight back)
	_up_t = _up_t + delta if pl.wants_up() and not _up_lock else 0.0
	for i in ds.size():
		var dd: Dictionary = ds[i]
		if absf(pl.position.y + dd.y * PPM) > 40.0:
			continue
		var go := false
		if dd.side == 0:   # back door: stand in front of it, push the stick up
			go = absf(pl.position.x - dd.x * PPM) < 0.4 * PPM and _up_t > 0.2 and pl.is_on_floor()
		else:
			go = pl.position.x < 2.0 if dd.side < 0 else pl.position.x > w - 2.0
		if go:
			var old := _followers.duplicate()   # (still on their way: they keep coming)
			_followers.clear()
			for f in old:
				f[0] += 1.5
				_followers.append(f)
			for e in Game.enemies:
				if e.alive and e.brain and e.spawn_id != "":
					if e.brain.hunting():
						away[e.spawn_id] = true
						_followers.append([0.6 + e.root_pos.distance_to(pl.position) / Enemy.RUN_SPEED, e.spawn_id, e.health, e.helmet])
					else:
						away.erase(e.spawn_id)   # (lost him: back to his own room)
			_pending = [dd.to, dd.k]
			_fade = FADE
			_up_t = 0.0
			Game.hud.fade(FADE)
			return

## Back door the player stands at (index) or -1: the HUD shows an "up" hint.
func back_door_at(p: Vector2) -> int:
	var ds := Rooms.doors(room)
	for i in ds.size():
		if ds[i].side == 0 and absf(p.x - ds[i].x * PPM) < 0.4 * PPM and absf(p.y + ds[i].y * PPM) < 40.0:
			return i
	return -1

## Wall rects of side s (-1 / +1) with the door openings cut out.
static func wall_rects(name: String, s: int, w: float, h: float) -> Array[Rect2]:
	var x := -T if s < 0 else w
	var out: Array[Rect2] = []
	var y0 := -h   # top of the next wall piece
	var ys := Rooms.wall_doors(name, s)
	ys.sort()
	ys.reverse()   # highest door first
	for dy: float in ys:
		var top := -(dy + Rooms.DOOR_H) * PPM
		if top > y0:
			out.append(Rect2(x, y0, T, top - y0))
		y0 = -dy * PPM
	if y0 < 0.0:
		out.append(Rect2(x, y0, T, -y0))
	return out

func _swap(pl: Player) -> void:
	var before := pl.position
	var keep := _carried_set()
	_up_lock = true
	pl.grab.moved(Vector2.ZERO)   # held kinematic body dynamic for this step (no teleport velocity)
	load_room(_pending[0], _pending[1])
	var shift := player_spawn - before
	pl.position = player_spawn
	pl.velocity.x *= 0.5
	for n in keep:
		if n is RigidBody2D:
			var b := n as RigidBody2D
			b.global_position += shift
			if b is BodyPart:
				b.set_meta("moved", true)
	for n in keep:   # rest of a carried corpse that is not in the carried group: left behind (hidden)
		if n is Enemy:
			for p in (n as Enemy)._all_parts():
				if is_instance_valid(p) and not keep.has(p):
					p.freeze = true
					p.visible = false
					p.collision_layer = 0
					p.collision_mask = 0
					p.global_position = Vector2(-1e5, 1e5)
			(n as Enemy).root_pos += shift
	pl.grab.moved(shift)   # (anchor)
	pl.cam.reset_smoothing()
	pl._event("room %s" % room)

## Player respawn: the room he is in is rebuilt (its men reset, the dead stay dead) and he comes
## back in by the door he entered it by; pursuers go home.
func respawn(pl: Player) -> void:
	_followers.clear()
	away.clear()
	Game.hud.fade(FADE)
	load_room(room, _entry)
	pl.position = player_spawn
	pl.cam.reset_smoothing()

## Records a death for persistence.
func on_enemy_killed(e: Enemy) -> void:
	if e.spawn_id != "":
		dead[e.spawn_id] = true

func _draw_room(ci: CanvasItem, d: Dictionary, w: float, h: float) -> void:
	var th: Array = Rooms.THEMES[d.t]
	var wall_tex := Tex.get_tex(th[0])
	var floor_tex := Tex.get_tex(th[2])
	var inner := Rect2(0, -h, w, h)
	var s := 2.0 if th[0] == "brick" else 1.0
	ci.draw_texture_rect_region(wall_tex, inner, Rect2(inner.position * s, inner.size * s), (th[1] as Color) * 0.82)
	if d.t in ["living", "blue", "green", "plaster", "lobby", "stair"]:   # dado: panelled lower wall + rail
		ci.draw_rect(Rect2(0, -0.9 * PPM, w, 0.9 * PPM), (th[1] as Color).darkened(0.35))
		var x := 0.6 * PPM
		while x < w - 0.4 * PPM:
			ci.draw_rect(Rect2(x - 0.25 * PPM, -0.75 * PPM, 0.5 * PPM, 0.55 * PPM), Color(0, 0, 0, 0.1), false, 1.5)
			x += 0.8 * PPM
		ci.draw_rect(Rect2(0, -0.92 * PPM, w, 4), Color(0.95, 0.92, 0.85, 0.7))
	ci.draw_rect(Rect2(0, -0.12 * PPM, w, 0.12 * PPM), (th[3] as Color).darkened(0.55))   # skirting board
	ci.draw_rect(Rect2(0, -h, w, 0.08 * PPM), Color(0.95, 0.94, 0.9, 0.5))             # cornice
	for dd in Rooms.doors(room):   # door frames (side doors: leaf swung open against the wall; back doors: a dark doorway)
		var y1: float = -dd.y * PPM
		var y0 := y1 - Rooms.DOOR_H * PPM
		if dd.side == 0:
			var bx: float = dd.x * PPM
			var hw := 0.45 * PPM
			ci.draw_rect(Rect2(bx - hw - 5, y0 - 6, 2 * hw + 10, y1 - y0 + 6), Color(0.85, 0.82, 0.75))
			ci.draw_rect(Rect2(bx - hw, y0, 2 * hw, y1 - y0), Color(0.06, 0.05, 0.06))
			ci.draw_rect(Rect2(bx - hw + 4, y0 + 4, hw * 0.7, y1 - y0 - 4), Color(0.45, 0.3, 0.18))   # leaf ajar
			ci.draw_circle(Vector2(bx - hw + 4 + hw * 0.6, y0 + (y1 - y0) * 0.55), 2.0, Color(0.85, 0.75, 0.3))
			continue
		var x := 0.0 if dd.side < 0 else w
		ci.draw_rect(Rect2(x - T if dd.side < 0 else x, y0, T, y1 - y0), Color(0.04, 0.04, 0.05))
		ci.draw_rect(Rect2(x - 4 if dd.side < 0 else x - 2, y0 - 6, 6, y1 - y0 + 6), Color(0.85, 0.82, 0.75))
		var lx := x + (6.0 if dd.side < 0 else -0.62 * PPM)
		ci.draw_rect(Rect2(lx, y0 + 3, 0.56 * PPM, y1 - y0 - 3), Color(0.5, 0.33, 0.2))
		ci.draw_rect(Rect2(lx + 5, y0 + 10, 0.56 * PPM - 10, (y1 - y0) * 0.4), Color(0.44, 0.29, 0.17))
		ci.draw_circle(Vector2(lx + (0.48 * PPM if dd.side < 0 else 0.08 * PPM), y0 + (y1 - y0) * 0.55), 2.5, Color(0.85, 0.75, 0.3))
	for f in d.get("f", []):   # background fixtures (and low seats) first
		if _behind(f):
			Decor.draw(ci, f)
	for l in _lamps:
		var p: Vector2 = l[0]
		if l[1]:
			ci.draw_line(p + Vector2(0, -4), Vector2(p.x, -h), Color(0.15, 0.15, 0.15), 2.0)
			if d.t == "lobby":   # chandelier
				for k in 5:
					ci.draw_line(p, p + Vector2((k - 2) * 12, 8 - absf(k - 2) * 3), Color(0.8, 0.7, 0.3), 2.0)
					ci.draw_circle(p + Vector2((k - 2) * 12, 6 - absf(k - 2) * 3), 3.0, Color(1, 0.95, 0.75))
		ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-12, -6), p + Vector2(12, -6), p + Vector2(7, 2), p + Vector2(-7, 2)]),
			Color(0.95, 0.92, 0.8) if not l[1] else Color(0.4, 0.4, 0.38))
	for i in rects.size():
		var r := rects[i]
		var k := kinds[i]
		if k in ["step", "fixture", "door"]:
			continue
		var tex := floor_tex if k in ["floor", "slab"] else wall_tex
		var tint: Color = th[3] if k in ["floor", "slab"] else (th[1] as Color).darkened(0.25)
		ci.draw_texture_rect_region(tex, r, Rect2(r.position, r.size), tint)
		ci.draw_rect(Rect2(r.position, Vector2(r.size.x, minf(3.0, r.size.y))), Color(1, 1, 1, 0.15))
		ci.draw_rect(r, Color(0, 0, 0, 0.35), false, 1.5)
	for rp in ramps:   # stair flight: stringer + treads
		var a: Vector2 = rp[0]
		var b: Vector2 = rp[1]
		ci.draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(0, STAIR_T), a + Vector2(0, STAIR_T)]), Color(0.42, 0.3, 0.2))
		var n := int(absf(b.y - a.y) / (0.18 * PPM))
		for k in n:
			var p0 := a.lerp(b, float(k) / n)
			var p1 := a.lerp(b, float(k + 1) / n)
			ci.draw_colored_polygon(PackedVector2Array([p0, Vector2(p0.x, p1.y), p1]), Color(0.55, 0.4, 0.26))
		for k in 7:   # banister
			var p := a.lerp(b, (k + 0.5) / 7.0)
			ci.draw_line(p, p + Vector2(0, -0.9 * PPM), Color(0.3, 0.2, 0.12), 2.0)
		ci.draw_line(a + Vector2(0, -0.9 * PPM), b + Vector2(0, -0.9 * PPM), Color(0.35, 0.22, 0.12), 4.0)
	for f in d.get("f", []):
		if not _behind(f):
			Decor.draw(ci, f)

static func _behind(f: Array) -> bool:
	return Decor.KINDS[f[0]][3] <= 0.0 or f[0] in ["sofa", "armchair", "treadmill"]

## Every room's size (metres) and its doors.
static func house_report() -> Array:
	var out := []
	for n in Rooms.ROOMS:
		var d: Dictionary = Rooms.ROOMS[n]
		out.append([n, d.w, d.h, Rooms.doors(n).map(func(dd): return "%s>%s" % ["LBR"[dd.side + 1], dd.to])])
	return out

## QA: JSON of every room for qa/passable.py.
static func dump() -> String:
	var out := {"climb": CLIMB_MAX, "ppm": PPM, "t": T, "door_h": Rooms.DOOR_H * PPM, "rooms": []}
	for n in Rooms.ROOMS:
		var d: Dictionary = Rooms.ROOMS[n]
		var rs := []
		var w: float = d.w * PPM
		var h: float = d.h * PPM
		rs.append([-T, 0, w + 2 * T, T, "floor"])
		rs.append([-T, -h - T, w + 2 * T, T, "ceiling"])
		var doors := []
		for s in [-1, 1]:
			for r in wall_rects(n, s, w, h):
				rs.append([r.position.x, r.position.y, r.size.x, r.size.y, "wall"])
		for dd in Rooms.doors(n):
			doors.append([dd.side, dd.x * PPM if dd.side == 0 else (0.0 if dd.side < 0 else w), -dd.y * PPM, dd.to, dd.k])
		for s in d.get("s", []):
			rs.append([s[0] * PPM, -s[1] * PPM, s[2] * PPM, s[3] * PPM, "slab"])
		for f in d.get("f", []):
			for r in Decor.solid(f):
				rs.append([r.position.x, r.position.y, r.size.x, r.size.y, "fixture"])
		var rps := []
		for rp in d.get("ramp", []):
			rps.append([rp[0] * PPM, -rp[1] * PPM, rp[2] * PPM, -rp[3] * PPM])
		var foes := []
		for f in d.get("foes", []):
			foes.append([f * PPM, 0.0] if f is float else [f[0] * PPM, -f[1] * PPM])
		out.rooms.append({"name": n, "w": d.w, "h": d.h, "rects": rs, "ramps": rps, "doors": doors, "foes": foes,
			"furniture": d.get("wd", []).size()})
	return JSON.stringify(out)
