class_name BodyDraw
extends RefCounted
## Procedural side-profile body shapes + layered damage rendering.
## Shapes are authored facing right in H fractions (see SkeletonDef) and cached
## in px; facing left is a mirrored draw transform.
## Layers per segment: 0 clothing -> 1 skin -> 2 muscle -> 3 bone.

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
	# detail shapes
	"hair": [Vector2(0.062, -0.122), Vector2(0.05, -0.14), Vector2(0.026, -0.156), Vector2(-0.012, -0.157),
		Vector2(-0.043, -0.143), Vector2(-0.055, -0.115), Vector2(-0.052, -0.088), Vector2(-0.035, -0.1),
		Vector2(-0.01, -0.13), Vector2(0.03, -0.135)],
	"jaw": [Vector2(0.01, -0.07), Vector2(0.06, -0.072), Vector2(0.058, -0.04), Vector2(0.03, -0.036), Vector2(0.0, -0.055)],
	"ilium": [Vector2(-0.04, -0.075), Vector2(0.035, -0.07), Vector2(0.04, -0.04), Vector2(0.015, -0.01),
		Vector2(0.02, 0.03), Vector2(-0.01, 0.04), Vector2(-0.03, 0.01), Vector2(-0.055, -0.03)],
	"tarsals": [Vector2(-0.03, 0.0), Vector2(-0.032, 0.034), Vector2(0.03, 0.03), Vector2(0.02, -0.01)],
}

# Tapered limb profiles: [t, front half-depth, back half-depth] (H fractions).
const PROFILE := {
	"thigh": [Vector3(0, 0.05, 0.05), Vector3(0.3, 0.052, 0.046), Vector3(0.7, 0.04, 0.036), Vector3(1, 0.029, 0.027)],
	"shin": [Vector3(0, 0.027, 0.029), Vector3(0.25, 0.026, 0.04), Vector3(0.6, 0.021, 0.027), Vector3(1, 0.017, 0.019)],
	"upperarm": [Vector3(0, 0.032, 0.03), Vector3(0.4, 0.031, 0.029), Vector3(1, 0.022, 0.022)],
	"forearm": [Vector3(0, 0.022, 0.024), Vector3(0.3, 0.025, 0.024), Vector3(1, 0.016, 0.016)],
	"hand": [Vector3(0, 0.015, 0.013), Vector3(0.4, 0.018, 0.012), Vector3(0.75, 0.012, 0.009), Vector3(1, 0.006, 0.006)],
}

const LAYER_HP := {   # cloth, skin, muscle, bone
	"head": [0.0, 10.0, 12.0, 26.0], "chest": [12.0, 10.0, 40.0, 90.0], "abdomen": [12.0, 10.0, 35.0, 80.0],
	"pelvis": [14.0, 10.0, 40.0, 90.0], "upperarm": [8.0, 8.0, 18.0, 26.0], "forearm": [8.0, 8.0, 14.0, 20.0],
	"hand": [0.0, 6.0, 8.0, 12.0], "thigh": [10.0, 8.0, 24.0, 34.0], "shin": [10.0, 8.0, 16.0, 24.0],
	"foot": [18.0, 6.0, 10.0, 16.0],
}
const CLOTH_SLOT := {"chest": "shirt", "abdomen": "shirt", "upperarm": "shirt", "forearm": "shirt",
	"pelvis": "pants", "thigh": "pants", "shin": "pants", "foot": "boots", "hand": "gloves"}

const SKIN_COLOR := Color(0.78, 0.6, 0.5)
const MUSCLE := Color(0.55, 0.06, 0.07)
const MUSCLE_DARK := Color(0.32, 0.02, 0.03)
const BONE := Color(0.9, 0.87, 0.78)
const BONE_DARK := Color(0.62, 0.58, 0.5)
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

static func _shape(key: String) -> PackedVector2Array:
	return outline(key)   # detail polygons share the px cache

## Draws one segment onto canvas item `ci` in its local space (xf = extra transform for the player rig).
## state = {"hp": [cloth, skin, muscle, bone], "wounds": [{pos, r, exit, bone, seed}]} or null (undamaged).
static func draw_segment(ci: CanvasItem, kind: String, facing: float, palette: Dictionary, state, shade: float,
		xf := Transform2D.IDENTITY) -> void:
	var maxhp: Array = LAYER_HP[kind]
	var stage := 0   # 0 clothed, 1 skin, 2 muscle, 3 bone
	if state != null:
		while stage < 3 and state["hp"][stage] <= 0.0:
			stage += 1
	if stage == 0 and maxhp[0] <= 0.0:
		stage = 1
	var sh := Color(shade, shade, shade)
	var skin: Color = palette.get("skin", SKIN_COLOR) * sh
	var cloth: Color = palette.get(CLOTH_SLOT.get(kind, "skin"), palette.get("skin", SKIN_COLOR)) * sh
	var poly := outline(kind)
	ci.draw_set_transform_matrix(xf * Transform2D(0.0, Vector2(facing, 1.0), 0.0, Vector2.ZERO))
	match stage:
		0:
			ci.draw_colored_polygon(poly, cloth)
			_cloth_detail(ci, kind, cloth.darkened(0.3))
		1:
			ci.draw_colored_polygon(poly, skin)
			if maxhp[0] > 0.0:
				_tatters(ci, kind, cloth.darkened(0.15))
		2:
			ci.draw_colored_polygon(poly, MUSCLE * sh)
			_striations(ci, kind, MUSCLE_DARK * sh)
			var closed := poly.duplicate()
			closed.append(poly[0])
			ci.draw_polyline(closed, skin, 1.2)
		3:
			var c := Vector2.ZERO
			for p in poly:
				c += p
			c /= poly.size()
			var inner := PackedVector2Array()
			for p in poly:
				inner.append(c + (p - c) * 0.85)
			ci.draw_colored_polygon(inner, MUSCLE_DARK * sh)
			draw_bones(ci, kind, sh)
	if kind == "head" and stage <= 1:
		_head_detail(ci, palette, sh)
	if state != null:
		for w in state["wounds"]:
			_wound(ci, w, stage, sh, skin)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)

static func _len(kind: String) -> float:
	return outline(kind)[8].y   # distal end of a limb profile

static func _cloth_detail(ci: CanvasItem, kind: String, d: Color) -> void:
	match kind:
		"chest": ci.draw_line(Vector2(0.03, -0.15) * H, Vector2(0.06, -0.06) * H, d, 1.0)
		"abdomen": ci.draw_line(Vector2(-0.044, -0.004) * H, Vector2(0.052, -0.004) * H, d.darkened(0.3), 2.0)
		"foot": ci.draw_line(Vector2(-0.034, 0.036) * H, Vector2(0.11, 0.036) * H, Color(0.02, 0.02, 0.02), 2.0)
		"thigh", "shin": ci.draw_line(Vector2(0.0, 0.1 * H), Vector2(0.0, _len(kind) * 0.9), d, 0.8)

## Remnants of torn clothing near the proximal end of the segment.
static func _tatters(ci: CanvasItem, kind: String, c: Color) -> void:
	var key := kind + "_tatter"
	if not _cache.has(key):
		var base := outline(kind)
		var ymin := INF
		var ymax := -INF
		for p in base:
			ymin = minf(ymin, p.y)
			ymax = maxf(ymax, p.y)
		var torso := kind == "chest" or kind == "abdomen"
		var cut := lerpf(ymin, ymax, 0.75 if torso else 0.3)
		var up := torso or kind == "pelvis"
		var top := PackedVector2Array()
		for p in base:
			if (p.y > cut) == up and p.y != cut:
				top.append(p)
		_cache[key] = Geometry2D.convex_hull(top) if top.size() >= 3 else PackedVector2Array()
	var hl: PackedVector2Array = _cache[key]
	if hl.size() >= 3:
		ci.draw_colored_polygon(hl, c)

static func _striations(ci: CanvasItem, kind: String, c: Color) -> void:
	match kind:
		"thigh", "shin", "upperarm", "forearm":
			var L := _len(kind)
			for i in 3:
				var x := (i - 1) * 0.012 * H
				ci.draw_line(Vector2(x, L * 0.15), Vector2(x * 0.6, L * 0.85), c, 1.0)
		"chest":
			for i in 4:
				var y := -0.03 * H - i * 0.028 * H
				ci.draw_line(Vector2(-0.05 * H, y), Vector2(0.06 * H, y - 0.01 * H), c, 1.0)
		"abdomen":
			for i in 3:
				var y := -0.02 * H - i * 0.03 * H
				ci.draw_line(Vector2(0.01 * H, y), Vector2(0.055 * H, y), c, 1.2)

static func _head_detail(ci: CanvasItem, palette: Dictionary, sh: Color) -> void:
	ci.draw_colored_polygon(_shape("hair"), palette.get("hair", Color(0.12, 0.08, 0.05)) * sh)
	if palette.has("helmet"):
		var hc: Color = palette["helmet"] * sh
		ci.draw_circle(Vector2(0.004, -0.122) * H, 0.05 * H, hc)
		ci.draw_line(Vector2(-0.05, -0.11) * H, Vector2(0.07, -0.112) * H, hc.darkened(0.3), 2.0)
	ci.draw_circle(Vector2(0.05, -0.1) * H, 1.2, Color(0.05, 0.03, 0.03))
	ci.draw_line(Vector2(0.006, -0.09) * H, Vector2(0.014, -0.1) * H, (palette.get("skin", SKIN_COLOR) as Color).darkened(0.35) * sh, 1.0)

static func _wound(ci: CanvasItem, w: Dictionary, stage: int, sh: Color, skin: Color) -> void:
	var p: Vector2 = w["pos"]
	var r: float = w["r"] * (1.8 if w["exit"] else 1.0)
	if stage == 0:
		ci.draw_circle(p, r * 1.5, skin.darkened(0.2))   # torn cloth reveals skin
	if stage <= 1:
		ci.draw_circle(p, r * 1.1, MUSCLE * sh)          # skin opened, muscle
	if w["bone"]:
		ci.draw_circle(p, r * 0.75, BONE * sh)           # bone visible at wound
	ci.draw_circle(p, r * 0.5, WOUND)
	if w["exit"]:
		for k in 5:
			var a: float = w["seed"] + k * 1.3
			ci.draw_line(p, p + Vector2(cos(a), sin(a)) * r * 1.6, MUSCLE_DARK * sh, 1.2)

## Simplified anatomically-shaped bones per segment (skull, ribs, vertebrae, pelvis, long bones).
static func draw_bones(ci: CanvasItem, kind: String, sh: Color) -> void:
	var b := BONE * sh
	var bd := BONE_DARK * sh
	match kind:
		"head":
			ci.draw_circle(Vector2(0.004, -0.102) * H, 0.049 * H, b)       # cranium
			ci.draw_colored_polygon(_shape("jaw"), b)
			ci.draw_circle(Vector2(0.036, -0.098) * H, 0.012 * H, Color(0.08, 0.02, 0.02))  # orbit
			ci.draw_circle(Vector2(0.05, -0.08) * H, 0.005 * H, Color(0.08, 0.02, 0.02))    # nasal
			for i in 3:
				ci.draw_rect(Rect2(Vector2(-0.02, -0.012 * i - 0.012) * H, Vector2(0.016, 0.009) * H), bd)
		"chest":
			for i in 6:
				ci.draw_rect(Rect2(Vector2(-0.057 * H, -0.008 * H - i * 0.024 * H), Vector2(0.014, 0.018) * H), bd)
			for i in 6:
				var pts := PackedVector2Array()
				for k in 7:
					var t := k / 6.0
					pts.append(Vector2(lerpf(-0.045, 0.058, t), -0.03 - i * 0.02 + sin(t * PI) * 0.012 + t * 0.018) * H)
				ci.draw_polyline(pts, b, 2.2)
			ci.draw_line(Vector2(0.062, -0.13) * H, Vector2(0.06, -0.04) * H, b, 3.0)    # sternum
			ci.draw_line(Vector2(-0.03, -0.145) * H, Vector2(0.05, -0.15) * H, b, 2.0)   # clavicle
		"abdomen":
			for i in 5:
				var y := -0.004 * H - i * 0.021 * H
				ci.draw_rect(Rect2(Vector2(-0.039 * H, y - 0.016 * H), Vector2(0.022, 0.016) * H), b)
				ci.draw_line(Vector2(-0.038 * H, y - 0.008 * H), Vector2(-0.048 * H, y - 0.01 * H), bd, 2.0)
		"pelvis":
			ci.draw_colored_polygon(_shape("ilium"), b)
			ci.draw_circle(Vector2.ZERO, 0.018 * H, bd)   # acetabulum / femoral head
			ci.draw_circle(Vector2(0.0, 0.025) * H, 0.01 * H, Color(0.15, 0.02, 0.02))  # obturator
		"thigh":
			_long_bone(ci, Vector2.ZERO, Vector2(0, _len(kind)), 0.012 * H, 0.022 * H, 0.024 * H, b)
			ci.draw_circle(Vector2(0.008 * H, 0.0), 0.017 * H, b)   # femoral head/neck
		"shin":
			var L := _len(kind)
			_long_bone(ci, Vector2(0.006 * H, 0), Vector2(0.004 * H, L), 0.01 * H, 0.022 * H, 0.016 * H, b)  # tibia
			ci.draw_line(Vector2(-0.012 * H, 0.03 * H), Vector2(-0.01 * H, L * 0.95), bd, 0.006 * H)        # fibula
			ci.draw_circle(Vector2(0.024 * H, 0.0), 0.009 * H, b)                                          # patella
		"upperarm":
			_long_bone(ci, Vector2.ZERO, Vector2(0, _len(kind)), 0.009 * H, 0.019 * H, 0.017 * H, b)
		"forearm":
			var L := _len(kind)
			ci.draw_line(Vector2(0.006 * H, 0.0), Vector2(0.007 * H, L), b, 0.009 * H)            # radius
			ci.draw_line(Vector2(-0.007 * H, -0.005 * H), Vector2(-0.006 * H, L), bd, 0.008 * H)  # ulna
		"hand":
			var L := _len(kind)
			for i in 3:
				var x := (i - 1) * 0.006 * H
				ci.draw_line(Vector2(x, 0.005 * H), Vector2(x * 0.6, L * 0.95), b, 0.004 * H)
		"foot":
			ci.draw_colored_polygon(_shape("tarsals"), b)
			for i in 3:
				ci.draw_line(Vector2(0.025, 0.018 + i * 0.006) * H, Vector2(0.11, 0.03 + i * 0.002) * H, bd, 0.005 * H)

static func _long_bone(ci: CanvasItem, a: Vector2, b: Vector2, shaft: float, r_top: float, r_bot: float, c: Color) -> void:
	ci.draw_line(a, b, c, shaft * 2.0)
	ci.draw_circle(a, r_top * 0.7, c)
	ci.draw_circle(b + Vector2(r_bot * 0.4, 0), r_bot * 0.55, c)
	ci.draw_circle(b - Vector2(r_bot * 0.4, 0), r_bot * 0.55, c)
