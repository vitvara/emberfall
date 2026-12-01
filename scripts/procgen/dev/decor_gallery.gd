extends Node3D
## Decoration gallery (VillageThemes): each village's 10 decorations and its garden crops in a row, in the
## village's palette, on its biome's grass, next to a hero for scale. One shot per village.
##   Godot --path . --resolution 1600x900 res://scenes/dev/decor_gallery.tscn -- --out=<dir> [--only=millbrook]
##   [--set=wild|way]: the wild biome props (art/models/wild_props.py) per biome, or the roadside pieces per village

const ROW := 200.0

var out := "/tmp"
var only := ""
var set_name := "decor"
var cam: Camera3D
var shots: Array = []
var frame := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--only="):
			only = a.substr(7)
		elif a.begins_with("--set="):
			set_name = a.substr(6)
	_env()
	if set_name != "decor":
		_wild_rows()
		return
	var CM: GDScript = load("res://scripts/visuals/char_model.gd")
	var r := 0
	for city in VillageThemes.THEMES:
		if only != "" and city != only:
			continue
		var th: Dictionary = VillageThemes.THEMES[city]
		var pal := Palettes.biome(String(th["biome"]))
		var z := -r * ROW
		var pieces: Array = (th["town"] as Array) + (th["way"] as Array)
		for g in th["gardens"]:
			pieces.append(VillageThemes.GARDENS[g]["crop"])
		var ground := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(80, 60)
		ground.mesh = pm
		var gm := StandardMaterial3D.new()
		gm.albedo_color = pal["grass"][1]
		ground.material_override = gm
		ground.position = Vector3(22, 0, z)
		add_child(ground)
		var x := 0.0
		var xs: Array = []
		for i in pieces.size():
			var mesh := BuildingGen.kit_mesh(String(pieces[i]), city, BuildingGen.DECOR)
			if mesh == null:
				push_warning("no decor piece " + String(pieces[i]))
				continue
			if i == 0:
				var arr := mesh.surface_get_arrays(0)
				print("  vertex colour of %s: %s" % [pieces[i], str((arr[Mesh.ARRAY_COLOR] as PackedColorArray)[0]) if arr[Mesh.ARRAY_COLOR] != null else "none"])
			var w := mesh.get_aabb().size.x
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.position = Vector3(x + w * 0.5 - mesh.get_aabb().get_center().x, 0, z - (0.0 if i % 2 == 0 else 2.5))
			add_child(mi)
			xs.append(x + w * 0.5)
			x += w + 1.0
		var hero: Node3D = CM.create("Elf_Male", "Peasant", {})
		hero.position = Vector3(-1.2, 0, z + 1.2)
		add_child(hero)
		for g in range(0, xs.size(), 4):
			var a: float = xs[g] - (1.8 if g == 0 else 0.0)
			var b: float = xs[mini(g + 3, xs.size() - 1)]
			var c := (a + b) * 0.5
			var span := b - a + 4.0
			shots.append(["%s_%d" % [city, g / 4], Vector3(c, 2.6 + span * 0.12, z + span * 0.85 + 2.0), Vector3(c, 0.9, z - 1.2)])
		r += 1


## The wild props in each biome's palette (one row per biome), or the roadside pieces of each village.
func _wild_rows() -> void:
	var CM: GDScript = load("res://scripts/visuals/char_model.gd")
	var rows: Array = []   # [label, city key, ground biome, pieces, dir]
	if set_name == "wild":
		var city := {"meadow": "millbrook", "hills": "hollowmere", "autumn": "emberleaf", "mystic": "glimmerwood", "highland": "hollowmere"}
		for b in ["meadow", "hills", "autumn", "mystic", "highland"]:
			rows.append([b, "%s@%s" % [city[b], b], b, WildScatter.PIECES, WildScatter.DIR])
	else:
		for c in VillageThemes.THEMES:
			rows.append([c, c, String(VillageThemes.THEMES[c]["biome"]), WayDecor.PIECES + [WayDecor.SHRINE[c]], WayDecor.DIR])
	var r := 0
	for row in rows:
		if only != "" and row[0] != only:
			continue
		var pal := Palettes.biome(String(row[2]))
		var z := -r * ROW
		var ground := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(90, 60)
		ground.mesh = pm
		var gm := StandardMaterial3D.new()
		gm.albedo_color = pal["grass"][1]
		ground.material_override = gm
		ground.position = Vector3(24, 0, z)
		add_child(ground)
		var x := 0.0
		var xs: Array = []
		var pieces: Array = row[3]
		for i in pieces.size():
			var mesh := BuildingGen.kit_mesh(String(pieces[i]), String(row[1]), String(row[4]))
			if mesh == null:
				push_warning("no piece " + String(pieces[i]))
				continue
			var w := mesh.get_aabb().size.x
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.position = Vector3(x + w * 0.5 - mesh.get_aabb().get_center().x, 0, z - (0.0 if i % 2 == 0 else 2.5))
			add_child(mi)
			xs.append(x + w * 0.5)
			x += w + 1.0
		var hero: Node3D = CM.create("Elf_Male", "Peasant", {})
		hero.position = Vector3(-1.2, 0, z + 1.2)
		add_child(hero)
		for g in range(0, xs.size(), 4):
			var a: float = xs[g] - (1.8 if g == 0 else 0.0)
			var b: float = xs[mini(g + 3, xs.size() - 1)]
			var c := (a + b) * 0.5
			var span := b - a + 4.0
			shots.append(["%s_%s_%d" % [set_name, row[0], g / 4], Vector3(c, 2.6 + span * 0.12, z + span * 0.85 + 2.0), Vector3(c, 0.9, z - 1.2)])
		r += 1


func _process(_delta: float) -> void:
	frame += 1
	var k := frame / 12
	if k >= shots.size():
		get_tree().quit()
		return
	var s: Array = shots[k]
	cam.global_position = s[1]
	cam.look_at(s[2])
	if frame % 12 == 11:
		get_viewport().get_texture().get_image().save_png(out.path_join(("decor_%s.png" if set_name == "decor" else "%s.png") % s[0]))
		print("  saved decor_%s.png" % s[0])


func _env() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 1.3
	sun.light_color = Color(1.0, 0.95, 0.84)
	sun.shadow_enabled = true
	add_child(sun)
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#4f86c6")
	sm.sky_horizon_color = Color("#bcd3e0")
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 50.0
	add_child(cam)
	cam.make_current()
