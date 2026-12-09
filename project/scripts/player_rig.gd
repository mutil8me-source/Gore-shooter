extends Node2D
## Draws the player's articulated side-profile body (far limbs darker, behind),
## the rifle and the muzzle flash.

var pose := {}
var facing := 1.0
var gun_from := Vector2.ZERO
var gun_to := Vector2.ZERO
var flash := 0.0
var palette := {"skin": Color(0.8, 0.62, 0.5), "shirt": Color(0.14, 0.17, 0.23), "pants": Color(0.16, 0.16, 0.18),
	"boots": Color(0.06, 0.05, 0.05), "gloves": Color(0.08, 0.08, 0.09), "hair": Color(0.18, 0.12, 0.07)}

func _draw() -> void:
	if pose.is_empty():
		return
	for n in SkeletonDef.DRAW_ORDER:
		if not pose.has(n):
			continue
		var d: Dictionary = SkeletonDef.SEGMENTS[n]
		var side: int = d["side"]
		if n == "RightArm":
			_draw_gun()
		BodyDraw.draw_segment(self, d["kind"], d["len"], facing, palette, null, 0.6 if side < 0 else 1.0, pose[n])

func _draw_gun() -> void:
	var dir := (gun_to - gun_from).normalized()
	var n := Vector2(-dir.y, dir.x) * (1.0 if facing > 0 else -1.0)
	var L := gun_from.distance_to(gun_to)
	var body := PackedVector2Array([
		gun_from - n * 3.0, gun_from + dir * L * 0.75 - n * 2.5, gun_from + dir * L * 0.75 + n * 2.0,
		gun_from + dir * L * 0.32 + n * 3.0, gun_from + n * 5.0])
	draw_colored_polygon(body, Color(0.12, 0.12, 0.13))
	draw_line(gun_from + dir * L * 0.7, gun_to, Color(0.1, 0.1, 0.1), 2.5)                  # barrel
	draw_line(gun_from + dir * L * 0.3 + n * 2.0, gun_from + dir * L * 0.27 + n * 9.0, Color(0.1, 0.1, 0.1), 3.0)  # grip
	draw_line(gun_from + dir * L * 0.42 + n * 2.0, gun_from + dir * L * 0.45 + n * 8.0, Color(0.16, 0.14, 0.12), 3.0)  # mag
	draw_rect(Rect2(gun_from + dir * L * 0.66 - n * 4.0 - Vector2(2, 2), Vector2(4, 4)), Color(0.9, 0.9, 0.8))  # flashlight
	if flash > 0.3:
		var f := gun_to + dir * 4.0
		draw_colored_polygon(PackedVector2Array([f + n * 3.0, f + dir * 16.0 * flash, f - n * 3.0]), Color(1.0, 0.85, 0.4, 0.9))
