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
	return -1


## Half extents (m) of a rectangular area ("rect": [w, h] in QUEST_SPAWNS).
static func rect_half(area: Dictionary) -> Vector2:
	return Vector2(float(area["rect"][0]), float(area["rect"][1])) * 0.5


## The spur river (PrologueGen._spur_river) that feeds the East Field's brook, hub-local; empty without one.
static func spur_points() -> PackedVector2Array:
	for r in PrologueData.layout.get("rivers", []):
		if r.get("spur", false):
			return r["pts"]
	return PackedVector2Array()


## The East Field's irrigation brook course, hub-local: it branches off the spur river upstream of the field,
## runs along the field's north and west sides (where the footpath crosses it), round the south end and
## drains back into the spur downstream. Curved, no dead ends. WorldTerrain sinks it into a shallow channel
## along the same points. Without a spur river (old bakes) it is the plain wandering west-side ditch.
static func brook_points(c: Vector2, half: Vector2) -> PackedVector2Array:
	var spur := spur_points()
	var pts := PackedVector2Array()
	if spur.size() < 2:
		for z in range(int(-half.y - 14), int(half.y + 24), 4):
			pts.append(Vector2(c.x - half.x - 9.0 + sin(z * 0.11) * 2.2 + sin(z * 0.045 + 1.0) * 4.0, c.y + z))
		return pts
	var a := spur[0]
	var b := spur[0]
	var da := INF
	var db := INF
	var wa := c + Vector2(half.x * 0.7, -half.y - 36.0)   # (upstream, north of the field)
	var wb := c + Vector2(half.x + 58.0, half.y + 24.0)    # (downstream, south-east of it)
	for q in spur:
		if q.distance_to(wa) < da:
			da = q.distance_to(wa)
			a = q
		if q.distance_to(wb) < db:
			db = q.distance_to(wb)
			b = q
	var wx := c.x - half.x - 9.0
	var ctl := PackedVector2Array([a,
		c + Vector2(half.x * 0.35, -half.y - 20.0),
		c + Vector2(-half.x * 0.35, -half.y - 15.0),
		Vector2(wx + 2.0, c.y - half.y - 4.0),
		Vector2(wx - 3.0, c.y - half.y * 0.45),
		Vector2(wx + 1.0, c.y + 4.0),
		Vector2(wx - 2.0, c.y + half.y * 0.5),
		Vector2(wx + 4.0, c.y + half.y + 10.0),
		c + Vector2(-half.x * 0.3, half.y + 20.0),
		c + Vector2(half.x * 0.35, half.y + 16.0),
		c + Vector2(half.x + 20.0, half.y + 21.0),
		b])
	return RoadGen._resample(RoadGen._chaikin(ctl, 3), 3.0)


## The village's hub-local centre.
static func village_centre(vid: String) -> Vector2:
	for v in PrologueData.layout.get("villages", []):
		if String(v["id"]) == vid:
			return v["centre"]
	return Vector2.ZERO


## The dirt footpath to an area, hub-local: it leaves the village's own road (the road point inside the village
## nearest the area, so the path joins it), wanders gently, and ends at the area's edge (a rectangle's gate in
## its west side). No ruler-straight run: the sideways drift is a few slow waves, tapering to nothing at both
## ends so it meets the road and the gate square. `area` needs "at", "radius" (+ "rect").
static func path_points(vid: String, area: Dictionary) -> PackedVector2Array:
	var vc := village_centre(vid)
	var c := vc + Vector2(float(area["at"][0]), float(area["at"][1]))
	var end: Vector2
	if area.has("rect"):
		end = c + Vector2(-rect_half(area).x, 8.0)
	else:
		end = c - (c - vc).normalized() * float(area["radius"]) * 0.85
	var start := vc + (end - vc).normalized() * 76.0   # (fallback: a bake without roads)
	var bd := INF
	for r in PrologueData.layout.get("roads", []):
		for q: Vector2 in r["pts"]:
			if q.distance_to(vc) < 95.0 and q.distance_to(end) < bd:
				bd = q.distance_to(end)
				start = q
	var dir := (end - start).normalized()
	var nrm := Vector2(-dir.y, dir.x)
	var len := start.distance_to(end)
	var n := maxi(int(len / 12.0), 3)
	var h := absf(float(hash(str(area["id"]) + vid))) * 0.001
	var ctl := PackedVector2Array()
	for i in n + 1:
		var t := float(i) / n
		var side := (sin(t * 5.3 + h) * 0.6 + sin(t * 11.0 + h * 2.3) * 0.4) * minf(len * 0.07, 6.0)
		ctl.append(start.lerp(end, t) + nrm * side * sin(t * PI))
	return RoadGen._resample(RoadGen._chaikin(ctl, 3), 4.0)


## The East Field's farm track, hub-local: from the gate (where the footpath ends), curving in and across the
## north strip past the cart to the farmer's shack door. Gentle bends, no corners.
static func farm_track(c: Vector2, half: Vector2) -> PackedVector2Array:
	var ctl := PackedVector2Array([c + Vector2(-half.x, 8.0),
		c + Vector2(-half.x + 9.0, -half.y * 0.15),
		c + Vector2(-half.x * 0.62, -half.y * 0.5),
		c + Vector2(-half.x * 0.25, -half.y * 0.7),
		c + Vector2(half.x * 0.15, -half.y * 0.68),
		c + Vector2(half.x * 0.45, -half.y * 0.66),
		c + Vector2(half.x * 0.68, -half.y * 0.62)])
	return RoadGen._resample(RoadGen._chaikin(ctl, 3), 2.5)


## Sparse path decorations: a fingerpost near the village end, a few stones, one fence bit at the end.
static func dress_path(region: Node3D, vid: String, area: Dictionary) -> void:
	var pts := path_points(vid, area)
	var root := Node3D.new()
	root.name = "AreaPath_" + String(area["id"])
	region.add_child(root)
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(area["id"]))
	var wood := _rp("timber", 0.85, 0.2, 0.0)
	var board := _rp("plank", 1.0, 0.2, 0.0)
	var i0 := mini(4, pts.size() - 1)
	var side := Vector2(-(pts[i0 + 1 if i0 + 1 < pts.size() else i0] - pts[i0 - 1]).normalized().y, (pts[i0 + 1 if i0 + 1 < pts.size() else i0] - pts[i0 - 1]).normalized().x)
	var fp := Node3D.new()
	fp.position = g.call(pts[i0] + side * 2.2)
	fp.rotation.y = rng.randf() * 0.6
	root.add_child(fp)
	_plank(fp, wood, Vector3(0, 1.1, 0), Vector3(0.16, 2.2, 0.16), Vector3(0, 0, 0.03))
	_plank(fp, board, Vector3(0.35, 1.9, 0), Vector3(0.9, 0.22, 0.05), Vector3(0, 0, 0.05))
	_plank(fp, board, Vector3(-0.3, 1.55, 0), Vector3(0.8, 0.22, 0.05), Vector3(0, 0.15, -0.06))
	var stones: Array = []
	var smesh := Models.cyl(0.35, 0.5, 0.35)
	smesh.radial_segments = 6
	for i in range(3, pts.size() - 1, 3):
		var nm := Vector2(-(pts[i + 1] - pts[i - 1]).normalized().y, (pts[i + 1] - pts[i - 1]).normalized().x)
		if rng.randf() < 0.6:
			var q: Vector2 = pts[i] + nm * rng.randf_range(1.4, 2.6) * (1.0 if rng.randf() < 0.5 else -1.0)
			stones.append(_xf((g.call(q) as Vector3) + Vector3(0, 0.1, 0), rng.randf() * TAU, Vector3.ZERO, Vector3(1, 0.7, 1) * rng.randf_range(0.5, 1.2)))
	_multi(root, smesh, _rp("stone", 0.8, 0.3, 0.0), stones)
	if pts.size() > 6:
		var e := pts.size() - 4
		var nm2 := Vector2(-(pts[e + 1] - pts[e - 1]).normalized().y, (pts[e + 1] - pts[e - 1]).normalized().x)
		_fence(root, g, rng, pts[e] + nm2 * 2.4, pts[e + 2] + nm2 * 2.4, wood)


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
	return out


## `region` is the WorldRegion (local space), `c` the area's hub-local x/z, `pickups` the hub-local x/z of
## its quest pickups.
static func dress(region: Node3D, theme: String, c: Vector2, rad: float, pickups: Array, area := {}) -> void:
	var root := Node3D.new()
	root.name = "AreaDress_" + theme
	region.add_child(root)
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(theme)
	match theme:
		"rotting_granary": _granary(root, g, rng, c, rad)
		"blighted_field": _field(root, g, rng, c, rad, pickups, area)


# ------------------------------------------------------------------ helpers

static var _rp_cache := {}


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


## A wrecked wooden shack: four board walls (gaps), a sagging two-slab roof, a hanging broken door. `rot` yaw.
static func _shack(parent: Node3D, pos: Vector3, yaw: float, size: Vector3, rng: RandomNumberGenerator,
		wood: Material, wood_d: Material, fungus: Material = null, roof: Material = null) -> Node3D:
	if roof == null:
		roof = wood_d
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = yaw
	parent.add_child(n)
	var hx := size.x * 0.5
	var hz := size.z * 0.5
	var nb := int(size.x / 0.55)
	for i in nb:   # back wall boards (varied heights: broken tops)
		var h := size.y * rng.randf_range(0.75, 1.0)
		_plank(n, wood if i % 2 == 0 else wood_d, Vector3(-hx + 0.28 + i * 0.55, h * 0.5, -hz), Vector3(0.5, h, 0.12), Vector3(0, 0, rng.randf_range(-0.05, 0.05)))
	for i in int(size.z / 0.55):   # side walls, the left one half gone
		var h2 := size.y * rng.randf_range(0.7, 1.0)
		_plank(n, wood_d if i % 2 == 0 else wood, Vector3(hx, h2 * 0.5, -hz + 0.28 + i * 0.55), Vector3(0.12, h2, 0.5), Vector3(rng.randf_range(-0.05, 0.05), 0, 0))
		if i < int(size.z / 0.55) / 2:
			_plank(n, wood, Vector3(-hx, h2 * 0.5, -hz + 0.28 + i * 0.55), Vector3(0.12, h2 * 0.8, 0.5), Vector3(0, 0, 0.04))
	for i in nb:   # front wall with a doorway gap in the middle
		if i >= nb / 2 - 1 and i <= nb / 2:
			continue
		var h3 := size.y * rng.randf_range(0.6, 1.0)
		_plank(n, wood if i % 2 else wood_d, Vector3(-hx + 0.28 + i * 0.55, h3 * 0.5, hz), Vector3(0.5, h3, 0.12), Vector3(0, 0, rng.randf_range(-0.06, 0.06)))
	_plank(n, wood_d, Vector3(0.0, size.y * 0.6, hz + 0.45), Vector3(0.9, 1.6, 0.08), Vector3(0.9, 0.3, 0.2))   # fallen door
	# roof: one slab sagging down into the room, the other still up on the high side
	_plank(n, roof, Vector3(hx * 0.45, size.y * 1.05, 0), Vector3(size.x * 0.6, 0.14, size.z + 0.5), Vector3(0, 0, -0.32))
	_plank(n, roof, Vector3(-hx * 0.45, size.y * 0.85, 0.2), Vector3(size.x * 0.58, 0.14, size.z * 0.8), Vector3(0.12, 0.1, 0.5))
	for i in 3:
		_plank(n, wood_d, Vector3(-hx + i * hx, size.y * 1.0, 0), Vector3(0.14, 0.14, size.z + 0.3), Vector3(0, 0, -0.2 + i * 0.1))
	if fungus != null:   # fungus shelves on the walls
		for i in 14:
			var fm := Models.part(n, Models.cyl(0.3, 0.45, 0.25), fungus, Vector3(rng.randf_range(-hx, hx), rng.randf_range(0.3, size.y * 0.8), -hz - 0.1), Vector3(PI * 0.5, 0, 0))
			fm.scale = Vector3(1.4, 1.0, 1.0) * rng.randf_range(0.7, 1.4)
	return n


## A fence line from `a` to `b` (hub-local x/z): leaning posts, rails snapped here and there, some posts gone.
static func _fence(root: Node3D, g: Callable, rng: RandomNumberGenerator, a: Vector2, b: Vector2, wood: Material) -> void:
	var n := maxi(int(a.distance_to(b) / 2.2), 2)
	var yaw := -(b - a).angle()
	for i in n + 1:
		var q := a.lerp(b, float(i) / n)
		var p: Vector3 = g.call(q)
		if rng.randf() < 0.18:
			continue   # a post missing
		var broken := rng.randf() < 0.25
		var h := 0.6 if broken else 1.3
		var post := _plank(root, wood, p + Vector3(0, h * 0.5, 0), Vector3(0.18, h, 0.18), Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2)))
		post.rotation.y = rng.randf()
		if i < n and rng.randf() > 0.3 and not broken:
			var q2 := a.lerp(b, float(i + 1) / n)
			var p2: Vector3 = g.call(q2)
			var mid := (p + p2) * 0.5 + Vector3(0, 0.95 - rng.randf() * 0.2, 0)
			var rl := _plank(root, wood, mid, Vector3(p.distance_to(p2), 0.1, 0.07), Vector3.ZERO)
			rl.rotation = Vector3(0, yaw, atan2(p2.y - p.y, Vector2(p2.x - p.x, p2.z - p.z).length()) + rng.randf_range(-0.12, 0.12))
		elif rng.randf() < 0.3:   # a snapped rail on the ground
			var rl2 := _plank(root, wood, p + Vector3(rng.randf_range(-0.6, 0.6), 0.08, rng.randf_range(-0.6, 0.6)), Vector3(1.6, 0.08, 0.07), Vector3.ZERO)
			rl2.rotation.y = rng.randf() * TAU


## A dead tree: trunk, bare branches, optionally crows' nests.
static func _dead_tree(root: Node3D, p: Vector3, h: float, nests: int, rng: RandomNumberGenerator, wood: Material, nest_m: Material) -> void:
	var tree := Node3D.new()
	tree.position = p
	root.add_child(tree)
	Models.part(tree, Models.cyl(0.14 * h / 5.0, 0.4 * h / 5.0, h), wood, Vector3(0, h * 0.5, 0), Vector3(0, 0, rng.randf_range(-0.08, 0.08)))
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf()
		var br := Models.part(tree, Models.cyl(0.04, 0.14, h * 0.5), wood, Vector3(cos(a) * 0.9, h * (0.65 + rng.randf() * 0.25), sin(a) * 0.9))
		br.rotation = Vector3(sin(a) * 1.0, 0, -cos(a) * 1.0)
	for i in nests:
		var a2 := TAU * i / float(maxi(nests, 1)) + 0.4
		var np := Vector3(cos(a2) * 0.8, h * (0.7 + i * 0.1), sin(a2) * 0.8)
		var nn := Models.part(tree, Models.cyl(0.5, 0.3, 0.3), nest_m, np)
		nn.rotation.y = a2
		for j in 3:
			Models.part(tree, Models.box(0.65, 0.05, 0.05), wood, np + Vector3(0, 0.15, 0), Vector3(0, j * 1.05, 0.2))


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
	# the half-fallen barn, west of the nest (1.5x)
	var barn := Node3D.new()
	barn.position = g.call(c + Vector2(-rad * 0.45, -rad * 0.2))
	barn.rotation.y = 0.5
	barn.scale = Vector3.ONE * 1.5
	root.add_child(barn)
	for i in 9:   # back wall: separate boards, light and dark, uneven tops
		var h := 3.6 - (0.5 * i if i > 5 else 0.0) - rng.randf() * 0.3
		_plank(barn, wood if i % 2 == 0 else wood_d, Vector3(-4 + i * 0.95, h * 0.5, -3), Vector3(0.86, h, 0.25), Vector3(0, 0, rng.randf_range(-0.04, 0.04)))
	for i in 6:   # left wall boards
		var h2 := 3.4 - i * 0.45
		_plank(barn, wood_d if i % 2 == 0 else wood, Vector3(-4.3, h2 * 0.5, -2.4 + i * 0.95), Vector3(0.25, h2, 0.86), Vector3(rng.randf_range(-0.05, 0.05), 0, 0))
	for px in [-4.2, 0.2, 4.0]:   # posts
		_plank(barn, wood_d, Vector3(px, 2.0, -2.9), Vector3(0.35, 4.0 if px < 1 else 2.2, 0.35), Vector3(0, 0, 0 if px < 1 else 0.35))
	# the half-fallen roof: a slab still held up at the back, one crashed to the ground, ribs showing, grey shingles
	_plank(barn, roof, Vector3(-1.6, 3.3, -1.2), Vector3(5.6, 0.2, 3.2), Vector3(0.28, 0, 0.05))
	_plank(barn, roof, Vector3(2.3, 1.2, 0.6), Vector3(5.0, 0.2, 4.0), Vector3(0.7, 0.15, -0.08))
	_plank(barn, roof, Vector3(2.0, 0.55, 2.8), Vector3(4.4, 0.18, 2.6), Vector3(0.1, 0.25, 0.12))
	for i in 7:   # rafter ribs sticking out
		_plank(barn, wood_d, Vector3(-4.0 + i * 1.3, 3.2 - (i * 0.06), 0.3), Vector3(0.16, 0.16, 5.4), Vector3(0.3 if i < 3 else 0.7, 0, 0))
	var fung_mesh := Models.cyl(0.3, 0.45, 0.28)
	fung_mesh.radial_segments = 6
	var fung_xf: Array = []   # fungus up the walls and over the fallen roof
	for i in 22:
		fung_xf.append(_xf(Vector3(rng.randf_range(-3.8, 3.6), rng.randf_range(0.3, 2.9), -2.78), rng.randf() * TAU, Vector3(PI * 0.5, 0, 0), Vector3(rng.randf_range(0.6, 1.1), 0.7, rng.randf_range(0.6, 1.1))))
	for i in 8:
		fung_xf.append(_xf(Vector3(-4.1, rng.randf_range(0.3, 2.6), rng.randf_range(-2.2, 2.6)), rng.randf() * TAU, Vector3(0, 0, PI * 0.5), Vector3(0.6, 0.7, 0.9)))
	for i in 9:
		fung_xf.append(_xf(Vector3(rng.randf_range(-0.5, 4.5), rng.randf_range(0.7, 2.0), rng.randf_range(-1.0, 2.5)), rng.randf() * TAU, Vector3(0.7, 0, 0), Vector3(1.0, 0.9, 1.0) * rng.randf_range(0.5, 1.0)))
	_multi(barn, fung_mesh, fungus, fung_xf)
	# rotten outbuildings and sheds
	_shack(root, g.call(c + Vector2(rad * 0.5, -rad * 0.55)), 0.7, Vector3(5.0, 2.6, 4.0), rng, wood, wood_d, fungus, roof)
	_shack(root, g.call(c + Vector2(rad * 0.15, rad * 0.7)), -0.4, Vector3(3.6, 2.2, 3.2), rng, wood, wood_d, fungus, roof)
	_shack(root, g.call(c + Vector2(-rad * 0.75, rad * 0.35)), 2.2, Vector3(4.0, 2.4, 3.4), rng, wood_d, wood, fungus, roof)
	# rotten grain heaps (black cones with a straw crust)
	for i in 3:
		var hp: Vector3 = g.call(free_spot.call(rad * 0.85, 0.45))
		var hm := Models.part(root, Models.cyl(0.2, 1.8, 1.4), spoil, hp + Vector3(0, 0.6, 0))
		hm.scale = Vector3(1, 1, 1) * rng.randf_range(0.8, 1.4)
		var hc := Models.part(root, Models.cyl(0.0, 0.8, 0.5), straw, hp + Vector3(0, 1.3 * hm.scale.y, 0))
		hc.scale = hm.scale * 0.7
	# split sacks: black with mould, spilling black grain; heaped, toppled, some stacked
	var sack_xf: Array = []
	var lid_xf: Array = []
	var spill_xf: Array = []
	for i in 16:
		var s: Vector2 = free_spot.call(rad * 0.9, 0.1)
		var sp: Vector3 = g.call(s)
		var lie := rng.randf_range(-0.4, 0.4)
		var scl := Vector3(0.8, 0.65, 1.0) * rng.randf_range(0.9, 1.3)
		var t := _xf(sp + Vector3(0, 0.3, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.2, 0.2), 0, lie), scl)
		sack_xf.append(t)
		lid_xf.append(Transform3D(t.basis.scaled(Vector3(0.9, 0.3, 0.9)), t.origin + t.basis.y * 0.3))
		if rng.randf() < 0.2:   # a second sack stacked on top
			var t2 := _xf(sp + Vector3(0, 0.85, 0), rng.randf() * TAU, Vector3(0, 0, rng.randf_range(-0.3, 0.3)), scl * 0.9)
			sack_xf.append(t2)
			lid_xf.append(Transform3D(t2.basis.scaled(Vector3(0.9, 0.3, 0.9)), t2.origin + t2.basis.y * 0.3))
		for j in 2:
			spill_xf.append(_xf(sp + Vector3(rng.randf_range(-1.2, 1.2), 0.04, rng.randf_range(-1.2, 1.2)), rng.randf() * TAU, Vector3.ZERO, Vector3(0.3, 0.08, 0.25) * rng.randf_range(0.6, 1.5)))
	_multi(root, Models.box(1.0, 1.0, 1.0), sack, sack_xf)
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, lid_xf)
	_multi(root, Models.box(1.0, 1.0, 1.0), mould, spill_xf)
	# bracket fungus clumps on the ground round the barn and nest
	var gf: Array = []
	for i in 14:
		var fp: Vector2 = free_spot.call(rad * 0.9, 0.0, c + Vector2(-rad * 0.2, -rad * 0.1))
		gf.append(_xf((g.call(fp) as Vector3) + Vector3(0, 0.12, 0), rng.randf() * TAU, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.3, 0.4, 0.3) * rng.randf_range(0.5, 1.1)))
	_multi(root, fung_mesh, fungus, gf)
	# the Rat Queen's nest: the centre stays an open floor; the straw heap, bones and skulls ring its edge, low
	var nest: Array = []
	for i in 26:
		var a := TAU * i / 26.0 + rng.randf() * 0.2
		nest.append(_xf(c3 + Vector3(cos(a), 0.0, sin(a)) * rng.randf_range(4.6, 6.0) + Vector3(0, 0.12 + rng.randf() * 0.1, 0), a, Vector3(0.1, 0, 0.1), Vector3(1.0, 0.4, 0.7)))
	_multi(root, Models.box(1.0, 0.5, 1.0), straw, nest)
	var bones: Array = []
	for i in 12:
		var ba := rng.randf() * TAU
		bones.append(_xf(c3 + Vector3(cos(ba), 0.0, sin(ba)) * rng.randf_range(4.2, 6.2) + Vector3(0, 0.1, 0), rng.randf() * TAU, Vector3(0, 0, PI * 0.5 + rng.randf_range(-0.3, 0.3)), Vector3(0.1, 0.6, 0.1) * rng.randf_range(0.6, 1.2)))
	var bm := Models.cyl(1.0, 1.0, 1.0)
	bm.radial_segments = 5
	_multi(root, bm, bone, bones)
	for i in 3:
		var sa := rng.randf() * TAU
		var sk := Models.part(root, Models.box(0.3, 0.22, 0.34), bone, c3 + Vector3(cos(sa), 0.0, sin(sa)) * rng.randf_range(4.4, 5.8) + Vector3(0, 0.2, 0))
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
		var ap: Vector3 = g.call(c + Vector2(rng.randf_range(-half.x, half.x) * 0.9, rng.randf_range(row_z0, half.y) * 0.9))
		ash_xf.append(_xf(ap + Vector3(0, 0.05, 0), rng.randf() * TAU, Vector3.ZERO, Vector3(rng.randf_range(1.2, 3.5), 1.0, rng.randf_range(1.0, 2.8))))
	_multi(root, patch, ash, ash_xf)
	# straight furrows and rows of withered cabbages
	var furrow: Array = []
	var cab: Array = []
	var cab_b: Array = []
	var zr := row_z0
	while zr < half.y - 1.5:
		var ix := -half.x + 2.0
		while ix < half.x - 2.0:
			var mid := Vector2(c.x + ix + 1.2, c.y + zr + 1.3)
			furrow.append(_xf((g.call(mid) as Vector3) + Vector3(0, 0.04, 0), 0.0, Vector3.ZERO, Vector3(2.5, 1.0, 0.55)))
			ix += 2.4
		ix = -half.x + 2.7
		while ix < half.x - 2.0:
			var q := Vector2(c.x + ix + rng.randf_range(-0.15, 0.15), c.y + zr + rng.randf_range(-0.12, 0.12))
			ix += 1.5
			if rng.randf() < 0.22:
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
		var wp: Vector3 = g.call(c + Vector2(rng.randf_range(-half.x, half.x) * 0.7, rng.randf_range(0.0, half.y) * 0.8))
		var wr := rng.randf_range(2.2, 3.4)
		var yaw := rng.randf() * TAU
		Models.part(root, Models.cyl(1.0, 1.0, 0.1), wet, wp + Vector3(0, 0.1, 0), Vector3(0, yaw, 0), Vector3(wr, 1, wr * 0.7))
		for k in 16:
			var an := TAU * k / 16.0
			var ex := Vector3(cos(an) * wr, 0.0, sin(an) * wr * 0.7).rotated(Vector3.UP, yaw)
			lumps.append(_xf(wp + ex * 1.05 + Vector3(0, 0.12, 0), yaw + an, Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), Vector3(0.8, 0.5, 0.7) * rng.randf_range(0.8, 1.4)))
	_multi(root, Models.box(1.0, 0.5, 1.0), lump, lumps)
	# the abandoned farmer's shack at the end of the farm track
	_shack(root, g.call(hut_at), PI, Vector3(5.5, 2.8, 4.2), rng, wood_l, dead_wood, null, _rp("thatch", 0.4, 0.7, 0.0, Color.BLACK, 0.6))
	# the well: stone ring, two posts, beam, a hanging bucket
	var wl := Node3D.new()
	wl.position = g.call(well_at)
	root.add_child(wl)
	for i in 4:
		var ws := Models.part(wl, Models.box(1.7, 0.7, 0.3), stone, Vector3(0, 0.35, 0.8).rotated(Vector3.UP, i * PI * 0.5), Vector3(0, i * PI * 0.5, 0))
		ws.position.y = 0.35
	for sx in [-0.8, 0.8]:
		_plank(wl, dead_wood, Vector3(sx, 1.2, 0), Vector3(0.14, 2.4, 0.14), Vector3(0, 0, 0.05 * sx))
	_plank(wl, dead_wood, Vector3(0, 2.3, 0), Vector3(2.0, 0.12, 0.12), Vector3(0, 0, 0.1))
	_plank(wl, dead_wood, Vector3(0.2, 1.3, 0), Vector3(0.35, 0.3, 0.35), Vector3.ZERO)
	var tr := Node3D.new()   # a water trough beside it, one end cracked
	tr.position = g.call(well_at + Vector2(-4.0, 1.5))
	tr.rotation.y = 0.4
	root.add_child(tr)
	_plank(tr, wood_l, Vector3(0, 0.3, 0), Vector3(2.4, 0.12, 0.8), Vector3.ZERO)
	_plank(tr, dead_wood, Vector3(0, 0.55, 0.4), Vector3(2.4, 0.5, 0.1), Vector3(0.05, 0, 0))
	_plank(tr, dead_wood, Vector3(0, 0.55, -0.4), Vector3(2.4, 0.5, 0.1), Vector3(-0.05, 0, 0))
	_plank(tr, dead_wood, Vector3(1.2, 0.5, 0), Vector3(0.1, 0.5, 0.8), Vector3(0, 0, 0.5))
	Models.part(tr, Models.box(2.1, 0.04, 0.6), Models.mat(Color(0.05, 0.05, 0.04), 0.0, 0.1), Vector3(0, 0.46, 0))
	for i in 3:   # haystacks gone black with rot, by the hut
		var hp: Vector3 = g.call(hut_at + Vector2(-7.5 - i * 3.4, -1.0 + rng.randf() * 3.0))
		var hs := Models.part(root, Models.cyl(0.4, 1.5, 2.3), black_hay, hp + Vector3(0, 1.1, 0))
		hs.scale = Vector3.ONE * rng.randf_range(0.9, 1.3)
		hs.rotation.z = rng.randf_range(-0.08, 0.08)
		var cap := Models.part(root, Models.cyl(0.0, 0.8, 0.7), _rp("thatch", 0.55, 0.6, 0.0, Color.BLACK, 0.7), hp + Vector3(0, 2.6 * hs.scale.y, 0))
		cap.scale = hs.scale * 0.8
	# a broken cart on the farm track: tilted bed, one wheel off, shafts on the ground
	var ct := Node3D.new()
	ct.position = g.call(c + Vector2(-half.x * 0.25, -half.y * 0.72))
	ct.rotation = Vector3(0, 0.3, 0.0)
	root.add_child(ct)
	_plank(ct, wood_l, Vector3(0, 0.85, 0), Vector3(2.6, 0.14, 1.4), Vector3(0, 0, 0.22))
	_plank(ct, dead_wood, Vector3(0, 1.25, 0.7), Vector3(2.6, 0.5, 0.08), Vector3(0, 0, 0.22))
	_plank(ct, dead_wood, Vector3(-0.4, 1.2, -0.7), Vector3(1.4, 0.4, 0.08), Vector3(0.1, 0, 0.22))
	_plank(ct, dead_wood, Vector3(-2.6, 0.06, 0.2), Vector3(2.8, 0.12, 0.12), Vector3(0, 0.15, 0.12))
	_plank(ct, dead_wood, Vector3(-2.6, 0.06, -0.4), Vector3(2.8, 0.12, 0.12), Vector3(0, 0.0, 0.1))
	for sp in 4:   # the one wheel still on (spokes)
		_plank(ct, dead_wood, Vector3(1.0, 0.55, 0.78), Vector3(0.08, 1.0, 0.05), Vector3(sp * PI / 4.0, 0, 0))
	_plank(ct, dead_wood, Vector3(1.2, 0.2, -1.8), Vector3(0.9, 0.08, 0.9), Vector3(0, 0.6, 0))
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
		_plank(root, dead_wood, gp + Vector3(0, 1.1, 0), Vector3(0.28, 2.2, 0.28), Vector3(0, 0, 0.05 * gz))
	_plank(root, wood_l, (g.call(gate + Vector2(1.5, 2.5)) as Vector3) + Vector3(0, 0.5, 0), Vector3(0.1, 1.0, 2.8), Vector3(0.2, 0, 1.2))
	# dead trees, the first with the crows' nests, with the scarecrow beside it
	_dead_tree(root, g.call(tree_at), 6.0, 3, rng, dead_wood, nest_m)
	for i in 5:
		_dead_tree(root, g.call(c + Vector2(rng.randf_range(-half.x, half.x) * 0.95, rng.randf_range(-half.y, half.y) * 0.95)), rng.randf_range(3.5, 5.5), 1 if i == 2 else 0, rng, dead_wood, nest_m)
	var sc := Node3D.new()
	sc.position = g.call(tree_at + Vector2(3.2, 2.8))
	sc.rotation = Vector3(0.0, 0.9, 0.3)
	sc.scale = Vector3.ONE * 1.4
	root.add_child(sc)
	_plank(sc, dead_wood, Vector3(0, 1.3, 0), Vector3(0.14, 2.6, 0.14), Vector3.ZERO)
	_plank(sc, dead_wood, Vector3(0, 1.9, 0), Vector3(2.0, 0.12, 0.12), Vector3(0, 0, 0.1))
	_plank(sc, cloth, Vector3(0, 1.45, 0), Vector3(0.7, 0.95, 0.12), Vector3(0, 0, 0.05))
	_plank(sc, cloth, Vector3(0.65, 1.05, 0.02), Vector3(0.18, 0.7, 0.04), Vector3(0, 0, 0.15))
	_plank(sc, cloth, Vector3(-0.7, 1.1, 0.02), Vector3(0.2, 0.55, 0.04), Vector3(0, 0, -0.2))
	_plank(sc, cloth, Vector3(0.05, 2.5, 0), Vector3(0.36, 0.4, 0.34), Vector3(0, 0, 0.3))
	_plank(sc, dead_wood, Vector3(0.05, 2.78, 0), Vector3(0.6, 0.06, 0.6), Vector3(0, 0, 0.3))
	# the irrigation brook along the west side, with a plank footbridge where the path crosses it
	var pts := brook_points(c, half)
	_stream(root, g, pts, 1.6)
	var pth := path_points(String(area.get("vid", "millbrook")), area)
	var bi := 0   # the path point nearest the brook, and the brook point nearest it: the bridge is centred on the brook
	var bd := INF
	var bj := 0
	for i in pth.size():
		for j in pts.size():
			var d := pth[i].distance_to(pts[j])
			if d < bd:
				bd = d
				bi = i
				bj = j
	var bp: Vector2 = pts[bj]
	var tg: Vector2 = (pth[mini(bi + 1, pth.size() - 1)] - pth[maxi(bi - 1, 0)]).normalized()
	var bank_y := maxf((g.call(bp + Vector2(0, 4.5)) as Vector3).y, (g.call(bp + Vector2(0, -4.5)) as Vector3).y)
	bank_y = maxf((g.call(bp + tg * 4.5) as Vector3).y, (g.call(bp - tg * 4.5) as Vector3).y)
	var br := Node3D.new()
	br.position = (g.call(bp) as Vector3)
	br.position.y = bank_y + 0.25
	br.rotation.y = -tg.angle()
	root.add_child(br)
	for i in 6:
		_plank(br, wood_l, Vector3(-2.2 + i * 0.9, 0.0, 0), Vector3(0.8, 0.1, 1.7), Vector3(0, 0, rng.randf_range(-0.03, 0.03)))
	for sz in [-0.8, 0.8]:
		_plank(br, dead_wood, Vector3(0, 0.45, sz), Vector3(4.8, 0.08, 0.1), Vector3.ZERO)
		for sx in [-2.2, 0.0, 2.2]:
			_plank(br, dead_wood, Vector3(sx, 0.2, sz), Vector3(0.12, 0.9, 0.12), Vector3.ZERO)
	# falling ash over the whole field
	_emitter(root, c3 + Vector3(0, 4.0, 0), Vector3(half.x, 3.0, half.y), 90, 8.0, 0.12, Color(0.7, 0.7, 0.7, 0.7), false, 0.3, -0.35)


## The brook: a murky ribbon of shallow water on the ground (its surface just above the bed), registered with
## the hub's WaterFx so heroes wade it.
static func _stream(root: Node3D, g: Callable, pts: PackedVector2Array, hw: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var prev: Array = []
	var dist := 0.0
	var region: Node3D = root.get_parent()
	var ys := PackedFloat32Array()
	var ws := PackedFloat32Array()
	for k in pts.size():
		var gy: Vector3 = g.call(pts[k])
		ys.append(gy.y + region.position.y + 0.06)
		ws.append(hw + 0.4)
		var tg := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
		var nrm := Vector2(-tg.y, tg.x)
		var w := hw + 0.4
		if k > 0:
			dist += pts[k].distance_to(pts[k - 1])
		var l: Vector3 = g.call(pts[k] + nrm * w)
		var rr: Vector3 = g.call(pts[k] - nrm * w)
		l.y = gy.y + 0.12
		rr.y = gy.y + 0.12
		var cur := [l, rr, dist, tg]
		if not prev.is_empty():
			for q in [[prev[0], 0.0, prev[2], prev[3]], [prev[1], 1.0, prev[2], prev[3]], [rr, 1.0, dist, tg],
					[prev[0], 0.0, prev[2], prev[3]], [rr, 1.0, dist, tg], [l, 0.0, dist, tg]]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(q[1], q[2]))
				st.set_uv2(q[3])
				st.add_vertex(q[0])
		prev = cur
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()   # (river.gdshader foams on water this shallow: a murky glossy sheet instead)
	m.albedo_color = Color(0.07, 0.075, 0.055, 0.93)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.08
	m.metallic_specular = 0.8
	mi.material_override = m
	root.add_child(mi)
	var wfx = (region.get("world") as Object).get("water_fx") if region.get("world") != null else null
	if wfx != null:
		var wy := PackedFloat32Array()
		for y in ys:
			wy.append(y)
		wfx.add_river(pts, wy, ws)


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
