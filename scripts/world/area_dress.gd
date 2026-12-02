class_name AreaDress
extends RefCounted
## Dresses a WorldData.QUEST_SPAWNS monster area so it reads as CORRUPTED without the map. Each area has a
## "theme" key; add a builder here for every new area (rule: every spawn area gets its own theme).
## Everything is code-made low-poly; repeats are MultiMeshes, the air is one to three particle emitters.
## The ground under the area is repainted by WorldTerrain._blight (ground_tex), grass and flowers removed.


## Terrain texture slot (WorldTerrain paints it under the area, grass and flowers removed) per theme.
static func ground_tex(theme: String) -> int:
	match theme:
		"rotting_granary": return PrologueData.tex_id("mystic", "forest")
		"blighted_field": return PrologueData.tex_id("highland", "dirt")
		"trampled_pasture", "wolf_den", "levy_pen": return PrologueData.tex_id("highland", "dirt")
	return -1


## Half extents (m) of a rectangular area ("rect": [w, h] in QUEST_SPAWNS).
static func rect_half(area: Dictionary) -> Vector2:
	return Vector2(float(area["rect"][0]), float(area["rect"][1])) * 0.5


## The village's hub-local centre.
static func village_centre(vid: String) -> Vector2:
	for v in PrologueData.layout.get("villages", []):
		if String(v["id"]) == vid:
			return v["centre"]
	return Vector2.ZERO


## The footpath to an area, hub-local, from the road it leaves to the area's gate or edge: generated with the
## roads (PrologueGen._area_paths, RoadGen) and carved, painted and bridged like them. Empty on old bakes.
static func path_points(vid: String, area: Dictionary) -> PackedVector2Array:
	return _way(vid, area, "path")


## A field's farm track, hub-local, from the shack door round the north strip to the path at the gate
## (PrologueGen._area_paths). Empty without one.
static func farm_track(vid: String, area: Dictionary) -> PackedVector2Array:
	return _way(vid, area, "track")


static func _way(vid: String, area: Dictionary, kind: String) -> PackedVector2Array:
	var tag := vid + "/" + String(area["id"])
	for r in PrologueData.layout.get("roads", []):
		if String(r.get("area", "")) == tag and String(r["kind"]) == kind:
			return r["pts"]
	return PackedVector2Array()


## Sparse path decorations: a few stones along the verge, one fence bit near the area end (the fingerpost at
## the road junction is WayDecor's).
static func dress_path(region: Node3D, vid: String, area: Dictionary) -> void:
	var pts := path_points(vid, area)
	if pts.size() < 20:
		return
	_region = region
	var root := Node3D.new()
	root.name = "AreaPath_" + String(area["id"])
	region.add_child(root)
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(area["id"]))
	var wood := _rp("timber", 0.85, 0.2, 0.0)
	var hw := 0.9
	var stones: Array = []
	var smesh := Models.cyl(0.35, 0.5, 0.35)
	smesh.radial_segments = 6
	for i in range(10, pts.size() - 10, 11):
		var nm := Vector2(-(pts[i + 1] - pts[i - 1]).normalized().y, (pts[i + 1] - pts[i - 1]).normalized().x)
		if rng.randf() < 0.6:
			var q: Vector2 = pts[i] + nm * (hw + rng.randf_range(0.8, 1.8)) * (1.0 if rng.randf() < 0.5 else -1.0)
			stones.append(_xf((g.call(q) as Vector3) + Vector3(0, 0.05, 0), rng.randf() * TAU, Vector3.ZERO, Vector3(1, 0.7, 1) * rng.randf_range(0.5, 1.2)))
	_multi(root, smesh, _rp("stone", 0.8, 0.3, 0.0), stones)
	var e := pts.size() - 12
	var nm2 := Vector2(-(pts[e + 1] - pts[e - 1]).normalized().y, (pts[e + 1] - pts[e - 1]).normalized().x)
	_fence(root, g, rng, pts[e] + nm2 * (hw + 1.4), pts[e + 6] + nm2 * (hw + 1.4), wood)


## Themed monster areas as [hub-local centre, radius] (the baked trees keep out of them; WorldTerrain paints them).
static func areas() -> Array:
	var out: Array = []
	for vid in WorldData.QUEST_SPAWNS:
		var vc := Vector2.ZERO
		for v in PrologueData.layout.get("villages", []):
			if String(v["id"]) == vid:
				vc = v["centre"]
		for a in WorldData.QUEST_SPAWNS[vid].get("areas", []):
			if a.has("theme"):
				out.append([vc + Vector2(float(a["at"][0]), float(a["at"][1])), (rect_half(a).length() + 8.0) if a.has("rect") else float(a["radius"])])
		var dg: Dictionary = WorldData.DUNGEONS.get(vid, {})
		if not dg.is_empty():   # the dungeon's outcrop + the trodden ground before its door (DungeonGate)
			var at := vc + Vector2(float(dg["at"][0]), float(dg["at"][1]))
			var fw := (vc + Vector2(float(dg["face"][0]), float(dg["face"][1])) - at).normalized()
			out.append([at - fw * 2.0, 17.0])
	return out


## `region` is the WorldRegion (local space), `c` the area's hub-local x/z, `pickups` the hub-local x/z of
## its quest pickups.
static func dress(region: Node3D, theme: String, c: Vector2, rad: float, pickups: Array, area := {}) -> void:
	_region = region
	print("[area] %s dressed at %s" % [theme, c.snapped(Vector2.ONE)])
	var root := Node3D.new()
	root.name = "AreaDress_" + theme
	region.add_child(root)
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(theme)
	match theme:
		"rotting_granary": _granary(root, g, rng, c, rad)
		"blighted_field": _field(root, g, rng, c, rad, pickups, area)
		"trampled_pasture": _pasture(root, g, rng, c, rad)
		"wolf_den": _den(root, g, rng, c, rad)
		"levy_pen": _levy_pen(root, g, rng, c, rad)


# ------------------------------------------------------------------ helpers

static var _rp_cache := {}
static var _region: Node3D   # the WorldRegion being dressed (ground heights, blockers)


## A painted building material (BuildingGen.materials key: "plank", "timber", "thatch", "roof_wood", "stone",
## "cloth"...) in Millbrook's palette, triplanar, darkened / desaturated and mouldy: shaders/area_ramp.gdshader.
static func _rp(key: String, dark := 0.8, desat := 0.3, mould := 0.0, mould_col := Color(0.1, 0.16, 0.08), scale := 0.5) -> ShaderMaterial:
	var ck := "%s|%s|%s|%s|%s|%s" % [key, dark, desat, mould, mould_col, scale]
	if _rp_cache.has(ck):
		return _rp_cache[ck]
	var base: ShaderMaterial = BuildingGen.materials("millbrook")[key]
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/area_ramp.gdshader")
	for k in ["c0", "c1", "c2", "c3", "lo", "hi", "tone_tex", "normal_tex"]:
		m.set_shader_parameter(k, base.get_shader_parameter(k))
	m.set_shader_parameter("dark", dark)
	m.set_shader_parameter("desat", desat)
	m.set_shader_parameter("mould", mould)
	m.set_shader_parameter("mould_col", mould_col)
	m.set_shader_parameter("uv_scale", scale)
	_rp_cache[ck] = m
	return m


static func _m(c: Color, rough := 0.95) -> StandardMaterial3D:
	return Models.mat(c, 0.0, rough)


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


## A box (planks, beams) of `size` at `p`, rotated by `rot`.
static func _plank(parent: Node3D, mat: Material, p: Vector3, size: Vector3, rot: Vector3) -> MeshInstance3D:
	return Models.part(parent, Models.box(size.x, size.y, size.z), mat, p, rot)


static var _glow_tex: GradientTexture2D


## A soft billboard mote: `col` additive glow (spores) or plain dark specks (flies).
static func _mote_mat(col: Color, glow: bool) -> StandardMaterial3D:
	if _glow_tex == null:
		_glow_tex = GradientTexture2D.new()
		var gr := Gradient.new()
		gr.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		gr.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.35), Color(1, 1, 1, 0)])
		_glow_tex.gradient = gr
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(1.0, 0.5)
		_glow_tex.width = 32
		_glow_tex.height = 32
	var mt := StandardMaterial3D.new()
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mt.vertex_color_use_as_albedo = false
	mt.albedo_color = col
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow:
		mt.albedo_texture = _glow_tex
		mt.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mt


## One particle emitter (GPU; CPU twin on the compatibility renderer). `shape`: box half-extents (Vector3) or
## a sphere radius (float). `turb`: buzzing flies.
static func _emitter(root: Node3D, at: Vector3, shape: Variant, amount: int, life: float, size: float, col: Color,
		glow: bool, vel: float, grav: float, turb := false) -> void:
	var pm := ParticleProcessMaterial.new()
	if shape is Vector3:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = shape
	else:
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = float(shape)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 180.0
	pm.initial_velocity_min = vel * 0.3
	pm.initial_velocity_max = vel
	pm.gravity = Vector3(0, grav, 0)
	pm.damping_min = 0.2
	pm.damping_max = 0.6
	if turb:
		pm.turbulence_enabled = true
		pm.turbulence_noise_strength = 3.0
		pm.turbulence_noise_scale = 2.5
		pm.turbulence_influence_min = 0.4
		pm.turbulence_influence_max = 0.9
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = _mote_mat(col, glow)
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.process_material = pm
	p.draw_pass_1 = q
	p.position = at
	var ext: Vector3 = shape if shape is Vector3 else Vector3.ONE * float(shape)
	p.visibility_aabb = AABB(-ext - Vector3(3, 3, 3), (ext + Vector3(3, 3, 3)) * 2.0)
	p.local_coords = false
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		var cp := CPUParticles3D.new()
		cp.convert_from_particles(p)
		cp.position = at
		root.add_child(cp)
		p.free()
	else:
		root.add_child(p)


## The transform from `n`'s local space to the dressed region's (n and its parents up to the region).
static func _to_region(n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var cur: Node = n
	while cur != null and cur != _region:
		t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t


## The ground's height in `n`'s local space under its local point (x, z) (n placed, yawed, not tilted).
static func _gy(n: Node3D, x: float, z: float) -> float:
	var t := _to_region(n)
	var rp := t * Vector3(x, 0, z)
	var gp: Vector3 = _region.call("_quest_local", Vector2(rp.x + _region.position.x, rp.z + _region.position.z))
	return (t.affine_inverse() * Vector3(rp.x, gp.y, rp.z)).y


## The ground under hub-local `p` (region-local result) at its lowest within `r`: whatever stands there has
## no gap under any edge (the uphill side is buried instead).
static func _low(g: Callable, p: Vector2, r: float) -> Vector3:
	var q: Vector3 = g.call(p)
	for k in 6:
		q.y = minf(q.y, (g.call(p + Vector2.from_angle(TAU * k / 6.0) * r) as Vector3).y)
	return q


## A transform lying on the ground at hub-local `p` (tilted to the slope), raised `lift` along the normal.
static func _flat_on(g: Callable, p: Vector2, yaw: float, s: Vector3, lift := 0.0, e := 0.8) -> Transform3D:
	var q: Vector3 = g.call(p)
	var hx: float = (g.call(p + Vector2(e, 0)) as Vector3).y - (g.call(p - Vector2(e, 0)) as Vector3).y
	var hz: float = (g.call(p + Vector2(0, e)) as Vector3).y - (g.call(p - Vector2(0, e)) as Vector3).y
	var nrm := Vector3(-hx, 2.0 * e, -hz).normalized()
	var b := Basis(Quaternion(Vector3.UP, nrm)) * Basis(Vector3.UP, yaw)
	return Transform3D(b * Basis.from_scale(s), q + nrm * lift)


## Solid: a capsule from `a` to `b` (in `n`'s local space, heights ignored) the hero and mobs bump into
## (HubWorld._blockers via the region).
static func _solid(n: Node3D, a: Vector3, b: Vector3, r: float) -> void:
	if _region == null or not _region.has_method("_block_line"):
		return
	var t := _to_region(n)
	_region.call("_block_line", t * a, t * b, r * t.basis.x.length())


## A board / beam whose centre line runs from `a` to `b` (+ `over` past each end), `w` wide across
## (horizontal) and `h` thick, raised `lift` along its own up: lift = h / 2 puts its underside on the line.
static func _beam(parent: Node3D, mat: Material, a: Vector3, b: Vector3, w: float, h: float, lift := 0.0, over := 0.0) -> MeshInstance3D:
	var d := b - a
	var ln := d.length()
	var x := d / maxf(ln, 0.001)
	var z := x.cross(Vector3.UP)
	if z.length() < 0.05:
		z = x.cross(Vector3.BACK)
	z = z.normalized()
	var y := z.cross(x).normalized()
	var mi := MeshInstance3D.new()
	mi.mesh = Models.box(ln + over * 2.0, h, w)
	mi.material_override = mat
	mi.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5 + y * lift)
	parent.add_child(mi)
	return mi


## A wrecked wooden shack (or barn), `size` = width (x), eave height (y), depth (z); the doorway in the front
## (+z). Everything rests on what holds it. One end still stands: boards sunk 0.3 m into the ground (their feet
## follow the slope, their tops level), plates on the wall tops, rafters from the plates up to a ridge beam, a
## roof on the rafters with a hole in it. The other end has fallen in: wall stubs, the snapped ridge beam
## leaning from the standing end down to the floor, rafters from the stubs onto it with roof sections on
## them, a plate fallen off its post, loose boards half sunk in the dirt. The door leans by the doorway.
## The walls are solid; the doorway leads into the standing half.
static func _shack(parent: Node3D, pos: Vector3, yaw: float, size: Vector3, rng: RandomNumberGenerator,
		wood: Material, wood_d: Material, fungus: Material = null, roof: Material = null) -> Node3D:
	if roof == null:
		roof = wood_d
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	parent.add_child(n)
	var k := clampf(size.x / 5.0, 1.0, 1.7)   # (a barn: thicker timber)
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var H := size.y                  # wall tops
	var bw := 0.55 * k               # board width
	var bt := 0.12 * k               # board thickness
	var pt := 0.17 * k               # plates, posts, rafters
	var rt := 0.16 * k               # roof thickness
	var Ht := H + pt                 # plate tops = rafter undersides at the eaves
	var Hr := Ht + hz * 0.65         # rafter undersides at the ridge
	var xc := lerpf(-hx, hx, rng.randf_range(0.36, 0.46))   # x < xc has fallen in
	var dm := lerpf(xc, hx, 0.5)
	var door := Vector2(dm - 0.6 * k, dm + 0.6 * k)
	var mats := [wood, wood_d]
	var back: Array = []   # back wall boards [x, ground, top] (fungus)
	var stubs := {-1: [], 1: []}   # fallen-in end's long-wall boards [x, top]
	# the long walls: back (z = -hz) and front (+z, the doorway in the standing half)
	for s: int in [-1, 1]:
		var zf := s * (hz - bt * 0.5)
		var i := 0
		var bx := -hx + bw * 0.5
		while bx < hx:
			var x := bx
			bx += bw
			i += 1
			if s == 1 and x > door.x and x < door.y:
				continue
			var top := H
			var tilt := 0.0
			if x < xc:   # broken off, lower towards the far end, some gone
				if rng.randf() < 0.15:
					continue
				top = lerpf(0.3, H * 0.75, (x + hx) / (xc + hx)) * rng.randf_range(0.55, 1.0)
				tilt = rng.randf_range(-0.07, 0.07)
				stubs[s].append([x, top])
			elif rng.randf() < 0.07 and x < hx - bw:
				continue   # a board missing (a gap under the plate)
			var gy := _gy(n, x, zf)
			var foot := gy - 0.3
			_plank(n, mats[i % 2], Vector3(x, (foot + top) * 0.5, zf), Vector3(bw * 0.94, top - foot, bt), Vector3(0, 0, tilt))
			if s == -1:
				back.append([x, gy, top])
	var roof_y := func(z: float) -> float: return Ht + (hz - absf(z)) / hz * (Hr - Ht)
	# the standing gable end (x = +hx): boards up under the rafters
	var bz := -hz + bw * 0.5
	var j := 0
	while bz < hz:
		var foot2 := _gy(n, hx - bt * 0.5, bz) - 0.3
		var top2: float = roof_y.call(absf(bz) + bw * 0.5)
		_plank(n, mats[j % 2], Vector3(hx - bt * 0.5, (foot2 + top2) * 0.5, bz), Vector3(bt, top2 - foot2, bw * 0.94), Vector3.ZERO)
		bz += bw
		j += 1
	# the fallen end (x = -hx): low stubs
	bz = -hz + bw * 0.5
	while bz < hz:
		if rng.randf() < 0.65:
			var foot3 := _gy(n, -hx + bt * 0.5, bz) - 0.3
			var top3 := rng.randf_range(0.25, 0.8) * k
			_plank(n, wood_d, Vector3(-hx + bt * 0.5, (foot3 + top3) * 0.5, bz), Vector3(bt, top3 - foot3, bw * 0.94), Vector3(rng.randf_range(-0.08, 0.08), 0, 0))
		bz += bw
	# corner posts: full height at the standing end and the break line, stubs at the far end
	for s: int in [-1, 1]:
		for px in [hx - pt * 0.5, xc]:
			_beam(n, wood_d, Vector3(px, _gy(n, px, s * (hz - pt * 0.5)) - 0.35, s * (hz - pt * 0.5)), Vector3(px, H, s * (hz - pt * 0.5)), pt * 1.2, pt * 1.2)
		_beam(n, wood_d, Vector3(-hx + pt * 0.5, _gy(n, -hx, s * hz) - 0.35, s * (hz - pt * 0.5)),
			Vector3(-hx + pt * 0.5, rng.randf_range(0.5, 1.0) * k, s * (hz - pt * 0.5)), pt * 1.2, pt * 1.2)
	# plates on the standing walls' tops
	for s: int in [-1, 1]:
		_beam(n, wood_d, Vector3(xc - pt * 0.6, H, s * (hz - pt * 0.5)), Vector3(hx, H, s * (hz - pt * 0.5)), pt, pt, pt * 0.5, pt * 0.5)
	_beam(n, wood_d, Vector3(hx - pt * 0.5, H, -hz), Vector3(hx - pt * 0.5, H, hz), pt, pt, pt * 0.5)
	# rafters from the plates to the ridge beam; the ridge beam on their tips
	var nr := maxi(int((hx - xc) / (1.0 + size.x * 0.03)), 2)
	var rx: Array = []
	for i in nr + 1:
		rx.append(lerpf(xc + pt * 0.5, hx - pt * 0.5, float(i) / nr))
	var ridge := Vector3(0, Hr, 0)
	for x in rx:
		for s: int in [-1, 1]:
			var e := Vector3(x, Ht, s * hz)
			var r := Vector3(x, Hr, 0)
			_beam(n, wood_d, e + (e - r).normalized() * 0.4, r, pt * 0.8, pt, pt * 0.5)
	_beam(n, wood_d, Vector3(xc, Hr + pt, 0), Vector3(hx + 0.35, Hr + pt, 0), pt, pt)
	# the roof on the rafters: the back whole, the front with a hole by the break showing the rafters
	var eave_out := func(s: int) -> Vector3:
		var e := Vector3(0, Ht, s * hz)
		return e + (e - ridge).normalized() * 0.45
	var x0 := xc - 0.1
	var x1 := hx + 0.45
	var hole := minf(xc + 1.4 * k, (x0 + x1) * 0.5)
	for s: int in [-1, 1]:
		var eo: Vector3 = eave_out.call(s)
		var xa := x0 if s == -1 else hole
		_beam(n, roof, Vector3((xa + x1) * 0.5, eo.y, eo.z), Vector3((xa + x1) * 0.5, Hr, 0), x1 - xa, rt, pt + rt * 0.5)
		if s == 1:   # above the hole: only the upper half is left
			var mid := eo.lerp(ridge, 0.5)
			_beam(n, roof, Vector3((x0 + hole) * 0.5, mid.y, mid.z), Vector3((x0 + hole) * 0.5, Hr, 0), hole - x0, rt, pt + rt * 0.5)
	# the fallen end: the snapped ridge beam leans from the standing ridge down to the floor
	var xf := -hx + 0.5 * k
	var r0 := Vector3(xc, Hr + pt, 0)
	var r1 := Vector3(xf, _gy(n, xf, 0.0) + pt * 0.3, 0)
	_beam(n, wood_d, r0, r1, pt, pt)
	var ridge_at := func(x: float) -> Vector3: return r0.lerp(r1, clampf((xc - x) / (xc - xf), 0.0, 1.0))
	# fallen rafters: each from a wall stub's top (or the floor) onto the fallen ridge, a roof section on each
	var m := maxi(int((xc - xf) / 1.2), 2)
	var sec_w := (xc - xf) / m * 1.05
	for s: int in [-1, 1]:
		for i in m:
			var x := lerpf(xc - 0.45 * k, xf + 0.3, float(i) / maxf(m - 1, 1))
			var e := Vector3(x, _gy(n, x, s * (hz - 0.5)) + pt * 0.3, s * (hz - 0.5))
			for st in stubs[s]:
				if absf(float(st[0]) - x) < bw * 0.6 and float(st[1]) > 0.5:
					e = Vector3(float(st[0]), float(st[1]) + pt * 0.5, s * (hz - bt * 0.5))
			var rr: Vector3 = ridge_at.call(x) + Vector3(0, pt, 0)
			if rr.y < e.y + 0.1:
				rr.y = e.y + 0.1
			_beam(n, wood_d, e, rr, pt * 0.8, pt)
			if s == 1 and i == m - 1:
				continue   # (a gap: the floor shows)
			_beam(n, roof, e + (e - rr).normalized() * 0.3, rr, sec_w, rt, pt * 0.5 + rt * 0.5)
	# the back plate fallen off its break-line post: one end still on the post top, the other in the dirt
	var pe := Vector3(xf + 0.8, 0, -hz + 0.4)
	pe.y = _gy(n, pe.x, pe.z) + pt * 0.3
	_beam(n, wood_d, Vector3(xc, H + pt * 0.5, -hz + pt * 0.5), pe, pt, pt)
	# loose boards half sunk in the floor of the fallen end and out in front
	for i in 5:
		var q := Vector2(rng.randf_range(-hx + 0.4, xc - 0.3), rng.randf_range(-hz + 0.4, hz + 1.2))
		var dq := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.6, 1.1)
		_beam(n, wood, Vector3(q.x - dq.x, _gy(n, q.x - dq.x, q.y - dq.y) + 0.01, q.y - dq.y),
			Vector3(q.x + dq.x, _gy(n, q.x + dq.x, q.y + dq.y) + 0.01, q.y + dq.y), bw * 0.8, 0.08)
	# the door, off its hinges, leaning on the front wall beside the doorway; a loose board on the back
	var dx := door.y + 0.55 * k
	_beam(n, wood_d, Vector3(dx, _gy(n, dx, hz + 0.75) - 0.02, hz + 0.75), Vector3(dx + 0.1, 1.75 * k, hz + 0.05), 0.85 * k, 0.07)
	var lx := rng.randf_range(xc + 0.5, hx - 0.8)
	_beam(n, wood, Vector3(lx, _gy(n, lx, -hz - 0.55) - 0.02, -hz - 0.55), Vector3(lx + 0.15, H * 0.75, -hz - 0.04), bw * 0.85, 0.06)
	if fungus != null:   # shelf fungus on the back wall's boards (outside face)
		var fm := Models.cyl(0.3, 0.45, 0.25)
		fm.radial_segments = 6
		var fx: Array = []
		for i in int(size.x * 2.5):
			var b: Array = back[rng.randi() % back.size()]
			var lo := float(b[1]) + 0.25
			if float(b[2]) - 0.2 <= lo:
				continue
			fx.append(_xf(Vector3(float(b[0]) + rng.randf_range(-0.2, 0.2), rng.randf_range(lo, float(b[2]) - 0.2), -hz - 0.06),
				rng.randf() * TAU, Vector3(PI * 0.5, 0, 0), Vector3(1.4, 1.0, 1.0) * rng.randf_range(0.6, 1.2)))
		_multi(n, fm, fungus, fx)
	# solid: the four walls (the doorway open), and a line of wreckage across the break
	_solid(n, Vector3(-hx, 0, -hz), Vector3(hx, 0, -hz), 0.3)
	_solid(n, Vector3(hx, 0, -hz), Vector3(hx, 0, hz), 0.3)
	_solid(n, Vector3(-hx, 0, -hz), Vector3(-hx, 0, hz), 0.3)
	_solid(n, Vector3(-hx, 0, hz), Vector3(door.x, 0, hz), 0.3)
	_solid(n, Vector3(door.y, 0, hz), Vector3(hx, 0, hz), 0.3)
	_solid(n, Vector3(xc - 0.3, 0, -hz), Vector3(xc - 0.3, 0, hz), 0.35)
	return n


## A fence line from `a` to `b` (hub-local x/z): posts planted 0.35 m deep, leaning a little, some snapped or
## gone; rails run post to post at knee-hip height, hang from a post to the ground where the next is gone,
## or lie snapped in the grass. Solid along its whole run.
static func _fence(root: Node3D, g: Callable, rng: RandomNumberGenerator, a: Vector2, b: Vector2, wood: Material) -> void:
	var n := maxi(int(a.distance_to(b) / 2.2), 2)
	var posts: Array = []   # [rail point, broken] or null (gone)
	for i in n + 1:
		var p: Vector3 = g.call(a.lerp(b, float(i) / n))
		if rng.randf() < 0.18:
			posts.append(null)
			continue
		var broken := rng.randf() < 0.25
		var h := 0.6 if broken else 1.3
		var lean := Vector3(rng.randf_range(-0.08, 0.08), 0, rng.randf_range(-0.08, 0.08)) * h
		_beam(root, wood, p - Vector3(0, 0.35, 0), p + Vector3(0, h, 0) + lean, 0.18, 0.18)
		posts.append([p + Vector3(0, 0.95, 0) + lean * (0.95 / h), broken])
	for i in n:
		var p0: Variant = posts[i]
		var p1: Variant = posts[i + 1]
		if p0 != null and not p0[1] and p1 != null and not p1[1] and rng.randf() > 0.25:
			_beam(root, wood, p0[0], p1[0], 0.07, 0.1, 0.0, 0.08)
			_solid(root, g.call(a.lerp(b, float(i) / n)), g.call(a.lerp(b, float(i + 1) / n)), 0.15)   # a rail: blocks
		elif p0 != null and not p0[1] and rng.randf() < 0.6:   # the rail hangs from this post to the ground
			var q1: Vector3 = g.call(a.lerp(b, (i + 0.8) / n))
			_beam(root, wood, p0[0], q1 + Vector3(0, 0.03, 0), 0.07, 0.1)
		elif rng.randf() < 0.4:   # a snapped rail in the grass
			var q2 := a.lerp(b, (i + 0.5) / n) + Vector2(rng.randf_range(-0.6, 0.6), rng.randf_range(-0.6, 0.6))
			var d2 := Vector2.from_angle(rng.randf() * TAU) * 0.8
			_beam(root, wood, (g.call(q2 - d2) as Vector3) + Vector3(0, 0.02, 0), (g.call(q2 + d2) as Vector3) + Vector3(0, 0.02, 0), 0.07, 0.08)
	for i in n + 1:   # each standing post blocks; only a run with its rail blocks, a gap lets you through
		if posts[i] != null:
			var pp: Vector3 = g.call(a.lerp(b, float(i) / n))
			_solid(root, pp, pp, 0.25)


## A dead tree: the trunk 0.5 m in the ground, bare branches growing out of it, crows' nests sitting in the
## crooks of branches. Solid trunk.
static func _dead_tree(root: Node3D, p: Vector3, h: float, nests: int, rng: RandomNumberGenerator, wood: Material, nest_m: Material) -> void:
	var tree := Node3D.new()
	tree.position = p
	tree.rotation = Vector3(rng.randf_range(-0.05, 0.05), rng.randf() * TAU, rng.randf_range(-0.05, 0.05))
	root.add_child(tree)
	var rb := 0.4 * h / 5.0
	var rtop := 0.14 * h / 5.0
	Models.part(tree, Models.cyl(rtop, rb, h + 0.5), wood, Vector3(0, h * 0.5 - 0.25, 0))
	var brs: Array = []   # [base, direction, length]
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf() * 0.5
		var hb := h * rng.randf_range(0.5, 0.88)
		var tilt := rng.randf_range(0.6, 1.05)
		var d := Vector3(cos(a) * sin(tilt), cos(tilt), sin(a) * sin(tilt))
		var ln := h * rng.randf_range(0.3, 0.45)
		var rh := lerpf(rb, rtop, hb / h)
		var base := Vector3(0, hb, 0)   # (from the trunk's axis: it grows out of the wood)
		var br := Models.part(tree, Models.cyl(0.03, maxf(rh * 0.5, 0.05), ln + rh), wood, base + d * (ln + rh) * 0.5)
		br.basis = Basis(Quaternion(Vector3.UP, d))
		brs.append([base, d, ln])
	for i in nests:   # in the crook of a branch, half a metre out, resting on it
		var bb: Array = brs[(i * 3 + 1) % brs.size()]
		var d2: Vector3 = bb[1]
		var s := minf(0.5 / maxf(Vector2(d2.x, d2.z).length(), 0.2), float(bb[2]) * 0.6)
		var np: Vector3 = (bb[0] as Vector3) + d2 * s + Vector3(0, 0.1, 0)
		var nn := Models.part(tree, Models.cyl(0.5, 0.3, 0.3), nest_m, np)
		nn.rotation.y = rng.randf() * TAU
		for j in 3:
			Models.part(tree, Models.box(0.65, 0.05, 0.05), wood, np + Vector3(0, 0.15, 0), Vector3(0, j * 1.05, 0.2))
	_solid(root, p, p, rb + 0.1)


# ------------------------------------------------------------------ the Rotting Granary

static func _granary(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float) -> void:
	var mcol := Color(0.1, 0.16, 0.08)
	var wood := _rp("plank", 0.95, 0.3, 0.6, mcol)
	var wood_d := _rp("timber", 0.7, 0.4, 0.75, mcol)
	var roof := _rp("thatch", 0.6, 0.5, 0.7, mcol, 0.6)
	var fungus := Models.mat(Color(0.2, 0.26, 0.17), 0.55)   # (muted mould, not bright green)
	var sack := _rp("cloth", 0.22, 0.6, 0.85, Color(0.05, 0.08, 0.05), 1.0)   # black with mould
	var mould := _m(Color(0.03, 0.045, 0.035))
	var spoil := _rp("thatch", 0.25, 0.6, 0.8, Color(0.04, 0.06, 0.04), 0.8)
	var straw := _rp("thatch", 0.55, 0.5, 0.5, mcol, 0.8)
	var bone := _m(Color(0.72, 0.7, 0.6))
	var c3: Vector3 = g.call(c)
	# debris keeps off the nest centre (the Rat Queen stands there) and off the buildings
	var keep: Array = [[c, 6.5], [c + Vector2(-rad * 0.45, -rad * 0.2), 7.0], [c + Vector2(rad * 0.5, -rad * 0.55), 4.5],
		[c + Vector2(rad * 0.15, rad * 0.7), 3.8], [c + Vector2(-rad * 0.75, rad * 0.35), 4.2]]
	var free_spot := func(r_: float, min_f: float, centre := c) -> Vector2:
		var q := _spot(centre, r_, rng, min_f)
		for _t in 30:
			var ok := true
			for k in keep:
				if q.distance_to(k[0]) < float(k[1]):
					ok = false
					break
			if ok:
				break
			q = _spot(centre, r_, rng, min_f)
		return q
	# the half-fallen barn, west of the nest: the shack wreck at barn size (thick timber, fungus up the back)
	_shack(root, g.call(c + Vector2(-rad * 0.45, -rad * 0.2)), 0.5, Vector3(12.0, 4.0, 8.0), rng, wood, wood_d, fungus, roof)
	var fung_mesh := Models.cyl(0.3, 0.45, 0.28)
	fung_mesh.radial_segments = 6
	# rotten outbuildings and sheds
	_shack(root, g.call(c + Vector2(rad * 0.5, -rad * 0.55)), 0.7, Vector3(5.0, 2.2, 4.0), rng, wood, wood_d, fungus, roof)
	_shack(root, g.call(c + Vector2(rad * 0.15, rad * 0.7)), -0.4, Vector3(3.6, 1.9, 3.2), rng, wood, wood_d, fungus, roof)
	_shack(root, g.call(c + Vector2(-rad * 0.75, rad * 0.35)), 2.2, Vector3(4.0, 2.0, 3.4), rng, wood_d, wood, fungus, roof)
	# rotten grain heaps (black cones with a straw crust)
	for i in 3:
		var hs_ := rng.randf_range(0.8, 1.4)
		var hp: Vector3 = _low(g, free_spot.call(rad * 0.85, 0.45), 1.6 * hs_)
		var hm := Models.part(root, Models.cyl(0.2, 1.8, 1.4), spoil, hp + Vector3(0, (0.7 - 0.2) * hs_, 0))
		hm.scale = Vector3.ONE * hs_
		var hc := Models.part(hm, Models.cyl(0.0, 0.8, 0.5), straw, Vector3(0, 0.62, 0))   # (the crust on its top)
		hc.scale = Vector3.ONE * 0.7
		_solid(root, hp, hp, 1.5 * hs_)
	# split sacks: black with mould, spilling black grain; heaped, toppled, some stacked
	var sack_xf: Array = []
	var lid_xf: Array = []
	var spill_xf: Array = []
	for i in 16:
		var s: Vector2 = free_spot.call(rad * 0.9, 0.1)
		var sp: Vector3 = g.call(s)
		var lie := rng.randf_range(-0.4, 0.4)
		var scl := Vector3(0.8, 0.65, 1.0) * rng.randf_range(0.9, 1.3)
		var t := _xf(sp + Vector3(0, scl.y * 0.5 - 0.08, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.2, 0.2), 0, lie), scl)
		sack_xf.append(t)
		lid_xf.append(Transform3D(t.basis.scaled(Vector3(0.9, 0.3, 0.9)), t.origin + t.basis.y * 0.3))
		if rng.randf() < 0.2:   # a second sack stacked on top (resting on the first's top)
			var t2 := _xf(sp + Vector3(0, scl.y - 0.08 + scl.y * 0.45 - 0.06, 0), rng.randf() * TAU, Vector3(0, 0, rng.randf_range(-0.3, 0.3)), scl * 0.9)
			sack_xf.append(t2)
			lid_xf.append(Transform3D(t2.basis.scaled(Vector3(0.9, 0.3, 0.9)), t2.origin + t2.basis.y * 0.3))
		for j in 2:
			spill_xf.append(_xf((g.call(s + Vector2(rng.randf_range(-1.2, 1.2), rng.randf_range(-1.2, 1.2))) as Vector3) + Vector3(0, 0.02, 0), rng.randf() * TAU, Vector3.ZERO, Vector3(0.3, 0.08, 0.25) * rng.randf_range(0.6, 1.5)))
	_multi(root, Models.box(1.0, 1.0, 1.0), sack, sack_xf)
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, lid_xf)
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, spill_xf)
	# bracket fungus clumps on the ground round the barn and nest
	var gf: Array = []
	for i in 14:
		var fp: Vector2 = free_spot.call(rad * 0.9, 0.0, c + Vector2(-rad * 0.2, -rad * 0.1))
		gf.append(_xf((g.call(fp) as Vector3) + Vector3(0, 0.03, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.3, 0.4, 0.3) * rng.randf_range(0.5, 1.1)))
	_multi(root, fung_mesh, fungus, gf)
	# the Rat Queen's nest: the centre stays an open floor; the straw heap, bones and skulls ring its edge, low
	var nest: Array = []
	for i in 26:
		var a := TAU * i / 26.0 + rng.randf() * 0.2
		nest.append(_xf((g.call(c + Vector2(cos(a), sin(a)) * rng.randf_range(4.6, 6.0)) as Vector3) + Vector3(0, 0.06, 0), a, Vector3(0.1, 0, 0.1), Vector3(1.0, 0.4, 0.7)))
	_multi(root, Models.box(1.0, 0.5, 1.0), straw, nest)
	var bones: Array = []
	for i in 12:
		var ba := rng.randf() * TAU
		bones.append(_xf((g.call(c + Vector2(cos(ba), sin(ba)) * rng.randf_range(4.2, 6.2)) as Vector3) + Vector3(0, 0.06, 0), rng.randf() * TAU, Vector3(0, 0, PI * 0.5 + rng.randf_range(-0.3, 0.3)), Vector3(0.1, 0.6, 0.1) * rng.randf_range(0.6, 1.2)))
	var bm := Models.cyl(1.0, 1.0, 1.0)
	bm.radial_segments = 5
	_multi(root, bm, bone, bones)
	for i in 3:
		var sa := rng.randf() * TAU
		var sk := Models.part(root, Models.box(0.3, 0.22, 0.34), bone, (g.call(c + Vector2(cos(sa), sin(sa)) * rng.randf_range(4.4, 5.8)) as Vector3) + Vector3(0, 0.08, 0))
		sk.rotation.y = rng.randf() * TAU
	# the air: slow glowing spores over the whole area, denser round the nest and barn, flies over sacks and nest
	var spore := Color(0.55, 0.75, 0.5, 0.55)
	_emitter(root, c3 + Vector3(0, 1.8, 0), Vector3(rad, 1.4, rad), 110, 9.0, 0.22, spore, true, 0.35, 0.02)
	var bp3: Vector3 = g.call(c + Vector2(-rad * 0.35, -rad * 0.15))
	_emitter(root, (c3 + bp3) * 0.5 + Vector3(0, 1.8, 0), rad * 0.4, 70, 7.0, 0.26, Color(0.6, 0.85, 0.5, 0.7), true, 0.4, 0.05)
	_emitter(root, c3 + Vector3(0, 1.4, 0), Vector3(rad * 0.4, 0.8, rad * 0.4), 40, 3.0, 0.07, Color(0.03, 0.03, 0.02, 1.0), false, 1.6, 0.0, true)
	var lt := OmniLight3D.new()
	lt.light_color = Color(0.5, 0.8, 0.4)
	lt.light_energy = 0.6
	lt.omni_range = rad * 1.4
	lt.position = c3 + Vector3(0, 2.5, 0)
	root.add_child(lt)


# ------------------------------------------------------------------ the Blighted Field

static func _field(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float, pickups: Array, area := {}) -> void:
	var dead_wood := _rp("timber", 0.7, 0.75, 0.0)
	var wood_l := _rp("plank", 0.9, 0.7, 0.0)
	var cloth := _rp("cloth", 0.8, 0.7, 0.0, Color.BLACK, 0.8)
	var nest_m := _m(Color(0.12, 0.1, 0.08))
	var black_hay := _rp("thatch", 0.3, 0.7, 0.0, Color.BLACK, 0.7)
	var stone := _rp("stone", 0.8, 0.5, 0.0)
	var c3: Vector3 = g.call(c)
	var half := rect_half(area) if area.has("rect") else Vector2(rad, rad) * 0.9
	var hut_at := c + Vector2(half.x * 0.68, -half.y * 0.78)
	var well_at := c + Vector2(half.x * 0.2, -half.y * 0.8)
	var tree_at := c + Vector2(-half.x * 0.62, -half.y * 0.55)
	var gate := c + Vector2(-half.x, 8.0)
	var row_z0 := -half.y * 0.62   # rows leave the north strip free for the farm track and the hut
	# ash-grey dead patches (flat, just above the ground)
	var ash := _m(Color(0.3, 0.3, 0.29))
	var patch := Models.cyl(1.0, 1.0, 0.04)
	patch.radial_segments = 9
	var ash_xf: Array = []
	for i in 20:
		var aq := c + Vector2(rng.randf_range(-half.x, half.x) * 0.9, rng.randf_range(row_z0, half.y) * 0.9)
		ash_xf.append(_flat_on(g, aq, rng.randf() * TAU, Vector3(rng.randf_range(1.2, 3.5), 1.0, rng.randf_range(1.0, 2.8)), 0.015, 2.0))
	_multi(root, patch, ash, ash_xf)
	# straight furrows and rows of withered cabbages (none over the farm track or the footpath: Q2.2c.7)
	var ways: Array = []
	for way in [farm_track(String(area.get("vid", "")), area), path_points(String(area.get("vid", "")), area)]:
		ways.append(way)
	var on_way := func(q: Vector2, m: float) -> bool:
		for way in ways:
			var wp := way as PackedVector2Array
			for i in range(wp.size() - 1):
				if Geometry2D.get_closest_point_to_segment(q, wp[i], wp[i + 1]).distance_to(q) < m:
					return true
		return false
	var furrow: Array = []
	var cab: Array = []
	var cab_b: Array = []
	var zr := row_z0
	while zr < half.y - 1.5:
		var ix := -half.x + 2.0
		while ix < half.x - 2.0:
			var mid := Vector2(c.x + ix + 1.2, c.y + zr + 1.3)
			if on_way.call(mid, 3.6):
				ix += 2.4
				continue
			furrow.append(_flat_on(g, mid, 0.0, Vector3(2.5, 1.0, 0.55), 0.01, 1.2))
			ix += 2.4
		ix = -half.x + 2.7
		while ix < half.x - 2.0:
			var q := Vector2(c.x + ix + rng.randf_range(-0.15, 0.15), c.y + zr + rng.randf_range(-0.12, 0.12))
			ix += 1.5
			if rng.randf() < 0.22 or on_way.call(q, 3.0):
				continue
			var flop := rng.randf() < 0.18
			var t := _xf((g.call(q) as Vector3) + Vector3(0, 0.02, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.12, 0.12) + (0.55 if flop else 0.0), 0, rng.randf_range(-0.12, 0.12)), Vector3.ONE * rng.randf_range(1.2, 1.9))
			(cab_b if flop or rng.randf() < 0.3 else cab).append(t)
		zr += 2.6
	for p in pickups:   # the quest cabbages, a little bigger
		cab.append(_xf(g.call(p), rng.randf() * TAU, Vector3.ZERO, Vector3.ONE * 2.1))
	var furm := _m(Color(0.07, 0.055, 0.045), 1.0)
	_multi(root, Models.box(1.0, 0.04, 1.0), furm, furrow)
	var cabm := Models.mat(Color(0.8, 0.78, 0.7), 0.0, 0.95)
	cabm.vertex_color_use_as_albedo = true
	cabm.cull_mode = BaseMaterial3D.CULL_DISABLED
	cabm.rim_enabled = false
	_multi(root, _cabbage_mesh(false, 11), cabm, cab)
	_multi(root, _cabbage_mesh(true, 12), cabm, cab_b)
	# black-brown wet mud wallows: glossy pool with a raised lumpy rim
	var wet := Models.mat(Color(0.05, 0.035, 0.03), 0.0, 0.12)
	var lump := _m(Color(0.12, 0.08, 0.06), 0.85)
	var lumps: Array = []
	for i in 4:
		var wq := c + Vector2(rng.randf_range(-half.x, half.x) * 0.7, rng.randf_range(0.0, half.y) * 0.8)
		var wr := rng.randf_range(2.2, 3.4)
		var yaw := rng.randf() * TAU
		var pool := MeshInstance3D.new()
		pool.mesh = Models.cyl(1.0, 1.0, 0.1)
		pool.material_override = wet
		pool.transform = _flat_on(g, wq, yaw, Vector3(wr, 1, wr * 0.7), 0.02, wr)
		root.add_child(pool)
		for k in 16:
			var an := TAU * k / 16.0
			var ex := Vector2(cos(an) * wr, sin(an) * wr * 0.7).rotated(-yaw) * 1.05
			lumps.append(_xf((g.call(wq + ex) as Vector3) + Vector3(0, 0.08, 0), yaw + an, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.8, 0.5, 0.7) * rng.randf_range(0.8, 1.4)))
	_multi(root, Models.box(1.0, 0.5, 1.0), lump, lumps)
	# the abandoned farmer's shack at the end of the farm track
	_shack(root, g.call(hut_at), PI, Vector3(5.5, 2.8, 4.2), rng, wood_l, dead_wood, null, _rp("thatch", 0.4, 0.7, 0.0, Color.BLACK, 0.6))
	# the well: stone ring, two posts, beam, a hanging bucket
	# (the ring sunk into the ground, posts planted, the beam on the post tops, the bucket on a rope from it)
	var wl := Node3D.new()
	wl.position = _low(g, well_at, 1.0)
	root.add_child(wl)
	for i in 4:
		var ws := Models.part(wl, Models.box(1.7, 0.9, 0.3), stone, Vector3(0, 0.25, 0.8).rotated(Vector3.UP, i * PI * 0.5), Vector3(0, i * PI * 0.5, 0))
		ws.position.y = 0.25
	for sx in [-0.8, 0.8]:
		_plank(wl, dead_wood, Vector3(sx, 1.05, 0), Vector3(0.14, 2.7, 0.14), Vector3.ZERO)
	_plank(wl, dead_wood, Vector3(0, 2.46, 0), Vector3(2.0, 0.12, 0.12), Vector3.ZERO)
	_plank(wl, dead_wood, Vector3(0.2, 1.95, 0), Vector3(0.03, 0.9, 0.03), Vector3.ZERO)
	_plank(wl, dead_wood, Vector3(0.2, 1.36, 0), Vector3(0.35, 0.3, 0.35), Vector3.ZERO)
	_solid(wl, Vector3.ZERO, Vector3.ZERO, 1.1)
	var tr := Node3D.new()   # a water trough beside it, boards sunk in the ground, one end board fallen out
	tr.position = _low(g, well_at + Vector2(-4.0, 1.5), 1.3)
	tr.rotation.y = 0.4
	root.add_child(tr)
	_plank(tr, wood_l, Vector3(0, 0.06, 0), Vector3(2.4, 0.12, 0.8), Vector3.ZERO)
	_plank(tr, dead_wood, Vector3(0, 0.3, 0.4), Vector3(2.4, 0.7, 0.1), Vector3.ZERO)
	_plank(tr, dead_wood, Vector3(0, 0.3, -0.4), Vector3(2.4, 0.7, 0.1), Vector3.ZERO)
	_plank(tr, dead_wood, Vector3(-1.2, 0.3, 0), Vector3(0.1, 0.7, 0.8), Vector3.ZERO)
	_beam(tr, dead_wood, Vector3(1.25, -0.05, 0), Vector3(1.6, 0.5, 0), 0.8, 0.08)
	Models.part(tr, Models.box(2.1, 0.04, 0.6), Models.mat(Color(0.05, 0.05, 0.04), 0.0, 0.1), Vector3(0, 0.16, 0))
	_solid(tr, Vector3(-1.2, 0, 0), Vector3(1.2, 0, 0), 0.45)
	for i in 3:   # haystacks gone black with rot, by the hut
		var hk := rng.randf_range(0.9, 1.3)
		var hp: Vector3 = _low(g, hut_at + Vector2(-7.5 - i * 3.4, -1.0 + rng.randf() * 3.0), 1.5 * hk)
		var hs := Models.part(root, Models.cyl(0.4, 1.5, 2.3), black_hay, hp + Vector3(0, (1.15 - 0.3) * hk, 0))   # (0.3 m in the ground)
		hs.scale = Vector3.ONE * hk
		_solid(root, hp, hp, 1.4 * hk)
		hs.rotation.z = rng.randf_range(-0.08, 0.08)
		# the thatch cap is the body's child: it sits on the body's top (local y 1.15) and leans with it
		var cap := Models.part(hs, Models.cyl(0.0, 0.8, 0.7), _rp("thatch", 0.55, 0.6, 0.0, Color.BLACK, 0.7), Vector3(0, 1.15 + 0.28 - 0.06, 0))
		cap.scale = Vector3.ONE * 0.8
	# a broken cart on the farm track: its left wheel gone, it lies on that bare axle end; the right wheel
	# (rim, spokes, hub) holds the other; the bed sits on the axle, the shafts run from the bed to the ground,
	# the lost wheel lies flat in the dirt
	var ct := Node3D.new()
	ct.position = g.call(c + Vector2(-half.x * 0.25, -half.y * 0.72))
	ct.rotation.y = 0.3
	root.add_child(ct)
	var wr2 := 0.55
	var whub := Vector3(0.3, _gy(ct, 0.3, 0.95) + wr2 - 0.05, 0.95)
	var stub := Vector3(0.3, _gy(ct, 0.3, -0.95) + 0.04, -0.95)
	_beam(ct, dead_wood, stub, whub, 0.12, 0.12, 0.0, 0.1)
	var ax := (whub - stub).normalized()
	var by := ax.cross(Vector3.RIGHT).normalized()
	var bed := Node3D.new()
	bed.transform = Transform3D(Basis(Vector3.RIGHT, by, ax), (stub + whub) * 0.5 + by * 0.13)
	ct.add_child(bed)
	_plank(bed, wood_l, Vector3(-0.3, 0, 0), Vector3(2.6, 0.14, 1.4), Vector3.ZERO)
	_plank(bed, dead_wood, Vector3(-0.3, 0.32, 0.66), Vector3(2.6, 0.5, 0.08), Vector3.ZERO)
	_plank(bed, dead_wood, Vector3(-0.9, 0.27, -0.66), Vector3(1.4, 0.4, 0.08), Vector3.ZERO)
	for sz in [-0.45, 0.45]:   # shafts: from under the bed's front to the ground
		var f: Vector3 = bed.transform * Vector3(-1.5, -0.1, sz)
		var gq := Vector3(f.x - 2.4, 0, f.z + sz * 0.3)
		gq.y = _gy(ct, gq.x, gq.z) + 0.04
		_beam(ct, dead_wood, f, gq, 0.12, 0.12)
	var rim := func(c0: Vector3, u: Vector3, v: Vector3, r: float) -> void:
		var pts: Array = []
		for q in 8:
			pts.append(c0 + (u * cos(TAU * q / 8.0) + v * sin(TAU * q / 8.0)) * r)
		for q in 8:
			_beam(ct, dead_wood, pts[q], pts[(q + 1) % 8], 0.09, 0.09, 0.0, 0.04)
			if q % 2 == 0:
				_beam(ct, dead_wood, c0, pts[q], 0.06, 0.05)
		_beam(ct, dead_wood, c0 - (u.cross(v)) * 0.12, c0 + (u.cross(v)) * 0.12, 0.2, 0.2)
	rim.call(whub + ax * 0.06, Vector3.RIGHT, by, wr2 - 0.05)
	var lw := Vector3(1.4, 0, -2.0)
	lw.y = _gy(ct, lw.x, lw.z) + 0.05
	rim.call(lw, Vector3.RIGHT, Vector3.BACK, wr2 - 0.05)
	_solid(ct, Vector3(-1.4, 0, 0), Vector3(1.2, 0, 0), 0.85)
	# the boundary: a broken fence round the rectangle, a gate gap in the west side where the path comes in
	var nw := c + Vector2(-half.x, -half.y)
	var ne := c + Vector2(half.x, -half.y)
	var se := c + Vector2(half.x, half.y)
	var sw := c + Vector2(-half.x, half.y)
	_fence(root, g, rng, nw, ne, dead_wood)
	_fence(root, g, rng, ne, se, dead_wood)
	_fence(root, g, rng, se, sw, dead_wood)
	_fence(root, g, rng, sw, gate + Vector2(0, 3.0), dead_wood)
	_fence(root, g, rng, gate + Vector2(0, -3.0), nw, dead_wood)
	for gz in [-3.0, 3.0]:   # gate posts, one gate leaning off
		var gp: Vector3 = g.call(gate + Vector2(0, gz))
		_plank(root, dead_wood, gp + Vector3(0, 0.9, 0), Vector3(0.28, 2.6, 0.28), Vector3(0, 0, 0.02 * gz))
		_solid(root, gp, gp, 0.3)
	# the gate fallen flat in the mud inside, half sunk
	var ga := gate + Vector2(0.9, 2.6)
	var gb := gate + Vector2(1.9, 0.0)
	_beam(root, wood_l, (g.call(ga) as Vector3) + Vector3(0, 0.02, 0), (g.call(gb) as Vector3) + Vector3(0, 0.02, 0), 1.0, 0.1)
	# dead trees, the first with the crows' nests, with the scarecrow beside it
	_dead_tree(root, _low(g, tree_at, 0.5), 6.0, 3, rng, dead_wood, nest_m)
	for i in 5:
		_dead_tree(root, _low(g, c + Vector2(rng.randf_range(-half.x, half.x) * 0.95, rng.randf_range(-half.y, half.y) * 0.95), 0.4), rng.randf_range(3.5, 5.5), 1 if i == 2 else 0, rng, dead_wood, nest_m)
	var sc := Node3D.new()
	sc.position = _low(g, tree_at + Vector2(3.2, 2.8), 0.3)
	sc.rotation = Vector3(0.0, 0.9, 0.3)
	sc.scale = Vector3.ONE * 1.4
	root.add_child(sc)
	_plank(sc, dead_wood, Vector3(0, 1.1, 0), Vector3(0.14, 3.0, 0.14), Vector3.ZERO)   # (0.4 m in the ground)
	_plank(sc, dead_wood, Vector3(0, 1.9, 0), Vector3(2.0, 0.12, 0.12), Vector3(0, 0, 0.1))
	_plank(sc, cloth, Vector3(0, 1.45, 0), Vector3(0.7, 0.95, 0.12), Vector3(0, 0, 0.05))
	_plank(sc, cloth, Vector3(0.65, 1.55, 0.02), Vector3(0.18, 0.7, 0.04), Vector3(0, 0, 0.08))   # sleeves hanging off the arm
	_plank(sc, cloth, Vector3(-0.7, 1.62, 0.02), Vector3(0.2, 0.55, 0.04), Vector3(0, 0, -0.1))
	_plank(sc, cloth, Vector3(0.05, 2.5, 0), Vector3(0.36, 0.4, 0.34), Vector3(0, 0, 0.3))
	_plank(sc, dead_wood, Vector3(0.05, 2.72, 0), Vector3(0.6, 0.06, 0.6), Vector3(0, 0, 0.3))
	_solid(sc, Vector3.ZERO, Vector3.ZERO, 0.3)
	# (the irrigation brook, the footpath and its plank footbridge come with the bake: PrologueGen, PrologueWorld)
	# falling ash over the whole field
	_emitter(root, c3 + Vector3(0, 4.0, 0), Vector3(half.x, 3.0, half.y), 90, 8.0, 0.12, Color(0.7, 0.7, 0.7, 0.7), false, 0.3, -0.35)


# ------------------------------------------------------------------ cabbages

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
			var base := Color(0.3, 0.27, 0.19).lerp(Color(0.34, 0.36, 0.24), li / 2.0)
			var edge := Color(0.55, 0.48, 0.14) if r.randf() < 0.55 else Color(0.2, 0.17, 0.11)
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


# ------------------------------------------------------------------ Hollowmere areas (Q2.2c)

## Scattered white bones (a pile of small sticks) at `p`.
static func _bones(root: Node3D, g: Callable, rng: RandomNumberGenerator, p: Vector2, n: int) -> void:
	var bone := _m(Color(0.74, 0.7, 0.6))
	var xf: Array = []
	for i in n:
		var q := p + Vector2(rng.randf_range(-0.9, 0.9), rng.randf_range(-0.9, 0.9))
		xf.append(_xf((g.call(q) as Vector3) + Vector3(0, 0.05, 0), rng.randf() * TAU, Vector3(0, 0, rng.randf_range(-0.2, 0.2)), Vector3(rng.randf_range(0.6, 1.4), 1, 1)))
	_multi(root, Models.box(0.5, 0.07, 0.08), bone, xf)
	_multi(root, Models.box(0.2, 0.18, 0.2), bone, [_xf((g.call(p) as Vector3) + Vector3(0, 0.1, 0), rng.randf() * TAU)])   # a skull-ish lump


## A slain sheep: a grey-white fleecy body sunk in the grass, legs stiff, a dark stain under it.
static func _dead_sheep(root: Node3D, g: Callable, rng: RandomNumberGenerator, p: Vector2) -> void:
	var wool := _m(Color(0.62, 0.6, 0.55), 1.0)
	var stain := _m(Color(0.16, 0.05, 0.05), 0.5)
	var yaw := rng.randf() * TAU
	var st := MeshInstance3D.new()
	st.mesh = Models.box(1.0, 0.03, 1.0)
	st.material_override = stain
	st.transform = _flat_on(g, p, yaw, Vector3(2.2, 1, 1.6), 0.03, 1.0)
	root.add_child(st)
	var n := Node3D.new()
	n.position = _low(g, p, 0.8)
	n.rotation = Vector3(0, yaw, rng.randf_range(0.5, 1.2) * (1.0 if rng.randf() < 0.5 else -1.0))
	root.add_child(n)
	Models.part(n, Models.box(1.3, 0.6, 0.7), wool, Vector3(0, 0.35, 0), Vector3.ZERO)
	Models.part(n, Models.box(0.4, 0.35, 0.35), _m(Color(0.2, 0.18, 0.16)), Vector3(0.8, 0.45, 0), Vector3(0, 0, -0.2))
	for lx in [-0.45, 0.45]:
		for lz in [-0.2, 0.2]:
			Models.part(n, Models.box(0.09, 0.5, 0.09), _m(Color(0.22, 0.2, 0.17)), Vector3(lx, 0.0, lz), Vector3(0, 0, rng.randf_range(-0.5, 0.5)))


## The High Pastures: grass trampled bare and torn up, wool tufts, bones, a smashed sheep hurdle, killed sheep, flies.
static func _pasture(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float) -> void:
	var wood := _rp("plank", 0.8, 0.6, 0.0)
	var mud := _m(Color(0.17, 0.12, 0.08), 1.0)
	var patch := Models.cyl(1.0, 1.0, 0.04)
	patch.radial_segments = 9
	var xf: Array = []
	for i in 30:   # trampled, torn-up ground
		xf.append(_flat_on(g, _spot(c, rad, rng), rng.randf() * TAU, Vector3(rng.randf_range(1.0, 3.2), 1.0, rng.randf_range(0.8, 2.2)), 0.015, 1.6))
	_multi(root, patch, mud, xf)
	var tuft: Array = []   # torn wool
	for i in 26:
		tuft.append(_flat_on(g, _spot(c, rad, rng), rng.randf() * TAU, Vector3(rng.randf_range(0.3, 0.7), 1, rng.randf_range(0.25, 0.5)), 0.04, 0.5))
	_multi(root, Models.box(1.0, 0.07, 1.0), _m(Color(0.7, 0.68, 0.62), 1.0), tuft)
	for i in 3:
		_dead_sheep(root, g, rng, _spot(c, rad * 0.8, rng, 0.2))
	for i in 5:
		_bones(root, g, rng, _spot(c, rad * 0.9, rng, 0.15), rng.randi_range(4, 7))
	var a := c + Vector2(-rad * 0.55, rad * 0.35)   # a hurdle smashed flat
	_fence(root, g, rng, a, a + Vector2(rad * 0.7, rad * 0.15), wood)
	_emitter(root, g.call(c) + Vector3(0, 1.0, 0), Vector3(rad * 0.5, 0.6, rad * 0.5), 26, 4.0, 0.07, Color(0.08, 0.07, 0.06), false, 0.5, 0.0, true)


## Greymuzzle's Lookout: a rocky den under the ridge: boulder arch with a black mouth, rubble, gnawed bones, claw gouges.
static func _den(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float) -> void:
	var rock := _rp("stone", 0.65, 0.6, 0.0)
	var dark := _m(Color(0.015, 0.012, 0.012), 1.0)
	var den := Node3D.new()
	den.position = _low(g, c + Vector2(0, -rad * 0.3), 2.0)
	den.rotation.y = PI
	root.add_child(den)
	Models.part(den, Models.box(1.4, 2.6, 1.6), rock, Vector3(-1.5, 1.1, 0), Vector3(0, 0, 0.12))
	Models.part(den, Models.box(1.4, 2.4, 1.6), rock, Vector3(1.5, 1.0, 0), Vector3(0, 0, -0.1))
	Models.part(den, Models.box(4.6, 1.0, 1.8), rock, Vector3(0, 2.4, 0), Vector3(0, 0, 0.05))
	Models.part(den, Models.box(2.0, 2.0, 0.3), dark, Vector3(0, 1.0, 0.5), Vector3.ZERO)   # the black mouth
	_solid(den, Vector3(-2.2, 0, 0), Vector3(2.2, 0, 0), 0.9)
	var rub: Array = []
	for i in 20:   # fallen rubble round the foot of the ridge
		rub.append(_xf((g.call(_spot(c, rad * 1.0, rng, 0.2)) as Vector3) + Vector3(0, 0.15, 0), rng.randf() * TAU,
			Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4)), Vector3.ONE * rng.randf_range(0.5, 1.6)))
	_multi(root, Models.box(0.8, 0.5, 0.7), rock, rub)
	for i in 6:
		_bones(root, g, rng, _spot(c, rad * 0.8, rng, 0.2), rng.randi_range(5, 9))
	var gouge: Array = []   # claw scrapes: fans of dark grooves
	for i in 6:
		var o := _spot(c, rad * 0.7, rng, 0.2)
		var yaw := rng.randf() * TAU
		for k in 4:
			gouge.append(_flat_on(g, o + Vector2(k * 0.22, 0).rotated(yaw), yaw, Vector3(1.2, 1, 0.07), 0.03, 0.6))
	_multi(root, Models.box(1.0, 0.05, 1.0), _m(Color(0.07, 0.05, 0.04), 1.0), gouge)
	_emitter(root, g.call(c) + Vector3(0, 0.8, 0), Vector3(rad * 0.6, 0.5, rad * 0.6), 18, 5.0, 0.07, Color(0.08, 0.07, 0.06), false, 0.4, 0.0, true)


## The Levy Pen: a square stockade of black-stained posts with a gate gap, empty stocks, crates, a ledger table, a black
## banner and the Reeve's tent, the mud trodden flat.
static func _levy_pen(root: Node3D, g: Callable, rng: RandomNumberGenerator, c: Vector2, rad: float) -> void:
	var wood := _rp("timber", 0.45, 0.8, 0.0)
	var plank := _rp("plank", 0.6, 0.7, 0.0)
	var cloth := _rp("cloth", 0.25, 0.9, 0.0, Color.BLACK, 0.8)
	var h := rad * 0.8
	var k0 := c + Vector2(-h, -h)
	var k1 := c + Vector2(h, -h)
	var k2 := c + Vector2(h, h)
	var k3 := c + Vector2(-h, h)
	_fence(root, g, rng, k0, k1, wood)
	_fence(root, g, rng, k1, k2, wood)
	_fence(root, g, rng, k2, c + Vector2(h * 0.25, h), wood)   # (a gate gap in the south wall)
	_fence(root, g, rng, c + Vector2(-h * 0.25, h), k3, wood)
	_fence(root, g, rng, k3, k0, wood)
	var mud := Models.cyl(1.0, 1.0, 0.04)
	mud.radial_segments = 9
	var mx: Array = []
	for i in 16:
		mx.append(_flat_on(g, _spot(c, rad * 0.9, rng), rng.randf() * TAU, Vector3(rng.randf_range(1.0, 2.6), 1, rng.randf_range(0.8, 1.8)), 0.015, 1.2))
	_multi(root, mud, _m(Color(0.1, 0.075, 0.055), 0.6), mx)
	for sx in [-0.45, 0.2]:   # stocks: two posts and a hinged board, standing open
		var st := Node3D.new()
		st.position = _low(g, c + Vector2(h * sx * 2.0, -h * 0.45), 1.2)
		root.add_child(st)
		for px in [-0.8, 0.8]:
			_plank(st, wood, Vector3(px, 0.8, 0), Vector3(0.18, 1.6, 0.18), Vector3.ZERO)
		_plank(st, plank, Vector3(0, 1.3, 0), Vector3(1.8, 0.14, 0.14), Vector3.ZERO)
		_plank(st, plank, Vector3(-0.2, 1.65, 0.3), Vector3(1.6, 0.14, 0.14), Vector3(0, 0, 0.5))   # (the upper board swung open)
		_solid(st, Vector3(-0.8, 0, 0), Vector3(0.8, 0, 0), 0.3)
	var crate: Array = []
	for i in 6:
		crate.append(_xf((g.call(c + Vector2(h * 0.55, h * 0.4) + Vector2(rng.randf_range(-2, 2), rng.randf_range(-2, 2))) as Vector3) + Vector3(0, 0.3, 0), rng.randf() * TAU, Vector3.ZERO, Vector3.ONE * rng.randf_range(0.8, 1.2)))
	_multi(root, Models.box(0.9, 0.6, 0.9), plank, crate)
	var tb := Node3D.new()   # the ledger table
	tb.position = _low(g, c + Vector2(-h * 0.45, h * 0.3), 1.2)
	root.add_child(tb)
	_plank(tb, plank, Vector3(0, 0.85, 0), Vector3(1.8, 0.1, 0.9), Vector3.ZERO)
	for lx in [-0.8, 0.8]:
		for lz in [-0.35, 0.35]:
			_plank(tb, wood, Vector3(lx, 0.4, lz), Vector3(0.1, 0.85, 0.1), Vector3.ZERO)
	_solid(tb, Vector3(-0.9, 0, 0), Vector3(0.9, 0, 0), 0.5)
	var bn := Node3D.new()   # the Black Reeve's banner on a tall pole
	bn.position = _low(g, c + Vector2(0, h + 1.5), 0.5)
	root.add_child(bn)
	_plank(bn, wood, Vector3(0, 2.2, 0), Vector3(0.14, 4.4, 0.14), Vector3.ZERO)
	_plank(bn, cloth, Vector3(0.6, 3.4, 0), Vector3(1.1, 1.5, 0.04), Vector3(0, 0, 0.06))
	_solid(bn, Vector3.ZERO, Vector3.ZERO, 0.3)
