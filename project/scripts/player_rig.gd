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

func _draw_gun() -> void:
	var dir := (gun_to - gun_from).normalized()
	var n := Vector2(-dir.y, dir.x) * facing
	var l := gun_from.distance_to(gun_to)
	var g := Transform2D(dir * l, n, gun_from)   # gun space: x along the gun (0..1), y across (px)
	var dark := Color(0.1, 0.1, 0.1)
	match weapon:
		Weapons.RIFLE:
			draw_colored_polygon(PackedVector2Array([g * Vector2(0.0, -3.0), g * Vector2(0.75, -2.5), g * Vector2(0.75, 2.0), g * Vector2(0.32, 3.0), g * Vector2(0.0, 5.0)]),
				Color(0.12, 0.12, 0.13))
			draw_line(g * Vector2(0.7, 0.0), gun_to, dark, 2.5)                          # barrel
			draw_line(g * Vector2(0.3, 2.0), g * Vector2(0.27, 9.0), dark, 3.0)               # grip
			draw_line(g * Vector2(0.42, 2.0), g * Vector2(0.45, 8.0), Color(0.16, 0.14, 0.12), 3.0)   # mag
		Weapons.SHOTGUN:   # wooden stock and fore-end, long tube
			draw_colored_polygon(PackedVector2Array([g * Vector2(0.0, -2.5), g * Vector2(0.3, -2.0), g * Vector2(0.3, 2.5), g * Vector2(0.0, 6.0)]), Color(0.35, 0.2, 0.1))
			draw_line(g * Vector2(0.28, -0.5), gun_to, dark, 3.5)
			draw_line(g * Vector2(0.3, 2.0), gun_to - dir * 2.0 + n * 2.0, Color(0.15, 0.15, 0.16), 2.0)
			draw_line(g * Vector2(0.55, 2.5), g * Vector2(0.75, 2.5), Color(0.35, 0.2, 0.1), 4.0)
		Weapons.HANDGUN:
			draw_line(gun_from, gun_to, dark, 4.0)
			draw_line(g * Vector2(0.15, 2.0), g * Vector2(0.05, 8.0), dark, 3.5)
		Weapons.BOW:   # limbs bend back with the draw, string to the nock, arrow on the string
			var bh := gun_to
			var up := Vector2(dir.y, -dir.x) * facing * -1.0
			var bend := 6.0 + 10.0 * bow_draw
			var t1 := bh + up * 34.0 - dir * bend
			var t2 := bh - up * 34.0 - dir * bend
			draw_polyline(PackedVector2Array([t1, bh + up * 17.0 - dir * bend * 0.3, bh, bh - up * 17.0 - dir * bend * 0.3, t2]), Color(0.3, 0.18, 0.08), 3.0)
			var nock := gun_from if bow_draw > 0.02 else bh - dir * bend
			draw_polyline(PackedVector2Array([t1, nock, t2]), Color(0.85, 0.85, 0.8, 0.8), 1.0)
			if not slung:
				var tr := Transform2D(dir.angle(), nock + dir * Bullet.ARROW_L)
				draw_set_transform_matrix(tr)
				Bullet.draw_arrow(self)
				draw_set_transform_matrix(Transform2D.IDENTITY)
		_:   # melee: grip from gun_from, head / blade to gun_to
			var hilt := g * Vector2(0.18, 0.0)
			match weapon:
				Weapons.KNIFE, Weapons.SWORD:
					draw_line(gun_from, hilt, Color(0.2, 0.12, 0.08), 4.0)
					draw_line(hilt - n * 5.0, hilt + n * 5.0, Color(0.3, 0.3, 0.3), 2.5)
					draw_colored_polygon(PackedVector2Array([hilt - n * 2.0, gun_to - dir * 6.0 - n * 1.5, gun_to, gun_to - dir * 6.0 + n * 1.0, hilt + n * 1.5]), Color(0.72, 0.74, 0.78))
				Weapons.AXE:
					draw_line(gun_from, gun_to, Color(0.4, 0.26, 0.12), 4.0)
					# round 8: the bit faces the way the swing travels (+n: away from the player), the poll behind
					draw_colored_polygon(PackedVector2Array([gun_to - dir * 3.0 + n * 2.0, gun_to - dir * 14.0 + n * 13.0, gun_to + dir * 3.0 + n * 14.0, gun_to + dir * 2.0 - n * 4.0]), Color(0.55, 0.56, 0.6))
				_:
					draw_line(gun_from, gun_to, Color(0.4, 0.26, 0.12), 4.0)
					draw_line(gun_to - n * 7.0, gun_to + n * 9.0, Color(0.3, 0.3, 0.32), 8.0)
	if flash > 0.3 and not slung and weapon <= Weapons.SHOTGUN:
		var f := gun_to + dir * 4.0
		draw_colored_polygon(PackedVector2Array([f + n * 3.0 * flash, f + dir * 16.0 * flash, f - n * 3.0 * flash]), Color(1.0, 0.85, 0.4, 0.9))
