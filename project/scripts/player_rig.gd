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

func _draw() -> void:
	if slung:
		_draw_gun()
	for i in SkeletonDef.DRAW_ORDER:
		if i == SkeletonDef.R_ARM and not slung:
			_draw_gun()
		var d: Array = SkeletonDef.SEG[i]
		BodyDraw.draw_segment(self, d[8], facing, PALETTE, 0.6 if d[7] < 0 else 1.0, pose.xform(i))

func _draw_gun() -> void:
	var dir := (gun_to - gun_from).normalized()
	var n := Vector2(-dir.y, dir.x) * facing
	var g := Transform2D(dir * gun_from.distance_to(gun_to), n, gun_from)   # gun space: x along the gun (0..1), y across (px)
	draw_colored_polygon(PackedVector2Array([g * Vector2(0.0, -3.0), g * Vector2(0.75, -2.5), g * Vector2(0.75, 2.0), g * Vector2(0.32, 3.0), g * Vector2(0.0, 5.0)]),
		Color(0.12, 0.12, 0.13))
	draw_line(g * Vector2(0.7, 0.0), gun_to, Color(0.1, 0.1, 0.1), 2.5)                          # barrel
	draw_line(g * Vector2(0.3, 2.0), g * Vector2(0.27, 9.0), Color(0.1, 0.1, 0.1), 3.0)               # grip
	draw_line(g * Vector2(0.42, 2.0), g * Vector2(0.45, 8.0), Color(0.16, 0.14, 0.12), 3.0)           # mag
	draw_rect(Rect2(g * Vector2(0.66, -4.0) - Vector2(2, 2), Vector2(4, 4)), Color(0.9, 0.9, 0.8)) # flashlight
	if flash > 0.3 and not slung:
		var f := gun_to + dir * 4.0
		draw_colored_polygon(PackedVector2Array([f + n * 3.0, f + dir * 16.0 * flash, f - n * 3.0]), Color(1.0, 0.85, 0.4, 0.9))
