class_name BuildingGen
extends RefCounted
## Stage 5 (docs/PROCGEN.md): building templates. One recipe, driven by a spec, builds the SHELL of
## every house, inn, tower and well in code (footprint, storeys, timber frame, flared roof), with UVs
## and one surface per material key. The hand-made-looking parts (doors, windows, chimney caps, signs)
## come from the Blender detail kit (art/models/building_kit.py → assets/env/building/*.glb) and are
## listed in `details` as [piece, local Transform3D] for the caller to instance.
## Colour: every material is shaders/palette_ramp.gdshader with the settlement palette's ramp, so a
## new city is just a new palette + style (Palettes.CITY / Palettes.STYLE).
##
## spec: kind ("house" | "inn" | "tower" | "well"), w, d (metres; front = local +Z, w along it),
##   floors, roof ("gable" | "hip" | "cone"), corner ("sharp" | "bevel" | "round"), wall ("plaster" |
##   "stone"), wall_tone (1|2), roof_ramp ("roof" | "timber"), roof_tone (1|2), pitch (tan), jetty,
##   chimney, plinth (metres of stone base below the floor), step_drop (ground below the door), seed,
##   hollow (an inn only: a walk-in ground floor, see inn_plan()).
## Local origin: centre of the footprint at floor level.

const PalettesS := preload("res://scripts/procgen/palettes.gd")
const STOREY := 3.4    # hero ≈ 1.8 m; doors ≈ 1.55 × hero (WoW-style oversized)
const DOOR_W := 1.7
const DOOR_H := 2.8
const BEAM := 0.14     # half thickness of the timber frame (chunky)
const FLARE := 0.35    # the lower part of each roof plane (by run) is flatter: a WoW-style kick
const TEX := "res://assets/env/building/tex/"
const KIT := "res://assets/env/building/"
const TILE := {"plaster": 3.0, "timber": 2.0, "stone": 2.4, "roof": 2.0, "roof_wood": 2.0, "plank": 1.2,
	"iron": 1.0, "glow": 1.0, "brick": 2.2, "fieldstone": 2.6, "boards": 2.0, "moonstone": 3.2, "thatch": 2.4, "render": 2.6, "rope": 0.4}
## Material key → [palette ramps (the first one the city's palette has), tone texture, lo, hi]. The themed
## walls and roofs (VillageThemes) are keys here too; "render" is whitewash over stone (no timber frame).
const MATERIALS := {"plaster": [["plaster"], "plaster", 0.3, 3.0], "render": [["plaster"], "render", 0.3, 3.0], "timber": [["timber"], "timber", 0.0, 3.0],
	"stone": [["stone"], "stone", 0.0, 3.0], "roof": [["roof"], "", 0.0, 3.0],
	"roof_wood": [["timber"], "shingle", 0.4, 3.0], "plank": [["timber"], "plank", 1.3, 3.0],
	"iron": [["stone"], "mottle", 0.0, 0.9], "glow": [["accent"], "", 0.0, 0.0],
	# Window panes and lamp flames (and the inn's fire): the glow colour, or warm in a night village
	"window": [["accent"], "", 0.0, 0.0], "lamp": [["accent"], "", 0.0, 0.0],
	"brick": [["brick", "roof"], "brick", 0.0, 3.0], "fieldstone": [["stone"], "fieldstone", 0.0, 3.0],
	"boards": [["timber"], "boards", 0.9, 3.0], "moonstone": [["moon", "plaster"], "moonstone", 0.0, 3.0],
	"thatch": [["thatch", "roof"], "thatch", 1.6, 3.0], "rope": [["thatch", "plaster"], "timber", 0.6, 2.6],
	# Decorations and gardens (art/models/village_decor.py). "@ramp" = the village's BIOME palette (its theme's
	# biome): leaves, flowers, fruit, soil and water. lo == hi without a texture = one flat tone. A 5th value
	# is the emission (lamps, crystals).
	"cloth": [["cloth"], "mottle", 0.5, 3.0], "copper": [["accent"], "", 2.0, 2.0],
	"crystal": [["cloth"], "moonstone", 1.6, 3.0, 0.7], "leaf": [["@foliage"], "mottle", 0.4, 3.0],
	"bloom": [["@accent"], "", 0.0, 0.0, 0.08], "fruit": [["@accent"], "", 1.0, 1.0],
	"soil": [["@soil"], "mottle", 0.0, 2.6], "water": [["@water"], "", 0.0, 0.0, 0.05],
	# The wild (art/models/wild_props.py): boulders, logs and the moss on them, in the BIOME's palette
	"rock": [["@rock"], "crag", 0.0, 3.0], "bark": [["@bark"], "timber", 0.0, 3.0],
	"moss": [["@grass"], "mottle", 0.15, 1.7]}
const DECOR := "res://assets/env/decor/"
const GLOWS := ["glow", "window", "lamp"]   # flat lit colours (accent 0)
## In a night village (VillageThemes.night) windows, lamps and crystals glow this much brighter (past the
## glow threshold: they bloom). Day villages keep 1.
const NIGHT_GLOW := {"glow": 2.2, "window": 3.2, "lamp": 4.0, "crystal": 2.6}

static var _mats := {}

var city: String
var style: Dictionary
var details: Array = []     # [piece name, Transform3D local to the building, layer]
## Layer the geometry being made goes in ("" = the one shell). A hollow inn splits itself into "lo" (floor,
## plinth, steps, the furniture), "up" (ceiling, upper storeys, roof), "w0".."w3" (each ground-floor wall,
## by outline edge: 0 front, 1 -X, 2 back, 3 +X) and "s0".."s3" (a knee-high stub of each wall, shown
## instead of it when the camera looks in). Surfaces are keyed "material^layer"; mesh_from() strips it.
var layer := ""
var _hollow := false
var _used := {}             # surface keys that got a vertex (a layer switch can open an empty one)
var _sk := ""
var xf := Transform3D.IDENTITY   # where add() puts the building (merging many into one mesh)
var _st := {}               # material key → SurfaceTool
var _cur: SurfaceTool
var _key := ""

## Age (spec "age", else the style's, 0..1): nothing on an old house is straight. Every vertex goes
## through _warp(), a smooth field in building space: the house leans, the walls belly out between the
## floor and the eaves, the ridge and eaves sag in the middle, and a slow wobble bends every line.
## Faces are tessellated (SUB) so the curves show, and normals follow the field. The ground line
## (y <= 0: plinth foot, door steps) stays put so the house still sits on its pad.
const SUB := 1.0
const STONY := ["stone", "fieldstone", "moonstone", "brick", "render"]   # walls that may have round corners
var _age := 0.0
var _lean := Vector2.ZERO    # metres of drift per metre up
var _curl := Vector2.ZERO    # extra drift per metre² above _curl_from (a crooked tower tip)
var _curl_from := 0.0
var _belly := 0.0
var _sag := 0.0
var _puff := 0.0             # roof planes swell between eave and ridge (a soft, thatch-like profile)
var _wob := 0.0
var _ph := Vector4.ZERO
var _hx := 4.0
var _hz := 3.0
var _yt := 3.4
var _yr := 6.0
var _ridge_x := true


func _init(city_id: String) -> void:
	city = city_id
	style = PalettesS.STYLE.get(city_id, {})


## Material key → palette-ramp ShaderMaterial for a settlement (cached). "city@biome" takes the "@" ramps
## (leaves, rock, bark...) from that biome's palette instead of the city theme's (wild props in the highlands).
static func materials(city_key: String) -> Dictionary:
	if _mats.has(city_key):
		return _mats[city_key]
	var city_id := city_key.get_slice("@", 0)
	var pal := PalettesS.city(city_id)
	var biome := city_key.get_slice("@", 1) if "@" in city_key else String(VillageThemes.of(city_id).get("biome", "hills"))
	var bpal := PalettesS.biome(biome)
	var st: Dictionary = PalettesS.STYLE.get(city_id, {})
	var sh: Shader = load("res://shaders/palette_ramp.gdshader")
	var theme := VillageThemes.of(city_id)
	var nk := VillageThemes.night(city_id)
	var out := {}
	for k in MATERIALS:
		var d: Array = (MATERIALS[k] as Array).duplicate()
		if k == "roof":
			d[1] = st.get("roof_tex", "shingle")
		var rn := String(d[0][-1])
		for r in d[0]:
			if pal.has(r) or (String(r).begins_with("@") and bpal.has(String(r).substr(1))):
				rn = r
				break
		var m := ShaderMaterial.new()
		m.shader = sh
		var ramp: Array = bpal[rn.substr(1)] if rn.begins_with("@") else pal[rn]
		var lit: Color = Color(ramp[0])
		if nk > 0.0 and theme.has("night_" + k):   # (a night village's warm windows and lamps)
			lit = lit.lerp(Color(String(theme["night_" + k])), nk)
		for i in 4:
			m.set_shader_parameter("c%d" % i, lit if k in GLOWS else ramp[i])
		if d[1] != "":
			m.set_shader_parameter("tone_tex", load(TEX + d[1] + "_tone.png"))
			m.set_shader_parameter("normal_tex", load(TEX + d[1] + "_nrm.png"))
		m.set_shader_parameter("lo", d[2])
		m.set_shader_parameter("hi", d[3])
		var em := 0.55 if k in GLOWS else (float(d[4]) if d.size() > 4 else 0.0)
		if em > 0.0:
			m.set_shader_parameter("emission", em * lerpf(1.0, float(NIGHT_GLOW.get(k, 1.0)), nk))
		out[k] = m
	_mats[city_key] = out
	return out


## A kit piece's mesh with this settlement's materials swapped in (null if the kit isn't built).
static func kit_mesh(piece: String, city_id: String, dir := KIT) -> Mesh:
	var path := dir + piece + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var node: Node = (load(path) as PackedScene).instantiate()
	var mis := node.find_children("*", "MeshInstance3D", true, false)
	if mis.is_empty():
		node.free()
		return null
	var mesh: Mesh = (mis[0] as MeshInstance3D).mesh.duplicate()
	node.free()
	var mats := materials(city_id)
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		var nm := m.resource_name if m != null else ""
		if nm == "glow" and piece.begins_with("window"):   # (a window's pane: its own material, warm at night)
			nm = "window"
		mesh.surface_set_material(s, mats.get(nm, mats["timber"]))
	return mesh


func begin() -> void:
	_st.clear()
	details = []
	_cur = null
	_key = ""
	layer = ""
	_used.clear()


func use(key: String) -> void:
	var sk := key if layer == "" else key + "^" + layer
	if not _st.has(sk):
		var s := SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		_st[sk] = s
	_cur = _st[sk]
	_key = key
	_sk = sk


## Switch the layer (keeps the material).
func _layer(l: String) -> void:
	layer = l
	if _key != "":
		use(_key)


func _detail(piece: String, t: Transform3D) -> void:
	details.append([piece, t, layer])


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var mats := materials(city)
	for k in _st:
		if not _used.has(k):
			continue
		var s: SurfaceTool = _st[k]
		s.generate_tangents()
		s.commit(mesh)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats.get(String(k).get_slice("^", 0)))
	return mesh


## Like commit(), but only the data: [[material key, surface arrays]], safe to make on a worker thread
## (the main thread turns it into a mesh: mesh_from()).
func commit_arrays() -> Array:
	var out: Array = []
	for k in _st:
		if not _used.has(k):
			continue
		var s: SurfaceTool = _st[k]
		s.generate_tangents()
		out.append([k, s.commit_to_arrays()])
	return out


static func mesh_from(surfaces: Array, city_id: String) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var mats := materials(city_id)
	for e in surfaces:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, e[1])
		mesh.surface_set_material(mesh.get_surface_count() - 1, mats.get(String(e[0]).get_slice("^", 0)))
	return mesh


## A whole building's shell as one mesh (details in `details`).
func build(spec: Dictionary) -> ArrayMesh:
	begin()
	add(spec, Transform3D.IDENTITY)
	return commit()


## Add a building at `at` to the mesh being built (between begin() and commit()): many buildings
## then share one surface per material, i.e. a handful of draw calls for a whole street.
## Its details are appended in the same space.
func add(spec: Dictionary, at: Transform3D) -> void:
	xf = at
	var first := details.size()
	_set_age(spec)
	match String(spec.get("kind", "house")):
		"well":
			_well(spec)
		_:
			_house(spec)
	for k in range(first, details.size()):
		details[k][1] = at * _warp_xf(details[k][1] as Transform3D)
	xf = Transform3D.IDENTITY
	_age = 0.0
	_hollow = false
	layer = ""


func _set_age(s: Dictionary) -> void:
	_age = clampf(float(s.get("age", style.get("age", 0.0))), 0.0, 1.0)
	if _age <= 0.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s.get("seed", 0)) * 7919 + 17
	_age *= rng.randf_range(0.65, 1.15)   # (some houses older than others)
	var kind := String(s.get("kind", "house"))
	var floors: int = s.get("floors", 1)
	var jetty := 0.4 if s.get("jetty", false) and floors > 1 else 0.0
	if kind == "well":
		_hx = 1.4
		_hz = 1.4
		_yt = 2.4
		_yr = 3.6
	else:
		_hx = float(s["w"]) * 0.5 + jetty
		_hz = float(s["d"]) * 0.5 + jetty
		_yt = floors * STOREY
		_yr = _yt + minf(_hx, _hz) * float(s.get("pitch", 1.1))
	_ridge_x = _hx >= _hz
	_lean = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.015, 0.035) * _age
	_curl = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.002, 0.004) * _age
	_curl_from = 0.0
	_belly = rng.randf_range(0.22, 0.34) * _age
	_wob = rng.randf_range(0.08, 0.13) * _age
	_sag = rng.randf_range(0.55, 0.9) * _age * clampf(maxf(_hx, _hz) / 4.5, 0.7, 1.4)
	_puff = rng.randf_range(0.25, 0.4) * _age
	_ph = Vector4(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	if kind == "tower":   # a sturdy stone shaft under a crooked witch-hat roof
		_lean *= 0.5
		_belly *= 0.4
		_sag = 0.0
		_puff *= 0.6
		_curl = Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(0.01, 0.018) * _age
		_curl_from = _yt
	elif kind == "well":   # (small: the house-sized warp would twist it apart; just a hand-made wobble)
		_belly = 0.0
		_sag = 0.0
		_puff = 0.0
		_wob *= 0.2
		_lean *= 0.15
		_curl = Vector2.ZERO


## The age field (building space → building space).
func _warp(p: Vector3) -> Vector3:
	var y := maxf(p.y, 0.0)
	var k := smoothstep(0.0, 2.2, y)
	var c := maxf(y - _curl_from, 0.0)
	var o := Vector3(_lean.x * y + _curl.x * c * c, 0.0, _lean.y * y + _curl.y * c * c)
	# Walls belly out, most half-way up and mid-wall, not at the corners (so the corners stay joined)
	var nx := p.x / _hx
	var nz := p.z / _hz
	var bow := _belly * sin(PI * clampf(y / _yt, 0.0, 1.0))
	if absf(nx) > absf(nz):
		o.x += signf(nx) * bow * maxf(1.0 - nz * nz, 0.0)
	else:
		o.z += signf(nz) * bow * maxf(1.0 - nx * nx, 0.0)
	# A slow wobble: no line quite straight
	o.x += k * _wob * sin(p.z * 0.55 + p.y * 0.35 + _ph.x)
	o.z += k * _wob * sin(p.x * 0.5 - p.y * 0.3 + _ph.y)
	o.y += k * _wob * 0.7 * sin(p.x * 0.45 + _ph.z) * cos(p.z * 0.5 + _ph.w)
	# The ridge sags in the middle of its length; the eaves a little, the walls hardly
	if _sag > 0.0:
		var a := p.x / (_hx + 0.65) if _ridge_x else p.z / (_hz + 0.65)
		o.y -= _sag * maxf(1.0 - a * a, 0.0) * smoothstep(_yt - 1.5, _yr, p.y)
	# Swelling roof planes: zero at the eaves and the ridge, most half-way up
	if p.y > _yt - 1.0:
		o.y += _puff * sin(PI * clampf((p.y - _yt + 1.0) / (_yr - _yt + 1.0), 0.0, 1.0))
	return p + o


## A kit piece's placement moved and tilted with the wall it sits on.
func _warp_xf(t: Transform3D) -> Transform3D:
	if _age <= 0.0:
		return t
	var o := _warp(t.origin)
	var e := 0.3
	var b := Basis((_warp(t.origin + t.basis.x * e) - o) / e, (_warp(t.origin + t.basis.y * e) - o) / e,
		(_warp(t.origin + t.basis.z * e) - o) / e)
	return Transform3D(b.orthonormalized(), o)


# ------------------------------------------------------------------ recipes

func _house(s: Dictionary) -> void:
	var w: float = s["w"]
	var d: float = s["d"]
	var floors: int = s.get("floors", 1)
	var corner: String = s.get("corner", "sharp")
	var walls := VillageThemes.wall_pair(String(s.get("wall", "plaster")))
	var wall: String = walls[0]
	var ws := 0.44 if int(s.get("wall_tone", 1)) == 1 else 0.56
	var jetty: float = 0.4 if s.get("jetty", false) and floors > 1 else 0.0
	var tower := String(s.get("kind", "")) == "tower"
	var r_corner := minf(w, d) * 0.5 if tower else (1.4 if corner == "round" else 0.9)
	var seg := 0 if corner == "sharp" else (1 if corner == "bevel" else 8)
	_hollow = bool(s.get("hollow", false)) and String(s.get("kind", "")) == "inn" and seg == 0
	# Stone base, down to the lowest ground under the house
	var plinth: float = s.get("plinth", 0.5)
	if _hollow:
		_layer("lo")
	use("stone")
	prism(outline(w, d, r_corner, seg, 0.24), -plinth, 0.14, 0.42, 0.52, 0.55)
	# Storeys
	var framed := false
	for f in floors:
		var grow := jetty if f > 0 else 0.0
		var poly := outline(w, d, r_corner, seg, grow)
		var y0 := f * STOREY
		var y1 := (f + 1) * STOREY
		wall = walls[0] if f == 0 else walls[1]
		framed = wall == "plaster" and corner != "round" and not tower
		if _hollow and f == 0:   # (the walk-in ground floor: its own walls, door gap, room and furniture)
			_inn_ground(s, poly, ws, wall)
			_layer("up")
			continue
		use(_mkey(wall))
		prism(poly, y0, y1, ws - (0.14 if f == 0 else 0.02), ws + 0.04 * f, ws)
		if grow > 0.0:   # the jettied floor sits on a chunky beam band
			use("timber")
			prism(outline(w, d, r_corner, seg, grow + 0.1), y0 - 0.32, y0 + 0.04, 0.4, 0.5, 0.5)
		_openings(s, poly, y0, f, framed, tower, wall)
		if framed:
			_frame(poly, y0, y1)
		elif wall == "boards" and not tower:
			_frame(poly, y0, y1, true)
	var yt := floors * STOREY
	var hx := w * 0.5 + jetty
	var hz := d * 0.5 + jetty
	# Roof
	var roof: String = s.get("roof", "gable")
	if tower:
		roof = "cone"
	elif corner != "sharp" and roof == "gable":
		roof = "hip"
	var p: float = s.get("pitch", 1.1)
	var rkey := String(s.get("roof_mat", "roof_wood" if s.get("roof_ramp", "roof") == "timber" else "roof"))
	var rs := 0.44 if int(s.get("roof_tone", 1)) == 1 else 0.56
	if roof == "cone":
		_cone(minf(hx, hz), yt, p * 1.5, rkey, rs)
	else:
		_pitched(hx, hz, yt, p, roof == "hip", rkey, rs, wall, ws, framed, s.get("chimney", false))
	if String(s.get("kind", "")) == "inn":
		var sx := float(s.get("door_x", 0.0)) + (2.1 if float(s.get("door_x", 0.0)) <= 0.0 else -2.1)
		if _hollow:
			_layer("w0")
		_detail("sign", Transform3D(Basis(), Vector3(sx, 3.05, d * 0.5 + 0.05)))
	if _hollow:
		_layer("lo")
	# Steps down from the door to the ground in front
	var drop: float = s.get("step_drop", 0.0)
	var n := clampi(ceili((drop - 0.12) / 0.34), 0, 10)
	var dx: float = s.get("door_x", 0.0)
	use("stone")
	for k in n:
		var top := -(k + 1) * drop / (n + 1)
		var z := d * 0.5 + 0.24 + 0.3 + k * 0.5
		cuboid(Vector3(dx, (top - drop - 0.3) * 0.5, z), Vector3(DOOR_W * 0.5 + 0.5, 0, 0),
			Vector3(0, (top + drop + 0.3) * 0.5, 0), Vector3(0, 0, 0.28), 0.5)
	if _hollow:
		_inn_room(s)


# ------------------------------------------------------------------ the walk-in inn

## The inn's ground floor as a room (spec "hollow"): WT-thick walls with an open doorway (INN_DOOR_W ×
## INN_DOOR_H, both leaves swung in), a plank floor, a hearth under the chimney, a bar counter with shelves
## and barrels, two tables with benches, stools and the village's own goods in the corners. inn_plan() is the
## one source for where things are: BuildingGen builds from it, PrologueWorld blocks heroes with it and
## PrologueData raises the ground to its floor.
const INN_WT := 0.3
const INN_DOOR_W := 2.2
const INN_DOOR_H := 2.9
const INN_FLOOR := 0.18          # the floor boards' top (above the building's floor level)
const INN_HEARTH_TOP := 2.3      # top of the hearth's breast (the chimney stack goes on up from it)
## Per city: [piece in the corner across from the door, piece in the back corner by the hearth] (decor kit;
## "barrels" = two cider barrels).
const INN_GOODS := {"millbrook": ["grain_sacks", "barrels"], "hollowmere": ["wool_bales", "log_pile"],
	"emberleaf": ["apple_crates", "cider_barrels"], "glimmerwood": ["star_planter", "glowcaps"]}


## Where the inn's door is along its front (local x): the front edge's door bay, as _openings() picks it.
static func inn_door_x(s: Dictionary) -> float:
	var w := float(s["w"])
	var bays := 2 if w > 5.5 else 1
	var bl := w / bays
	var k := 0 if bays == 1 else posmod(int(s.get("seed", 0)), 2)
	return w * 0.5 - bl * (k + 0.5)


## The room's layout, local to the inn (x along the front, z toward the street, y up from its floor level):
##   hx hz (outer half sizes) ix iz (inner) door_x door_w
##   blocks  [Vector2 a, Vector2 b, radius]: walls (door gap left open) and furniture, for HubWorld blockers
##   props   [kind, Vector2 at, yaw]: "table" "stool" "barrel" and "decor:<piece>" (decor kit pieces)
##   counter [x0, x1, z]   hearth [Vector2 centre of its breast, half width along z]
##   lights  [Vector3 at, range, energy, fx]
##   ramp    [z0, z1, y1]: the walk up the door steps (y from INN_FLOOR at z0 down to y1 at z1)
static func inn_plan(s: Dictionary, city_id := "") -> Dictionary:
	var w := float(s["w"])
	var d := float(s["d"])
	var hx := w * 0.5
	var hz := d * 0.5
	var ix := hx - INN_WT
	var iz := hz - INN_WT
	var dx := inn_door_x(s)
	var dw := INN_DOOR_W * 0.5
	var floors := int(s.get("floors", 1))
	var jetty := 0.4 if s.get("jetty", false) and floors > 1 else 0.0
	var ch := Vector2(hx + jetty - 1.0, (hz + jetty) * 0.35)   # the chimney (_pitched)
	var side := 1.0 if dx >= 0.0 else -1.0
	var m := INN_WT * 0.5
	var blocks: Array = [   # the walls, along their middles
		[Vector2(hx - m, hz - m), Vector2(dx + dw, hz - m), 0.15], [Vector2(dx - dw, hz - m), Vector2(-hx + m, hz - m), 0.15],
		[Vector2(-hx + m, hz - m), Vector2(-hx + m, -hz + m), 0.15], [Vector2(-hx + m, -hz + m), Vector2(hx - m, -hz + m), 0.15],
		[Vector2(hx - m, -hz + m), Vector2(hx - m, hz - m), 0.15]]
	# The door's leaves, swung in against the front wall
	for sg in [-1.0, 1.0]:
		var h := Vector2(dx + sg * dw, iz - 0.07)
		blocks.append([h, h + Vector2(sg * cos(0.2), -sin(0.2)) * 1.08, 0.08])
	# Hearth under the chimney (+X wall), bar counter along the back wall (-X half)
	var hearth := [Vector2(ix - 0.6, ch.y), 1.0]
	blocks.append([Vector2(ix - 0.55, ch.y - 0.5), Vector2(ix - 0.55, ch.y + 0.5), 0.7])
	var counter := [-ix, -1.4, -iz + 1.6]
	blocks.append([Vector2(-ix + 0.3, counter[2]), Vector2(-1.6, counter[2]), 0.42])
	var props: Array = []
	for k in 3:
		props.append(["stool", Vector2(-4.55 + k * 1.3, counter[2] + 0.85), 0.3 * k])
		props.append(["barrel", Vector2(-ix + 0.75 + k * 1.15, -iz + 0.5), 1.3 * k])
		blocks.append([props[-2][1], props[-2][1], 0.22])
	blocks.append([Vector2(-ix + 0.75, -iz + 0.5), Vector2(-ix + 3.05, -iz + 0.5), 0.45])
	# Two tables (benches both sides), the one by the door clear of the way in
	for t in [Vector2(1.3, -iz + 1.85), Vector2(-2.4 if side > 0 else 1.0, 1.35)]:
		props.append(["table", t, 0.0])
		blocks.append([t - Vector2(0.75, 0), t + Vector2(0.75, 0), 0.95])
	# The village's goods: one corner across from the door, the other at the back by the hearth
	var goods: Array = INN_GOODS.get(city_id, ["grain_sacks", "barrels"])
	var c1 := Vector2(-side * (ix - 1.0), iz - 0.6)
	props.append(["decor:" + String(goods[0]), c1, PI])
	blocks.append([c1 - Vector2(0.45, 0), c1 + Vector2(0.45, 0), 0.6])
	var c2 := Vector2(ix - 0.85, -iz + 0.85)
	if String(goods[1]) == "barrels":
		props.append(["barrel", Vector2(ix - 0.55, -iz + 0.5), 0.4])
		props.append(["barrel", Vector2(ix - 1.5, -iz + 0.5), 2.1])
	else:
		props.append(["decor:" + String(goods[1]), c2, -PI * 0.5])
	blocks.append([c2, c2, 0.8])
	var lights: Array = [[Vector3(ix - 1.05, 0.75, ch.y), 8.0, 1.7, "embers"],
		[Vector3((counter[0] + counter[1]) * 0.5, 1.6, counter[2]), 6.0, 0.7, ""]]
	# The steps down from the door (as _house builds them)
	var drop := float(s.get("step_drop", 0.0))
	var n := clampi(ceili((drop - 0.12) / 0.34), 0, 10)
	var ramp := [hz, hz + 0.82 + maxf(n - 1, 0) * 0.5, -drop]
	return {"hx": hx, "hz": hz, "ix": ix, "iz": iz, "door_x": dx, "door_w": INN_DOOR_W, "blocks": blocks,
		"props": props, "counter": counter, "hearth": hearth, "lights": lights, "ramp": ramp}


## A quad or triangle with its winding put right for the normal it should face (face()'s front side).
func _qf(pts: Array, n: Vector3, shades: Array) -> void:
	var cr: Vector3 = ((pts[1] as Vector3) - (pts[0] as Vector3)).cross((pts[2] as Vector3) - (pts[0] as Vector3))
	if cr.dot(n) > 0.0:
		pts = pts.duplicate()
		pts.reverse()
		shades = shades.duplicate()
		shades.reverse()
	face(pts, n, shades)


## A stretch of thick wall: outer face a→b (outward nn), inner face ai→bi, from y0 to y1; a cap on top and
## end faces (the mitred corners / the door's jambs) if asked.
func _wall_run(a: Vector2, b: Vector2, ai: Vector2, bi: Vector2, nn: Vector2, y0: float, y1: float, ws: float,
		cap := true, ends := true) -> void:
	var n := Vector3(nn.x, 0, nn.y)
	var so := [ws - 0.14, ws - 0.14, ws, ws]
	var si := [ws - 0.2, ws - 0.2, ws - 0.1, ws - 0.1]
	_qf([Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y)], n, so)
	_qf([Vector3(bi.x, y0, bi.y), Vector3(ai.x, y0, ai.y), Vector3(ai.x, y1, ai.y), Vector3(bi.x, y1, bi.y)], -n, si)
	if cap:
		_qf([Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3(bi.x, y1, bi.y), Vector3(ai.x, y1, ai.y)], Vector3.UP,
			[ws + 0.04, ws + 0.04, ws + 0.04, ws + 0.04])
	if ends:
		for e in [[a, ai, b], [b, bi, a]]:
			var p: Vector2 = e[0]
			var q: Vector2 = e[1]
			var away := ((p + q) * 0.5 - (e[2] as Vector2)).normalized()
			var en := Vector3(q.y - p.y, 0, p.x - q.x).normalized()
			if en.dot(Vector3(away.x, 0, away.y)) < 0.0:
				en = -en
			_qf([Vector3(p.x, y0, p.y), Vector3(q.x, y0, q.y), Vector3(q.x, y1, q.y), Vector3(p.x, y1, p.y)], en, si)


## The hollow ground floor's walls: each edge in its own layer ("w<i>", with its windows) and again as a
## knee-high stub ("s<i>"); the front one with the doorway, its timber frame and jambs.
func _inn_ground(s: Dictionary, poly: PackedVector2Array, ws: float, wall: String) -> void:
	var P := inn_plan(s, city)
	var ix: float = P["ix"]
	var iz: float = P["iz"]
	var hz: float = P["hz"]
	var dx: float = P["door_x"]
	var dw := INN_DOOR_W * 0.5
	var inner := PackedVector2Array([Vector2(ix, iz), Vector2(-ix, iz), Vector2(-ix, -iz), Vector2(ix, -iz)])
	var win: String = "window_arch" if wall in ["stone", "moonstone"] else String(style.get("window", "window_shutter"))
	for i in 4:
		var a := poly[i]
		var b := poly[(i + 1) % 4]
		var ai := inner[i]
		var bi := inner[(i + 1) % 4]
		var tdir := (b - a).normalized()
		var nn := Vector2(tdir.y, -tdir.x)
		for stub in [false, true]:
			_layer(("s%d" if stub else "w%d") % i)
			use(_mkey(wall))
			var y1 := 1.0 if stub else STOREY
			if i != 0:
				_wall_run(a, b, ai, bi, nn, 0.0, y1, ws)
				continue
			# The front: either side of the doorway, and the lintel over it
			var g0 := Vector2(dx + dw, hz)
			var g1 := Vector2(dx - dw, hz)
			_wall_run(a, g0, ai, Vector2(g0.x, iz), nn, 0.0, y1, ws)
			_wall_run(g1, b, Vector2(g1.x, iz), bi, nn, 0.0, y1, ws)
			if stub:
				continue
			_wall_run(g0, g1, Vector2(g0.x, iz), Vector2(g1.x, iz), nn, INN_DOOR_H, STOREY, ws, true, false)
			_qf([Vector3(g0.x, INN_DOOR_H, hz), Vector3(g1.x, INN_DOOR_H, hz), Vector3(g1.x, INN_DOOR_H, iz), Vector3(g0.x, INN_DOOR_H, iz)],
				Vector3.DOWN, [ws - 0.25, ws - 0.25, ws - 0.25, ws - 0.25])
			# A chunky timber frame round the doorway, outside and in
			use("timber")
			for zz in [hz + 0.08, iz - 0.08]:
				for sg in [-1.0, 1.0]:
					beam(Vector3(dx + sg * (dw + 0.1), 0.14, zz), Vector3(dx + sg * (dw + 0.1), INN_DOOR_H + 0.12, zz), BEAM, 0.42)
				beam(Vector3(dx - dw - 0.35, INN_DOOR_H + 0.12, zz), Vector3(dx + dw + 0.35, INN_DOOR_H + 0.12, zz), BEAM * 1.2, 0.4)
		# This wall's windows (kit pieces outside, a lit pane in a frame inside)
		_layer("w%d" % i)
		var l := a.distance_to(b)
		var bays := 2 if l > 5.5 else 1
		var bl := l / bays
		for k in bays:
			var c := a + tdir * bl * (k + 0.5)
			if i == 0 and absf(c.x - dx) < 0.01:
				s["door_x"] = c.x
				continue
			if bl <= 2.0:
				continue
			var behind_hearth := i == 3 and absf(c.y - (P["hearth"][0] as Vector2).y) < 1.6
			if behind_hearth:
				continue   # (MB14: no window, in or out, over the hearth: the chimney breast stands there)
			_place(win, c, tdir, nn, (1.55 if win == "window_shutter" else 1.05))
			var behind_shelves := i == 2 and c.x < float(P["counter"][1])
			if not behind_hearth and not behind_shelves:
				_inner_window(c - nn * (INN_WT + 0.01), tdir, -nn, win == "window_arch")
	# The plank floor, a stone threshold in the doorway
	_layer("lo")
	use("plank")
	_qf([Vector3(ix, INN_FLOOR, iz), Vector3(-ix, INN_FLOOR, iz), Vector3(-ix, INN_FLOOR, -iz), Vector3(ix, INN_FLOOR, -iz)],
		Vector3.UP, [0.42, 0.42, 0.42, 0.42])
	use("stone")
	_qf([Vector3(dx + dw, INN_FLOOR, hz + 0.05), Vector3(dx - dw, INN_FLOOR, hz + 0.05), Vector3(dx - dw, INN_FLOOR, iz),
		Vector3(dx + dw, INN_FLOOR, iz)], Vector3.UP, [0.5, 0.5, 0.5, 0.5])


## A window seen from inside: a lit pane (the shutters are outside) in a timber frame with a cross bar.
func _inner_window(c: Vector2, tdir: Vector2, n2: Vector2, arch: bool) -> void:
	var t := Vector3(tdir.x, 0, tdir.y)
	var n := Vector3(n2.x, 0, n2.y)
	var o := Vector3(c.x, 0, c.y)
	var y0 := 1.05
	var y1 := 2.45 if arch else 2.2
	var hw := 0.5
	use("window")
	_qf([o - t * hw + Vector3(0, y0, 0), o + t * hw + Vector3(0, y0, 0), o + t * hw + Vector3(0, y1, 0), o - t * hw + Vector3(0, y1, 0)],
		n, [0.6, 0.6, 0.6, 0.6])
	if arch:
		_qf([o - t * hw + Vector3(0, y1, 0), o + t * hw + Vector3(0, y1, 0), o + Vector3(0, y1 + 0.45, 0)], n, [0.6, 0.6, 0.6])
	use("timber")
	var f := n * 0.05
	beam(o - t * (hw + 0.06) + Vector3(0, y0 - 0.06, 0) + f, o + t * (hw + 0.06) + Vector3(0, y0 - 0.06, 0) + f, 0.08, 0.45)
	beam(o - t * (hw + 0.06) + Vector3(0, y1, 0) + f, o + t * (hw + 0.06) + Vector3(0, y1, 0) + f, 0.07, 0.45)
	for sg in [-1.0, 1.0]:
		beam(o + t * sg * (hw + 0.02) + Vector3(0, y0, 0) + f, o + t * sg * (hw + 0.02) + Vector3(0, y1, 0) + f, 0.07, 0.42)
	beam(o + Vector3(0, y0, 0) + f, o + Vector3(0, y1, 0) + f, 0.035, 0.4)
	beam(o - t * hw + Vector3(0, (y0 + y1) * 0.5, 0) + f, o + t * hw + Vector3(0, (y0 + y1) * 0.5, 0) + f, 0.035, 0.4)


## The room's furniture ("lo") and its ceiling ("up").
func _inn_room(s: Dictionary) -> void:
	var P := inn_plan(s, city)
	var ix: float = P["ix"]
	var iz: float = P["iz"]
	var dx: float = P["door_x"]
	var dw := INN_DOOR_W * 0.5
	var fl := INN_FLOOR
	_layer("lo")
	# The door's two leaves, swung in against the front wall
	for sg in [-1.0, 1.0]:
		var h := Vector3(dx + sg * dw, 0, iz - 0.07)
		var along := Vector3(sg * cos(0.2), 0, -sin(0.2))
		var nrm := Vector3(-along.z, 0, along.x)
		var c := h + along * 0.54
		use("plank")
		cuboid(c + Vector3(0, fl + 1.36, 0), along * 0.53, Vector3(0, 1.34, 0), nrm * 0.055, 0.46)
		use("iron")
		for yy in [0.55, 2.25]:
			cuboid(c + Vector3(0, fl + yy, 0), along * 0.5, Vector3(0, 0.06, 0), nrm * 0.075, 0.35)
		var ring := c - along * 0.32 + Vector3(0, fl + 1.25, 0) - nrm * 0.1
		cuboid(ring, along * 0.07, Vector3(0, 0.07, 0), nrm * 0.02, 0.4)
	# Hearth: a stone breast with the fire box open to the room, a raised hearthstone, a timber mantel
	var hc: Vector2 = P["hearth"][0]
	var hzw: float = P["hearth"][1]
	var bx := ix + 0.01
	use("stone")
	for sg in [-1.0, 1.0]:   # the cheeks
		cuboid(Vector3(bx - 0.6, fl + 0.6, hc.y + sg * (hzw - 0.22)), Vector3(0.6, 0, 0), Vector3(0, 0.6, 0), Vector3(0, 0, 0.22), 0.5)
	cuboid(Vector3(bx - 0.25, fl + 0.6, hc.y), Vector3(0.25, 0, 0), Vector3(0, 0.6, 0), Vector3(0, 0, hzw - 0.44), 0.3)   # (back)
	cuboid(Vector3(bx - 0.6, (fl + 1.2 + INN_HEARTH_TOP) * 0.5, hc.y), Vector3(0.6, 0, 0),
		Vector3(0, (INN_HEARTH_TOP - fl - 1.2) * 0.5, 0), Vector3(0, 0, hzw), 0.48)   # (the breast over the opening)
	cuboid(Vector3(bx - 0.75, fl + 0.07, hc.y), Vector3(0.75, 0, 0), Vector3(0, 0.07, 0), Vector3(0, 0, hzw + 0.15), 0.55)   # hearthstone
	use("timber")
	cuboid(Vector3(bx - 0.66, fl + 1.3, hc.y), Vector3(0.68, 0, 0), Vector3(0, 0.09, 0), Vector3(0, 0, hzw + 0.12), 0.42)   # mantel
	# The fire: crossed logs, a bed of embers, three flames
	var fc := Vector3(bx - 0.62, fl + 0.14, hc.y)
	beam(fc + Vector3(-0.15, 0.08, -0.35), fc + Vector3(0.12, 0.1, 0.3), 0.08, 0.3)
	beam(fc + Vector3(0.1, 0.1, -0.32), fc + Vector3(-0.18, 0.14, 0.32), 0.08, 0.32)
	use("lamp")
	for k in 5:
		var e := fc + Vector3(-0.15 + (k % 3) * 0.12, 0.03, -0.24 + k * 0.12)
		cuboid(e, Vector3(0.06, 0, 0.03), Vector3(0, 0.03, 0), Vector3(-0.02, 0, 0.06), 0.6)
	_flame(fc + Vector3(0, 0.12, 0), 0.17, 0.75, 0.3)
	_flame(fc + Vector3(0.05, 0.1, -0.2), 0.12, 0.5, 1.1)
	_flame(fc + Vector3(-0.02, 0.1, 0.21), 0.12, 0.55, 0.7)
	# Little things on the mantel: two jugs and a pot
	_jug(Vector3(bx - 0.6, fl + 1.39, hc.y - 0.65), "copper", 0.8)
	_jug(Vector3(bx - 0.6, fl + 1.39, hc.y + 0.7), "plank", 1.0)
	# Bar counter: a plank body, a thick top with an overhang, a foot rail; shelves of jugs on the wall behind
	var co: Array = P["counter"]
	var x0: float = co[0]
	var x1: float = co[1]
	var cz: float = co[2]
	var mx := (x0 + x1) * 0.5
	var hl := (x1 - x0) * 0.5
	use("plank")
	cuboid(Vector3(mx, fl + 0.45, cz), Vector3(hl, 0, 0), Vector3(0, 0.45, 0), Vector3(0, 0, 0.3), 0.4)
	use("timber")
	cuboid(Vector3(mx + 0.06, fl + 0.98, cz + 0.08), Vector3(hl + 0.06, 0, 0), Vector3(0, 0.07, 0), Vector3(0, 0, 0.44), 0.52)
	for xx in [x1 - 0.05, mx]:
		beam(Vector3(xx, fl, cz + 0.33), Vector3(xx, fl + 0.92, cz + 0.33), 0.08, 0.38)
	beam(Vector3(x0 + 0.1, fl + 0.22, cz + 0.45), Vector3(x1 + 0.05, fl + 0.22, cz + 0.45), 0.045, 0.35)
	for yy in [1.7, 2.35]:
		use("timber")
		cuboid(Vector3(mx - 0.2, fl + yy, -iz + 0.17), Vector3(hl - 0.4, 0, 0), Vector3(0, 0.04, 0), Vector3(0, 0, 0.17), 0.5)
		for k in 7:
			var jx := x0 + 0.55 + k * (2.0 * hl - 1.4) / 6.0
			_jug(Vector3(jx, fl + yy + 0.04, -iz + 0.17), "copper" if (k + int(yy * 10)) % 3 == 0 else "plank", 0.65 + 0.1 * (k % 3))
	for k in 3:   # tankards on the counter
		_jug(Vector3(x0 + 1.2 + k * 1.15, fl + 1.05, cz + 0.12), "copper", 0.55)
	# A lantern on the counter's end
	use("iron")
	var lp := Vector3(x1 - 0.3, fl + 1.05, cz)
	cuboid(lp + Vector3(0, 0.05, 0), Vector3(0.13, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.13), 0.3)
	cuboid(lp + Vector3(0, 0.47, 0), Vector3(0.15, 0, 0), Vector3(0, 0.04, 0), Vector3(0, 0, 0.15), 0.3)
	use("lamp")
	lathe(lp + Vector3(0, 0.1, 0), [Vector2(0.0, 0.0), Vector2(0.1, 0.0), Vector2(0.11, 0.18), Vector2(0.09, 0.33), Vector2(0.0, 0.33)], 6, 0.7)
	# Tables, benches, stools, barrels
	for p in P["props"]:
		var at: Vector2 = p[1]
		match String(p[0]):
			"table":
				_table(Vector3(at.x, fl, at.y))
			"stool":
				_stool(Vector3(at.x, fl, at.y), float(p[2]))
			"barrel":
				_detail("decor:cider_barrel", Transform3D(Basis(Vector3.UP, float(p[2])), Vector3(at.x, fl, at.y)))
			_:
				_detail(String(p[0]), Transform3D(Basis(Vector3.UP, float(p[2])), Vector3(at.x, fl, at.y)))
	# The ceiling and its joists (hidden with the floor above when the camera looks in)
	_layer("up")
	use("plank")
	var cy := STOREY - 0.02
	_qf([Vector3(ix, cy, iz), Vector3(-ix, cy, iz), Vector3(-ix, cy, -iz), Vector3(ix, cy, -iz)], Vector3.DOWN, [0.3, 0.3, 0.3, 0.3])
	use("timber")
	for k in 4:
		var jx := -ix + (k + 0.5) * ix * 0.5
		beam(Vector3(jx, cy - 0.16, -iz), Vector3(jx, cy - 0.16, iz), 0.15, 0.36)


## A table (plank top on four chunky legs and a stretcher) with a bench on each long side, and a tankard and
## a candle on it.
func _table(c: Vector3) -> void:
	use("timber")
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			beam(c + Vector3(sx * 0.78, 0, sz * 0.32), c + Vector3(sx * 0.74, 0.92, sz * 0.3), 0.07, 0.36)
	beam(c + Vector3(-0.78, 0.3, 0), c + Vector3(0.78, 0.3, 0), 0.05, 0.34)
	use("plank")
	cuboid(c + Vector3(0, 0.98, 0), Vector3(0.95, 0, 0), Vector3(0, 0.06, 0), Vector3(0, 0, 0.47), 0.5)
	for sz in [-1.0, 1.0]:
		var b := c + Vector3(0, 0, sz * 0.86)
		cuboid(b + Vector3(0, 0.52, 0), Vector3(0.88, 0, 0), Vector3(0, 0.05, 0), Vector3(0, 0, 0.17), 0.48)
		use("timber")
		for sx in [-1.0, 1.0]:
			cuboid(b + Vector3(sx * 0.66, 0.24, 0), Vector3(0.05, 0, 0), Vector3(0, 0.24, 0), Vector3(0, 0, 0.14), 0.36)
		use("plank")
	_jug(c + Vector3(-0.45, 1.04, 0.12), "copper", 0.55)
	_jug(c + Vector3(0.3, 1.04, -0.15), "copper", 0.55)
	use("iron")
	cuboid(c + Vector3(0.05, 1.06, 0.18), Vector3(0.1, 0, 0), Vector3(0, 0.02, 0), Vector3(0, 0, 0.1), 0.35)
	use("lamp")
	lathe(c + Vector3(0.05, 1.08, 0.18), [Vector2(0.0, 0.0), Vector2(0.04, 0.0), Vector2(0.04, 0.16), Vector2(0.0, 0.2)], 5, 0.75)


## A three-legged stool with a square seat, turned by yaw.
func _stool(c: Vector3, yaw: float) -> void:
	var r := Basis(Vector3.UP, yaw)
	use("timber")
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0
		var foot := c + r * Vector3(cos(a) * 0.27, 0, sin(a) * 0.27)
		var top := c + r * Vector3(cos(a) * 0.15, 0.7, sin(a) * 0.15)
		beam(foot, top, 0.04, 0.36)
	use("plank")
	cuboid(c + Vector3(0, 0.74, 0), r * Vector3(0.24, 0, 0), Vector3(0, 0.05, 0), r * Vector3(0, 0, 0.24), 0.5)


## A jug or tankard (a six-sided turned body), `k` scales it.
func _jug(at: Vector3, mat: String, k: float) -> void:
	use(mat)
	lathe(at, [Vector2(0.0, 0.0), Vector2(0.11, 0.0), Vector2(0.13, 0.12), Vector2(0.1, 0.26), Vector2(0.07, 0.31),
		Vector2(0.08, 0.34), Vector2(0.0, 0.34)].map(func(v: Vector2): return v * k), 6, 0.5)


## A flame: a four-sided spike, twisted by `rot`, glowing.
func _flame(c: Vector3, r: float, h: float, rot: float) -> void:
	use("lamp")
	var base: Array = []
	for k in 4:
		var a := rot + TAU * k / 4.0
		base.append(c + Vector3(cos(a) * r, h * 0.22, sin(a) * r))
	var tip := c + Vector3(r * 0.25, h, 0)
	var foot := c
	for k in 4:
		var p: Vector3 = base[k]
		var q: Vector3 = base[(k + 1) % 4]
		for apex in [tip, foot]:
			var n: Vector3 = (p + q + (apex as Vector3)) / 3.0 - (c + Vector3(0, h * 0.22, 0))
			_qf([p, q, apex], n.normalized(), [0.7, 0.7, 0.9 if apex == tip else 0.5])


## The village well: a hollow stone ring with a coping lip and dark water inside, two posts and a tie
## beam, a windlass (axle, a drum wound with rope, a crank), a banded bucket hanging on the rope and a
## second one standing on the ground, under a small gable roof (the theme's roof, spec "roof_mat").
func _well(s: Dictionary) -> void:
	var ro := 1.35
	var ri := 0.92
	use("stone")
	lathe(Vector3.ZERO, [Vector2(ro, -0.6), Vector2(ro, 0.82), Vector2(ro + 0.12, 0.86), Vector2(ro + 0.12, 1.04),
		Vector2(ri - 0.06, 1.04), Vector2(ri - 0.06, 0.86), Vector2(ri, 0.82), Vector2(ri, 0.15)], 18,
		[0.42, 0.5, 0.55, 0.6, 0.62, 0.45, 0.3, 0.12])
	disc(Vector3(0, 0.15, 0), ri, 18, 0.02)   # the water: the stone ramp's darkest tone
	# Posts on the ring, braced, with a tie beam under the roof
	use("timber")
	for sx in [-1.0, 1.0]:
		beam(Vector3(sx * 1.12, 0.95, 0), Vector3(sx * 1.12, 3.2, 0), 0.11, 0.45)
		beam(Vector3(sx * 1.12, 2.55, 0), Vector3(sx * 0.6, 3.12, 0), 0.06, 0.4)
	beam(Vector3(-1.3, 3.14, 0), Vector3(1.3, 3.14, 0), 0.09, 0.5)
	# Windlass: axle through both posts, a drum wound with rope, a crank on one end
	var ay := 1.95
	beam(Vector3(-1.32, ay, 0), Vector3(1.32, ay, 0), 0.06, 0.5)
	use("plank")
	lathe_x(Vector3(0, ay, 0), [Vector2(0.17, -0.55), Vector2(0.17, 0.55)], 10, 0.5)
	use("rope")
	for k in 9:
		var xk := -0.4 + k * 0.1
		lathe_x(Vector3(xk, ay, 0), [Vector2(0.2, -0.045), Vector2(0.215, 0.0), Vector2(0.2, 0.045)], 10, 0.55 + 0.04 * (k % 2))
	use("timber")
	beam(Vector3(1.38, ay, 0), Vector3(1.38, ay - 0.38, 0.12), 0.05, 0.45)
	beam(Vector3(1.38, ay - 0.38, 0.12), Vector3(1.68, ay - 0.38, 0.12), 0.045, 0.55)
	# Rope down to the hanging bucket (half in the shaft, just above the lip)
	var hb := Vector3(0.0, 1.18, 0.2)
	use("rope")
	beam(Vector3(0.0, ay - 0.05, 0.2), hb + Vector3(0, 0.62, 0), 0.025, 0.6)
	_bucket(hb, 0.0)
	_bucket(Vector3(1.85, 0.0, 0.75), 0.6)
	# Roof
	var rk := String(s.get("roof_mat", "roof"))
	_pitched(1.4, 0.5, 3.22, 1.35, false, rk if rk != "thatch" else "roof_wood", 0.5, "timber", 0.45, false, false, 0.22)


## A wooden bucket (tapered staves, two iron bands, an iron bail) with its foot at `at`.
func _bucket(at: Vector3, yaw: float) -> void:
	use("plank")
	lathe(at, [Vector2(0.21, 0.0), Vector2(0.27, 0.5), Vector2(0.24, 0.5), Vector2(0.19, 0.06)], 12, [0.45, 0.6, 0.35, 0.2])
	disc(at + Vector3(0, 0.06, 0), 0.19, 12, 0.3)
	use("iron")
	for yb in [0.1, 0.4]:
		var r: float = 0.21 + 0.06 * float(yb) / 0.5 + 0.012
		lathe(at, [Vector2(r, yb - 0.035), Vector2(r, yb + 0.035)], 12, [0.5, 0.5])
	var d := Vector3(cos(yaw), 0, sin(yaw))
	var top := at + Vector3(0, 0.5, 0)
	beam(top - d * 0.27, top + Vector3(0, 0.2, 0) - d * 0.12, 0.018, 0.5)
	beam(top + Vector3(0, 0.2, 0) - d * 0.12, top + Vector3(0, 0.2, 0) + d * 0.12, 0.018, 0.5)
	beam(top + Vector3(0, 0.2, 0) + d * 0.12, top + d * 0.27, 0.018, 0.5)


# ------------------------------------------------------------------ parts

## Door, windows and braces. Each straight edge is split into bays by posts; a bay gets the door, a
## window (kit pieces), or on framed walls a diagonal brace.
func _openings(s: Dictionary, poly: PackedVector2Array, y0: float, f: int, framed: bool, tower: bool, wall: String) -> void:
	var m := poly.size()
	var front := -1
	var best := -1e9
	for i in m:
		var a := poly[i]
		var b := poly[(i + 1) % m]
		var mid := (a + b) * 0.5
		var score := mid.y - absf(mid.x) * 0.3 + a.distance_to(b) * 0.05
		if score > best:
			best = score
			front = i
	var win: String = "window_arch" if wall in ["stone", "moonstone"] else String(style.get("window", "window_shutter"))
	var seed_i := int(s.get("seed", 0)) + f * 31
	for i in m:
		var a := poly[i]
		var b := poly[(i + 1) % m]
		var l := a.distance_to(b)
		var tdir := (b - a) / maxf(l, 1e-4)
		var nn := Vector2(tdir.y, -tdir.x)
		if tower:
			if f == 0 and i == front:
				_place("door_arch", Vector2(0, (a.y + b.y) * 0.5), Vector2(1, 0), Vector2(0, 1), y0)
			elif (i + f * 3) % 4 == 0:
				_slit((a + b) * 0.5, tdir, nn, y0)
			continue
		if l < 1.8:
			continue
		var bays := 2 if l > 5.5 else 1
		var bl := l / bays
		if framed and bays == 2:
			var pm := a + tdir * bl
			use("timber")
			beam(_v3(pm, nn, y0), _v3(pm, nn, y0 + STOREY), BEAM, 0.45)
		for k in bays:
			var c := a + tdir * bl * (k + 0.5)
			var h := hash(seed_i * 977 + i * 13 + k) % 100
			if f == 0 and i == front and k == (0 if bays == 1 else (seed_i % 2)):
				_place("door_arch", c, tdir, nn, y0)
				s["door_x"] = c.x
			elif bl > 2.0 and (h < 70 or not framed or i == front):
				_place(win, c, tdir, nn, y0 + (1.55 if win == "window_shutter" else 1.05))
			elif framed and bl > 1.6:
				var p0 := a + tdir * (bl * k + 0.3)
				var p1 := a + tdir * (bl * (k + 1) - 0.3)
				use("timber")
				if h % 2 == 0:
					beam(_v3(p0, nn, y0 + 0.35), _v3(p1, nn, y0 + STOREY - 0.35), BEAM * 0.8, 0.5)
				else:
					beam(_v3(p1, nn, y0 + 0.35), _v3(p0, nn, y0 + STOREY - 0.35), BEAM * 0.8, 0.5)


func _place(piece: String, c: Vector2, tdir: Vector2, nn: Vector2, y: float) -> void:
	var bas := Basis(Vector3(tdir.x, 0, tdir.y), Vector3.UP, Vector3(nn.x, 0, nn.y))
	_detail(piece, Transform3D(bas, Vector3(c.x, y, c.y)))


static func _v3(p: Vector2, nn: Vector2, y: float) -> Vector3:
	return Vector3(p.x + nn.x * 0.1, y, p.y + nn.y * 0.1)


## The material key a wall draws with.
static func _mkey(wall: String) -> String:
	return wall


## Timber frame: corner posts, sill and top plates (posts_only: just the corner posts, for board walls).
func _frame(poly: PackedVector2Array, y0: float, y1: float, posts_only := false) -> void:
	use("timber")
	var m := poly.size()
	for i in m:
		var a := poly[i]
		var b := poly[(i + 1) % m]
		var l := a.distance_to(b)
		if l < 0.05:
			continue
		var tdir := (b - a) / l
		var nn := Vector2(tdir.y, -tdir.x)
		var o := nn * 0.1
		if not posts_only:
			beam(Vector3(a.x + o.x, y0 + 0.15, a.y + o.y), Vector3(b.x + o.x, y0 + 0.15, b.y + o.y), BEAM, 0.45)
			beam(Vector3(a.x + o.x, y1 - 0.15, a.y + o.y), Vector3(b.x + o.x, y1 - 0.15, b.y + o.y), BEAM, 0.45)
		var po := a.normalized() * 0.12
		beam(Vector3(a.x + po.x, y0, a.y + po.y), Vector3(a.x + po.x, y1, a.y + po.y), BEAM * 1.25, 0.38)


func _slit(c: Vector2, tdir: Vector2, nn: Vector2, y0: float) -> void:
	var p := Vector3(c.x + nn.x * 0.06, y0 + 1.9, c.y + nn.y * 0.06)
	use("stone")
	cuboid(p, Vector3(tdir.x, 0, tdir.y) * 0.36, Vector3(0, 0.9, 0), Vector3(nn.x, 0, nn.y) * 0.1, 0.4)
	use("iron")
	cuboid(p + Vector3(nn.x, 0, nn.y) * 0.06, Vector3(tdir.x, 0, tdir.y) * 0.15, Vector3(0, 0.68, 0),
		Vector3(nn.x, 0, nn.y) * 0.07, 0.3)


## Gable or hip roof over a hx × hz top, ridge along the longer side. Each plane has a flatter lower
## part (FLARE of its run) for the WoW-style kick at the eaves; eaves overhang by o.
func _pitched(hx: float, hz: float, yt: float, p: float, hip: bool, rkey: String, rs: float,
		wall: String, ws: float, framed: bool, chimney: bool, o := 0.65) -> void:
	var thatch := rkey == "thatch"
	if thatch:
		o += 0.25
	var swap := hz > hx
	var L := hz if swap else hx
	var S := hx if swap else hz
	var run := S + o
	var yr := yt + S * p
	var ym := yr - (1.0 - FLARE) * run * p                      # the kink
	var ye := ym - FLARE * run * p * 0.55                       # the flatter kick down to the eave
	var Ex := L + o
	var Ez := run
	var Mz := (1.0 - FLARE) * run
	var Mx := (Ex - FLARE * run) if hip else Ex
	var Lr := maxf(Mx - Mz, 0.0) if hip else Ex
	var th := 0.62 if thatch else 0.26   # (thatch: a deep, soft-edged straw coat)
	use(rkey)
	for sz in [-1.0, 1.0]:
		var ua := _rp(1, 0, 0, swap)
		var va := _rp(0, 0, sz, swap)
		slab(_rp(-Ex, ye, sz * Ez, swap), _rp(Ex, ye, sz * Ez, swap), _rp(Mx, ym, sz * Mz, swap), _rp(-Mx, ym, sz * Mz, swap),
			th, rs - 0.04, rs, ua, va)
		slab(_rp(-Mx, ym, sz * Mz, swap), _rp(Mx, ym, sz * Mz, swap), _rp(Lr, yr, 0, swap), _rp(-Lr, yr, 0, swap),
			th, rs, rs + 0.08, ua, va)
	if hip:
		for sx in [-1.0, 1.0]:
			var ua := _rp(0, 0, 1, swap)
			var va := _rp(sx, 0, 0, swap)
			slab(_rp(sx * Ex, ye, -Ez, swap), _rp(sx * Ex, ye, Ez, swap), _rp(sx * Mx, ym, Mz, swap), _rp(sx * Mx, ym, -Mz, swap),
				th, rs - 0.04, rs, ua, va)
			slab(_rp(sx * Mx, ym, -Mz, swap), _rp(sx * Mx, ym, Mz, swap), _rp(sx * Lr, yr, 0, swap), _rp(sx * Lr, yr, 0, swap),
				th, rs, rs + 0.08, ua, va)
	else:
		# Gable ends follow the roof's profile (eave kick included), in the top storey's wall material
		var y_at := func(z: float) -> float:
			var dz := absf(z)
			return yr - dz * p if dz <= Mz else ym - (dz - Mz) * p * 0.55
		for sx in [-1.0, 1.0]:
			var pts := [Vector2(-S, yt), Vector2(S, yt), Vector2(S, y_at.call(S) - th), Vector2(Mz, ym - th),
				Vector2(0, yr - th), Vector2(-Mz, ym - th), Vector2(-S, y_at.call(S) - th)]
			if Mz > S:
				pts = [Vector2(-S, yt), Vector2(S, yt), Vector2(S, y_at.call(S) - th), Vector2(0, yr - th),
					Vector2(-S, y_at.call(S) - th)]
			use(_mkey(wall))
			var ctr := Vector3(sx * L, yt + (yr - yt) * 0.35, 0)
			var nrm := _rp(sx, 0, 0, swap)
			for k in pts.size():
				var a2: Vector2 = pts[k]
				var b2: Vector2 = pts[(k + 1) % pts.size()]
				face([_rp(ctr.x, ctr.y, ctr.z, swap), _rp(sx * L, a2.y, a2.x, swap), _rp(sx * L, b2.y, b2.x, swap)],
					nrm, [ws + 0.05, ws + 0.05, ws + 0.05])
			if framed:
				use("timber")
				beam(_rp(sx * (L + 0.1), yt, 0, swap), _rp(sx * (L + 0.1), yr - 0.3, 0, swap), BEAM, 0.45)
				beam(_rp(sx * (L + 0.1), yt + 0.15, -S + 0.2, swap), _rp(sx * (L + 0.1), yr - 0.35, 0, swap), BEAM * 0.8, 0.5)
				beam(_rp(sx * (L + 0.1), yt + 0.15, S - 0.2, swap), _rp(sx * (L + 0.1), yr - 0.35, 0, swap), BEAM * 0.8, 0.5)
	use(rkey)
	if Lr > 0.01 and thatch:   # a fat rolled ridge of straw
		beam(_rp(-Lr - (0.3 if not hip else 0.0), yr + 0.05, 0, swap), _rp(Lr + (0.3 if not hip else 0.0), yr + 0.05, 0, swap), 0.42, 0.62)
	elif Lr > 0.01:   # a chunky ridge cap
		beam(_rp(-Lr - (0.15 if not hip else 0.0), yr + 0.1, 0, swap), _rp(Lr + (0.15 if not hip else 0.0), yr + 0.1, 0, swap), 0.22, 0.3)
	if chimney:
		var cp := _rp(L - 1.0, 0, S * 0.35, swap)
		var top := yr + 0.5
		use("stone")
		if _hollow:   # (the stack rises from the hearth in the inn's room: its foot is in the room's layer)
			_layer("lo")
			var y0 := INN_HEARTH_TOP
			cuboid(Vector3(cp.x, (y0 + STOREY) * 0.5, cp.z), Vector3(0.55, 0, 0), Vector3(0, (STOREY - y0) * 0.5, 0), Vector3(0, 0, 0.55), 0.5)
			_layer("up")
			cuboid(Vector3(cp.x, (STOREY + top) * 0.5, cp.z), Vector3(0.55, 0, 0), Vector3(0, (top - STOREY) * 0.5, 0), Vector3(0, 0, 0.55), 0.5)
		else:
			cuboid(Vector3(cp.x, top * 0.5, cp.z), Vector3(0.55, 0, 0), Vector3(0, top * 0.5, 0), Vector3(0, 0, 0.55), 0.5)
		_detail("chimney_cap", Transform3D(Basis(), Vector3(cp.x, top, cp.z)))


static func _rp(x: float, y: float, z: float, swap: bool) -> Vector3:
	return Vector3(z, y, x) if swap else Vector3(x, y, z)


## Conical tower roof with the same eave kick.
func _cone(r: float, yt: float, p: float, rkey: String, rs: float) -> void:
	var o := 0.75
	var run := r + o
	var apex_y := yt + r * p
	var rm := (1.0 - FLARE) * run
	var ym := apex_y - rm * p
	var ye := ym - FLARE * run * p * 0.55
	var segs := 20
	use(rkey)
	for k in segs:
		var a0 := TAU * k / segs
		var a1 := TAU * (k + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var e0 := d0 * run + Vector3(0, ye, 0)
		var e1 := d1 * run + Vector3(0, ye, 0)
		var m0 := d0 * rm + Vector3(0, ym, 0)
		var m1 := d1 * rm + Vector3(0, ym, 0)
		var ap := Vector3(0, apex_y, 0)
		var tang := (d1 - d0).normalized()
		var outw := ((d0 + d1) * 0.5).normalized()
		slab(e0, e1, m1, m0, 0.26, rs - 0.04, rs, tang, outw)
		slab(m0, m1, ap, ap, 0.26, rs, rs + 0.08, tang, outw)
	use("timber")
	beam(Vector3(0, apex_y - 0.4, 0), Vector3(0, apex_y + 1.5, 0), 0.07, 0.4)
	use("plaster")
	cuboid(Vector3(0.45, apex_y + 1.15, 0), Vector3(0.42, 0, 0), Vector3(0, 0.27, 0), Vector3(0, 0, 0.03), 0.6)


# ------------------------------------------------------------------ geometry helpers

## A surface of revolution round the vertical axis through `c`: `prof` is (radius, height) points,
## the surface faces the side the profile turns to (up the outside, across the top, down the inside:
## a hollow ring). `shades` per profile point (or one shade for all).
func lathe(c: Vector3, prof: Array, segs: int, shades: Variant) -> void:
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var t := Vector3(-sin((a0 + a1) * 0.5), 0, cos((a0 + a1) * 0.5))
		for j in prof.size() - 1:
			var p0: Vector2 = prof[j]
			var p1: Vector2 = prof[j + 1]
			var q := [c + d0 * p0.x + Vector3(0, p0.y, 0), c + d1 * p0.x + Vector3(0, p0.y, 0),
				c + d1 * p1.x + Vector3(0, p1.y, 0), c + d0 * p1.x + Vector3(0, p1.y, 0)]
			var mid := (d0 + d1).normalized()
			var pd := mid * (p1.x - p0.x) + Vector3(0, p1.y - p0.y, 0)
			if pd.length_squared() < 1e-8:
				continue
			var n := pd.cross(t).normalized()
			var s0 := float(shades[j]) if shades is Array else float(shades)
			var s1 := float(shades[j + 1]) if shades is Array else float(shades)
			face(q, n, [s0, s0, s1, s1], t, -pd.normalized())


## The same round the X axis (an axle, a drum): prof is (radius, x offset).
func lathe_x(c: Vector3, prof: Array, segs: int, s: float) -> void:
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var d0 := Vector3(0, cos(a0), sin(a0))
		var d1 := Vector3(0, cos(a1), sin(a1))
		var t := Vector3(0, -sin((a0 + a1) * 0.5), cos((a0 + a1) * 0.5))
		for j in prof.size() - 1:
			var p0: Vector2 = prof[j]
			var p1: Vector2 = prof[j + 1]
			var q := [c + d0 * p0.x + Vector3(p0.y, 0, 0), c + d1 * p0.x + Vector3(p0.y, 0, 0),
				c + d1 * p1.x + Vector3(p1.y, 0, 0), c + d0 * p1.x + Vector3(p1.y, 0, 0)]
			var mid := (d0 + d1).normalized()
			var pd := mid * (p1.x - p0.x) + Vector3(p1.y - p0.y, 0, 0)
			var n := t.cross(pd).normalized()
			face([q[1], q[0], q[3], q[2]], n, [s, s, s, s], t, pd.normalized())


## A flat round lid facing up (water, a bucket's floor).
func disc(c: Vector3, r: float, segs: int, s: float) -> void:
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		face([c + Vector3(cos(a0), 0, sin(a0)) * r, c + Vector3(cos(a1), 0, sin(a1)) * r, c], Vector3.UP, [s, s, s])


## A w × d footprint (centred), grown by `grow`, corners rounded with radius r in `seg` segments
## (seg 0 = sharp, 1 = bevel). Counter-clockwise from +X toward +Z; outward normal of edge a→b is
## (dir.y, -dir.x).
static func outline(w: float, d: float, r: float, seg: int, grow: float) -> PackedVector2Array:
	var hx := w * 0.5 + grow
	var hz := d * 0.5 + grow
	var out := PackedVector2Array()
	var rr := 0.0 if seg == 0 else minf(r + grow, minf(hx, hz))
	var centres := [Vector2(hx - rr, hz - rr), Vector2(-(hx - rr), hz - rr), Vector2(-(hx - rr), -(hz - rr)), Vector2(hx - rr, -(hz - rr))]
	for c in 4:
		if seg == 0:
			out.append(Vector2(hx if c == 0 or c == 3 else -hx, hz if c < 2 else -hz))
			continue
		for k in seg + 1:
			var a := PI * 0.5 * (c + float(k) / seg)
			var q: Vector2 = centres[c] + Vector2(cos(a), sin(a)) * rr
			if out.is_empty() or out[out.size() - 1].distance_to(q) > 0.01:
				out.append(q)
	if out.size() > 2 and out[0].distance_to(out[out.size() - 1]) < 0.01:
		out.remove_at(out.size() - 1)
	return out


func _v(p: Vector3, n: Vector3, uv: Vector2, s: float) -> void:
	var q := p
	var nn := n
	if _age > 0.0:   # through the age field; the normal from the field's local tilt
		q = _warp(p)
		var t1 := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
		var t2 := n.cross(t1)
		var m := (_warp(p + t1 * 0.05) - q).cross(_warp(p + t2 * 0.05) - q)
		if m.length_squared() > 1e-12:
			m = m.normalized()
			nn = m if m.dot(n) > 0.0 else -m
	_used[_sk] = true
	_cur.set_normal(xf.basis * nn)
	_cur.set_uv(uv)
	_cur.set_color(Color(s, s, s))
	_cur.add_vertex(xf * q)


## How many pieces an edge of length l is cut into (only when aged, so the warp can bend it).
func _segs(l: float) -> int:
	return clampi(ceili(l / SUB - 0.15), 1, 16) if _age > 0.0 else 1


## A triangle or convex quad, tessellated for the age warp: pos, uv and shade interpolated.
func _patch(pts: Array, n: Vector3, uvs: Array, shades: Array) -> void:
	if pts.size() == 4:
		var p0: Vector3 = pts[0]
		var p1: Vector3 = pts[1]
		var p2: Vector3 = pts[2]
		var p3: Vector3 = pts[3]
		var nu := _segs(maxf(p0.distance_to(p1), p3.distance_to(p2)))
		var nv := _segs(maxf(p0.distance_to(p3), p1.distance_to(p2)))
		var at := func(u: float, v: float) -> Array:
			var w := [(1.0 - u) * (1.0 - v), u * (1.0 - v), u * v, (1.0 - u) * v]
			var pp := Vector3.ZERO
			var uu := Vector2.ZERO
			var ss := 0.0
			for k in 4:
				pp += (pts[k] as Vector3) * w[k]
				uu += (uvs[k] as Vector2) * w[k]
				ss += float(shades[k]) * w[k]
			return [pp, uu, ss]
		for i in nu:
			for j in nv:
				var c0: Array = at.call(float(i) / nu, float(j) / nv)
				var c1: Array = at.call(float(i + 1) / nu, float(j) / nv)
				var c2: Array = at.call(float(i + 1) / nu, float(j + 1) / nv)
				var c3: Array = at.call(float(i) / nu, float(j + 1) / nv)
				for c in [c0, c1, c2, c0, c2, c3]:
					_v(c[0], n, c[1], c[2])
		return
	var longest := 0.0
	for k in 3:
		longest = maxf(longest, (pts[k] as Vector3).distance_to(pts[(k + 1) % 3]))
	var sn := _segs(longest)
	var bary := func(i: int, j: int) -> Array:
		var a := float(i) / sn
		var b := float(j) / sn
		var w := [1.0 - a - b, a, b]
		var pp := Vector3.ZERO
		var uu := Vector2.ZERO
		var ss := 0.0
		for k in 3:
			pp += (pts[k] as Vector3) * w[k]
			uu += (uvs[k] as Vector2) * w[k]
			ss += float(shades[k]) * w[k]
		return [pp, uu, ss]
	for i in sn:
		for j in sn - i:
			var tri := [bary.call(i, j), bary.call(i + 1, j), bary.call(i, j + 1)]
			if i + j < sn - 1:
				tri.append_array([bary.call(i + 1, j), bary.call(i + 1, j + 1), bary.call(i, j + 1)])
			for c in tri:
				_v(c[0], n, c[1], c[2])


## Walls of a polygon from y0 to y1, texture running continuously round the perimeter; shade s0 at
## the foot, s1 at the top; a flat cap on top (shade cap).
func prism(poly: PackedVector2Array, y0: float, y1: float, s0: float, s1: float, cap: float) -> void:
	var tile: float = TILE.get(_key, 2.0)
	var m := poly.size()
	var ctr := Vector2.ZERO
	for q in poly:
		ctr += q
	ctr /= m
	var u := 0.0
	for i in m:
		var a := poly[i]
		var b := poly[(i + 1) % m]
		var dv := b - a
		var l := dv.length()
		if l < 1e-4:
			continue
		var n := Vector3(dv.y, 0, -dv.x).normalized()
		var A0 := Vector3(a.x, y0, a.y)
		var B0 := Vector3(b.x, y0, b.y)
		var B1 := Vector3(b.x, y1, b.y)
		var A1 := Vector3(a.x, y1, a.y)
		var ua := Vector2(u, -y0) / tile
		var ub := Vector2(u + l, -y0) / tile
		var ub1 := Vector2(u + l, -y1) / tile
		var ua1 := Vector2(u, -y1) / tile
		_patch([A0, B0, B1, A1], n, [ua, ub, ub1, ua1], [s0, s0, s1, s1])
		var C := Vector3(ctr.x, y1, ctr.y)
		_patch([A1, B1, C], Vector3.UP, [Vector2(a.x, a.y) / tile, Vector2(b.x, b.y) / tile, ctr / tile], [cap, cap, cap])
		u += l


## A flat polygon (3 or 4 points, convex) with planar UVs: along u_axis / v_axis if given, otherwise
## a horizontal tangent and down (walls) or x / z (floors and caps).
func face(pts: Array, n: Vector3, shades: Array, u_axis := Vector3.ZERO, v_axis := Vector3.ZERO, v_k := 1.0) -> void:
	var tile: float = TILE.get(_key, 2.0)
	if u_axis == Vector3.ZERO:
		if absf(n.y) < 0.6:
			u_axis = Vector3(-n.z, 0, n.x).normalized()
			v_axis = Vector3.DOWN
		else:
			u_axis = Vector3.RIGHT
			v_axis = Vector3.BACK
	var uv := []
	for p: Vector3 in pts:
		uv.append(Vector2(p.dot(u_axis), p.dot(v_axis) * v_k) / tile)
	if pts.size() <= 4:
		_patch(pts, n, uv, shades)
		return
	for k in range(1, pts.size() - 1):
		_patch([pts[0], pts[k], pts[k + 1]], n, [uv[0], uv[k], uv[k + 1]], [shades[0], shades[k], shades[k + 1]])


## Box from a centre and three half-extent vectors; texture U runs along each face's longer side.
func cuboid(c: Vector3, ax: Vector3, ay: Vector3, az: Vector3, s: float) -> void:
	for axis in [[ax, ay, az], [ay, az, ax], [az, ax, ay]]:
		var u: Vector3 = axis[0]
		var v: Vector3 = axis[1]
		var w: Vector3 = axis[2]
		if u.length() < 1e-6:
			continue
		var along := v if v.length() >= w.length() else w
		var across := w if v.length() >= w.length() else v
		for sgn in [-1.0, 1.0]:
			var f: Vector3 = c + u * sgn
			var nrm: Vector3 = u.normalized() * sgn
			var sh := s + (0.04 if nrm.y > 0.7 else 0.0)
			face([f - v - w, f + v - w, f + v + w, f - v + w], nrm, [sh, sh, sh, sh],
				along.normalized(), across.normalized())


func beam(a: Vector3, b: Vector3, th: float, s: float) -> void:
	var z := b - a
	var l := z.length()
	if l < 1e-4:
		return
	var zd := z / l
	var up := Vector3.UP if absf(zd.y) < 0.95 else Vector3.RIGHT
	var x := up.cross(zd).normalized()
	var y := zd.cross(x).normalized()
	cuboid((a + b) * 0.5, x * th, y * th, zd * (l * 0.5 + th * 0.5), s)


## A roof plane with thickness: e0-e1 lower edge, r1-r0 upper edge. Texture rows run along u_axis,
## down the slope along v_axis (stretched for the pitch). Shades: se at the bottom, sr at the top;
## underside and edges dark.
func slab(e0: Vector3, e1: Vector3, r1: Vector3, r0: Vector3, th: float, se: float, sr: float,
		u_axis: Vector3, v_axis: Vector3) -> void:
	var nrm := (e1 - e0).cross(r0 - e0)
	if nrm.length() < 1e-6:
		nrm = (e1 - e0).cross(r1 - e0)
	nrm = nrm.normalized()
	if nrm.y < 0:
		nrm = -nrm
	face([e0, e1, r1, r0], nrm, [se, se, sr, sr], u_axis, v_axis, 1.4)
	var dn := Vector3(0, -th, 0)
	face([e0 + dn, e1 + dn, r1 + dn, r0 + dn], -nrm, [0.12, 0.12, 0.12, 0.12], u_axis, v_axis, 1.4)
	var fn := Vector3(nrm.x, 0, nrm.z).normalized()
	face([e0 + dn, e1 + dn, e1, e0], fn, [0.25, 0.25, 0.3, 0.3])
	var sn := (e0 - e1).normalized()
	face([e0 + dn, r0 + dn, r0, e0], sn, [0.25, 0.25, 0.3, 0.3])
	face([e1 + dn, r1 + dn, r1, e1], -sn, [0.25, 0.25, 0.3, 0.3])
