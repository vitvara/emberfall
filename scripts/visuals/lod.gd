class_name Lod
extends RefCounted
## Distance detail and fading for things the renderer would otherwise pop in and out.
##
## Models built from many small parts (the dragons' and raiders' rigs: each part is its own draw call)
## fade out with distance, and their small parts (teeth, spikes, eyes, claws) fade out much sooner and
## cast no shadows. Scattered scenery fades in and out at the edge of its range instead of appearing.

const FADE := 10.0   # metres either side of a range's edge over which things fade (Forward+ only)


## Fade g out past `end` (and in past `begin`, if > 0) instead of popping.
static func fade(g: GeometryInstance3D, end: float, begin := 0.0, margin := FADE) -> void:
	g.visibility_range_end = end
	g.visibility_range_end_margin = margin if end > 0.0 else 0.0
	g.visibility_range_begin = begin
	g.visibility_range_begin_margin = margin if begin > 0.0 else 0.0
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


## A part-built model (root at the unit): every mesh part fades out past `far`; parts smaller than
## `small` metres fade out past `near` and cast no shadow. shadows=false: no part casts one (models
## with a blob shadow, e.g. the flying whelps).
static func parts(root: Node3D, far := 95.0, near := 28.0, small := 0.35, shadows := true) -> void:
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.visibility_range_end > 0.0:
			continue
		var size := (_to_root(mi, root).basis * mi.get_aabb().size).abs()
		# (an ImmediateMesh, e.g. a wing membrane, is rebuilt every frame: its size isn't known yet)
		var tiny := not mi.mesh is ImmediateMesh and maxf(size.x, maxf(size.y, size.z)) < small
		fade(mi, near if tiny else far)
		if tiny or not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _to_root(n: Node3D, root: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != root:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return root.transform * t
