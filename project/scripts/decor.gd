class_name Decor
extends RefCounted
## Static room fixtures (drawn once into the room's canvas item). Low ones are
## solid (become level rects: you can stand on them, bullets and blood hit them);
## tall ones stand against the back wall and you pass in front of them.
## KINDS: [width m, height m, bottom m above the floor, solid height m (0 = background)]

const PPM := SkeletonDef.PPM
const KINDS := {
	"car": [4.4, 1.45, 0.0, 1.0], "workbench": [2.0, 0.9, 0.0, 0.9], "toolboard": [1.6, 0.9, 1.2, 0.0],
	"cans": [0.9, 0.45, 0.0, 0.0], "pipes": [6.0, 0.14, 2.6, 0.0], "boiler": [1.2, 2.0, 0.0, 0.0],
	"tank": [0.6, 1.6, 0.0, 0.0], "shelves": [2.0, 2.0, 0.0, 0.0], "generator": [1.6, 1.0, 0.0, 1.0],
	"racks": [2.0, 2.0, 0.0, 0.0], "washer": [0.62, 0.85, 0.0, 0.85], "dryer": [0.62, 0.85, 0.0, 0.85],
	"basin": [0.5, 0.9, 0.0, 0.0], "counter": [2.4, 0.9, 0.0, 0.9], "stove": [0.6, 0.9, 0.0, 0.9],
	"upper": [2.4, 0.7, 1.5, 0.0], "fridge": [0.8, 1.8, 0.0, 0.0], "painting": [0.8, 0.6, 1.4, 0.0],
	"window": [1.1, 1.2, 0.9, 0.0], "sideboard": [1.6, 0.85, 0.0, 0.85], "planter": [0.8, 1.0, 0.0, 1.0],
	"reception": [3.0, 1.1, 0.0, 1.1], "railing": [5.0, 1.0, 3.3, 0.0], "plant": [0.5, 1.3, 0.0, 0.0],
	"clock": [0.5, 2.0, 0.0, 0.0], "coatrack": [0.5, 1.8, 0.0, 0.0], "console": [1.0, 0.8, 0.0, 0.0],
	"rug": [3.0, 0.02, 0.0, 0.0], "sofa": [2.0, 0.85, 0.0, 0.45], "armchair": [0.9, 0.85, 0.0, 0.45],
	"fireplace": [1.6, 1.2, 0.0, 0.0], "tv": [1.2, 0.7, 1.1, 0.0], "piano": [1.6, 1.0, 0.0, 1.0],
	"tub": [1.5, 0.6, 0.0, 0.6], "toilet": [0.45, 0.8, 0.0, 0.0], "bookwall": [3.5, 2.8, 0.0, 0.0],
	"desk_s": [1.4, 0.8, 0.0, 0.8], "toys": [0.8, 0.4, 0.0, 0.0], "shower": [0.9, 2.1, 0.0, 0.0],
	"cabinet": [0.5, 1.3, 0.0, 0.0], "treadmill": [1.8, 1.3, 0.0, 0.35], "weights": [1.2, 1.1, 0.0, 0.0],
	"bag": [0.4, 1.0, 1.0, 0.0],
}

## Rect (px, room space, y up = negative) of fixture f = [kind, x, (w)]; bookwall/railing on a
## platform use the room's platform height via `base`.
static func rect(f: Array, base := 0.0) -> Rect2:
	var d: Array = KINDS[f[0]]
	var w: float = f[2] if f.size() > 2 else d[0]
	var y0: float = d[2] + base
	return Rect2(f[1] * PPM, -(y0 + d[1]) * PPM, w * PPM, d[1] * PPM)

## Solid part (px) or an empty rect.
static func solid(f: Array) -> Array[Rect2]:
	var d: Array = KINDS[f[0]]
	var r := rect(f)
	if f[0] == "car":   # body + cabin
		return [Rect2(r.position.x, -1.0 * PPM, r.size.x, 1.0 * PPM), Rect2(r.position.x + 1.0 * PPM, r.position.y, 2.4 * PPM, 0.45 * PPM)]
	if d[3] <= 0.0:
		return []
	return [Rect2(r.position.x, -d[3] * PPM, r.size.x, d[3] * PPM)]

static func draw(ci: CanvasItem, f: Array) -> void:
	var r := rect(f)
	var p := r.position
	var s := r.size
	var e := r.end
	var dark := Color(0.12, 0.12, 0.13)
	match f[0]:
		"car":
			var body := Color(0.45, 0.08, 0.08)
			ci.draw_rect(Rect2(p.x, -1.0 * PPM, s.x, 0.7 * PPM), body)
			ci.draw_colored_polygon(PackedVector2Array([Vector2(p.x + 0.7 * PPM, -1.0 * PPM), Vector2(p.x + 1.3 * PPM, p.y),
				Vector2(p.x + 3.1 * PPM, p.y), Vector2(p.x + 3.6 * PPM, -1.0 * PPM)]), body.darkened(0.1))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(p.x + 1.0 * PPM, -1.0 * PPM), Vector2(p.x + 1.4 * PPM, p.y + 5),
				Vector2(p.x + 3.0 * PPM, p.y + 5), Vector2(p.x + 3.4 * PPM, -1.0 * PPM)]), Color(0.3, 0.4, 0.5))
			for wx in [0.85, 3.55]:
				ci.draw_circle(Vector2(p.x + wx * PPM, -0.32 * PPM), 0.32 * PPM, dark)
				ci.draw_circle(Vector2(p.x + wx * PPM, -0.32 * PPM), 0.15 * PPM, Color(0.6, 0.6, 0.6))
			ci.draw_rect(Rect2(e.x - 8, -0.8 * PPM, 8, 6), Color(1, 0.9, 0.6))
		"workbench", "desk_s":
			ci.draw_rect(Rect2(p, Vector2(s.x, 6)), Color(0.45, 0.3, 0.18))
			ci.draw_rect(Rect2(p.x + 4, p.y + 6, s.x - 8, s.y - 6), Color(0.3, 0.2, 0.12))
			ci.draw_rect(Rect2(p.x + 10, p.y + 14, s.x * 0.4, s.y * 0.35), Color(0.36, 0.25, 0.15))
		"toolboard":
			ci.draw_rect(r, Color(0.55, 0.45, 0.3))
			for k in 6:
				ci.draw_line(Vector2(p.x + 10 + k * 18, p.y + 10), Vector2(p.x + 10 + k * 18, p.y + 24 + (k % 3) * 8), dark, 3.0)
		"cans":
			for k in 3:
				ci.draw_rect(Rect2(p.x + k * 20, p.y + (k % 2) * 6, 16, s.y - (k % 2) * 6), Color(0.7, 0.15, 0.1) if k != 1 else Color(0.2, 0.4, 0.2))
		"pipes":
			ci.draw_rect(r, Color(0.45, 0.45, 0.48))
			ci.draw_line(Vector2(p.x, p.y + 3), Vector2(e.x, p.y + 3), Color(0.7, 0.7, 0.72), 1.0)
		"boiler", "tank", "generator", "washer", "dryer", "fridge", "cabinet":
			var c: Color = {"boiler": Color(0.5, 0.52, 0.55), "tank": Color(0.75, 0.75, 0.72), "generator": Color(0.75, 0.6, 0.1),
				"fridge": Color(0.92, 0.92, 0.9), "cabinet": Color(0.45, 0.48, 0.5)}.get(f[0], Color(0.95, 0.95, 0.95))
			ci.draw_rect(r, c)
			ci.draw_rect(r, c.darkened(0.4), false, 2.0)
			match f[0]:
				"washer", "dryer":
					ci.draw_circle(r.get_center() + Vector2(0, 6), s.x * 0.3, Color(0.3, 0.35, 0.4))
					ci.draw_rect(Rect2(p.x, p.y, s.x, 10), c.darkened(0.1))
				"fridge":
					ci.draw_line(Vector2(p.x, p.y + s.y * 0.35), Vector2(e.x, p.y + s.y * 0.35), c.darkened(0.3), 2.0)
					ci.draw_line(Vector2(e.x - 8, p.y + 12), Vector2(e.x - 8, p.y + 30), dark, 3.0)
				"boiler", "generator":
					ci.draw_circle(Vector2(p.x + s.x * 0.3, p.y + s.y * 0.3), 6, Color(0.9, 0.9, 0.85))
					ci.draw_line(Vector2(p.x + s.x * 0.3, p.y + s.y * 0.3), Vector2(p.x + s.x * 0.3 + 4, p.y + s.y * 0.3 - 3), dark, 1.5)
				"cabinet":
					for k in 3:
						ci.draw_line(Vector2(p.x + 8, p.y + s.y * (k + 0.5) / 3.0), Vector2(e.x - 8, p.y + s.y * (k + 0.5) / 3.0), dark, 2.0)
		"shelves", "racks", "bookwall":
			ci.draw_rect(r, Color(0.32, 0.22, 0.14))
			var n := int(s.y / 30.0)
			for k in n:
				var y := p.y + 6 + k * s.y / n
				ci.draw_rect(Rect2(p.x + 4, y + s.y / n - 6, s.x - 8, 4), Color(0.45, 0.32, 0.2))
				var x := p.x + 6
				while x < e.x - 10:
					var w := 5.0 + fmod(x * 7.3 + k * 3.1, 6.0)
					var col := Color.from_hsv(fmod(x * 0.013 + k * 0.21, 1.0), 0.45, 0.55)
					if f[0] == "racks":
						ci.draw_circle(Vector2(x + 4, y + s.y / n - 12), 4.0, Color(0.15, 0.25, 0.12))
						w = 9.0
					else:
						ci.draw_rect(Rect2(x, y + 4, w - 1, s.y / n - 10), col)
					x += w
		"basin":
			ci.draw_rect(Rect2(p.x + s.x * 0.35, p.y + 20, s.x * 0.3, s.y - 20), Color(0.92, 0.92, 0.9))
			ci.draw_rect(Rect2(p.x, p.y + 12, s.x, 12), Color(0.95, 0.95, 0.93))
			ci.draw_rect(Rect2(p.x + 4, p.y - 50, s.x - 8, 40), Color(0.7, 0.8, 0.85))
		"counter", "sideboard":
			ci.draw_rect(Rect2(p.x, p.y + 5, s.x, s.y - 5), Color(0.6, 0.45, 0.3) if f[0] == "counter" else Color(0.35, 0.22, 0.12))
			ci.draw_rect(Rect2(p.x - 3, p.y, s.x + 6, 6), Color(0.85, 0.85, 0.82) if f[0] == "counter" else Color(0.45, 0.3, 0.18))
			var k := 0.0
			while k < s.x - 20:
				ci.draw_rect(Rect2(p.x + k + 4, p.y + 12, 30, s.y - 20), Color(0, 0, 0, 0.12), false, 1.5)
				k += 36
			if f[0] == "counter":
				ci.draw_rect(Rect2(p.x + s.x * 0.4, p.y - 2, 40, 4), Color(0.6, 0.6, 0.62))
				ci.draw_line(Vector2(p.x + s.x * 0.4 + 20, p.y), Vector2(p.x + s.x * 0.4 + 20, p.y - 16), Color(0.7, 0.7, 0.72), 2.0)
		"stove":
			ci.draw_rect(r, Color(0.85, 0.85, 0.85))
			ci.draw_rect(Rect2(p.x + 6, p.y + 18, s.x - 12, s.y - 26), dark)
			ci.draw_rect(Rect2(p.x, p.y, s.x, 5), Color(0.2, 0.2, 0.2))
		"upper":
			ci.draw_rect(r, Color(0.62, 0.48, 0.32))
			var k := 0.0
			while k < s.x - 10:
				ci.draw_rect(Rect2(p.x + k + 3, p.y + 3, 30, s.y - 6), Color(0, 0, 0, 0.15), false, 1.5)
				k += 34
		"painting":
			ci.draw_rect(r, Color(0.55, 0.42, 0.15))
			ci.draw_rect(r.grow(-5), Color.from_hsv(fmod(p.x * 0.0031, 1.0), 0.35, 0.55))
			ci.draw_circle(r.get_center() + Vector2(-6, -4), 7, Color.from_hsv(fmod(p.x * 0.007 + 0.5, 1.0), 0.5, 0.75))
		"window":
			ci.draw_rect(r, Color(0.05, 0.07, 0.14))
			ci.draw_circle(r.position + Vector2(s.x * 0.7, 18), 6, Color(0.8, 0.82, 0.9))
			ci.draw_rect(r, Color(0.9, 0.9, 0.88), false, 5.0)
			ci.draw_line(Vector2(r.get_center().x, p.y), Vector2(r.get_center().x, e.y), Color(0.9, 0.9, 0.88), 3.0)
			ci.draw_line(Vector2(p.x, r.get_center().y), Vector2(e.x, r.get_center().y), Color(0.9, 0.9, 0.88), 3.0)
		"planter":
			ci.draw_rect(Rect2(p.x, p.y + 20, s.x, s.y - 20), Color(0.5, 0.4, 0.35))
			for k in 5:
				ci.draw_circle(Vector2(p.x + 8 + k * 11, p.y + 12 - (k % 2) * 8), 10, Color(0.2, 0.45, 0.2))
		"plant":
			ci.draw_rect(Rect2(p.x + 6, e.y - 22, s.x - 12, 22), Color(0.6, 0.35, 0.25))
			for k in 6:
				ci.draw_line(Vector2(r.get_center().x, e.y - 20), Vector2(p.x + k * s.x / 5.0, p.y + (k % 3) * 14), Color(0.2, 0.5, 0.25), 4.0)
		"reception":
			ci.draw_rect(r, Color(0.35, 0.22, 0.12))
			ci.draw_rect(Rect2(p.x - 4, p.y, s.x + 8, 7), Color(0.75, 0.7, 0.6))
			ci.draw_rect(Rect2(p.x + 10, p.y + 18, s.x - 20, s.y - 28), Color(0.42, 0.28, 0.16))
			ci.draw_rect(Rect2(p.x + s.x * 0.6, p.y - 10, 14, 10), Color(0.8, 0.75, 0.3))
		"railing":
			ci.draw_line(Vector2(p.x, p.y), Vector2(e.x, p.y), Color(0.25, 0.2, 0.15), 4.0)
			var x := p.x + 4
			while x < e.x:
				ci.draw_line(Vector2(x, p.y), Vector2(x, e.y), Color(0.3, 0.25, 0.2), 2.0)
				x += 14
		"clock", "coatrack":
			if f[0] == "clock":
				ci.draw_rect(r, Color(0.35, 0.2, 0.1))
				ci.draw_circle(Vector2(r.get_center().x, p.y + 18), 12, Color(0.9, 0.88, 0.8))
				ci.draw_line(Vector2(r.get_center().x, p.y + 40), Vector2(r.get_center().x, p.y + 80), Color(0.8, 0.65, 0.2), 2.0)
			else:
				ci.draw_line(Vector2(r.get_center().x, p.y), Vector2(r.get_center().x, e.y), Color(0.3, 0.2, 0.12), 4.0)
				ci.draw_rect(Rect2(r.get_center().x - 10, p.y + 8, 20, 40), Color(0.25, 0.3, 0.4))
		"console":
			ci.draw_rect(Rect2(p.x, p.y, s.x, 6), Color(0.4, 0.26, 0.14))
			ci.draw_line(Vector2(p.x + 6, p.y), Vector2(p.x + 6, e.y), Color(0.35, 0.22, 0.12), 4.0)
			ci.draw_line(Vector2(e.x - 6, p.y), Vector2(e.x - 6, e.y), Color(0.35, 0.22, 0.12), 4.0)
			ci.draw_rect(Rect2(r.get_center().x - 8, p.y - 18, 16, 18), Color(0.3, 0.45, 0.6))
		"rug":
			ci.draw_rect(Rect2(p.x, -3, s.x, 3), Color(0.55, 0.15, 0.12))
		"sofa", "armchair":
			var c := Color(0.25, 0.32, 0.45) if f[0] == "sofa" else Color(0.45, 0.25, 0.2)
			ci.draw_rect(Rect2(p.x, -0.45 * PPM, s.x, 0.45 * PPM), c)
			ci.draw_rect(Rect2(p.x, p.y, 0.25 * PPM, s.y), c.darkened(0.2))
			ci.draw_rect(Rect2(e.x - 12, -0.62 * PPM, 12, 0.62 * PPM), c.darkened(0.1))
			ci.draw_rect(Rect2(p.x + 12, -0.55 * PPM, s.x - 24, 8), c.lightened(0.1))
		"fireplace":
			ci.draw_rect(r, Color(0.75, 0.72, 0.68))
			ci.draw_rect(Rect2(p.x + 20, p.y + 26, s.x - 40, s.y - 26), Color(0.08, 0.06, 0.05))
			ci.draw_rect(Rect2(p.x - 6, p.y, s.x + 12, 8), Color(0.55, 0.5, 0.45))
		"tv":
			ci.draw_rect(r, dark)
			ci.draw_rect(r.grow(-3), Color(0.15, 0.2, 0.28))
		"piano":
			ci.draw_rect(Rect2(p.x, p.y + 10, s.x, 0.25 * PPM), Color(0.06, 0.06, 0.07))
			ci.draw_colored_polygon(PackedVector2Array([Vector2(p.x, p.y + 10), Vector2(p.x + s.x * 0.6, p.y - 20), Vector2(p.x + s.x * 0.62, p.y + 10)]), Color(0.1, 0.1, 0.11))
			for lx in [0.1, 0.5, 0.9]:
				ci.draw_line(Vector2(p.x + s.x * lx, p.y + 25), Vector2(p.x + s.x * lx, e.y), Color(0.06, 0.06, 0.07), 5.0)
			ci.draw_rect(Rect2(e.x - 20, p.y + 6, 20, 4), Color(0.95, 0.95, 0.92))
		"tub":
			ci.draw_rect(Rect2(p.x, p.y + 6, s.x, s.y - 6), Color(0.96, 0.96, 0.95))
			ci.draw_rect(Rect2(p.x - 3, p.y, s.x + 6, 7), Color(0.9, 0.9, 0.9))
			ci.draw_line(Vector2(p.x + 10, p.y), Vector2(p.x + 10, p.y - 24), Color(0.7, 0.7, 0.72), 3.0)
		"toilet":
			ci.draw_rect(Rect2(p.x + s.x * 0.5, p.y, s.x * 0.5, s.y * 0.45), Color(0.95, 0.95, 0.94))
			ci.draw_rect(Rect2(p.x, p.y + s.y * 0.5, s.x, 6), Color(0.95, 0.95, 0.94))
			ci.draw_rect(Rect2(p.x + 6, p.y + s.y * 0.5 + 6, s.x * 0.6, s.y * 0.5 - 6), Color(0.92, 0.92, 0.9))
		"toys":
			ci.draw_rect(Rect2(p.x, p.y + 12, 16, 16), Color(0.85, 0.2, 0.2))
			ci.draw_rect(Rect2(p.x + 18, p.y + 4, 14, 24), Color(0.2, 0.4, 0.85))
			ci.draw_circle(Vector2(p.x + 44, p.y + 20), 8, Color(0.95, 0.8, 0.2))
		"shower":
			ci.draw_rect(r, Color(0.75, 0.85, 0.9, 0.35))
			ci.draw_rect(r, Color(0.8, 0.82, 0.85), false, 2.0)
			ci.draw_line(Vector2(p.x + s.x * 0.5, p.y + 8), Vector2(p.x + s.x * 0.5 + 12, p.y + 16), Color(0.7, 0.7, 0.72), 3.0)
		"treadmill":
			ci.draw_rect(Rect2(p.x, -0.35 * PPM, s.x, 0.35 * PPM), dark)
			ci.draw_line(Vector2(e.x - 10, -0.35 * PPM), Vector2(e.x - 4, p.y), Color(0.3, 0.3, 0.32), 4.0)
			ci.draw_rect(Rect2(e.x - 30, p.y, 30, 12), Color(0.2, 0.2, 0.22))
		"weights":
			ci.draw_line(Vector2(p.x + 6, e.y), Vector2(p.x + 6, p.y), Color(0.3, 0.3, 0.32), 5.0)
			ci.draw_line(Vector2(e.x - 6, e.y), Vector2(e.x - 6, p.y), Color(0.3, 0.3, 0.32), 5.0)
			for k in 3:
				ci.draw_line(Vector2(p.x, p.y + 14 + k * 24), Vector2(e.x, p.y + 14 + k * 24), Color(0.2, 0.2, 0.22), 4.0)
				ci.draw_circle(Vector2(p.x + 20 + k * 18, p.y + 10 + k * 24), 9, dark)
		"bag":
			ci.draw_line(Vector2(r.get_center().x, p.y), Vector2(r.get_center().x, p.y - 60), Color(0.4, 0.4, 0.4), 2.0)
			ci.draw_rect(r, Color(0.5, 0.12, 0.1))
