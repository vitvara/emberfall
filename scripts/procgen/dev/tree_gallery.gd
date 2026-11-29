extends Node3D
## Tree gallery (docs/PROCGEN.md): the five fantasy species (art/models/fantasy_trees.py) in a row per
## biome palette, next to a hero for scale, to judge shapes and the per-biome recolouring.
##   Godot --path . --resolution 1600x900 res://scenes/dev/tree_gallery.tscn -- --out=<dir> [--variant=1]

const SPECIES := ["willow", "elder", "parasol", "savanna", "crook"]
const BIOMES := ["hills", "autumn", "mystic", "coast"]
const GAP := 19.0
const ROW := 240.0   # (rows far apart, each behind the last: one row per shot)

var out := "/tmp"
var variant := 1
var cam: Camera3D
var shots: Array = []
var frame := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--variant="):
			variant = int(a.substr(10))
	_env()
	for r in BIOMES.size():
		var biome: String = BIOMES[r]
		var pal := Palettes.biome(biome)
		var z := -r * ROW
		var ground := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(GAP * SPECIES.size() + 40.0, ROW)
		ground.mesh = pm
		var gm := StandardMaterial3D.new()
		gm.albedo_color = pal["grass"][1]
		gm.roughness = 1.0
		ground.material_override = gm
		ground.position = Vector3(GAP * (SPECIES.size() - 1) * 0.5, 0, z)
		add_child(ground)
		for i in SPECIES.size():
			var nm := "tree/%s_%d" % [SPECIES[i], variant]
			for mode in ["", "_shadow"]:
				var info := SettlementGround.tree_mesh(nm + mode, biome)
				var mi := MeshInstance3D.new()
				mi.mesh = info[0]
				mi.transform = Transform3D(Basis(Vector3.UP, 0.6), Vector3(i * GAP, 0, z)) * (info[1] as Transform3D)
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if mode != "" \
					else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(mi)
		var mid := Vector3(GAP * (SPECIES.size() - 1) * 0.5, 0, z)
		shots.append([biome, mid + Vector3(-8, 13, -62), mid + Vector3(0, 7, 0)])
	# A hero beside the elder in the first row, and a close look at its roots and trunk
	var CM: GDScript = load("res://scripts/visuals/char_model.gd")
	var hero: Node3D = CM.create("Elf_Male", "Peasant", {})
	hero.position = Vector3(GAP + 4.5, 0, -4.5)
	hero.rotation.y = PI * 0.8
	add_child(hero)
	shots.append(["closeup", Vector3(GAP - 6, 4.5, -18), Vector3(GAP + 0.5, 4.5, 0)])
	shots.append(["willow_low", Vector3(-9, 2.2, -13), Vector3(0, 5.0, 0)])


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
		get_viewport().get_texture().get_image().save_png(out.path_join("trees_%s_v%d.png" % [s[0], variant]))
		print("  saved trees_%s_v%d.png" % [s[0], variant])


func _env() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -35, 0)
	sun.light_energy = 1.35
	sun.light_color = Color(1.0, 0.95, 0.84)
	sun.shadow_enabled = true
	sun.light_angular_distance = 1.0
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#4f86c6")
	sm.sky_horizon_color = Color("#bcd3e0")
	sm.ground_horizon_color = Color("#9fb3bd")
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.82
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.ssao_light_affect = 0.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 55.0
	add_child(cam)
	cam.make_current()
