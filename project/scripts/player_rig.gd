class_name PlayerRig
extends Node2D
## Draws the player's articulated side-profile body (far limbs darker, behind),
## the rifle and the muzzle flash.

const PALETTE := {"skin": Color(0.8, 0.62, 0.5), "shirt": Color(0.14, 0.17, 0.23), "pants": Color(0.16, 0.16, 0.18),
	"boots": Color(0.06, 0.05, 0.05), "gloves": Color(0.08, 0.08, 0.09), "hair": Color(0.18, 0.12, 0.07)}

var pose := Pose.new()
var facing := 1.0
var gun_from := Vector2.ZERO
var gun_to := Vector2.ZERO
var flash := 0.0
var slung := false                # rifle on the back (both hands busy)
var fist_r := false               # round 8: hands closed round a grip / bar
var fist_l := false
var weapon := 0                   # Weapons index (round 7)
var bow_draw := 0.0               # bow draw

func _draw() -> void:
	if slung:
		_draw_gun()
	for i in SkeletonDef.DRAW_ORDER:
		if i == SkeletonDef.R_ARM and not slung:
			_draw_gun()
		var d: Array = SkeletonDef.SEG[i]
		var kind: String = d[8]
		if (i == SkeletonDef.R_HAND and fist_r) or (i == SkeletonDef.L_HAND and fist_l):
			kind = "fist"
		BodyDraw.draw_segment(self, kind, facing, PALETTE, 0.6 if d[7] < 0 else 1.0, pose.xform(i))
		if _wmask & (1 << i):
			_draw_wounds(i)

## Round 8 player wounds, layered like the enemies' (torn cloth -> skin edge -> muscle -> dark
## core): [segment, point (segment frame, facing right), size px, kind 0 hole / 1 cut / 2 bruise, dir].
var wounds: Array = []
var _wmask := 0

func add_wound(seg: int, at: Vector2, size: float, kind: int, dir: float) -> void:
	if wounds.size() >= 24:
		wounds.pop_front()
	wounds.append([seg, at, size, kind, dir])
	_wmask = 0
	for w in wounds:
		_wmask |= 1 << int(w[0])

func clear_wounds() -> void:
	wounds.clear()
	_wmask = 0

func _draw_wounds(i: int) -> void:
	draw_set_transform_matrix(pose.xform(i) * Transform2D(0.0, Vector2(facing, 1.0), 0.0, Vector2.ZERO))
	for w in wounds:
		if w[0] != i:
			continue
		var at: Vector2 = w[1]
		var r: float = w[2]
		match int(w[3]):
			0:   # bullet hole: ragged cloth ring, skin, muscle, dark channel
				draw_circle(at, r * 1.8, Color(0.25, 0.02, 0.03, 0.55))
				draw_circle(at, r * 1.2, BodyDraw.SKIN_COLOR.darkened(0.2))
				draw_circle(at, r * 0.9, BodyDraw.MUSCLE)
				draw_circle(at, r * 0.45, BodyDraw.WOUND)
			1:   # cut: a gash along the blow
				var d := Vector2.from_angle(float(w[4])) * r * 2.2
				draw_line(at - d * 1.2, at + d * 1.2, Color(0.25, 0.02, 0.03, 0.55), r * 1.6)
				draw_line(at - d, at + d, BodyDraw.MUSCLE, r)
				draw_line(at - d * 0.8, at + d * 0.8, BodyDraw.WOUND, r * 0.4)
			_:   # bruise / split skin from a blow
				draw_circle(at, r * 1.6, Color(0.35, 0.1, 0.25, 0.35))
				draw_circle(at, r * 0.5, Color(0.5, 0.05, 0.06, 0.6))
	draw_set_transform_matrix(Transform2D.IDENTITY)

func _draw_gun() -> void:
	draw_weapon(self, weapon, gun_from, gun_to, facing, bow_draw, flash, slung)

## Any weapon on the line gun_from -> gun_to (canvas space of ci): the player's and the enemies' (round 8).
static func draw_weapon(ci: CanvasItem, weapon: int, gun_from: Vector2, gun_to: Vector2, facing: float, bow_draw: float, flash: float, slung: bool) -> void:
	var dir := (gun_to - gun_from).normalized()
	var n := Vector2(-dir.y, dir.x) * facing
	var l := gun_from.distance_to(gun_to)
	var g := Transform2D(dir * l, n, gun_from)   # gun space: x along the gun (0..1), y across (px)
	var dark := Color(0.1, 0.1, 0.1)
	match weapon:
		Weapons.RIFLE:
			ci.draw_colored_polygon(PackedVector2Array([g * Vector2(0.0, -3.0), g * Vector2(0.75, -2.5), g * Vector2(0.75, 2.0), g * Vector2(0.32, 3.0), g * Vector2(0.0, 5.0)]),
				Color(0.12, 0.12, 0.13))
			ci.draw_line(g * Vector2(0.7, 0.0), gun_to, dark, 2.5)                          # barrel
			ci.draw_line(g * Vector2(0.3, 2.0), g * Vector2(0.27, 9.0), dark, 3.0)               # grip
			ci.draw_line(g * Vector2(0.42, 2.0), g * Vector2(0.45, 8.0), Color(0.16, 0.14, 0.12), 3.0)   # mag
		Weapons.SHOTGUN:   # wooden stock and fore-end, long tube
			ci.draw_colored_polygon(PackedVector2Array([g * Vector2(0.0, -2.5), g * Vector2(0.3, -2.0), g * Vector2(0.3, 2.5), g * Vector2(0.0, 6.0)]), Color(0.35, 0.2, 0.1))
			ci.draw_line(g * Vector2(0.28, -0.5), gun_to, dark, 3.5)
			ci.draw_line(g * Vector2(0.3, 2.0), gun_to - dir * 2.0 + n * 2.0, Color(0.15, 0.15, 0.16), 2.0)
			ci.draw_line(g * Vector2(0.55, 2.5), g * Vector2(0.75, 2.5), Color(0.35, 0.2, 0.1), 4.0)
		Weapons.HANDGUN:
			ci.draw_line(gun_from, gun_to, dark, 4.0)
			ci.draw_line(g * Vector2(0.15, 2.0), g * Vector2(0.05, 8.0), dark, 3.5)
		Weapons.BOW:   # limbs bend back with the draw, string to the nock, arrow on the string
			var bh := gun_to
			var up := Vector2(dir.y, -dir.x) * facing * -1.0
			var bend := 6.0 + 10.0 * bow_draw
			var t1 := bh + up * 34.0 - dir * bend
			var t2 := bh - up * 34.0 - dir * bend
			ci.draw_polyline(PackedVector2Array([t1, bh + up * 17.0 - dir * bend * 0.3, bh, bh - up * 17.0 - dir * bend * 0.3, t2]), Color(0.3, 0.18, 0.08), 3.0)
			var nock := gun_from if bow_draw > 0.02 else bh - dir * bend
			ci.draw_polyline(PackedVector2Array([t1, nock, t2]), Color(0.85, 0.85, 0.8, 0.8), 1.0)
			if not slung:
				var tr := Transform2D(dir.angle(), nock + dir * Bullet.ARROW_L)
				ci.draw_set_transform_matrix(tr)
				Bullet.draw_arrow(ci)
				ci.draw_set_transform_matrix(Transform2D.IDENTITY)
		_:   # melee: grip from gun_from, head / blade to gun_to
			var hilt := g * Vector2(0.18, 0.0)
			match weapon:
				Weapons.KNIFE, Weapons.SWORD:
					ci.draw_line(gun_from, hilt, Color(0.2, 0.12, 0.08), 4.0)
					ci.draw_line(hilt - n * 5.0, hilt + n * 5.0, Color(0.3, 0.3, 0.3), 2.5)
					ci.draw_colored_polygon(PackedVector2Array([hilt - n * 2.0, gun_to - dir * 6.0 - n * 1.5, gun_to, gun_to - dir * 6.0 + n * 1.0, hilt + n * 1.5]), Color(0.72, 0.74, 0.78))
				Weapons.AXE:
					ci.draw_line(gun_from, gun_to, Color(0.4, 0.26, 0.12), 4.0)
					# round 8: the bit faces the way the swing travels (+n: away from the player), the poll behind
					ci.draw_colored_polygon(PackedVector2Array([gun_to - dir * 3.0 + n * 2.0, gun_to - dir * 14.0 + n * 13.0, gun_to + dir * 3.0 + n * 14.0, gun_to + dir * 2.0 - n * 4.0]), Color(0.55, 0.56, 0.6))
				_:
					ci.draw_line(gun_from, gun_to, Color(0.4, 0.26, 0.12), 4.0)
					ci.draw_line(gun_to - n * 7.0, gun_to + n * 9.0, Color(0.3, 0.3, 0.32), 8.0)
	if flash > 0.3 and not slung and weapon <= Weapons.SHOTGUN:
		var f := gun_to + dir * 4.0
		ci.draw_colored_polygon(PackedVector2Array([f + n * 3.0 * flash, f + dir * 16.0 * flash, f - n * 3.0 * flash]), Color(1.0, 0.85, 0.4, 0.9))
