class_name DungeonGate
extends RefCounted
## A dungeon's entrance (WorldData.DUNGEONS, docs/DUNGEONS.md): a tall rock outcrop (the island's stylised
## rocks, scaled up) round a dark throat shaped like a rat's maw. A carved stone gate (plinths, rune
## panels, a lintel with a rat-skull keystone) frames it, short sharp stone fangs hang from the lintel, mouldy mine props hold it up, two torches burn at the
## door, a curtain of green energy fills the doorway and rot-mist spills out over the threshold. Solid: the hero
## gets in only through the mouth. A baked footpath (PrologueGen._area_paths) leads to the door.
## build() returns the hub-local spot at the curtain: HubWorld opens the dungeon panel there.

const MOUTH_W := 5.0      # opening width (m)
const MOUTH_H := 4.6      # opening height
const DEPTH := 7.5        # how far the throat runs back before the dark back wall
const PORTAL_Z := -0.9    # the energy curtain, local z (the mouth is at z = 0, the outside is +z)
const ROCK := "res://assets/models/quaternius/nature/Rock_Medium_%d.gltf"
const ROCK_C := [Vector3(-0.11, 0, 0.35), Vector3(-0.19, 0, 0.08), Vector3(-0.11, 0, 0.85)]   # footprint centres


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
	AreaDress._region = region             # (AreaDress._gy: the ground in root's local space)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(d["id"]))

	var dark := Models.mat(Color(0.035, 0.032, 0.03), 0.0, 1.0)
	var stone := AreaDress._rp("rock", 0.78, 0.25, 0.42, Color(0.1, 0.16, 0.08), 0.42)
	var timber := AreaDress._rp("timber", 0.7, 0.3, 0.45)
	var ivory := Models.mat(Color(0.56, 0.47, 0.28), 0.0, 0.7)
	var iron := Models.mat(Color(0.09, 0.08, 0.075), 0.0, 0.6)

	_throat(root, dark, stone, rng)
	_outcrop(root, region, rng)
	_maw(root, stone, ivory, dark, rng)
	_vary(root, stone, rng)
	_props(root, timber, iron)
	_vortex(root)
	_litter(root, ivory, rng)
	_solids(root, region)
	return region.position + root.transform * Vector3(0, 0, PORTAL_Z + 0.6)


## The dark rock tube behind the mouth: walls, ceiling with hanging stone spikes, back wall, muddy floor.
static func _throat(root: Node3D, dark: Material, stone: Material, rng: RandomNumberGenerator) -> void:
	var hw := MOUTH_W * 0.5
	for sx in [-1.0, 1.0]:
		Models.part(root, Models.box(1.0, MOUTH_H + 1.6, DEPTH + 0.6), stone, Vector3(sx * (hw + 0.5), MOUTH_H * 0.5 - 0.3, -DEPTH * 0.5 + 0.1))
	Models.part(root, Models.box(MOUTH_W + 2.0, 1.0, DEPTH + 0.6), stone, Vector3(0, MOUTH_H + 0.5, -DEPTH * 0.5 + 0.1))
	Models.part(root, Models.box(MOUTH_W + 2.0, MOUTH_H + 1.6, 1.0), dark, Vector3(0, MOUTH_H * 0.5 - 0.3, -DEPTH - 0.3))
	Models.part(root, Models.box(MOUTH_W, 0.4, DEPTH), Models.mat(Color(0.07, 0.065, 0.045), 0.0, 1.0), Vector3(0, -0.17, -DEPTH * 0.5))
	for i in 9:   # stalactites: four-sided tapering spikes
		var cone := Models.cyl(0.0, 0.22 + rng.randf() * 0.14, 0.7 + rng.randf() * 1.0)
		cone.radial_segments = 4
		var x := rng.randf_range(-hw + 0.5, hw - 0.5)
		var z := rng.randf_range(-DEPTH + 1.0, -1.6)
		Models.part(root, cone, dark, Vector3(x, MOUTH_H - cone.height * 0.5 + 0.05, z), Vector3(PI, rng.randf() * TAU, 0))


## The outcrop: big stylised boulders piled round and over the throat (the crown stands ~11 m high).
static func _outcrop(root: Node3D, region: Node3D, rng: RandomNumberGenerator) -> void:
	# [rock 1..3, x, y, z, yaw, scale]
	var piles := [
		[1, -6.6, -0.7, -1.4, 0.4, 2.6], [3, 6.5, -0.6, -1.8, 2.2, 2.5],
		[2, 0.3, MOUTH_H + 0.9, -3.4, 1.1, 2.9],
		[3, -3.8, -0.5, -8.6, 3.0, 3.0], [1, 4.2, -0.5, -8.9, 5.1, 3.2], [2, 0.0, 2.2, -10.2, 0.2, 3.4],
		[2, -7.6, -0.4, -5.4, 2.6, 2.6], [1, 7.5, -0.4, -5.8, 4.0, 2.7],
		[2, -4.6, -0.3, 1.5, 1.7, 1.25], [3, 4.8, -0.3, 1.2, 0.9, 1.05],
		[1, -8.8, -0.4, 2.6, 2.9, 0.7], [2, 9.0, -0.3, 1.9, 4.4, 0.6],
		[3, 1.2, MOUTH_H + 5.0, -6.0, 2.5, 2.4],
	]
	for p in piles:
		var r := (load(ROCK % int(p[0])) as PackedScene).instantiate() as Node3D
		var k := float(p[5])
		var y := float(p[2])
		var x := float(p[1])
		var z := float(p[3])
		var on_ground := y < 1.0
		if on_ground:   # seated on the lowest ground under its footprint and sunk a little: no gap under any edge
			y = _ground_low(root, x, z, 1.3 * k) + y - 0.12 * k
		else:           # resting on the pile: drops with it where the ground falls away
			y += minf(0.0, _ground_low(root, x, z, 1.3 * k))
		r.position = Vector3(x, y, z)
		r.rotation = Vector3(rng.randf_range(-0.08, 0.08), float(p[4]), rng.randf_range(-0.08, 0.08))
		r.scale = Vector3.ONE * k
		root.add_child(r)
		if on_ground:   # solid: a disc over its footprint (Rock_Medium is ~3.2 x 3.0 m at scale 1)
			var c: Vector3 = root.transform * (Vector3(x, 0, z) + Basis(Vector3.UP, float(p[4])) * (ROCK_C[int(p[0]) - 1] * k))
			region.call("_block_line", c, c, 1.3 * k)
	# Two crags leaning out of the pile like the ears of a crouching beast: rocks stretched tall.
	for sx in [-1.0, 1.0]:
		var c := (load(ROCK % (2 if sx < 0 else 3)) as PackedScene).instantiate() as Node3D
		c.position = Vector3(sx * 5.4, _ground_low(root, sx * 5.4, -5.8, 2.5) - 0.6, -5.8)   # (rooted in the ground)
		c.rotation = Vector3(-0.12, 0.7 + sx * 0.4, sx * -0.32)
		c.scale = Vector3(1.5, 5.6, 1.4)
		root.add_child(c)


## The gate: carved masonry round the mouth. Each pillar stands on a stepped plinth: three dressed blocks
## (a sunken panel with a green-lit rune carved into the middle one), a moulded capital. Over them a three-tier
## lintel: architrave, a frieze with a row of square bosses, an overhanging cornice, and a carved rat skull as
## the keystone (eye sockets glowing). Worn stone steps lead up to the threshold.
static func _maw(root: Node3D, stone: Material, ivory: Material, dark: Material, rng: RandomNumberGenerator) -> void:
	var hw := MOUTH_W * 0.5
	var rune := Models.mat(Color(0.45, 1.0, 0.3), 1.8)
	var px := hw + 0.72   # pillar centre x
	for sx in [-1.0, 1.0]:
		var x: float = sx * px
		Models.part(root, Models.box(2.0, 1.7, 2.0), stone, Vector3(x, -0.35, 0.25))         # plinth, its footing deep in the ground
		Models.part(root, Models.box(1.75, 0.22, 1.75), stone, Vector3(x, 0.6, 0.25))
		var y := 0.71
		for k in 3:   # dressed blocks, each a touch different
			var h := [1.15, 1.25, 1.2][k] as float
			var w := 1.36 + rng.randf_range(-0.05, 0.05)
			Models.part(root, Models.box(w, h - 0.03, 1.42), stone, Vector3(x, y + h * 0.5, 0.25), Vector3(0, rng.randf_range(-0.025, 0.025), 0))
			Models.part(root, Models.box(w + 0.06, 0.04, 1.46), dark, Vector3(x, y + h - 0.01, 0.25))   # the joint line
			if k == 1:   # sunken panel with a carved rune: a stem, two chevrons, a cross-bar
				var fz := 0.25 + 0.71
				Models.part(root, Models.box(0.86, 0.92, 0.06), dark, Vector3(x, y + h * 0.5, fz))
				Models.part(root, Models.box(0.98, 0.08, 0.1), stone, Vector3(x, y + h * 0.5 + 0.5, fz))
				Models.part(root, Models.box(0.98, 0.08, 0.1), stone, Vector3(x, y + h * 0.5 - 0.5, fz))
				Models.part(root, Models.box(0.07, 0.7, 0.04), rune, Vector3(x, y + h * 0.5, fz + 0.02))
				for c in 2:
					for cs in [-1.0, 1.0]:
						Models.part(root, Models.box(0.26, 0.06, 0.04), rune, Vector3(x + cs * 0.11, y + h * 0.5 + 0.12 - c * 0.24, fz + 0.02), Vector3(0, 0, cs * 0.6))
				Models.part(root, Models.box(0.3, 0.05, 0.04), rune, Vector3(x, y + h * 0.5 - 0.3, fz + 0.02))
			y += h
		# capital: a moulding in two steps
		Models.part(root, Models.box(1.6, 0.18, 1.62), stone, Vector3(x, y + 0.09, 0.25))
		Models.part(root, Models.box(1.82, 0.22, 1.82), stone, Vector3(x, y + 0.29, 0.25))
	# Lintel: architrave, frieze, cornice
	var top := MOUTH_H + 0.2
	Models.part(root, Models.box(2.0 * px + 1.8, 0.62, 1.55), stone, Vector3(0, top + 0.31, 0.25))
	Models.part(root, Models.box(2.0 * px + 1.9, 0.05, 1.6), dark, Vector3(0, top + 0.63, 0.25))
	Models.part(root, Models.box(2.0 * px + 1.4, 0.78, 1.35), stone, Vector3(0, top + 1.05, 0.2))
	for i in 10:   # square bosses along the frieze (left clear round the skull)
		var bx := -px - 0.35 + i * (2.0 * px + 0.7) / 9.0
		if absf(bx) < 1.0:
			continue
		Models.part(root, Models.box(0.34, 0.34, 0.12), stone, Vector3(bx, top + 1.05, 0.93), Vector3(0, 0, PI * 0.25))
	Models.part(root, Models.box(2.0 * px + 2.4, 0.3, 1.85), stone, Vector3(0, top + 1.6, 0.27))
	Models.part(root, Models.box(2.0 * px + 2.0, 0.16, 1.65), stone, Vector3(0, top + 1.83, 0.22))
	_skull(root, stone, dark, rune, Vector3(0, top + 1.05, 0.95))
	# Steps up to the threshold, worn and uneven
	Models.part(root, Models.box(MOUTH_W + 1.2, 1.2, 1.2), stone, Vector3(0, -0.45, 1.1), Vector3(0, 0.02, 0))
	var s2 := _ground_low(root, 0.0, 2.1, 2.0)   # (the lower step follows the ground in front)
	Models.part(root, Models.box(MOUTH_W + 2.2, 1.2, 1.0), stone, Vector3(0, minf(-0.12, s2 + 0.1) - 0.47, 2.1), Vector3(0, -0.03, 0))
	# Fangs: short, sharp stone spikes (four-sided, narrow) cut from the same rock as the lintel, a row
	# hanging from it and a few jutting in from the jambs and up from the threshold.
	for i in 5:
		if i == 2:
			continue   # (the skull's snout and teeth hang there)
		var x := (-1.6 + i * 0.8) + rng.randf_range(-0.12, 0.12)
		var ln := (0.85 if absi(i - 2) == 1 else 0.55) + rng.randf_range(-0.08, 0.1)
		var f := Models.cyl(0.0, 0.11, ln)
		f.radial_segments = 4
		Models.part(root, f, stone, Vector3(x, MOUTH_H + 0.22 - ln * 0.5, 0.6), Vector3(PI + rng.randf_range(-0.1, 0.1), rng.randf() * TAU, 0))
	for sx in [-1.0, 1.0]:
		for k in 2:
			var f := Models.cyl(0.0, 0.09, 0.45 - k * 0.1)
			f.radial_segments = 4
			Models.part(root, f, stone, Vector3(sx * (hw - 0.15), 1.6 + k * 1.4, 0.6), Vector3(0, 0, sx * PI * 0.5 + rng.randf_range(-0.2, 0.2)))
		var low := Models.cyl(0.0, 0.12, 0.5)
		low.radial_segments = 4
		Models.part(root, low, stone, Vector3(sx * (hw - 0.4), 0.22, 0.7), Vector3(0, rng.randf() * TAU, sx * 0.12))


## The keystone: a rat skull carved in relief. A long tapering snout pointing down, a broad cranium with
## a ridge, deep eye sockets lit green, two chisel teeth, two swept-back ears.
static func _skull(root: Node3D, stone: Material, dark: Material, rune: Material, at: Vector3) -> void:
	var sk := Node3D.new()
	sk.position = at
	root.add_child(sk)
	Models.part(sk, Models.box(1.3, 0.95, 0.5), stone, Vector3(0, 0.25, 0))                     # cranium
	Models.part(sk, Models.box(0.2, 0.9, 0.18), stone, Vector3(0, 0.4, 0.27))                    # crest ridge
	var snout := Models.cyl(0.18, 0.5, 1.1)
	snout.radial_segments = 4
	Models.part(sk, snout, stone, Vector3(0, -0.6, 0.12), Vector3(0, PI * 0.25, 0), Vector3(1.0, 1.0, 0.6))
	for sx in [-1.0, 1.0]:
		Models.part(sk, Models.box(0.3, 0.22, 0.08), dark, Vector3(sx * 0.3, 0.12, 0.26), Vector3(0, 0, sx * 0.35))   # socket
		Models.part(sk, Models.box(0.12, 0.08, 0.05), rune, Vector3(sx * 0.3, 0.12, 0.3), Vector3(0, 0, sx * 0.35))   # the glint
		var ear := Models.cyl(0.0, 0.22, 0.75)
		ear.radial_segments = 4
		Models.part(sk, ear, stone, Vector3(sx * 0.62, 0.78, -0.05), Vector3(0, 0, -sx * 0.5), Vector3(1.0, 1.0, 0.45))
		var tooth := Models.cyl(0.0, 0.07, 0.42)
		tooth.radial_segments = 4
		Models.part(sk, tooth, stone, Vector3(sx * 0.07, -1.28, 0.16), Vector3(PI, 0, 0))


## Mouldy mine props inside the mouth and two torches on posts at the door.
static func _props(root: Node3D, timber: Material, iron: Material) -> void:
	var hw := MOUTH_W * 0.5
	for z in [-1.8, -4.0]:
		for sx in [-1.0, 1.0]:
			Models.part(root, Models.box(0.32, MOUTH_H - 0.1, 0.32), timber, Vector3(sx * (hw - 0.2), (MOUTH_H - 0.1) * 0.5 - 0.05, z), Vector3(0, 0, -sx * 0.05))
		Models.part(root, Models.box(MOUTH_W, 0.34, 0.36), timber, Vector3(0, MOUTH_H - 0.12, z))
	for sx in [-1.0, 1.0]:
		var p := Vector3(sx * (hw + 1.6), 0.0, 2.0)
		p.y = _ground_low(root, p.x, p.z, 0.2) - 0.1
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


## The way in: a curtain of green energy filling the doorway (shaders/dungeon_portal.gdshader): a ragged
## bright border, a see-through smoky core with stars and embers. Sparkles drift off it, green light spills
## out of the mouth and rot-mist rolls out over the threshold.
static func _vortex(root: Node3D) -> void:
	var q := QuadMesh.new()
	q.size = Vector2(MOUTH_W, MOUTH_H)
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/dungeon_portal.gdshader")
	m.set_shader_parameter("noise", Vfx.noise_tex())
	m.set_shader_parameter("aspect", MOUTH_W / MOUTH_H)
	Models.part(root, q, m, Vector3(0, MOUTH_H * 0.5, PORTAL_Z)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sparks := Vfx.emitter({"amount": 36, "lifetime": 2.6, "one_shot": false, "vmin": 0.1, "vmax": 0.45,
		"direction": Vector3(0, 1, 0.4), "spread": 35.0, "box": Vector3(MOUTH_W * 0.42, MOUTH_H * 0.42, 0.15), "size": 0.09,
		"colors": [Color(0.6, 1.0, 0.4, 0), Color(0.7, 1.0, 0.5, 1), Color(0.4, 0.9, 0.25, 0.7), Color(0.2, 0.5, 0.1, 0)]})
	sparks.position = Vector3(0, MOUTH_H * 0.5, PORTAL_Z + 0.2)
	root.add_child(sparks)
	var mist := Vfx.emitter({"amount": 16, "lifetime": 3.6, "one_shot": false, "vmin": 0.5, "vmax": 1.0,
		"direction": Vector3(0, 0.05, 1), "spread": 30.0, "box": Vector3(MOUTH_W * 0.35, 0.1, 0.4), "size": 3.0,
		"shader": "smoke", "grow": true, "colors": [Color(0.22, 0.32, 0.1, 0), Color(0.2, 0.32, 0.08, 0.5),
		Color(0.08, 0.1, 0.04, 0)]})
	mist.position = Vector3(0, 0.25, PORTAL_Z + 0.3)
	root.add_child(mist)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0, 2.3, PORTAL_Z + 1.6)
	glow.light_color = Color(0.45, 0.95, 0.3)
	glow.omni_range = 12.0
	glow.light_energy = 2.6
	root.add_child(glow)
	_flicker(glow, 2.6, 0.4, 0.7)


## Gnawed bones and a few loose stones on the trodden ground before the door.
static func _litter(root: Node3D, ivory: Material, rng: RandomNumberGenerator) -> void:
	for i in 12:
		var bone := Models.cyl(0.035, 0.045, rng.randf_range(0.3, 0.7))
		bone.radial_segments = 5
		var p := Vector3(rng.randf_range(-3.5, 3.5), 0.0, rng.randf_range(2.8, 4.5))
		p.y = AreaDress._gy(root, p.x, p.z) + 0.02
		Models.part(root, bone, ivory, p, Vector3(PI * 0.5, rng.randf() * TAU, 0))
	for i in 5:
		var r := (load(ROCK % (1 + i % 3)) as PackedScene).instantiate() as Node3D
		var k := rng.randf_range(0.12, 0.22)
		var lx := rng.randf_range(-6.0, 6.0) + (3.0 if i % 2 == 0 else -3.0)
		var lz := rng.randf_range(2.5, 5.0)
		r.position = Vector3(lx, _ground_low(root, lx, lz, 1.4 * k) - 0.1 * k, lz)   # (loose stones: low enough to step over)
		r.rotation.y = rng.randf() * TAU
		r.scale = Vector3.ONE * k
		root.add_child(r)


## The outcrop and the props block the hero; only the mouth is open.
static func _solids(root: Node3D, region: Node3D) -> void:
	var hw := MOUTH_W * 0.5
	var t := root.transform
	var lines := [
		[Vector3(-hw - 0.6, 0, 1.0), Vector3(-hw - 0.6, 0, -DEPTH), 0.6],
		[Vector3(hw + 0.6, 0, 1.0), Vector3(hw + 0.6, 0, -DEPTH), 0.6],
		[Vector3(-hw, 0, -DEPTH + 0.3), Vector3(hw, 0, -DEPTH + 0.3), 0.6],
		[Vector3(-hw, 0, PORTAL_Z - 0.4), Vector3(hw, 0, PORTAL_Z - 0.4), 0.4],   # (the hero stops in the curtain)
		[Vector3(-hw - 0.72, 0, 0.25), Vector3(-hw - 0.72, 0, 0.25), 1.0],   # (the gate's pillars)
		[Vector3(hw + 0.72, 0, 0.25), Vector3(hw + 0.72, 0, 0.25), 1.0],
		[Vector3(-hw - 1.0, 0, -1.0), Vector3(-hw - 1.0, 0, -DEPTH), 1.0],    # (the throat's rock sides)
		[Vector3(hw + 1.0, 0, -1.0), Vector3(hw + 1.0, 0, -DEPTH), 1.0],
		[Vector3(-hw - 1.6, 0, 2.0), Vector3(-hw - 1.6, 0, 2.0), 0.25],
		[Vector3(hw + 1.6, 0, 2.0), Vector3(hw + 1.6, 0, 2.0), 0.25],
	]
	for l in lines:
		region.call("_block_line", t * (l[0] as Vector3), t * (l[1] as Vector3), float(l[2]))


## Every piece in `m` gets its own texture offset and a slightly different shade (area_ramp's instance
## uniforms), so equal blocks don't repeat one pattern.
static func _vary(n: Node, m: Material, rng: RandomNumberGenerator) -> void:
	for c in n.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).material_override == m:
			var mi := c as MeshInstance3D
			mi.set_instance_shader_parameter("uv_shift", Vector3(rng.randf() * 20.0, rng.randf() * 20.0, rng.randf() * 20.0))
			mi.set_instance_shader_parameter("tint", rng.randf_range(0.72, 1.2))
		_vary(c, m, rng)


## The lowest ground (root-local y) under local (x, z) within `r`: what stands there has no gap under any edge.
static func _ground_low(root: Node3D, x: float, z: float, r: float) -> float:
	var y := AreaDress._gy(root, x, z)
	for k in 8:
		var o := Vector2.from_angle(TAU * k / 8.0) * r
		y = minf(y, AreaDress._gy(root, x + o.x, z + o.y))
	return y


## A light that breathes: energy base ± amp, looping.
static func _flicker(l: OmniLight3D, base: float, amp: float, period: float) -> void:
	var tw := l.create_tween().set_loops()
	tw.tween_property(l, "light_energy", base + amp, period * 1.7).set_trans(Tween.TRANS_SINE)
	tw.tween_property(l, "light_energy", base - amp, period * 2.3).set_trans(Tween.TRANS_SINE)
