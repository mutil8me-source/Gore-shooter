class_name EnemyAI
extends RefCounted
## Round 8 enemy brain: a cheap state machine, thinking at THINK Hz (staggered per man), driving
## the Enemy body through intents. Perception: a vision cone with a line-of-sight ray (range cut by
## the player's cover exposure), hearing gunshots (noise), and knowing where a hit came from.
## States: PATROL (pace about the post), INVESTIGATE (go to a noise / last sighting, look around),
## CHASE (run to where he was seen), FIGHT (close in; punch / kick / grab-throw / swing the weapon),
## SHOOT (keep a weapon's range, aim, fire in bursts after a reaction delay), COVER (wounded or
## reloading: crouch behind the nearest furniture / fixture between them, peek and fire), FLEE
## (badly hurt: run off, cower; cornered he fights), PICKUP (unarmed: fetch a dropped weapon).
## Navigation inside a room: platforms (floor, balconies, landings), stair flights (ramps), ledges
## to climb (up to Level.CLIMB_MAX), drops; across rooms Level moves pursuers through the door the
## player took (room graph: same door, after the time to run to it).

enum { PATROL, INVESTIGATE, CHASE, FIGHT, SHOOT, COVER, FLEE, PICKUP }
const NAMES := ["PATROL", "INVESTIGATE", "CHASE", "FIGHT", "SHOOT", "COVER", "FLEE", "PICKUP"]
const H := SkeletonDef.H
const PPM := SkeletonDef.PPM
const THINK := 0.1                    # s between decisions (10 Hz)
const VIEW := 12.0 * PPM              # px sight range (fully exposed target)
const FOV := 0.42                     # cos of the half-angle of the vision cone (~65 deg)
const HEAR := 16.0 * PPM
const REACT := 0.55                   # s from first sight to the first shot
const LOSE := 7.0                     # s without seeing him before a chase becomes a search
const RANGE := {"gun": Vector2(2.5, 8.0), "bow": Vector2(4.0, 10.0)}   # m, preferred distance band
const FLEE_HP := 26.0

static var enabled := true            # (QA runs that test other things use the old walk-up enemy)
static var noise_pos := Vector2.INF
static var noise_ms := -100000

static func noise(p: Vector2) -> void:
	noise_pos = p
	noise_ms = Time.get_ticks_msec()

var e: Enemy
var state := PATROL
var st := 0.0                         # s in this state
var seen := false
var seen_t := 99.0                    # s since last seen
var last := Vector2.INF               # where he was last seen (feet)
var heard := Vector2.INF
var states := {}                      # QA: states visited
var _t := randf() * THINK
var _home := 0.0
var _pat := 1.0
var _wait := 0.0
var _react := REACT
var _burst := 0
var _rest := 0.0
var _cd := 0.0                        # melee cooldown
var _cover := Vector2.INF             # spot behind cover
var _peek := 0.0
var _fled := false
var _hurt := false
var _look_t := 0.0
var _q := PhysicsRayQueryParameters2D.new()

func _init(en: Enemy) -> void:
	e = en
	_home = en.root_pos.x
	_q.collision_mask = Game.LAYER_WORLD

func step(delta: float) -> void:
	st += delta
	seen_t += delta
	_cd -= delta
	_rest -= delta
	_t -= delta
	if _t > 0.0:
		return
	_t += THINK
	_perceive()
	_decide()

## Chasing / fighting him (Level: follows him through doors).
func hunting() -> bool:
	return state in [CHASE, FIGHT, SHOOT, COVER] and seen_t < LOSE

func engaged() -> bool:
	return state in [CHASE, FIGHT, SHOOT, COVER, FLEE]

## Came through a door after him.
func pursue(at: Vector2) -> void:
	last = at
	seen_t = 0.5
	_go(CHASE)

## Hit: he knows roughly where it came from.
func hurt() -> void:
	_hurt = true

func _go(s: int) -> void:
	if s != state:
		state = s
		st = 0.0
		states[NAMES[s]] = true
		if s == SHOOT or s == COVER:
			_burst = 0
		if OS.is_debug_build() and Game.arg("qa") != "":
			print("[ai] ", e.name, " -> ", NAMES[s], " hp=", roundi(e.health))

func _perceive() -> void:
	var pl := Game.player
	seen = false
	if pl == null or pl.dead_t >= 0.0:
		return
	var eye := e.root_pos + Vector2(0.0, -0.9 * H + 0.25 * H * e._crouch_w)
	var tgt := pl.global_position + Vector2(0.0, -0.62 * H + 0.2 * H * pl.crouch_w)
	var d := tgt - eye
	var dist := d.length()
	var alert := engaged()
	var rng := VIEW * (0.35 + 0.65 * pl.exposure) * (1.4 if alert else 1.0)
	if dist < rng and (dist < 1.0 * PPM or Vector2(e.facing, 0.0).dot(d / dist) > (-0.2 if alert else FOV)):
		_q.from = eye
		_q.to = tgt
		if e.get_world_2d().direct_space_state.intersect_ray(_q).is_empty():
			seen = true
	if _hurt:   # a hit: turn to where it came from
		_hurt = false
		seen = seen or dist < 14.0 * PPM
	if seen:
		last = pl.global_position
		seen_t = 0.0
	if Time.get_ticks_msec() - noise_ms < 250 and noise_pos.distance_to(e.root_pos) < HEAR and noise_pos.distance_to(e.muzzle_pos()) > 20.0:
		heard = noise_pos   # (where the shooter stands: the floor under the shot)
		_q.from = noise_pos
		_q.to = noise_pos + Vector2(0.0, 3.0 * PPM)
		var g := e.get_world_2d().direct_space_state.intersect_ray(_q)
		if not g.is_empty():
			heard = g["position"]

func _decide() -> void:
	e.mv = 0.0
	e.running = false
	e.crouching = false
	e.face = 0.0
	e.fire_on = false
	e.drop_ok = false
	var pl := Game.player
	if pl == null or pl.dead_t >= 0.0:
		e.look = Vector2.INF
		_patrol()
		return
	var kind := e.weapon_kind()
	var ranged := kind == "gun" or kind == "bow"
	var d := pl.global_position - e.root_pos
	var dist := d.length()
	if e.health < FLEE_HP and not _fled and seen_t < 2.0:
		_fled = true
		_go(FLEE)
	if state == FLEE:
		if st < 6.0 and not (dist < 1.2 * PPM and st > 1.0):
			_flee(d)
			return
		_go(CHASE)
	if seen_t < 0.35:
		if not ranged and kind == "" and state != FIGHT:
			var pk := _pickup_near(5.0 * PPM)
			if pk and dist > 3.0 * PPM:
				_go(PICKUP)
				_fetch(pk)
				return
		if ranged:
			var want_cover := e.health < 65.0 or (e.arms.reload_t > 0.0) or (state == COVER and st < 6.0)
			if want_cover and dist > 2.0 * PPM:
				if state != COVER:
					_cover = _find_cover(pl)
				if _cover.is_finite():
					_go(COVER)
					_take_cover(pl, d)
					return
			_go(SHOOT)
			_shoot(pl, d, kind)
		else:
			_go(FIGHT)
			_fight(pl, d)
		return
	_react = REACT
	if seen_t < LOSE and last.is_finite():
		if state in [FIGHT, SHOOT, COVER, PATROL, INVESTIGATE]:
			_go(CHASE)
		if e.root_pos.distance_to(last) < 30.0 or (e.stuck and st > 2.0):
			heard = last
			last = Vector2.INF
			_go(INVESTIGATE)
		else:
			e.look = last + Vector2(0, -0.6 * H)
			_nav(last, true)
			return
	if heard.is_finite():
		if state != INVESTIGATE:
			_go(INVESTIGATE)
		_investigate()
		return
	if state == PICKUP:
		var pk := _pickup_near(6.0 * PPM)
		if pk and e.arms == null:
			_fetch(pk)
			return
	_go(PATROL)
	_patrol()

func _patrol() -> void:
	e.look = Vector2.INF
	if _wait > 0.0:
		_wait -= THINK
		return
	var to := _home + _pat * 1.6 * PPM
	if absf(to - e.root_pos.x) < 10.0 or e.stuck:
		_pat = -_pat
		_wait = randf_range(1.0, 2.5)
		return
	e.mv = 0.45 * signf(to - e.root_pos.x)

func _investigate() -> void:
	e.look = heard + Vector2(0, -0.6 * H)
	if e.root_pos.distance_to(heard) > 25.0 and st < 6.0 and not e.stuck:
		_nav(heard, false)
		_look_t = 0.0
		return
	_look_t += THINK   # looks round, then gives up
	e.face = 1.0 if fmod(_look_t, 2.4) < 1.2 else -1.0
	if _look_t > 3.6:
		heard = Vector2.INF
		_home = e.root_pos.x

## Close in and hit: punches and kicks (unarmed), the weapon (melee), a grab and throw now and then.
func _fight(pl: Player, d: Vector2) -> void:
	e.look = pl.global_position + Vector2(0, -0.6 * H)
	var kind := e.weapon_kind()
	var reach: float = (float(Weapons.W[e.wpn]["reach"]) + 0.35) * H if kind == "melee" else 0.62 * H
	if absf(d.y) > 60.0 or absf(d.x) > reach:
		_nav(pl.global_position, absf(d.x) > 2.0 * PPM)
		return
	e.face = signf(d.x)
	if absf(d.x) < 0.3 * H:   # too close: a step back
		e.mv = -signf(d.x) * 0.5
	if _cd > 0.0 or e.melee != 0:
		return
	var r := randf()
	if kind == "melee":
		e.start_melee(3)
		_cd = randf_range(0.5, 0.9)
	elif r < 0.14 and pl.is_on_floor() and pl.state <= Player.LAND_STOP:
		e.start_melee(4)
		_cd = 1.6
	else:
		e.start_melee(1 if r < 0.62 else 2)
		_cd = randf_range(0.45, 0.85)

## Hold the weapon's range band, aim (the aim scatters a little), fire in bursts.
func _shoot(pl: Player, d: Vector2, kind: String) -> void:
	var band: Vector2 = RANGE[kind] * PPM
	if e.wpn == Weapons.SHOTGUN:
		band = Vector2(2.0, 5.0) * PPM
	var dist := d.length()
	e.face = signf(d.x)
	# aims where he was a moment ago (a moving target is harder to hit), with some scatter
	e.look = pl.global_position - pl.velocity * 0.18 + Vector2(randf_range(-0.15, 0.15) * H, (-0.62 + randf_range(-0.15, 0.18)) * H + 0.2 * H * pl.crouch_w)
	if dist < 1.0 * PPM:   # in his face: hit him
		_fight(pl, d)
		return
	if absf(d.y) > 80.0 or dist > band.y:
		_nav(pl.global_position, dist > band.y + 2.0 * PPM)
		e.face = 0.0 if e.mv != 0.0 else e.face
	elif dist < band.x:
		e.mv = -signf(d.x) * 0.7   # backs off, still facing him
	_react -= THINK
	if _react > 0.0 or _rest > 0.0:
		return
	e.fire_on = true
	_burst += 1
	if _burst >= (4 if e.wpn == Weapons.RIFLE else 3):
		_burst = 0
		_rest = randf_range(0.8, 1.4)

## Spot on the far side of something solid between him and the player (same floor, 0.5 - 1.3 m tall).
func _find_cover(pl: Player) -> Vector2:
	var side := signf(e.root_pos.x - pl.global_position.x)   # cover side: away from the player
	var best := Vector2.INF
	var bd := 3.5 * PPM
	var boxes: Array[Rect2] = []
	var lv := Game.level
	for i in lv.rects.size():
		if lv.kinds[i] == "fixture":
			boxes.append(lv.rects[i])
	for w in lv.props.get_children():
		if w is Wood and (w as Wood).mass > 8.0:
			boxes.append(Rect2((w as Wood).global_position - Vector2(18, 25), Vector2(36, 50)) if not w.has_meta("box") else w.get_meta("box"))
	for r in boxes:
		var top := e.root_pos.y - r.position.y
		if absf(r.end.y - e.root_pos.y) > 12.0 or top < 0.5 * PPM or top > 1.4 * PPM:
			continue
		var x := r.end.x + 14.0 if side > 0.0 else r.position.x - 14.0
		if (pl.global_position.x - x) * side > -1.0 * PPM:   # the cover must stand between them
			continue
		var dd := absf(x - e.root_pos.x)
		if dd < bd:
			bd = dd
			best = Vector2(x, e.root_pos.y)
	return best

func _take_cover(pl: Player, d: Vector2) -> void:
	e.look = pl.global_position + Vector2(0, -0.6 * H + 0.2 * H * pl.crouch_w)
	if absf(e.root_pos.x - _cover.x) > 8.0:
		e.mv = signf(_cover.x - e.root_pos.x)
		e.running = true
		return
	e.face = signf(d.x)
	_peek += THINK
	var cyc := fmod(_peek, 2.6)
	e.crouching = cyc < 1.6 or e.arms.reload_t > 0.0   # down, then up to fire
	if not e.crouching and cyc > 1.9:
		e.fire_on = true

func _flee(d: Vector2) -> void:
	var lv := Game.level
	var away := -signf(d.x)
	var wall := lv.bounds.position.x + 40.0 if away < 0.0 else lv.bounds.end.x - 40.0
	e.look = Vector2.INF
	if absf(wall - e.root_pos.x) > 30.0 and not e.stuck:
		e.mv = away
		e.running = true
		e.drop_ok = true
	else:   # cornered: cowers
		e.crouching = true
		e.face = -away

func _pickup_near(r: float) -> Pickup:
	var best: Pickup = null
	var bd := r
	for p in e.get_tree().get_nodes_in_group("pickup"):
		var dd := (p as Node2D).global_position.distance_to(e.root_pos)
		if dd < bd and absf((p as Node2D).global_position.y - e.root_pos.y) < 60.0:
			bd = dd
			best = p
	return best

func _fetch(p: Pickup) -> void:
	var dx := p.global_position.x - e.root_pos.x
	if absf(dx) > 14.0:
		e.mv = signf(dx)
		e.running = true
		return
	e.crouching = true
	if e._crouch_w > 0.6:
		e.take_pickup(p)
		_go(CHASE)

## In-room navigation to `to` (feet): the same floor: walk / run; higher: a stair flight whose foot
## is on this floor, or a ledge of the platform he is on to climb; lower: walk off the edge.
func _nav(to: Vector2, run: bool) -> void:
	var me := e.root_pos
	var dy := to.y - me.y
	e.running = run
	var lv := Game.level
	if absf(dy) < 45.0:
		if absf(to.x - me.x) > 12.0:
			e.mv = signf(to.x - me.x)
			if run and absf(to.x - me.x) > 3.0 * PPM and randf() < 0.03 and e.weapon_kind() != "gun":   # a showy front flip in the chase
				_q.from = me + Vector2(0, -1.0 * H)
				_q.to = me + Vector2(e.mv * 1.5 * PPM, -3.3 * PPM)
				if e.get_world_2d().direct_space_state.intersect_ray(_q).is_empty():
					e.jump(true)
		return
	if dy > 0.0:   # down: walk off the edge (or down the flight)
		e.drop_ok = true
		var plat := _platform(me)
		var tx := to.x
		if plat.size.x > 0.0 and to.x > plat.position.x and to.x < plat.end.x:   # he is under this slab: to its nearer end
			tx = plat.position.x - 20.0 if me.x - plat.position.x < plat.end.x - me.x else plat.end.x + 20.0
		e.mv = signf(tx - me.x)
		return
	var best := INF
	var goal := Vector2.INF
	var climb := Vector2.INF
	for rp in lv.ramps:   # stair flights up
		var a: Vector2 = rp[0]
		var b: Vector2 = rp[1]
		var lo := a if a.y > b.y else b
		var hi := b if a.y > b.y else a
		if absf(lo.y - me.y) > 45.0 and not _on_ramp(me, lo, hi):
			continue
		if hi.y > me.y - 30.0:
			continue
		var c := absf(lo.x - me.x) + absf(hi.x - to.x) + absf(hi.y - to.y) * 2.0
		if c < best:
			best = c
			goal = hi + Vector2(signf(hi.x - lo.x) * 30.0, 0.0) if _on_ramp(me, lo, hi) or absf(lo.x - me.x) < 14.0 else lo
	for i in lv.rects.size():   # ledges up to the target's platform
		if lv.kinds[i] != "slab" and lv.kinds[i] != "fixture":
			continue
		var r: Rect2 = lv.rects[i]
		var rise := me.y - r.position.y
		if rise < 40.0 or rise > Level.CLIMB_MAX + 2.0 or absf(r.position.y - to.y) > 50.0:
			continue
		for side: float in [-1.0, 1.0]:
			var ex := r.position.x if side < 0.0 else r.end.x
			if ex <= lv.bounds.position.x + 40.0 or ex >= lv.bounds.end.x - 40.0:
				continue   # (a wall-side edge: no room to stand under it)
			var stand: float = ex + side * 12.0
			var c := absf(stand - me.x) + absf(ex - to.x) + 40.0
			if c < best:
				best = c
				goal = Vector2(stand, me.y)
				climb = Vector2(ex, r.position.y)
	if not goal.is_finite():
		e.mv = signf(to.x - me.x) if absf(to.x - me.x) > 12.0 else 0.0
		return
	if climb.is_finite() and absf(goal.x - me.x) < 12.0:
		e.start_climb(climb)
		return
	e.mv = signf(goal.x - me.x) if absf(goal.x - me.x) > 6.0 else 0.0

func _on_ramp(me: Vector2, lo: Vector2, hi: Vector2) -> bool:
	var x0 := minf(lo.x, hi.x)
	var x1 := maxf(lo.x, hi.x)
	if me.x < x0 - 4.0 or me.x > x1 + 4.0:
		return false
	var y := lerpf(lo.y, hi.y, (me.x - lo.x) / (hi.x - lo.x)) if hi.x != lo.x else me.y
	return absf(me.y - y) < 16.0

## The slab / fixture top he stands on (or an empty rect on the floor).
func _platform(me: Vector2) -> Rect2:
	var lv := Game.level
	for i in lv.rects.size():
		var r: Rect2 = lv.rects[i]
		if (lv.kinds[i] == "slab" or lv.kinds[i] == "fixture") and absf(r.position.y - me.y) < 6.0 and me.x > r.position.x - 4.0 and me.x < r.end.x + 4.0:
			return r
	return Rect2()
