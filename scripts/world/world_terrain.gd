class_name WorldTerrain
extends Node3D
## The open world's ground (Terrain3D): an island. Flat on the developed ground (the farm, the roads,
## the places), rolling hills and ridges between and around them, falling to sandy beaches and under
## the sea at the coast (WorldLayout.coast_d), and under the lava sea north towards the Outpost.
## Paths, yards and fields are painted into the terrain's control map; slopes turn to rock, the coast
## to sand and the lava shore to dark volcanic soil.
##
## height() is 0 on the developed ground; heroes walking the hills follow it (HubWorld.ground_y).
## All coordinates here are hub-local (the HubWorld node's space).

const SPACING := 2.0                       # metres between terrain vertices
const AREA_PAD := 200.0                    # hills, coast and sea floor modelled around the developed land
const SHORE_Z0 := 112.0                    # under the lava north of here...
const SHORE_Z1 := 158.0                    # ...rising to farmland by here

enum Tex { GRASS, DIRT, ROCK, ASH, MOSS, FOREST, COBBLE, SAND }   # (the order of art/tex/terrain.py)
const TEX_DIR := "res://assets/env/terrain/"
## Per texture: file name, uv scale (tiles per metre), detiling rotation
const TEX_SET := [["grass", 0.17, 0.3], ["dirt", 0.2, 0.3], ["rock", 0.06, 0.0], ["ash", 0.1, 0.3],
	["moss", 0.12, 0.3], ["forest", 0.32, 0.4], ["cobble", 0.6, 0.0], ["sand", 0.14, 0.3]]

static var _n1: FastNoiseLite
static var _n2: FastNoiseLite
static var _n3: FastNoiseLite   # small wobble on path edges, patches of moss in the grass

var terrain: Terrain3D
var hub: HubWorld
var paint_paths: Array = []     # [Vector2 a, Vector2 b, half width, (surface Tex: DIRT or COBBLE)]: tracks (hub-local)
var paint_yards: Array = []     # [Vector2 centre, radius, texture]: dirt yards, scorched ground
var paint_areas: Array = []     # [Rect2 (x, z), texture, strength]: a zone's ground colour (fades at the edges)
var paint_bands: Array = []     # [line, inner, outer, texture, strength, bounds]: a strip either side of a track (add_band)

## Per terrain vertex, kept for GroundCover: height, how grassy (0..1) and how much a path's ragged edge
## (0..1, partly dirt and partly grass). Row-major over area(), SPACING apart.
var _map_rect: Rect2
var _map_w := 0
var _map_h := 0
var _hgt := PackedFloat32Array()
var _cover := PackedFloat32Array()
var _edge := PackedFloat32Array()
var _last := Vector3()           # base, overlay, blend of the last _control() call
var _pcover := PackedFloat32Array()   # the prologue's baked cover: grass, edge per cell (interleaved)
var _prect := Rect2()
var _pw := 0
var _ph := 0
var _path_d := 0.0               # ...and its distance outside the nearest track's edge (< 0 on it)
var _pbiome := PackedByteArray()  # the prologue: per cell, the biome (PrologueData.GROUND_BIOMES index)


static func _noise() -> void:
	if _n1 != null:
		return
	_n1 = FastNoiseLite.new()
	_n1.seed = 77
	_n1.frequency = 0.012
	_n1.fractal_octaves = 3
	_n2 = FastNoiseLite.new()
	_n2.seed = 1234
	_n2.frequency = 0.004
	_n2.fractal_octaves = 2
	_n3 = FastNoiseLite.new()
	_n3.seed = 4242
	_n3.frequency = 0.09
	_n3.fractal_octaves = 2


## Distance from a hub-local point to the nearest walkable ground (0 inside it).
static func _walk_dist(x: float, z: float) -> float:
	return maxf(WorldLayout.walk_dist(x, z) - 5.0, 0.0)   # (a flat margin around walkable ground)


## The hub-local x/z extent that gets heights and paint.
static func area() -> Rect2:
	if PrologueData.active():   # the prologue's island, and sea floor north of it to where the Outpost was
		# (Terrain3D fills whole regions: left unset, the strip north of the island would be flat land at 0)
		var pr := Rect2(PrologueData.rect.position.x, -120.0, PrologueData.rect.size.x,
			PrologueData.rect.position.y + 120.0).merge(PrologueData.rect)
		return Rect2(pr.position.snapped(Vector2.ONE * SPACING), pr.size.snapped(Vector2.ONE * SPACING))
	var r := WorldLayout.bounds(AREA_PAD).intersection(Rect2(-320, -120, 1e6, 1e6))   # (nothing needed north of the lava)
	return Rect2(r.position.snapped(Vector2.ONE * SPACING), r.size.snapped(Vector2.ONE * SPACING))


## Ground height (hub-local) at x, z: 0 on the developed ground, hills around it, then the coast.
static func height(x: float, z: float) -> float:
	if PrologueData.active():   # the baked prologue island; the lava floor north of it, the sea floor round it
		if PrologueData.rect.has_point(Vector2(x, z)):
			return PrologueData.height(x, z)
		return -7.0 if z < PrologueData.rect.position.y else -9.0
	_noise()
	var d := _walk_dist(x, z)
	var n1 := _n1.get_noise_2d(x, z) * 0.5 + 0.5
	var n2 := _n2.get_noise_2d(x, z) * 0.5 + 0.5
	var h := smoothstep(0.0, 26.0, d) * (3.0 + 9.0 * n1) + smoothstep(30.0, 120.0, d) * (8.0 + 18.0 * n2)
	# The coast: the hills ease down to a sandy beach a little above the sea, then the sea floor drops away
	var cd := WorldLayout.coast_d(x, z)
	if cd < 70.0:
		var beach := lerpf(WorldLayout.SEA_Y - 0.35, 0.25, smoothstep(0.0, 14.0, cd)) if cd >= 0.0 \
			else maxf(WorldLayout.SEA_Y - 0.35 + cd * 0.2, -9.0)
		h = lerpf(beach, h, smoothstep(10.0, 60.0, cd))
	# North: the land dips under the lava sea that surrounds the Outpost
	var lz := WorldLayout.land_z(x)
	var shore := smoothstep(SHORE_Z0 + lz - WorldLayout.LAND_Z, SHORE_Z1 + lz - WorldLayout.LAND_Z, z)
	if Vector2(x, z).length() < HubWorld.WALL_RADIUS + 30.0:
		shore = 0.0
	return lerpf(-7.0, h, shore)


## Build the terrain (call once the hub is in the tree). Paths and yards should be registered first.
func build(world: HubWorld) -> void:
	hub = world
	_noise()
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.vertex_spacing = SPACING
	terrain.free_editor_textures = false   # assets are built in code, not saved to disk
	terrain.top_level = true            # Terrain3D works in global space; we convert from hub-local
	add_child(terrain)
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.collision.mode = Terrain3DCollision.DISABLED
	setup_textures(terrain)
	var area_r := area()
	var w := int(area_r.size.x / SPACING)
	var hgt := int(area_r.size.y / SPACING)
	var himg := Image.create_empty(w, hgt, false, Image.FORMAT_RF)
	var cimg := Image.create_empty(w, hgt, false, Image.FORMAT_RF)
	_map_rect = area_r
	_map_w = w
	_map_h = hgt
	_hgt.resize(w * hgt)
	_cover.resize(w * hgt)
	_edge.resize(w * hgt)
	# The prologue's island comes baked (PrologueGen.ground): copied in after the loop, which skips it
	var pro := PrologueData.active()
	var pr := Rect2i()
	if pro:
		pr = Rect2i(Vector2i((PrologueData.rect.position - area_r.position) / SPACING),
			Vector2i(PrologueData.height_image().get_size()))
	for py in hgt:
		var z := area_r.position.y + py * SPACING
		for px in w:
			if pro and pr.has_point(Vector2i(px, py)):
				continue
			var x := area_r.position.x + px * SPACING
			var h := height(x, z)
			himg.set_pixel(px, py, Color(h, 0, 0, 1))
			cimg.set_pixel(px, py, Color(_control(x, z, h), 0, 0, 1))
			var i := py * w + px
			_hgt[i] = h
			_cover[i] = _weight(Tex.GRASS) + 0.85 * _weight(Tex.MOSS) + 0.3 * _weight(Tex.FOREST)
			var dirt := _weight(Tex.DIRT) + _weight(Tex.COBBLE)
			if _path_d < 5.0:
				# Along a track: a thick fringe just off its edge, nothing where feet wear it bare
				var pd := _path_d + _n3.get_noise_2d(x, z) * 1.1
				_cover[i] *= smoothstep(-1.4, -0.2, pd)
				_edge[i] = smoothstep(-1.2, 0.2, pd) * (1.0 - smoothstep(1.6, 4.0, pd)) \
					* smoothstep(0.02, 0.25, _weight(Tex.GRASS) + _weight(Tex.MOSS))   # (not on yards and squares)
			else:
				_edge[i] = clampf(4.0 * dirt * (1.0 - dirt), 0.0, 1.0)   # (round yards)
			if _weight(Tex.ASH) > 0.2 or _weight(Tex.ROCK) > 0.5:
				_edge[i] = 0.0
	if pro:
		himg.blit_rect(PrologueData.height_image(), Rect2i(Vector2i.ZERO, pr.size), pr.position)
		var ctl := PrologueData.ground_image("control")
		if ctl != null:
			cimg.blit_rect(ctl, Rect2i(Vector2i.ZERO, pr.size), pr.position)
			_biome_map(ctl)
		_hgt = himg.get_data().to_float32_array()
		var cv := PrologueData.ground_image("cover")
		if cv != null:
			cv.convert(Image.FORMAT_RGF)
			_pcover = cv.get_data().to_float32_array()
		_prect = PrologueData.rect
		_pw = pr.size.x
		_ph = pr.size.y
		_snow(cimg, pr, w)
		_blight(cimg, pr, w)
		_dig_brooks(himg, pr)
		_hgt = himg.get_data().to_float32_array()
		_paths(cimg, pr)
	var origin := hub.global_position + Vector3(area_r.position.x, 0, area_r.position.y)
	terrain.data.import_images([himg, cimg, null], origin, 0.0, 1.0)


## Corrupted monster areas (WorldData.QUEST_SPAWNS "theme"): the ground itself is repainted (AreaDress.ground_tex)
## in and a little beyond each area, with a soft edge, and no grass or flowers grow there.
func _blight(cimg: Image, pr: Rect2i, w: int) -> void:
	var keep := ~(Terrain3DUtil.enc_overlay(31) | Terrain3DUtil.enc_blend(255))
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 0.15
	for vid in WorldData.QUEST_SPAWNS:
		var vc := Vector2.ZERO
		for v in PrologueData.layout.get("villages", []):
			if String(v["id"]) == vid:
				vc = v["centre"]
		for area in WorldData.QUEST_SPAWNS[vid].get("areas", []):
			var tex := AreaDress.ground_tex(String(area.get("theme", "")))
			if tex < 0:
				continue
			var c: Vector2 = vc + Vector2(float(area["at"][0]), float(area["at"][1]))
			var r := float(area["radius"])
			var half := AreaDress.rect_half(area) if area.has("rect") else Vector2.ZERO
			if area.has("rect"):
				r = half.length() + 6.0
			var lo := Vector2i(((c - Vector2(r, r) * 1.5) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
			var hi := Vector2i(((c + Vector2(r, r) * 1.5) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
			for py in range(lo.y, hi.y + 1):
				for px in range(lo.x, hi.x + 1):
					var x := PrologueData.rect.position.x + px * SPACING
					var z := PrologueData.rect.position.y + py * SPACING
					var d := Vector2(x, z).distance_to(c) + n.get_noise_2d(x, z) * r * 0.25
					var a := 1.0 - smoothstep(r * 0.7, r * 1.25, d)
					if area.has("rect"):   # a rectangle with a ragged edge
						var qd := (Vector2(x, z) - c).abs() - half
						var sd := Vector2(maxf(qd.x, 0.0), maxf(qd.y, 0.0)).length() + minf(maxf(qd.x, qd.y), 0.0)
						a = 1.0 - smoothstep(-2.0, 5.0, sd + n.get_noise_2d(x, z) * 5.0)
					if a < 0.02:
						continue
					var bits := Terrain3DUtil.as_uint(cimg.get_pixel(pr.position.x + px, pr.position.y + py).r)
					var top := Terrain3DUtil.get_overlay(bits) if Terrain3DUtil.get_blend(bits) > 127 else Terrain3DUtil.get_base(bits)
					var base := top if top != tex else Terrain3DUtil.get_base(bits)
					bits = (bits & ~Terrain3DUtil.enc_base(31) & keep) | Terrain3DUtil.enc_base(base) | Terrain3DUtil.enc_overlay(tex) \
						| Terrain3DUtil.enc_blend(int(clampf(a * 1.4, 0.0, 1.0) * 255.0))
					cimg.set_pixel(pr.position.x + px, pr.position.y + py, Color(Terrain3DUtil.as_float(bits), 0, 0, 1))
					var ci := (py * _pw + px) * 2
					if _pcover.size() > ci + 1:
						_pcover[ci] *= 1.0 - smoothstep(0.1, 0.5, a)
						_pcover[ci + 1] *= 1.0 - smoothstep(0.1, 0.5, a)


## Sinks each East Field-style brook into a shallow channel: the bed 0.45 m down, banks easing out over 3 m.
## Lowers the terrain image and PrologueData's ground together.
func _dig_brooks(himg: Image, pr: Rect2i) -> void:
	for vid in WorldData.QUEST_SPAWNS:
		for area in WorldData.QUEST_SPAWNS[vid].get("areas", []):
			if not area.has("rect"):
				continue
			var c := AreaDress.village_centre(vid) + Vector2(float(area["at"][0]), float(area["at"][1]))
			var pts := AreaDress.brook_points(c, AreaDress.rect_half(area))
			var done := {}
			for k in pts.size() - 1:
				var a: Vector2 = pts[k]
				var b: Vector2 = pts[k + 1]
				var lo := Vector2i((Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(6, 6) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
				var hi := Vector2i((Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(6, 6) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
				for py in range(lo.y, hi.y + 1):
					for px in range(lo.x, hi.x + 1):
						var p := PrologueData.rect.position + Vector2(px, py) * SPACING
						var ab := b - a
						var f := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
						var d := p.distance_to(a + ab * f)
						var dig := 0.45 * (1.0 - smoothstep(1.4, 4.2, d))
						var key := py * 100000 + px
						if dig <= done.get(key, 0.0) + 0.001:
							continue
						var more: float = dig - float(done.get(key, 0.0))
						done[key] = dig
						PrologueData.lower_cell(px, py, more)
						var pix := Vector2i(pr.position.x + px, pr.position.y + py)
						himg.set_pixelv(pix, Color(himg.get_pixelv(pix).r - more, 0, 0, 1))


## The dirt footpaths to every monster area (AreaDress.path_points), plus the East Field's farm track:
## the village's dirt texture painted along each, 1.5-2 m wide, no grass on it.
func _paths(cimg: Image, pr: Rect2i) -> void:
	var n := FastNoiseLite.new()
	n.seed = 9
	n.frequency = 0.2
	for vid in WorldData.QUEST_SPAWNS:
		var biome := "hills"
		for v in PrologueData.layout.get("villages", []):
			if String(v["id"]) == vid:
				biome = String(v["biome"])
		var tex := PrologueData.tex_id(biome, "dirt")
		for area in WorldData.QUEST_SPAWNS[vid].get("areas", []):
			var ad: Dictionary = (area as Dictionary).duplicate()
			var lines: Array = [AreaDress.path_points(vid, ad)]
			if area.has("rect"):
				var c := AreaDress.village_centre(vid) + Vector2(float(area["at"][0]), float(area["at"][1]))
				var hf := AreaDress.rect_half(area)
				lines.append(PackedVector2Array([c + Vector2(-hf.x, 8.0), c + Vector2(-hf.x + 5.0, -hf.y * 0.55), c + Vector2(-hf.x * 0.5, -hf.y * 0.75),
					c + Vector2(0.0, -hf.y * 0.72), c + Vector2(hf.x * 0.4, -hf.y * 0.75), c + Vector2(hf.x * 0.68, -hf.y * 0.62)]))
			for pts in lines:
				for k in pts.size() - 1:
					var a: Vector2 = pts[k]
					var b: Vector2 = pts[k + 1]
					var lo := Vector2i((Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2(4, 4) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
					var hi := Vector2i((Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2(4, 4) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
					for py in range(lo.y, hi.y + 1):
						for px in range(lo.x, hi.x + 1):
							var x := PrologueData.rect.position.x + px * SPACING
							var z := PrologueData.rect.position.y + py * SPACING
							var p := Vector2(x, z)
							var ab := b - a
							var f := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
							var d := p.distance_to(a + ab * f) + n.get_noise_2d(x, z) * 0.5
							var al := 1.0 - smoothstep(0.7, 1.5, d)
							if al < 0.03:
								continue
							var bits := Terrain3DUtil.as_uint(cimg.get_pixel(pr.position.x + px, pr.position.y + py).r)
							var cur := Terrain3DUtil.get_blend(bits) if Terrain3DUtil.get_overlay(bits) == tex else 0
							if cur > int(al * 255.0):
								continue
							var top := Terrain3DUtil.get_overlay(bits) if Terrain3DUtil.get_blend(bits) > 127 else Terrain3DUtil.get_base(bits)
							var base := top if top != tex else Terrain3DUtil.get_base(bits)
							bits = (bits & ~Terrain3DUtil.enc_base(31) & ~Terrain3DUtil.enc_overlay(31) & ~Terrain3DUtil.enc_blend(255)) \
								| Terrain3DUtil.enc_base(base) | Terrain3DUtil.enc_overlay(tex) | Terrain3DUtil.enc_blend(int(clampf(al * 1.3, 0.0, 1.0) * 255.0))
							cimg.set_pixel(pr.position.x + px, pr.position.y + py, Color(Terrain3DUtil.as_float(bits), 0, 0, 1))
							var ci := (py * _pw + px) * 2
							if _pcover.size() > ci + 1 and al > 0.2:
								_pcover[ci] *= 1.0 - smoothstep(0.2, 0.5, al)
								_pcover[ci + 1] *= 1.0 - smoothstep(0.2, 0.5, al)


## Snow lying on the high mountains (PrologueData.SNOW_Y and up): the ground texture blends to snow
## (Terrain3D slot PrologueData.SNOW) with a ragged lower edge, thinning on sheer cliffs where rock
## shows through; no grass grows in it. Only round the mountains, so it costs a few ms at load.
func _snow(cimg: Image, pr: Rect2i, w: int) -> void:
	var t0 := Time.get_ticks_msec()
	var n := FastNoiseLite.new()
	n.seed = 77
	n.frequency = 0.012
	n.fractal_octaves = 3
	var keep := ~(Terrain3DUtil.enc_base(31) | Terrain3DUtil.enc_overlay(31) | Terrain3DUtil.enc_blend(255))
	var painted := 0
	for m in PrologueData.layout.get("mountains", []):
		var c: Vector2 = m["c"]
		var r := float(m["r"]) + 20.0
		var lo := Vector2i(((c - Vector2(r, r)) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
		var hi := Vector2i(((c + Vector2(r, r)) - PrologueData.rect.position) / SPACING).clamp(Vector2i.ZERO, pr.size - Vector2i.ONE)
		for py in range(maxi(lo.y, 1), mini(hi.y, pr.size.y - 2)):
			var row := (pr.position.y + py) * w + pr.position.x
			for px in range(maxi(lo.x, 1), mini(hi.x, pr.size.x - 2)):
				var h := _hgt[row + px]
				if h < PrologueData.SNOW_Y - 24.0:
					continue
				var x := PrologueData.rect.position.x + px * SPACING
				var z := PrologueData.rect.position.y + py * SPACING
				var a := smoothstep(PrologueData.SNOW_Y - 6.0, PrologueData.SNOW_Y + 14.0, h + n.get_noise_2d(x, z) * 16.0)
				var slope := Vector2(_hgt[row + px + 1] - _hgt[row + px - 1], _hgt[row + w + px] - _hgt[row - w + px]).length() / (2.0 * SPACING)
				a *= 1.0 - 0.55 * smoothstep(1.3, 2.4, slope)   # (sheer cliffs: rock shows through)
				if a < 0.04:
					continue
				var bits := Terrain3DUtil.as_uint(cimg.get_pixel(pr.position.x + px, pr.position.y + py).r)
				var top := Terrain3DUtil.get_overlay(bits) if Terrain3DUtil.get_blend(bits) > 127 else Terrain3DUtil.get_base(bits)
				if top == PrologueData.SNOW:
					continue
				bits = (bits & keep) | Terrain3DUtil.enc_base(top) | Terrain3DUtil.enc_overlay(PrologueData.SNOW) \
					| Terrain3DUtil.enc_blend(int(clampf(a, 0.0, 1.0) * 255.0))
				cimg.set_pixel(pr.position.x + px, pr.position.y + py, Color(Terrain3DUtil.as_float(bits), 0, 0, 1))
				var ci := (py * _pw + px) * 2
				if a > 0.3 and _pcover.size() > ci + 1:
					_pcover[ci] *= 1.0 - smoothstep(0.3, 0.6, a)
					_pcover[ci + 1] *= 1.0 - smoothstep(0.3, 0.6, a)
				painted += 1
	print("[world] snow on the peaks: %d cells in %d ms" % [painted, Time.get_ticks_msec() - t0])


## Paint a ragged, patchy strip of texture from `inner` to `outer` metres either side of a line
## (hub-local), e.g. leaf litter under the woods along a road.
func add_band(line: PackedVector2Array, inner: float, outer: float, tex: int, strength: float) -> void:
	var r := Rect2(line[0], Vector2.ZERO)
	for q in line:
		r = r.expand(q)
	paint_bands.append([line, inner, outer, tex, strength, r.grow(outer + 4.0)])


## Which ground texture shows at x, z (Terrain3D control value).
func _control(x: float, z: float, h: float) -> float:
	var base := Tex.GRASS
	var overlay := Tex.GRASS
	var blend := 0.0
	# Slopes turn to rock
	var dx := height(x + 1.0, z) - height(x - 1.0, z)
	var dz := height(x, z + 1.0) - height(x, z - 1.0)
	var slope := Vector2(dx, dz).length() * 0.5
	if slope > 0.35:
		overlay = Tex.ROCK
		blend = clampf((slope - 0.35) / 0.5, 0.0, 1.0)
	# Dark volcanic soil along the lava shore
	if z < SHORE_Z1 + 18.0:
		var s := 1.0 - smoothstep(SHORE_Z1 - 20.0, SHORE_Z1 + 18.0, z)
		if s > blend:
			overlay = Tex.ASH
			blend = s
	if h < -0.5 and z < WorldLayout.LAND_Z:
		base = Tex.ASH
	# Sandy beaches along the coast (and the sea floor under the water)
	var cd := WorldLayout.coast_d(x, z)
	if cd < 26.0 and z >= SHORE_Z1:
		var sb := 1.0 - smoothstep(10.0, 26.0, cd + _n3.get_noise_2d(x * 0.6, z * 0.6) * 6.0)
		if sb > 0.98:
			base = Tex.SAND
			if overlay != Tex.ROCK:
				overlay = Tex.GRASS
				blend = 0.0
		elif sb > blend:
			overlay = Tex.SAND
			blend = sb
	# Darker mossy patches break up the grass
	var mp := _n3.get_noise_2d(x * 0.35, z * 0.35)
	if mp > 0.18 and blend < 0.01 and base != Tex.SAND:
		overlay = Tex.MOSS
		blend = clampf((mp - 0.18) * 2.5, 0.0, 0.7)
	# A zone's own ground (ash, dirt...), fading out at its edges
	var p := Vector2(x, z)
	for a in paint_areas:
		var rr: Rect2 = a[0]
		var q := Vector2(clampf(x, rr.position.x, rr.end.x), clampf(z, rr.position.y, rr.end.y))
		var inside := rr.has_point(p)
		var edge := minf(minf(x - rr.position.x, rr.end.x - x), minf(z - rr.position.y, rr.end.y - z)) if inside else -p.distance_to(q)
		var b := clampf((edge + 12.0) / 30.0, 0.0, 1.0) * float(a[2])
		if b > blend and overlay != Tex.ROCK or b > blend + 0.25:
			overlay = int(a[1])
			blend = b
	for bd in paint_bands:
		if not (bd[5] as Rect2).has_point(p):
			continue
		var line: PackedVector2Array = bd[0]
		var dmin := 1e9
		for i in line.size() - 1:
			var ab: Vector2 = line[i + 1] - line[i]
			var t := clampf((p - line[i]).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			dmin = minf(dmin, p.distance_to(line[i] + ab * t))
		var dd := dmin + _n3.get_noise_2d(x * 0.5, z * 0.5) * 3.0
		var inner := float(bd[1])
		var outer := float(bd[2])
		var b := smoothstep(inner, inner + 4.0, dd) * (1.0 - smoothstep(outer - 10.0, outer, dd)) * float(bd[4])
		b *= clampf(0.8 + _n1.get_noise_2d(x * 5.0, z * 5.0) * 0.9, 0.0, 1.0)   # (patchy: grass shows through)
		if b > blend and overlay != Tex.ROCK:
			overlay = int(bd[3])
			blend = b
	# Painted tracks and yards
	for y in paint_yards:
		var dd: float = p.distance_to(y[0]) - float(y[1])
		if dd < 2.0:
			var b := clampf(1.0 - dd / 2.0, 0.0, 1.0)
			if b >= blend or overlay == int(y[2]):
				if int(y[2]) == Tex.COBBLE:
					base = Tex.DIRT   # (dirt between the stones)
				overlay = int(y[2])
				blend = maxf(blend, b)
	# Tracks, from the centre out: cobble (or packed dirt), a worn dirt edge, trampled grass
	var best := 1e9
	var surface := Tex.DIRT
	var half := 1.0
	for r in paint_paths:
		var a: Vector2 = r[0]
		var ab: Vector2 = r[1] - a
		var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
		var dd := p.distance_to(a + ab * t) - float(r[2])
		if dd < best:
			best = dd
			surface = int(r[3]) if r.size() > 3 else Tex.DIRT
			half = float(r[2])
	if best < 5.0 and surface == Tex.DIRT:
		# A natural track: packed dirt fading into grass over a few metres, with grass islands and
		# ragged, patchy edges (height blending turns partial blends into tufts)
		var dd := best + _n3.get_noise_2d(x, z) * 1.1
		var patch := _n3.get_noise_2d(x * 2.3 + 91.0, z * 2.3)   # -1..1
		var b := 1.0 - smoothstep(-1.2, 3.2, dd)
		b *= clampf(0.8 + patch * 0.6, 0.0, 1.0)
		if dd < -0.8:
			b = 1.0 - 0.5 * smoothstep(0.35, 0.65, patch)   # grass islands in the middle
		if overlay != Tex.DIRT:
			if b > blend or overlay == Tex.MOSS or overlay == Tex.GRASS or (overlay == Tex.FOREST and b > 0.1):
				overlay = Tex.DIRT
				base = Tex.GRASS
				blend = b
		else:
			blend = maxf(blend, b)
	elif best < 4.0:
		var dd := best + _n3.get_noise_2d(x, z) * 0.7   # (ragged edges)
		if dd < 0.0:
			base = Tex.DIRT
			overlay = surface
			blend = smoothstep(0.0, half * 0.55, -dd) if surface == Tex.COBBLE else 1.0
		elif dd < 1.4:
			if overlay != Tex.DIRT:
				blend = 0.0
			if base == Tex.DIRT:   # (inside a cobbled yard: all dirt)
				base = Tex.GRASS
				blend = 1.0
			overlay = Tex.DIRT
			blend = maxf(blend, 1.0 - dd / 1.4)
		elif overlay == Tex.GRASS or overlay == Tex.MOSS or blend < 0.3:
			if overlay != Tex.MOSS:
				blend = 0.0
			overlay = Tex.MOSS
			blend = maxf(blend, 0.55 * (1.0 - (dd - 1.4) / 2.6))
	blend = clampf(blend, 0.0, 1.0)   # (out of range spills into the other bits)
	if base == overlay and base != Tex.GRASS:
		base = Tex.GRASS   # (the same texture in both slots draws black)
		blend = 1.0
	_last = Vector3(base, overlay, blend)
	_path_d = best
	var bits := Terrain3DUtil.enc_base(base) | Terrain3DUtil.enc_overlay(overlay) | Terrain3DUtil.enc_blend(int(blend * 255.0))
	return Terrain3DUtil.as_float(bits)


## How much of texture t shows in the last _control() result (0..1).
func _weight(t: int) -> float:
	var w := 0.0
	if int(_last.x) == t:
		w += 1.0 - _last.z
	if int(_last.y) == t:
		w += _last.z
	return w


## Which biome's ground the prologue shows, every 4th cell (8 m; GDScript is too slow for all 2.5 M), from
## the control bits: the biome texture slot of the overlay where it shows most, else of the base (rock, sand,
## paving: the previous sample's biome).
const BIOME_STEP := 4
var _pbw := 0


func _biome_map(ctl: Image) -> void:
	var bits := ctl.get_data().to_int32_array()
	var w := ctl.get_width()
	var h := ctl.get_height()
	var nb := PrologueData.GROUND_BIOMES.size()
	var kinds := PrologueData.GROUND_KINDS.size()
	_pbw = (w + BIOME_STEP - 1) / BIOME_STEP
	var bh := (h + BIOME_STEP - 1) / BIOME_STEP
	_pbiome.resize(_pbw * bh)
	var last := 0
	for bz in bh:
		for bx in _pbw:
			var b := bits[mini(bz * BIOME_STEP + 2, h - 1) * w + mini(bx * BIOME_STEP + 2, w - 1)]
			var base := (b >> 27) & 0x1F
			var over := (b >> 22) & 0x1F
			var bl := (b >> 14) & 0xFF
			var kb := (base - 8) / kinds if base >= 8 and base < 8 + nb * kinds else -1
			var ko := (over - 8) / kinds if over >= 8 and over < 8 + nb * kinds else -1
			var k := ko if ko >= 0 and (bl > 100 or kb < 0) else kb
			if k < 0:
				k = last
			_pbiome[bz * _pbw + bx] = k
			last = k


## The biome (PrologueData.GROUND_BIOMES index) of the ground at a hub-local point, or -1 off the island.
func biome_at(x: float, z: float) -> int:
	if _pbiome.is_empty() or not _prect.has_point(Vector2(x, z)):
		return -1
	var px := clampi(floori((x - _prect.position.x) / (SPACING * BIOME_STEP)), 0, _pbw - 1)
	var pz := clampi(floori((z - _prect.position.y) / (SPACING * BIOME_STEP)), 0, _pbiome.size() / _pbw - 1)
	return _pbiome[pz * _pbw + px]


## Ground cover at a hub-local point, bilinear between terrain vertices: (height, grassiness, path edge).
func cover_at(x: float, z: float) -> Vector3:
	if _map_w < 2:
		return Vector3(0, 0, 0)
	if _pw > 0 and _prect.has_point(Vector2(x, z)):   # (the prologue: baked cover, interleaved grass/edge)
		var px := clampf((x - _prect.position.x) / SPACING, 0.0, _pw - 1.001)
		var pz := clampf((z - _prect.position.y) / SPACING, 0.0, _ph - 1.001)
		var jx := int(px)
		var jz := int(pz)
		var ux := px - jx
		var uz := pz - jz
		var a := (jz * _pw + jx) * 2
		var b := a + _pw * 2
		var gr := 0.0
		var ed := 0.0
		if _pcover.size() > b + 3:
			gr = lerpf(lerpf(_pcover[a], _pcover[a + 2], ux), lerpf(_pcover[b], _pcover[b + 2], ux), uz)
			ed = lerpf(lerpf(_pcover[a + 1], _pcover[a + 3], ux), lerpf(_pcover[b + 1], _pcover[b + 3], ux), uz)
		if PrologueData.bridge_y(x, z) > -INF:   # (a bridge deck: stone, no grass growing on it)
			return Vector3(PrologueData.walk_y(x, z), 0.0, 0.0)
		return Vector3(PrologueData.walk_y(x, z), gr, ed)
	var fx := (x - _map_rect.position.x) / SPACING
	var fz := (z - _map_rect.position.y) / SPACING
	if fx < 0.0 or fz < 0.0 or fx >= _map_w - 1 or fz >= _map_h - 1:
		return Vector3(0, 0, 0)
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * _map_w + ix
	var j := i + _map_w
	return Vector3(
		lerpf(lerpf(_hgt[i], _hgt[i + 1], tx), lerpf(_hgt[j], _hgt[j + 1], tx), tz),
		lerpf(lerpf(_cover[i], _cover[i + 1], tx), lerpf(_cover[j], _cover[j + 1], tx), tz),
		lerpf(lerpf(_edge[i], _edge[i + 1], tx), lerpf(_edge[j], _edge[j + 1], tx), tz))


## The painted ground textures (art/tex/terrain.py), height-blended, with large-scale colour variation
## so the tiling doesn't show. Falls back to plain noise textures if they haven't been generated.
## Static so other ground (generated settlements, scripts/procgen) uses the same look.
static func setup_textures(terrain: Terrain3D) -> void:
	var fallback := [[Color(0.24, 0.4, 0.11), Color(0.36, 0.54, 0.17)], [Color(0.42, 0.31, 0.18), Color(0.6, 0.47, 0.3)],
		[Color(0.3, 0.29, 0.28), Color(0.5, 0.48, 0.45)], [Color(0.1, 0.08, 0.07), Color(0.24, 0.19, 0.16)],
		[Color(0.18, 0.3, 0.1), Color(0.28, 0.42, 0.14)], [Color(0.16, 0.11, 0.07), Color(0.36, 0.25, 0.13)],
		[Color(0.35, 0.33, 0.3), Color(0.55, 0.52, 0.46)], [Color(0.7, 0.6, 0.42), Color(0.88, 0.78, 0.56)]]
	for i in TEX_SET.size():
		var e: Array = TEX_SET[i]
		var path := TEX_DIR + String(e[0]) + "_alb.png"
		var ta: Terrain3DTextureAsset
		if ResourceLoader.exists(path):
			ta = Terrain3DTextureAsset.new()
			ta.albedo_texture = _img_tex(path)
			ta.normal_texture = _img_tex(TEX_DIR + String(e[0]) + "_nrm.png")
			ta.uv_scale = float(e[1])
			if i == Tex.GRASS:
				ta.albedo_color = Color(0.5, 0.6, 0.47)   # (deeper, less lime: closer to the tufts on it)
		else:
			ta = _texture(fallback[i][0], fallback[i][1], 0.05, float(e[1]))
		ta.name = String(e[0])
		if "detiling_rotation" in ta:
			ta.set("detiling_rotation", float(e[2]))
		terrain.assets.set_texture_asset(i, ta)
	if PrologueData.active():
		_biome_textures(terrain)
		_path_textures(terrain)
		# Snow on the peaks (_snow): the painted sand's wind ripples re-coloured cold blue-grey to white
		# (drifts), on its normals (same size and format as the other ground textures: Terrain3D needs that)
		var sand: Terrain3DTextureAsset = terrain.assets.get_texture_asset(Tex.SAND)
		var sand_path := TEX_DIR + "sand_alb.png"
		if sand != null and ResourceLoader.exists(sand_path):
			var sn := Terrain3DTextureAsset.new()
			sn.albedo_texture = SettlementGround._ramp_texture(sand_path, [Color(0.62, 0.67, 0.74), Color(0.78, 0.81, 0.86),
				Color(0.88, 0.9, 0.93), Color(0.95, 0.96, 0.97)])
			sn.normal_texture = sand.normal_texture
			sn.uv_scale = 0.09
			sn.name = "snow"
			if "detiling_rotation" in sn:
				sn.set("detiling_rotation", 0.3)
			terrain.assets.set_texture_asset(PrologueData.SNOW, sn)
	var m := terrain.material
	m.set_shader_param("blend_sharpness", 0.82)
	m.set_shader_param("macro_variation1", Color(1.0, 0.96, 0.86))   # warm, sunny patches...
	m.set_shader_param("macro_variation2", Color(0.86, 0.94, 0.92))  # ...and cooler, greener ones
	m.set_shader_param("noise1_scale", 0.03)
	m.set_shader_param("noise2_scale", 0.08)
	# Rock on the mountains' cliffs: projected from the side (steeper than 45°), not smeared down the wall
	m.projection_enabled = true
	m.set_shader_param("_texture_vertical_projections", 1 << Tex.ROCK)


## The prologue's biome ground (PrologueData.tex_id): grass, dirt, moss and leaf litter re-coloured from
## each biome's palette (SettlementGround's ramp remap), sharing the painted normals.
## Every re-coloured ground texture the prologue needs: [albedo path, tones] (the biomes' ground and the
## villages' paving), and [path, []] for a biome's own painted texture (only made ready: _img_tex). Made ahead, one a frame, by the loading screen (SettlementGround._ramp_texture caches).
static func ground_jobs() -> Array:
	var out: Array = []
	var src := {"grass": Tex.GRASS, "dirt": Tex.DIRT, "moss": Tex.MOSS, "forest": Tex.FOREST}
	for b in PrologueData.GROUND_BIOMES:
		var pal := Palettes.biome(b)
		for kind in PrologueData.GROUND_KINDS:
			if ResourceLoader.exists(biome_tex(b, kind)):   # (painted in the biome's colours already: no ramp)
				out.append([biome_tex(b, kind), []])
				out.append([biome_tex(b, kind).replace("_alb.png", "_nrm.png"), []])
				continue
			var id: int = src[kind]
			var path := TEX_DIR + String(TEX_SET[id][0]) + "_alb.png"
			if ResourceLoader.exists(path):
				out.append([path, _tones(pal, SettlementGround.GROUND_RAMPS[id])])
	var slots := VillageThemes.path_slots()
	for city in slots:
		var def: Dictionary = VillageThemes.PATHS[String(VillageThemes.THEMES[city]["path"])]
		var path := TEX_DIR + String(def["tex"]) + "_alb.png"
		if ResourceLoader.exists(path):
			out.append([path, _tones(Palettes.city(city), def["tones"])])
	return out


## A biome's own painted ground texture (art/tex/biome_ground.py: grass and forest floor per biome), if made.
static func biome_tex(biome: String, kind: String) -> String:
	return TEX_DIR + "biome/%s_%s_alb.png" % [biome, kind]


static func _tones(pal: Dictionary, refs: Array) -> Array:
	var tones: Array = []
	for ref in refs:
		tones.append(pal[String(ref).get_slice(":", 0)][int(String(ref).get_slice(":", 1))])
	return tones


static func _biome_textures(terrain: Terrain3D) -> void:
	var t0 := Time.get_ticks_msec()
	var src := {"grass": Tex.GRASS, "dirt": Tex.DIRT, "moss": Tex.MOSS, "forest": Tex.FOREST}
	for b in PrologueData.GROUND_BIOMES:
		var pal := Palettes.biome(b)
		for kind in PrologueData.GROUND_KINDS:
			var id: int = src[kind]
			var base: Terrain3DTextureAsset = terrain.assets.get_texture_asset(id)
			var path := TEX_DIR + String(TEX_SET[id][0]) + "_alb.png"
			if base == null or not ResourceLoader.exists(path):
				continue
			var ta := Terrain3DTextureAsset.new()
			var own := biome_tex(b, kind)
			if ResourceLoader.exists(own):   # the biome's own painting (art/tex/biome_ground.py)
				ta.albedo_texture = _img_tex(own)
				ta.normal_texture = _img_tex(own.replace("_alb.png", "_nrm.png"))
			else:
				ta.albedo_texture = SettlementGround._ramp_texture(path, _tones(pal, SettlementGround.GROUND_RAMPS[id]))
				ta.normal_texture = base.normal_texture
			ta.uv_scale = base.uv_scale
			ta.name = "%s_%s" % [b, kind]
			if "detiling_rotation" in ta:
				ta.set("detiling_rotation", float(TEX_SET[id][2]))
			terrain.assets.set_texture_asset(PrologueData.tex_id(b, kind), ta)
	print("[world] biome ground textures in %d ms" % (Time.get_ticks_msec() - t0))


## Each village's paving (VillageThemes.PATHS) in its own palette's tones, in the slots after the biomes.
static func _path_textures(terrain: Terrain3D) -> void:
	var slots := VillageThemes.path_slots()
	for city in slots:
		var def: Dictionary = VillageThemes.PATHS[String(VillageThemes.THEMES[city]["path"])]
		var path := TEX_DIR + String(def["tex"]) + "_alb.png"
		if not ResourceLoader.exists(path):
			continue
		var tones := _tones(Palettes.city(city), def["tones"])
		var ta := Terrain3DTextureAsset.new()
		ta.albedo_texture = SettlementGround._ramp_texture(path, tones)
		ta.normal_texture = _img_tex(TEX_DIR + String(def["tex"]) + "_nrm.png")
		ta.uv_scale = float(def["uv"])
		ta.name = "%s_%s" % [city, def["tex"]]
		terrain.assets.set_texture_asset(int(slots[city]), ta)


static var _img_cache := {}


## A painted texture made ready for the terrain (decompressed, mipmapped, S3TC). Cached, so the loading screen
## can make them one a frame ahead of the terrain (ground_jobs: [path, []]).
static func _img_tex(path: String) -> ImageTexture:
	if not _img_cache.has(path):
		_img_cache[path] = _make_img_tex(path)
	return _img_cache[path]


static func _make_img_tex(path: String) -> ImageTexture:
	var img := (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	img.compress(Image.COMPRESS_S3TC)   # (4x less for the GPU to read: the terrain covers most of the screen)
	return ImageTexture.create_from_image(img)


## A stylised, tileable ground texture: two-tone noise (height in alpha) and a matching normal map.
static func _texture(c0: Color, c1: Color, freq: float, uv_scale: float) -> Terrain3DTextureAsset:
	var n := FastNoiseLite.new()
	n.frequency = freq
	n.fractal_octaves = 3
	var img := n.get_seamless_image(256, 256, false, false, 0.1, true)
	img.convert(Image.FORMAT_RGBA8)
	var nrm := img.duplicate() as Image
	for y in 256:
		for x in 256:
			var v := img.get_pixel(x, y).r
			var c: Color = c0.lerp(c1, v)
			c.a = v
			img.set_pixel(x, y, c)
	nrm.bump_map_to_normal_map(3.0)
	nrm.convert(Image.FORMAT_RGBA8)
	for y in 256:
		for x in 256:
			var c: Color = nrm.get_pixel(x, y)
			c.a = 0.85   # roughness
			nrm.set_pixel(x, y, c)
	img.generate_mipmaps()
	nrm.generate_mipmaps()
	var ta := Terrain3DTextureAsset.new()
	ta.albedo_texture = ImageTexture.create_from_image(img)
	ta.normal_texture = ImageTexture.create_from_image(nrm)
	ta.uv_scale = uv_scale
	return ta


## The causeway's stone road across the lava, from the camp's south gate to the farmland (Road Generator).
static func build_causeway_road(parent: Node3D, z0: float, z1: float) -> void:
	var stone := StandardMaterial3D.new()
	var n := FastNoiseLite.new()
	n.frequency = 0.08
	var nt := NoiseTexture2D.new()
	nt.noise = n
	nt.seamless = true
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.22, 0.2, 0.19))
	ramp.set_color(1, Color(0.42, 0.38, 0.34))
	nt.color_ramp = ramp
	stone.albedo_texture = nt
	stone.uv1_triplanar = true
	stone.uv1_world_triplanar = true
	stone.uv1_scale = Vector3.ONE * 0.35
	if ResourceLoader.exists(TEX_DIR + "cobble_alb.png"):
		# The painted cobbles, darkened by ash
		stone.albedo_texture = load(TEX_DIR + "cobble_alb.png")
		stone.albedo_color = Color(0.62, 0.56, 0.52)
		stone.normal_enabled = true
		stone.normal_texture = load(TEX_DIR + "cobble_nrm.png")
		stone.uv1_scale = Vector3.ONE * 0.5
	stone.roughness = 0.9
	var under := StandardMaterial3D.new()
	under.albedo_color = Color(0.13, 0.11, 0.1)
	under.roughness = 1.0
	var mgr := RoadManager.new()
	mgr.name = "Roads"
	parent.add_child(mgr)
	var cont := RoadContainer.new()
	cont.name = "Causeway"
	cont.flatten_terrain = false
	cont.material_resource = stone
	cont.material_underside = under
	cont.underside_thickness = 3.0
	mgr.add_child(cont)
	cont._auto_refresh = false
	var prev: RoadPoint = null
	var steps := 6
	for i in steps + 1:
		var rp := RoadPoint.new()
		rp.name = "RP_%d" % i
		cont.add_child(rp)
		rp.auto_lanes = false
		rp.traffic_dir = [RoadPoint.LaneDir.REVERSE, RoadPoint.LaneDir.FORWARD] as Array[RoadPoint.LaneDir]
		rp.lanes = [RoadPoint.LaneType.NO_MARKING, RoadPoint.LaneType.NO_MARKING] as Array[RoadPoint.LaneType]
		rp.lane_width = HubWorld.ROAD_HALF * 0.85
		rp.shoulder_width_l = 0.8
		rp.shoulder_width_r = 0.8
		rp.flatten_terrain = false
		rp.position = Vector3(0, 0.02, lerpf(z0, z1, float(i) / steps))
		if prev != null:
			prev.connect_roadpoint(RoadPoint.PointInit.NEXT, rp, RoadPoint.PointInit.PRIOR)
		prev = rp
	cont._auto_refresh = true
	cont.rebuild_segments(true)
