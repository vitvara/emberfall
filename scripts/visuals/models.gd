class_name Models
extends RefCounted
## Low-poly models built from primitive meshes — no asset files needed.
## Every model faces -Z (Godot's forward).

static var _outlines := {}


## Stylized material: toon (banded) lighting with a soft rim light.
static func mat(c: Color, emission := 0.0, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	m.specular_mode = BaseMaterial3D.SPECULAR_TOON
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.6
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = emission
	return m


static func part(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3,
		rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


static func box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


static func capsule(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = h
	c.radial_segments = 12
	c.rings = 4
	return c


static func sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


static func cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 10
	return c


static func outline_mat(width: float) -> StandardMaterial3D:
	var key := int(width * 1000)
	if _outlines.has(key):
		return _outlines[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.06, 0.03, 0.03)
	m.cull_mode = BaseMaterial3D.CULL_FRONT
	m.grow = true
	m.grow_amount = width
	_outlines[key] = m
	return m


## Adds a dark ink outline (inverted hull) to every solid, non-glowing mesh under `root`.
static func apply_outline(root: Node, width: float) -> void:
	for child in root.get_children():
		apply_outline(child, width)
	if root is MeshInstance3D:
		var mi := root as MeshInstance3D
		var sm := mi.material_override as ShaderMaterial
		if sm != null:
			# custom shaded surfaces opt in (e.g. the dragon's skin)
			if sm.get_meta("outline", false) and sm.next_pass == null and not (mi.mesh is BoxMesh or mi.mesh is ArrayMesh):
				sm.next_pass = outline_mat(width)
			return
		var m := mi.material_override as StandardMaterial3D
		if m == null or m.emission_enabled or m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
				or m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or m.next_pass != null:
			return
		if mi.mesh is BoxMesh or mi.mesh is ArrayMesh:
			return  # split normals leave gaps; boxes read fine without
		m.next_pass = outline_mat(width)


## Soft dark circle under a character so it reads clearly from above.
static func blob_shadow(radius: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(radius * 2.0, radius * 2.0)
	mi.mesh = pm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0, 0, 0, 0.45)
	m.albedo_texture = Vfx.soft_tex()
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.y = 0.03
	return mi


## dressed: outfit pieces worn from the bag ({chest, legs}, see Wardrobe.look()); look: the hero's race and
## body ({race, sex}, see Races; {} = the class's own look).
static func make_hero(class_id: String, c: Color, dressed := {}, look := {}) -> Node3D:
	return HeroRig.new().build(class_id, c, dressed, look)


## Fire dragon. scale_factor 1.0 = raid boss, ~0.26 = whelp.
static func make_dragon(scale_factor := 1.0) -> Node3D:
	return DragonRig.new().build(scale_factor, scale_factor < 0.5)


## A quest monster by WorldData.MONSTERS "model" id: M1 rat, M1Q the Rat Queen (own glb, bloated + crown; elite x2 on the rat scale = 2x a rat), M2 the crow, M3 the boar, M4 the grey wolf; no model yet for the rest,
## so those keep the whelp stand-in (big: the larger one).
const RAT_K := 0.85   # the glb rat is 0.65 m high; as a giant rat it stands ~0.55 m
const CROW_K := 2.4   # the glb crow is 0.52 m beak to tail, 1.06 m wingspan, 0.28 m tall: x2.4 (user, 2026-12-02: x1.2 was too small to see in the air): 2.5 m wingspan
const WOLF_K := 1.0   # the glb wolf is 0.85 m at the shoulder (0.98 m ears up), 1.83 m nose to tail tip: about hip-high on the 1.8 m hero
const BOAR_K := 1.0   # the glb boar is 1.1 m at the mane (0.95 at the hump): about hip-high on the 1.8 m hero, 2x a rat in height


static func make_monster(model_id: String, scale_factor := 1.0, big := false) -> Node3D:
	if model_id == "M1":
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/rat/rat.glb", scale_factor * RAT_K, 0.5)   # (a giant rat: knee-to-thigh on the hero, elite x2 = waist)
	if model_id == "M1S":   # the rat shaman (MB6d): a lean rat with bone antlers and violet feathers
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/rat_shaman/rat_shaman.glb", scale_factor * RAT_K, 0.5)
	if model_id == "M1K":   # the Rat King (DG8, look a): the rat hulking, a squirming knot of small rats on his tail and back (bones knot_N)
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/rat_king/rat_king.glb", scale_factor * RAT_K, 0.5)
	if model_id == "M1Q":
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/rat_queen/rat_queen.glb", scale_factor * RAT_K, 0.5)   # (clips incl. "lash": CreatureRig mixes it in)
	if model_id == "M2":   # crow (art/models/bird.py): clips idle / fly / glide / peck / die; flight height is the flying code's (A2 S)
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/crow/crow.glb", scale_factor * CROW_K, 0.3)
	if model_id == "M3":   # boar (wild): clips idle / run / bite (= tusk gore) / die
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/boar/boar.glb", scale_factor * BOAR_K, 0.75)
	if model_id == "M3P":   # pumpkin boar (A1.6a): the same boar rig and clips, rust-orange palette
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/pumpkin_boar/pumpkin_boar.glb", scale_factor * BOAR_K, 0.75)
	if model_id == "M4":   # grey wolf (A1.8, art/models/wolf_body.py): clips idle / run / bite / die + howl (exported, not played yet)
		return CreatureRig.new().build("res://assets/models/quaternius/monsters/wolf/wolf.glb", scale_factor * WOLF_K, 0.7)
	return make_dragon(0.36 if big else 0.26)


static func make_target_ring() -> MeshInstance3D:
	var t := TorusMesh.new()
	t.inner_radius = 0.9
	t.outer_radius = 1.0
	t.rings = 32
	t.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = t
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1, 0.9, 0.3)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(1, 0.05, 1)
	return mi
