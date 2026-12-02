class_name Shutdown
extends RefCounted
## Quitting cleanly. Many scripts keep caches of meshes, materials, textures and shaders in `static var`s;
## those live on the script itself, which Godot frees only after the rendering server is gone, so every quit
## printed leaks ("shaders never freed", "RID allocations leaked", "resources still in use"). Before the
## scene tree goes away, clear_caches() empties every such cache: each loaded script's static vars (read off
## its source: GDScript doesn't list them), dictionaries and arrays cleared, objects let go.

const ROOT := "res://scripts"


static func clear_caches() -> void:
	Cursors.release()
	var re := RegEx.new()
	re.compile("(?m)^static var (\\w+)")
	for path in _scripts(ROOT):
		if not ResourceLoader.has_cached(path):
			continue                         # (never loaded: nothing cached)
		var s := load(path) as GDScript
		var src := FileAccess.get_file_as_string(path)
		if s == null or src == "":
			continue
		for m in re.search_all(src):
			var nm := m.get_string(1)
			var v = s.get(nm)
			if v is Dictionary:
				(v as Dictionary).clear()
			elif v is Array:
				(v as Array).clear()
			elif typeof(v) == TYPE_OBJECT:   # (also a freed one: "is" would error on it)
				s.set(nm, null)


static func _scripts(dir: String) -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out.append_array(_scripts(dir + "/" + sub))
	return out
