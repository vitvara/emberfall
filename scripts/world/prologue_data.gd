class_name PrologueData
extends RefCounted
## The prologue's open world as baked by scripts/procgen/dev/bake_prologue.gd (PrologueGen), loaded once and
## shared by the client (HubWorld, WorldTerrain, PrologueWorld) and the realm server (walk bounds), so both
## always agree on the ground. Pure data, no scenes. Hub-local metres throughout.
##   active()            the bake exists (else the old island is used)
##   height(x, z)        the terrain (bilinear over the 2 m grid)
##   walk_y(x, z)        where feet go: the terrain, a bridge deck, or an inn's floor (and its door steps)
##   walkable(x, z)      dry land, a shallow river's bed or a bridge (not the sea, not a deep river)
##   layout              villages, roads, rivers, fords, bridges, huts, lookouts, legs, spawn (PrologueGen.layout())
##   ground_image(kind)  baked Terrain3D maps for WorldTerrain ("control", "cover")

const DIR := "res://assets/world/prologue/"
const SEA_Y := -0.55
## Terrain3D texture slots: WorldTerrain's 8 (grass dirt rock ash moss forest cobble sand), then per biome its
## own recoloured grass, dirt, moss and leaf litter (SettlementGround.GROUND_RAMPS from the biome palette).
const GROUND_BIOMES := ["meadow", "hills", "autumn", "mystic", "highland"]
const GROUND_KINDS := ["grass", "dirt", "moss", "forest"]
const BASE_ROCK := 2
const BASE_COBBLE := 6
const BASE_SAND := 7
const SNOW := 31              # Terrain3D slot of the snow on the peaks (after the villages' paving)
const SNOW_Y := 150.0         # snow lies from about here up (only the tallest mountains reach it)


## Texture slot of a biome's ground kind ("grass", "dirt", "moss", "forest").
static func tex_id(biome: String, kind: String) -> int:
	return 8 + maxi(GROUND_BIOMES.find(biome), 0) * GROUND_KINDS.size() + GROUND_KINDS.find(kind)

static var layout := {}
static var rect := Rect2()             # hub-local x/z extent of the grid
static var origin := Vector2.ZERO
static var _tried := false
static var _ok := false
static var _h := PackedFloat32Array()
static var _nx := 0
static var _nz := 0
static var _sp := 2.0
static var _deep := PackedByteArray()  # per cell: 1 under a deep river's water (not walkable)
static var _bridges: Array = []        # [a, b, dir, len, hw, y0, y1]
static var _inns: Array = []           # [at, local +X, local +Z, hx, hz, floor y, door x, ramp end z, ramp foot y]


static func active() -> bool:
	if not _tried:
		_tried = true
		_load()
	return _ok


static func _load() -> void:
	if not ResourceLoader.exists(DIR + "height.res") or not ResourceLoader.exists(DIR + "layout.res"):
		return
	var img := load(DIR + "height.res") as Image
	var lr := load(DIR + "layout.res") as Resource
	if img == null or lr == null or not lr.has_meta("layout"):
		return
	layout = lr.get_meta("layout")
	_nx = img.get_width()
	_nz = img.get_height()
	_h = img.get_data().to_float32_array()
	_sp = float(layout.get("spacing", 2.0))
	origin = layout["origin"]
	rect = Rect2(origin, Vector2(_nx - 1, _nz - 1) * _sp)
	_deep.resize(_nx * _nz)
	for r in layout.get("rivers", []):
		if String(r["kind"]) != "deep":
			continue
		var pts: PackedVector2Array = r["pts"]
		for k in pts.size():
			var hw := float(r["hw"][k]) - 0.6   # (the very edge is a wet bank, still walkable)
			var c := (pts[k] - origin) / _sp
			var rr := int(ceilf(hw / _sp))
			for dz in range(-rr, rr + 1):
				for dx in range(-rr, rr + 1):
					if Vector2(dx, dz).length() * _sp > hw:
						continue
					var x := int(c.x) + dx
					var z := int(c.y) + dz
					if x >= 0 and z >= 0 and x < _nx and z < _nz:
						_deep[z * _nx + x] = 1
	for br in layout.get("bridges", []):
		var a: Vector2 = br["a"]
		var b: Vector2 = br["b"]
		_bridges.append([a, b, (b - a).normalized(), a.distance_to(b), float(br["hw"]), float(br["y0"]), float(br["y1"])])
	for v in layout.get("villages", []):   # the walk-in inns (BuildingGen.inn_plan): their floor, up the door steps
		for b in v["buildings"]:
			if String(b["kind"]) != "inn":
				continue
			var pl := BuildingGen.inn_plan(b)
			var yaw := float(b.get("yaw", 0.0))
			var fy := float(b["floor_y"])
			_inns.append([b["at"], Vector2(cos(yaw), -sin(yaw)), Vector2(sin(yaw), cos(yaw)), float(pl["hx"]), float(pl["hz"]),
				fy + BuildingGen.INN_FLOOR, float(pl["door_x"]), float(pl["ramp"][1]), fy + float(pl["ramp"][2])])
	_ok = true


static func inside(x: float, z: float) -> bool:
	return active() and rect.has_point(Vector2(x, z))


## Lower the ground at grid cell (cx, cz) by `d` metres (a dug channel): keeps walking and water in step with the terrain mesh.
static func lower_cell(cx: int, cz: int, d: float) -> void:
	if cx >= 0 and cz >= 0 and cx < _nx and cz < _nz:
		_h[cz * _nx + cx] -= d


static func height(x: float, z: float) -> float:
	var fx := clampf((x - origin.x) / _sp, 0.0, _nx - 1.001)
	var fz := clampf((z - origin.y) / _sp, 0.0, _nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var u := fx - ix
	var v := fz - iz
	var i := iz * _nx + ix
	return lerpf(lerpf(_h[i], _h[i + 1], u), lerpf(_h[i + _nx], _h[i + _nx + 1], u), v)


## A bridge deck's height at a point (with a gentle hump mid-span), or an inn's floor, or -INF.
static func bridge_y(x: float, z: float) -> float:
	var p := Vector2(x, z)
	for f in _inns:
		var rel: Vector2 = p - f[0]
		if rel.length_squared() > 144.0:
			continue
		var lx := rel.dot(f[1])
		var lz := rel.dot(f[2])
		if absf(lx) < float(f[3]) and absf(lz) < float(f[4]):
			return float(f[5])
		if absf(lx - float(f[6])) < 1.4 and lz >= float(f[4]) and lz < float(f[7]):
			return lerpf(float(f[5]), float(f[8]), (lz - float(f[4])) / (float(f[7]) - float(f[4])))
	for br in _bridges:
		var rel: Vector2 = p - br[0]
		var along: float = rel.dot(br[2])
		if along < -0.5 or along > float(br[3]) + 0.5:
			continue
		if absf(rel.cross(br[2])) > float(br[4]):
			continue
		var f := clampf(along / float(br[3]), 0.0, 1.0)
		return lerpf(float(br[5]), float(br[6]), f) + deck_hump(float(br[3])) * sin(PI * f)
	return -INF


static func deck_hump(length: float) -> float:
	return clampf(length * 0.06, 0.4, 1.6)


static func walk_y(x: float, z: float) -> float:
	var g := height(x, z)
	var b := bridge_y(x, z)
	return maxf(g, b) if b > -INF else g


static func walkable(x: float, z: float) -> bool:
	if not inside(x, z):
		return false
	if bridge_y(x, z) > -INF:
		return true
	var fx := clampi(roundi((x - origin.x) / _sp), 0, _nx - 1)
	var fz := clampi(roundi((z - origin.y) / _sp), 0, _nz - 1)
	if _deep[fz * _nx + fx] == 1:
		return false
	return height(x, z) >= SEA_Y + 0.25


## The nearest walkable point (p itself if it is): rings outward, 16 directions, up to 160 m.
static func nearest_walkable(p: Vector2) -> Vector2:
	if walkable(p.x, p.y):
		return p
	for r in [1.0, 2.0, 3.5, 5.0, 7.5, 10.0, 15.0, 20.0, 30.0, 45.0, 65.0, 90.0, 120.0, 160.0]:
		var best := Vector2.INF
		for k in 16:
			var q: Vector2 = p + Vector2.from_angle(TAU * k / 16.0) * float(r)
			if walkable(q.x, q.y) and q.distance_squared_to(p) < best.distance_squared_to(p):
				best = q
		if best.x < INF:
			return best
	return p


## Roughly how far inland (metres) from the waterline (negative at sea): from the height, for scenery rules.
static func coast_d(x: float, z: float) -> float:
	if not inside(x, z):
		return -100.0
	return clampf((height(x, z) - SEA_Y) * 12.0, -100.0, 200.0)


## Where a new hero starts: on the road at the edge of Millbrook, looking into the village.
static func spawn() -> Vector3:
	var q := _spawn_xz()
	return Vector3(q.x, walk_y(q.x, q.y), q.y)


## The way a new hero faces at the spawn (a Node3D rotation.y): toward Millbrook's square.
static func spawn_yaw() -> float:
	var q := _spawn_xz()
	var c: Vector2 = layout["villages"][0]["centre"]
	return atan2(-(c.x - q.x), -(c.y - q.y))


static func _spawn_xz() -> Vector2:
	var c: Vector2 = layout["villages"][0]["centre"]
	for r in layout.get("roads", []):
		if String(r["kind"]) == "trunk" and int(r.get("leg", -1)) == 0:
			var pts: PackedVector2Array = r["pts"]
			return pts[mini(6, pts.size() - 1)]
	return c + Vector2(4.0, 6.0)


## The village a hub-local point is in (within its radius + pad), or {}.
static func village_at(p: Vector2, pad := 0.0) -> Dictionary:
	for v in layout.get("villages", []):
		if p.distance_to(v["centre"]) < VillageGen.R + pad:
			return v
	return {}


## Baked ground maps for WorldTerrain (Image, or null if not baked): "control" (RF, Terrain3D control bits)
## and "cover" (RG: grassiness, path edge), on the same grid as the heights.
static func ground_image(kind: String) -> Image:
	var path := DIR + kind + ".res"
	return load(path) as Image if ResourceLoader.exists(path) else null


static func height_image() -> Image:
	return load(DIR + "height.res") as Image
