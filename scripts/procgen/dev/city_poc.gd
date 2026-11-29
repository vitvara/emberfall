extends Node3D
## City POC (docs/PROCGEN.md): biome terrain → site → roads → plots → buildings fitted to the slope,
## rendered in 3D with a hero for scale, plus a top-down plan. Every authored colour comes from the
## biome palette (ground) or the settlement palette (buildings).
##   Godot --path . --resolution 1600x900 res://scenes/dev/city_poc.tscn -- \
##     --out=<dir> [--biome=hills] [--city=millbrook] [--seed=7]

const TerrainGenS := preload("res://scripts/procgen/terrain_gen.gd")
const VillageGenS := preload("res://scripts/procgen/village_gen.gd")
const BuildingGenS := preload("res://scripts/procgen/building_gen.gd")
const PalettesS := preload("res://scripts/procgen/palettes.gd")

var out := "/tmp"
var t: TerrainGenS
var v: VillageGenS
var bpal: Dictionary
var cpal: Dictionary
var cam: Camera3D
var city := "millbrook"
var hero: Node3D
var shots: Array = []   # [name, cam pos, look at]
var frame := 0
const KIT_END := 90.0   # doors, windows, caps: drawn to here (the shells stay)
var ground: SettlementGround
var perf := false
var hide: PackedStringArray = []   # --hide=trees,houses,kit,terrain (perf attribution)
var perf_spots: Array = []   # [name, ground point or [eye, look]]
var _pk := -1
var _pt := 0.0
var _acc := []
var _env_ref: Environment
var air: SettlementAir


func _ready() -> void:
	var biome := "hills"
	city = "millbrook"
	var sd := 7
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--seed="):
			sd = int(a.substr(7))
		elif a.begins_with("--biome="):
			biome = a.substr(8)
		elif a.begins_with("--city="):
			city = a.substr(7)
		elif a.begins_with("--perf"):
			perf = true
		elif a.begins_with("--hide="):
			hide = a.substr(7).split(",")
	bpal = PalettesS.biome(biome)
	cpal = PalettesS.city(city)
	var t0 := Time.get_ticks_msec()
	t = TerrainGenS.new(biome, sd)
	t.generate()
	v = VillageGenS.new(t, sd)
	v.generate()
	var gen_ms := Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	var world := self
	_env(world, biome)
	ground = SettlementGround.new()
	world.add_child(ground)
	ground.build(t, v)
	print("  trees planted: %d" % ground.trees.size())
	air.build_rays(ground)
	var bg := BuildingGenS.new(city)
	var plinths := []
	var placed := {}   # kit piece → [Transform3D]
	# Shells merged per 48 m patch: one surface per material for every building in the patch
	var patches := {}
	for b in v.buildings:
		var at: Vector2 = b["at"]
		var key := "%d|%d" % [floori(at.x / 48.0), floori(at.y / 48.0)]
		if not patches.has(key):
			patches[key] = []
		patches[key].append(b)
		if b["kind"] != "well":
			plinths.append(float(b["plinth"]) - 0.6)
	for key in patches:
		bg.begin()
		for b in patches[key]:
			var at: Vector2 = b["at"]
			bg.add(b, Transform3D(Basis(Vector3.UP, float(b["yaw"])), Vector3(at.x, float(b["floor_y"]), at.y)))
		for dt in bg.details:   # kit pieces grouped per piece and patch, so the draw distance culls per patch
			var xf: Transform3D = dt[1]
			var pk := "%s|%d|%d" % [dt[0], floori(xf.origin.x / 48.0), floori(xf.origin.z / 48.0)]
			if not placed.has(pk):
				placed[pk] = []
			placed[pk].append(xf)
		var mi := MeshInstance3D.new()
		mi.mesh = bg.commit()
		mi.add_to_group("poc_houses")
		world.add_child(mi)
	var pieces := 0
	var kit_meshes := {}
	for key in placed:
		var piece := String(key).get_slice("|", 0)
		if not kit_meshes.has(piece):
			kit_meshes[piece] = BuildingGenS.kit_mesh(piece, city)
		var km: Mesh = kit_meshes[piece]
		if km == null:
			print("  (kit piece missing: %s)" % piece)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = km
		mm.instance_count = placed[key].size()
		for k in mm.instance_count:
			mm.set_instance_transform(k, placed[key][k])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (small, flat on the walls)
		Lod.fade(mmi, KIT_END)
		mmi.add_to_group("poc_kit")
		world.add_child(mmi)
		pieces += mm.instance_count
	print("  kit pieces placed: %d (%d patches)" % [pieces, placed.size()])
	_stairs(world, bg)
	var mesh_ms := Time.get_ticks_msec() - t0
	plinths.sort()
	var nst := 0
	for r in v.roads.roads:
		for s in (r["stair"] as PackedByteArray):
			nst += s
	print("POC %s/%s seed %d: terrain %s village %s  gen %d ms, meshes %d ms" % [biome, city, sd,
		str(t.timings), str(v.timings), gen_ms, mesh_ms])
	print("  plot rejects ", v.rejects)
	print("  roads %d, buildings %d, overlaps %d, max road grade %.2f (stairs at %d m), base height %.1f..%.1f m" % [
		v.roads.roads.size(), v.buildings.size(), v.overlaps(), v.roads.max_grade(), nst,
		plinths[0] if plinths.size() else 0.0, plinths[plinths.size() - 1] if plinths.size() else 0.0])
	_plan().save_png(out.path_join("poc_plan.png"))
	_hero(world)
	_setup_shots()
	if perf:
		_setup_perf()
	for n in get_tree().get_nodes_in_group("poc_houses") if "houses" in hide else []:
		n.visible = false
	for n in get_tree().get_nodes_in_group("poc_kit") if "kit" in hide else []:
		n.visible = false
	if "trees" in hide:
		for n in ground.get_children():
			if n is MultiMeshInstance3D:
				n.visible = false
	if "terrain" in hide:
		ground.terrain.visible = false


func _process(delta: float) -> void:
	if perf:
		_tick_perf(delta)
		return
	frame += 1
	var k := frame / 12
	if k >= shots.size():
		get_tree().quit()
		return
	var s: Array = shots[k]
	cam.global_position = s[1]
	cam.look_at(s[2])
	if frame % 12 == 11:
		get_viewport().get_texture().get_image().save_png(out.path_join("poc_%s.png" % s[0]))
		print("  saved poc_%s.png" % s[0])


func _env(world: Node3D, biome: String) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.95, 0.84)
	sun.shadow_enabled = true
	sun.light_angular_distance = 1.0
	sun.directional_shadow_max_distance = 45.0   # (as HubWorld's sun)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	world.add_child(sun)
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#4f86c6")
	sm.sky_horizon_color = Color("#bcd3e0")
	sm.ground_horizon_color = Color("#bcd3e0")
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.82
	env.ambient_light_color = Color(0.7, 0.76, 0.82)
	env.ambient_light_sky_contribution = 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.4
	env.ssao_light_affect = 0.2
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.fog_enabled = true
	env.fog_light_color = Color("#bcd3e0")
	env.fog_density = 0.0005
	env.fog_sky_affect = 0.3
	_env_ref = env
	var we := WorldEnvironment.new()
	we.environment = env
	world.add_child(we)
	# Game graphics (volumetric fog, SSAO), then the biome's grade: sky, sun, ambient, haze, fog, beams
	Gfx.setup({})
	Gfx.attach(get_window())
	Gfx.apply(env)
	air = SettlementAir.new()
	world.add_child(air)
	air.grade(env, sun, sm, biome)
	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 2000.0
	world.add_child(cam)
	cam.make_current()


## A stone step every metre where a road is steeper than a ramp should be.
func _stairs(world: Node3D, bg: BuildingGenS) -> void:
	bg.begin()
	bg.use("stone")
	var any := false
	for r in v.roads.roads:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var st: PackedByteArray = r["stair"]
		var hw: float = r["hw"]
		for k in range(1, pts.size() - 1):
			if st[k] == 0:
				continue
			any = true
			var tg := (pts[k + 1] - pts[k - 1]).normalized()
			var side := Vector3(-tg.y, 0, tg.x) * hw * 0.85
			var y := ys[k] + 0.12
			bg.cuboid(Vector3(pts[k].x, y - 0.45, pts[k].y), side, Vector3(0, 0.45, 0),
				Vector3(tg.x, 0, tg.y) * 0.52, 0.5)
	if any:
		var mi := MeshInstance3D.new()
		mi.mesh = bg.commit()
		world.add_child(mi)


func _hero(world: Node3D) -> void:
	if not ClassDB.class_exists("Node") or not ResourceLoader.exists("res://assets/models/quaternius/outfits/Male_Peasant.gltf"):
		return
	var CM: GDScript = load("res://scripts/visuals/char_model.gd")
	hero = CM.create("Elf_Male", "Peasant", {})
	world.add_child(hero)
	# In front of the inn's door, or the first house
	var b: Dictionary = v.buildings[1] if v.buildings.size() > 1 else v.buildings[0]
	for bb in v.buildings:
		if bb["kind"] == "inn":
			b = bb
	var az: Vector2 = b.get("az", Vector2.DOWN)
	var ax: Vector2 = b.get("ax", Vector2.RIGHT)
	var q: Vector2 = b["at"] + az * (float(b["d"]) * 0.5 + 3.2) + ax * 2.6
	hero.position = Vector3(q.x, t.h(q.x, q.y), q.y)
	hero.rotation.y = atan2(az.x, az.y)
	var top := 0.0
	for mi in hero.find_children("*", "MeshInstance3D", true, false):
		var bb2: AABB = (mi as MeshInstance3D).get_aabb()
		top = maxf(top, bb2.end.y)
	print("  hero mesh height ≈ %.2f m, door %.2f m (×%.2f)" % [top, BuildingGenS.DOOR_H, BuildingGenS.DOOR_H / maxf(top, 0.01)])


func _setup_shots() -> void:
	var c := v.centre
	var cy := t.h(c.x, c.y)
	var cc := Vector3(c.x, cy, c.y)
	var tw := t.castle
	var away := (c - tw).normalized() if tw.x >= 0 else Vector2(1, 0)
	var side := Vector2(-away.y, away.x)
	var o := cc + Vector3(away.x * 120 + side.x * 60, 75, away.y * 120 + side.y * 60)
	shots.append(["overview", o, cc + Vector3(-away.x * 25, 0, -away.y * 25)])
	if hero != null:
		var hp := hero.position
		var f := Vector3(sin(hero.rotation.y), 0, cos(hero.rotation.y))
		var r := Vector3(f.z, 0, -f.x)
		shots.append(["street", hp + f * 9.0 + r * 4.0 + Vector3(0, 3.5, 0), hp + Vector3(0, 2.5, 0) - f * 4.0])
	# Up the climb to the watchtower
	for r in v.roads.roads:
		if r["kind"] == "climb":
			var pts: PackedVector2Array = r["pts"]
			var p := pts[pts.size() - 1]
			var q := pts[int(pts.size() * 0.15)]
			var dir := (p - q).normalized()
			var eye := q - dir * 18.0 + Vector2(-dir.y, dir.x) * 10.0
			shots.append(["climb", Vector3(eye.x, t.h(eye.x, eye.y) + 9.0, eye.y),
				Vector3(tw.x, t.h(tw.x, tw.y) + 4.0, tw.y)])
	# Down a lane, across the slope
	var lane_eye := cc + Vector3(side.x * 70, 38, side.y * 70)
	shots.append(["slope", lane_eye, cc + Vector3(0, -4, 0)])
	# A house from three-quarters, so its lean and sag read
	for b in v.buildings:
		if b["kind"] == "house" and int(b.get("floors", 1)) == 2:
			var at: Vector2 = b["at"]
			var fz: Vector2 = b["az"]
			var fx: Vector2 = b["ax"]
			var e2 := at + fz * 15.0 + fx * 10.0
			shots.append(["house", Vector3(e2.x, float(b["floor_y"]) + 4.5, e2.y),
				Vector3(at.x, float(b["floor_y"]) + 4.0, at.y)])
			break
	# Sunbeams: from the village side of a gap, across the beam
	if not air.gaps.is_empty():
		var top: Vector3 = air.gaps[0][0]
		var foot: Vector3 = air.gaps[0][1]
		var mid := top.lerp(foot, 0.5)
		var to_c := Vector2(cc.x - mid.x, cc.z - mid.z).normalized()
		var e3 := Vector2(mid.x, mid.z) + to_c * 22.0
		shots.append(["rays", Vector3(e3.x, t.h(e3.x, e3.y) + 3.0, e3.y), mid])


## Top-down plan, 220 m round the centre, palette colours only.
func _plan() -> Image:
	var size := 880
	var ppm := 4.0
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	var c := v.centre
	var light := Vector3(-1.0, 1.3, -1.0).normalized()
	for py in size:
		for px in size:
			var x := c.x + (px - size * 0.5) / ppm
			var z := c.y + (py - size * 0.5) / ppm
			var size_m := TerrainGenS.N * TerrainGenS.SPACING
			if x < 0 or z < 0 or x > size_m or z > size_m:
				img.set_pixel(px, py, bpal["rock"][0])
				continue
			var hh := t.h(x, z)
			var gx := (t.h(x + 1, z) - t.h(x - 1, z)) * 0.5
			var gz := (t.h(x, z + 1) - t.h(x, z - 1)) * 0.5
			var tone := clampi(int(clampf((Vector3(-gx, 1, -gz).normalized().dot(light) - 0.3) / 0.62, 0, 1) * 3.0 + 0.5), 0, 3)
			var col: Color = bpal["grass"][tone]
			var e := v.roads.edge_at(Vector2(x, z))
			if e < 0.0:
				col = bpal["soil"][2]
			elif floori(hh / 2.0) != floori(t.h(x + 0.5, z + 0.5) / 2.0):
				col = bpal["grass"][0]
			img.set_pixel(px, py, col)
	for b in v.buildings:
		var at: Vector2 = b["at"]
		var ax: Vector2 = b.get("ax", Vector2.RIGHT)
		var az: Vector2 = b.get("az", Vector2.DOWN)
		var w: float = b["w"]
		var d: float = b["d"]
		var reach := maxf(w, d)
		for py in range(int((at.y - c.y - reach) * ppm + size * 0.5), int((at.y - c.y + reach) * ppm + size * 0.5)):
			for px in range(int((at.x - c.x - reach) * ppm + size * 0.5), int((at.x - c.x + reach) * ppm + size * 0.5)):
				if px < 0 or py < 0 or px >= size or py >= size:
					continue
				var rel := Vector2(c.x + (px - size * 0.5) / ppm, c.y + (py - size * 0.5) / ppm) - at
				var lx := rel.dot(ax)
				var lz := rel.dot(az)
				if absf(lx) < w * 0.5 and absf(lz) < d * 0.5:
					var edge := absf(lx) > w * 0.5 - 0.5 or absf(lz) > d * 0.5 - 0.5
					var front := lz > d * 0.5 - 0.9 and absf(lx) < 0.9
					img.set_pixel(px, py, cpal["accent"][1] if front else cpal["roof"][0 if edge else 2])
	return img


# ------------------------------------------------------------------ perf (--perf)

## Game-like spots: the hero's camera (12 m back, 7 m up, looking at the hero) in the street, on the
## square, at the village edge and in the woods; plus the overview. Game graphics settings (Gfx).
func _setup_perf() -> void:
	var c := v.centre
	var inn: Dictionary = v.buildings[0]
	for b in v.buildings:
		if b["kind"] == "inn":
			inn = b
	var door: Vector2 = inn["at"] + (inn["az"] as Vector2) * (float(inn["d"]) * 0.5 + 3.0)
	perf_spots.append(["street", door])
	perf_spots.append(["square", c + Vector2(4, 4)])
	for r in v.roads.roads:
		if r["kind"] == "main":
			var pts: PackedVector2Array = r["pts"]
			for q in pts:
				if absf(q.distance_to(c) - (VillageGen.R + 10.0)) < 1.0:
					perf_spots.append(["edge", q])
					break
	for e in ground.trees:
		var q := Vector2((e[1] as Vector3).x, (e[1] as Vector3).z)
		var dd := q.distance_to(c)
		if dd > VillageGen.R + 60.0 and dd < VillageGen.R + 90.0 and ground._woods_at(q.x, q.y) > 0.25:
			perf_spots.append(["woods", q + Vector2(3, 3)])
			break
	perf_spots.append(["overview", shots[0]])


func _tick_perf(delta: float) -> void:
	_pt += delta
	if _pk < 0 or _pt > 5.0:
		if _pk >= 0:
			_report()
		_pk += 1
		_pt = 0.0
		_acc = []
		var n := perf_spots.size()
		if _pk >= n * 2:
			get_tree().quit()
			return
		var vs := _pk >= n   # second pass: vsync on (as the game ships)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vs else DisplayServer.VSYNC_DISABLED)
		var s: Array = perf_spots[_pk % n]
		if s[1] is Vector2:
			var q: Vector2 = s[1]
			var gp := Vector3(q.x, t.h(q.x, q.y), q.y)
			cam.global_position = gp + Vector3(-12, 7, -10)
			cam.look_at(gp + Vector3(0, 1.1, 0))
		else:
			cam.global_position = s[1][1]
			cam.look_at(s[1][2])
		return
	if _pt > 1.0:   # (settle first)
		_acc.append(delta)


func _report() -> void:
	var n := perf_spots.size()
	var tot := 0.0
	var worst := 0.0
	for d in _acc:
		tot += d
		worst = maxf(worst, d)
	var avg := tot / maxf(_acc.size(), 1)
	print("[perf] %-8s vsync=%s  fps avg %5.1f  low %5.1f  draws %d  tris %dk  scale %.2f" % [perf_spots[_pk % n][0],
		"on " if _pk >= n else "off", 1.0 / maxf(avg, 1e-4), 1.0 / maxf(worst, 1e-4),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		get_window().scaling_3d_scale])
