class_name AreaDress
extends RefCounted
## Dresses a WorldData.QUEST_SPAWNS monster area so it reads as CORRUPTED without the map. Each area has a
## "theme" key; add a builder here for every new area (rule: every spawn area gets its own theme).
## Everything is code-made low-poly: tint/dead patches are Decals, repeats are MultiMeshes.

static var _blob: GradientTexture2D


## Terrain texture slot (WorldTerrain paints it under the area, grass and flowers removed) per theme.
static func ground_tex(theme: String) -> int:
	match theme:
		"rotting_granary": return PrologueData.tex_id("mystic", "forest")
		"blighted_field": return PrologueData.tex_id("hills", "dirt")
	return -1


## `region` is the WorldRegion (local space), `c` the area's hub-local x/z, `pickups` the hub-local x/z of
## its quest pickups.
static func dress(region: Node3D, theme: String, c: Vector2, rad: float, pickups: Array) -> void:
	var root := Node3D.new()
	root.name = "AreaDress_" + theme
	region.add_child(root)
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(theme)
	match theme:
		"rotting_granary": _granary(root, g, rng, c, rad)
		"blighted_field": _field(root, g, rng, c, rad, pickups)


# ------------------------------------------------------------------ helpers

static func _m(c: Color, rough := 0.95) -> StandardMaterial3D:
	return Models.mat(c, 0.0, rough)


static func _blob_tex() -> GradientTexture2D:
	if _blob == null:
		_blob = GradientTexture2D.new()
		var gr := Gradient.new()
		gr.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.7), Color(1, 1, 1, 0)])
		_blob.gradient = gr
		_blob.fill = GradientTexture2D.FILL_RADIAL
		_blob.fill_from = Vector2(0.5, 0.5)
		_blob.fill_to = Vector2(1.0, 0.5)
		_blob.width = 64
		_blob.height = 64
	return _blob


## A ground-tint decal: `col` multiplies the ground (alpha = strength), r metres round.
static func _tint(root: Node3D, at: Vector3, r: float, col: Color, strength := 1.0) -> void:
	var d := Decal.new()
	d.size = Vector3(r * 2.0, 3.0, r * 2.0)
	d.texture_albedo = _blob_tex()
	d.modulate = Color(col.r, col.g, col.b, strength)
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	d.position = at
	root.add_child(d)


static func _multi(root: Node3D, mesh: Mesh, mat: Material, xfs: Array) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = mat
	root.add_child(mi)


static func _xf(p: Vector3, yaw: float, tilt := Vector3.ZERO, s := Vector3.ONE) -> Transform3D:
	var b := Basis.from_euler(Vector3(tilt.x, yaw, tilt.z)).scaled(s)
	return Transform3D(b, p)


static func _spot(c: Vector2, rad: float, rng: RandomNumberGenerator, min_f := 0.0) -> Vector2:
	return c + Vector2.from_angle(rng.randf() * TAU) * rad * lerpf(min_f, 1.0, sqrt(rng.randf()))


## Drifting specks (flies / spores / ash) over a spot.
static func _motes(root: Node3D, at: Vector3, r: float, col: Color, grav: float, amount := 24, size := 0.07) -> void:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.position = at + Vector3(0, 1.2, 0)
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(r, 0.8, r)
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.9
	p.gravity = Vector3(0, grav, 0)
	var q := BoxMesh.new()
	q.size = Vector3(size, size, size)
	p.mesh = q
	var mt := StandardMaterial3D.new()
	mt.albedo_color = col
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	p.material_override = mt
	root.add_child(p)


## A closed prism "board": width w along x, thickness t, length l (z), as a box (planks, beams).
static func _plank(parent: Node3D, mat: Material, p: Vector3, size: Vector3, rot: Vector3) -> void:
	Models.part(parent, Models.box(size.x, size.y, size.z), mat, p, rot)


# ------------------------------------------------------------------ the Rotting Granary

static func _granary(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float) -> void:
	var wood := _m(Color(0.36, 0.32, 0.25))
	var wood_d := _m(Color(0.16, 0.15, 0.12))
	var fungus := Models.mat(Color(0.36, 0.5, 0.3), 0.2)
	var mould := _m(Color(0.07, 0.08, 0.06))
	var sack := _m(Color(0.3, 0.3, 0.2))
	var straw := _m(Color(0.42, 0.37, 0.2))
	var bone := _m(Color(0.72, 0.7, 0.6))
	var c3: Vector3 = g.call(c)
	# ground: dead ring, green-grey sick tint, black nest floor
	# the half-fallen barn, west of the nest
	var barn := Node3D.new()
	var bp: Vector3 = g.call(c + Vector2(-rad * 0.5, -rad * 0.2))
	barn.position = bp
	barn.rotation.y = 0.5
	root.add_child(barn)
	var fung_xf: Array = []
	# standing back wall + left wall, boards missing
	for i in 9:
		var h := 3.6 - (0.5 * i if i > 5 else 0.0) - rng.randf() * 0.3
		_plank(barn, wood if i % 2 == 0 else wood_d, Vector3(-4 + i * 0.95, h * 0.5, -3), Vector3(0.9, h, 0.25), Vector3(0, 0, rng.randf_range(-0.04, 0.04)))
	for i in 6:
		var h2 := 3.4 - i * 0.45
		_plank(barn, wood if i % 2 == 0 else wood_d, Vector3(-4.3, h2 * 0.5, -2.4 + i * 0.95), Vector3(0.25, h2, 0.9), Vector3(rng.randf_range(-0.05, 0.05), 0, 0))
	# posts and the collapsed roof leaning from the wall to the ground
	for px in [-4.2, 0.2, 4.0]:
		_plank(barn, wood_d, Vector3(px, 2.0, -2.9), Vector3(0.35, 4.0 if px < 1 else 2.2, 0.35), Vector3(0, 0, 0 if px < 1 else 0.35))
	_plank(barn, wood_d, Vector3(0.5, 2.2, 0.2), Vector3(9.0, 0.22, 4.4), Vector3(0.62, 0, -0.08))
	_plank(barn, wood, Vector3(2.0, 0.7, 2.6), Vector3(5.0, 0.18, 3.0), Vector3(0.12, 0.2, 0.1))
	for i in 5:   # rafters sticking out
		_plank(barn, wood_d, Vector3(-3.2 + i * 1.8, 3.2, -0.5), Vector3(0.18, 0.18, 4.8), Vector3(0.62, 0, 0))
	# grey-green fungus: shelf blobs up the walls (flat wedge boxes) 
	for i in 60:
		var wx := rng.randf_range(-3.8, 3.6)
		var wy := rng.randf_range(0.3, 2.8)
		fung_xf.append(_xf(Vector3(wx, wy, -2.78 + rng.randf() * 0.1), rng.randf() * TAU, Vector3(0, 0, 0), Vector3(rng.randf_range(0.9, 1.9), 0.9, 0.9)))
	for i in 22:
		fung_xf.append(_xf(Vector3(-4.1, rng.randf_range(0.3, 2.4), rng.randf_range(-2.2, 2.6)), rng.randf() * TAU, Vector3.ZERO, Vector3(0.9, 0.9, 1.6)))
	var fung_mesh := Models.cyl(0.35, 0.5, 0.3)
	fung_mesh.radial_segments = 6
	_multi(barn, fung_mesh, fungus, fung_xf)
	# bracket fungus clumps round the barn foot and the nest, and over the sacks
	var gf: Array = []
	for i in 70:
		var fp := _spot(c + Vector2(-rad * 0.3, -rad * 0.1), rad * 0.9, rng, 0.0)
		gf.append(_xf((g.call(fp) as Vector3) + Vector3(0, 0.12, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.55, 0.7, 0.55) * rng.randf_range(0.6, 1.5)))
	_multi(root, fung_mesh, fungus, gf)
	# split sacks, black with mould, spilling rotten grain
	var sack_xf: Array = []
	var spill_xf: Array = []
	for i in 14:
		var s := _spot(c, rad * 0.8, rng, 0.15)
		var sp: Vector3 = g.call(s)
		sack_xf.append(_xf(sp + Vector3(0, 0.3, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.7, 0.6, 0.9)))
		for j in 3:
			spill_xf.append(_xf(sp + Vector3(rng.randf_range(-0.9, 0.9), 0.05, rng.randf_range(-0.9, 0.9)), rng.randf() * TAU, Vector3.ZERO, Vector3(0.25, 0.1, 0.2) * rng.randf_range(0.6, 1.4)))
	_multi(root, Models.box(1.0, 1.0, 1.0), sack, sack_xf)
	# the black mould streak down each sack: a dark box lid on top
	var lid_xf: Array = []
	for t in sack_xf:
		var tt: Transform3D = t
		lid_xf.append(Transform3D(tt.basis.scaled(Vector3(0.8, 0.25, 0.8)), tt.origin + tt.basis.y * 0.33))
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, lid_xf)
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, spill_xf)
	# the Rat Queen's nest at the centre: straw heap, rotten grain, bones
	var nest: Array = []
	for i in 16:
		var a := TAU * i / 16.0 + rng.randf() * 0.2
		nest.append(_xf(c3 + Vector3(cos(a), 0.25 + rng.randf() * 0.3, sin(a)) * rng.randf_range(1.6, 2.6), a, Vector3(0.3, 0, 0.3), Vector3(0.9, 0.5, 0.6)))
	_multi(root, Models.box(1.0, 0.5, 1.0), straw, nest)
	var mound := Models.part(root, Models.cyl(1.0, 2.0, 0.7), mould, c3 + Vector3(0, 0.3, 0))
	mound.scale = Vector3(1.4, 1.0, 1.4)
	var bones: Array = []
	for i in 14:
		var bp2 := c3 + Vector3(rng.randf_range(-3, 3), 0.15, rng.randf_range(-3, 3))
		bones.append(_xf(bp2, rng.randf() * TAU, Vector3(0, 0, PI * 0.5 + rng.randf_range(-0.3, 0.3)), Vector3(0.12, 0.7, 0.12) * rng.randf_range(0.6, 1.3)))
	var bm := Models.cyl(1.0, 1.0, 1.0)
	bm.radial_segments = 5
	_multi(root, bm, bone, bones)
	# a few mouldy skulls: boxy
	for i in 3:
		var sk := Models.part(root, Models.box(0.3, 0.22, 0.34), bone, c3 + Vector3(rng.randf_range(-2.5, 2.5), 0.25, rng.randf_range(-2.5, 2.5)))
		sk.rotation.y = rng.randf() * TAU
	_motes(root, c3, rad * 0.8, Color(0.1, 0.1, 0.08), 0.1, 22, 0.06)   # flies
	_motes(root, c3, rad * 0.9, Color(0.55, 0.7, 0.4, 0.8), 0.15, 18, 0.1)   # spores
	var lt := OmniLight3D.new()
	lt.light_color = Color(0.5, 0.8, 0.4)
	lt.light_energy = 0.5
	lt.omni_range = rad * 1.6
	lt.position = c3 + Vector3(0, 2.0, 0)
	root.add_child(lt)


# ------------------------------------------------------------------ the Blighted Field

static func _field(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float, pickups: Array) -> void:
	var dead_wood := _m(Color(0.2, 0.18, 0.16))
	var leaf := _m(Color(0.4, 0.38, 0.3))
	var leaf_d := _m(Color(0.27, 0.25, 0.2))
	var ash := _m(Color(0.5, 0.5, 0.48))
	var cloth := _m(Color(0.32, 0.3, 0.27))
	var mud := _m(Color(0.05, 0.05, 0.05), 0.4)
	var nest_m := _m(Color(0.12, 0.1, 0.08))
	var c3: Vector3 = g.call(c)
	# black-brown wet mud wallows: glossy pool with a raised lumpy rim
	var wet := Models.mat(Color(0.05, 0.035, 0.03), 0.0, 0.12)
	var lump := _m(Color(0.12, 0.08, 0.06), 0.85)
	var lumps: Array = []
	for i in 3:
		var s2 := _spot(c, rad * 0.8, rng, 0.45)
		var wp: Vector3 = g.call(s2)
		var wr := rng.randf_range(1.8, 2.6)
		var yaw := rng.randf() * TAU
		var pool := Models.part(root, Models.cyl(1.0, 1.0, 0.1), wet, wp + Vector3(0, 0.1, 0), Vector3(0, yaw, 0), Vector3(wr, 1, wr * 0.7))
		pool.mesh = pool.mesh
		for k in 14:
			var an := TAU * k / 14.0
			var ex := Vector3(cos(an) * wr, 0.0, sin(an) * wr * 0.7).rotated(Vector3.UP, yaw)
			lumps.append(_xf(wp + ex * 1.05 + Vector3(0, 0.12, 0), yaw + an, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.7, 0.45, 0.6) * rng.randf_range(0.8, 1.4)))
	_multi(root, Models.box(1.0, 0.5, 1.0), lump, lumps)
	# withered cabbages in rows (the pickups among them): layered cupped leaf shells round a core
	var cabm := Models.mat(Color(0.55, 0.55, 0.5), 0.0, 0.95)
	cabm.rim_enabled = false
	cabm.vertex_color_use_as_albedo = true
	cabm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var closed: Array = []
	var burst: Array = []
	var spots: Array = []
	for p in pickups:
		spots.append(p)
	for k in range(-3, 4):
		var rz := c.y + k * 2.5
		var ix := -rad * 0.8
		while ix < rad * 0.8:
			var q := Vector2(c.x + ix + rng.randf_range(-0.2, 0.2), rz + rng.randf_range(-0.2, 0.2))
			if q.distance_to(c) < rad * 0.95 and rng.randf() > 0.25:
				spots.append(q)
			ix += 1.7
	for i in spots.size():
		var cp: Vector3 = g.call(spots[i])
		var flop := rng.randf() < 0.18
		var t := _xf(cp, rng.randf() * TAU, Vector3(rng.randf_range(-0.15, 0.15) + (0.6 if flop else 0.0), 0, rng.randf_range(-0.15, 0.15)), Vector3.ONE * rng.randf_range(0.9, 1.5))
		(burst if i % 3 == 0 or flop else closed).append(t)
	_multi(root, _cabbage_mesh(false, 11), cabm, closed)
	_multi(root, _cabbage_mesh(true, 12), cabm, burst)
	# torn leaning scarecrow
	var sc := Node3D.new()
	sc.position = g.call(c + Vector2(-rad * 0.55 + 3.0, -rad * 0.45 + 2.5))
	sc.rotation = Vector3(0.0, 0.9, 0.3)
	sc.scale = Vector3.ONE * 1.25
	root.add_child(sc)
	_plank(sc, dead_wood, Vector3(0, 1.3, 0), Vector3(0.14, 2.6, 0.14), Vector3.ZERO)
	_plank(sc, dead_wood, Vector3(0, 1.9, 0), Vector3(2.0, 0.12, 0.12), Vector3(0, 0, 0.1))
	_plank(sc, cloth, Vector3(0, 1.45, 0), Vector3(0.7, 0.95, 0.12), Vector3(0, 0, 0.05))
	_plank(sc, cloth, Vector3(0.65, 1.05, 0.02), Vector3(0.18, 0.7, 0.04), Vector3(0, 0, 0.15))   # torn flaps
	_plank(sc, cloth, Vector3(-0.7, 1.1, 0.02), Vector3(0.2, 0.55, 0.04), Vector3(0, 0, -0.2))
	Models.part(sc, Models.box(0.36, 0.4, 0.34), _m(Color(0.34, 0.3, 0.22)), Vector3(0.05, 2.5, 0), Vector3(0, 0, 0.3))
	_plank(sc, dead_wood, Vector3(0.05, 2.78, 0), Vector3(0.6, 0.06, 0.6), Vector3(0, 0, 0.3))
	# dead tree with crows' nests
	var tree := Node3D.new()
	tree.position = g.call(c + Vector2(-rad * 0.55, -rad * 0.45))
	root.add_child(tree)
	Models.part(tree, Models.cyl(0.18, 0.4, 5.0), dead_wood, Vector3(0, 2.5, 0), Vector3(0, 0, 0.06))
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf()
		var br := Models.part(tree, Models.cyl(0.04, 0.14, 2.4), dead_wood, Vector3(cos(a) * 0.9, 3.8 + rng.randf() * 1.0, sin(a) * 0.9))
		br.rotation = Vector3(sin(a) * 1.0, 0, -cos(a) * 1.0)
	for i in 3:
		var a2 := TAU * i / 3.0 + 0.4
		var np := Vector3(cos(a2) * 0.8, 3.7 + i * 0.5, sin(a2) * 0.8)
		var n := Models.part(tree, Models.cyl(0.45, 0.28, 0.3), nest_m, np)
		n.rotation.y = a2
		for j in 3:   # twig rim
			Models.part(tree, Models.box(0.6, 0.05, 0.05), dead_wood, np + Vector3(0, 0.15, 0), Vector3(0, j * 1.05, 0.2))
	# broken fence along the east edge: posts leaning, rails snapped
	var fence := Node3D.new()
	fence.position = g.call(c + Vector2(0, rad * 0.95))
	root.add_child(fence)
	for i in 8:
		var fx := -rad * 0.9 + i * rad * 0.26
		var broken := i == 3 or i == 4
		var post := Models.part(fence, Models.box(0.2, 1.3 if not broken else 0.7, 0.2), dead_wood, Vector3(fx, 0.6, 0), Vector3(0, 0, rng.randf_range(-0.25, 0.25)))
		post.rotation.x = rng.randf_range(-0.15, 0.15)
		if not broken and i < 7:
			_plank(fence, dead_wood, Vector3(fx + rad * 0.13, 0.9, 0), Vector3(rad * 0.26, 0.12, 0.08), Vector3(0, 0, rng.randf_range(-0.05, 0.05)))
	_plank(fence, dead_wood, Vector3(-rad * 0.1, 0.12, 0.5), Vector3(2.0, 0.1, 0.1), Vector3(0, 0.4, 0.05))   # a rail on the ground
	_motes(root, c3, rad, Color(0.7, 0.7, 0.72, 0.8), -0.15, 20, 0.05)   # ash falling


## A cabbage: a core and layers of cupped, folded leaf shells (outer ones brown-grey with yellow edges,
## inner ones grey-green); `open` = burst apart, flatter and wider.
static func _cabbage_mesh(open: bool, seed_: int) -> ArrayMesh:
	var r := RandomNumberGenerator.new()
	r.seed = seed_
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var layers := [[6, 0.34, 0.5 if not open else 0.15, 0.3], [5, 0.3, 0.95 if not open else 0.5, 0.2], [3, 0.2, 1.25 if not open else 0.9, 0.1]]
	for li in layers.size():
		var L: Array = layers[li]
		for k in int(L[0]):
			var yaw: float = TAU * k / float(L[0]) + li * 0.5 + r.randf() * 0.3
			var b := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -float(L[2]) - r.randf() * 0.2)
			var tf := Transform3D(b, Vector3(0, 0.05 + float(L[3]), 0) + Basis(Vector3.UP, yaw) * Vector3(0, 0, 0.04))
			var base := Color(0.16, 0.14, 0.1).lerp(Color(0.2, 0.22, 0.14), li / 2.0)
			var edge := Color(0.4, 0.34, 0.1) if r.randf() < 0.5 else Color(0.12, 0.1, 0.07)
			_leaf(st, tf, 0.42 - li * 0.08, 0.34 - li * 0.06, base * r.randf_range(0.85, 1.1), edge)
	st.generate_normals()
	return st.commit()


static func _leaf(st: SurfaceTool, tf: Transform3D, ln: float, w: float, base: Color, edge: Color) -> void:
	var pts := [Vector3(0, 0, 0), Vector3(-w * 0.5, ln * 0.18, ln * 0.45), Vector3(w * 0.5, ln * 0.18, ln * 0.45), Vector3(0, 0, ln * 0.5),
		Vector3(-w * 0.3, ln * 0.3, ln * 0.92), Vector3(w * 0.3, ln * 0.3, ln * 0.92), Vector3(0, ln * 0.1, ln)]
	var cols := [base, edge, edge, base, edge, edge, edge]
	var tris := [[0, 1, 3], [0, 3, 2], [1, 4, 3], [3, 4, 6], [3, 6, 5], [2, 3, 5]]
	for t in tris:
		for i in t:
			st.set_color(cols[i])
			st.add_vertex(tf * (pts[i] as Vector3))
