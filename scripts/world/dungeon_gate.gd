class_name DungeonGate
extends RefCounted
## A dungeon's entrance (WorldData.DUNGEONS, docs/DUNGEONS.md): a tall rock outcrop (the island's stylised
## rocks, scaled up) round a dark throat shaped like a rat's maw. Two long yellowed incisors hang from a
## clawed stone lintel, small teeth jut from the sides, mouldy mine props hold it up, two torches burn at the
## door, a sickly green vortex turns deep inside and rot-mist spills out over the threshold. Solid: the hero
## gets in only through the mouth. A baked footpath (PrologueGen._area_paths) leads to the door.
## build() returns the hub-local spot in front of the vortex: HubWorld opens the dungeon panel there.

const MOUTH_W := 5.0      # opening width (m)
const MOUTH_H := 4.6      # opening height
const DEPTH := 7.5        # how far the throat runs back before the dark back wall
const VORTEX_Z := -4.6    # the vortex, local z (the mouth is at z = 0, the outside is +z)
const ROCK := "res://assets/models/quaternius/nature/Rock_Medium_%d.gltf"


static func build(region: Node3D, vid: String, d: Dictionary) -> Vector3:
	var vc := AreaDress.village_centre(vid)
	var at := vc + Vector2(float(d["at"][0]), float(d["at"][1]))
	var fw := (vc + Vector2(float(d["face"][0]), float(d["face"][1])) - at).normalized()
	var g := func(p: Vector2) -> Vector3: return region.call("_quest_local", p)
	var root := Node3D.new()
	root.name = "Dungeon_" + String(d["id"])
	region.add_child(root)
	# Seated on the lowest ground under the door so no edge floats (the uphill side is buried in rock).
	root.position = AreaDress._low(g, at, 3.0)
	root.rotation.y = atan2(fw.x, fw.y)   # local +z points out of the mouth, toward `face`
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]))

	var dark := Models.mat(Color(0.035, 0.032, 0.03), 0.0, 1.0)
	var stone := EnvKit.stone_material()
	var timber := AreaDress._rp("timber", 0.7, 0.3, 0.45)
	var ivory := Models.mat(Color(0.56, 0.47, 0.28), 0.0, 0.7)
	var iron := Models.mat(Color(0.09, 0.08, 0.075), 0.0, 0.6)

	_throat(root, dark, rng)
	_outcrop(root, rng)
	_maw(root, stone, ivory, dark, rng)
	_props(root, timber, iron)
	_vortex(root)
	_litter(root, ivory, rng)
	_solids(root, region)
	return region.position + root.transform * Vector3(0, 0, VORTEX_Z + 1.4)


## The dark rock tube behind the mouth: walls, ceiling with hanging stone spikes, back wall, muddy floor.
static func _throat(root: Node3D, dark: Material, rng: RandomNumberGenerator) -> void:
	var hw := MOUTH_W * 0.5
	for sx in [-1.0, 1.0]:
		Models.part(root, Models.box(1.0, MOUTH_H + 1.6, DEPTH + 0.6), dark, Vector3(sx * (hw + 0.5), MOUTH_H * 0.5 - 0.3, -DEPTH * 0.5 + 0.1))
	Models.part(root, Models.box(MOUTH_W + 2.0, 1.0, DEPTH + 0.6), dark, Vector3(0, MOUTH_H + 0.5, -DEPTH * 0.5 + 0.1))
	Models.part(root, Models.box(MOUTH_W + 2.0, MOUTH_H + 1.6, 1.0), dark, Vector3(0, MOUTH_H * 0.5 - 0.3, -DEPTH - 0.3))
	Models.part(root, Models.box(MOUTH_W, 0.4, DEPTH), Models.mat(Color(0.07, 0.065, 0.045), 0.0, 1.0), Vector3(0, -0.17, -DEPTH * 0.5))
	for i in 9:   # stalactites: four-sided tapering spikes
		var cone := Models.cyl(0.0, 0.22 + rng.randf() * 0.14, 0.7 + rng.randf() * 1.0)
		cone.radial_segments = 4
		var x := rng.randf_range(-hw + 0.5, hw - 0.5)
		var z := rng.randf_range(-DEPTH + 1.0, -1.6)
		Models.part(root, cone, dark, Vector3(x, MOUTH_H - cone.height * 0.5 + 0.05, z), Vector3(PI, rng.randf() * TAU, 0))


## The outcrop: big stylised boulders piled round and over the throat (the crown stands ~11 m high).
static func _outcrop(root: Node3D, rng: RandomNumberGenerator) -> void:
	# [rock 1..3, x, y, z, yaw, scale]
	var piles := [
		[1, -6.6, -0.7, -1.4, 0.4, 2.6], [3, 6.5, -0.6, -1.8, 2.2, 2.5],
		[2, 0.3, MOUTH_H + 0.9, -3.4, 1.1, 2.9],
		[3, -3.8, -0.5, -8.6, 3.0, 3.0], [1, 4.2, -0.5, -8.9, 5.1, 3.2], [2, 0.0, 2.2, -10.2, 0.2, 3.4],
		[2, -7.4, 2.6, -5.2, 2.6, 2.0], [1, 7.2, 2.4, -5.6, 4.0, 2.1],
		[2, -4.6, -0.3, 1.5, 1.7, 1.25], [3, 4.8, -0.3, 1.2, 0.9, 1.05],
		[1, -8.8, -0.4, 2.6, 2.9, 0.7], [2, 9.0, -0.3, 1.9, 4.4, 0.6],
		[3, 1.2, MOUTH_H + 5.0, -6.0, 2.5, 2.4],
	]
	for p in piles:
		var r := (load(ROCK % int(p[0])) as PackedScene).instantiate() as Node3D
		r.position = Vector3(float(p[1]), float(p[2]), float(p[3]))
		r.rotation = Vector3(rng.randf_range(-0.08, 0.08), float(p[4]), rng.randf_range(-0.08, 0.08))
		r.scale = Vector3.ONE * float(p[5])
		root.add_child(r)
	# Two crags leaning out of the pile like the ears of a crouching beast: rocks stretched tall.
	for sx in [-1.0, 1.0]:
		var c := (load(ROCK % (2 if sx < 0 else 3)) as PackedScene).instantiate() as Node3D
		c.position = Vector3(sx * 5.2, 3.0, -5.6)
		c.rotation = Vector3(-0.12, 0.7 + sx * 0.4, sx * -0.32)
		c.scale = Vector3(1.5, 4.6, 1.4)
		root.add_child(c)


## The rat's maw: a heavy stone lintel scored by claws, two long incisors hanging from it, smaller teeth
## jutting in from the sides and up from the threshold.
static func _maw(root: Node3D, stone: Material, ivory: Material, dark: Material, rng: RandomNumberGenerator) -> void:
	var hw := MOUTH_W * 0.5
	Models.part(root, Models.box(MOUTH_W + 2.6, 1.1, 1.5), stone, Vector3(0, MOUTH_H + 0.45, 0.25), Vector3(0, 0, 0.03))
	for sx in [-1.0, 1.0]:   # jamb stones under the lintel's ends
		Models.part(root, Models.box(1.1, MOUTH_H, 1.3), stone, Vector3(sx * (hw + 0.55), MOUTH_H * 0.5 - 0.1, 0.25), Vector3(0, 0, sx * 0.04))
	for k in 3:   # claw marks raked across the lintel's face
		Models.part(root, Models.box(1.5, 0.09, 0.05), dark, Vector3(-1.6 + k * 0.32, MOUTH_H + 0.5 + k * 0.08, 1.01), Vector3(0, 0, -0.55))
	for k in 3:
		Models.part(root, Models.box(1.2, 0.08, 0.05), dark, Vector3(1.4 + k * 0.28, MOUTH_H + 0.35 + k * 0.07, 1.01), Vector3(0, 0, 0.6))
	# Incisors: long chisel-edged teeth (four-sided, flattened), stained yellow, a little apart.
	for sx in [-1.0, 1.0]:
		var tooth := Models.cyl(0.36, 0.08, 2.0)
		tooth.radial_segments = 4
		Models.part(root, tooth, ivory, Vector3(sx * 0.42, MOUTH_H - 1.0 + 0.05, 0.55), Vector3(-0.12, PI * 0.25, sx * 0.05), Vector3(1.0, 1.0, 0.45))
	for sx in [-1.0, 1.0]:   # side fangs and lower teeth
		for k in 3:
			var f := Models.cyl(0.0, 0.2 - k * 0.03, 0.8 - k * 0.15)
			f.radial_segments = 4
			Models.part(root, f, ivory, Vector3(sx * (hw - 0.25), 1.0 + k * 1.15, 0.6), Vector3(0, 0, sx * PI * 0.5 + rng.randf_range(-0.2, 0.2)))
		var low := Models.cyl(0.0, 0.24, 0.9)
		low.radial_segments = 4
		Models.part(root, low, ivory, Vector3(sx * (hw - 0.55), 0.35, 0.7), Vector3(0, rng.randf() * TAU, sx * 0.15))


## Mouldy mine props inside the mouth and two torches on posts at the door.
static func _props(root: Node3D, timber: Material, iron: Material) -> void:
	var hw := MOUTH_W * 0.5
	for z in [-1.8, -4.0]:
		for sx in [-1.0, 1.0]:
			Models.part(root, Models.box(0.32, MOUTH_H - 0.1, 0.32), timber, Vector3(sx * (hw - 0.2), (MOUTH_H - 0.1) * 0.5 - 0.05, z), Vector3(0, 0, -sx * 0.05))
		Models.part(root, Models.box(MOUTH_W, 0.34, 0.36), timber, Vector3(0, MOUTH_H - 0.12, z))
	for sx in [-1.0, 1.0]:
		var p := Vector3(sx * (hw + 1.6), 0.0, 2.0)
		Models.part(root, Models.box(0.24, 2.4, 0.24), timber, p + Vector3(0, 1.1, 0), Vector3(0, 0, sx * 0.06))
		Models.part(root, Models.cyl(0.2, 0.12, 0.38), iron, p + Vector3(sx * 0.07, 2.42, 0))
		var fire := Vfx.emitter({"amount": 16, "lifetime": 0.6, "one_shot": false, "vmin": 0.6, "vmax": 1.3,
			"direction": Vector3.UP, "spread": 10.0, "box": Vector3(0.08, 0.05, 0.08), "size": 0.5,
			"shader": "flame_solid", "tall": 1.6, "colors": [Color(1, 0.85, 0.5, 1), Color(1, 0.45, 0.1, 0.9),
			Color(0.6, 0.12, 0.03, 0.5), Color(0.2, 0.05, 0.05, 0)]})
		fire.position = p + Vector3(sx * 0.07, 2.62, 0)
		root.add_child(fire)
		var l := OmniLight3D.new()
		l.position = p + Vector3(0, 2.9, 0.3)
		l.light_color = Color(1.0, 0.55, 0.22)
		l.omni_range = 9.0
		l.light_energy = 1.3
		root.add_child(l)
		_flicker(l, 1.3, 0.25, 0.13 + 0.05 * sx)


## The way in: a dark void with a sickly green vortex turning in it, green light spilling out of the mouth,
## motes drawn into it and rot-mist rolling out over the threshold.
static func _vortex(root: Node3D) -> void:
	var void_q := QuadMesh.new()
	void_q.size = Vector2(4.4, 4.4)
	var vm := StandardMaterial3D.new()
	vm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	vm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	vm.albedo_texture = Vfx.soft_tex()
	vm.albedo_color = Color(0.0, 0.0, 0.0, 0.97)
	Models.part(root, void_q, vm, Vector3(0, 2.2, VORTEX_Z - 0.15)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var vq := QuadMesh.new()
	vq.size = Vector2(3.6, 3.6)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/portal.gdshader")
	m.set_shader_parameter("noise", Vfx.noise_tex())
	m.set_shader_parameter("rim_color", Vector3(0.38, 0.8, 0.08))
	m.set_shader_parameter("core_color", Vector3(0.1, 0.32, 0.04))
	m.set_shader_parameter("intensity", 1.05)
	m.set_shader_parameter("spin", 0.3)
	Models.part(root, vq, m, Vector3(0, 2.2, VORTEX_Z)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var suck := Vfx.emitter({"amount": 40, "lifetime": 1.5, "one_shot": false, "vmin": 0.1, "vmax": 0.5,
		"ring": [2.2, 1.4], "radial": -2.6, "size": 0.13, "streak": true, "stretch": 3.0,
		"colors": [Color(0.5, 1.0, 0.3, 0), Color(0.55, 1.0, 0.3, 0.9), Color(0.4, 0.15, 0.6, 0.6), Color(0.1, 0.0, 0.2, 0)]})
	suck.position = Vector3(0, 2.2, VORTEX_Z + 0.1)
	suck.rotation.x = PI / 2.0
	root.add_child(suck)
	var mist := Vfx.emitter({"amount": 16, "lifetime": 3.6, "one_shot": false, "vmin": 0.5, "vmax": 1.0,
		"direction": Vector3(0, 0.05, 1), "spread": 30.0, "box": Vector3(MOUTH_W * 0.35, 0.1, 0.6), "size": 3.0,
		"shader": "smoke", "grow": true, "colors": [Color(0.22, 0.32, 0.1, 0), Color(0.2, 0.32, 0.08, 0.55),
		Color(0.08, 0.1, 0.04, 0)]})
	mist.position = Vector3(0, 0.25, -2.2)
	root.add_child(mist)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0, 2.0, VORTEX_Z + 1.6)
	glow.light_color = Color(0.45, 0.95, 0.3)
	glow.omni_range = 11.0
	glow.light_energy = 2.2
	root.add_child(glow)
	_flicker(glow, 2.2, 0.35, 0.7)


## Gnawed bones and a few loose stones on the trodden ground before the door.
static func _litter(root: Node3D, ivory: Material, rng: RandomNumberGenerator) -> void:
	for i in 12:
		var bone := Models.cyl(0.035, 0.045, rng.randf_range(0.3, 0.7))
		bone.radial_segments = 5
		var p := Vector3(rng.randf_range(-3.5, 3.5), 0.05, rng.randf_range(-1.0, 3.5))
		Models.part(root, bone, ivory, p, Vector3(PI * 0.5, rng.randf() * TAU, 0))
	for i in 5:
		var r := (load(ROCK % (1 + i % 3)) as PackedScene).instantiate() as Node3D
		r.position = Vector3(rng.randf_range(-6.0, 6.0) + (3.0 if i % 2 == 0 else -3.0), -0.1, rng.randf_range(2.5, 5.0))
		r.rotation.y = rng.randf() * TAU
		r.scale = Vector3.ONE * rng.randf_range(0.12, 0.22)
		root.add_child(r)


## The outcrop and the props block the hero; only the mouth is open.
static func _solids(root: Node3D, region: Node3D) -> void:
	var hw := MOUTH_W * 0.5
	var t := root.transform
	var lines := [
		[Vector3(-hw - 0.6, 0, 1.0), Vector3(-hw - 0.6, 0, -DEPTH), 0.6],
		[Vector3(hw + 0.6, 0, 1.0), Vector3(hw + 0.6, 0, -DEPTH), 0.6],
		[Vector3(-hw, 0, -DEPTH + 0.3), Vector3(hw, 0, -DEPTH + 0.3), 0.6],
		[Vector3(-hw, 0, VORTEX_Z - 0.3), Vector3(hw, 0, VORTEX_Z - 0.3), 0.4],   # (the vortex's face)
		[Vector3(-6.0, 0, 0.5), Vector3(-8.0, 0, -5.0), 2.8],
		[Vector3(6.0, 0, 0.5), Vector3(8.0, 0, -5.0), 2.8],
		[Vector3(-4.0, 0, -8.5), Vector3(4.0, 0, -9.0), 3.2],
		[Vector3(-4.6, 0, 1.5), Vector3(-4.6, 0, 1.5), 1.5],
		[Vector3(4.8, 0, 1.2), Vector3(4.8, 0, 1.2), 1.3],
		[Vector3(-hw - 1.6, 0, 2.0), Vector3(-hw - 1.6, 0, 2.0), 0.25],
		[Vector3(hw + 1.6, 0, 2.0), Vector3(hw + 1.6, 0, 2.0), 0.25],
	]
	for l in lines:
		region.call("_block_line", t * (l[0] as Vector3), t * (l[1] as Vector3), float(l[2]))


## A light that breathes: energy base ± amp, looping.
static func _flicker(l: OmniLight3D, base: float, amp: float, period: float) -> void:
	var tw := l.create_tween().set_loops()
	tw.tween_property(l, "light_energy", base + amp, period * 1.7).set_trans(Tween.TRANS_SINE)
	tw.tween_property(l, "light_energy", base - amp, period * 2.3).set_trans(Tween.TRANS_SINE)
