class_name Tex
extends RefCounted
## Procedural tiling surface textures, generated once at start-up (nothing is
## added to the download): brick, rusty corrugated metal, concrete, steel beam.
## Light greyscale-ish albedo so the 2D lights and shadows still read on them.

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
	return Color(0.5, 0.5, 0.5) * (1.0 + nv * 0.2)
