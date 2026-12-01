extends SceneTree
# godot --path . --script res://art/bestiary_preview.gd   (windowed; writes reports/a0c_previews/*.png)
const NAMES := ["monsters/Dragon", "bestiary/Imp", "bestiary/Puglin"]
func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://reports/a0c_previews")
	var win := root
	win.size = Vector2i(1000, 400)
	var world := Node3D.new(); root.add_child(world)
	var env := WorldEnvironment.new(); var e := Environment.new()
	e.background_mode = Environment.BG_COLOR; e.background_color = Color(.30, .32, .34)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = Color(.55, .58, .62); e.ambient_light_energy = .8
	env.environment = e; world.add_child(env)
	var sun := DirectionalLight3D.new(); sun.rotation_degrees = Vector3(-50, -30, 0); sun.light_energy = .8; sun.light_color = Color(.85, .87, .9); world.add_child(sun)
	var cam := Camera3D.new(); world.add_child(cam)
	var x := 0.0
	for n in NAMES:
		var ps: PackedScene = load("res://assets/models/quaternius/%s.glb" % n)
		var m: Node3D = ps.instantiate(); world.add_child(m)
		var ap: AnimationPlayer = m.find_child("AnimationPlayer", true, false)
		var clips := []
		if ap:
			clips = Array(ap.get_animation_list())
			var idle := ""
			for want in ["Walk", "Idle", "Flying"]:    # mid-stride reads better than idle
				for c in clips:
					if want in c: idle = c; break
				if idle != "": break
			if idle != "":
				ap.play(idle); ap.seek(0.35, true)
		print("MONSTER ", n, " clips=", clips)
		m.position = Vector3(x, 0, 0); x += 3.4
	cam.position = Vector3(3.4, 1.0, 4.2); cam.look_at_from_position(cam.position, Vector3(3.4, 0.75, 0))
	for i in 8: await process_frame
	root.get_texture().get_image().save_png(ProjectSettings.globalize_path("res://reports/a0c_previews/contact_sheet.png"))
	quit()
