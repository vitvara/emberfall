class_name WorkTex
extends RefCounted
## Hand-painted-looking textures for the work sheds (made once in code, cached): vertical and horizontal plank
## boards with grain, knots and nail heads, dark-edged roof shingles, bark, wicker, striped dyed cloth, clay.
## mat() gives a triplanar StandardMaterial3D (scale = tiles per metre), so a box of any size is not stretched.

const N := 256
static var _tex := {}
static var _mats := {}


static func mat(key: String, scale: float, tint: Color) -> StandardMaterial3D:
	var mk := "%s|%.2f|%s" % [key, scale, tint.to_html()]
	if _mats.has(mk):
		return _mats[mk]
	var m := StandardMaterial3D.new()
	m.albedo_texture = texture(key)
	m.albedo_color = tint
	m.uv1_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.roughness = 0.92
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats[mk] = m
	return m


static func texture(key: String) -> ImageTexture:
	if _tex.has(key):
		return _tex[key]
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8 if key == "dirt_soft" else Image.FORMAT_RGB8)
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn.seed = hash(key)
	fn.frequency = 0.02
	match key:
		"planks":
			_planks(img, fn, true)
		"planks_h":
			_planks(img, fn, false)
		"shingle":
			_shingle(img, fn)
		"bark":
			_bark(img, fn)
		"wicker":
			_wicker(img, fn)
		"clay":
			_flat(img, fn, Color(0.72, 0.42, 0.26), 0.12)
		"dirt_soft":
			_dirt(img, fn)
		_:
			_cloth(img, fn, key)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_tex[key] = t
	return t


static func _planks(img: Image, fn: FastNoiseLite, vertical: bool) -> void:
	var boards := 4
	var bw := N / boards
	for y in N:
		for x in N:
			var a := x if vertical else y   # across the boards
			var b := y if vertical else x   # along them
			var bi := a / bw
			var tone := 0.82 + 0.28 * _h(bi * 7 + 3)
			var grain := fn.get_noise_2d(a * 3.2 + bi * 40.0, b * 0.35)
			var streak := fn.get_noise_2d(a * 9.0 + bi * 90.0, b * 0.12)
			var c := Color(0.58, 0.4, 0.22) * (tone + grain * 0.18 + streak * 0.1)
			var d := a % bw
			if d < 3 or d > bw - 3:                       # the dark gap between boards
				c = c * 0.45
			elif d < 6:
				c = c * 0.85
			var kn := fn.get_noise_2d(a * 1.1 + 500.0, b * 1.1 + bi * 77.0)
			if kn > 0.72:                                  # a knot
				c = c * 0.62
			if (b % (N / 2)) < 6 and (d - bw / 2) * (d - bw / 2) < 6:   # nail heads
				c = Color(0.2, 0.17, 0.15)
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _shingle(img: Image, fn: FastNoiseLite) -> void:
	var rh := 32
	var sw := 43
	var base := [Color(0.5, 0.3, 0.2), Color(0.56, 0.36, 0.22), Color(0.44, 0.28, 0.2), Color(0.6, 0.42, 0.26)]
	for y in N:
		var row := y / rh
		for x in N:
			var xs := (x + (sw / 2 if row % 2 == 1 else 0)) % N
			var si := xs / sw
			var c: Color = base[int(_h(si * 13 + row * 31) * 4.0) % 4] * (0.9 + fn.get_noise_2d(x * 2.0, y * 2.0) * 0.18)
			var ry := y % rh
			c = c * (0.55 + 0.45 * smoothstep(0.0, 1.0, float(ry) / rh * 1.15))   # shadow under the row above
			if ry > rh - 4:
				c = c * 0.62                                                    # the lit lower edge's dark line
			if xs % sw < 2:
				c = c * 0.6
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _bark(img: Image, fn: FastNoiseLite) -> void:
	for y in N:
		for x in N:
			var g := fn.get_noise_2d(x * 4.0, y * 0.4)
			var c := Color(0.36, 0.24, 0.15) * (0.8 + g * 0.45 + fn.get_noise_2d(x * 12.0, y * 1.2) * 0.15)
			if g > 0.35:
				c = c * 0.6
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _wicker(img: Image, fn: FastNoiseLite) -> void:
	for y in N:
		for x in N:
			var wave := sin(x * 0.4 + (y / 16 % 2) * PI) * 0.5 + 0.5
			var weave := 0.62 + 0.38 * (sin(y * 0.4) * 0.5 + 0.5) * wave
			var c := Color(0.72, 0.52, 0.26) * (weave + fn.get_noise_2d(x * 3.0, y * 3.0) * 0.12)
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _flat(img: Image, fn: FastNoiseLite, col: Color, jitter: float) -> void:
	for y in N:
		for x in N:
			var c := col * (1.0 + fn.get_noise_2d(x * 2.0, y * 2.0) * jitter * 2.0)
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _cloth(img: Image, fn: FastNoiseLite, key: String) -> void:
	var cols := {"cloth_red": Color(0.72, 0.22, 0.18), "cloth_blue": Color(0.2, 0.36, 0.62),
		"cloth_ochre": Color(0.82, 0.62, 0.22), "cloth_green": Color(0.28, 0.5, 0.26)}
	var col: Color = cols.get(key, Color(0.7, 0.7, 0.65))
	for y in N:
		for x in N:
			var stripe := 0.78 if (x / 28) % 4 == 0 else 1.0
			var weave := 0.9 + 0.1 * sin(x * 1.1) * sin(y * 1.1)
			var c := col * (stripe * weave + fn.get_noise_2d(x * 2.0, y * 2.0) * 0.1)
			img.set_pixel(x, y, Color(c.r, c.g, c.b))


static func _h(i: int) -> float:
	return float(posmod(hash(i), 1000)) / 1000.0


## Trodden earth with pebbles, its edge frayed by noise and faded to nothing: laid as a Decal over grass for the
## yard of a shed and the path from it to the road (the same warm brown as the village streets).
static func _dirt(img: Image, fn: FastNoiseLite) -> void:
	for y in N:
		for x in N:
			var u := float(x) / (N - 1)
			var v := float(y) / (N - 1)
			var c := Color(0.4, 0.27, 0.15) * (0.82 + fn.get_noise_2d(x * 2.5, y * 2.5) * 0.3 + fn.get_noise_2d(x * 9.0, y * 9.0) * 0.08)
			if fn.get_noise_2d(x * 11.0 + 300.0, y * 11.0) > 0.62:
				c = Color(0.62, 0.52, 0.38)   # a pebble
			var edge := minf(minf(u, 1.0 - u), minf(v, 1.0 - v))
			var a := smoothstep(0.02, 0.3, edge + fn.get_noise_2d(x * 3.0, y * 3.0 + 77.0) * 0.12)
			img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
