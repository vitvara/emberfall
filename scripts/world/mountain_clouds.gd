class_name MountainClouds
extends RefCounted
## Clouds wrapped round the island's tallest mountains (only those whose summit reaches TALL): a ring of
## soft billboard puffs (shaders/mountain_cloud.gdshader) part-way up, hugging the slope at that height,
## and a few more trailing off the summit. One MultiMesh for all of them, no shadows: a handful of
## transparent quads, faded out near the camera so walking up through them doesn't fill the screen.

const TALL := 180.0         # summits above this get clouds
const BAND := 0.64          # the ring's height, as a share of the summit's
const DIRS := 22


## Summit (x, y, z hub-local) of each mountain: the highest of a few thousand samples over it.
static func summits(layout: Dictionary) -> Array:
	var out: Array = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for m in layout.get("mountains", []):
		var c: Vector2 = m["c"]
		var r := float(m["r"])
		var best := Vector3(c.x, PrologueData.height(c.x, c.y), c.y)
		for i in 3000:
			var p := c + Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * r
			var h := PrologueData.height(p.x, p.y)
			if h > best.y:
				best = Vector3(p.x, h, p.y)
		out.append(best)
	return out


static func build(parent: Node3D, layout: Dictionary) -> void:
	var xfs: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 2611
	for top in summits(layout):
		if top.y < TALL:
			continue
		var y0: float = top.y * BAND
		var c := Vector2(top.x, top.z)
		for k in DIRS:
			var a := TAU * k / DIRS + rng.randf_range(-0.12, 0.12)
			var dir := Vector2.from_angle(a)
			# Out from the summit until the slope drops below the ring's height
			var d := 10.0
			while d < 500.0 and PrologueData.height(c.x + dir.x * d, c.y + dir.y * d) > y0:
				d += 4.0
			for j in 2:
				var p := c + dir * (d + rng.randf_range(-6.0, 22.0))
				var y := y0 + rng.randf_range(-10.0, 12.0) + j * 9.0
				xfs.append(Transform3D(Basis.from_scale(Vector3.ONE * rng.randf_range(48.0, 85.0)), Vector3(p.x, y, p.y)))
		# Wisps streaming off the summit
		for j in 4:
			var p := c + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(10.0, 45.0)
			xfs.append(Transform3D(Basis.from_scale(Vector3.ONE * rng.randf_range(35.0, 60.0)),
				Vector3(p.x, top.y + rng.randf_range(-4.0, 18.0), p.y)))
	if xfs.is_empty():
		return
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/mountain_cloud.gdshader")
	mat.set_shader_parameter("noise_tex", Vfx.noise_tex())
	mat.render_priority = -1   # (behind the other see-through things: water, smoke)
	qm.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = qm
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MountainClouds"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# (billboards: the box has to hold them facing any way)
	mmi.custom_aabb = AABB(Vector3(-1e4, -100, -1e4), Vector3(2e4, 700, 2e4))
	parent.add_child(mmi)
	print("[world] mountain clouds: %d puffs" % xfs.size())
