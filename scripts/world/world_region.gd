class_name WorldRegion
extends Node3D
## A piece of the open world (a child of HubWorld at its centre): its own scenery in local coordinates,
## its monsters living in the hub world. Shared by the hand-made farm (FarmRegion) and the generated
## zones (ZoneRegion): placement helpers, nature scatter with LODs, fires, prebuilt buildings, and
## monster groups that pull together, leave corpses and (optionally) respawn.

const NAT := "res://assets/models/quaternius/nature/"   # Stylized Nature MegaKit (git-ignored, CC0)
const BLD := "res://assets/models/quaternius/buildings/"   # village buildings (git-ignored)

## Monster kinds: model, stats, brain settings
const ZEALOT_LOOKS := [
	{"race": "Orc_Male", "outfit": "Ranger", "opts": {"hood": true, "pauldron": false, "tint": Color(0.55, 0.12, 0.1),
		"skin_tint": Color(0.62, 0.85, 0.42)}},
	{"race": "Orc_Female", "outfit": "Peasant", "opts": {"tint": Color(0.6, 0.2, 0.14),
		"skin_tint": Color(0.62, 0.85, 0.42)}},
	{"race": "Orc_Male", "outfit": "Peasant", "opts": {"tint": Color(0.45, 0.16, 0.12),
		"skin_tint": Color(0.62, 0.85, 0.42)}},
]
const LEADER_LOOK := {"race": "Orc_Male", "outfit": "Ranger", "opts": {"pauldron": true, "tint": Color(0.3, 0.08, 0.07),
	"skin_tint": Color(0.62, 0.85, 0.42)}}
const ZEALOT := {"hp": 2400.0, "armor": 500.0, "damage": 75.0, "interval": 2.0, "speed": 5.2}
const WHELP := {"hp": 1700.0, "armor": 300.0, "damage": 60.0, "interval": 1.4, "speed": 6.0}
const LEADER := {"hp": 8000.0, "armor": 800.0, "damage": 125.0, "interval": 2.2, "speed": 5.0, "nova": 9.0, "nova_dmg": 320.0}
const RESPAWN_TIME := 75.0     # cleared monsters come back after this long, once no hero is near

static var _nat_meshes := {}          # nature model -> [mesh, transform inside its scene]

var world: HubWorld
var zone_name := ""
var zone_sub := ""
var daylight := 0.0                   # 0 = the Outpost's ash night, 1 = clear day (blended along the road)
var respawns := false                 # monsters come back after RESPAWN_TIME
var fires_out := false
var mobs: Array = []                  # every hostile Unit spawned here
var _fires: Array = []                # [{fx: [emitters], light, base}]
var _glow_mats: Array = []
var _corpses: Array = []              # [unit, seconds until removed]
var _dead: Array = []                 # [unit, home, yaw, seconds until it may respawn]
var _t := 0.0
var _day := false                     # the nature kit is installed: sunny daylight scenery
var _rng := RandomNumberGenerator.new()
var _mill_blades: MeshInstance3D

var _wood: StandardMaterial3D
var _wood_dark: StandardMaterial3D
var _soil: StandardMaterial3D
var _grass: StandardMaterial3D
var _straw: StandardMaterial3D
var _char: StandardMaterial3D
var _stone: StandardMaterial3D
var _red: StandardMaterial3D


func _init_materials() -> void:
	_day = ResourceLoader.exists(NAT + "CommonTree_1.gltf")
	_wood = Models.mat(Color(0.36, 0.23, 0.13), 0.0, 0.95)
	_wood_dark = Models.mat(Color(0.2, 0.13, 0.08), 0.0, 1.0)
	_char = Models.mat(Color(0.07, 0.06, 0.055), 0.0, 1.0)
	_stone = Models.mat(Color(0.38, 0.36, 0.34), 0.0, 0.9)
	_red = Models.mat(Color(0.48, 0.13, 0.09), 0.0, 0.95)
	_grass = Models.mat(Color(0.3, 0.45, 0.14) if _day else Color(0.17, 0.19, 0.09), 0.0, 1.0)
	_straw = Models.mat(Color(0.8, 0.64, 0.32) if _day else Color(0.56, 0.45, 0.24), 0.0, 1.0)
	_soil = Models.mat(Color(0.3, 0.21, 0.13) if _day else Color(0.2, 0.13, 0.08), 0.0, 1.0)


## Is a (hub-local) point on this region's land? Overridden.
func in_area(_p: Vector3) -> bool:
	return false


## Where a hero who fell here gets back up (hub-local).
func respawn_point() -> Vector3:
	return position


## Per-frame upkeep shared by every region: corpses sink and vanish, fires flicker, the cleared come back.
func _tick_region(d: float) -> void:
	_t += d
	_tick_corpses(d)
	if not fires_out:
		for i in _fires.size():
			var l: OmniLight3D = _fires[i]["light"]
			l.light_energy = float(_fires[i]["base"]) * (1.0 + 0.22 * sin(_t * (5.0 + i * 1.3)) + 0.1 * sin(_t * 11.0 + i))
	if respawns:
		for e in _dead.duplicate():
			e[3] = float(e[3]) - d
			var u: Unit = e[0]
			if float(e[3]) > 0.0 or world.player.position.distance_to(e[1]) < 45.0:
				continue
			_dead.erase(e)
			u.revive(1.0, null)
			u.position = e[1]
			u.rotation.y = float(e[2])
			u.threat.clear()
			u.damage_by.clear()
			u.in_combat = false
			u.visible = true
			u.set_process(true)
			if u.nameplate:
				u.nameplate.modulate = Color(1, 0.4, 0.3)
			if not u in world.units:
				world.units.append(u)


func on_unit_died(u: Unit) -> void:
	if u in mobs:
		_corpses.append([u, 9.0])
		if respawns and u.brain is MobBrain and not u.has_meta("unique"):
			var br := u.brain as MobBrain
			_dead.append([u, br.home, br.home_yaw, RESPAWN_TIME])


## A leader's fire nova: a ring of flame erupts around him after a short warning.
func mob_nova(u: Unit, dmg: float) -> void:
	world.add_hazard(Hazard.circle(u.position, 6.5, 1.8, dmg, "Fire Nova", u))
	if u.model != null and u.model.has_method("play"):
		u.model.play("heavy")   # leaps and slams the ground
	world._say("%s gathers its strength — get away!" % u.unit_name, Color(1, 0.55, 0.2))


# ------------------------------------------------------------------ helpers (local coordinates)

## Raiders are fighting someone (keeps the combat HUD and stances up).
func engaged() -> bool:
	return mobs.any(func(m): return m.alive and m.in_combat)


func _block(x: float, z: float, r: float) -> void:
	world._block(x + position.x, z + position.z, r)


func _block_line(a: Vector3, b: Vector3, r: float) -> void:
	world._block_line(a + position, b + position, r)


func _light(p: Vector3, c: Color, rng: float, energy: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = p
	l.light_color = c
	l.omni_range = rng
	l.light_energy = energy
	add_child(l)
	return l


func _multi(mesh: Mesh, m: Material, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = m
	add_child(mmi)
	return mmi


func _supplies(c: Vector3) -> void:
	world._supplies(c + position)


## A monster noticed the hero: its whole group joins in.
func pull_group(group: int, target: Unit) -> void:
	for m in mobs:
		if m.alive and m.brain is MobBrain and (m.brain as MobBrain).group == group:
			m.add_threat(target, 1.0)
			m.in_combat = true


func _tick_corpses(d: float) -> void:
	for c in _corpses.duplicate():
		c[1] = float(c[1]) - d
		var u: Unit = c[0]
		if float(c[1]) < 1.5:
			u.position.y = lerpf(0.0, -1.2, 1.0 - float(c[1]) / 1.5)   # sink into the ash
		if float(c[1]) <= 0.0:
			_corpses.erase(c)
			# Gone: hidden and out of the world's lists (kept as an object, since the quest counts it)
			world.units.erase(u)
			if world.player.target == u:
				world.player.target = null
			u.visible = false
			u.set_process(false)


func _mob(nm: String, stats: Dictionary, look: Dictionary, p: Vector3, yaw: float, group: int, torch: bool,
		k := 1.0, weapon := "") -> Unit:
	var u := Unit.new()
	u.world = world
	var rig := MobRig.new().build(look, torch, k, weapon, 1.3)
	u.setup_mob(nm, float(stats["hp"]), float(stats["armor"]), 0.5 * k, rig, 2.2 * k, 1.2 * k)
	return _add_mob(u, stats, p, yaw, group)


func _whelp(p: Vector3, yaw: float, group: int) -> Unit:
	var u := Unit.new()
	u.world = world
	u.setup_mob("Ember Whelp", float(WHELP["hp"]), float(WHELP["armor"]), 0.9, Models.make_dragon(0.26), 2.6, 1.7)
	return _add_mob(u, WHELP, p, yaw, group)


func _add_mob(u: Unit, stats: Dictionary, p: Vector3, yaw: float, group: int) -> Unit:
	u.net_id = world._next_id
	world._next_id += 1
	u.position = position + p
	u.rotation.y = yaw
	world.add_child(u)
	world.units.append(u)
	world.by_id[u.net_id] = u
	mobs.append(u)
	var br := MobBrain.new(u, world)
	br.region = self
	br.group = group
	br.damage = float(stats["damage"])
	br.interval = float(stats["interval"])
	br.speed = float(stats["speed"])
	u.brain = br
	return u


## Flame colours: in sunlight the near-white core washes out, so daytime fire burns deeper orange.
func _flame_colors() -> Array:
	if _day:
		return [Color(1, 0.72, 0.22, 1), Color(1, 0.38, 0.06, 0.95), Color(0.6, 0.1, 0.02, 0.5), Color(0.15, 0.05, 0.03, 0)]
	return [Color(1, 0.92, 0.6, 1), Color(1, 0.52, 0.12, 0.95), Color(0.55, 0.12, 0.03, 0.45), Color(0.1, 0.05, 0.05, 0)]


## A nature kit model's mesh (with its in-scene transform), for MultiMesh scattering.
## A lower-resolution copy of a nature model, built from the LOD levels Godot generated on import:
## each surface uses the level closest to `ratio` of its full triangle count.
static var _lite_meshes := {}


static func _nat_lite(nm: String, ratio: float) -> Mesh:
	var key := "%s@%.2f" % [nm, ratio]
	if _lite_meshes.has(key):
		return _lite_meshes[key]
	var full: Mesh = _nat_mesh(nm)[0]
	var out := ArrayMesh.new()
	for si in full.get_surface_count():
		var arrays := full.surface_get_arrays(si)
		var d: Dictionary = RenderingServer.mesh_get_surface(full.get_rid(), si)
		var verts := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var base_tris := (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		var best: PackedByteArray = PackedByteArray()
		var best_err := absf(1.0 - ratio)   # the full mesh's error
		for ld in d.get("lods", []):
			var bytes: PackedByteArray = ld["index_data"]
			var tris := bytes.size() / (2 if verts <= 65535 else 4) / 3
			var err := absf(float(tris) / maxf(base_tris, 1) - ratio)
			if err < best_err:
				best_err = err
				best = bytes
		if not best.is_empty():
			var idx := PackedInt32Array()
			var n := best.size() / (2 if verts <= 65535 else 4)
			idx.resize(n)
			for i in n:
				idx[i] = best.decode_u16(i * 2) if verts <= 65535 else best.decode_u32(i * 4)
			arrays[Mesh.ARRAY_INDEX] = idx
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, full.surface_get_material(si))
	_lite_meshes[key] = out
	return out


static func _nat_mesh(nm: String) -> Array:
	if not _nat_meshes.has(nm):
		var scene: Node = (load(NAT + nm + ".gltf") as PackedScene).instantiate()
		var mi := scene.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var inner := mi.transform
		var n := mi.get_parent()
		while n != null and n != scene:
			if n is Node3D:
				inner = (n as Node3D).transform * inner
			n = n.get_parent()
		_nat_meshes[nm] = [mi.mesh, inner]
		scene.free()
	return _nat_meshes[nm]


## Scatter instances of nature models: entries are [model name, position, yaw, scale].
## Entries are grouped per model into 32 m patches, so the renderer can skip whole patches that are
## off screen or too far (vis_end > 0). far_lod: trees beyond vis_end show as cheap stand-ins.
const CELL := 32.0


const FAR_END := 420.0


## detail: fraction of the model's triangles to draw (its import LODs); shadows come from a much
## coarser copy that only casts shadows.
func _scatter(entries: Array, vis_end := 0.0, shadows := true, far_lod := false, detail := 1.0) -> void:
	var groups := {}
	for e in entries:
		var nm: String = e[0]
		var b := Basis(Vector3.UP, float(e[2])).scaled(Vector3.ONE * float(e[3]))
		var p: Vector3 = e[1]
		if world.terrain != null:
			p.y += WorldTerrain.height(p.x + position.x, p.z + position.z)   # on the hills
		var key := "%s|%d|%d" % [nm, floori(p.x / CELL), floori(p.z / CELL)]
		if not groups.has(key):
			groups[key] = [nm, Vector3((floori(p.x / CELL) + 0.5) * CELL, 0, (floori(p.z / CELL) + 0.5) * CELL), []]
		(groups[key][2] as Array).append(Transform3D(b, p))
	for key in groups:
		var nm: String = groups[key][0]
		var centre: Vector3 = groups[key][1]
		var xforms: Array = groups[key][2]
		var info := _nat_mesh(nm)
		var mesh: Mesh = info[0] if detail >= 0.99 else _nat_lite(nm, detail)
		var mmi := _patch(mesh, info[1], centre, xforms)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if shadows:
			# Shadows from a far coarser copy (shadow-only): the sun redraws casters for every cascade
			var caster := _patch(_nat_lite(nm, 0.06), info[1], centre, xforms)
			caster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			if vis_end > 0.0:
				caster.visibility_range_end = vis_end
		if vis_end > 0.0:
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = 6.0
		if far_lod and vis_end > 0.0:
			var far := _far_tree(nm)
			if far != null:
				var lod := _patch(far, Transform3D(), centre, xforms)
				lod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				lod.visibility_range_begin = vis_end
				lod.visibility_range_begin_margin = 6.0
				lod.visibility_range_end = FAR_END


func _patch(mesh: Mesh, inner: Transform3D, centre: Vector3, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		var xf: Transform3D = xforms[i]
		mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - centre) * inner)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = centre
	add_child(mmi)
	return mmi


static var _far_meshes := {}


## A few-dozen-triangle stand-in for a distant tree: trunk plus a cone (pines) or a rough crown.
static func _far_tree(nm: String) -> Mesh:
	var kind := "pine" if nm.begins_with("Pine") else ("round" if nm.begins_with("Common") or nm.begins_with("Twisted") else
		("dead" if nm.begins_with("Dead") else ""))
	if kind == "":
		return null
	if _far_meshes.has(kind):
		return _far_meshes[kind]
	# Two surfaces with their own materials: a bark trunk and a leafy crown
	var m := ArrayMesh.new()
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.18
	trunk.bottom_radius = 0.3
	trunk.height = 3.2
	trunk.radial_segments = 5
	trunk.rings = 1
	var crown: PrimitiveMesh
	var crown_y := 4.9
	if kind == "dead":
		trunk.height = 7.0
		trunk.top_radius = 0.05
		var br := CylinderMesh.new()
		br.top_radius = 0.03
		br.bottom_radius = 0.15
		br.height = 3.0
		br.radial_segments = 4
		br.rings = 1
		crown = br
		crown_y = 4.5
	elif kind == "pine":
		var c := CylinderMesh.new()
		c.top_radius = 0.0
		c.bottom_radius = 2.2
		c.height = 5.6
		c.radial_segments = 7
		c.rings = 1
		crown = c
		crown_y = 4.4
	else:
		var sp := SphereMesh.new()
		sp.radius = 2.1
		sp.height = 3.6
		sp.radial_segments = 7
		sp.rings = 4
		crown = sp
	var bark := Color(0.32, 0.29, 0.27) if kind == "dead" else Color(0.42, 0.29, 0.18)
	var leaf: Color = {"pine": Color(0.24, 0.42, 0.15), "round": Color(0.34, 0.52, 0.18), "dead": bark}[kind]
	for part in [[trunk, trunk.height * 0.5, bark], [crown, crown_y, leaf]]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.append_from(part[0], 0, Transform3D(Basis(), Vector3(0, float(part[1]), 0)))
		var mat := StandardMaterial3D.new()
		mat.albedo_color = part[2]
		mat.roughness = 1.0
		st.commit(m)
		m.surface_set_material(m.get_surface_count() - 1, mat)
	_far_meshes[kind] = m
	return m


func _fire(p: Vector3, extent: Vector3, light_e := 2.2, light_r := 11.0) -> void:
	var area := extent.x * extent.z
	var flames := Vfx.emitter({"amount": int(clampf(14 + area * 10.0, 14, 60)), "lifetime": 0.85, "one_shot": false,
		"vmin": 0.8, "vmax": 2.2, "direction": Vector3.UP, "spread": 12.0, "box": extent, "size": 1.0 + extent.y * 0.6,
		"shader": "flame_solid", "colors": _flame_colors()})
	flames.position = p
	add_child(flames)
	var smoke := Vfx.emitter({"amount": 12, "lifetime": 5.0, "one_shot": false, "vmin": 1.4, "vmax": 2.4,
		"direction": Vector3.UP, "spread": 10.0, "sphere": maxf(extent.x, extent.z) * 0.6, "size": 3.0, "shader": "smoke",
		"grow": true, "gravity": Vector3(0.7, 0.3, 0.2), "colors": [Color(0.16, 0.13, 0.12, 0), Color(0.12, 0.1, 0.1, 0.6),
			Color(0.08, 0.07, 0.07, 0)]})
	smoke.position = p + Vector3(0, 2.5, 0)
	add_child(smoke)
	var l := _light(p + Vector3(0, 1.4, 0), Color(1.0, 0.48, 0.14), light_r, light_e)
	_fires.append({"fx": [flames], "light": l, "base": light_e})


## Place a prebuilt building (its door faces +Z before `yaw`) and block its footprint. Returns its size.
func _building(nm: String, p: Vector3, yaw: float, k: float) -> Vector3:
	var b: Node3D = (load(BLD + nm + ".fbx") as PackedScene).instantiate()
	b.scale = Vector3.ONE * k
	b.rotation.y = yaw
	b.position = p
	add_child(b)
	var box := AABB()
	var first := true
	for mi in b.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var a := (b.global_transform.affine_inverse() * m.global_transform) * m.get_aabb()
		box = a if first else box.merge(a)
		first = false
		if m.name.ends_with("_Blades"):
			_mill_blades = m
	var size := box.size * k
	# Footprint (local x/z) as a capsule along its longer side, turned with the building
	var c := Vector3((box.position.x + box.size.x * 0.5) * k, 0, (box.position.z + box.size.z * 0.5) * k).rotated(Vector3.UP, yaw)
	var long_x := size.x >= size.z
	var half := (maxf(size.x, size.z) - minf(size.x, size.z)) * 0.5
	var axis := (Vector3.RIGHT if long_x else Vector3.BACK).rotated(Vector3.UP, yaw)
	_block_line(p + c - axis * half, p + c + axis * half, minf(size.x, size.z) * 0.5 * 0.9)
	return size
