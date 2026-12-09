class_name Tex
extends RefCounted
## Procedural tiling surface textures, generated once at start-up (nothing is
## added to the download): brick, rusty corrugated metal, concrete, steel beam,
## ceramic tile, plaster, floorboards, wood panelling, striped wallpaper. Light,
## near-neutral albedo: rooms tint them (draw modulate).

static var _cache := {}

static func get_tex(kind: String) -> Texture2D:
	if not _cache.has(kind):
		_cache[kind] = ImageTexture.create_from_image(_make(kind))
	return _cache[kind]

static func _noise(freq: float, seed_: int) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.frequency = freq
	n.fractal_octaves = 3
	return n

static func _make(kind: String) -> Image:
	var w := 64
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var n := _noise(0.09, kind.hash())
	var fine := _noise(0.5, kind.hash() + 7)
	for y in h:
		for x in w:
			# tileable noise: blend the four wrapped samples
			var u := float(x) / w
			var v := float(y) / h
			var nv := lerpf(lerpf(n.get_noise_2d(x, y), n.get_noise_2d(x - w, y), u),
				lerpf(n.get_noise_2d(x, y - h), n.get_noise_2d(x - w, y - h), u), v)
			var f := fine.get_noise_2d(x, y) * 0.5
			img.set_pixel(x, y, _texel(kind, x, y, nv, f))
	return img

static func _texel(kind: String, x: int, y: int, nv: float, f: float) -> Color:
	match kind:
		"brick":   # 32x16 running bond, 2 px mortar
			var row := y / 16
			var bx := (x + (16 if row % 2 else 0)) % 32
			if y % 16 < 2 or bx < 2:
				return Color(0.62, 0.6, 0.55) * (0.9 + f * 0.2)
			var tone := 0.85 + 0.15 * sin(float(row * 7 + (x + (16 if row % 2 else 0)) / 32 * 13))
			return Color(0.6, 0.3, 0.22) * (tone + nv * 0.25 + f * 0.12)
		"rust":    # corrugated sheet: vertical ribs, rust blotches
			var rib := 0.8 + 0.2 * sin(x * TAU / 8.0)
			var r := clampf(nv * 1.6 + 0.3, 0.0, 1.0)
			return Color(0.42, 0.44, 0.46).lerp(Color(0.5, 0.24, 0.1), r) * (rib + f * 0.15)
		"concrete":
			var c := Color(0.55, 0.55, 0.56) * (0.92 + nv * 0.2 + f * 0.12)
			if y % 32 == 0:   # formwork seam
				c *= 0.8
			return c
		"beam":    # steel with rivet rows
			var c := Color(0.36, 0.38, 0.42) * (0.95 + nv * 0.15 + f * 0.1)
			if (x % 16 == 8) and (y % 16 == 4 or y % 16 == 12):
				c = c.lightened(0.35)
			return c
		"tile":    # 16 px glazed tiles, 1 px grout
			if x % 16 == 0 or y % 16 == 0:
				return Color(0.55, 0.55, 0.53)
			return Color(0.9, 0.9, 0.88) * (0.97 + nv * 0.05 + f * 0.03)
		"plaster":
			return Color(0.82, 0.8, 0.76) * (0.96 + nv * 0.06 + f * 0.04)
		"planks":  # floorboards: 8 px boards, staggered butt joints, grain streaks
			var row := y / 8
			var c := Color(0.55, 0.38, 0.22) * (0.9 + 0.1 * sin(row * 5.3) + nv * 0.15 + sin(y * 2.1 + nv * 6.0) * 0.04)
			if y % 8 == 0 or (x + row * 23) % 64 == 0:
				c *= 0.7
			return c
		"panel":   # vertical tongue-and-groove panelling
			var c := Color(0.5, 0.33, 0.2) * (0.92 + nv * 0.12 + sin(x * 1.7 + nv * 5.0) * 0.04)
			if x % 16 == 0:
				c *= 0.65
			return c
		"paper":   # striped wallpaper with a faint dotted motif
			var c := Color(0.85, 0.82, 0.74) if (x / 8) % 2 == 0 else Color(0.78, 0.75, 0.68)
			if x % 16 == 12 and y % 16 == 8:
				c = c.darkened(0.25)
			return c * (0.97 + nv * 0.05)
	return Color(0.5, 0.5, 0.5) * (1.0 + nv * 0.2)
