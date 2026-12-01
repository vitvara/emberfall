@tool
extends EditorScenePostImport
# Godot ignores COLOR_0 on the first surface of a mesh; force vertex colour as albedo on all monster materials.
func _post_import(scene: Node) -> Object:
	for mi in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m is BaseMaterial3D:
				m.vertex_color_use_as_albedo = true
				m.vertex_color_is_srgb = false
	return scene
