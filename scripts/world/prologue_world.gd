class_name PrologueWorld
extends WorldRegion
## The prologue's open world in the hub (docs/PROCGEN.md), built from the bake (PrologueData.layout):
##   villages    code-built shells (BuildingGen, aged, palette materials), merged per 48 m patch, made on a
##               worker thread one village at a time, nearest first, so the hero can walk while they appear;
##               kit pieces (doors, windows, signs) as MultiMeshes drawn to 90 m
##   huts        the scenery huts on the long leg
##   trees       the baked trees, fantasy species in their biome's palette, near/shadow/far MultiMeshes
##   water       a flowing ribbon on each river (shaders/river.gdshader), stepping stones at the fords,
##               a stone bridge over the deep river
##   lookouts    a cairn on each mountain's lookout
## Houses, bridge parapets and tree trunks block heroes (HubWorld blockers). Lives at the hub origin, so its
## local coordinates are hub-local.

const PATCH := 48.0
const KIT_END := 90.0
const TREE_PATCH := 96.0
const TREE_NEAR := 110.0
const TREE_FAR := 420.0
const KIT := ["door_arch", "window_shutter", "window_arch", "chimney_cap", "sign"]

var layout: Dictionary
var _queue: Array = []        # village indices still to build, nearest first
var _task := -1               # WorkerThreadPool task building _task_k
var _task_k := -1
var _result: Array = []       # the worker's output for _task_k
var _kit := {}                # "piece|city" → Mesh (made on the main thread)


func build(hub: HubWorld) -> void:
	world = hub
	name = "Prologue"
	_init_materials()
	layout = PrologueData.layout
	daylight = 1.0
	var t0 := Time.get_ticks_msec()
	var cities := {}
	for v in layout["villages"]:
		cities[String(v["city"])] = true
	for b in layout.get("huts", []):
		cities[String(b["city"])] = true
	for c in cities:
		BuildingGen.materials(c)   # (made here: the worker threads only build data)
		for piece in KIT:
			_kit["%s|%s" % [piece, c]] = BuildingGen.kit_mesh(piece, c)
	for v in layout["villages"]:   # the village's decorations and garden crops (VillageThemes)
		var c := String(v["city"])
		for e in v.get("decor", []):
			var key := "%s|%s" % [e[0], c]
			if not _kit.has(key):
				_kit[key] = BuildingGen.kit_mesh(String(e[0]), c, BuildingGen.DECOR)
	_blockers()
	_huts()
	_stairs()
	_rivers()
	_bridges()
	_fords()
	_lookouts()
	_trees()
	# Villages: nearest to the start first (new heroes start in the first one)
	var from := PrologueData.spawn()
	var order: Array = range(layout["villages"].size())
	order.sort_custom(func(a, b): return Vector2(from.x, from.z).distance_to(layout["villages"][a]["centre"]) \
		< Vector2(from.x, from.z).distance_to(layout["villages"][b]["centre"]))
	_queue = order
	print("[world] prologue set up in %d ms (%d villages queued)" % [Time.get_ticks_msec() - t0, _queue.size()])


## Villages still to build (queued or on a worker thread now).
func pending() -> int:
	return _queue.size() + (1 if _task >= 0 else 0)


## The village being built now (for the loading screen).
func building_name() -> String:
	var k := _task_k if _task >= 0 else (int(_queue[0]) if not _queue.is_empty() else -1)
	return String(layout["villages"][k]["name"]) if k >= 0 else "the villages"


## Build the village nearest the hero first, the rest after it.
func start_near(p: Vector3) -> void:
	_queue.sort_custom(func(a, b): return Vector2(p.x, p.z).distance_to(layout["villages"][a]["centre"]) \
		< Vector2(p.x, p.z).distance_to(layout["villages"][b]["centre"]))


func _process(_delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_finish_village(_task_k, _result)
		_result = []
	if _queue.is_empty():
		return
	_task_k = int(_queue.pop_front())
	_task = WorkerThreadPool.add_task(_village_job.bind(_task_k), false, "prologue village")


func in_area(p: Vector3) -> bool:
	return PrologueData.inside(p.x, p.z) and p.z > WorldLayout.CAUSEWAY_END + 10.0


## A fallen hero gets up on the square of the nearest village.
func respawn_point() -> Vector3:
	var p := world.player.position if world != null and world.player != null else PrologueData.spawn()
	var best := PrologueData.spawn()
	var bd := INF
	for v in layout["villages"]:
		var c: Vector2 = v["centre"]
		var d := Vector2(p.x, p.z).distance_to(c)
		if d < bd:
			bd = d
			var q := c + Vector2(4.0, 6.0)
			best = Vector3(q.x, PrologueData.walk_y(q.x, q.y), q.y)
	return best


# ------------------------------------------------------------------ villages

static func _xf(b: Dictionary) -> Transform3D:
	var at: Vector2 = b["at"]
	return Transform3D(Basis(Vector3.UP, float(b.get("yaw", 0.0))), Vector3(at.x, float(b.get("floor_y", 0.0)), at.y))


## (worker thread) Every shell of a village, as surface data per 48 m patch, with its kit details.
func _village_job(k: int) -> void:
	var v: Dictionary = layout["villages"][k]
	var bg := BuildingGen.new(String(v["city"]))
	var patches := {}
	for b in v["buildings"]:
		var at: Vector2 = b["at"]
		var key := Vector2i(floori(at.x / PATCH), floori(at.y / PATCH))
		if not patches.has(key):
			patches[key] = []
		patches[key].append(b)
	var out: Array = []
	for key in patches:
		bg.begin()
		for b in patches[key]:
			bg.add((b as Dictionary).duplicate(), _xf(b))
		out.append([bg.commit_arrays(), bg.details.duplicate()])
	_result = out


func _finish_village(k: int, patches: Array) -> void:
	var t0 := Time.get_ticks_msec()
	var v: Dictionary = layout["villages"][k]
	var city := String(v["city"])
	var node := Node3D.new()
	node.name = "Village_" + String(v["id"])
	add_child(node)
	var placed := {}   # "piece|cx|cz" → [Transform3D]
	for p in patches:
		var mi := MeshInstance3D.new()
		mi.mesh = BuildingGen.mesh_from(p[0], city)
		node.add_child(mi)
		for dt in p[1]:
			var xf: Transform3D = dt[1]
			var key := "%s|%d|%d" % [dt[0], floori(xf.origin.x / PATCH), floori(xf.origin.z / PATCH)]
			if not placed.has(key):
				placed[key] = []
			placed[key].append(xf)
	for e in v.get("decor", []):   # decorations and crops, grouped per patch like the kit
		var at: Vector2 = e[1]
		var key := "%s|%d|%d" % [e[0], floori(at.x / PATCH), floori(at.y / PATCH)]
		if not placed.has(key):
			placed[key] = []
		placed[key].append(Transform3D(Basis(Vector3.UP, float(e[2])), Vector3(at.x, float(e[3]) - 0.03, at.y)))
	_kit_mmis(node, placed, city)
	_decor_lights(node, v)
	print("[world] %s built (%d patches, %d ms on the main thread)" % [v["name"], patches.size(), Time.get_ticks_msec() - t0])


## A dim pool of light at every lamp, brazier and glowing crystal (VillageThemes.LIGHTS), in the village
## palette's colours. No shadows, short ranges, faded out with distance: clustered lights stay cheap.
const LIGHT_FADE := 45.0


func _decor_lights(node: Node3D, v: Dictionary) -> void:
	var pal := Palettes.city(String(v["city"]))
	var cols := {"glow": pal["accent"][0], "crystal": pal["cloth"][3]}
	var n := 0
	for e in v.get("decor", []):
		var info: Array = VillageThemes.LIGHTS.get(String(e[0]), [])
		if info.is_empty():
			continue
		var at: Vector2 = e[1]
		var xf := Transform3D(Basis(Vector3.UP, float(e[2])), Vector3(at.x, float(e[3]), at.y))
		var l := OmniLight3D.new()
		l.position = xf * (info[0] as Vector3)
		l.omni_range = float(info[1])
		l.omni_attenuation = 1.4
		l.light_energy = float(info[2])
		l.light_color = cols[String(info[3])]
		l.light_specular = 0.15
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = LIGHT_FADE
		l.distance_fade_length = 15.0
		node.add_child(l)
		if info.size() > 4:
			_decor_fx(node, String(info[4]), l.position, l.light_color)
		n += 1
	if n > 0:
		print("[world] %s: %d decoration lights" % [v["name"], n])


## A light's few particles, faint and slow (seen up close only).
func _decor_fx(node: Node3D, kind: String, at: Vector3, c: Color) -> void:
	var clear := Color(c.r, c.g, c.b, 0.0)
	var o := {}
	match kind:
		"motes":     # dust and moths in the lamplight
			o = {"amount": 3, "lifetime": 3.2, "vmin": 0.05, "vmax": 0.18, "spread": 180.0, "sphere": 0.4, "size": 0.07,
				"gravity": Vector3(0, 0.03, 0), "damping": 0.05, "colors": [clear, c, clear]}
		"embers":    # sparks lifting off the coals
			o = {"amount": 6, "lifetime": 1.8, "vmin": 0.45, "vmax": 0.95, "spread": 14.0, "sphere": 0.25, "size": 0.07,
				"gravity": Vector3(0, 0.15, 0), "colors": [Color(1, 0.9, 0.6, 0.9), c, clear], "tangential": 0.3}
		"sparkle":   # glints on the crystal
			o = {"amount": 3, "lifetime": 2.2, "vmin": 0.02, "vmax": 0.12, "spread": 180.0, "sphere": 0.45, "size": 0.14,
				"tex": "star", "spin": 90.0, "colors": [clear, Color(1, 1, 1, 0.9), c, clear]}
		"spores":    # spores drifting up off the caps
			o = {"amount": 4, "lifetime": 4.5, "vmin": 0.04, "vmax": 0.12, "spread": 60.0, "sphere": 0.8, "size": 0.06,
				"gravity": Vector3(0, 0.02, 0), "colors": [clear, c, clear]}
		_:
			return
	o["one_shot"] = false
	var p := Vfx.emitter(o)
	p.position = at
	p.visibility_aabb = AABB(Vector3(-2, -1.5, -2), Vector3(4, 5, 4))
	p.visibility_range_end = 40.0
	p.visibility_range_end_margin = 6.0
	p.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	node.add_child(p)


func _kit_mmis(node: Node3D, placed: Dictionary, city: String) -> void:
	for key in placed:
		var km: Mesh = _kit.get("%s|%s" % [String(key).get_slice("|", 0), city])
		if km == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = km
		mm.instance_count = placed[key].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, placed[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(mmi, KIT_END)
		node.add_child(mmi)


## Houses (and huts, towers, wells) are solid: a capsule along each one's long side.
func _blockers() -> void:
	var all: Array = layout.get("huts", []).duplicate()
	for v in layout["villages"]:
		all.append_array(v["buildings"])
	for b in all:
		var at: Vector2 = b["at"]
		var yaw := float(b.get("yaw", 0.0))
		var w := float(b["w"])
		var d := float(b["d"])
		# The camera can't see through it either: walls to the ridge (a box round the whole house)
		var fy := float(b.get("floor_y", PrologueData.height(at.x, at.y)))
		var top := fy + int(b.get("floors", 1)) * BuildingGen.STOREY + minf(w, d) * 0.5 * float(b.get("pitch", 1.1)) + 0.4
		if String(b["kind"]) == "tower":
			top += minf(w, d) * 0.9
		elif String(b["kind"]) == "well":
			top = fy + 3.0
		world.add_solid(at, yaw, w + 0.8, d + 0.8, fy - float(b.get("plinth", 0.5)), top)
		if String(b["kind"]) in ["well", "tower"]:
			world._block(at.x, at.y, w * 0.5 + 0.1)
			continue
		var ax := Vector2(cos(yaw), -sin(yaw))
		var az := Vector2(sin(yaw), cos(yaw))
		var along := ax if w >= d else az
		var half := absf(w - d) * 0.5
		var a := at - along * half
		var e := at + along * half
		world._block_line(Vector3(a.x, 0, a.y), Vector3(e.x, 0, e.y), minf(w, d) * 0.5 + 0.1)
	# Decorations that stand in the way: a disc each; fences a line along their 3 m run
	for v in layout["villages"]:
		for e in v.get("decor", []):
			var info: Array = VillageThemes.DECOR.get(String(e[0]), [0.5, "door", false])
			if not bool(info[2]):
				continue
			var at: Vector2 = e[1]
			if String(info[1]) == "fence":
				var yaw := float(e[2])
				var tip := at + Vector2(cos(yaw), -sin(yaw)) * VillageDecor.FENCE
				world._block_line(Vector3(at.x, 0, at.y), Vector3(tip.x, 0, tip.y), 0.25)
			else:
				world._block(at.x, at.y, float(info[0]) * 0.8)


func _huts() -> void:
	var by_city := {}
	for b in layout.get("huts", []):
		var c := String(b["city"])
		if not by_city.has(c):
			by_city[c] = []
		by_city[c].append(b)
	for c in by_city:
		var bg := BuildingGen.new(c)
		bg.begin()
		for b in by_city[c]:
			bg.add((b as Dictionary).duplicate(), _xf(b))
		var mi := MeshInstance3D.new()
		mi.name = "Huts_" + c
		mi.mesh = bg.commit()
		add_child(mi)
		var placed := {}
		for dt in bg.details:
			var key := "%s|0|0" % dt[0]
			if not placed.has(key):
				placed[key] = []
			placed[key].append(dt[1])
		_kit_mmis(self, placed, c)


## A stone step every metre where a road is steeper than a ramp should be (as the city POC).
func _stairs() -> void:
	var bg := BuildingGen.new(String(layout["villages"][0]["city"]))
	bg.begin()
	bg.use("stone")
	var any := false
	for r in layout["roads"]:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var st: PackedByteArray = r["stair"]
		var hw := float(r["hw"])
		for k in range(1, pts.size() - 1):
			if st[k] == 0:
				continue
			any = true
			var tg := (pts[k + 1] - pts[k - 1]).normalized()
			var side := Vector3(-tg.y, 0, tg.x) * hw * 0.85
			var y := ys[k] + 0.12
			bg.cuboid(Vector3(pts[k].x, y - 0.45, pts[k].y), side, Vector3(0, 0.45, 0), Vector3(tg.x, 0, tg.y) * 0.52, 0.5)
	if any:
		var mi := MeshInstance3D.new()
		mi.name = "Stairs"
		mi.mesh = bg.commit()
		add_child(mi)


# ------------------------------------------------------------------ trees

func _trees() -> void:
	var t0 := Time.get_ticks_msec()
	var groups := {}
	var trunk_r: Dictionary = HubWorld.TRUNK
	for e in layout.get("trees", []):
		var p: Vector3 = e[1]
		var key := "%s|%s|%d|%d" % [e[0], e[4], floori(p.x / TREE_PATCH), floori(p.z / TREE_PATCH)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(Basis(Vector3.UP, float(e[2])).scaled(Vector3.ONE * float(e[3])), p))
		var species := String(e[0]).substr(5).get_slice("_", 0)
		var r := float(trunk_r.get(species, 0.4)) * float(e[3])
		world._trunks.append([Vector2(p.x, p.z), Vector2(p.x, p.z), r])
		world.all_trees.append([Vector2(p.x, p.z), float(e[3]), String(e[0])])
	var n := 0
	for key in groups:
		var nm := String(key).get_slice("|", 0)
		var biome := String(key).get_slice("|", 1)
		var info := SettlementGround.tree_mesh(nm, biome)
		var full := _mmi(info[0], info[1], groups[key])
		full.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(full, TREE_NEAR)
		var sh := _mmi(WorldRegion._nat_mesh(nm + "_shadow")[0], info[1], groups[key])
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sh.visibility_range_end = 60.0
		var far := _mmi(SettlementGround.tree_mesh(nm + "_far", biome)[0], info[1], groups[key])
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(far, TREE_FAR, 0.0, 25.0)
		far.visibility_range_begin = TREE_NEAR - Lod.FADE
		far.visibility_range_begin_margin = 0.5
		n += 1
	print("[world] prologue trees: %d in %d groups (%d ms)" % [layout.get("trees", []).size(), n, Time.get_ticks_msec() - t0])


func _mmi(mesh: Mesh, inner: Transform3D, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, (xforms[k] as Transform3D) * inner)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi


# ------------------------------------------------------------------ water, bridges, fords, lookouts

## A ribbon of water along each river, a little wider than the bed (its edges tuck under the banks).
func _rivers() -> void:
	for r in layout.get("rivers", []):
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var hws: PackedFloat32Array = r["hw"]
		if pts.size() < 2:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var dist := 0.0
		var prev: Array = []
		var wsum := 0.0
		for k in pts.size():
			var tg := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var nrm := Vector2(-tg.y, tg.x)
			var w := hws[k] + 0.7   # (tucks just under the banks)
			wsum += w * 2.0
			if k > 0:
				dist += pts[k].distance_to(pts[k - 1])
			var y := ys[k] + 0.03
			var l := Vector3(pts[k].x + nrm.x * w, y, pts[k].y + nrm.y * w)
			var rr := Vector3(pts[k].x - nrm.x * w, y, pts[k].y - nrm.y * w)
			var cur := [l, rr, dist]
			if not prev.is_empty():
				for q in [[prev[0], 0.0, prev[2]], [prev[1], 1.0, prev[2]], [rr, 1.0, dist],
						[prev[0], 0.0, prev[2]], [rr, 1.0, dist], [l, 0.0, dist]]:
					st.set_normal(Vector3.UP)
					st.set_uv(Vector2(q[1], q[2]))
					st.add_vertex(q[0])
			prev = cur
		var mi := MeshInstance3D.new()
		mi.name = "River_%s" % r["kind"]
		mi.mesh = st.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/river.gdshader")
		m.set_shader_parameter("noise_tex", Vfx.noise_tex())
		var mid := pts[pts.size() / 2]
		var pal := Palettes.biome(_biome_near(mid))
		m.set_shader_parameter("shallow", pal["water"][1])
		m.set_shader_parameter("deep", pal["water"][0])
		m.set_shader_parameter("width", wsum / pts.size())
		m.set_shader_parameter("speed", 1.0 if String(r["kind"]) == "deep" else 1.6)
		mi.material_override = m
		add_child(mi)


func _biome_near(p: Vector2) -> String:
	var best := "hills"
	var bd := INF
	for v in layout["villages"]:
		var d := p.distance_to(v["centre"])
		if d < bd:
			bd = d
			best = String(v["biome"])
	return best


func _city_near(p: Vector2) -> String:
	var best := String(layout["villages"][0]["city"])
	var bd := INF
	for v in layout["villages"]:
		var d := p.distance_to(v["centre"])
		if d < bd:
			bd = d
			best = String(v["city"])
	return best


## A stone bridge over the deep river: a humped deck from bank to bank, low parapets, and a spandrel
## wall down to an arch over the water. Heroes walk the deck (PrologueData.walk_y); the parapets block.
func _bridges() -> void:
	for br in layout.get("bridges", []):
		var a: Vector2 = br["a"]
		var b: Vector2 = br["b"]
		var hw := float(br["hw"])
		var y0 := float(br["y0"])
		var y1 := float(br["y1"])
		var length := a.distance_to(b)
		var dir := (b - a) / maxf(length, 0.01)
		var side := Vector2(-dir.y, dir.x)
		var bg := BuildingGen.new(_city_near((a + b) * 0.5))
		bg.begin()
		bg.use("stone")
		var water := INF
		for r in layout.get("rivers", []):
			if String(r["kind"]) == "deep":
				var pts: PackedVector2Array = r["pts"]
				for k in range(0, pts.size(), 2):
					if pts[k].distance_to((a + b) * 0.5) < 30.0:
						water = minf(water, float(r["y"][k]))
		if water == INF:
			water = minf(y0, y1) - 2.5
		var steps := maxi(int(length / 1.0), 2)
		var hump := PrologueData.deck_hump(length)
		for s in steps:
			var f := (s + 0.5) / steps
			var p := a + dir * length * f
			var y := lerpf(y0, y1, f) + hump * sin(PI * f)
			var c3 := Vector3(p.x, y, p.y)
			var ax := Vector3(dir.x, 0, dir.y) * (length / steps * 0.5 + 0.02)
			var az := Vector3(side.x, 0, side.y)
			bg.cuboid(c3 + Vector3(0, -0.22, 0), ax, Vector3(0, 0.22, 0), az * hw, 0.55)           # deck
			for sg in [-1.0, 1.0]:                                                               # parapets
				bg.cuboid(c3 + az * float(sg) * (hw - 0.2) + Vector3(0, 0.45, 0), ax, Vector3(0, 0.45, 0), az * 0.22, 0.5)
			# Spandrel down to the arch (a half ellipse over the water) or into the bank
			var ground := PrologueData.height(p.x, p.y)
			var arch := water + (y - 0.6 - water) * sqrt(maxf(1.0 - pow(2.0 * f - 1.0, 2.0), 0.0))
			var bottom := minf(maxf(arch, ground - 0.8), y - 0.6)
			if y - 0.44 - bottom > 0.05:
				var hh := (y - 0.44 - bottom) * 0.5
				bg.cuboid(Vector3(p.x, bottom + hh, p.y), ax, Vector3(0, hh, 0), az * (hw - 0.05), 0.42)
		var mi := MeshInstance3D.new()
		mi.name = "Bridge"
		mi.mesh = bg.commit()
		add_child(mi)
		for sg in [-1.0, 1.0]:
			var o := side * float(sg) * (hw - 0.2)
			world._block_line(Vector3(a.x + o.x, 0, a.y + o.y), Vector3(b.x + o.x, 0, b.y + o.y), 0.25)


## Stepping stones across each ford, beside the road's line through the water.
func _fords() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var stones: Array = []
	for f in layout.get("fords", []):
		var at: Vector2 = f["at"]
		var dir: Vector2 = f["dir"]
		var side := Vector2(-dir.y, dir.x)
		var hw := float(f["hw"])
		var y := float(f["y"])
		var s := -hw - 0.4
		while s <= hw + 0.4:
			var q := at + dir * s + side * (1.6 + rng.randf_range(-0.25, 0.25))
			var gy := PrologueData.height(q.x, q.y)
			stones.append(["env/border_stone_%d" % rng.randi_range(1, 3), Vector3(q.x, maxf(y + 0.12 - gy, 0.0) - 0.15, q.y),
				rng.randf() * TAU, rng.randf_range(1.5, 1.9)])
			s += rng.randf_range(1.1, 1.4)
	if not stones.is_empty():
		_scatter(stones, 70.0, false)


## A cairn of rough stones on each lookout ledge.
func _lookouts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var bg := BuildingGen.new("hollowmere")
	bg.begin()
	bg.use("stone")
	for lk in layout.get("lookouts", []):
		var at: Vector2 = lk["at"]
		var face: Vector2 = lk["face"]
		var c := at - face * 3.0
		var y := PrologueData.height(c.x, c.y)
		var sz := 0.75
		for k in 5:
			var hh := sz * 0.45
			var yaw := rng.randf() * TAU
			var ax := Vector3(cos(yaw), 0, sin(yaw))
			var az := Vector3(-ax.z, 0, ax.x)
			bg.cuboid(Vector3(c.x + rng.randf_range(-0.08, 0.08), y + hh, c.y + rng.randf_range(-0.08, 0.08)),
				ax * sz, Vector3(0, hh, 0), az * sz * rng.randf_range(0.8, 1.0), 0.4 + 0.05 * k)
			y += hh * 2.0 - 0.04
			sz *= 0.78
		world._block(c.x, c.y, 1.0)
	var mi := MeshInstance3D.new()
	mi.name = "Cairns"
	mi.mesh = bg.commit()
	add_child(mi)
