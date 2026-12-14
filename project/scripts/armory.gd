class_name Armory
extends RefCounted
## Round 7: the player's weapons (Weapons.W) - switching, magazines and reloads, semi / full
## auto, shotgun pellets, recoil (the real momentum n m v x 1.4 for the powder gas pushes the
## shooter; the muzzle climbs `rise` per shot and the next round leaves along the barrel),
## the bow (draw with the FIRE finger, aim like a throw, loose on release; the arrow speed
## follows the draw) and melee weapons (a procedural swing on the hand target: wind-up,
## strike, recovery; the edge / head is swept for contacts with real mass and tip speed).

const DRAW_T := 0.6        # s to full draw when not dragging
const DRAG_FULL := 140.0   # screen px of FIRE drag = full draw
const GAS := 1.4           # recoil momentum factor for the powder gas (guns)

var pl: Player
var cur := Weapons.RIFLE
var ammo := PackedInt32Array()
var reload_t := 0.0        # > 0: reloading (s left: whole magazine, or the next shell)
var cd := 0.0
var draw := 0.0            # bow draw 0..1
var drawing := false
var swing_t := -1.0        # melee weapon swing clock (s), -1 = none
var rise := 0.0            # muzzle climb (rad, decays)
var shots := 0             # QA: rounds fired / swings landed
var last := {}             # QA: the last shot {"dir", "v", "n", "e", "p"} or swing hit
var _hit := {}             # enemies already struck in this swing
var _tip_was := Vector2.INF
var _fire_was := false
var _ray := PhysicsRayQueryParameters2D.new()

func _init(p: Player) -> void:
	pl = p
	for w in Weapons.W:
		ammo.append(int(w.get("mag", 0)))
	_ray.collision_mask = Game.LAYER_ENEMY | Game.LAYER_PROP
	_ray.collide_with_areas = false

func w() -> Dictionary:
	return Weapons.W[cur]

func select(i: int) -> void:
	cur = wrapi(i, 0, Weapons.W.size())
	reload_t = 0.0
	draw = 0.0
	drawing = false
	swing_t = -1.0
	cd = 0.25   # (drawing it)
	pl._event("weapon " + w()["name"])

func label() -> String:
	var x := w()
	if x["kind"] == "gun":
		return "%s  %d/%d%s" % [x["name"], ammo[cur], x["mag"], "  RELOAD" if reload_t > 0.0 else ""]
	return x["name"]

## Per physics frame: fire = trigger held, drag = FIRE-finger drag (screen px, bow).
func step(delta: float, fire: bool, drag: Vector2) -> void:
	var x := w()
	cd -= delta
	rise *= exp(-8.0 * delta)
	var busy := pl.slung() or pl.melee != 0
	var edge := fire and not _fire_was
	_fire_was = fire
	match x["kind"]:
		"gun":
			if reload_t > 0.0:
				reload_t -= delta
				if reload_t <= 0.0:
					if x.get("per_round", false):   # shotgun: one shell at a time, fire interrupts
						ammo[cur] += 1
						if ammo[cur] < int(x["mag"]) and not fire:
							reload_t = float(x["reload"])
					else:
						ammo[cur] = int(x["mag"])
				if not (fire and x.get("per_round", false) and ammo[cur] > 0):
					return
				reload_t = 0.0
			if fire and not busy and cd <= 0.0 and (x["auto"] or edge or cd < -0.05 and pl.qa.get("autofire", false)):
				if ammo[cur] <= 0:
					reload_t = float(x["reload"])
					return
				_shoot(x, 1.0)
				ammo[cur] -= 1
				cd = float(x["interval"])
				if ammo[cur] <= 0:
					reload_t = float(x["reload"])
		"bow":
			if fire and not busy and cd <= 0.0:
				drawing = true
				var dl := drag.length()
				draw = clampf(dl / DRAG_FULL, 0.0, 1.0) if dl > 30.0 else minf(1.0, draw + delta / DRAW_T)
			elif drawing:
				drawing = false
				if not busy:
					_shoot(x, maxf(draw, 0.25))
					cd = float(x["interval"])
				draw = 0.0
		"melee":
			if swing_t < 0.0 and fire and not busy and cd <= 0.0 and (edge or pl.qa.get("autofire", false)):
				swing_t = 0.0
				_hit.clear()
				_tip_was = Vector2.INF
			if swing_t >= 0.0:
				swing_t += delta
				var u := swing_t / float(x["t"])
				if u >= 0.3 and u <= 0.72:
					_sweep(x, delta)
				if u >= 1.0:
					swing_t = -1.0
					cd = 0.05

## Fires a round / a load of shot / an arrow along the barrel (climb included).
func _shoot(x: Dictionary, k: float) -> void:
	var sh := pl.global_position + pl.rig.transform * pl.rig.pose.pos[SkeletonDef.R_ARM]
	var dir := (pl.muzzle_pos - (pl.global_position + pl.rig.transform * pl.rig.gun_from)).normalized()
	pl._sq.from = sh
	pl._sq.to = pl.muzzle_pos
	var hit := pl.get_world_2d().direct_space_state.intersect_ray(pl._sq)
	var v := float(x["v"]) * k
	var pj := Weapons.proj(x) if cur != Weapons.RIFLE else {}
	for i in int(x["n"]):
		var b := Bullet.new()
		b.pj = pj
		b.velocity = dir.rotated(randf_range(-1.0, 1.0) * float(x["spread"])) * v * SkeletonDef.PPM
		if hit.is_empty():
			b.position = pl.muzzle_pos
		elif hit["collider"] is BodyPart:   # point blank: from the shoulder
			b.position = sh
		else:
			b.position = hit["position"] - dir * 2.0
		b.exclude.append(pl.get_rid())
		if is_instance_valid(pl._swing):
			b.exclude.append(pl._swing.get_rid())
		Game.fx_root.add_child(b)
	shots += 1
	EnemyAI.noise(pl.muzzle_pos)   # round 8: the men in the room hear it
	var p := int(x["n"]) * float(x["m"]) * v * (GAS if x["kind"] == "gun" else 1.0)   # kg m/s
	last = {"dir": dir, "v": v, "n": x["n"], "e": 0.5 * float(x["m"]) * v * v * int(x["n"]), "p": p}
	if x["kind"] == "gun":
		pl.recoil = clampf(p / 5.0, 0.7, 2.2)
		pl.rig.flash = 1.0 if cur != Weapons.SHOTGUN else 1.6
		rise += float(x["rise"])
	var kick := -dir * p * SkeletonDef.PPM
	if is_instance_valid(pl._swing):
		pl._swing.apply_central_impulse(kick)
	else:
		pl.velocity.x += kick.x / SkeletonDef.BODY_MASS
	pl._event("fire %s v=%d m/s E=%d J p=%.1f" % [x["name"], roundi(v), roundi(last["e"]), p])

## Strike phase: rays hilt -> tip and last tip -> tip; the first segment of each man in the
## way takes the edge (cut / chop: a wound channel along the swing, bones break, limbs can
## come off) or the head (hammer: a blunt blow); wood and loose props are struck too.
func _sweep(x: Dictionary, delta: float) -> void:
	var hilt := pl.global_position + pl.rig.transform * pl.rig.gun_from
	var tip := pl.global_position + pl.rig.transform * pl.rig.gun_to
	if not _tip_was.is_finite():
		_tip_was = tip
		return
	var vdir := (tip - _tip_was).normalized()
	var vel := vdir * float(x["tv"]) * SkeletonDef.PPM
	var space := pl.get_world_2d().direct_space_state
	for seg in [[hilt, tip], [_tip_was, tip]]:
		_ray.from = seg[0]
		_ray.to = seg[1]
		_ray.exclude = []
		var ex: Array[RID] = []
		for guard in 4:
			var r := space.intersect_ray(_ray)
			if r.is_empty():
				break
			var o: Object = r["collider"]
			var at: Vector2 = r["position"]
			ex.append((o as CollisionObject2D).get_rid())
			_ray.exclude = ex
			if _hit.has(o):
				continue
			if o is BodyPart:
				var e := (o as BodyPart).enemy
				if _hit.has(e):
					continue
				_hit[e] = true
				_strike_part(x, o as BodyPart, at, vel)
				break
			elif o is Wood and x["blade"] != "cut":
				_hit[o] = true
				(o as Wood).apply_impulse(vel * float(x["em"]) * 0.3, at - (o as Wood).global_position)
				(o as Wood).break_at.call_deferred((o as Wood).to_local(at), vdir)
			elif o is RigidBody2D and not (o as RigidBody2D).freeze:
				_hit[o] = true
				(o as RigidBody2D).apply_impulse(vel * float(x["em"]) * 0.5, at - (o as RigidBody2D).global_position)
	_tip_was = tip

func _strike_part(x: Dictionary, part: BodyPart, at: Vector2, vel: Vector2) -> void:
	var e := part.enemy
	var m := float(x["em"])
	shots += 1
	if x["blade"] == "blunt":
		if e.alive and part.attached:
			e.blunt(part, at, vel * m, m, true)
		else:
			part.apply_impulse(vel * m, at - part.global_position)
		last = {"part": part.kind, "p": m * float(x["tv"]), "e": 0.5 * m * float(x["tv"]) ** 2}
	else:
		var info := e.on_part_hit(part, at, vel, {"m": m, "stop": x["stop"], "flesh": x["flesh"], "cut": true, "dmg": x["dmg"], "gain": 1.0})
		var sev: bool = info.get("helmet", 0) == 0 and e.chop(part, at, vel.normalized(), 0.5 * m * float(x["tv"]) ** 2)
		last = {"part": part.kind, "e": info.get("energy", 0.0), "bones": (info.get("bones", []) as Array).size(), "sever": sev}
	pl._event("%s hits %s E=%d J" % [x["name"], part.kind, roundi(float(last.get("e", 0.0)))])

## Round 8 grips: per weapon [near hand, far hand] as [t along the weapon (0 = stock / pommel,
## 1 = muzzle / tip), px across it (+ = the underside: the n side), fist axis angle relative to
## the weapon direction]. A null far grip = one-handed (the far hand keeps its own pose).
## Guns: pistol grip (fist axis along the barrel, tipped down) and fore-end / handguard (fist
## under it, knuckles up). Melee: the handle crosses the fist (axis perpendicular to the handle).
const GRIPS := [
	[[0.28, 6.0, 0.35], [0.6, 3.0, -1.2]],      # rifle
	[[0.12, 5.0, 0.25], [0.1, 7.5, 0.6]],       # handgun (two-handed: the support hand wraps under)
	[[0.27, 4.0, 0.35], [0.64, 3.0, -1.2]],     # shotgun (fore-end racks back after a shot)
	[[0.0, 0.0, 0.0], [1.0, 0.0, 0.0]],         # bow: string hand at the nock, bow hand on the handle
	[[0.1, 0.0, 1.3], null],                    # knife
	[[0.13, 0.0, 1.57], [0.04, 0.0, 1.57]],     # sword (hand-and-a-half)
	[[0.32, 0.0, 1.57], [0.08, 0.0, 1.57]],     # axe (two-handed, the top hand slides up the haft)
	[[0.16, 0.0, 1.57], null],                  # hammer
]

## Weapon line and hands for the current weapon (facing-right, shoulder-relative). stock =
## shoulder-relative stock point, aim_r = facing-right aim. Returns {from, to, g: [near, far] fist
## centres (far = null when one-handed), w: wrist targets, r: hand angles}.
func hold(stock: Vector2, aim_r: Vector2, _down: Vector2) -> Dictionary:
	var x := w()
	const H := SkeletonDef.H
	aim_r = aim_r.rotated(-rise)
	var f: Vector2
	var t: Vector2
	match x["kind"]:
		"gun":
			var a := 0.24 if cur == Weapons.HANDGUN else 0.0   # the handgun is held out at arm's length
			f = stock + aim_r * a * H
			t = f + aim_r * float(x["len"]) * H
		"bow":   # bow arm straight out, the string hand pulls back to the cheek with the draw
			f = stock + aim_r * (0.27 - 0.19 * draw) * H - Vector2(-aim_r.y, aim_r.x) * 0.012 * H   # (anchor at the jaw)
			t = stock + aim_r * 0.32 * H
		_:
			var u := swing_t / float(x["t"]) if swing_t >= 0.0 else -1.0
			var base := aim_r.angle()
			var d: Vector2
			var hand: Vector2   # where the near fist goes
			if cur == Weapons.KNIFE:   # a thrust along the aim
				var th := sin(PI * clampf((u - 0.15) / 0.7, 0.0, 1.0)) if u >= 0.0 else 0.0
				d = aim_r
				hand = stock + aim_r * (0.14 + 0.16 * th) * H + Vector2(-aim_r.y, aim_r.x) * 0.06 * H
			else:   # overhead swing: rest -> wind-up behind the head -> strike down through the aim -> recover
				var ang := base - 0.6
				if u >= 0.0:
					if u < 0.3:
						ang = lerpf(base - 0.6, base - 2.3, smoothstep(0.0, 1.0, u / 0.3))
					elif u < 0.65:
						ang = lerpf(base - 2.3, base + 0.9, smoothstep(0.0, 1.0, (u - 0.3) / 0.35))
					else:
						ang = lerpf(base + 0.9, base - 0.6, smoothstep(0.0, 1.0, (u - 0.65) / 0.35))
				d = Vector2.from_angle(ang)
				hand = stock + Vector2(0.03 * H, 0.06 * H) + d * 0.24 * H
			var L := (float(x["reach"]) + 0.06) * H
			var g0: Array = GRIPS[cur][0]
			f = hand - d * float(g0[0]) * L
			t = f + d * L
	return grips(f, t)

## Fist centres, wrist targets and hand angles on the weapon line f -> t (facing-right).
func grips(f: Vector2, t: Vector2) -> Dictionary:
	var d := (t - f).normalized()
	var n := Vector2(-d.y, d.x)
	var L := f.distance_to(t)
	var out := {"from": f, "to": t, "g": [null, null], "w": [null, null], "r": [NAN, NAN]}
	for k in 2:
		var gr = GRIPS[cur][k]
		if gr == null:
			continue
		var tt: float = gr[0]
		if cur == Weapons.SHOTGUN and k == 1 and cd > 0.25:   # pump: the fore hand racks back after a shot
			tt -= 0.12 * clampf(1.0 - absf(cd - 0.5) / 0.25, 0.0, 1.0)
		var g := f + d * tt * L + n * float(gr[1])
		var ax := d.rotated(float(gr[2]))
		if reload_t > 0.0 and k == 1 and w()["kind"] == "gun":   # off hand down to the magazine / loading port
			g = f + d * 0.42 * L + n * 9.0
			ax = d.rotated(-1.4)
		out["g"][k] = g
		out["w"][k] = g - ax * BodyDraw.FIST_C
		out["r"][k] = Pose.rot_down(ax)
	return out

## Trunk: wind-up twist back, strike whip forward (Pose.coil), the bow arm leans in.
func coil() -> float:
	if swing_t < 0.0 or w()["kind"] != "melee":
		return 0.0
	var u := swing_t / float(w()["t"])
	return -0.25 * sin(PI * clampf(u / 0.3, 0.0, 1.0)) + 0.35 * sin(PI * clampf((u - 0.3) / 0.5, 0.0, 1.0))
