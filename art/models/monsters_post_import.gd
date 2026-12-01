@tool
extends EditorScenePostImport
# Godot ignores COLOR_0 on the first surface of a mesh; force vertex colour as albedo on all monster materials.
# Textured models (Bestiary kit, A0c) have an albedo texture instead: keep it, just make the surface matte.
func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m is BaseMaterial3D:
				if m.albedo_texture != null:
					m.metallic = 0.0
					m.metallic_specular = 0.0
					m.roughness = 1.0
				else:
					m.vertex_color_use_as_albedo = true
					m.vertex_color_is_srgb = false
	if get_source_file().contains("/bestiary/") and scene.find_child("AnimationPlayer", true, false) == null:
		_retarget(scene)
	var base := get_source_file().get_file().get_basename()
	if base in SCALE and scene is Node3D:
		(scene as Node3D).scale *= SCALE[base]
	return scene


# Per-model import scale. User 2026-12-01: the Monster Pack Dragon is a small mob, not a boss (big, its
# low-poly facets read as pixelated). The boss dragon is drago.glb and stays big.
const SCALE := {"Dragon": 0.5}


# A0c: the free Bestiary kit ships rig + mesh only. Its skeleton uses the same bone names and node path
# (Armature/Skeleton3D) as the Universal Animation Library, so UAL clips play on it directly: copy them over
# (bones the monster lacks are dropped; the pelvis translation is scaled to the monster's pelvis height).
const ANIM_SRC := "res://assets/models/quaternius/anim/UAL1_Standard.glb"
const CLIPS := {"Idle": "Idle", "Walk": "Walk", "Run": "Jog_Fwd", "Attack": "Sword_Attack", "Hit": "Hit_Chest", "Death": "Death01"}
const LOOPS := ["Idle", "Walk", "Run"]
const SKEL := "Armature/Skeleton3D"

func _retarget(scene: Node) -> void:
	if not ResourceLoader.exists(ANIM_SRC):
		return
	var src: Node = (load(ANIM_SRC) as PackedScene).instantiate()
	var src_ap: AnimationPlayer = src.find_child("AnimationPlayer", true, false)
	var sk: Skeleton3D = scene.get_node_or_null(SKEL)
	var sk_src: Skeleton3D = src.get_node_or_null(SKEL)
	if src_ap == null or sk == null or sk_src == null:
		return
	var k: float = sk.get_bone_rest(sk.find_bone("pelvis")).origin.y / maxf(sk_src.get_bone_rest(sk_src.find_bone("pelvis")).origin.y, 0.001)
	var lib := AnimationLibrary.new()
	for name in CLIPS:
		var a: Animation = src_ap.get_animation(CLIPS[name]).duplicate()
		for i in range(a.get_track_count() - 1, -1, -1):
			var path := String(a.track_get_path(i))
			var bone := path.get_slice(":", 1) if ":" in path else ""
			if bone == "" or sk.find_bone(bone) < 0:
				a.remove_track(i)
			elif a.track_get_type(i) == Animation.TYPE_POSITION_3D:
				if bone != "pelvis" and bone != "root":
					a.remove_track(i)
				else:
					for j in a.track_get_key_count(i):
						a.track_set_key_value(i, j, (a.track_get_key_value(i, j) as Vector3) * k)
		a.loop_mode = Animation.LOOP_LINEAR if name in LOOPS else Animation.LOOP_NONE
		lib.add_animation(name, a)
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	scene.add_child(ap); ap.owner = scene
	ap.add_animation_library("", lib)
	src.free()
