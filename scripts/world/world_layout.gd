class_name WorldLayout
extends RefCounted
## Where everything in the open world lies (HubWorld-local metres): the Outpost camp at the origin,
## the Ashen Causeway running south across the lava, then each WorldData zone in turn, then Brannoc's
## farm. Pure data (no scenes), so the realm server shares it to check where heroes may walk.
##
## The country south of the lava is an island. Its "developed" ground (shapes(): roads, places, zones,
## the farm) is flat; the hills between and around them rise with the distance from it, and the coast
## runs COAST_MIN..+COAST_VAR metres out, wobbling with noise. Heroes may walk anywhere on the island
## (walkable()) but not out to sea, nor onto the lava north of the shore (except on the causeway).

const CAUSEWAY_END := 160.0   # where the causeway reaches land
const FARM_GAP := -4.0   # (the farm overlaps the last zone a little: no gap heroes could catch on)

static var _zones: Array = []   # [{spec..., z0, z1, zc}]


static func zones() -> Array:
	if PrologueData.active():
		return []   # (the prologue replaced the generated zones)
	if _zones.is_empty():
		var z := CAUSEWAY_END
		for spec in WorldData.ZONES:
			var e: Dictionary = (spec as Dictionary).duplicate(true)
			e["z0"] = z
			e["z1"] = z + float(spec["length"])
			e["zc"] = z + float(spec["length"]) * 0.5
			_zones.append(e)
			z = float(e["z1"])
	return _zones


## The farm's centre: just past the last zone.
static func farm_c() -> Vector3:
	var end := CAUSEWAY_END
	var zs := zones()
	if not zs.is_empty():
		end = float(zs[-1]["z1"])
	return Vector3(0, 0, end + FarmRegion.FARM_RADIUS + FARM_GAP)


## The zone (spec with z0/z1/zc) a hub-local z falls in, or {}.
static func zone_at_z(z: float) -> Dictionary:
	for e in zones():
		if z >= float(e["z0"]) and z <= float(e["z1"]):
			return e
	return {}


## The road's centre line (x) at a hub-local z: straight on the causeway and the farm, winding through zones.
static func road_x(z: float) -> float:
	var e := zone_at_z(z)
	if e.is_empty():
		return 0.0
	var road: Dictionary = e.get("road", {})
	var f := (z - float(e["z0"])) / float(e["length"])
	var taper := smoothstep(0.0, 0.15, f) * smoothstep(1.0, 0.85, f)   # straight where it meets its neighbours
	return float(road.get("wind", 0.0)) * sin(f * PI * float(road.get("turns", 1.0))) * taper


# ------------------------------------------------------------------ places and roads

const ROAD_WALK := 6.0        # walkable half-width of a road
const DF_CELL := 4.0          # resolution of the distance-to-walkable field (terrain only)

static var _roads: Array = []          # [PackedVector2Array smoothed centre line]
static var _shapes: Array = []         # [{"t": "circle"/"rect"/"seg", ...}] everything walkable
static var _df := PackedFloat32Array()
static var _df_rect := Rect2()
static var _df_w := 0
static var _df_h := 0


## A place's spec with its centre "c" (Vector2, hub-local x/z).
static func place(id: String) -> Dictionary:
	if id == "farm":
		var f := farm_c()
		return {"type": "farm", "c": Vector2(f.x, f.z), "radius": FarmRegion.FARM_RADIUS,
			"entry_s": Vector2(f.x + FarmRegion.FARM_RADIUS - 3.0, f.z + 6.0)}   # roads leave by the east field
	if not WorldData.PLACES.has(id):
		return {}
	var p: Dictionary = (WorldData.PLACES[id] as Dictionary).duplicate(true)
	p["c"] = Vector2(float(p["at"][0]), float(p["at"][1]))
	if p.has("size"):
		var h := float(p["size"][1])
		p["entry_n"] = p["c"] + Vector2(0, -h * 0.5 + 4.0)   # where roads come in (north) and leave (south)
		p["entry_s"] = p["c"] + Vector2(0, h * 0.5 - 4.0)
	return p


static var _qp_cache := {}   # "village|x|z" → Vector2


## A quest point (WorldData.QUESTS / QUEST_SPAWNS: [x, z] metres from the village's centre) as hub-local x/z.
## On the island the centre is the baked village's and the point slides to the nearest clear walkable spot
## (off houses and decorations); otherwise the PLACES entry's centre. Village "" (or unknown): [x, z] as is.
static func quest_point(village: String, off: Variant) -> Vector2:
	var o := Vector2(float(off[0]), float(off[1]))
	if village == "":
		return o
	var key := "%s|%s|%s" % [village, o.x, o.y]
	if _qp_cache.has(key):
		return _qp_cache[key]
	var out := o
	if PrologueData.active():
		for v in PrologueData.layout.get("villages", []):
			if String(v["id"]) == village:
				out = PrologueWorld.clear_spot(v, (v["centre"] as Vector2) + o)
				break
	else:
		var pl := place(village)
		if not pl.is_empty():
			out = (pl["c"] as Vector2) + o
	_qp_cache[key] = out
	return out


## A jungle's walkable trail: north entrance -> each beast's clearing -> south exit (smoothed points).
static func jungle_trail(pl: Dictionary) -> PackedVector2Array:
	var pts: Array = [pl["entry_n"], pl["c"] + Vector2(0, -float(pl["size"][1]) * 0.25)]
	var beasts: Array = pl.get("beasts", [])
	for b in beasts:
		pts.append(pl["c"] + Vector2(float(b["at"][0]), float(b["at"][1])) * Vector2(0.7, 0.4) + Vector2(0, -6))
		pts.append(pl["c"] + Vector2(float(b["at"][0]), float(b["at"][1])))
		pts.append(pl["c"] + Vector2(float(b["at"][0]), float(b["at"][1])) * Vector2(0.5, 1.0) + Vector2(0, 18))
	pts.append(pl["entry_s"])
	return _smooth(pts)


static func _smooth(pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in pts.size() - 1:
		var p0: Vector2 = pts[maxi(i - 1, 0)]
		var p1: Vector2 = pts[i]
		var p2: Vector2 = pts[i + 1]
		var p3: Vector2 = pts[mini(i + 2, pts.size() - 1)]
		var n := maxi(2, int(p1.distance_to(p2) / 4.0))
		for k in n:
			var t := float(k) / n
			var t2 := t * t
			var t3 := t2 * t
			out.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
				+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	out.append(pts[-1])
	return out


## Smoothed road centre lines (Catmull-Rom through each road's waypoints, a point every ~4 m).
static func roads() -> Array:
	if PrologueData.active():
		return []   # (the prologue's roads are its own: PrologueData.layout)
	if _roads.is_empty():
		for r in WorldData.ROADS:
			var a := place(String(r["from"]))
			var b := place(String(r["to"]))
			var pts: Array = [a.get("entry_s", a["c"])]
			for v in r["via"]:
				pts.append(Vector2(float(v[0]), float(v[1])))
			pts.append(b.get("entry_n", b["c"]))
			_roads.append(_smooth(pts))
	return _roads


## The developed ground (flat, height 0): the camp, the causeway, the zones, the farm, the places and
## the roads. North of the lava shore these are the only walkable ground; on the island all land is.
static func shapes() -> Array:
	if _shapes.is_empty():
		_shapes.append({"t": "circle", "c": Vector2.ZERO, "r": HubWorld.WALK_RADIUS})
		_shapes.append({"t": "rect", "r": Rect2(-HubWorld.ROAD_HALF, HubWorld.WALK_RADIUS - 10.0,
			HubWorld.ROAD_HALF * 2.0, CAUSEWAY_END + 18.0 - HubWorld.WALK_RADIUS)})
		if PrologueData.active():
			# The prologue: its villages and roads are the "developed" ground (paths, map, scenery rules);
			# where heroes may walk comes from its terrain (walkable())
			for v in PrologueData.layout.get("villages", []):
				_shapes.append({"t": "circle", "c": v["centre"], "r": VillageGen.R})
			for r in PrologueData.layout.get("roads", []):
				var pts: PackedVector2Array = r["pts"]
				if pts.size() < 2:
					continue
				var i := 0
				while i < pts.size() - 1:
					var j := mini(i + 8, pts.size() - 1)
					_shapes.append({"t": "seg", "a": pts[i], "b": pts[j], "r": float(r["hw"]) + 1.0})
					i = j
			return _shapes
		for r in zone_rects():
			_shapes.append({"t": "rect", "r": r})
		var f := farm_c()
		_shapes.append({"t": "circle", "c": Vector2(f.x, f.z), "r": FarmRegion.FARM_RADIUS})
		for id in WorldData.PLACES:
			var pl := place(id)
			if pl.has("radius"):
				_shapes.append({"t": "circle", "c": pl["c"], "r": float(pl["radius"])})
			elif String(pl["type"]) == "jungle":
				# Only the trail and the beasts' clearings are walkable: the jungle itself is a wall of trees
				var tr := jungle_trail(pl)
				var i := 0
				while i < tr.size() - 1:
					var j := mini(i + 2, tr.size() - 1)
					_shapes.append({"t": "seg", "a": tr[i], "b": tr[j], "r": 5.0})
					i = j
				for bst in pl.get("beasts", []):
					_shapes.append({"t": "circle", "c": pl["c"] + Vector2(float(bst["at"][0]), float(bst["at"][1])), "r": 15.0})
			else:
				var sz := Vector2(float(pl["size"][0]), float(pl["size"][1]))
				_shapes.append({"t": "rect", "r": Rect2(pl["c"] - sz * 0.5, sz)})
		for line in roads():
			var pts: PackedVector2Array = line
			var step := 2   # (every other point: ~8 m capsules)
			var i := 0
			while i < pts.size() - 1:
				var j := mini(i + step, pts.size() - 1)
				_shapes.append({"t": "seg", "a": pts[i], "b": pts[j], "r": ROAD_WALK})
				i = j
	return _shapes


static func _nearest_on(s: Dictionary, p: Vector2) -> Vector2:
	match String(s["t"]):
		"circle":
			var c: Vector2 = s["c"]
			return c + (p - c).limit_length(float(s["r"]))
		"rect":
			var r: Rect2 = s["r"]
			return Vector2(clampf(p.x, r.position.x, r.end.x), clampf(p.y, r.position.y, r.end.y))
		_:
			var a: Vector2 = s["a"]
			var ab: Vector2 = s["b"] - a
			var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
			var q := a + ab * t
			return q + (p - q).limit_length(float(s["r"]))


const BUCKET := 32.0
static var _buckets := {}   # Vector2i -> [shape]: the shapes near each 32 m cell


static func _bucket_shapes(p: Vector2) -> Array:
	if _buckets.is_empty():
		for s in shapes():
			var bb: Rect2
			match String(s["t"]):
				"circle":
					bb = Rect2(s["c"] - Vector2.ONE * float(s["r"]), Vector2.ONE * float(s["r"]) * 2.0)
				"rect":
					bb = s["r"]
				_:
					bb = Rect2(s["a"], Vector2.ZERO).expand(s["b"]).grow(float(s["r"]))
			bb = bb.grow(BUCKET)
			for bx in range(floori(bb.position.x / BUCKET), floori(bb.end.x / BUCKET) + 1):
				for bz in range(floori(bb.position.y / BUCKET), floori(bb.end.y / BUCKET) + 1):
					var k := Vector2i(bx, bz)
					if not _buckets.has(k):
						_buckets[k] = []
					_buckets[k].append(s)
	return _buckets.get(Vector2i(floori(p.x / BUCKET), floori(p.y / BUCKET)), shapes())


# ------------------------------------------------------------------ the island

const COAST_MIN := 62.0       # the coast runs this far out from the developed ground...
const COAST_VAR := 50.0       # ...plus up to this much more (noise: bays and headlands)
const SHORE_WALK := 3.5       # heroes stop this far inland of the waterline (wet sand, ankle-deep surf)
const LAND_Z := 162.0         # south of here is the island (north: lava, only the causeway crosses it)
const SEA_Y := -0.55          # the sea's surface (hub-local)
static var _cn: FastNoiseLite


## Metres inland from the coastline at a hub-local point (negative out at sea).
static func coast_d(x: float, z: float) -> float:
	if PrologueData.active() and z >= PrologueData.rect.position.y:
		return PrologueData.coast_d(x, z)
	if _cn == null:
		_cn = FastNoiseLite.new()
		_cn.seed = 31
		_cn.frequency = 0.007
		_cn.fractal_octaves = 3
	return COAST_MIN + COAST_VAR * (_cn.get_noise_2d(x, z) * 0.5 + 0.5) - walk_dist(x, z)


## Where the island's north shore lies at x: LAND_Z by the zones, wandering up to 14 m south away
## from them (so the coast isn't a ruler-straight line along the lava).
static func land_z(x: float) -> float:
	if _cn == null:
		_cn = FastNoiseLite.new()
		_cn.seed = 31
		_cn.frequency = 0.007
		_cn.fractal_octaves = 3
	return LAND_Z + (_cn.get_noise_2d(x * 2.5, 977.0) * 0.5 + 0.5) * 14.0 * smoothstep(48.0, 80.0, absf(x))


## May a hero stand here? Anywhere on the island's land, and on the developed ground north of it.
static func walkable(x: float, z: float) -> bool:
	if PrologueData.active():   # the prologue's island (dry land, shallow rivers, bridges); no Outpost or causeway
		return PrologueData.walkable(x, z)
	if z >= land_z(x) and coast_d(x, z) >= SHORE_WALK:
		return true
	if walk_dist(x, z) > DF_CELL * 1.5:   # (the field says it's well off the developed ground)
		return false
	var p := Vector2(x, z)
	return _nearest_dev(p).distance_squared_to(p) < 0.0001


## The closest walkable point to p (p itself when it's walkable): back up the beach when it's out at
## sea, back off the lava shore, or onto the developed ground north of the island.
static func nearest_walkable(p: Vector2) -> Vector2:
	if walkable(p.x, p.y):
		return p
	if PrologueData.active():
		var a := PrologueData.nearest_walkable(p)
		return a if a.x < INF and walkable(a.x, a.y) else p
	var q := p
	for i in 4:   # (walk up the coast's gradient to SHORE_WALK inland)
		q.y = maxf(q.y, land_z(q.x))
		var cd := coast_d(q.x, q.y)
		if cd >= SHORE_WALK:
			break
		var g := Vector2(coast_d(q.x + 2.0, q.y) - coast_d(q.x - 2.0, q.y), coast_d(q.x, q.y + 2.0) - coast_d(q.x, q.y - 2.0))
		if g.length() < 0.001:
			break
		q += g.normalized() * (SHORE_WALK - cd + 0.3)
	q.y = maxf(q.y, land_z(q.x))
	var ok := walkable(q.x, q.y)
	if ok and (p.y >= LAND_Z or walk_dist(p.x, p.y) > 30.0):
		return q   # (on the island's shore: the developed ground is far away)
	var best := _nearest_dev(p)
	if ok and q.distance_squared_to(p) < best.distance_squared_to(p):
		return q
	return best


## The closest point of the developed ground.
static func _nearest_dev(p: Vector2) -> Vector2:
	var best := p
	var best_d := INF
	for s in _bucket_shapes(p):
		var q := _nearest_on(s, p)
		var d := q.distance_squared_to(p)
		if d < 0.0001:
			return p
		if d < best_d:
			best_d = d
			best = q
	return best


## The map's extent (hub-local x/z rect around everything, plus hills).
static func bounds(pad := 260.0) -> Rect2:
	var r := Rect2(-HubWorld.WALK_RADIUS, -HubWorld.WALK_RADIUS, HubWorld.WALK_RADIUS * 2.0, HubWorld.WALK_RADIUS * 2.0)
	if PrologueData.active():
		r = r.merge(PrologueData.rect.grow(-pad))
	for s in shapes():
		match String(s["t"]):
			"circle":
				r = r.merge(Rect2(s["c"] - Vector2.ONE * float(s["r"]), Vector2.ONE * float(s["r"]) * 2.0))
			"rect":
				r = r.merge(s["r"])
			_:
				r = r.expand(s["a"]).expand(s["b"])
	return r.grow(pad)


## Distance (m) from a point to the nearest developed ground, from a precomputed field (terrain use).
static func walk_dist(x: float, z: float) -> float:
	if _df.is_empty():
		_build_df()
	var fx := (x - _df_rect.position.x) / DF_CELL
	var fz := (z - _df_rect.position.y) / DF_CELL
	var ix := clampi(int(fx), 0, _df_w - 2)
	var iz := clampi(int(fz), 0, _df_h - 2)
	var tx := clampf(fx - ix, 0.0, 1.0)
	var tz := clampf(fz - iz, 0.0, 1.0)
	var a := lerpf(_df[iz * _df_w + ix], _df[iz * _df_w + ix + 1], tx)
	var b := lerpf(_df[(iz + 1) * _df_w + ix], _df[(iz + 1) * _df_w + ix + 1], tx)
	return lerpf(a, b, tz)


## Rasterise the walkable shapes onto a grid, then a two-pass chamfer distance transform.
static func _build_df() -> void:
	_df_rect = bounds(240.0)   # (out past the coast and the sea floor the terrain models)
	_df_w = int(_df_rect.size.x / DF_CELL) + 2
	_df_h = int(_df_rect.size.y / DF_CELL) + 2
	_df.resize(_df_w * _df_h)
	_df.fill(1e9)
	for s in shapes():
		var bb: Rect2
		match String(s["t"]):
			"circle":
				bb = Rect2(s["c"] - Vector2.ONE * float(s["r"]), Vector2.ONE * float(s["r"]) * 2.0)
			"rect":
				bb = s["r"]
			_:
				bb = Rect2(s["a"], Vector2.ZERO).expand(s["b"]).grow(float(s["r"]))
		var x0 := maxi(0, int((bb.position.x - _df_rect.position.x) / DF_CELL))
		var z0 := maxi(0, int((bb.position.y - _df_rect.position.y) / DF_CELL))
		var x1 := mini(_df_w - 1, int((bb.end.x - _df_rect.position.x) / DF_CELL) + 1)
		var z1 := mini(_df_h - 1, int((bb.end.y - _df_rect.position.y) / DF_CELL) + 1)
		for iz in range(z0, z1 + 1):
			for ix in range(x0, x1 + 1):
				var p := _df_rect.position + Vector2(ix, iz) * DF_CELL
				if _nearest_on(s, p).distance_squared_to(p) < 0.01:
					_df[iz * _df_w + ix] = 0.0
	var d1 := DF_CELL
	var d2 := DF_CELL * 1.4142
	for iz in _df_h:
		for ix in _df_w:
			var i := iz * _df_w + ix
			var v := _df[i]
			if ix > 0:
				v = minf(v, _df[i - 1] + d1)
			if iz > 0:
				v = minf(v, _df[i - _df_w] + d1)
				if ix > 0:
					v = minf(v, _df[i - _df_w - 1] + d2)
				if ix < _df_w - 1:
					v = minf(v, _df[i - _df_w + 1] + d2)
			_df[i] = v
	for iz in range(_df_h - 1, -1, -1):
		for ix in range(_df_w - 1, -1, -1):
			var i := iz * _df_w + ix
			var v := _df[i]
			if ix < _df_w - 1:
				v = minf(v, _df[i + 1] + d1)
			if iz < _df_h - 1:
				v = minf(v, _df[i + _df_w] + d1)
				if ix < _df_w - 1:
					v = minf(v, _df[i + _df_w + 1] + d2)
				if ix > 0:
					v = minf(v, _df[i + _df_w - 1] + d2)
			_df[i] = v


static var _astar: AStarGrid2D


## A walking route over walkable ground from a to b (hub-local x/z points ~4 m apart), or empty.
static func path(a: Vector2, b: Vector2) -> PackedVector2Array:
	if _df.is_empty():
		_build_df()
	if _astar == null:
		_astar = AStarGrid2D.new()
		_astar.region = Rect2i(0, 0, _df_w, _df_h)
		_astar.cell_size = Vector2.ONE * DF_CELL
		_astar.offset = _df_rect.position
		_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		_astar.update()
		for iz in _df_h:
			for ix in _df_w:
				var c := _df_rect.position + Vector2(ix, iz) * DF_CELL
				if not walkable(c.x, c.y):
					_astar.set_point_solid(Vector2i(ix, iz))
	var ca := _cell(nearest_walkable(a))
	var cb := _cell(nearest_walkable(b))
	if _astar.is_point_solid(ca) or _astar.is_point_solid(cb):
		return PackedVector2Array()
	var out := _astar.get_point_path(ca, cb)
	if out.size() > 0:
		out[out.size() - 1] = nearest_walkable(b)
	return out


static func _cell(p: Vector2) -> Vector2i:
	return Vector2i(clampi(roundi((p.x - _df_rect.position.x) / DF_CELL), 0, _df_w - 1),
		clampi(roundi((p.y - _df_rect.position.y) / DF_CELL), 0, _df_h - 1))


## Walkable rectangles of the zones: [Rect2 (x, z), ...]
static func zone_rects() -> Array:
	var out: Array = []
	for e in zones():
		var hw := float(e["half_width"])
		out.append(Rect2(-hw, float(e["z0"]) - 4.0, hw * 2.0, float(e["length"]) + 8.0))
	return out
