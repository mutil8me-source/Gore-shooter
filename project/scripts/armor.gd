class_name Armor
extends RefCounted
## Combat helmet (ACH-style aramid shell, ~1.45 kg) on the head segment.
## Real ballistic helmets are rated for handgun rounds and fragments, not rifle
## fire; per the design brief it is treated as highly bullet resistant: 25% of
## 5.56 hits pierce it (losing 60% of their energy in the shell and backface
## deformation) and go on into the skull, the rest stop in the shell or glance
## off with ~20% of their energy. A non-piercing hit may knock the helmet off
## (the chin strap gives way), turning it into a loose physics chunk.

const H := SkeletonDef.H
enum { NONE, STOP, GLANCE, PIERCE }
const CENTER := Vector2(0.004, -0.122) * H
const R := 0.05 * H
const MASS := 1.45
const PIERCE_P := 0.25
const PIERCE_LOSS := 0.6        # energy fraction lost when piercing
const GLANCE_KEEP := 0.2        # energy fraction a glancing round keeps
const KNOCK_P := 0.6            # chance a stopped/glancing hit tears it off
const COLOR := Color(0.25, 0.28, 0.2)

## Is a head-local entry point on the helmet shell?
static func covers(a: Vector2) -> bool:
	return a.distance_to(CENTER) < R * 1.25 and a.y < -0.095 * H

## [outcome, bullet velocity afterwards]
static func hit(vel: Vector2) -> Array:
	if Game.roll("pierce", PIERCE_P):
		return [PIERCE, vel * sqrt(1.0 - PIERCE_LOSS)]
	if randf() < 0.5:
		return [GLANCE, vel.rotated(randf_range(0.6, 1.2) * (1.0 if randf() < 0.5 else -1.0)) * sqrt(GLANCE_KEEP)]
	return [STOP, Vector2.ZERO]

static func shell(n := 9) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n + 1:
		p.append(CENTER + Vector2.from_angle(PI + PI * i / n) * R + Vector2(0, 0.01 * H))
	p.append(CENTER + Vector2(R * 1.15, 0.016 * H))
	p.append(CENTER + Vector2(-R * 1.05, 0.016 * H))
	return p

## Only the part of the shell over the surviving head shape is drawn (a severed head keeps its helmet).
static func draw_on_head(ci: CanvasItem, sh: Color, shape: PackedVector2Array) -> void:
	for p in Geometry2D.intersect_polygons(shell(), shape):
		ci.draw_colored_polygon(p, COLOR * sh)
	var a := CENTER + Vector2(-R * 1.05, 0.014 * H)
	var b := CENTER + Vector2(R * 1.15, 0.014 * H)
	if Geometry2D.is_point_in_polygon(a, shape) and Geometry2D.is_point_in_polygon(b, shape):
		ci.draw_line(a, b, COLOR.darkened(0.35) * sh, 1.5)

## Knocks the helmet off the head part as a loose chunk with momentum j (kg px/s).
static func knock_off(head: BodyPart, j: Vector2) -> Chunk:
	var c := Chunk.new()
	var pts := shell()
	for i in pts.size():
		pts[i] = (pts[i] - CENTER) * Vector2(head.facing, 1.0)
	c.setup(pts, COLOR, MASS, "helmet")
	Game.fx_root.add_child(c)
	c.global_position = head.seg_global(CENTER)
	c.rotation = head.global_rotation
	c.linear_velocity = head.linear_velocity + j / MASS
	c.angular_velocity = randf_range(-12.0, 12.0)
	return c
