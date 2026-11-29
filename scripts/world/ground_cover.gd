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
	_mat.set_shader_parameter("atlas", _atlas())
	_mat.set_shader_parameter("fade", Vector2(radius - 14.0, radius - 4.0))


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
		if rng.randf() > keep or cv.y + cv.z * 0.6 < 0.25:
			continue
		if _blocked(blocks, Vector2(x, z)):
			continue
		# Which card: flowers in their patches (a few along the paths), tall grass at the edges
		var p_flower := 0.06 + smoothstep(0.3, 0.55, bloom) * 0.6 + cv.z * 0.1
		var cell := 0
		var size := rng.randf_range(0.35, 0.6)
		if rng.randf() < p_flower:
			cell = 2 if (bloom + rng.randf_range(-0.3, 0.3)) < 0.45 else 3
			size = rng.randf_range(0.4, 0.6)
		elif rng.randf() < 0.2 + cv.z * 0.3:
			cell = 1
			size = rng.randf_range(0.55, 0.85)
		size *= lerpf(0.8, 1.1, clump)
		var b := Basis(Vector3.UP, rng.randf() * TAU)
		b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.18)) * b
		xf.append(Transform3D(b.scaled(Vector3(size * rng.randf_range(0.9, 1.3), size, size)), Vector3(x, cv.x - 0.04, z)))
		cust.append(Color(cell, rng.randf() * 0.7 + clump * 0.3, 0, 0))
	if xf.is_empty():
		return null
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
	return mmi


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


func _atlas() -> ImageTexture:
	var img := (load(ATLAS) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
