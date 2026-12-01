class_name WayDecor
extends RefCounted
## The roads between the villages (docs/BIOME_ART.md): milestones and waystones, fingerposts where a side road
## branches off and where the road leaves a village, runs of fence along the verge, a trader's wagon or a broken
## cart left by the road, and one wayside shrine per leg with a bench beside it. Each stretch takes the style
## of the nearest village (its theme's fences and markers, its shrine, its palette).
##
## Pure data and deterministic (the same layout always gives the same pieces), so it runs on a worker thread
## and needs no bake. Hub-local metres.
##   var items := WayDecor.place(PrologueData.layout)
##   # → [[piece, dir, Transform3D, city, blocker]]; blocker: 0 none, > 0 a disc of that radius, < 0 a 3 m fence line

const DIR := "res://assets/env/way/"
const PIECES := ["fingerpost", "milestone", "rail_fence", "wagon", "cart_broken", "way_bench"]
const SHRINE := {"millbrook": "shrine_meadow", "hollowmere": "shrine_hills", "emberleaf": "shrine_autumn",
	"glimmerwood": "shrine_mystic"}
## Per village style: its fences (3 m pieces), markers, carts and a few extras near a cart or shrine.
## "decor:" = a village decoration (art/models/village_decor.py); the rest are roadside pieces (wild_props.py).
const SETS := {
	"millbrook": {"fence": ["decor:wattle_fence", "rail_fence"], "marker": ["decor:milepost", "milestone"],
		"cart": ["decor:hay_cart", "wagon"], "extra": ["decor:straw_bale", "decor:grain_sacks"]},
	"hollowmere": {"fence": ["decor:drystone_wall"], "marker": ["decor:waystone", "milestone"],
		"cart": ["cart_broken", "wagon"], "extra": ["decor:wool_bales", "decor:log_pile"]},
	"emberleaf": {"fence": ["rail_fence"], "marker": ["milestone"], "cart": ["wagon", "cart_broken"],
		"extra": ["decor:cider_barrel", "decor:pumpkin_pile", "decor:apple_crates"]},
	"glimmerwood": {"fence": ["decor:root_fence"], "marker": ["decor:rune_marker", "decor:path_crystal"],
		"cart": ["wagon"], "extra": ["decor:crystal_cluster", "decor:glowcaps"]},
}
## Blocking radius per piece (m); fences block along their run.
const RADIUS := {"fingerpost": 0.35, "milestone": 0.5, "wagon": 1.7, "cart_broken": 1.4, "way_bench": 0.8,
	"shrine_meadow": 0.6, "shrine_hills": 0.9, "shrine_autumn": 0.65, "shrine_mystic": 1.15,
	"decor:milepost": 0.45, "decor:waystone": 0.5, "decor:rune_marker": 0.4, "decor:path_crystal": 0.3,
	"decor:hay_cart": 1.9, "decor:straw_bale": 0.8, "decor:grain_sacks": 0.75, "decor:wool_bales": 0.95,
	"decor:log_pile": 1.0, "decor:cider_barrel": 0.5, "decor:pumpkin_pile": 0.95, "decor:apple_crates": 0.95,
	"decor:crystal_cluster": 0.85, "decor:glowcaps": 0.85}
## Lights on the roadside pieces: [offset (piece space), range, energy, colour ("glow" | "crystal"), particles]
const LIGHTS := {
	"shrine_autumn": [Vector3(0, 1.05, 0.32), 5.0, 0.8, "glow", "motes"],
	"shrine_mystic": [Vector3(0, 2.05, 0), 6.0, 0.9, "crystal", "sparkle"],
	"shrine_meadow": [Vector3(0, 0.6, 0.35), 3.0, 0.5, "glow", ""],
	"decor:path_crystal": [Vector3(0, 0.55, 0), 3.0, 0.55, "glow", "sparkle"],
	"decor:rune_marker": [Vector3(0, 0.45, 0.5), 2.5, 0.45, "glow", "motes"],
	"decor:crystal_cluster": [Vector3(0, 1.0, 0), 4.5, 0.7, "crystal", "sparkle"],
}
const FENCE := 3.0
const MARKER_EVERY := 120.0     # metres of road between milestones
const VILLAGE_PAD := 22.0       # nothing this close outside a village's radius (its own way pieces live there)

var L: Dictionary
var rng := RandomNumberGenerator.new()
var out: Array = []
var _roads := {}     # Vector2i (8 m) -> [[point, half width]] of every road
var _water := {}     # Vector2i (8 m) -> [[point, half width]] of every river
var _trees := {}     # Vector2i (8 m) -> [point]
var _taken: Array = []   # [point, radius] of what is placed already


static func place(layout: Dictionary) -> Array:
	var w := WayDecor.new()
	w.L = layout
	w.rng.seed = int(layout.get("seed", 11)) * 31 + 7
	w._index()
	w._roadsides()
	return w.out


static func dir_of(piece: String) -> String:
	return BuildingGen.DECOR if piece.begins_with("decor:") else DIR


static func mesh_name(piece: String) -> String:
	return piece.trim_prefix("decor:")


# ------------------------------------------------------------------ lookups

func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))


func _add(h: Dictionary, p: Vector2, v) -> void:
	var k := _cell(p)
	if not h.has(k):
		h[k] = []
	h[k].append(v)


func _near(h: Dictionary, p: Vector2, reach: int = 1) -> Array:
	var c := _cell(p)
	var res: Array = []
	for dz in range(-reach, reach + 1):
		for dx in range(-reach, reach + 1):
			res.append_array(h.get(c + Vector2i(dx, dz), []))
	return res


func _index() -> void:
	for r in L["roads"]:
		var pts: PackedVector2Array = r["pts"]
		for q in pts:
			_add(_roads, q, [q, float(r["hw"])])
	for r in L.get("rivers", []):
		var pts: PackedVector2Array = r["pts"]
		for k in pts.size():
			_add(_water, pts[k], [pts[k], float(r["hw"][k])])
	for e in L.get("trees", []):
		var p: Vector3 = e[1]
		_add(_trees, Vector2(p.x, p.z), Vector2(p.x, p.z))


## Clear ground for a piece of radius r at p: off every road (by margin), out of the water, clear of tree trunks,
## of what is placed already, of the villages and huts, not too steep.
func _free(p: Vector2, r: float, road_margin := 0.4, tree_gap := 1.2) -> bool:
	for e in _near(_roads, p):
		if p.distance_to(e[0]) < float(e[1]) + r + road_margin:
			return false
	for e in _near(_water, p, 2):
		if p.distance_to(e[0]) < float(e[1]) + r + 1.5:
			return false
	for t in _near(_trees, p):
		if p.distance_to(t) < r + tree_gap:
			return false
	for e in _taken:
		if p.distance_to(e[0]) < r + float(e[1]) + 0.3:
			return false
	for v in L["villages"]:
		if p.distance_to(v["centre"]) < VillageGen.R + 6.0:
			return false
	for b in L.get("huts", []):
		if p.distance_to(b["at"]) < maxf(float(b["w"]), float(b["d"])) * 0.7 + r + 2.0:
			return false
	if not PrologueData.walkable(p.x, p.y):
		return false
	return _slope(p, maxf(r, 1.0)) < 0.45


func _slope(p: Vector2, r: float) -> float:
	var hx := PrologueData.height(p.x + r, p.y) - PrologueData.height(p.x - r, p.y)
	var hz := PrologueData.height(p.x, p.y + r) - PrologueData.height(p.x, p.y - r)
	return Vector2(hx, hz).length() / (2.0 * r)


func _city_near(p: Vector2) -> String:
	var best := "millbrook"
	var bd := INF
	for v in L["villages"]:
		var d := p.distance_to(v["centre"])
		if d < bd:
			bd = d
			best = String(v["city"])
	return best


func _village_d(p: Vector2) -> float:
	var d := INF
	for v in L["villages"]:
		d = minf(d, p.distance_to(v["centre"]) - VillageGen.R)
	return d


func _put(piece: String, at: Vector2, yaw: float, city: String, sink := 0.04) -> void:
	var y := PrologueData.height(at.x, at.y)
	var r := float(RADIUS.get(piece, 0.6))
	out.append([piece, dir_of(piece), Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, y - sink, at.y)), city, r])
	_taken.append([at, r])


## yaw for a piece whose front (+Z) faces direction f
static func _face(f: Vector2) -> float:
	return atan2(f.x, f.y)


## yaw for a piece whose +X runs along direction d
static func _along(d: Vector2) -> float:
	return atan2(-d.y, d.x)


# ------------------------------------------------------------------ the roads

func _roadsides() -> void:
	var fords: Array = []
	for f in L.get("fords", []):
		fords.append(f["at"])
	for br in L.get("bridges", []):
		fords.append(br["a"])
		fords.append(br["b"])
		fords.append((br["a"] + br["b"]) * 0.5)
	var trunks: Array = []
	for r in L["roads"]:
		if String(r["kind"]) == "trunk":
			trunks.append(r)
	for r in trunks:
		_road(r, fords)
	_junctions(trunks)


## One trunk road: markers every MARKER_EVERY m (alternating sides), fence runs here and there, a cart about a
## third of the way, a shrine (with a bench) near the middle.
func _road(r: Dictionary, fords: Array) -> void:
	var pts: PackedVector2Array = r["pts"]
	var hw := float(r["hw"])
	if pts.size() < 10:
		return
	var lens := PackedFloat32Array([0.0])
	for i in pts.size() - 1:
		lens.append(lens[i] + pts[i].distance_to(pts[i + 1]))
	var total := lens[-1]
	var at := func(s: float) -> Array:   # [point, unit direction] at arclength s
		var i := clampi(lens.bsearch(s) - 1, 0, pts.size() - 2)
		var f := clampf((s - lens[i]) / maxf(lens[i + 1] - lens[i], 0.001), 0.0, 1.0)
		return [pts[i].lerp(pts[i + 1], f), (pts[i + 1] - pts[i]).normalized()]
	var near_water := func(p: Vector2) -> bool:
		for q in fords:
			if p.distance_to(q) < 22.0:
				return true
		return false
	var ok_stretch := func(p: Vector2) -> bool:
		return _village_d(p) > VILLAGE_PAD and not near_water.call(p)
	# The shrine near the middle, then the carts: the big pieces pick their spots first
	for frac in [0.5, 0.44, 0.56, 0.38, 0.62, 0.32, 0.68, 0.26, 0.74, 0.2, 0.8]:
		if _shrine(at, frac * total, hw, ok_stretch, _city_near(pts[0])):   # (the shrine of the village the leg starts from)
			break
	var carts := 0
	for frac in [0.28, 0.75, 0.2, 0.85, 0.34, 0.68, 0.14, 0.9]:
		if carts < 2 and _cart(at, frac * total, hw, ok_stretch, carts):
			carts += 1
	# Markers, alternating sides
	var side := 1.0
	var s := MARKER_EVERY * 0.5
	while s < total - 20.0:
		var e: Array = at.call(s)
		var p: Vector2 = e[0]
		var d: Vector2 = e[1]
		if ok_stretch.call(p):
			var city := _city_near(p)
			var nrm: Vector2 = Vector2(-d.y, d.x) * side
			var q := p + nrm * (hw + 1.1)
			var opts: Array = SETS[city]["marker"]
			var piece := String(opts[rng.randi() % opts.size()])
			if _free(q, float(RADIUS.get(piece, 0.5)), 0.3, 0.8):
				_put(piece, q, _face(-nrm) + rng.randf_range(-0.25, 0.25), city, 0.06)
				side = -side
		s += MARKER_EVERY * rng.randf_range(0.85, 1.15)
	# Fence runs on the verge: 3-7 pieces following the road, now one side, now the other
	s = rng.randf_range(40.0, 90.0)
	while s < total - 30.0:
		var e: Array = at.call(s)
		if ok_stretch.call(e[0]):
			var city := _city_near(e[0])
			var opts: Array = SETS[city]["fence"]
			_fence_run(at, s, rng.randi_range(3, 7), hw, 1.0 if rng.randf() < 0.5 else -1.0, String(opts[rng.randi() % opts.size()]), city)
		s += rng.randf_range(110.0, 220.0)


func _fence_run(at: Callable, s0: float, n: int, hw: float, side: float, piece: String, city: String) -> void:
	var off := hw + 3.2 + rng.randf_range(0.0, 1.0)   # (outside the trodden fringe)
	var s := s0
	var mids: Array = []
	for k in n:
		var e0: Array = at.call(s)
		var e1: Array = at.call(s + FENCE)
		var a: Vector2 = e0[0] + Vector2(-e0[1].y, e0[1].x) * side * off
		var b: Vector2 = e1[0] + Vector2(-e1[1].y, e1[1].x) * side * off
		var d := b - a
		var mid := (a + b) * 0.5
		if d.length() < 1.0 or not _free(mid, 1.2, 0.6, 0.6) or not _free(a, 0.3, 0.5, 0.5) or not _free(b, 0.3, 0.5, 0.5):
			s += FENCE
			continue   # (a gap: a tree, a stream, a side road)
		var ya := PrologueData.height(a.x, a.y)
		var yb := PrologueData.height(b.x, b.y)
		# Sheared: the posts stay upright while the rails follow the ground (local +X = the 3 m run, from a to b)
		var dh := Vector3(d.x, 0, d.y).normalized()
		var basis := Basis(Vector3(d.x, yb - ya, d.y) / FENCE, Vector3.UP, dh.cross(Vector3.UP))
		out.append([piece, dir_of(piece), Transform3D(basis, Vector3(a.x, ya - 0.05, a.y)), city, -1.0])
		mids.append([mid, 1.3])
		s += FENCE
	_taken.append_array(mids)   # (after the run: its own pieces don't block each other)


func _shrine(at: Callable, s: float, hw: float, ok: Callable, city: String) -> bool:
	var e: Array = at.call(s)
	if not ok.call(e[0]):
		return false
	var piece: String = SHRINE[city]
	for side in [1.0, -1.0]:
		var nrm: Vector2 = Vector2(-e[1].y, e[1].x) * side
		var q: Vector2 = e[0] + nrm * (hw + 4.2)
		if not _free(q, 2.4, 0.5, 5.0):   # (in a clearing: seen from the road, not lost under the crowns)
			continue
		var bench: Vector2 = q + e[1] * 2.6 - nrm * 0.8
		_put(piece, q, _face(-nrm), city, 0.05)
		if _free(bench, 1.0, 0.4, 0.8):
			_put("way_bench", bench, _face(-nrm) + 0.3, city, 0.03)
		var ex: Array = SETS[city]["extra"]
		var xq: Vector2 = q - e[1] * 2.4 - nrm * 0.4
		var xp := String(ex[rng.randi() % ex.size()])
		if xp.begins_with("decor:") and (xp.contains("crystal") or xp.contains("glow") or xp.contains("pumpkin")) \
				and _free(xq, float(RADIUS.get(xp, 0.8)), 0.4, 0.8):
			_put(xp, xq, rng.randf() * TAU, city)
		return true
	return false


func _cart(at: Callable, s: float, hw: float, ok: Callable, k: int) -> bool:
	var e: Array = at.call(s)
	if not ok.call(e[0]):
		return false
	var city := _city_near(e[0])
	var opts: Array = SETS[city]["cart"]
	var piece := String(opts[k % opts.size()])
	var r := float(RADIUS.get(piece, 1.5))
	for side in [1.0, -1.0]:
		var nrm: Vector2 = Vector2(-e[1].y, e[1].x) * side
		var q: Vector2 = e[0] + nrm * (hw + r + 0.6)
		if not _free(q, r, 0.3, 3.0):
			continue
		var yaw := _along(e[1]) + (PI if rng.randf() < 0.5 else 0.0) + rng.randf_range(-0.15, 0.15)
		if piece == "cart_broken":
			yaw += rng.randf_range(0.3, 0.8)
		_put(piece, q, yaw, city, 0.03)
		# Something unloaded beside it
		var ex: Array = SETS[city]["extra"]
		var xp := String(ex[rng.randi() % ex.size()])
		var xq: Vector2 = q + e[1] * (r + 1.0) * (1.0 if rng.randf() < 0.5 else -1.0) + nrm * 0.4
		if _free(xq, float(RADIUS.get(xp, 0.8)), 0.3, 0.8):
			_put(xp, xq, rng.randf() * TAU, city)
		return true
	return false


## Fingerposts: where a spur, trail or footpath leaves a trunk road (a footpath also off a village street),
## and on each trunk road just outside each village.
func _junctions(trunks: Array) -> void:
	var posts: Array = []
	var streets: Array = trunks.duplicate()
	for r in L["roads"]:
		if String(r["kind"]) in ["main", "lane"]:
			streets.append(r)
	for r in L["roads"]:
		if not String(r["kind"]) in ["spur", "trail", "path"]:
			continue
		var pts: PackedVector2Array = r["pts"]
		for end in [pts[0], pts[pts.size() - 1]]:
			for t in (streets if String(r["kind"]) == "path" else trunks):
				var tp: PackedVector2Array = t["pts"]
				for k in range(0, tp.size(), 2):
					if tp[k].distance_to(end) < 6.0:
						posts.append([end, (pts[mini(6, pts.size() - 1)] - pts[0]).normalized(), float(t["hw"]), tp, k])
						break
	for t in trunks:
		var tp: PackedVector2Array = t["pts"]
		for v in L["villages"]:
			var c: Vector2 = v["centre"]
			for k in range(0, tp.size(), 2):
				var d := tp[k].distance_to(c) - VillageGen.R
				if d > VILLAGE_PAD - 2.0 and d < VILLAGE_PAD + 2.0:
					posts.append([tp[k], (c - tp[k]).normalized(), float(t["hw"]), tp, k])
					break
	for e in posts:
		var tp: PackedVector2Array = e[3]
		var k: int = e[4]
		var d := (tp[mini(k + 2, tp.size() - 1)] - tp[maxi(k - 2, 0)]).normalized()
		for side in [1.0, -1.0]:
			var nrm: Vector2 = Vector2(-d.y, d.x) * side
			var q: Vector2 = e[0] + nrm * (float(e[2]) + 1.4) + d * 2.0
			if _free(q, 0.4, 0.3, 0.8):
				_put("fingerpost", q, _face(e[1]) + rng.randf_range(-0.3, 0.3), _city_near(q), 0.08)
				break
