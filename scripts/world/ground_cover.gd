class_name GroundCover
extends Node3D
## Grass tufts and wild flowers around the camera: painted alpha cards (art/tex/foliage.py) in a ring of
## MultiMesh chunks that follows the camera, swaying in the wind (shaders/grass.gdshader).
##
## Where they grow comes from the terrain's paint (WorldTerrain.cover_at): none on dirt, cobble, ash or
## rock, the most along a path's ragged edge, clumped by noise, with yellow and orange flower patches.
## Past ~30 m the tufts shrink away and the ground's own painted grass takes over.
## All coordinates are hub-local (this node sits at the hub's origin).

const ATLAS := "res://assets/env/foliage/cover_atlas.png"
## The prologue's biomes (art/tex/cover.py): a row of 4 cells per biome in PrologueData.GROUND_BIOMES order,
## coloured from each biome's palette. Per biome: how much tall cover and how many flowers (× the meadow's),
## flower cell A's share, which flower cells glow, card sizes for A and B, and pebbles (×).
const BIOME_ATLAS := "res://assets/env/foliage/cover_biomes.png"
const BIOME_COVER := {
	"meadow":   {"tall": 1.0, "flower": 1.2, "a": 0.55, "glow": [false, false], "a_size": [0.4, 0.6], "b_size": [0.4, 0.6], "pebbles": 0.6},
	"hills":    {"tall": 1.3, "flower": 0.8, "a": 0.6, "glow": [false, false], "a_size": [0.4, 0.6], "b_size": [0.35, 0.55], "pebbles": 1.4},
	"autumn":   {"tall": 1.2, "flower": 0.9, "a": 0.25, "glow": [false, false], "a_size": [0.3, 0.45], "b_size": [0.45, 0.7], "pebbles": 0.8},
	"mystic":   {"tall": 1.4, "flower": 0.8, "a": 0.6, "glow": [true, true], "a_size": [0.4, 0.6], "b_size": [0.35, 0.6], "pebbles": 0.7},
	"highland": {"tall": 1.6, "flower": 1.0, "a": 0.5, "glow": [false, false], "a_size": [0.45, 0.7], "b_size": [0.45, 0.7], "pebbles": 2.5},
}
const CHUNK := 12.0
const BUILDS_PER_FRAME := 2

var terrain: WorldTerrain
var hub: HubWorld
var density := 5.0          # tufts tried per m² (most are thinned out by the cover)
var radius := 40.0          # chunks with a corner within this of the camera exist
var _chunks := {}           # Vector2i -> MultiMeshInstance3D (null: nothing grows there)
var _mesh: ArrayMesh
var _mat: ShaderMaterial
var _clump: FastNoiseLite
var _bloom: FastNoiseLite
var _biomes := false        # the per-biome atlas (the prologue island)
var _pebble: ArrayMesh
var _pebble_mat: StandardMaterial3D
var _rock_cols: Array = []  # per biome: its palette's rock tones 1..3


static func available() -> bool:
	return ResourceLoader.exists(ATLAS)


func setup(world: HubWorld, t: WorldTerrain) -> void:
	hub = world
	terrain = t
	if not Gfx.high:
		density = 3.0
		radius = 30.0
	_clump = FastNoiseLite.new()
	_clump.seed = 91
	_clump.frequency = 0.11
	_bloom = FastNoiseLite.new()
	_bloom.seed = 17
	_bloom.frequency = 0.045
	_mesh = _tuft_mesh()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/grass.gdshader")
	_biomes = PrologueData.active() and ResourceLoader.exists(BIOME_ATLAS)
	_mat.set_shader_parameter("atlas", _atlas(BIOME_ATLAS if _biomes else ATLAS))
	_mat.set_shader_parameter("fade", Vector2(radius - 14.0, radius - 4.0))
	if _biomes:
		var grounds := PackedVector3Array()
		for b in PrologueData.GROUND_BIOMES:
			var pal := Palettes.biome(b)
			var g: Color = (pal["grass"][1] as Color).lerp(pal["grass"][2], 0.35)
			grounds.append(Vector3(g.r, g.g, g.b))
			_rock_cols.append([pal["rock"][1], pal["rock"][2], pal["rock"][3]])
		_mat.set_shader_parameter("rows", float(PrologueData.GROUND_BIOMES.size()))
		_mat.set_shader_parameter("atlas_px", Vector2(2048.0, 512.0 * PrologueData.GROUND_BIOMES.size()))
		_mat.set_shader_parameter("grounds", grounds)
		_mat.set_shader_parameter("tint_var", 0.0)
		_mat.set_shader_parameter("glow", 0.9)
		_mat.set_shader_parameter("brightness", 1.3)   # (the cards are painted darker than the lit ground)
		_pebble = _pebble_mesh()
		_pebble_mat = StandardMaterial3D.new()
		_pebble_mat.vertex_color_use_as_albedo = true
		_pebble_mat.roughness = 0.92


## Keep the chunks round the camera built (call every frame). instant: build them all now.
func update(cam: Vector3, feet: Vector3, instant := false) -> void:
	if _mesh == null:
		return
	_mat.set_shader_parameter("push", Vector4(feet.x, feet.y, feet.z, 1.3) if feet != Vector3.INF \
		else Vector4(0, -1000, 0, 1.3))
	var c := to_local(cam)
	var here := Vector2(c.x, c.z)
	var lo := Vector2i(floori((here.x - radius) / CHUNK), floori((here.y - radius) / CHUNK))
	var hi := Vector2i(floori((here.x + radius) / CHUNK), floori((here.y + radius) / CHUNK))
	var want: Array = []
	for cx in range(lo.x, hi.x + 1):
		for cz in range(lo.y, hi.y + 1):
			var k := Vector2i(cx, cz)
			var d := _chunk_dist(k, here)
			if d < radius and not _chunks.has(k):
				want.append([d, k])
	want.sort_custom(func(a, b): return a[0] < b[0])
	var n := want.size() if instant else mini(want.size(), BUILDS_PER_FRAME)
	for i in n:
		var k: Vector2i = want[i][1]
		_chunks[k] = _build(k)
	# Drop the ones left well behind
	for k in _chunks.keys():
		if _chunk_dist(k, here) > radius + CHUNK:
			if _chunks[k] != null:
				(_chunks[k] as Node).queue_free()
			_chunks.erase(k)


## Distance from p to the nearest point of chunk k.
func _chunk_dist(k: Vector2i, p: Vector2) -> float:
	var r := Rect2(Vector2(k) * CHUNK, Vector2.ONE * CHUNK)
	return p.distance_to(Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y)))


func _build(k: Vector2i) -> MultiMeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(k) ^ 0x5eed
	var o := Vector2(k) * CHUNK
	# Blockers (houses, posts) touching this chunk: nothing grows inside them
	var blocks: Array = []
	var box := Rect2(o, Vector2.ONE * CHUNK)
	for b in hub._blockers:
		var bb := Rect2(b[0], Vector2.ZERO).expand(b[1]).grow(float(b[2]))
		if bb.intersects(box):
			blocks.append(b)
	var xf: Array[Transform3D] = []
	var cust: Array[Color] = []
	var tries := int(CHUNK * CHUNK * density)
	var rich := 1.7 if _biomes else 1.0   # (the island: a richer layer, still clumps and accents, not a carpet)
	for i in tries:
		var x := o.x + rng.randf() * CHUNK
		var z := o.y + rng.randf() * CHUNK
		var cv := terrain.cover_at(x, z)   # height, grassiness, path edge
		if cv.y < 0.08 and cv.z < 0.1:
			continue
		var clump := _clump.get_noise_2d(x, z) * 0.5 + 0.5
		# Decor, not a carpet: a few clumps here and there in the meadow, more along the paths' edges,
		# and flower patches
		var bloom := _bloom.get_noise_2d(x, z)
		var keep := cv.y * 0.05 * smoothstep(0.55, 0.85, clump) + cv.z * 0.22 * smoothstep(0.4, 0.75, clump) \
			+ cv.y * 0.04 * smoothstep(0.35, 0.6, bloom)
		keep *= rich
		if rng.randf() > keep or cv.y + cv.z * 0.6 < 0.25:
			continue
		if _blocked(blocks, Vector2(x, z)):
			continue
		# Which card: flowers in their patches (a few along the paths), tall grass at the edges
		var row := 0
		var bc: Dictionary = {}
		if _biomes:   # (the biome a little off the tuft, so the 8 m biome samples don't show as squares)
			row = maxi(terrain.biome_at(x + rng.randf_range(-5.0, 5.0), z + rng.randf_range(-5.0, 5.0)), 0)
			bc = BIOME_COVER[PrologueData.GROUND_BIOMES[row]]
		var p_flower := (0.06 + smoothstep(0.3, 0.55, bloom) * 0.6 + cv.z * 0.1) * float(bc.get("flower", 1.0))
		var cell := 0
		var size := rng.randf_range(0.35, 0.6)
		var lit := 0.0
		if rng.randf() < p_flower:
			if _biomes:
				cell = 2 if (bloom * 0.5 + 0.5 + rng.randf_range(-0.3, 0.3)) < float(bc["a"]) * 1.3 - 0.15 else 3
				var sz: Array = bc["a_size"] if cell == 2 else bc["b_size"]
				size = rng.randf_range(float(sz[0]), float(sz[1]))
				lit = 1.0 if bc["glow"][cell - 2] else 0.0
			else:
				cell = 2 if (bloom + rng.randf_range(-0.3, 0.3)) < 0.45 else 3
				size = rng.randf_range(0.4, 0.6)
		elif rng.randf() < (0.2 + cv.z * 0.3) * float(bc.get("tall", 1.0)):
			cell = 1
			size = rng.randf_range(0.55, 0.85)
		size *= lerpf(0.8, 1.1, clump) * (1.4 if _biomes else 1.0)   # (the island's cards: lush clumps you see)
		var b := Basis(Vector3.UP, rng.randf() * TAU)
		b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.18)) * b
		xf.append(Transform3D(b.scaled(Vector3(size * rng.randf_range(0.9, 1.3), size, size)), Vector3(x, cv.x - 0.04, z)))
		cust.append(Color(cell, rng.randf() * 0.7 + clump * 0.3, row, lit))
	var pebbles := _pebbles(o, rng, blocks) if _biomes else null
	if xf.is_empty():
		return pebbles
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_custom_data(i, cust[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(o.x, -20.0, o.y), Vector3(CHUNK, 320.0, CHUNK))   # (up the mountains too)
	add_child(mmi)
	if pebbles != null:   # (freed with the tufts)
		pebbles.reparent(mmi, false)
	return mmi


## Small stones half sunk in the ground: along the paths' edges, now and then in the grass, many on the
## moors; each in a tone of its biome's rock ramp.
func _pebbles(o: Vector2, rng: RandomNumberGenerator, blocks: Array) -> MultiMeshInstance3D:
	var xf: Array[Transform3D] = []
	var cols: Array[Color] = []
	var tries := int(CHUNK * CHUNK * 0.22)
	for i in tries:
		var x := o.x + rng.randf() * CHUNK
		var z := o.y + rng.randf() * CHUNK
		var cv := terrain.cover_at(x, z)
		var b := maxi(terrain.biome_at(x, z), 0)
		var bc: Dictionary = BIOME_COVER[PrologueData.GROUND_BIOMES[b]]
		var keep := (0.03 + cv.z * 0.5 + (1.0 - cv.y) * 0.08) * float(bc["pebbles"])
		if rng.randf() > keep or (cv.y < 0.02 and cv.z < 0.02 and rng.randf() < 0.7):
			continue
		if _blocked(blocks, Vector2(x, z)):
			continue
		var s := rng.randf_range(0.07, 0.2) * (1.6 if rng.randf() < 0.12 else 1.0)
		var bs := Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3)))
		xf.append(Transform3D(bs.scaled(Vector3(s * rng.randf_range(1.0, 1.6), s * rng.randf_range(0.6, 1.0), s)),
			Vector3(x, cv.x - s * 0.25, z)))
		var tones: Array = _rock_cols[b]
		cols.append((tones[rng.randi() % 3] as Color).lerp(tones[(rng.randi() % 2) + 1], rng.randf() * 0.5))
	if xf.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _pebble
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
		mm.set_instance_color(i, cols[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _pebble_mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = radius - 6.0
	mmi.visibility_range_end_margin = 4.0
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	add_child(mmi)
	return mmi


## A pebble: a lumpy, faceted stone (a squashed, dented low sphere; never a clean ball), radius ~1, flat
## shaded, its underside darker and its top a touch lighter (vertex colour × the instance's tone).
func _pebble_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	const SEG := 7
	const RINGS := 4
	var n := FastNoiseLite.new()
	n.seed = 3
	n.frequency = 1.3
	var pts: Array = []
	for r in RINGS + 1:
		var ring: Array = []
		var phi := PI * r / RINGS
		for k in SEG:
			var th := TAU * k / SEG + r * 0.4
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			var v := d * (1.0 + n.get_noise_3dv(d * 2.0) * 0.35)
			v.y *= 0.62 if v.y > 0.0 else 0.4
			ring.append(v)
		pts.append(ring)
	for r in RINGS:
		for k in SEG:
			var a: Vector3 = pts[r][k]
			var b: Vector3 = pts[r][(k + 1) % SEG]
			var c: Vector3 = pts[r + 1][k]
			var d: Vector3 = pts[r + 1][(k + 1) % SEG]
			for v in [a, d, c, a, b, d]:
				st.set_color(Color.WHITE * lerpf(0.7, 1.08, clampf(v.y + 0.5, 0.0, 1.0)))
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


static func _blocked(blocks: Array, p: Vector2) -> bool:
	for b in blocks:
		var a: Vector2 = b[0]
		var ab: Vector2 = b[1] - a
		var t := 0.0
		if ab.length_squared() > 0.0001:
			t = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		if p.distance_to(a + ab * t) < float(b[2]) + 0.2:
			return true
	return false


## A tuft: three cards round the root, each leaning out like a fan (root at the origin, 1 m tall).
## Normals point up; the shader lights the cards like the ground.
func _tuft_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const ROWS := 3
	for k in 3:
		var a := k * TAU / 3.0 + 0.3
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var verts: Array = []
		for r in ROWS:
			var t := float(r) / (ROWS - 1)
			var centre := out * (0.06 + 0.3 * t * t) + Vector3(0, t * 0.97, 0)
			for sx in [-1.0, 1.0]:
				verts.append([centre + side * float(sx) * 0.55, Vector2((sx + 1.0) * 0.5, 1.0 - t)])
		for r in ROWS - 1:
			var i0 := r * 2
			for idx in [i0, i0 + 1, i0 + 2, i0 + 1, i0 + 3, i0 + 2]:
				st.set_normal(Vector3.UP)
				st.set_uv(verts[idx][1])
				st.add_vertex(verts[idx][0])
	return st.commit()


func _atlas(path: String) -> ImageTexture:
	var img := (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	if img.get_height() > 1024:   # (the biome atlas: 2048 x 2560, a quarter of the memory compressed)
		img.compress(Image.COMPRESS_S3TC)
	return ImageTexture.create_from_image(img)
