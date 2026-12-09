class_name Anatomy
extends RefCounted
## Internal anatomy per segment kind (facing-right local frame, H fractions):
## bones the bullet can strike and organs it can tear, plus tissue constants.
## trace() lists what a straight bullet path crosses, ordered along the path.

const H := SkeletonDef.H
enum { CAPSULE, RING, SHELL }          # bone shapes
enum { BONE, ORGAN }                   # trace event types
enum { NONE, BRAIN, HEART, LUNG, GUT }  # organs

## Energy (J) a bone absorbs when a bullet breaks through it (cortical bone fracture work,
## order-of-magnitude values; a 5.56 mm bullet carries ~1650 J).
## kind: [[shape, data..., absorb J, spine?]]
##   CAPSULE: a, b, radius   RING: centre, radius (skull shell)   SHELL: polygon (rib cage wall)
const BONES := {
	"head": [[RING, Vector2(0.004, -0.102), 0.049, 120.0, false],
		[CAPSULE, Vector2(-0.01, 0.0), Vector2(-0.012, -0.045), 0.009, 120.0, true]],      # cervical spine
	"chest": [[SHELL, [Vector2(0.06, -0.03), Vector2(0.066, -0.08), Vector2(0.056, -0.12), Vector2(0.03, -0.142),
		Vector2(-0.015, -0.148), Vector2(-0.046, -0.128), Vector2(-0.052, -0.085), Vector2(-0.046, -0.03)], 50.0, false],
		[CAPSULE, Vector2(-0.05, 0.0), Vector2(-0.05, -0.15), 0.009, 150.0, true]],          # thoracic spine
	"abdomen": [[CAPSULE, Vector2(-0.028, 0.0), Vector2(-0.028, -0.105), 0.011, 150.0, true]],   # lumbar spine
	"pelvis": [[SHELL, [Vector2(-0.04, -0.075), Vector2(0.035, -0.07), Vector2(0.04, -0.04), Vector2(0.015, -0.01),
		Vector2(0.02, 0.03), Vector2(-0.01, 0.04), Vector2(-0.03, 0.01), Vector2(-0.055, -0.03)], 200.0, true]],
	"thigh": [[CAPSULE, Vector2(0.004, 0.0), Vector2(0.0, 0.245), 0.013, 300.0, false]],     # femur
	"shin": [[CAPSULE, Vector2(0.006, 0.0), Vector2(0.004, 0.246), 0.011, 220.0, false]],    # tibia
	"upperarm": [[CAPSULE, Vector2(0.0, 0.0), Vector2(0.0, 0.186), 0.010, 180.0, false]],    # humerus
	"forearm": [[CAPSULE, Vector2(0.0, 0.0), Vector2(0.0, 0.146), 0.011, 120.0, false]],     # radius + ulna
	"hand": [[CAPSULE, Vector2(0.0, 0.005), Vector2(0.0, 0.1), 0.008, 50.0, false]],
	"foot": [[CAPSULE, Vector2(-0.02, 0.012), Vector2(0.09, 0.03), 0.012, 60.0, false]],
}
## kind: [[organ, centre, radii (ellipse)]]. Organs inside the skull / rib cage are reached only
## through the bone shell (trace order), so intact bone protects them.
const ORGANS := {
	"head": [[BRAIN, Vector2(0.004, -0.104), Vector2(0.043, 0.04)]],
	"chest": [[HEART, Vector2(0.026, -0.06), Vector2(0.022, 0.024)], [LUNG, Vector2(0.002, -0.088), Vector2(0.046, 0.046)]],
	"abdomen": [[GUT, Vector2(0.022, -0.05), Vector2(0.032, 0.05)]],
}
## Lateral extent of each structure across the body (the axis the 2D view hides),
## as a band of the normalised lateral coordinate z in [-1, 1] (body edge = +-1,
## + = the subject's left). Each bullet path gets one z; a structure is only on
## the path when z falls in its band (e.g. the spine is hit by ~12% of chest shots).
const BONE_LAT := {"head": [Vector2(-0.95, 0.95), Vector2(-0.2, 0.2)], "chest": [Vector2(-0.95, 0.95), Vector2(-0.12, 0.12)],
	"abdomen": [Vector2(-0.15, 0.15)], "pelvis": [Vector2(-0.9, 0.9)]}
const LIMB_LAT := Vector2(-0.35, 0.35)     # long bones sit in the middle third of a limb
const ORGAN_LAT := {BRAIN: Vector2(-0.85, 0.85), HEART: Vector2(-0.15, 0.5), LUNG: Vector2(-0.9, 0.9), GUT: Vector2(-0.8, 0.8)}

## Soft-tissue velocity e-folding length (m): v *= exp(-path / L). Lung is mostly air.
const FLESH_L := 0.45
const LUNG_L := 1.2
const ORGAN_COLOR := {NONE: Color(0.18, 0.0, 0.01), BRAIN: Color(0.8, 0.66, 0.66), HEART: Color(0.35, 0.02, 0.04),
	LUNG: Color(0.86, 0.48, 0.52), GUT: Color(0.7, 0.38, 0.36)}
const SPLITTABLE := ["upperarm", "forearm", "hand", "thigh", "shin", "head"]

static var _bones := {}    # kind -> data converted to px (cached)

static func bones(kind: String) -> Array:
	if not _bones.has(kind):
		var out := []
		for b in BONES.get(kind, []):
			var c: Array = b.duplicate(true)
			match c[0]:
				CAPSULE:
					c[1] *= H
					c[2] *= H
					c[3] *= H
				RING:
					c[1] *= H
					c[2] *= H
				SHELL:
					var poly := PackedVector2Array()
					for p in c[1]:
						poly.append(p * H)
					c[1] = poly
			out.append(c)
		_bones[kind] = out
	return _bones[kind]

## Events along the path a->b (local px): [distance from a, BONE, bone index, point] and
## [distance, ORGAN, organ id, enter?]. Sorted by distance.
static func trace(kind: String, a: Vector2, b: Vector2, z: float) -> Array:
	var ev := []
	var d := b - a
	var len := d.length()
	if len < 0.01:
		return ev
	var u := d / len
	var bl := bones(kind)
	var lat: Array = BONE_LAT.get(kind, [])
	for i in bl.size():
		var bone: Array = bl[i]
		var band: Vector2 = lat[i] if i < lat.size() else LIMB_LAT
		if z < band.x or z > band.y:
			continue
		match bone[0]:
			CAPSULE:
				var pq := Geometry2D.get_closest_points_between_segments(a, b, bone[1], bone[2])
				if pq[0].distance_to(pq[1]) <= bone[3]:
					ev.append([maxf(0.0, (pq[0] - a).dot(u) - bone[3]), BONE, i, pq[0]])
			RING:
				for t in _circle_hits(a, u, len, bone[1], Vector2(bone[2], bone[2])):
					ev.append([t, BONE, i, a + u * t])
			SHELL:
				var poly: PackedVector2Array = bone[1]
				for k in poly.size():
					var x = Geometry2D.segment_intersects_segment(a, b, poly[k], poly[(k + 1) % poly.size()])
					if x != null:
						ev.append([(x - a).dot(u), BONE, i, x])
	for o in ORGANS.get(kind, []):
		var band: Vector2 = ORGAN_LAT[o[0]]
		if o[0] == LUNG and absf(z) < 0.12:
			continue   # mediastinum between the lungs
		if z < band.x or z > band.y:
			continue
		var hits := _circle_hits(a, u, len, o[1] * H, o[2] * H)
		var inside := _in_ellipse(a, o[1] * H, o[2] * H)
		if inside:
			ev.append([0.0, ORGAN, o[0], true])
		for t in hits:
			inside = not inside
			ev.append([t, ORGAN, o[0], inside])
	ev.sort_custom(func(x, y): return x[0] < y[0])
	return ev

## Distances along a + u*t (0..len) where it crosses an axis-aligned ellipse.
static func _circle_hits(a: Vector2, u: Vector2, len: float, c: Vector2, r: Vector2) -> Array:
	var p := (a - c) / r
	var v := u / r
	var A := v.dot(v)
	var B := 2.0 * p.dot(v)
	var C := p.dot(p) - 1.0
	var disc := B * B - 4.0 * A * C
	var out := []
	if disc > 0.0:
		var s := sqrt(disc)
		for t in [(-B - s) / (2.0 * A), (-B + s) / (2.0 * A)]:
			if t > 0.0 and t < len:
				out.append(t)
	return out

static func _in_ellipse(p: Vector2, c: Vector2, r: Vector2) -> bool:
	return ((p - c) / r).length_squared() < 1.0
