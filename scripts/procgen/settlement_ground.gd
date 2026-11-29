class_name SettlementGround
extends Node3D
## A generated settlement's ground and trees on real game tech (docs/PROCGEN.md): Terrain3D built from
## the TerrainGen heightmap (carved by the roads and house pads) with the game's painted ground
## textures (WorldTerrain.setup_textures), and the game's generated trees (assets/env/trees) planted
## round it: woods on the hills, scattered trees in the open, and a few in the village between the
## houses, never on a road, a yard, a stream or a cliff.
##
##   var g := SettlementGround.new()
##   parent.add_child(g)
##   g.build(terrain_gen, village_gen)

const Tex := WorldTerrain.Tex
## Tree species per biome: [species, weight, variants]. The fantasy species (FANTASY) take their colours
## from the biome palette, so the same tree turns green, autumn-gold or mystic-teal with the biome.
const BIOME_TREES := {
	"meadow":   [["elder", 0.3, 2], ["crook", 0.25, 2], ["willow", 0.2, 2], ["oak", 0.15, 4], ["birch", 0.1, 2]],
	"hills":    [["elder", 0.3, 2], ["crook", 0.2, 2], ["parasol", 0.15, 2], ["willow", 0.1, 2], ["oak", 0.1, 4], ["pine", 0.15, 3]],
	"highland": [["pine", 0.45, 3], ["parasol", 0.25, 2], ["crook", 0.15, 2], ["dead", 0.15, 3]],
	"coast":    [["savanna", 0.35, 2], ["parasol", 0.3, 2], ["crook", 0.2, 2], ["pine", 0.15, 3]],
	"autumn":   [["elder", 0.35, 2], ["crook", 0.25, 2], ["willow", 0.15, 2], ["parasol", 0.15, 2], ["dead", 0.1, 3]],
	"mystic":   [["willow", 0.3, 2], ["elder", 0.25, 2], ["parasol", 0.25, 2], ["crook", 0.2, 2]],
}
const FANTASY := ["willow", "elder", "parasol", "savanna", "crook"]
const TREE_TEX := "res://assets/env/trees/tex/"
static var _ramp_meshes := {}
static var _ramp_mats := {}
const TREE_NEAR := 110.0   # full trees to here, then the far stand-ins (as HubWorld's woods)
const TREE_FAR := 420.0

var terrain: Terrain3D
var t: TerrainGen
var v: VillageGen
var trees: Array = []   # [name, Vector3, yaw, scale]
var _woods: FastNoiseLite
var _n: FastNoiseLite
var _yard := PackedFloat32Array()   # per cell: metres outside the nearest building footprint


func build(terrain_gen: TerrainGen, village: VillageGen) -> void:
	t = terrain_gen
	v = village
	_woods = FastNoiseLite.new()
	_woods.seed = t.rseed + 404
	_woods.frequency = 0.009
	_woods.fractal_octaves = 3
	_n = FastNoiseLite.new()
	_n.seed = t.rseed + 405
	_n.frequency = 0.09
	_n.fractal_octaves = 2
	_yards()
	_terrain()
	_plant()
	_tree_meshes()


# ------------------------------------------------------------------ ground

## Distance from each cell to the nearest building footprint (for yards and keeping trees off houses).
func _yards() -> void:
	var n := t.nx
	var sp := TerrainGen.SPACING
	_yard.resize(t.nx * t.nz)
	_yard.fill(1e6)
	for b in v.buildings:
		var at: Vector2 = b["at"]
		var ax: Vector2 = b.get("ax", Vector2.RIGHT)
		var az: Vector2 = b.get("az", Vector2.DOWN)
		var reach := maxf(float(b["w"]), float(b["d"])) + 8.0
		for z in range(maxi(int((at.y - reach) / sp), 0), mini(int((at.y + reach) / sp) + 1, t.nz)):
			for x in range(maxi(int((at.x - reach) / sp), 0), mini(int((at.x + reach) / sp) + 1, n)):
				var rel := Vector2(x * sp, z * sp) - at
				var ex := maxf(absf(rel.dot(ax)) - float(b["w"]) * 0.5, 0.0)
				var ez := maxf(absf(rel.dot(az)) - float(b["d"]) * 0.5, 0.0)
				var i := z * n + x
				_yard[i] = minf(_yard[i], Vector2(ex, ez).length())


func _terrain() -> void:
	var n := t.nx
	var sp := TerrainGen.SPACING
	terrain = Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.vertex_spacing = sp
	terrain.free_editor_textures = false
	add_child(terrain)
	terrain.material.world_background = Terrain3DMaterial.NONE
	terrain.collision.mode = Terrain3DCollision.DISABLED
	WorldTerrain.setup_textures(terrain)
	biome_textures(terrain, t.biome)
	var himg := Image.create_empty(n, t.nz, false, Image.FORMAT_RF)
	var cimg := Image.create_empty(n, t.nz, false, Image.FORMAT_RF)
	for iz in t.nz:
		for ix in n:
			var i := iz * n + ix
			himg.set_pixel(ix, iz, Color(t.hgt[i], 0, 0, 1))
			cimg.set_pixel(ix, iz, Color(_control(ix * sp, iz * sp, i), 0, 0, 1))
	terrain.data.import_images([himg, cimg, null], global_position, 0.0, 1.0)


## The ground in the biome's colours (the palette rule): each painted ground texture keeps its pattern
## and its painted light, but only as a TONE (its luminance, stretched 1..99 %), which then picks a
## colour along a ramp of the biome palette's tones. So an autumn village gets olive-gold grass and
## leaf litter in the crowns' orange, a mystic glade blue-green turf and violet soil. The normals and
## heights (alpha) stay the painted ones. The median tone lands mid-ramp, so no biome turns out
## washed-out or murky. Results are cached per biome for the session.
const GROUND_RAMPS := {   # texture id → palette tones, dark → light ("ramp:index")
	Tex.GRASS:  ["grass:0", "grass:1", "grass:2", "grass:3"],
	Tex.DIRT:   ["soil:0", "soil:1", "soil:2", "soil:3"],
	Tex.ROCK:   ["rock:0", "rock:1", "rock:2", "rock:3"],
	Tex.MOSS:   ["foliage:0", "grass:0", "grass:1", "grass:2"],
	Tex.FOREST: ["soil:0", "soil:1", "foliage:1", "soil:2", "foliage:2"],   # dark soil, leaves on top
	Tex.COBBLE: ["soil:0", "rock:0", "rock:1", "rock:2"],                  # soil in the gaps
	Tex.SAND:   ["soil:2", "water:2", "water:3"],
}
static var _ground_tex := {}


static func biome_textures(terr: Terrain3D, biome: String) -> void:
	if not Palettes.BIOME.has(biome):
		return
	var pal := Palettes.biome(biome)
	for id in GROUND_RAMPS:
		var ta: Terrain3DTextureAsset = terr.assets.get_texture_asset(id)
		var src := WorldTerrain.TEX_DIR + String(WorldTerrain.TEX_SET[id][0]) + "_alb.png"
		if ta == null or not ResourceLoader.exists(src):
			continue
		var key := "%s@%s" % [biome, id]
		if not _ground_tex.has(key):
			var tones: Array = []
			for ref in GROUND_RAMPS[id]:
				tones.append(pal[String(ref).get_slice(":", 0)][int(String(ref).get_slice(":", 1))])
			_ground_tex[key] = _ramp_texture(src, tones)
		ta.albedo_texture = _ground_tex[key]
		ta.albedo_color = Color.WHITE
		terr.assets.set_texture_asset(id, ta)


static var _ramp_cache := {}


## A painted albedo re-coloured through `tones` by its luminance (height in alpha kept). Cached, so a
## loading screen can make them one per frame ahead of the terrain (WorldTerrain.ground_jobs).
static func _ramp_texture(path: String, tones: Array) -> ImageTexture:
	var key := path + "|" + str(tones)
	if not _ramp_cache.has(key):
		_ramp_cache[key] = _make_ramp_texture(path, tones)
	return _ramp_cache[key]


static func _make_ramp_texture(path: String, tones: Array) -> ImageTexture:
	var img := (load(path) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	img.clear_mipmaps()
	# Tone range from a small copy: luminance at 1 % and 99 %
	var small := img.duplicate() as Image
	small.resize(128, 128, Image.INTERPOLATE_BILINEAR)
	small.convert(Image.FORMAT_L8)
	var hist := PackedInt32Array()
	hist.resize(256)
	for b in small.get_data():
		hist[b] += 1
	var lo := 0
	var md := 128
	var hi := 255
	var acc := 0
	for k in 256:
		acc += hist[k]
		if acc < 128 * 128 * 0.01:
			lo = k
		if acc < 128 * 128 * 0.5:
			md = k
		if acc < 128 * 128 * 0.99:
			hi = k
	md = clampi(md, lo + 2, hi - 2)
	hi = maxi(hi, md + 4)
	# Luminance → colour lookup (256 entries per channel)
	var lut := PackedByteArray()
	lut.resize(256 * 3)
	var last := tones.size() - 1
	for k in 256:
		# 1 % → darkest tone, the median → the middle of the ramp, 99 % → lightest
		var f := 0.5 * clampf(float(k - lo) / float(md - lo), 0.0, 1.0) if k < md \
			else 0.5 + 0.5 * clampf(float(k - md) / float(hi - md), 0.0, 1.0)
		var x := f * last
		var i := mini(int(x), last - 1)
		var c: Color = (tones[i] as Color).lerp(tones[i + 1], x - i)
		lut[k * 3] = c.r8
		lut[k * 3 + 1] = c.g8
		lut[k * 3 + 2] = c.b8
	var lum := img.duplicate() as Image
	lum.convert(Image.FORMAT_L8)
	var ld := lum.get_data()
	var data := img.get_data()
	var j := 0
	for p in ld.size():
		var q := ld[p] * 3
		data[j] = lut[q]
		data[j + 1] = lut[q + 1]
		data[j + 2] = lut[q + 2]
		j += 4
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	img.compress(Image.COMPRESS_S3TC)
	return ImageTexture.create_from_image(img)


## Which ground texture shows at a cell: grass with moss patches, rock on steep ground, leaf litter in
## the woods, muddy stream beds, natural dirt tracks fading into grass (grass islands, ragged edges),
## trodden yards round the houses, a cobbled square.
func _control(x: float, z: float, i: int) -> float:
	var base := Tex.GRASS
	var overlay := Tex.GRASS
	var blend := 0.0
	var s: float = t.slope[i]
	if s > 0.35:
		overlay = Tex.ROCK
		blend = clampf((s - 0.35) / 0.45, 0.0, 1.0)
	var mp := _n.get_noise_2d(x * 0.35, z * 0.35)
	if mp > 0.18 and blend < 0.01:
		overlay = Tex.MOSS
		blend = clampf((mp - 0.18) * 2.5, 0.0, 0.7)
	var wd := _woods_at(x, z)
	if wd > 0.0 and overlay != Tex.ROCK:
		overlay = Tex.FOREST
		blend = clampf(wd * 1.6, 0.0, 0.85)
	if t.flow[i] > 900.0 and s < 0.5:
		overlay = Tex.DIRT
		blend = 0.75
	# Yards: trodden, patchy dirt round each house
	var yd := _yard[i] + _n.get_noise_2d(x, z) * 1.2
	if yd < 2.6:
		var b := (1.0 - smoothstep(0.5, 2.6, yd)) * clampf(0.75 + _n.get_noise_2d(x * 2.1, z * 2.1) * 0.6, 0.0, 1.0)
		if b > blend or (overlay != Tex.ROCK and b > 0.05):
			overlay = Tex.DIRT
			blend = b
	# The square: cobbles with dirt between
	var sq := Vector2(x, z).distance_to(v.centre) - VillageGen.SQUARE + _n.get_noise_2d(x, z) * 0.8
	if sq < 0.0:
		base = Tex.DIRT
		overlay = Tex.COBBLE
		blend = smoothstep(0.0, 3.0, -sq)
	else:
		# Tracks: packed dirt fading into grass over a few metres, grass islands in the middle
		var dd := v.roads.edge_at(Vector2(x, z)) + _n.get_noise_2d(x, z) * 1.1
		if dd < 4.0:
			var patch := _n.get_noise_2d(x * 2.3 + 91.0, z * 2.3)
			var b := 1.0 - smoothstep(-0.6, 2.4, dd)
			b *= clampf(0.85 + patch * 0.5, 0.0, 1.0)
			if dd < -0.4:
				b = 1.0 - 0.45 * smoothstep(0.55, 0.8, patch)   # (now and then a grass island)
			if overlay != Tex.DIRT:
				if b > blend or overlay == Tex.MOSS or overlay == Tex.GRASS or overlay == Tex.FOREST:
					overlay = Tex.DIRT
					base = Tex.GRASS
					blend = b
			else:
				blend = maxf(blend, b)
	blend = clampf(blend, 0.0, 1.0)
	if base == overlay and base != Tex.GRASS:
		base = Tex.GRASS
		blend = 1.0
	var bits := Terrain3DUtil.enc_base(base) | Terrain3DUtil.enc_overlay(overlay) | Terrain3DUtil.enc_blend(int(blend * 255.0))
	return Terrain3DUtil.as_float(bits)


## 0 outside the woods, rising to ~0.6 deep inside them. No woods in the village.
func _woods_at(x: float, z: float) -> float:
	var w := _woods.get_noise_2d(x, z) - 0.05
	var dv := Vector2(x, z).distance_to(v.centre) - VillageGen.R
	return w * smoothstep(5.0, 40.0, dv)


# ------------------------------------------------------------------ trees

func _plant() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = t.rseed + 406
	var species: Array = BIOME_TREES.get(t.biome, BIOME_TREES["hills"])
	var total := 0.0
	for e in species:
		total += float(e[1])
	var size := t.size_m()
	var step := 5.0
	var sea := t.sea()
	var y := step * 0.5
	while y < size.y:
		var x := step * 0.5
		while x < size.x:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * step
			x += step
			if p.x < 6 or p.y < 6 or p.x > size.x - 6 or p.y > size.y - 6:
				continue
			var dv := p.distance_to(v.centre)
			var wd := _woods_at(p.x, p.y)
			var chance := 0.0
			if wd > 0.0:
				chance = clampf(0.35 + wd * 1.6, 0.0, 0.85)        # the woods
			elif dv < VillageGen.R:
				chance = 0.06                                     # between the houses
			else:
				chance = 0.025                                    # lone trees in the open
			if rng.randf() > chance:
				continue
			var i := t.idx(p.x, p.y)
			if t.slope[i] > 0.55 or t.flow[i] > 900.0 or t.h(p.x, p.y) < sea + 1.0:
				continue
			if v.roads.edge_at(p) < 2.2:
				continue
			var crown := 6.5 if (wd <= 0.0 and dv < VillageGen.R + 20.0) else 4.0
			if _yard[i] < crown:   # (crowns clear of walls and roofs)
				continue
			if p.distance_to(v.centre) < VillageGen.SQUARE + 3.0:
				continue
			var pick := rng.randf() * total
			var sp: Array = species[0]
			for e in species:
				pick -= float(e[1])
				if pick <= 0.0:
					sp = e
					break
			var nm := "tree/%s_%d" % [sp[0], rng.randi_range(1, int(sp[2]))]
			if nm.begins_with("tree/oak_") and wd <= 0.0 and rng.randf() < 0.7:
				nm = "tree/oak_%d" % rng.randi_range(1, 2)        # (round oaks in the open; edge oaks in the woods)
			var k := WorldRegion.tree_k(nm, rng, 1.15 if wd > 0.2 else 1.0) if not sp[0] in FANTASY \
				else rng.randf_range(0.8, 1.1) * (1.1 if wd > 0.2 else 1.0)
			trees.append([nm, Vector3(p.x, t.h(p.x, p.y) - 0.15, p.y), rng.randf() * TAU, k])
		y += step


## One MultiMesh per species and variant: full trees near, an opaque shadow caster, far stand-ins.
func _tree_meshes() -> void:
	var groups := {}   # per variant and 48 m cell, so culling and visibility ranges work per patch
	for e in trees:
		var p: Vector3 = e[1]
		var key := "%s|%d|%d" % [e[0], floori(p.x / 48.0), floori(p.z / 48.0)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(Basis(Vector3.UP, float(e[2])).scaled(Vector3.ONE * float(e[3])), p))
	for key in groups:
		var nm := String(key).get_slice("|", 0)
		var info := tree_mesh(nm, t.biome)
		var full := _mmi(info[0], info[1], groups[key])
		full.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(full, TREE_NEAR)
		var sh := _mmi(WorldRegion._nat_mesh(nm + "_shadow")[0], info[1], groups[key])
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sh.visibility_range_end = 60.0
		var far := _mmi(tree_mesh(nm + "_far", t.biome)[0], info[1], groups[key])
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(far, TREE_FAR, 0.0, 25.0)
		far.visibility_range_begin = TREE_NEAR - Lod.FADE
		far.visibility_range_begin_margin = 0.5


func _mmi(mesh: Mesh, inner: Transform3D, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, (xforms[k] as Transform3D) * inner)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi


# ------------------------------------------------------------------ palette trees

## A tree's mesh and inner transform (as WorldRegion._nat_mesh). Fantasy species get the biome's
## palette materials: leaves → shaders/leaves_ramp.gdshader with the "foliage" ramp, bark →
## shaders/palette_ramp.gdshader with the "bark" ramp (moss from "foliage").
static func tree_mesh(nm: String, biome: String) -> Array:
	var species := nm.substr(5).get_slice("_", 0)
	if not species in FANTASY:
		return WorldRegion._nat_mesh(nm)
	var key := nm + "@" + biome
	if not _ramp_meshes.has(key):
		var info := WorldRegion._nat_mesh(nm)
		var mesh: Mesh = (info[0] as Mesh).duplicate()
		for si in mesh.get_surface_count():
			var m := mesh.surface_get_material(si)
			if m != null:
				mesh.surface_set_material(si, _ramp_material(m.resource_name, biome))
		_ramp_meshes[key] = [mesh, info[1]]
	return _ramp_meshes[key]


static func _ramp_material(mat_name: String, biome: String) -> Material:
	var key := mat_name + "@" + biome
	if _ramp_mats.has(key):
		return _ramp_mats[key]
	var pal := Palettes.biome(biome)
	var m := ShaderMaterial.new()
	if mat_name.ends_with("_rleaf"):
		m.shader = load("res://shaders/leaves_ramp.gdshader")
		m.set_shader_parameter("leaves", load(TREE_TEX + mat_name + ".png"))
		for i in 4:
			m.set_shader_parameter("c%d" % i, pal["foliage"][i])
	else:
		m.shader = load("res://shaders/palette_ramp.gdshader")
		m.set_shader_parameter("tone_tex", load(TREE_TEX + mat_name + "_tone.png"))
		m.set_shader_parameter("normal_tex", load(TREE_TEX + mat_name + "_nrm.png"))
		m.set_shader_parameter("shift_amount", 0.0)
		m.set_shader_parameter("normal_depth", 1.2)
		m.set_shader_parameter("moss", 0.9)
		for i in 4:
			m.set_shader_parameter("c%d" % i, pal["bark"][i])
			m.set_shader_parameter("m%d" % i, pal["foliage"][i])
	_ramp_mats[key] = m
	return m
