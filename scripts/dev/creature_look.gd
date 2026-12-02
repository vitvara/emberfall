extends Node3D
## Dev look check for creature models: the rat, the Queen and the King side by side on a floor.
## Godot --path . --resolution 1400x700 res://scenes/dev/creature_look.tscn -- --out=<png> [--ids=M1,M1Q,M1K] [--clip=idle|run|bite|lash|die] [--k=2.0] [--yaw=40] [--t=1.0]

func _ready() -> void:
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var ids: PackedStringArray = String(a.get("ids", "M1,M1Q,M1K")).split(",")
	var yaw := deg_to_rad(float(a.get("yaw", "35")))
	var clip := String(a.get("clip", "idle"))
	var x := 0.0
	var width := 0.0
	for id in ids:
		var k := 3.0 if id == "M1K" else (2.0 if id == "M1Q" else 1.0)
		if id == "M2":
			k = 1.0
		var m := Models.make_monster(id, k, false)
		add_child(m)
		x += 1.6 * k
		m.position = Vector3(x, 0, 0)
		m.rotation.y = yaw
		var ap := m.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if ap != null and ap.has_animation(clip):
			ap.play(clip)
			ap.seek(float(a.get("t", "1.0")), true)
		x += 1.6 * k
		width = x
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 30)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.2, 0.17, 0.14)
	floor_mi.material_override = fm
	add_child(floor_mi)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.1, 0.1, 0.11)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	add_child(env)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(width * 0.5, 1.8, (4.0 + width * 0.22) * float(a.get("zoom", "1")))
	cam.look_at(Vector3(width * 0.5, 0.8, 0))
	for i in 12:
		await get_tree().process_frame
	if a.has("out"):
		get_viewport().get_texture().get_image().save_png(String(a["out"]))
		print("Saved ", a["out"])
		get_tree().quit()
