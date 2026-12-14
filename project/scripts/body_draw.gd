class_name BodyDraw
extends RefCounted
## Procedural side-profile body shapes + layered damage rendering.
## Shapes are authored facing right in H fractions (see SkeletonDef) and cached
## in px; facing left is a mirrored draw transform.
## Damage is local: wounds are precomputed layered polygons (torn cloth -> skin edge ->
## muscle -> organ / bone core) clipped to the segment silhouette (see BodyPart).

const H := SkeletonDef.H

# Explicit outlines for torso/head/foot (x front, y down, H fractions, origin = proximal joint).
const POLY := {
	"pelvis": [Vector2(0.045, -0.075), Vector2(0.055, -0.03), Vector2(0.052, 0.015), Vector2(0.035, 0.045),
		Vector2(0.0, 0.058), Vector2(-0.035, 0.055), Vector2(-0.062, 0.03), Vector2(-0.07, -0.01),
		Vector2(-0.062, -0.055), Vector2(-0.048, -0.08)],
	"abdomen": [Vector2(0.052, 0.012), Vector2(0.06, -0.035), Vector2(0.056, -0.085), Vector2(0.05, -0.108),
		Vector2(-0.05, -0.108), Vector2(-0.044, -0.06), Vector2(-0.04, -0.02), Vector2(-0.048, 0.012)],
	"chest": [Vector2(0.05, 0.006), Vector2(0.068, -0.04), Vector2(0.074, -0.08), Vector2(0.062, -0.118),
		Vector2(0.035, -0.148), Vector2(-0.015, -0.156), Vector2(-0.052, -0.135), Vector2(-0.064, -0.085),
		Vector2(-0.056, -0.035), Vector2(-0.05, 0.006)],
	"head": [Vector2(0.026, 0.004), Vector2(0.03, -0.028), Vector2(0.052, -0.034), Vector2(0.062, -0.05),
		Vector2(0.062, -0.068), Vector2(0.076, -0.084), Vector2(0.066, -0.094), Vector2(0.069, -0.11),
		Vector2(0.056, -0.134), Vector2(0.026, -0.152), Vector2(-0.01, -0.153), Vector2(-0.04, -0.14),
		Vector2(-0.052, -0.114), Vector2(-0.05, -0.085), Vector2(-0.036, -0.06), Vector2(-0.026, -0.035),
		Vector2(-0.026, 0.004)],
	"foot": [Vector2(-0.024, -0.016), Vector2(-0.036, 0.012), Vector2(-0.032, 0.039), Vector2(0.10, 0.039),
		Vector2(0.117, 0.033), Vector2(0.11, 0.024), Vector2(0.06, 0.012), Vector2(0.026, -0.008),
		Vector2(0.006, -0.02)],
	# round 8: a closed fist (wrist at the origin, knuckles along +y); the grip passes through FIST_C
	"fist": [Vector2(0.016, 0.0), Vector2(0.021, 0.018), Vector2(0.024, 0.04), Vector2(0.019, 0.058), Vector2(0.004, 0.066),
		Vector2(-0.012, 0.062), Vector2(-0.019, 0.046), Vector2(-0.019, 0.02), Vector2(-0.013, 0.0)],
	# detail shapes
	"hair": [Vector2(0.062, -0.122), Vector2(0.05, -0.14), Vector2(0.026, -0.156), Vector2(-0.012, -0.157),
		Vector2(-0.043, -0.143), Vector2(-0.055, -0.115), Vector2(-0.052, -0.088), Vector2(-0.035, -0.1),
		Vector2(-0.01, -0.13), Vector2(0.03, -0.135)],
}

# Tapered limb profiles: [t, front half-depth, back half-depth] (H fractions).
const PROFILE := {
	"thigh": [Vector3(0, 0.05, 0.05), Vector3(0.3, 0.052, 0.046), Vector3(0.7, 0.04, 0.036), Vector3(1, 0.029, 0.027)],
	"shin": [Vector3(0, 0.027, 0.029), Vector3(0.25, 0.026, 0.04), Vector3(0.6, 0.021, 0.027), Vector3(1, 0.017, 0.019)],
	"upperarm": [Vector3(0, 0.032, 0.03), Vector3(0.4, 0.031, 0.029), Vector3(1, 0.022, 0.022)],
	"forearm": [Vector3(0, 0.022, 0.024), Vector3(0.3, 0.025, 0.024), Vector3(1, 0.016, 0.016)],
	"hand": [Vector3(0, 0.015, 0.013), Vector3(0.4, 0.018, 0.012), Vector3(0.75, 0.012, 0.009), Vector3(1, 0.006, 0.006)],
}

const CLOTH_SLOT := {"chest": "shirt", "abdomen": "shirt", "upperarm": "shirt", "forearm": "shirt",
	"pelvis": "pants", "thigh": "pants", "shin": "pants", "foot": "boots", "hand": "gloves", "fist": "gloves"}
const FIST_C := 0.036 * H   # fist centre (the grip axis) along the hand from the wrist

const SKIN_COLOR := Color(0.78, 0.6, 0.5)
const MUSCLE := Color(0.55, 0.06, 0.07)
const BONE := Color(0.9, 0.87, 0.78)
const WOUND := Color(0.18, 0.0, 0.01)

static var _cache := {}

## Outline polygon in px (facing right), cached per kind.
static func outline(kind: String) -> PackedVector2Array:
	if _cache.has(kind):
		return _cache[kind]
	var pts := PackedVector2Array()
	if POLY.has(kind):
		for p in POLY[kind]:
			pts.append(p * H)
	else:
		var prof: Array = PROFILE[kind]
		var L: float = SkeletonDef.SEG[SkeletonDef.SEG.find_custom(func(s): return s[8] == kind)][4] * H
		for i in 9:   # front side top->bottom
			pts.append(Vector2(_sample(prof, i / 8.0, 1) * H, i / 8.0 * L))
		var r_end := (_sample(prof, 1.0, 1) + _sample(prof, 1.0, 2)) * 0.5 * H
		for k in range(1, 5):   # rounded distal cap
			pts.append(Vector2(cos(PI * k / 5.0) * r_end, L + sin(PI * k / 5.0) * r_end * 0.8))
		for i in range(8, -1, -1):   # back side bottom->top
			pts.append(Vector2(-_sample(prof, i / 8.0, 2) * H, i / 8.0 * L))
		var r0 := (_sample(prof, 0.0, 1) + _sample(prof, 0.0, 2)) * 0.5 * H
		for k in range(1, 5):   # rounded proximal cap
			pts.append(Vector2(cos(PI + PI * k / 5.0) * r0, sin(PI + PI * k / 5.0) * r0 * 0.7))
	_cache[kind] = pts
	return pts

static func hull(kind: String) -> PackedVector2Array:
	var key := kind + "_hull"
	if not _cache.has(key):
		var h := Geometry2D.convex_hull(outline(kind))
		h.remove_at(h.size() - 1)   # convex_hull repeats the first point
		_cache[key] = h
	return _cache[key]

static func _sample(prof: Array, t: float, idx: int) -> float:
	for i in prof.size() - 1:
		var a: Vector3 = prof[i]
		var b: Vector3 = prof[i + 1]
		if t <= b.x:
			return lerpf(a[idx], b[idx], smoothstep(0.0, 1.0, (t - a.x) / maxf(0.0001, b.x - a.x)))
	return prof[-1][idx]

static func mirror(pts: PackedVector2Array, facing: float) -> PackedVector2Array:
	if facing > 0.0:
		return pts
	var out := PackedVector2Array()
	for i in range(pts.size() - 1, -1, -1):   # reversed: keep winding consistent
		out.append(Vector2(-pts[i].x, pts[i].y))
	return out


## Clothing/skin colour of a segment kind.
static func surface_color(kind: String, palette: Dictionary) -> Color:
	return palette.get(CLOTH_SLOT.get(kind, "skin"), palette.get("skin", SKIN_COLOR))

static func is_clothed(kind: String, palette: Dictionary) -> bool:
	return CLOTH_SLOT.has(kind) and palette.has(CLOTH_SLOT[kind])

## Draws one undamaged segment (player rig) in its local space; xf = rig transform.
static func draw_segment(ci: CanvasItem, kind: String, facing: float, palette: Dictionary, shade: float, xf: Transform2D) -> void:
	ci.draw_set_transform_matrix(xf * Transform2D(0.0, Vector2(facing, 1.0), 0.0, Vector2.ZERO))
	draw_body(ci, kind, outline(kind), palette, Color(shade, shade, shade))
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)

## Silhouette + clothing details (current draw transform must already mirror for facing).
static func draw_body(ci: CanvasItem, kind: String, poly: PackedVector2Array, palette: Dictionary, sh: Color) -> void:
	var c := surface_color(kind, palette) * sh
	ci.draw_colored_polygon(poly, c)
	_cloth_detail(ci, kind, c.darkened(0.3))
	if kind == "head":
		_head_detail(ci, palette, sh, poly)

static func _len(kind: String) -> float:
	return outline(kind)[8].y   # distal end of a limb profile

## Silhouette clipped to the axial interval [lo, hi] (s = y * axis), largest piece.
static func clipped(kind: String, lo: float, hi: float, axis: float) -> PackedVector2Array:
	var base := outline(kind)
	if lo == -INF and hi == INF:
		return base
	var y0 := maxf(lo, -500.0) * axis
	var y1 := minf(hi, 500.0) * axis
	var box := PackedVector2Array([Vector2(-500, y0), Vector2(500, y0), Vector2(500, y1), Vector2(-500, y1)])
	var best := PackedVector2Array()
	for p in Geometry2D.intersect_polygons(base, box):
		if p.size() > best.size():
			best = p
	return best

static func area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i].cross(p[(i + 1) % p.size()])
	return absf(a) * 0.5

static func centroid(p: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	var a := 0.0
	for i in p.size():
		var q := p[(i + 1) % p.size()]
		var k := p[i].cross(q)
		a += k
		c += (p[i] + q) * k
	return c / (3.0 * a) if absf(a) > 0.001 else p[0]

static func circle(c: Vector2, r: float, n := 10) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		p.append(c + Vector2.from_angle(TAU * i / n) * r)
	return p

## Irregular blob (torn edges) around c.
static func ragged(c: Vector2, r: float, seed_: float, n := 9) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in n:
		p.append(c + Vector2.from_angle(TAU * i / n) * r * (0.75 + 0.45 * absf(sin(seed_ + i * 2.3))))
	return p

static func capsule(a: Vector2, b: Vector2, w: float) -> PackedVector2Array:
	var polys := Geometry2D.offset_polyline(PackedVector2Array([a, b]), w, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)
	return polys[0] if polys.size() > 0 else circle(a, w)

static func _cloth_detail(ci: CanvasItem, kind: String, d: Color) -> void:
	match kind:
		"chest": ci.draw_line(Vector2(0.03, -0.15) * H, Vector2(0.06, -0.06) * H, d, 1.0)
		"abdomen": ci.draw_line(Vector2(-0.044, -0.004) * H, Vector2(0.052, -0.004) * H, d.darkened(0.3), 2.0)
		"fist": ci.draw_line(Vector2(0.02, 0.03) * H, Vector2(0.006, 0.056) * H, d, 1.2)   # curled fingers
		"foot": ci.draw_line(Vector2(-0.034, 0.036) * H, Vector2(0.11, 0.036) * H, Color(0.02, 0.02, 0.02), 2.0)
		"thigh", "shin": ci.draw_line(Vector2(0.0, 0.1 * H), Vector2(0.0, _len(kind) * 0.9), d, 0.8)

const EYE := Vector2(0.05, -0.1) * H
const MOUTH := [Vector2(0.006, -0.09) * H, Vector2(0.014, -0.1) * H]

## What of the hair and face is left on a head shape (possibly cut or shot away):
## {"hair": clipped polygons, "eye": bool, "mouth": bool}. A severed head takes them with it, the neck
## stump keeps none, a gibbed skull loses what was blown off.
static func head_features(shape: PackedVector2Array) -> Dictionary:
	return {"hair": Geometry2D.intersect_polygons(outline("hair"), shape),
		"eye": Geometry2D.is_point_in_polygon(EYE, shape),
		"mouth": Geometry2D.is_point_in_polygon(MOUTH[0], shape) and Geometry2D.is_point_in_polygon(MOUTH[1], shape)}

static func _head_detail(ci: CanvasItem, palette: Dictionary, sh: Color, shape: PackedVector2Array) -> void:
	var f := head_features(shape)
	for p in f["hair"]:
		ci.draw_colored_polygon(p, (palette.get("hair", Color(0.12, 0.08, 0.05)) as Color) * sh)
	if f["eye"]:
		ci.draw_circle(EYE, 1.2, Color(0.05, 0.03, 0.03))
	if f["mouth"]:
		ci.draw_line(MOUTH[0], MOUTH[1], (palette.get("skin", SKIN_COLOR) as Color).darkened(0.35) * sh, 1.0)
