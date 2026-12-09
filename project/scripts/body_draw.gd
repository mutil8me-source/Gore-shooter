class_name BodyDraw
extends RefCounted
## Procedural side-profile body shapes + layered damage rendering.
## All shapes are authored in H fractions (see SkeletonDef) and cached in px.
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
	"head": [0.0, 10.0, 12.0, 26.0],
	"chest": [12.0, 10.0, 40.0, 90.0],
	"abdomen": [12.0, 10.0, 35.0, 80.0],
	"pelvis": [14.0, 10.0, 40.0, 90.0],
	"upperarm": [8.0, 8.0, 18.0, 26.0],
	"forearm": [8.0, 8.0, 14.0, 20.0],
	"hand": [0.0, 6.0, 8.0, 12.0],
	"thigh": [10.0, 8.0, 24.0, 34.0],
	"shin": [10.0, 8.0, 16.0, 24.0],
	"foot": [18.0, 6.0, 10.0, 16.0],
}

const SKIN_COLOR := Color(0.78, 0.6, 0.5)
const MUSCLE := Color(0.55, 0.06, 0.07)
const MUSCLE_DARK := Color(0.32, 0.02, 0.03)
const BONE := Color(0.9, 0.87, 0.78)
const BONE_DARK := Color(0.62, 0.58, 0.5)
const WOUND := Color(0.18, 0.0, 0.01)

static var _cache := {}

static func outline(kind: String, length_h: float) -> PackedVector2Array:
	var key := kind
	if _cache.has(key):
		return _cache[key]
	var pts := PackedVector2Array()
	if POLY.has(kind):
		for p in POLY[kind]:
			pts.append(p * H)
	else:
		var prof: Array = PROFILE[kind]
		var L := length_h * H
		var front := PackedVector2Array()
		var back := PackedVector2Array()
		for i in range(9):
			var t := i / 8.0
			var fw := _sample(prof, t, 1) * H
			var bw := _sample(prof, t, 2) * H
			front.append(Vector2(fw, t * L))
			back.append(Vector2(-bw, t * L))
		# front side top->bottom, rounded distal cap, back side bottom->top, rounded proximal cap
		for p in front:
			pts.append(p)
		var r_end := (_sample(prof, 1.0, 1) + _sample(prof, 1.0, 2)) * 0.5 * H
		for k in range(1, 5):
			var a := PI * k / 5.0
			pts.append(Vector2(cos(a) * r_end, L + sin(a) * r_end * 0.8))
		for i in range(back.size() - 1, -1, -1):
			pts.append(back[i])
		var r0 := (_sample(prof, 0.0, 1) + _sample(prof, 0.0, 2)) * 0.5 * H
		for k in range(1, 5):
			var a := PI + PI * k / 5.0
			pts.append(Vector2(cos(a) * r0, sin(a) * r0 * 0.7))
	_cache[key] = pts
	return pts

static func hull(kind: String, length_h: float) -> PackedVector2Array:
	var key := kind + "_hull"
	if _cache.has(key):
		return _cache[key]
	var h := Geometry2D.convex_hull(outline(kind, length_h))
	if h.size() > 1 and h[0] == h[h.size() - 1]:
		h.remove_at(h.size() - 1)
	_cache[key] = h
	return h

static func _sample(prof: Array, t: float, idx: int) -> float:
	for i in range(prof.size() - 1):
		var a: Vector3 = prof[i]
		var b: Vector3 = prof[i + 1]
		if t <= b.x:
			var u := (t - a.x) / maxf(0.0001, b.x - a.x)
			return lerp(a[idx], b[idx], smoothstep(0.0, 1.0, u))
	var last: Vector3 = prof[prof.size() - 1]
	return last[idx]

static func mirror(pts: PackedVector2Array, facing: float) -> PackedVector2Array:
	if facing > 0.0:
		return pts
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in range(pts.size()):
		out[i] = Vector2(-pts[i].x, pts[i].y)
	# keep winding consistent
	out.reverse()
	return out

static func scaled(pts: PackedVector2Array, s: float, centre: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(centre + (p - centre) * s)
	return out

static func centroid(pts: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in pts:
		c += p
	return c / maxi(1, pts.size())

static func cloth_color_for(kind: String, palette: Dictionary) -> Color:
	match kind:
		"chest", "abdomen", "upperarm", "forearm":
			return palette.get("shirt", Color(0.3, 0.32, 0.22))
		"pelvis", "thigh", "shin":
			return palette.get("pants", Color(0.2, 0.2, 0.22))
		"foot":
			return palette.get("boots", Color(0.08, 0.07, 0.07))
		"hand":
			return palette.get("gloves", palette.get("skin", SKIN_COLOR))
	return palette.get("skin", SKIN_COLOR)

## Draws one segment onto canvas item `ci` in its local space.
## state = {"hp": [cloth, skin, muscle, bone] current, "max": [...], "wounds": [ {pos, r, exit} ]}
static func draw_segment(ci: CanvasItem, kind: String, length_h: float, facing: float,
		palette: Dictionary, state, shade: float, xf: Transform2D = Transform2D.IDENTITY) -> void:
	var base := outline(kind, length_h)
	var skin: Color = palette.get("skin", SKIN_COLOR)
	var cloth := cloth_color_for(kind, palette)
	var stage := 0   # 0 clothed, 1 skin, 2 muscle, 3 bone
	var maxhp: Array = LAYER_HP[kind]
	if state != null:
		var hp: Array = state["hp"]
		stage = 0
		for i in range(3):
			if hp[i] <= 0.0:
				stage = i + 1
			else:
				break
	elif maxhp[0] <= 0.0:
		stage = 1
	if stage == 0 and maxhp[0] <= 0.0:
		stage = 1
	var sh := Color(shade, shade, shade, 1.0)
	ci.draw_set_transform_matrix(xf)
	var poly := mirror(base, facing)
	match stage:
		0:
			ci.draw_colored_polygon(poly, cloth * sh)
			_draw_cloth_detail(ci, kind, length_h, facing, cloth * sh)
		1:
			ci.draw_colored_polygon(poly, skin * sh)
			if maxhp[0] > 0.0:
				_draw_tatters(ci, kind, length_h, facing, cloth * sh)
		2:
			ci.draw_colored_polygon(poly, MUSCLE * sh)
			_draw_striations(ci, kind, length_h, facing, sh)
			ci.draw_polyline(_closed(poly), skin * sh, 1.2)
		3:
			ci.draw_colored_polygon(scaled(poly, 0.85, centroid(poly)), MUSCLE_DARK * sh)
			draw_bones(ci, kind, length_h, facing, sh)
	if kind == "head" and stage <= 1:
		_draw_head_detail(ci, facing, palette, sh)
	if state != null:
		for w in state["wounds"]:
			_draw_wound(ci, w, facing, stage, sh, skin)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)

static func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var q := p.duplicate()
	if q.size() > 0:
		q.append(q[0])
	return q

static func _f(v: Vector2, facing: float) -> Vector2:
	return Vector2(v.x * facing, v.y)

static func _draw_cloth_detail(ci: CanvasItem, kind: String, length_h: float, facing: float, c: Color) -> void:
	var d := c.darkened(0.3)
	match kind:
		"chest":
			ci.draw_line(_f(Vector2(0.03, -0.15) * H, facing), _f(Vector2(0.06, -0.06) * H, facing), d, 1.0)
		"abdomen":
			ci.draw_line(_f(Vector2(-0.044, -0.004) * H, facing), _f(Vector2(0.052, -0.004) * H, facing), d.darkened(0.3), 2.0)
		"foot":
			ci.draw_line(_f(Vector2(-0.034, 0.036) * H, facing), _f(Vector2(0.11, 0.036) * H, facing), Color(0.02, 0.02, 0.02), 2.0)
		"thigh", "shin":
			ci.draw_line(_f(Vector2(0.0, 0.1) * H, facing), _f(Vector2(0.0, length_h * 0.9) * H, facing), d, 0.8)

static func _draw_tatters(ci: CanvasItem, kind: String, length_h: float, facing: float, c: Color) -> void:
	# Remnants of torn clothing near the proximal end of the segment.
	var base := outline(kind, length_h)
	var top := PackedVector2Array()
	var ymin := INF
	var ymax := -INF
	for p in base:
		ymin = min(ymin, p.y)
		ymax = max(ymax, p.y)
	var cut: float = lerp(ymin, ymax, 0.3) if kind != "chest" and kind != "abdomen" else lerp(ymin, ymax, 0.75)
	var upward := kind == "chest" or kind == "abdomen" or kind == "pelvis"
	for p in base:
		if (not upward and p.y < cut) or (upward and p.y > cut):
			top.append(p)
	if top.size() >= 3:
		var hl := Geometry2D.convex_hull(top)
		ci.draw_colored_polygon(mirror(hl, facing), c.darkened(0.15))

static func _draw_striations(ci: CanvasItem, kind: String, length_h: float, facing: float, sh: Color) -> void:
	var L := length_h * H
	var c := MUSCLE_DARK * sh
	if kind in ["thigh", "shin", "upperarm", "forearm"]:
		for i in range(3):
			var x := (i - 1) * 0.012 * H
			ci.draw_line(_f(Vector2(x, L * 0.15), facing), _f(Vector2(x * 0.6, L * 0.85), facing), c, 1.0)
	elif kind == "chest":
		for i in range(4):
			var y := -0.03 * H - i * 0.028 * H
			ci.draw_line(_f(Vector2(-0.05 * H, y), facing), _f(Vector2(0.06 * H, y - 0.01 * H), facing), c, 1.0)
	elif kind == "abdomen":
		for i in range(3):
			var y := -0.02 * H - i * 0.03 * H
			ci.draw_line(_f(Vector2(0.01 * H, y), facing), _f(Vector2(0.055 * H, y), facing), c, 1.2)

static func _draw_head_detail(ci: CanvasItem, facing: float, palette: Dictionary, sh: Color) -> void:
	var hair: Color = palette.get("hair", Color(0.12, 0.08, 0.05)) * sh
	var hp := PackedVector2Array([Vector2(0.062, -0.122), Vector2(0.05, -0.14), Vector2(0.026, -0.156), Vector2(-0.012, -0.157),
		Vector2(-0.043, -0.143), Vector2(-0.055, -0.115), Vector2(-0.052, -0.088), Vector2(-0.035, -0.1),
		Vector2(-0.01, -0.13), Vector2(0.03, -0.135)])
	var hpx := PackedVector2Array()
	for p in hp:
		hpx.append(_f(p * H, facing))
	if facing < 0:
		hpx.reverse()
	ci.draw_colored_polygon(hpx, hair)
	if palette.has("helmet"):
		var hc: Color = palette["helmet"] * sh
		ci.draw_circle(_f(Vector2(0.004, -0.122) * H, facing), 0.05 * H, hc)
		ci.draw_line(_f(Vector2(-0.05, -0.11) * H, facing), _f(Vector2(0.07, -0.112) * H, facing), hc.darkened(0.3), 2.0)
	ci.draw_circle(_f(Vector2(0.05, -0.1) * H, facing), 1.2, Color(0.05, 0.03, 0.03))
	ci.draw_line(_f(Vector2(0.006, -0.09) * H, facing), _f(Vector2(0.014, -0.1) * H, facing), (palette.get("skin", SKIN_COLOR) as Color).darkened(0.35) * sh, 1.0)

static func _draw_wound(ci: CanvasItem, w: Dictionary, facing: float, stage: int, sh: Color, skin: Color) -> void:
	var p := _f(w["pos"], facing)
	var r: float = w["r"]
	if w["exit"]:
		r *= 1.8
	if stage == 0:
		ci.draw_circle(p, r * 1.5, skin.darkened(0.2) * sh)   # torn cloth reveals skin
	if stage <= 1:
		ci.draw_circle(p, r * 1.1, MUSCLE * sh)                # skin opened, muscle
	if w.get("bone", false):
		ci.draw_circle(p, r * 0.75, BONE * sh)                 # bone visible at wound
	ci.draw_circle(p, r * 0.5, WOUND)
	if w["exit"]:
		for k in range(5):
			var a: float = w.get("seed", 0.0) + k * 1.3
			ci.draw_line(p, p + Vector2(cos(a), sin(a)) * r * 1.6, MUSCLE_DARK * sh, 1.2)

## Simplified anatomically-shaped bones per segment (skull, ribs, vertebrae, pelvis, long bones).
static func draw_bones(ci: CanvasItem, kind: String, length_h: float, facing: float, sh: Color) -> void:
	var b := BONE * sh
	var bd := BONE_DARK * sh
	var L := length_h * H
	match kind:
		"head":
			ci.draw_circle(_f(Vector2(0.004, -0.102) * H, facing), 0.049 * H, b)       # cranium
			var jaw := PackedVector2Array([Vector2(0.01, -0.07), Vector2(0.06, -0.072), Vector2(0.058, -0.04), Vector2(0.03, -0.036), Vector2(0.0, -0.055)])
			var jp := PackedVector2Array()
			for p in jaw:
				jp.append(_f(p * H, facing))
			if facing < 0:
				jp.reverse()
			ci.draw_colored_polygon(jp, b)
			ci.draw_circle(_f(Vector2(0.036, -0.098) * H, facing), 0.012 * H, Color(0.08, 0.02, 0.02))  # orbit
			ci.draw_circle(_f(Vector2(0.05, -0.08) * H, facing), 0.005 * H, Color(0.08, 0.02, 0.02))     # nasal
			for i in range(3):
				ci.draw_rect(Rect2(_f(Vector2(-0.012, -0.012 * i - 0.012) * H, facing) - Vector2(0.008 * H, 0), Vector2(0.016 * H, 0.009 * H)), bd)
		"chest":
			for i in range(6):
				var y := -0.008 * H - i * 0.024 * H
				ci.draw_rect(Rect2(_f(Vector2(-0.05 * H, y), facing) - Vector2(0.007 * H, 0.0), Vector2(0.014 * H, 0.018 * H)), bd)
			for i in range(6):
				var y0 := -0.03 * H - i * 0.02 * H
				var pts := PackedVector2Array()
				for k in range(7):
					var t := k / 6.0
					pts.append(_f(Vector2(lerp(-0.045, 0.058, t) * H, y0 + sin(t * PI) * 0.012 * H + t * 0.018 * H), facing))
				ci.draw_polyline(pts, b, 2.2)
			ci.draw_line(_f(Vector2(0.062, -0.13) * H, facing), _f(Vector2(0.06, -0.04) * H, facing), b, 3.0)   # sternum
			ci.draw_line(_f(Vector2(-0.03, -0.145) * H, facing), _f(Vector2(0.05, -0.15) * H, facing), b, 2.0)  # clavicle
		"abdomen":
			for i in range(5):
				var y := -0.004 * H - i * 0.021 * H
				ci.draw_rect(Rect2(_f(Vector2(-0.028 * H, y), facing) - Vector2(0.011 * H, 0.016 * H), Vector2(0.022 * H, 0.016 * H)), b)
				ci.draw_line(_f(Vector2(-0.038 * H, y - 0.008 * H), facing), _f(Vector2(-0.048 * H, y - 0.01 * H), facing), bd, 2.0)
		"pelvis":
			var il := PackedVector2Array([Vector2(-0.04, -0.075), Vector2(0.035, -0.07), Vector2(0.04, -0.04), Vector2(0.015, -0.01),
				Vector2(0.02, 0.03), Vector2(-0.01, 0.04), Vector2(-0.03, 0.01), Vector2(-0.055, -0.03)])
			var ip := PackedVector2Array()
			for p in il:
				ip.append(_f(p * H, facing))
			if facing < 0:
				ip.reverse()
			ci.draw_colored_polygon(ip, b)
			ci.draw_circle(Vector2.ZERO, 0.018 * H, bd)   # acetabulum / femoral head
			ci.draw_circle(_f(Vector2(0.0, 0.025) * H, facing), 0.01 * H, Color(0.15, 0.02, 0.02))  # obturator
		"thigh":
			_long_bone(ci, Vector2.ZERO, Vector2(0, L), 0.012 * H, 0.022 * H, 0.024 * H, b, facing)
			ci.draw_circle(_f(Vector2(0.008 * H, 0.0), facing), 0.017 * H, b)   # femoral head/neck
		"shin":
			_long_bone(ci, Vector2(0.006 * H, 0), Vector2(0.004 * H, L), 0.01 * H, 0.022 * H, 0.016 * H, b, facing)  # tibia
			ci.draw_line(_f(Vector2(-0.012 * H, 0.03 * H), facing), _f(Vector2(-0.01 * H, L * 0.95), facing), bd, 0.006 * H)  # fibula
			ci.draw_circle(_f(Vector2(0.024 * H, 0.0), facing), 0.009 * H, b)  # patella
		"upperarm":
			_long_bone(ci, Vector2.ZERO, Vector2(0, L), 0.009 * H, 0.019 * H, 0.017 * H, b, facing)
		"forearm":
			ci.draw_line(_f(Vector2(0.006 * H, 0.0), facing), _f(Vector2(0.007 * H, L), facing), b, 0.009 * H)   # radius
			ci.draw_line(_f(Vector2(-0.007 * H, -0.005 * H), facing), _f(Vector2(-0.006 * H, L), facing), bd, 0.008 * H)  # ulna
		"hand":
			for i in range(3):
				var x := (i - 1) * 0.006 * H
				ci.draw_line(_f(Vector2(x, 0.005 * H), facing), _f(Vector2(x * 0.6, L * 0.95), facing), b, 0.004 * H)
		"foot":
			var fp := PackedVector2Array([Vector2(-0.03, 0.0), Vector2(-0.032, 0.034), Vector2(0.03, 0.03), Vector2(0.02, -0.01)])
			var fpp := PackedVector2Array()
			for p in fp:
				fpp.append(_f(p * H, facing))
			if facing < 0:
				fpp.reverse()
			ci.draw_colored_polygon(fpp, b)
			for i in range(3):
				ci.draw_line(_f(Vector2(0.025, 0.018 + i * 0.006) * H, facing), _f(Vector2(0.11, 0.03 + i * 0.002) * H, facing), bd, 0.005 * H)

static func _long_bone(ci: CanvasItem, a: Vector2, b2: Vector2, shaft: float, r_top: float, r_bot: float, c: Color, facing: float) -> void:
	ci.draw_line(_f(a, facing), _f(b2, facing), c, shaft * 2.0)
	ci.draw_circle(_f(a, facing), r_top * 0.7, c)
	ci.draw_circle(_f(b2 + Vector2(r_bot * 0.4, 0), facing), r_bot * 0.55, c)
	ci.draw_circle(_f(b2 - Vector2(r_bot * 0.4, 0), facing), r_bot * 0.55, c)
