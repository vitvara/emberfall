extends Node3D
## Generated characters on show (CharKit, docs/CHARACTERS.md): a line-up of the races playing clips from the
## animation library, for screenshots.
##   Godot --path . --resolution 1600x900 res://scenes/dev/char_poc.tscn -- --out=<dir> [--clips=Idle,Walk,...]
##   [--shots=N --every=<sec>] [--cam=front|34|close]
## Each clip is played on every character at once; a shot is saved a moment into each.

var out := "/tmp"
var clips: Array = ["Idle", "Walk", "Sword_Attack", "Spell_Simple_Shoot", "Jog_Fwd"]
var cam_mode := "34"
var chars: Array = []
var cam: Camera3D
var _t := 0.0
var _clip := -1
var _shot_at := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--clips="):
			clips = Array(a.substr(8).split(","))
		elif a.begins_with("--cam="):
			cam_mode = a.substr(6)
	DirAccess.make_dir_recursive_absolute(out)
	_env()
	var x := -1.2
	for r in ["human", "elf"]:
		if not CharKit.available(r):
			push_warning("no generated body for " + r)
			continue
		var ck := CharKit.create(r)
		ck.position = Vector3(x, 0, 0)
		add_child(ck)
		chars.append(ck)
		x += 2.4
	_next()


func _env() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.17, 0.18, 0.2)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.56, 0.6)
	env.ambient_light_energy = 0.7
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 150, 0)
	fill.light_energy = 0.35
	add_child(fill)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 12)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.3, 0.3, 0.32)
	ground.material_override = gm
	add_child(ground)
	cam = Camera3D.new()
	cam.fov = 35
	add_child(cam)
	# close / close34: the human's head (from the front, three quarters); closeelf / closeelf34: the elf's
	var heads := {"close": [-1.2, Vector3(0, 0, -1.0)], "close34": [-1.2, Vector3(0.6, 0, -0.8)],
		"closeelf": [1.2, Vector3(0, 0, -1.0)], "closeelf34": [1.2, Vector3(-0.6, 0, -0.8)]}
	if heads.has(cam_mode):
		var hx: float = heads[cam_mode][0]
		cam.position = Vector3(hx, 1.66, 0) + (heads[cam_mode][1] as Vector3)
		cam.look_at(Vector3(hx, 1.64, 0))
	else:
		cam.position = Vector3(0, 1.1, -6.5) if cam_mode == "front" else Vector3(3.2, 1.6, -5.4)
		cam.look_at(Vector3(0, 1.0, 0))
	cam.make_current()


func _next() -> void:
	_clip += 1
	if _clip >= clips.size():
		get_tree().quit()
		return
	for ck in chars:
		(ck as CharKit).play(String(clips[_clip]))
	_shot_at = _t + 0.9


func _process(delta: float) -> void:
	_t += delta
	if _clip < clips.size() and _t >= _shot_at:
		var img := get_viewport().get_texture().get_image()
		var p := out.path_join("char_poc_%s_%s.png" % [cam_mode, clips[_clip]])
		img.save_png(p)
		print("[charpoc] saved ", p)
		_next()
