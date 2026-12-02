class_name PrologueGen
extends RefCounted
## The prologue's open world (docs/PROCGEN.md): four villages, each in its own biome, along a winding
## route from Millbrook (where new heroes start) to the foot of the Ashen Causeway. They are joined by
## roads of 2-4 minutes' walk, with mountains beside the route to climb for the view (a lookout with a
## trail up), scenery huts along the long leg, and the coast of an island around it all.
## Baked offline by dev/bake_prologue.gd into assets/world/prologue/ and loaded (by clients and the realm
## server alike) through PrologueData. Everything here is in hub-local metres unless it says "local"
## (the map's own grid, origin at its north-west corner).
##
##   var g := PrologueGen.new(seed)
##   g.generate()      # route → terrain → trunk roads → huts, lookouts → villages
##   g.layout()        # the Dictionary PrologueData serves

const VILLAGES := [   # from the start; "leg" = minutes of walking from the previous village
	{"id": "millbrook", "name": "Millbrook", "sub": "A farming village in the meadows", "biome": "meadow", "city": "millbrook"},
	{"id": "hollowmere", "name": "Hollowmere", "sub": "Grey stone in the green hills", "biome": "hills",
		"city": "hollowmere", "leg": 2.5},
	{"id": "emberleaf", "name": "Emberleaf", "sub": "Where the woods burn gold", "biome": "autumn",
		"city": "emberleaf", "leg": 3.8, "huts": 3},
	{"id": "glimmerwood", "name": "Glimmerwood", "sub": "A village under the dreaming trees", "biome": "mystic",
		"city": "glimmerwood", "leg": 3.0},
]
const EXIT_LEG := 1.0          # minutes from the last village to the causeway foot
const WALK := 7.0              # hero speed (GameData.MOVE_SPEED)
const WIND := 1.25             # expected road length per metre as the crow flies
const FOOT := Vector2(0.0, 176.0)   # where the causeway reaches land (hub-local x, z)
const NORTH := 122.0           # the map's north edge (hub z): the lava sea begins
const MARGIN := 330.0          # land and sea modelled round the route
const SEA_Y := -0.55           # WorldLayout.SEA_Y
const SHORE_Z0 := 122.0        # the land rises out of the lava from here (hub z)...
const SHORE_Z1 := 164.0        # ...to dry ground (as WorldTerrain's shore)
const MT_TALL := 1.3           # mountain height over the old smooth cones (140-190 m): massifs read taller
## Mountain kinds, one per mountain in MT_ORDER: a long ridge of summits, a spiky horn, a short flat-topped
## table with sheer walls. len / wid stretch the footprint along / across the route; tall scales the height;
## pow is the flank profile (range, horn); deep is how far the valleys between the spurs bite in; n the
## spurs; detail the ridged-noise jaggedness; band the cliff band height (m), tilt how much the strata lean.
const MT_KINDS := {
	"range": {"len": 1.45, "wid": 0.68, "tall": 0.82, "pow": 1.25, "deep": 0.42, "n": [8, 10], "detail": 0.12,
			  "band": [14.0, 20.0], "tilt": [0.04, 0.1]},
	"horn":  {"len": 1.0, "wid": 1.0, "tall": 1.0, "pow": 1.6, "deep": 0.5, "n": [5, 7], "detail": 0.16,
			  "band": [15.0, 22.0], "tilt": [0.04, 0.1]},
	"table": {"len": 1.12, "wid": 0.92, "tall": 0.55, "pow": 1.0, "deep": 0.3, "n": [5, 6], "detail": 0.05,
			  "band": [22.0, 30.0], "tilt": [0.0, 0.03]},
}
const MT_ORDER := ["range", "horn", "table"]

var rseed: int
var rng := RandomNumberGenerator.new()
var origin := Vector2.ZERO     # hub-local position of local (0, 0)
var t: TerrainGen
var trunk: RoadGen              # roads between the villages, spurs to huts, trails to lookouts
var ways: RoadGen               # footpaths to the quest areas and farm tracks (_area_paths)
var vgens: Array = []           # VillageGen per village
var sites: Array = []           # hub-local village centres (after refining)
var mountains: Array = []       # {"c": hub Vector2, "r", "h"}
var lookouts: Array = []        # {"at": hub Vector2, "y", "face": Vector2 toward the view, "mountain"}
var huts: Array = []            # BuildingGen specs (hub-local "at"), plus "camp": true for the woodcutter's
var legs: Array = []            # {"from", "to", "m": road metres, "min": minutes}
var rivers: Array = []          # {"pts": hub PackedVector2Array (2 m apart), "y": water surface, "hw": half widths}
var fords: Array = []           # {"at": hub Vector2, "dir": Vector2 along the road, "y", "hw"}: a road wades a shallow river
var bridges: Array = []         # {"a", "b": hub ends on the banks, "hw": deck half width, "y0", "y1": deck heights}
var edge := PackedFloat32Array()   # per cell: metres outside the nearest road of any kind (< 0 on one)
var timings := {}
var _coast_n: FastNoiseLite
var _mt_warp: FastNoiseLite     # bends the mountains' outlines and their ridges
var _mt_rid: FastNoiseLite      # ridged detail: jagged crests and gullies
var _mx: Array = []             # per mountain: {"kind", "h", "n": spurs, "ph", "horns", "axis", "len", "wid", "ramp", "band", "tilt"}
var _wig: FastNoiseLite
var _segs: Array = []           # [a, b] hub-local route segments (the island's core)


func _init(seed_: int) -> void:
	rseed = seed_
	rng.seed = seed_


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	_route()
	_terrain()
	timings["terrain"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_refine_sites()
	_rivers()
	timings["rivers"] = Time.get_ticks_msec() - t0
	_trunk_roads()
	timings["trunk"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_lookouts()
	_huts()
	_level_deep_crossings()
	trunk.carve()
	timings["paths"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_villages()
	_area_paths()
	timings["villages"] = Time.get_ticks_msec() - t0
	_carve_rivers()   # (again: roads and house pads filled parts of the beds; the crossings become fords)
	_settle_rivers()
	t._slopes()
	_edges()
	_fords()
	t0 = Time.get_ticks_msec()
	for k in vgens.size():   # (last: the ground is final and every road is known)
		VillageDecor.new(vgens[k], edge_at, rseed + 77 * (k + 1)).run()
		print("  %s: %d decorations, %d gardens" % [VILLAGES[k]["id"], vgens[k].decor.size(), vgens[k].gardens.size()])
	timings["decor"] = Time.get_ticks_msec() - t0


## Metres outside the nearest road of any kind at a local point (< 0 on one): the edge field, bilinear.
func edge_at(p: Vector2) -> float:
	var sp := TerrainGen.SPACING
	var fx := clampf(p.x / sp, 0.0, t.nx - 1.001)
	var fz := clampf(p.y / sp, 0.0, t.nz - 1.001)
	var ix := int(fx)
	var iz := int(fz)
	var i := iz * t.nx + ix
	return lerpf(lerpf(edge[i], edge[i + 1], fx - ix), lerpf(edge[i + t.nx], edge[i + t.nx + 1], fx - ix), fz - iz)


# ------------------------------------------------------------------ the route

## Village sites walked back from the causeway foot, zig-zagging so no leg runs straight on from the
## last; then mountains beside the legs, on the side with the most room.
func _route() -> void:
	var pts: Array = []   # hub-local, from the causeway foot back to Millbrook
	var p := FOOT
	var headings := [-0.45, 0.7, -0.8, 0.6]   # radians off due south, per leg (exit leg first)
	var mins: Array = [EXIT_LEG]
	for k in range(VILLAGES.size() - 1, 0, -1):
		mins.append(float(VILLAGES[k]["leg"]))
	for k in mins.size():
		var hd: float = headings[k] + rng.randf_range(-0.15, 0.15)
		var straight: float = float(mins[k]) * 60.0 * WALK / WIND
		p = p + Vector2(sin(hd), cos(hd)) * straight
		pts.append(p)
	pts.reverse()   # Millbrook first
	sites = pts
	_segs.clear()
	for k in sites.size() - 1:
		_segs.append([sites[k], sites[k + 1]])
	_segs.append([sites[-1], FOOT])
	# Mountains: one beside each village-to-village leg, on whichever side keeps it clearest of the route
	mountains.clear()
	for k in sites.size() - 1:
		var a: Vector2 = sites[k]
		var b: Vector2 = sites[k + 1]
		var mid := a.lerp(b, rng.randf_range(0.4, 0.6))
		var nrm := (b - a).normalized().orthogonal()
		var r := rng.randf_range(260.0, 320.0)
		var best := Vector2.ZERO
		var best_d := -1.0
		for side in [-1.0, 1.0]:
			var c: Vector2 = mid + nrm * float(side) * (r + rng.randf_range(170.0, 220.0))
			var d := _route_dist(c)
			for m in mountains:
				d = minf(d, c.distance_to(m["c"]) - float(m["r"]))
			if d > best_d:
				best_d = d
				best = c
		mountains.append({"c": best, "r": r, "h": rng.randf_range(140.0, 190.0) * MT_TALL})
	# The map: everything plus the margin, cut off at the lava in the north
	var r2 := Rect2(FOOT, Vector2.ZERO)
	for s in sites:
		r2 = r2.expand(s)
	for m in mountains:
		r2 = r2.merge(Rect2(m["c"] - Vector2.ONE * float(m["r"]), Vector2.ONE * float(m["r"]) * 2.0))
	r2 = r2.grow(MARGIN)
	var south := r2.end.y
	r2.position.y = NORTH
	r2.size.y = south - NORTH
	origin = r2.position.snapped(Vector2.ONE * TerrainGen.SPACING)
	t = TerrainGen.new("hills", rseed)
	t.cfg = (TerrainGen.BIOMES["hills"] as Dictionary).duplicate()
	t.cfg["sea"] = SEA_Y
	t.cfg["drops"] = 16000
	t.nx = int(r2.size.x / TerrainGen.SPACING)
	t.nz = int(r2.size.y / TerrainGen.SPACING)
	t.shaper = self
	t.find_sites = false


func _route_dist(p: Vector2) -> float:
	var d := INF
	for s in _segs:
		d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, s[0], s[1])))
	return d


# ------------------------------------------------------------------ terrain (TerrainGen's shaper)

func _terrain() -> void:
	_coast_n = FastNoiseLite.new()
	_coast_n.seed = rseed + 71
	_coast_n.frequency = 0.004
	_coast_n.fractal_octaves = 3
	_mt_warp = FastNoiseLite.new()
	_mt_warp.seed = rseed + 72
	_mt_warp.frequency = 0.006
	_mt_warp.fractal_octaves = 3
	_mt_rid = FastNoiseLite.new()
	_mt_rid.seed = rseed + 73
	_mt_rid.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_mt_rid.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_mt_rid.frequency = 0.009
	_mt_rid.fractal_octaves = 2   # (broad crests and gullies only: finer octaves leave spikes)
	# Each mountain's own character, from its own generator (the layout's rng sequence stays as it was)
	var mr := RandomNumberGenerator.new()
	mr.seed = rseed + 500
	_mx.clear()
	for mi in mountains.size():
		var m: Dictionary = mountains[mi]
		var r := float(m["r"])
		var kind: String = MT_ORDER[mi % MT_ORDER.size()]
		var kc: Dictionary = MT_KINDS[kind]
		var hh := float(m["h"]) * float(kc["tall"])
		var n := mr.randi_range(int(kc["n"][0]), int(kc["n"][1]))
		var ph := mr.randf() * TAU
		# The long axis runs beside the route (a range stands along the road, not across it)
		var toward := -_route_dir(m["c"])
		var ax := toward.orthogonal().rotated(mr.randf_range(-0.25, 0.25))
		var horns: Array = []   # [offset in the mountain's frame, radius, height]
		match kind:
			"horn":   # lesser horns on the ridge crests (where cos(n/2·θ + ph) = 0), spread round the summit
				var k := mr.randi_range(2, 3)
				var first := mr.randi_range(0, n - 1)
				for j in k:
					var ridge := (first + j * n / k) % n
					var th := (PI * 0.5 + PI * float(ridge) - ph) * 2.0 / float(n)
					horns.append([Vector2(cos(th), sin(th)) * mr.randf_range(0.3, 0.52) * r, mr.randf_range(0.17, 0.25) * r,
						mr.randf_range(0.2, 0.36) * hh])
			"range":   # a row of summits along the spine, none the same height
				for x in [-0.7, -0.38, -0.05, 0.3, 0.62]:
					if mr.randf() < 0.8:
						horns.append([Vector2((x + mr.randf_range(-0.06, 0.06)) * r, mr.randf_range(-0.05, 0.05) * r),
							mr.randf_range(0.14, 0.22) * r, mr.randf_range(0.1, 0.32) * hh])
			"table":   # one lone stack standing on the flat top
				horns.append([Vector2.from_angle(mr.randf() * TAU) * mr.randf_range(0.15, 0.3) * r, 0.08 * r, 0.22 * hh])
		var tw := Vector2(toward.dot(ax) / float(kc["len"]), toward.dot(ax.orthogonal()) / float(kc["wid"]))
		_mx.append({"kind": kind, "h": hh, "n": n, "ph": ph, "horns": horns, "axis": ax,
			"len": kc["len"], "wid": kc["wid"], "ramp": tw.angle(),
			"band": mr.randf_range(float(kc["band"][0]), float(kc["band"][1])),
			"tilt": Vector2.from_angle(mr.randf() * TAU) * mr.randf_range(float(kc["tilt"][0]), float(kc["tilt"][1]))})
		print("  mountain %d: %s, %.0f m" % [mi, kind, hh])
	t.hard.resize(t.nx * t.nz)
	t.hard.fill(0.0)
	print("  prologue map %d x %d cells (%.1f x %.1f km), origin %s" % [t.nx, t.nz, t.nx * 0.002, t.nz * 0.002, str(origin)])
	t.generate()


## Biome weights at a hub-local point: each village's biome round it (wide, so the land changes along the
## roads), the mountains' highland on and round them.
func biome_weights(p: Vector2) -> Dictionary:
	var w := {}
	var tot := 0.0
	for k in sites.size():
		var b: String = VILLAGES[k]["biome"]
		var v := exp(-pow(p.distance_to(sites[k]) / 520.0, 2.0)) + 1e-4
		w[b] = float(w.get(b, 0.0)) + v
		tot += v
	for mi in mountains.size():
		var m: Dictionary = mountains[mi]
		var dm := _mt_local(mi, p, false).length() if _mx.size() == mountains.size() else p.distance_to(m["c"])
		var v := exp(-pow(dm / (float(m["r"]) * 0.8), 2.0)) * 3.0
		w["highland"] = float(w.get("highland", 0.0)) + v
		tot += v
	for b in w:
		w[b] = float(w[b]) / tot
	return w


## The biome that leads at a point (for colours and trees).
func biome_at(p: Vector2) -> String:
	var w := biome_weights(p)
	var best := "hills"
	var bv := -1.0
	for b in w:
		if float(w[b]) > bv:
			bv = float(w[b])
			best = b
	return best


func params_at(x: float, z: float) -> Dictionary:
	var w := biome_weights(Vector2(x, z) + origin)
	var out := {"amp": 0.0, "ridge": 0.0, "warp": 0.0, "curve": 0.0}
	for b in w:
		var c: Dictionary = TerrainGen.BIOMES[b]
		for k in out:
			out[k] = float(out[k]) + float(c[k]) * float(w[b])
	out["amp"] = minf(float(out["amp"]), 50.0)   # (the mountains bring their own height)
	return out


## Mountains, a flat landing at the causeway foot, and the coast (as WorldTerrain.height does it for
## the island): heights fall to a beach and under the sea beyond the coast, and to the lava floor north.
func shape(x: float, z: float, h: float) -> float:
	var p := Vector2(x, z) + origin
	h += 2.5   # (dry land well above the sea)
	for mi in mountains.size():
		var mh := _mountain(mi, p)
		if mh.x > 0.0:
			h += mh.x
			var i := roundi(z / TerrainGen.SPACING) * t.nx + roundi(x / TerrainGen.SPACING)
			t.hard[i] = maxf(t.hard[i], mh.y)
	var df := p.distance_to(FOOT)
	if df < 140.0:
		h = lerpf(0.3, h, smoothstep(25.0, 140.0, df))
	# The island: the coast runs 110-200 m out from the route, the villages and the mountains
	var core := _route_dist(p) - 230.0
	for s in sites:
		core = minf(core, p.distance_to(s) - (VillageGen.R + 170.0))
	for mi in mountains.size():   # (in the mountain's stretched frame, scaled back by its narrower side)
		var mx: Dictionary = _mx[mi]
		core = minf(core, (_mt_local(mi, p, false).length() - float(mountains[mi]["r"]) * 1.1)
			* minf(float(mx["len"]), float(mx["wid"])))
	core = minf(core, df - 60.0)
	var cd := 110.0 + 90.0 * (_coast_n.get_noise_2d(p.x, p.y) * 0.5 + 0.5) - maxf(core, 0.0)
	if cd < 70.0:
		var beach := lerpf(SEA_Y - 0.35, 0.25, smoothstep(0.0, 14.0, cd)) if cd >= 0.0 \
			else maxf(SEA_Y - 0.35 + cd * 0.2, -9.0)
		h = lerpf(beach, h, smoothstep(10.0, 60.0, cd))
	# North: down under the lava sea, except where the causeway lands
	var shore := smoothstep(SHORE_Z0, SHORE_Z1, p.y)
	shore = maxf(shore, 1.0 - smoothstep(20.0, 46.0, absf(p.x - FOOT.x))) if p.y > 150.0 else shore
	return lerpf(-7.0, h, shore)


## A point's place on mountain mi, in its own frame: from the summit, turned to its axis (x along it) and
## scaled by its length and width, warped so the outline bends (warped = false for a cheap, steady look:
## the coast and the biome weights), so d = length / r and the foot is at d = 1.
func _mt_local(mi: int, p: Vector2, warped := true) -> Vector2:
	var m: Dictionary = mountains[mi]
	var mx: Dictionary = _mx[mi]
	var q := p - (m["c"] as Vector2)
	if warped:
		q += Vector2(_mt_warp.get_noise_2d(p.x, p.y), _mt_warp.get_noise_2d(p.x + 913.0, p.y - 377.0)) * float(m["r"]) * 0.14
	var ax: Vector2 = mx["axis"]
	return Vector2(q.dot(ax) / float(mx["len"]), q.dot(ax.orthogonal()) / float(mx["wid"]))


## How much of the table's ramp a point at frame angle a is on (1 in the middle of the wedge, 0 outside).
func _mt_ramp(mx: Dictionary, a: float) -> float:
	if String(mx["kind"]) != "table":
		return 0.0
	return 1.0 - smoothstep(0.16, 0.36, absf(angle_difference(a, float(mx["ramp"]))))


## Mountain mi at a hub point: Vector2(height it adds, hardness 0..1). Massifs, not cones, of three kinds
## (MT_KINDS): spurs run down from the top as sharp crests with wide U-shaped valleys between them (the
## valleys bite deeper toward the foot), with ridged-noise crests and gullies over it all.
##   horn:  one sharp summit, lesser horns on its ridges.
##   range: a long ridge beside the road, its crest held high along the spine, a row of summits on it.
##   table: short and broad, a flat top on sheer walls with buttresses, one lone stack on top, and one
##          ramp up the side that faces the road.
## after_erosion() cuts the cliff bands into it once the rain has run.
func _mountain(mi: int, p: Vector2) -> Vector2:
	var m: Dictionary = mountains[mi]
	var mx: Dictionary = _mx[mi]
	var r := float(m["r"])
	var reach := r * 1.3 * maxf(float(mx["len"]), float(mx["wid"]))
	if p.distance_squared_to(m["c"]) > reach * reach:
		return Vector2.ZERO
	var lq := _mt_local(mi, p)
	var d := lq.length() / r
	if d >= 1.0:
		return Vector2.ZERO
	var kind := String(mx["kind"])
	var kc: Dictionary = MT_KINDS[kind]
	var hh := float(mx["h"])
	var a := atan2(lq.y, lq.x)
	var th := a + _mt_warp.get_noise_2d(p.x * 0.6 - 400.0, p.y * 0.6) * 0.4
	var spur := 1.0 - absf(cos(th * float(mx["n"]) * 0.5 + float(mx["ph"])))
	var deep := float(kc["deep"]) + 0.22 * _mt_warp.get_noise_2d(p.x * 0.4 + 1200.0, p.y * 0.4)
	var base: float
	var bite := smoothstep(0.05, 0.5, d)
	match kind:
		"range":   # (|x|⁴ + y²: the crest stays high along the spine and drops at the ends)
			var ds := minf(sqrt(pow(lq.x / r, 4.0) + pow(lq.y / r, 2.0)), 1.0)
			base = pow(1.0 - ds, float(kc["pow"])) * smoothstep(1.0, 0.85, d)
		"table":
			var edge := d + _mt_warp.get_noise_2d(p.x * 1.5, p.y * 1.5) * 0.06
			base = smoothstep(0.92, 0.5, edge) * (1.0 - 0.15 * d) * 0.88 + 0.12 * pow(1.0 - d, 2.0)
			var rw := _mt_ramp(mx, a)
			base = lerpf(base, clampf((1.0 - d) / 0.7, 0.0, 1.0) * 0.9, rw)
			bite = smoothstep(0.45, 0.85, d) * (1.0 - rw)   # (buttresses on the walls, the top left whole)
		_:
			base = pow(1.0 - d, float(kc["pow"]))
	var mass := base * (1.0 - bite * deep * (1.0 - spur))
	var rd := clampf(_mt_rid.get_noise_2d(p.x, p.y) * 0.5 + 0.5, 0.0, 1.0)
	var out := hh * mass + hh * float(kc["detail"]) * (rd - 0.5) * pow(base, 0.6)
	for hn in mx["horns"]:
		var dd := lq.distance_to(hn[0]) / float(hn[1])
		if dd < 1.0:
			out += float(hn[2]) * pow(1.0 - smoothstep(0.0, 1.0, dd), 1.3)   # (a rounded tip, no needle)
	return Vector2(maxf(out, 0.0), smoothstep(0.98, 0.75, d))


## Cliff bands: on each mountain's steep ground, the slope is gathered into tilted strata, a ledge and
## then a rock wall, band over band (the ledges keep a little slope; gentle ground and the summit's tip
## are left as they are). After the erosion, so the walls stay crisp and the gullies run through them.
func after_erosion(tg: TerrainGen) -> void:
	var src := tg.hgt.duplicate()
	var sp := TerrainGen.SPACING
	var nx := tg.nx
	for mi in mountains.size():
		var m: Dictionary = mountains[mi]
		var mx: Dictionary = _mx[mi]
		var r := float(m["r"])
		var lc := local(m["c"])
		var band := float(mx["band"])
		var tilt: Vector2 = mx["tilt"]
		var rr := r * 1.2 * maxf(float(mx["len"]), float(mx["wid"]))
		for iz in range(maxi(int((lc.y - rr) / sp), 1), mini(int((lc.y + rr) / sp), tg.nz - 1)):
			for ix in range(maxi(int((lc.x - rr) / sp), 1), mini(int((lc.x + rr) / sp), nx - 1)):
				var i := iz * nx + ix
				var p := hub(Vector2(ix, iz) * sp)
				var wq := _mt_local(mi, p)
				var d := wq.length() / r
				if d >= 0.97:
					continue
				var gx := (src[i + 1] - src[i - 1]) / (2.0 * sp)
				var gz := (src[i + nx] - src[i - nx]) / (2.0 * sp)
				var sl := sqrt(gx * gx + gz * gz)
				var w := smoothstep(0.97, 0.8, d) * smoothstep(0.04, 0.14, d) * smoothstep(0.25, 0.55, sl)
				w *= 1.0 - _mt_ramp(mx, wq.angle())   # (the table's ramp stays a walkable slope)
				if w <= 0.0:
					continue
				var hs := src[i] + tilt.dot(wq) + _mt_warp.get_noise_2d(p.x * 2.0, p.y * 2.0) * band * 0.25
				var f := hs / band - floorf(hs / band)
				var f2 := lerpf(f, smoothstep(0.6, 1.0, f), 0.8)
				tg.hgt[i] = src[i] + (f2 - f) * band * w
	_smooth_mountains(tg)


## The mountains' ground, smoothed: lone cells standing proud of their neighbours (the spikes left where
## the bands, the ridged detail and the erosion meet on a 2 m grid) are shaved down to within 0.6 m of
## their neighbours' mean, then a few gentle blur passes round every edge and lip. The cliffs (15-30 m
## bands) keep their shape; only the jaggies go. Mountains only, fading out at the foot.
func _smooth_mountains(tg: TerrainGen) -> void:
	var sp := TerrainGen.SPACING
	var nx := tg.nx
	for mi in mountains.size():
		var m: Dictionary = mountains[mi]
		var mx: Dictionary = _mx[mi]
		var r := float(m["r"])
		var lc := local(m["c"])
		var rr := r * 1.15 * maxf(float(mx["len"]), float(mx["wid"]))
		var x0 := maxi(int((lc.x - rr) / sp), 1)
		var x1 := mini(int((lc.x + rr) / sp), nx - 2)
		var z0 := maxi(int((lc.y - rr) / sp), 1)
		var z1 := mini(int((lc.y + rr) / sp), tg.nz - 2)
		var bw := x1 - x0 + 1
		var bh := z1 - z0 + 1
		var wm := PackedFloat32Array()   # how much smoothing each cell gets
		wm.resize(bw * bh)
		for iz in bh:
			for ix in bw:
				var d := _mt_local(mi, hub(Vector2(x0 + ix, z0 + iz) * sp)).length() / r
				wm[iz * bw + ix] = smoothstep(1.08, 0.9, d)
		for pass_ in 6:
			var src := tg.hgt.duplicate()
			var despike := pass_ < 3
			for iz in bh:
				for ix in bw:
					var w := wm[iz * bw + ix]
					if w <= 0.0:
						continue
					var i := (z0 + iz) * nx + x0 + ix
					var mean := (src[i - 1] + src[i + 1] + src[i - nx] + src[i + nx]) * 0.15 \
						+ (src[i - nx - 1] + src[i - nx + 1] + src[i + nx - 1] + src[i + nx + 1]) * 0.1   # (weights sum to 1)
					if despike:
						var dev := src[i] - mean
						tg.hgt[i] = src[i] - (dev - clampf(dev, -0.6, 0.6)) * w
					else:
						tg.hgt[i] = lerpf(src[i], (src[i] + mean) * 0.5, 0.8 * w)


# ------------------------------------------------------------------ sites and roads

func local(p: Vector2) -> Vector2:
	return p - origin


func hub(p: Vector2) -> Vector2:
	return p + origin


## Move each village to the best ground within 110 m: a gentle hillside (mean grade ~ 0.12), not a stream bed.
func _refine_sites() -> void:
	var sat := t._sat(t.slope)
	var wet := PackedFloat32Array()
	wet.resize(t.nx * t.nz)
	for i in wet.size():
		wet[i] = 1.0 if t.flow[i] > 900.0 else 0.0
	var swet := t._sat(wet)
	var sp := TerrainGen.SPACING
	for k in sites.size():
		var c := local(sites[k])
		var best := c
		var bs := -1e9
		for dz in range(-55, 56, 3):
			for dx in range(-55, 56, 3):
				var q := c + Vector2(dx, dz) * sp
				var ix := int(q.x / sp)
				var iz := int(q.y / sp)
				if ix < 60 or iz < 60 or ix >= t.nx - 60 or iz >= t.nz - 60:
					continue
				var ms := t._box(sat, ix, iz, 20)
				var sc := -absf(ms - 0.12) * 4.0 - t._box(swet, ix, iz, 6) * 8.0 - Vector2(dx, dz).length() * sp * 0.002
				if t.h(q.x, q.y) < SEA_Y + 3.0:
					sc -= 10.0
				if sc > bs:
					bs = sc
					best = q
		sites[k] = hub(best)


## The roads from village to village and on to the causeway foot: A* (grade-costed, so they wind round the
## hills), pushed off the straight line by a wiggle field and a waypoint to one side on the long legs.
## Each road stops at the edge of the villages it joins; VillageGen brings it in to the square.
func _trunk_roads() -> void:
	trunk = RoadGen.new(t)
	_wig = FastNoiseLite.new()
	_wig.seed = rseed + 88
	_wig.frequency = 0.006
	trunk.wiggle = _wig
	trunk.wiggle_k = 0.9
	legs.clear()
	var ends: Array = sites.duplicate()
	ends.append(FOOT)
	for k in ends.size() - 1:
		var a: Vector2 = ends[k]
		var b: Vector2 = ends[k + 1]
		var pts: Array = [a]
		var long := a.distance_to(b) > 700.0
		if long:   # a waypoint to one side: the road bends away and comes back
			var m := a.lerp(b, rng.randf_range(0.4, 0.6)) + (b - a).normalized().orthogonal() \
				* rng.randf_range(110.0, 170.0) * (1.0 if rng.randf() < 0.5 else -1.0)
			if _route_dist(m) < 260.0 and t.h(local(m).x, local(m).y) > SEA_Y + 3.0:
				pts.insert(1, m)
		pts.append(b)
		var cells := PackedInt32Array()
		for j in pts.size() - 1:
			var la := local(pts[j])
			var lb := local(pts[j + 1])
			var win := Rect2(la, Vector2.ZERO).expand(lb).grow(300.0)
			var wr := Rect2i(int(win.position.x / 2.0), int(win.position.y / 2.0), int(win.size.x / 2.0), int(win.size.y / 2.0)) \
				.intersection(Rect2i(1, 1, t.nx - 2, t.nz - 2))
			var part := trunk.find(trunk.cell(la), trunk.cell(lb), false, wr)
			if part.is_empty():
				push_warning("prologue: no road between %s and %s" % [str(pts[j]), str(pts[j + 1])])
				continue
			if not cells.is_empty():
				part = part.slice(1)
			cells.append_array(part)
		# Trim the stretch inside the villages (their own main roads take over there)
		var keep := PackedInt32Array()
		var inside_r := VillageGen.R + 10.0
		for c in cells:
			var q := hub(Vector2(c % t.nx, c / t.nx) * TerrainGen.SPACING)
			if q.distance_to(a) < inside_r or (k + 1 < sites.size() and q.distance_to(b) < inside_r):
				continue
			keep.append(c)
		var before := trunk.roads.size()
		trunk.add(keep, 2.6, "trunk")
		var m_len := 0.0
		if trunk.roads.size() > before:
			var rp: PackedVector2Array = trunk.roads[-1]["pts"]
			m_len = float(rp.size() - 1)   # (points 1 m apart)
			trunk.roads[-1]["leg"] = k
		# Walking metres: the trunk plus the way in to each square (about the village radius)
		var walk := m_len + inside_r * (2.0 if k + 1 < sites.size() else 1.0)
		var to_id: String = VILLAGES[k + 1]["id"] if k + 1 < sites.size() else "causeway"
		legs.append({"from": VILLAGES[k]["id"], "to": to_id, "m": walk, "min": walk / WALK / 60.0})


## Where the trunk roads meet each village's edge (VillageGen's entries), local metres.
func _entries(k: int) -> Array:
	var out: Array = []
	var c: Vector2 = sites[k]
	for r in trunk.roads:
		if String(r["kind"]) != "trunk":
			continue
		var pts: PackedVector2Array = r["pts"]
		for e in [pts[0], pts[pts.size() - 1]]:
			if hub(e).distance_to(c) < VillageGen.R + 40.0:
				out.append(e)
	return out


## A lookout on each mountain: the highest gentle spot facing the route, levelled, with a trail up. The
## cliff bands wall off much of a mountain, so the best few spots are tried in turn and the first a trail
## can reach wins; trails never cross the deep river (that would want a bridge half-way up a mountain).
func _lookouts() -> void:
	lookouts.clear()
	trunk.block = _deep_mask()
	for mi in mountains.size():
		var m: Dictionary = mountains[mi]
		var c: Vector2 = m["c"]
		var r := float(m["r"])
		var cands: Array = []   # [score, hub point]
		for k in 64:
			var a := TAU * k / 64.0
			for f in [0.12, 0.18, 0.25, 0.32, 0.4]:
				var q: Vector2 = c + Vector2(cos(a), sin(a)) * r * f
				var lq := local(q)
				if lq.x < 10 or lq.y < 10 or lq.x > t.size_m().x - 10 or lq.y > t.size_m().y - 10:
					continue
				if trunk.block[t.idx(lq.x, lq.y)] == 1:
					continue
				var face := (q - c).normalized()
				var toward := -_route_dir(q)
				cands.append([t.h(lq.x, lq.y) - t.slope_at(lq.x, lq.y) * 60.0 + face.dot(toward) * 30.0, q])
		if cands.is_empty():
			continue
		cands.sort_custom(func(u, v): return float(u[0]) > float(v[0]))
		var best: Vector2 = cands[0][1]
		var path := PackedInt32Array()
		var tried: Array = []
		for cd in cands:
			if tried.size() >= 10:
				break
			var q: Vector2 = cd[1]
			if tried.any(func(o): return q.distance_to(o) < 25.0):   # (spread the tries over the mountain)
				continue
			tried.append(q)
			var lq := local(q)
			var to := local(_route_point(q))
			var win := Rect2(lq, Vector2.ZERO).expand(to).grow(260.0)
			path = trunk.find(trunk.cell(lq), trunk.cell(to), true, Rect2i(int(win.position.x / 2.0),
				int(win.position.y / 2.0), int(win.size.x / 2.0), int(win.size.y / 2.0)).intersection(Rect2i(1, 1, t.nx - 2, t.nz - 2)))
			if path.size() > 4:
				best = q
				break
		if path.size() <= 4:
			push_warning("prologue: no trail up mountain %d" % mi)
		var lb := local(best)
		var y := t.h(lb.x, lb.y)
		_level(lb, 7.0, y)
		lookouts.append({"at": best, "y": y, "face": (best - c).normalized(), "mountain": mi})
		if path.size() > 4:
			trunk.add(path, 1.1, "trail")
	trunk.block = PackedByteArray()


## Cells on or beside the deep river (its water and banks, plus a little): no trail goes there.
func _deep_mask() -> PackedByteArray:
	var mask := PackedByteArray()
	mask.resize(t.nx * t.nz)
	var sp := TerrainGen.SPACING
	for r in rivers:
		if String(r["kind"]) != "deep":
			continue
		var pts: PackedVector2Array = r["pts"]
		for k in pts.size():
			var q := local(pts[k])
			var reach := float(r["hw"][k]) + float(r["bank"]) + 3.0
			var rc := int(ceilf(reach / sp))
			for dz in range(-rc, rc + 1):
				for dx in range(-rc, rc + 1):
					if Vector2(dx, dz).length() * sp <= reach:
						mask[t.idx(q.x + dx * sp, q.y + dz * sp)] = 1
	return mask


func _route_point(p: Vector2) -> Vector2:
	var best := FOOT
	var bd := INF
	for s in _segs:
		var q := Geometry2D.get_closest_point_to_segment(p, s[0], s[1])
		if p.distance_to(q) < bd:
			bd = p.distance_to(q)
			best = q
	return best


## Unit vector from p toward... away from the route (so -this faces it).
func _route_dir(p: Vector2) -> Vector2:
	return (p - _route_point(p)).normalized()


## Level a disc (local metres) to height y, blending out over 6 m.
func _level(c: Vector2, r: float, y: float) -> void:
	var sp := TerrainGen.SPACING
	var reach := r + 6.0
	var hg := t.hgt
	for iz in range(maxi(int((c.y - reach) / sp), 0), mini(int((c.y + reach) / sp) + 1, t.nz)):
		for ix in range(maxi(int((c.x - reach) / sp), 0), mini(int((c.x + reach) / sp) + 1, t.nx)):
			var d := Vector2(ix * sp, iz * sp).distance_to(c)
			var wgt := 1.0 - smoothstep(r, reach, d)
			if wgt > 0.0:
				var i := iz * t.nx + ix
				hg[i] = lerpf(hg[i], y, wgt)
	t.hgt = hg


## Scenery huts off the long legs: a few lonely cottages and a woodcutter's camp, each on a short spur.
func _huts() -> void:
	huts.clear()
	var placer := VillageGen.new(t, rseed + 500)
	placer.roads = trunk
	for k in VILLAGES.size():
		var n := int(VILLAGES[k].get("huts", 0))
		if n == 0:
			continue
		var road: Dictionary = {}
		for r in trunk.roads:
			if int(r.get("leg", -1)) == k - 1:
				road = r
		if road.is_empty():
			continue
		var pts: PackedVector2Array = road["pts"]
		for j in n:
			var f := lerpf(0.22, 0.82, float(j) / maxf(n - 1, 1))
			var i := clampi(int(pts.size() * f), 3, pts.size() - 4)
			var tg := (pts[i + 3] - pts[i - 3]).normalized()
			var placed := false
			for attempt in 8:
				var side := 1.0 if (j + attempt) % 2 == 0 else -1.0
				var nrm := Vector2(-tg.y, tg.x) * side
				var hut_wall := VillageThemes.pick(VillageThemes.of(String(VILLAGES[k]["city"])).get("walls", []), rng, "plaster")
				var spec := {"kind": "hut", "w": snappedf(rng.randf_range(4.8, 6.2), 0.1), "d": snappedf(rng.randf_range(4.2, 5.0), 0.1),
					"floors": 1, "roof": "gable" if rng.randf() < 0.7 else "hip", "corner": "sharp", "wall": hut_wall.get_slice("/", 0),
					"wall_tone": rng.randi_range(1, 2), "chimney": rng.randf() < 0.5, "roof_ramp": "timber",
					"roof_tone": rng.randi_range(1, 2), "pitch": rng.randf_range(1.2, 1.5), "seed": rng.randi(), "age": 1.0,
					"city": VILLAGES[k]["city"], "camp": j == n / 2}
				var at: Vector2 = pts[clampi(i + attempt * 6, 3, pts.size() - 4)] + nrm * rng.randf_range(16.0, 26.0)
				if placer._try(spec, at, -nrm, false):
					placed = true
					var door: Vector2 = at - nrm * (float(spec["d"]) * 0.5 + 1.5)
					var spur := trunk.find(trunk.cell(door), trunk.cell(pts[i]), true,
						placer._window(door, pts[i], 40.0))
					if spur.size() > 2:
						trunk.add(spur, 1.2, "spur")
					break
			if not placed:
				push_warning("prologue: no room for hut %d on the leg to %s" % [j, VILLAGES[k]["id"]])
	placer._fit()
	for b in placer.buildings:
		b["at"] = hub(b["at"])
		huts.append(b)


func _villages() -> void:
	vgens.clear()
	for k in sites.size():
		var vg := VillageGen.new(t, rseed + 31 * (k + 1))
		vg.preset_centre = local(sites[k])
		vg.city = String(VILLAGES[k]["city"])
		vg.entries = _entries(k)
		vg.tower_site = _tower_site(local(sites[k]))
		vg.generate()
		vgens.append(vg)
		print("  %s: %d buildings, rejects %s, overlaps %d" % [VILLAGES[k]["id"], vg.buildings.size(), str(vg.rejects), vg.overlaps()])


## A rise 90-170 m from the centre that stands out over its surroundings, or none.
func _tower_site(c: Vector2) -> Vector2:
	var best := Vector2(-1, -1)
	var bs := 4.0   # (at least 4 m of prominence)
	for k in 24:
		var a := TAU * k / 24.0
		for d in [95.0, 125.0, 155.0]:
			var q: Vector2 = c + Vector2(cos(a), sin(a)) * d
			if q.x < 30 or q.y < 30 or q.x > t.size_m().x - 30 or q.y > t.size_m().y - 30:
				continue
			if t.slope_at(q.x, q.y) > 0.3 or t.h(q.x, q.y) < SEA_Y + 4.0:
				continue
			var mean := 0.0
			for j in 8:
				mean += t.h(q.x + cos(TAU * j / 8.0) * 50.0, q.y + sin(TAU * j / 8.0) * 50.0)
			var prom := t.h(q.x, q.y) - mean / 8.0
			if prom > bs:
				bs = prom
				best = q
	return best


## One edge field for all roads (trunk, trails, spurs, every village's, the footpaths), for painting and trees.
func _edges() -> void:
	edge = trunk.edge_d.duplicate()
	for rg in vgens.map(func(vg): return (vg as VillageGen).roads) + ([ways] if ways != null else []):
		var e: PackedFloat32Array = (rg as RoadGen).edge_d
		for i in edge.size():
			if e[i] < edge[i]:
				edge[i] = e[i]


# ------------------------------------------------------------------ footpaths and farm tracks

## Footpaths and farm tracks, built like the roads (docs/PROCGEN.md §3): every quest area round a village
## (WorldData.QUEST_SPAWNS) gets a footpath from its gate (a rectangle's west side) or edge to the first road it
## meets, by RoadGen's cheapest way over the ground (grade cost, a price per stream cell so it crosses water
## square-on, a wiggle field so it wanders); a rectangular field also gets a farm track from its shack door
## round the north strip to the path at the gate. Smoothed (Chaikin), resampled, profiled and carved like the
## roads, painted from the same edge field, decorated by WayDecor, crossings found by _fords (a plank bridge
## over a brook). Kinds "path" (built from the road to the area) and "track"; tagged "area": "<village>/<id>".
func _area_paths() -> void:
	ways = RoadGen.new(t)
	var wig := FastNoiseLite.new()
	wig.seed = rseed + 91
	wig.frequency = 0.025
	ways.wiggle = wig
	ways.wiggle_k = 1.4
	for i in ways.net.size():
		if trunk.net[i] == 1:
			ways.net[i] = 1
	for vg in vgens:
		var vn: PackedByteArray = (vg as VillageGen).roads.net
		for i in vn.size():
			if vn[i] == 1:
				ways.net[i] = 1
	for k in VILLAGES.size():
		var vid := String(VILLAGES[k]["id"])
		var vc: Vector2 = (vgens[k] as VillageGen).centre
		for area in WorldData.QUEST_SPAWNS.get(vid, {}).get("areas", []):
			var c: Vector2 = vc + Vector2(float(area["at"][0]), float(area["at"][1]))
			var tag := vid + "/" + String(area["id"])
			if area.has("rect"):
				var half := Vector2(float(area["rect"][0]), float(area["rect"][1])) * 0.5
				var gate := c + Vector2(-half.x, 8.0)
				_way([gate, vc], 0.9, "path", tag)
				_way([c + Vector2(half.x * 0.68, -half.y * 0.62), c + Vector2(half.x * 0.15, -half.y * 0.68),
					c + Vector2(-half.x * 0.6, -half.y * 0.45), gate], 1.0, "track", tag)
			else:
				_way([c - (c - vc).normalized() * float(area["radius"]) * 0.85, vc], 0.9, "path", tag)
		var dg: Dictionary = WorldData.DUNGEONS.get(vid, {})
		if not dg.is_empty():   # the dungeon's cave mouth: a path from its door, round the side of its monster area
			var at := vc + Vector2(float(dg["at"][0]), float(dg["at"][1]))
			var fw := (vc + Vector2(float(dg["face"][0]), float(dg["face"][1])) - at).normalized()
			var stops: Array = [at + fw * 2.5]
			for area in WorldData.QUEST_SPAWNS.get(vid, {}).get("areas", []):
				if String(area["id"]) == String(dg.get("near", "")):
					var ac := vc + Vector2(float(area["at"][0]), float(area["at"][1]))
					stops.append(ac + fw.orthogonal() * float(dg.get("side", 1.0)) * (float(area["radius"]) + 10.0))
			stops.append(vc)
			_way(stops, 0.9, "path", vid + "/" + String(dg["id"]))
	_square_crossings()
	ways.carve()


## One footpath or track through `stops` (local), the last leg ending on the first road or path it meets.
## A "path" is stored from the road end to the area.
func _way(stops: Array, hw: float, kind: String, tag: String) -> void:
	var cells := PackedInt32Array()
	for j in stops.size() - 1:
		var a: Vector2 = stops[j]
		var b: Vector2 = stops[j + 1]
		var win := Rect2(a, Vector2.ZERO).expand(b).grow(60.0)
		var wr := Rect2i(int(win.position.x / 2.0), int(win.position.y / 2.0), int(win.size.x / 2.0), int(win.size.y / 2.0)) \
			.intersection(Rect2i(1, 1, t.nx - 2, t.nz - 2))
		var part := ways.find(ways.cell(a), ways.cell(b), j == stops.size() - 2, wr)
		if part.is_empty():
			push_warning("prologue: no %s for %s" % [kind, tag])
			return
		cells.append_array(part if cells.is_empty() else part.slice(1))
	if kind == "path":
		cells.reverse()
	var before := ways.roads.size()
	ways.add(cells, hw, kind)
	if ways.roads.size() > before:
		ways.roads[-1]["area"] = tag


## Paths cross a brook square-on, on the line its footbridge takes (_footbridge): the points within a few
## metres of each crossing are bent onto the line through the brook's centre across the current, easing back
## into the path's own line, and the path gets a fresh height profile.
func _square_crossings() -> void:
	for road in ways.roads:
		var pts: PackedVector2Array = road["pts"]
		var moved := false
		for r in rivers:
			if String(r["kind"]) != "brook":
				continue
			var rp: PackedVector2Array = r["pts"]
			var k := 0
			while k < pts.size():
				var j := _nearest_pt(rp, hub(pts[k]))
				if hub(pts[k]).distance_to(rp[j]) > float(r["hw"][j]) + 0.5:
					k += 1
					continue
				var k0 := k
				while k < pts.size() and hub(pts[k]).distance_to(rp[_nearest_pt(rp, hub(pts[k]))]) <= float(r["hw"][j]) + 0.5:
					k += 1
				var m := (k0 + k - 1) / 2
				var c := _crossing(r, hub(pts[m]), pts[mini(m + 3, pts.size() - 1)] - pts[maxi(m - 3, 0)])
				var cl := local(c[0])
				var n: Vector2 = c[1]
				var tg := n.orthogonal()
				var span := float(c[2]) + 2.5
				for kk in range(maxi(m - 30, 0), mini(m + 31, pts.size())):
					var q := pts[kk] - cl
					var w := 1.0 - smoothstep(span, span + 10.0, absf(q.dot(n)))
					pts[kk] -= tg * q.dot(tg) * w
				moved = true
		if moved:
			road["pts"] = pts
			ways.reprofile(road)


## Where a road crossing near hub point `p` (heading `dir`) meets river r: [hub centre-line point, the unit
## normal across the current (pointing along dir), the half width there, the water level there].
func _crossing(r: Dictionary, p: Vector2, dir: Vector2) -> Array:
	var rp: PackedVector2Array = r["pts"]
	var j := _nearest_pt(rp, p)
	var n := (rp[mini(j + 1, rp.size() - 1)] - rp[maxi(j - 1, 0)]).normalized().orthogonal()
	if n.dot(dir) < 0.0:
		n = -n
	return [rp[j], n, float(r["hw"][j]), float(r["y"][j])]


## A plank footbridge where a road or path crosses a brook: square across the water whatever the road's angle
## (_square_crossings already bent paths onto this line), from bank to bank, each end out where the ground
## stands a little above the water so the deck rests on it there. PrologueData walks heroes on the deck.
func _footbridge(r: Dictionary, p: Vector2, dir: Vector2, road: Dictionary) -> Dictionary:
	var c := _crossing(r, p, dir)
	var n: Vector2 = c[1]
	var hw := float(c[2])
	var ends: Array = []
	for sg in [-1.0, 1.0]:
		var d := hw + 0.6
		while d < hw + 3.5:
			var q := local(c[0] + n * float(sg) * d)
			if t.h(q.x, q.y) >= float(c[3]) + 0.2:
				break
			d += 0.25
		ends.append(c[0] + n * float(sg) * d)
	var a: Vector2 = ends[0]
	var b: Vector2 = ends[1]
	return {"a": a, "b": b, "hw": float(road["hw"]) + 0.2, "y0": t.h(local(a).x, local(a).y), "y1": t.h(local(b).x, local(b).y),
		"kind": road["kind"], "style": "plank", "hump": 0.12, "water": c[3]}


# ------------------------------------------------------------------ rivers

## River plan: which leg each river crosses, and how deep it runs. Shallow rivers are waded (a ford where a road
## crosses); the deep one can't be (PrologueData blocks its water) and every road over it gets a bridge.
const RIVER_PLAN := [
	{"leg": 1, "kind": "deep", "depth": 2.4, "hw": [5.0, 11.0], "bank": 3.0},
	{"leg": 0, "kind": "shallow", "depth": 0.45, "hw": [2.0, 6.5], "bank": 5.0},
	{"leg": 2, "kind": "shallow", "depth": 0.45, "hw": [2.0, 6.0], "bank": 5.0},
]
const UPHILL := 60.0          # river path cost per metre climbed (they follow valleys, cut only short rises)

var _heap: RoadGen            # (borrowed for its binary heap)


## Each river: from a spring high on the mountain nearest its leg, down through a point on that leg (so the
## route has to cross it), then on to the sea on the far side of the road. Paths are the cheapest way
## downhill (climbing costs UPHILL per metre, so they wind along valleys and cut through only small rises),
## kept off the villages, the causeway foot and each other. The water surface never rises downstream.
func _rivers() -> void:
	rivers.clear()
	_heap = RoadGen.new(t)
	var blocked := PackedByteArray()
	blocked.resize(t.nx * t.nz)
	_block_discs(blocked)
	for plan in RIVER_PLAN:
		var leg := int(plan["leg"])
		if leg + 1 >= sites.size():
			continue
		var a: Vector2 = sites[leg]
		var b: Vector2 = sites[leg + 1]
		var p := Vector2.ZERO
		for attempt in 12:
			p = a.lerp(b, rng.randf_range(0.35, 0.65))
			if p.distance_to(a) > VillageGen.R + 90.0 and p.distance_to(b) > VillageGen.R + 90.0:
				break
		var m: Dictionary = mountains[0]
		for mm in mountains:
			if p.distance_to(mm["c"]) < p.distance_to(m["c"]):
				m = mm
		var spring: Vector2 = m["c"] + (p - m["c"]).normalized() * float(m["r"]) * 0.3
		var side := signf((b - a).cross(m["c"] - a))   # (the mountain's side of the leg)
		var up := _river_path(local(spring), local(p), blocked, -1.0, a, b, 0.0)
		var down := _river_path(local(p), Vector2(-1, -1), blocked, SEA_Y, a, b, side)
		if up.is_empty() or down.is_empty():
			push_warning("prologue: no river across leg %d" % leg)
			continue
		var cells := up
		cells.append_array(down.slice(1))
		var raw := PackedVector2Array()
		for i in cells:
			raw.append(Vector2(i % t.nx, i / t.nx) * TerrainGen.SPACING)
		var pts := RoadGen._resample(RoadGen._chaikin(raw, 3), 2.0)
		var ys := PackedFloat32Array()
		var lvl := 1e9
		var hw := PackedFloat32Array()
		var w2: Array = plan["hw"]
		for k in pts.size():
			lvl = minf(lvl, t.h(pts[k].x, pts[k].y) - 0.05)
			ys.append(maxf(lvl, SEA_Y))
			hw.append(lerpf(float(w2[0]), float(w2[1]), smoothstep(0.0, 1.0, float(k) / pts.size())))
		var hp := PackedVector2Array()
		for q in pts:
			hp.append(hub(q))
		rivers.append({"pts": hp, "y": ys, "hw": hw, "kind": plan["kind"], "depth": plan["depth"], "bank": plan["bank"],
			"leg": leg})
		# Keep the next rivers away from this one
		for q in pts:
			var rr := int(40.0 / TerrainGen.SPACING)
			var c := Vector2i(q / TerrainGen.SPACING)
			for dz in range(-rr, rr + 1, 2):
				for dx in range(-rr, rr + 1, 2):
					var x := c.x + dx
					var z := c.y + dz
					if x >= 0 and z >= 0 and x < t.nx and z < t.nz:
						blocked[z * t.nx + x] = 1
	_spur_river()
	_east_field_brook()
	_carve_rivers()
	t._slopes()
	# Streams for the later stages: roads pay to cross (so they cross square-on), trees and houses keep off
	var sp := TerrainGen.SPACING
	for r in rivers:
		var pts: PackedVector2Array = r["pts"]
		for k in pts.size():
			var q := local(pts[k])
			var rr := int(ceilf(float(r["hw"][k]) / sp))
			for dz in range(-rr, rr + 1):
				for dx in range(-rr, rr + 1):
					var i := t.idx(q.x + dx * sp, q.y + dz * sp)
					t.flow[i] = maxf(t.flow[i], 5000.0)


## Waypoints the spur river passes, as offsets from the East Field's centre, in order (see _spur_river).
const SPUR_VIA := [Vector2(60.0, -45.0)]
const SPUR_HW := [1.5, 3.2]

## A small wadeable river off the mountain nearest Millbrook, down past the East Field (the irrigation brook,
## _east_field_brook, branches off it and drains back into it) and on to the sea. Paths as for the
## others (cheapest way downhill, kept out of the villages), through waypoints so it passes the field.
func _spur_river() -> void:
	var fc := Vector2.ZERO
	var found := false
	for area in WorldData.QUEST_SPAWNS["millbrook"]["areas"]:
		if String(area["id"]) == "east_field":
			fc = sites[0] + Vector2(float(area["at"][0]), float(area["at"][1]))
			found = true
	if not found:
		return
	var blocked := PackedByteArray()
	blocked.resize(t.nx * t.nz)
	_block_discs(blocked)
	var m: Dictionary = mountains[0]
	for mm in mountains:
		if fc.distance_to(mm["c"]) < fc.distance_to(m["c"]):
			m = mm
	var spring: Vector2 = m["c"] + (fc - m["c"]).normalized() * float(m["r"]) * 0.62
	var stops: Array = [local(spring)]
	for v in SPUR_VIA:
		stops.append(local(fc + v))
	var cells := PackedInt32Array()
	for k in stops.size():
		var leg: PackedInt32Array
		if k + 1 < stops.size():
			leg = _river_path(stops[k], stops[k + 1], blocked, -1.0, Vector2.ZERO, Vector2.ZERO, 0.0)
		else:
			leg = _river_path(stops[k], Vector2(-1, -1), blocked, SEA_Y, Vector2.ZERO, Vector2.ZERO, 0.0)
		if leg.is_empty():
			push_warning("prologue: no spur river")
			return
		cells.append_array(leg if cells.is_empty() else leg.slice(1))
	var raw := PackedVector2Array()   # (every 5th cell: the grid's staircase would show as small zigzags)
	for k in range(0, cells.size(), 5):
		raw.append(Vector2(cells[k] % t.nx, cells[k] / t.nx) * TerrainGen.SPACING)
	var last := cells[cells.size() - 1]
	raw.append(Vector2(last % t.nx, last / t.nx) * TerrainGen.SPACING)
	var pts := RoadGen._resample(RoadGen._chaikin(raw, 3), 2.0)
	var meander := PackedVector2Array(pts)   # (the cheapest path runs dead straight along the grid in places: sway it)
	for k in range(1, pts.size() - 1):
		var tg := (pts[k + 1] - pts[k - 1]).normalized()
		var sway := sin(k * 0.085) * 3.2 + sin(k * 0.21 + 1.3) * 1.4
		meander[k] = pts[k] + Vector2(-tg.y, tg.x) * sway
	pts = meander
	var ys := PackedFloat32Array()
	var hw := PackedFloat32Array()
	var lvl := 1e9
	for k in pts.size():
		lvl = minf(lvl, t.h(pts[k].x, pts[k].y) - 0.05)
		ys.append(maxf(lvl, SEA_Y))
		hw.append(lerpf(float(SPUR_HW[0]), float(SPUR_HW[1]), smoothstep(0.0, 1.0, float(k) / pts.size())))
	var hp := PackedVector2Array()
	for q in pts:
		hp.append(hub(q))
	rivers.append({"pts": hp, "y": ys, "hw": hw, "kind": "shallow", "depth": 0.4, "bank": 4.0, "leg": 0, "spur": true})


# ------------------------------------------------------------------ branches (brooks)

const BROOK := {"hw": 1.5, "depth": 0.5, "bank": 5.0}   # (bank wider than 2 grid cells: smooth, not blocky)

## The East Field's irrigation brook, the first user of _branch: off the spur river upstream of the field,
## along its north side, down its west side (the footpath crosses it there on AreaDress's plank bridge), round
## the south end and back into the spur downstream. Via points are offsets from the field's centre and half
## size, so the brook follows the field if it moves. Tagged "brook": "east_field" in layout["rivers"].
func _east_field_brook() -> void:
	var spur := -1
	for i in rivers.size():
		if rivers[i].get("spur", false):
			spur = i
	if spur < 0:
		return
	var c := Vector2.INF
	var half := Vector2.ZERO
	for area in WorldData.QUEST_SPAWNS["millbrook"]["areas"]:
		if String(area["id"]) == "east_field":
			c = sites[0] + Vector2(float(area["at"][0]), float(area["at"][1]))
			half = Vector2(float(area["rect"][0]), float(area["rect"][1])) * 0.5
	if c == Vector2.INF:
		return
	var pp: PackedVector2Array = rivers[spur]["pts"]
	var ka := _nearest_pt(pp, c + Vector2(half.x * 0.7, -half.y - 36.0))   # (upstream, north of the field)
	var kb := _nearest_pt(pp, c + Vector2(half.x + 58.0, half.y + 24.0))    # (downstream, south-east of it)
	var wx := -half.x - 8.0   # (the field sits in a shallow basin, a low ridge to its south: the brook hugs the fence)
	var via := PackedVector2Array([
		c + Vector2(half.x * 0.35, -half.y - 13.0),
		c + Vector2(-half.x * 0.35, -half.y - 10.0),
		c + Vector2(wx + 2.0, -half.y - 3.0),
		c + Vector2(wx - 2.0, -half.y * 0.45),
		c + Vector2(wx + 1.0, 4.0),
		c + Vector2(wx - 1.0, half.y * 0.5),
		c + Vector2(wx + 3.0, half.y + 6.0),
		c + Vector2(-half.x * 0.3, half.y + 8.0),
		c + Vector2(half.x * 0.35, half.y + 7.0),
		c + Vector2(half.x + 16.0, half.y + 12.0)])
	var bi := _branch(spur, ka, kb, float(BROOK["hw"]), via, 0.8)
	if bi >= 0:
		rivers[bi]["brook"] = "east_field"


func _nearest_pt(pts: PackedVector2Array, p: Vector2) -> int:
	var best := 0
	var bd := INF
	for k in pts.size():
		var d := pts[k].distance_squared_to(p)
		if d < bd:
			bd = d
			best = k
	return best


## A branch off river `parent` (a brook, a mill race...), for any river and either side. It leaves the parent's
## SIDE at point `from_k`: it starts on the parent's centre line, inside its water, and heads off downstream at
## about 45°, so the bank opening is one carved channel (no gap, no seam). It wanders through `via` (hub-local,
## in order) and rejoins the parent at point `to` the same way (to > from_k: downstream), or with `to` < 0 finds
## its own way down to the sea from the last via point. `hw`: half width (m); `wander`: meander sway (m), none at
## the two ends. Water levels (_levels): no higher than the parent at the fork, never rising downstream, easing
## down to exactly the parent's level at the mouth; the bed is cut deeper where the ground rises. Appends the
## branch to `rivers` (after its parent: _settle_rivers settles parents first) and returns its index, or -1.
func _branch(parent: int, from_k: int, to: int, hw: float, via: PackedVector2Array, wander := 1.0) -> int:
	var par: Dictionary = rivers[parent]
	var pp: PackedVector2Array = par["pts"]
	var phw: PackedFloat32Array = par["hw"]
	var pys: PackedFloat32Array = par["y"]
	if from_k < 0 or from_k >= pp.size() - 1 or to >= pp.size() or (to >= 0 and to <= from_k + 4):
		push_warning("prologue: no branch off river %d from %d to %d (the mouth must be downstream)" % [parent, from_k, to])
		return -1
	var a := pp[from_k]
	var first: Vector2 = via[0] if via.size() > 0 else (pp[to] if to >= 0 else a + (pp[from_k + 1] - a).orthogonal() * 10.0)
	var ctl := PackedVector2Array([a, _side_step(pp, phw, from_k, first, hw, 1.0)])
	ctl.append_array(via)
	var bottom := SEA_Y
	var ease := 0
	if to >= 0:
		ctl.append(_side_step(pp, phw, to, ctl[ctl.size() - 1], hw, -1.0))
		ctl.append(pp[to])
		bottom = pys[to]
		ease = int(ceilf((phw[to] + hw + 8.0) / 2.0))
	else:
		var blocked := PackedByteArray()
		blocked.resize(t.nx * t.nz)
		_block_discs(blocked)
		var cells := _river_path(local(ctl[ctl.size() - 1]), Vector2(-1, -1), blocked, SEA_Y, Vector2.ZERO, Vector2.ZERO, 0.0)
		if cells.size() < 2:
			push_warning("prologue: branch off river %d finds no way to the sea" % parent)
			return -1
		for k in range(5, cells.size(), 5):
			ctl.append(hub(Vector2(cells[k] % t.nx, cells[k] / t.nx) * TerrainGen.SPACING))
		var last := cells[cells.size() - 1]
		ctl.append(hub(Vector2(last % t.nx, last / t.nx) * TerrainGen.SPACING))
	var pts := RoadGen._resample(RoadGen._chaikin(ctl, 3), 2.0)
	var n := pts.size()
	var ends := maxf(phw[from_k], phw[to] if to >= 0 else 0.0) + hw + 6.0
	var meander := PackedVector2Array(pts)
	var hws := PackedFloat32Array()
	for k in n:
		var s := k * 2.0
		var fade := smoothstep(0.0, ends, s) * (smoothstep(0.0, ends, (n - 1 - k) * 2.0) if to >= 0 else 1.0)
		if k > 0 and k < n - 1:
			var tg := (pts[k + 1] - pts[k - 1]).normalized()
			meander[k] = pts[k] + tg.orthogonal() * (sin(k * 0.13 + parent) * 0.7 + sin(k * 0.31 + 2.0) * 0.3) * wander * fade
		hws.append(hw * (1.0 + 0.12 * sin(k * 0.09 + 1.0) * fade))
	pts = meander
	var cap := PackedFloat32Array()
	for q in pts:
		var l := local(q)
		cap.append(t.h(l.x, l.y) - 0.05)
	rivers.append({"pts": pts, "y": _levels(cap, pys[from_k], bottom, ease), "hw": hws, "kind": "brook",
		"depth": BROOK["depth"], "bank": BROOK["bank"], "leg": par.get("leg", 0), "parent": parent, "from_k": from_k,
		"to_k": to, "ease": ease})
	return rivers.size() - 1


## Where a branch clears its parent's bank at the parent's point k: out on the side `toward` lies, angled
## downstream (dir 1: leaving) or reached from upstream (dir -1: joining), so it meets the current at about 45°.
func _side_step(pp: PackedVector2Array, phw: PackedFloat32Array, k: int, toward: Vector2, hw: float, dir: float) -> Vector2:
	var tg := (pp[mini(k + 1, pp.size() - 1)] - pp[maxi(k - 1, 0)]).normalized()
	var nrm := tg.orthogonal()
	var sd := 1.0 if nrm.dot(toward - pp[k]) >= 0.0 else -1.0
	return pp[k] + (tg * 0.8 * dir + nrm * sd).normalized() * (phw[k] + hw + 2.5)


## Water levels along a river or branch from the highest the water may stand at each point (`cap`: just under
## the ground or the lower bank): never above `top` (a branch: its parent's level at the fork), never rising
## downstream, never below `bottom` (the sea, or the level of the water a branch drains into); a branch eases
## down over its last `ease` points to exactly `bottom`, so it meets that water flush.
## Rule (docs/PROCGEN.md §3): water only flows down or level, never up; where the ground rises the bed is cut.
static func _levels(cap: PackedFloat32Array, top: float, bottom: float, ease: int) -> PackedFloat32Array:
	var ys := PackedFloat32Array()
	var lvl := top
	for c in cap:
		lvl = minf(lvl, c)
		ys.append(maxf(lvl, bottom))
	var n := ys.size()
	for k in range(maxi(n - ease, 0), n):
		var w := smoothstep(0.0, 1.0, float(k - (n - ease) + 1) / float(ease))
		ys[k] = lerpf(ys[k], bottom, w)
	return ys


## Bake check for the rule (docs/PROCGEN.md §3): water never runs uphill. Along every river and branch the
## surface never rises downstream; a branch starts no higher than its parent at the fork and meets the water it
## drains into exactly at its level; nothing ends below the sea. One line per broken rule (empty: all good).
func river_errors() -> PackedStringArray:
	var out := PackedStringArray()
	for i in rivers.size():
		var r: Dictionary = rivers[i]
		var ys: PackedFloat32Array = r["y"]
		var nm := "river %d (%s)" % [i, r["kind"]]
		for k in ys.size() - 1:
			if ys[k + 1] > ys[k] + 0.001:
				out.append("%s rises %.3f m at point %d of %d" % [nm, ys[k + 1] - ys[k], k + 1, ys.size()])
		if ys[ys.size() - 1] < SEA_Y - 0.001:
			out.append("%s ends %.2f m below the sea" % [nm, SEA_Y - ys[ys.size() - 1]])
		if not r.has("parent"):
			continue
		var p := int(r["parent"])
		if p >= i:
			out.append("%s comes before its parent %d (settled out of order)" % [nm, p])
			continue
		var pys: PackedFloat32Array = rivers[p]["y"]
		if ys[0] > pys[int(r["from_k"])] + 0.001:
			out.append("%s starts %.3f m above its parent at the fork" % [nm, ys[0] - pys[int(r["from_k"])]])
		var tk := int(r["to_k"])
		if tk >= 0 and absf(ys[ys.size() - 1] - pys[tk]) > 0.005:
			out.append("%s meets its parent %.3f m off its level at the mouth" % [nm, ys[ys.size() - 1] - pys[tk]])
	return out


## No rivers through the villages or onto the causeway foot.
func _block_discs(blocked: PackedByteArray) -> void:
	var sp := TerrainGen.SPACING
	var discs: Array = [[FOOT, 90.0]]
	for s in sites:
		discs.append([s, VillageGen.R + 35.0])
	for dsc in discs:
		var c := local(dsc[0])
		var r := float(dsc[1])
		for iz in range(maxi(int((c.y - r) / sp), 0), mini(int((c.y + r) / sp) + 1, t.nz)):
			for ix in range(maxi(int((c.x - r) / sp), 0), mini(int((c.x + r) / sp) + 1, t.nx)):
				if Vector2(ix * sp, iz * sp).distance_to(c) < r:
					blocked[iz * t.nx + ix] = 1


## Cheapest way downhill (Dijkstra, local metres): to `goal`, or (goal.x < 0) to the first cell below `sea`.
## With `side` != 0, cells on that side of the leg a→b (beyond 15 m of it) are off limits: the river goes
## on across the road, not back toward its mountain.
func _river_path(from: Vector2, goal: Vector2, blocked: PackedByteArray, sea: float, a: Vector2, b: Vector2,
		side: float) -> PackedInt32Array:
	var nx := t.nx
	var sp := TerrainGen.SPACING
	var s := t.idx(from.x, from.y)
	var gi := t.idx(goal.x, goal.y) if goal.x >= 0 else -1
	var win := Rect2(from, Vector2.ZERO).expand(goal if goal.x >= 0 else from).grow(700.0 if goal.x < 0 else 350.0)
	var x0 := maxi(int(win.position.x / sp), 1)
	var z0 := maxi(int(win.position.y / sp), 1)
	var x1 := mini(int(win.end.x / sp), nx - 2)
	var z1 := mini(int(win.end.y / sp), t.nz - 2)
	var g := {}
	var came := {}
	_heap._hk.clear()
	_heap._hv.clear()
	g[s] = 0.0
	_heap._push(0.0, s)
	var found := -1
	var hg := t.hgt
	var la := local(a)
	var lb := local(b)
	while _heap._hk.size() > 0:
		var i := _heap._pop()
		var gi_cost: float = g[i]
		if i == gi or (gi < 0 and hg[i] < sea):
			found = i
			break
		var ix := i % nx
		var iz := i / nx
		for o: Vector2i in RoadGen.NB.slice(0, 8):
			var jx := ix + o.x
			var jz := iz + o.y
			if jx < x0 or jz < z0 or jx > x1 or jz > z1:
				continue
			var j := jz * nx + jx
			if blocked[j] == 1 and j != gi:
				continue
			if side != 0.0:
				var q := Vector2(jx, jz) * sp
				var dl := q.distance_to(Geometry2D.get_closest_point_to_segment(q, la, lb))
				if dl > 15.0 and signf((lb - la).cross(q - la)) == side:
					continue
			var l := sp * Vector2(o).length()
			var c := l + maxf(hg[j] - hg[i], 0.0) * UPHILL
			var ng := gi_cost + c
			if ng < float(g.get(j, 1e30)):
				g[j] = ng
				came[j] = i
				var hrs := 0.0 if gi < 0 else Vector2(jx, jz).distance_to(Vector2(gi % nx, gi / nx)) * sp
				_heap._push(ng + hrs, j)
	var out := PackedInt32Array()
	if found < 0:
		return out
	var k := found
	while k != s:
		out.append(k)
		k = came[k]
	out.append(s)
	out.reverse()
	return out


## Cut each river's bed: level across, a shallow dish under the water, banks easing back over 5 m. Where the
## water runs lower than the ground (a branch cutting through a rise) this digs the bed down: water is never lifted.
## Only ever lowers the ground (so a second pass after the roads re-opens the fords).
func _carve_rivers() -> void:
	var sp := TerrainGen.SPACING
	var hg := t.hgt
	var tgt := {}   # cell → lowest target height
	for r in rivers:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var hws: PackedFloat32Array = r["hw"]
		for k in pts.size():
			var q := local(pts[k])
			var hw := hws[k]
			var depth := float(r["depth"])
			var bank := float(r["bank"])
			if r.has("parent"):   # (a branch cut deep through a rise: its banks ease back further, a dell not a slot)
				bank += maxf(t.h(q.x, q.y) - ys[k] - 0.8, 0.0) * 1.5
			var reach := hw + bank
			var rc := int(ceilf(reach / sp))
			var c := Vector2i(int(q.x / sp), int(q.y / sp))
			for dz in range(-rc, rc + 1):
				for dx in range(-rc, rc + 1):
					var x := c.x + dx
					var z := c.y + dz
					if x < 0 or z < 0 or x >= t.nx or z >= t.nz:
						continue
					var d := Vector2(x * sp, z * sp).distance_to(q)
					if d > reach:
						continue
					var bed := ys[k] - depth * (1.0 - pow(minf(d / hw, 1.0), 2.0 if depth < 1.0 else 6.0))
					var i := z * t.nx + x
					var want: float
					if d <= hw:
						want = bed
					else:
						want = lerpf(ys[k] + 0.05, hg[i], smoothstep(0.0, 1.0, (d - hw) / bank))
					if want < float(tgt.get(i, 1e9)):
						tgt[i] = want
	for i in tgt:
		if float(tgt[i]) < hg[i]:
			hg[i] = tgt[i]
	t.hgt = hg


## Roads over the deep river run level from bank top to bank top (the bridge's line) instead of dipping
## toward the water: otherwise carving the road would cut the banks down below the river.
func _level_deep_crossings() -> void:
	for r in rivers:
		if String(r["kind"]) != "deep":
			continue
		var rp: PackedVector2Array = r["pts"]
		var reach := float(r["bank"]) + 4.0
		for road in trunk.roads:
			var pts: PackedVector2Array = road["pts"]
			var ys: PackedFloat32Array = road["y"]
			var st: PackedByteArray = road["stair"]
			var n := pts.size()
			var k := 0
			while k < n:
				var near := false
				var p := hub(pts[k])
				for j in range(0, rp.size(), 2):
					if p.distance_to(rp[j]) < float(r["hw"][j]) + reach:
						near = true
						break
				if not near:
					k += 1
					continue
				var k0 := k
				while k < n:
					var q := hub(pts[k])
					var wet := false
					for j in range(0, rp.size(), 2):
						if q.distance_to(rp[j]) < float(r["hw"][j]) + reach:
							wet = true
							break
					if not wet:
						break
					k += 1
				var a := maxi(k0 - 3, 0)
				var b := mini(k + 2, n - 1)
				var ya := t.h(pts[a].x, pts[a].y)
				var yb := t.h(pts[b].x, pts[b].y)
				for i in range(maxi(a - 10, 0), mini(b + 11, n)):
					var f := clampf(float(i - a) / maxf(b - a, 1), 0.0, 1.0)
					var line := lerpf(ya, yb, f)
					var w := 1.0 if i >= a and i <= b else 1.0 - float(mini(absi(i - a), absi(i - b))) / 10.0
					ys[i] = lerpf(ys[i], line, w)
					if i >= a and i <= b:
						st[i] = 0
			road["y"] = ys
			road["stair"] = st


## The last word on the water: each river drops to just under its lowest bank (it never stands above the
## ground beside it, where roads and house pads lowered it), never rising downstream (_levels); a branch then
## starts no higher than its (already settled) parent at the fork and ends flush with it at the mouth. Where a
## branch opens a parent's bank (and its own, at both ends) the bank is not counted. The beds are recut.
func _settle_rivers() -> void:
	var holes: Array = []   # per river: [hub centre, radius] where a branch opens the banks
	for r in rivers:
		holes.append([])
	for i in rivers.size():
		var r: Dictionary = rivers[i]
		if not r.has("parent"):
			continue
		var p := int(r["parent"])
		var bp: PackedVector2Array = r["pts"]
		for e in [[0, int(r["from_k"])], [bp.size() - 1, int(r["to_k"])]]:
			if int(e[1]) < 0:
				continue
			var rad := float(rivers[p]["hw"][int(e[1])]) + float(r["hw"][int(e[0])]) + float(r["bank"]) + 2.0
			holes[i].append([bp[int(e[0])], rad])
			holes[p].append([bp[int(e[0])], rad])
	for i in rivers.size():
		var r: Dictionary = rivers[i]
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var hws: PackedFloat32Array = r["hw"]
		var cap := PackedFloat32Array(ys)
		for k in pts.size():
			if (holes[i] as Array).any(func(h): return pts[k].distance_to(h[0]) < float(h[1])):
				continue
			var q := local(pts[k])
			var tg := (local(pts[mini(k + 1, pts.size() - 1)]) - local(pts[maxi(k - 1, 0)])).normalized()
			var nrm := Vector2(-tg.y, tg.x)
			var bank := INF
			for sg in [-1.0, 1.0]:
				for dd in [hws[k] + 0.8, hws[k] + 1.6]:
					var b: Vector2 = q + nrm * float(sg) * float(dd)
					bank = minf(bank, t.h(b.x, b.y))
			cap[k] = minf(ys[k], bank - 0.15)
		var top := INF
		var bottom := SEA_Y
		if r.has("parent"):
			var pys: PackedFloat32Array = rivers[int(r["parent"])]["y"]
			top = pys[int(r["from_k"])]
			if int(r["to_k"]) >= 0:
				bottom = pys[int(r["to_k"])]
		r["y"] = _levels(cap, top, bottom, int(r.get("ease", 0)))
	_carve_rivers()


## Where roads meet the rivers: a ford through a shallow one (stepping stones, gravel), a stone bridge over the
## deep one and a plank footbridge (_footbridge) over a brook (narrow, but in a cutting), each from bank to bank
## (deck ends on the ground just past each bank; PrologueData walks heroes on it).
func _fords() -> void:
	fords.clear()
	bridges.clear()
	var all_roads: Array = trunk.roads.duplicate()
	for vg in vgens:
		all_roads.append_array((vg as VillageGen).roads.roads)
	if ways != null:
		all_roads.append_array(ways.roads)
	for r in rivers:
		var rp: PackedVector2Array = r["pts"]
		var deep := String(r["kind"]) == "deep"
		var brook := String(r["kind"]) == "brook"
		for road in all_roads:
			if String(road["kind"]) == "square":
				continue
			var pts: PackedVector2Array = road["pts"]
			var run_start := -1
			for k in pts.size() + 1:
				var wet := false
				var rj := 0
				if k < pts.size():
					var p := hub(pts[k])
					for j in range(0, rp.size(), 2):
						if p.distance_to(rp[j]) < maxf(float(r["hw"][j]), 2.2) + (float(r["bank"]) if deep else (1.0 if brook else 0.0)):   # (2.2: every 2nd point is 4 m apart)
							wet = true
							rj = j
							break
				if wet and run_start < 0:
					run_start = k
				elif not wet and run_start >= 0:
					var k0 := maxi(run_start - 2, 0)
					var k1 := mini(k + 1, pts.size() - 1)
					var mid := (run_start + k - 1) / 2
					var dir := (pts[k1] - pts[k0]).normalized()
					if deep:
						var a := pts[k0]
						var b := pts[k1]
						bridges.append({"a": hub(a), "b": hub(b), "hw": float(road["hw"]) + 0.7,
							"y0": t.h(a.x, a.y), "y1": t.h(b.x, b.y), "kind": road["kind"]})
					elif brook:
						bridges.append(_footbridge(r, hub(pts[mid]), dir, road))
					else:
						var j := 0
						var bd := INF
						for jj in range(0, rp.size(), 2):
							var dd := hub(pts[mid]).distance_to(rp[jj])
							if dd < bd:
								bd = dd
								j = jj
						fords.append({"at": hub(pts[mid]), "dir": dir, "y": r["y"][j], "hw": r["hw"][j]})
					run_start = -1


# ------------------------------------------------------------------ ground and trees (baked for the game)

var control := PackedInt32Array()   # per cell: Terrain3D control bits (base << 27 | overlay << 22 | blend << 14)
var cover := PackedByteArray()      # per cell, 2 bytes: grassiness, path edge (WorldTerrain's _cover/_edge)
var trees: Array = []               # [name, hub Vector3, yaw, scale, biome]
var _woods: FastNoiseLite
var _n: FastNoiseLite
var _yard := PackedFloat32Array()
var _wet := PackedByteArray()       # 0 dry, 1 shallow river, 2 deep river
var _bw: Array = []                 # coarse biome weights: [Dictionary] per 8 m block


## Ground textures (biome-coloured, as SettlementGround._control) and grass cover for every cell.
func ground() -> void:
	var t0 := Time.get_ticks_msec()
	_woods = FastNoiseLite.new()
	_woods.seed = rseed + 404
	_woods.frequency = 0.007
	_woods.fractal_octaves = 3
	_n = FastNoiseLite.new()
	_n.seed = rseed + 405
	_n.frequency = 0.09
	_n.fractal_octaves = 2
	_yards()
	_wet_mask()
	_garden_mask()
	var nx := t.nx
	var sp := TerrainGen.SPACING
	control.resize(nx * t.nz)
	cover.resize(nx * t.nz * 2)
	var squares: Array = []
	var slots: Array = []   # per village: its paving's texture slot, or -1 (dirt)
	var pslots := VillageThemes.path_slots()
	for k in vgens.size():
		squares.append((vgens[k] as VillageGen).centre)
		slots.append(int(pslots.get(String(VILLAGES[k]["city"]), -1)))
	for iz in t.nz:
		for ix in nx:
			var i := iz * nx + ix
			var x := ix * sp
			var z := iz * sp
			var b := _biome_cell(ix, iz)
			var grass := PrologueData.tex_id(b, "grass")
			var dirt := PrologueData.tex_id(b, "dirt")
			var moss := PrologueData.tex_id(b, "moss")
			var forest := PrologueData.tex_id(b, "forest")
			var base := grass
			var overlay := grass
			var blend := 0.0
			var h := t.hgt[i]
			var sl := t.slope[i]
			if sl > 0.35:
				overlay = PrologueData.BASE_ROCK
				blend = clampf((sl - 0.35) / 0.45, 0.0, 1.0)
			var mp := _n.get_noise_2d(x * 0.35, z * 0.35)
			if mp > 0.18 and blend < 0.01:
				overlay = moss
				blend = clampf((mp - 0.18) * 2.5, 0.0, 0.7)
			var wd := woods_at(x, z)
			if wd > 0.0 and overlay != PrologueData.BASE_ROCK:
				overlay = forest
				blend = clampf(wd * 1.6, 0.0, 0.85)
			# The coast: sand down to the water
			if h < 1.4 and _wet[i] == 0:
				var sb := 1.0 - smoothstep(0.4, 1.4, h + _n.get_noise_2d(x, z) * 0.3)
				if sb > 0.98:
					base = PrologueData.BASE_SAND
					overlay = PrologueData.BASE_SAND if overlay == PrologueData.BASE_ROCK else grass
					blend = 0.0 if overlay == grass else blend
				elif sb > blend:
					overlay = PrologueData.BASE_SAND
					blend = sb
			# River beds: gravel and stones under a shallow river, bare rock in the deep one
			if _wet[i] > 0:
				base = dirt
				overlay = PrologueData.BASE_ROCK if _wet[i] == 2 else PrologueData.BASE_COBBLE
				blend = 0.85 if _wet[i] == 2 else 0.55
			elif t.flow[i] > 900.0 and sl < 0.5:
				overlay = dirt
				blend = 0.75
			# Gardens: dug soil inside the fence
			if _garden[i] == 1:
				overlay = dirt
				blend = clampf(0.85 + _n.get_noise_2d(x * 2.0, z * 2.0) * 0.3, 0.0, 1.0)
			# Yards: trodden, patchy dirt round each house
			var yd := _yard[i] + _n.get_noise_2d(x, z) * 1.2
			if yd < 2.6:
				var bb := (1.0 - smoothstep(0.5, 2.6, yd)) * clampf(0.75 + _n.get_noise_2d(x * 2.1, z * 2.1) * 0.6, 0.0, 1.0)
				if bb > blend or (overlay != PrologueData.BASE_ROCK and bb > 0.05):
					overlay = dirt
					blend = bb
			# Squares: cobbles with dirt between; tracks: packed dirt fading into grass
			var sq := 1e9
			for c in squares:
				sq = minf(sq, Vector2(x, z).distance_to(c) - VillageGen.SQUARE)
			sq += _n.get_noise_2d(x, z) * 0.8
			var pd := 50.0
			if sq < 0.0:
				base = dirt
				overlay = PrologueData.BASE_COBBLE
				blend = smoothstep(0.0, 3.0, -sq) * clampf(-0.15 + _n.get_noise_2d(x * 1.3, z * 1.3) * 0.9, 0.0, 0.45)   # (trodden earth, old stones showing)
			else:
				pd = minf(edge[i], 50.0)
				var dd := pd + _n.get_noise_2d(x, z) * 1.1
				if dd < 4.0 and _wet[i] == 0:
					var patch := _n.get_noise_2d(x * 2.3 + 91.0, z * 2.3)
					var bb := 1.0 - smoothstep(-0.6, 2.4, dd)
					bb *= clampf(0.85 + patch * 0.5, 0.0, 1.0)
					if dd < -0.4:
						bb = 1.0 - 0.45 * smoothstep(0.55, 0.8, patch)   # (now and then a grass island)
					if overlay != dirt:
						if bb > blend or overlay == moss or overlay == grass or overlay == forest:
							overlay = dirt
							base = grass
							blend = bb
					else:
						blend = maxf(blend, bb)
			# Themed paving (VillageThemes path): the village's own streets and square, crisp-edged,
			# turning back to dirt tracks at the village's edge
			var vk := -1
			var vd := 1e9
			for k in squares.size():
				var dv := Vector2(x, z).distance_to(squares[k])
				if dv < vd:
					vd = dv
					vk = k
			if vk >= 0 and slots[vk] >= 0 and vd < VillageGen.R + 30.0 and _wet[i] == 0:
				var fade := 1.0 - smoothstep(VillageGen.R - 10.0, VillageGen.R + 20.0, vd + _n.get_noise_2d(x * 0.5, z * 0.5) * 14.0)
				var ve := (vgens[vk] as VillageGen).roads.edge_d[i] + _n.get_noise_2d(x * 3.1, z * 3.1) * 0.3
				var pave := (1.0 - smoothstep(-0.5, 0.35, ve)) * fade
				if sq < 0.0:
					pave = maxf(pave, smoothstep(0.0, 1.2, -sq))
				if pave > 0.02:
					base = dirt
					overlay = slots[vk]
					blend = pave
			blend = clampf(blend, 0.0, 1.0)
			if base == overlay and base != grass:
				base = grass
				blend = 1.0
			control[i] = (base << 27) | (overlay << 22) | (int(blend * 255.0) << 14)
			# Grass cover (GroundCover) and the ragged fringe along tracks
			var wb := 1.0 - blend
			var gw := (wb if base == grass else 0.0) + (blend if overlay == grass else 0.0)
			gw += 0.85 * ((wb if base == moss else 0.0) + (blend if overlay == moss else 0.0))
			gw += 0.3 * ((wb if base == forest else 0.0) + (blend if overlay == forest else 0.0))
			var eg := 0.0
			if pd < 5.0:
				var pe := pd + _n.get_noise_2d(x * 1.7, z * 1.7) * 1.1
				gw *= smoothstep(-1.4, -0.2, pe)
				eg = smoothstep(-1.2, 0.2, pe) * (1.0 - smoothstep(1.6, 4.0, pe))
			if _wet[i] > 0:
				gw = 0.0
			cover[i * 2] = int(clampf(gw, 0.0, 1.0) * 255.0)
			cover[i * 2 + 1] = int(clampf(eg, 0.0, 1.0) * 255.0)
	timings["ground"] = Time.get_ticks_msec() - t0


## 0 outside the woods, rising to ~0.6 deep in them (local metres). None in the villages or at the lookouts.
func woods_at(x: float, z: float) -> float:
	var w := _woods.get_noise_2d(x, z) - 0.02
	var p := hub(Vector2(x, z))
	var dv := INF
	for s in sites:
		dv = minf(dv, p.distance_to(s) - VillageGen.R)
	for lk in lookouts:
		dv = minf(dv, p.distance_to(lk["at"]) - 12.0)
	return w * smoothstep(5.0, 40.0, dv)


## The leading biome at a cell, with a noise dither so borders are ragged, not lines.
func _biome_cell(ix: int, iz: int) -> String:
	var bx := ix / 4
	var bz := iz / 4
	var bw := t.nx / 4 + 1
	if _bw.is_empty():
		_bw.resize(bw * (t.nz / 4 + 1))
	var k := bz * bw + bx
	if _bw[k] == null:
		_bw[k] = biome_weights(hub(Vector2(bx * 4 + 2, bz * 4 + 2) * TerrainGen.SPACING))
	var w: Dictionary = _bw[k]
	var dn := _n.get_noise_2d(ix * 1.7, iz * 1.7) * 0.18
	var best := "hills"
	var bv := -INF
	var j := 0
	for b in w:
		var v := float(w[b]) + (dn if j % 2 == 0 else -dn)
		j += 1
		if v > bv:
			bv = v
			best = b
	return best


## Metres outside the nearest building (villages and huts), per cell.
## Per cell: 1 inside a garden, 2 within reach of a decoration (no trees there).
var _garden := PackedByteArray()


func _garden_mask() -> void:
	_garden.resize(t.nx * t.nz)
	_garden.fill(0)
	var sp := TerrainGen.SPACING
	for vg in vgens:
		for g in (vg as VillageGen).gardens:
			var at: Vector2 = g["at"]
			var ax: Vector2 = g["ax"]
			var az: Vector2 = g["az"]
			var reach := Vector2(float(g["w"]), float(g["d"])).length() * 0.5 + 2.0
			for iz in range(maxi(int((at.y - reach) / sp), 0), mini(int((at.y + reach) / sp) + 1, t.nz)):
				for ix in range(maxi(int((at.x - reach) / sp), 0), mini(int((at.x + reach) / sp) + 1, t.nx)):
					var rel := Vector2(ix, iz) * sp - at
					var inside := absf(rel.dot(ax)) < float(g["w"]) * 0.5 + 0.6 and absf(rel.dot(az)) < float(g["d"]) * 0.5 + 0.6
					if inside:
						_garden[iz * t.nx + ix] = 1
					elif absf(rel.dot(ax)) < float(g["w"]) * 0.5 + 4.0 and absf(rel.dot(az)) < float(g["d"]) * 0.5 + 4.0:
						_garden[iz * t.nx + ix] = maxi(_garden[iz * t.nx + ix], 2)
		for e in (vg as VillageGen).decor:
			var q: Vector2 = e[1]
			var r := float(VillageThemes.DECOR.get(e[0], [0.6])[0]) + 2.5
			for iz in range(maxi(int((q.y - r) / sp), 0), mini(int((q.y + r) / sp) + 1, t.nz)):
				for ix in range(maxi(int((q.x - r) / sp), 0), mini(int((q.x + r) / sp) + 1, t.nx)):
					if _garden[iz * t.nx + ix] == 0 and (Vector2(ix, iz) * sp).distance_to(q) < r:
						_garden[iz * t.nx + ix] = 2


func _yards() -> void:
	var sp := TerrainGen.SPACING
	_yard.resize(t.nx * t.nz)
	_yard.fill(1e6)
	var all: Array = []
	for vg in vgens:
		all.append_array((vg as VillageGen).buildings)
	for b in huts:
		var e: Dictionary = (b as Dictionary).duplicate()
		e["at"] = local(e["at"])
		all.append(e)
	for b in all:
		var at: Vector2 = b["at"]
		var ax: Vector2 = b.get("ax", Vector2.RIGHT)
		var az: Vector2 = b.get("az", Vector2.DOWN)
		var reach := maxf(float(b["w"]), float(b["d"])) + 8.0
		for z in range(maxi(int((at.y - reach) / sp), 0), mini(int((at.y + reach) / sp) + 1, t.nz)):
			for x in range(maxi(int((at.x - reach) / sp), 0), mini(int((at.x + reach) / sp) + 1, t.nx)):
				var rel := Vector2(x * sp, z * sp) - at
				var ex := maxf(absf(rel.dot(ax)) - float(b["w"]) * 0.5, 0.0)
				var ez := maxf(absf(rel.dot(az)) - float(b["d"]) * 0.5, 0.0)
				var i := z * t.nx + x
				_yard[i] = minf(_yard[i], Vector2(ex, ez).length())


func _wet_mask() -> void:
	var sp := TerrainGen.SPACING
	_wet.resize(t.nx * t.nz)
	for r in rivers:
		var pts: PackedVector2Array = r["pts"]
		var v := 2 if String(r["kind"]) == "deep" else 1
		for k in pts.size():
			var c := local(pts[k]) / sp
			var rr := int(ceilf(float(r["hw"][k]) / sp))
			for dz in range(-rr, rr + 1):
				for dx in range(-rr, rr + 1):
					if Vector2(dx, dz).length() * sp > float(r["hw"][k]):
						continue
					var x := int(c.x) + dx
					var z := int(c.y) + dz
					if x >= 0 and z >= 0 and x < t.nx and z < t.nz:
						_wet[z * t.nx + x] = v


## Trees, as SettlementGround plants them, over the whole island: woods by noise, a few between the houses,
## lone trees in the open; species from each spot's biome (pines and dead trees on the mountains). Never
## on a road, a yard, a river, a cliff, the beach, a square or a lookout's view.
const MOUNTAIN_TREES := [["pine", 0.5, 3], ["parasol", 0.2, 2], ["crook", 0.15, 2], ["dead", 0.15, 3]]


func plant() -> void:
	var t0 := Time.get_ticks_msec()
	var trng := RandomNumberGenerator.new()
	trng.seed = rseed + 406
	trees.clear()
	var size := t.size_m()
	var step := 6.0
	var y := step * 0.5
	while y < size.y:
		var x := step * 0.5
		while x < size.x:
			var p := Vector2(x, y) + Vector2(trng.randf_range(-0.45, 0.45), trng.randf_range(-0.45, 0.45)) * step
			x += step
			if p.x < 6 or p.y < 6 or p.x > size.x - 6 or p.y > size.y - 6:
				continue
			var hp := hub(p)
			var wd := woods_at(p.x, p.y)
			var dv := INF
			for s in sites:
				dv = minf(dv, hp.distance_to(s))
			var chance := 0.03
			if wd > 0.0:
				chance = clampf(0.4 + wd * 1.7, 0.0, 0.9)
			elif dv < VillageGen.R:
				chance = 0.08
			if trng.randf() > chance:
				continue
			var i := t.idx(p.x, p.y)
			var hh := t.h(p.x, p.y)
			if t.slope[i] > 0.6 or t.flow[i] > 900.0 or hh < SEA_Y + 1.6 or edge[i] < 2.4:
				continue
			var crown := 6.5 if (wd <= 0.0 and dv < VillageGen.R + 20.0) else 4.0
			if _yard[i] < crown or dv < VillageGen.SQUARE + 4.0 or _garden[i] > 0:
				continue
			var b := _biome_cell(int(p.x / TerrainGen.SPACING), int(p.y / TerrainGen.SPACING))
			var species: Array = MOUNTAIN_TREES if b == "highland" else SettlementGround.BIOME_TREES.get(b, SettlementGround.BIOME_TREES["hills"])
			var total := 0.0
			for e in species:
				total += float(e[1])
			var pick := trng.randf() * total
			var sp_e: Array = species[0]
			for e in species:
				pick -= float(e[1])
				if pick <= 0.0:
					sp_e = e
					break
			var nm := "tree/%s_%d" % [sp_e[0], trng.randi_range(1, int(sp_e[2]))]
			var k := trng.randf_range(0.8, 1.1) * (1.1 if wd > 0.2 else 1.0)
			if not String(sp_e[0]) in SettlementGround.FANTASY:
				k = trng.randf_range(0.85, 1.15)
			trees.append([nm, Vector3(hp.x, hh - 0.15, hp.y), trng.randf() * TAU, k, b])
		y += step
	timings["trees"] = Time.get_ticks_msec() - t0


# ------------------------------------------------------------------ export

## Everything the game needs, hub-local (heights separately: t.hgt, local grid at `origin`).
func layout() -> Dictionary:
	var villages: Array = []
	for k in sites.size():
		var vg: VillageGen = vgens[k]
		var bl: Array = []
		for b in vg.buildings:
			var e: Dictionary = (b as Dictionary).duplicate()
			e["at"] = hub(e["at"])
			e.erase("ax")
			e.erase("az")
			bl.append(e)
		var v: Dictionary = (VILLAGES[k] as Dictionary).duplicate()
		var dl: Array = []   # [piece, hub Vector2, yaw, ground y]
		for e in vg.decor:
			var q: Vector2 = e[1]
			dl.append([e[0], hub(q), e[2], t.h(q.x, q.y)])
		v["decor"] = dl
		v["gardens"] = vg.gardens.map(func(g): return {"kind": g["kind"], "at": hub(g["at"]), "yaw": g["yaw"], "w": g["w"], "d": g["d"]})
		v["centre"] = hub(vg.centre)
		v["y"] = t.h(vg.centre.x, vg.centre.y)
		v["buildings"] = bl
		villages.append(v)
	var roads: Array = []
	for rg in [trunk] + vgens.map(func(vg): return (vg as VillageGen).roads) + ([ways] if ways != null else []):
		for r in (rg as RoadGen).roads:
			var pts := PackedVector2Array()
			for q in (r["pts"] as PackedVector2Array):
				pts.append(hub(q))
			var e := {"kind": r["kind"], "hw": r["hw"], "pts": pts, "y": r["y"], "stair": r["stair"]}
			if r.has("area"):
				e["area"] = r["area"]
			roads.append(e)
	var hl: Array = []
	for b in huts:
		var e: Dictionary = (b as Dictionary).duplicate()
		e.erase("ax")
		e.erase("az")
		hl.append(e)
	var sq: Vector2 = villages[0]["centre"]
	return {"version": 1, "seed": rseed, "origin": origin, "spacing": TerrainGen.SPACING, "nx": t.nx, "nz": t.nz,
		"villages": villages, "roads": roads, "huts": hl, "lookouts": lookouts, "mountains": mountains,
		"legs": legs, "foot": FOOT, "rivers": rivers, "fords": fords, "bridges": bridges, "trees": trees, "spawn": Vector3(sq.x + 4.0, t.h(local(sq).x + 4.0, local(sq).y + 6.0), sq.y + 6.0)}
