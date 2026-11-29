class_name VillageGen
extends RefCounted
## Stages 2-4 + 6 (docs/PROCGEN.md) on a TerrainGen: the road network (main road in from the valley,
## a climb up to the watchtower on the castle site, lanes branching off), the square, house plots
## along the roads, and fitting each building to the slope (cut the uphill side, stone base on the
## downhill side, steps down from the door). The village follows the hill: nothing is flattened
## except the square and the road beds.

const R := 85.0          # village radius (m)
const SQUARE := 10.0

var t: TerrainGen
var roads: RoadGen
var rng := RandomNumberGenerator.new()
var centre := Vector2()
## Big maps (PrologueGen) set these before generate(): the centre, the watchtower site (x = -1: no
## tower) and the points where roads from the other villages arrive (the main roads run in from them
## instead of from the map's rim).
var preset_centre := Vector2(-1, -1)
var tower_site := Vector2(-2, -2)
var entries: Array = []
var city := ""              # the settlement style (Palettes.CITY): its VillageThemes theme picks the materials
var buildings: Array = []   # BuildingGen spec + "at" (Vector2), "yaw", "floor_y"
var decor: Array = []       # [piece, at (Vector2), yaw]: VillageDecor
var gardens: Array = []     # {kind, at, yaw, w, d, ax, az}: VillageDecor
var timings := {}
var rejects := {}   # why plots failed (tuning aid)


func _init(terrain: TerrainGen, seed_: int) -> void:
	t = terrain
	rng.seed = seed_
	roads = RoadGen.new(terrain)


func generate() -> void:
	var t0 := Time.get_ticks_msec()
	centre = preset_centre if preset_centre.x >= 0 else t.village
	var tower := tower_site if tower_site.x > -2.0 else t.castle
	var sp := TerrainGen.SPACING
	var full := Rect2i(1, 1, t.nx - 2, t.nz - 2)
	var c := roads.cell(centre)
	var rc := int((R + 40.0) / sp)
	var near := Rect2i(c - Vector2i(rc, rc), Vector2i(rc * 2, rc * 2)).intersection(full)
	var mw := t.size_m()
	if entries.is_empty():
		# Main road: in from the lowest point of the map's rim (the valley), at least 150 m away
		var entry := Vector2(-1, -1)
		var low := 1e9
		for k in 48:
			var a := TAU * k / 48.0
			var q := mw * 0.5 + Vector2(cos(a), sin(a)) * mw * 0.47
			q = q.clamp(Vector2(8, 8), mw - Vector2(8, 8))
			if q.distance_to(centre) > 150.0 and t.h(q.x, q.y) < low:
				low = t.h(q.x, q.y)
				entry = q
		roads.add(roads.find(roads.cell(entry), c, false, full), 2.6, "main")
	else:
		# Main roads in from where the roads from the other villages arrive (just outside the village)
		for e: Vector2 in entries:
			roads.add(roads.find(roads.cell(e), c, roads.roads.size() > 0, _window(e, centre, 120.0)), 2.6, "main")
	# The watchtower on the castle site, and the climb up to its door
	if tower.x >= 0 and tower.distance_to(centre) > 40.0:
		var dir := (centre - tower).normalized()
		var spec := {"kind": "tower", "w": 7.5, "d": 7.5, "floors": 3, "wall": String(VillageThemes.of(city).get("tower", "stone")), "wall_tone": 1,
			"roof_ramp": "roof", "roof_tone": 1, "pitch": 1.2, "corner": "round"}
		if _try(spec, tower, dir, true):
			var door := tower + dir * 6.5
			roads.add(roads.find(roads.cell(door), c, true, _window(door, centre, 120.0)), 1.9, "climb")
	# Lanes branching off towards the edges of the village
	var a0 := rng.randf() * TAU
	for k in 5:
		var a := a0 + TAU * k / 5.0 + rng.randf_range(-0.3, 0.3)
		var q := centre + Vector2(cos(a), sin(a)) * rng.randf_range(45.0, 72.0)
		if q.x < 20 or q.y < 20 or q.x > mw.x - 20 or q.y > mw.y - 20:
			continue
		var path := roads.find(roads.cell(q), c, true, near)
		if path.size() > 6:
			roads.add(path, 1.6, "lane")
	roads.add_place(centre, SQUARE)
	timings["roads"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	roads.carve()
	timings["carve"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	buildings.append({"kind": "well", "at": centre, "yaw": rng.randf() * TAU, "w": 2.6, "d": 2.6, "seed": rng.randi(),
		"roof_mat": String(VillageThemes.of(city).get("roofs", [["roof", 1.0]])[0][0])})
	_plots()
	timings["plots"] = Time.get_ticks_msec() - t0
	t0 = Time.get_ticks_msec()
	_fit()
	t._slopes()
	timings["fit"] = Time.get_ticks_msec() - t0


## The inn on the square first, then houses along both sides of every road inside the village.
func _plots() -> void:
	var a0 := rng.randf() * TAU
	for k in 24:
		var dir := Vector2.from_angle(a0 + TAU * k / 24.0)
		var spec := {"kind": "inn", "w": 12.5, "d": 8.5, "floors": 2, "roof": "gable", "corner": "sharp",
			"wall": String(VillageThemes.of(city).get("inn", "plaster")), "wall_tone": 2, "jetty": true, "chimney": true,
			"roof_mat": String(VillageThemes.of(city).get("roofs", [["roof", 1.0]])[0][0]), "roof_tone": 1, "pitch": 1.15}
		if _try(spec, centre + dir * (SQUARE + 2.2 + spec["d"] * 0.5), -dir, false):
			break
	for r in roads.roads:
		if r["kind"] == "square":
			continue
		var pts: PackedVector2Array = r["pts"]
		var hw: float = r["hw"]
		for side in [-1.0, 1.0]:
			var k := rng.randi_range(3, 8)
			while k < pts.size() - 3:
				var p := pts[k]
				var dc := p.distance_to(centre)
				if dc > R or dc < SQUARE + 3.0:
					k += 3
					continue
				var tg := (pts[k + 2] - pts[k - 2]).normalized()
				var nrm: Vector2 = Vector2(-tg.y, tg.x) * float(side)
				var spec := _house_spec()
				var at: Vector2 = p + nrm * (hw + 1.9 + spec["d"] * 0.5) + tg * rng.randf_range(-0.6, 0.6)
				var face: Vector2 = (-nrm).rotated(rng.randf_range(-0.12, 0.12))
				if _try(spec, at, face, false):
					k += int(spec["w"] + rng.randf_range(2.5, 6.0))
				else:
					k += 2


## A house from the village's theme (VillageThemes): its wall and roof materials by weight. Round
## corners only on masonry; thatch is steeper.
func _house_spec() -> Dictionary:
	var th := VillageThemes.of(city)
	var corner := "sharp"
	var cr := rng.randf()
	if cr > 0.85:
		corner = "round"
	elif cr > 0.6:
		corner = "bevel"
	var floors := 2 if rng.randf() < 0.55 else 1
	var wall := ""
	var roof_mat := ""
	if th.is_empty():
		wall = "stone" if (corner == "round" or rng.randf() < 0.15) else "plaster"
		roof_mat = "roof_wood" if rng.randf() < 0.2 else "roof"
	else:
		wall = VillageThemes.pick(th["walls"], rng, "plaster")
		roof_mat = VillageThemes.pick(th["roofs"], rng, "roof")
		if "/" in wall and floors == 1:
			wall = wall.get_slice("/", 0)
		if corner == "round" and not VillageThemes.wall_pair(wall)[0] in BuildingGen.STONY:
			corner = "bevel"
	var pitch := rng.randf_range(0.95, 1.3) + (0.2 if roof_mat == "thatch" else 0.0)
	return {"kind": "house", "w": snappedf(rng.randf_range(7.0, 9.8), 0.1), "d": snappedf(rng.randf_range(5.6, 7.2), 0.1),
		"floors": floors, "roof": "gable" if rng.randf() < 0.6 else "hip", "corner": corner, "wall": wall,
		"wall_tone": rng.randi_range(1, 2), "jetty": floors == 2 and rng.randf() < 0.6,
		"chimney": rng.randf() < 0.6, "roof_mat": roof_mat,
		"roof_tone": rng.randi_range(1, 2), "pitch": pitch, "seed": rng.randi()}


## Accept a building at `at` facing `face` if its padded footprint is clear of roads, streams and the
## other buildings, and the ground under it drops less than 3.4 m (unless forced).
func _try(spec: Dictionary, at: Vector2, face: Vector2, force: bool) -> bool:
	var yaw := atan2(face.x, face.y)
	var ax := Vector2(cos(yaw), -sin(yaw))   # local +X in world x/z (Godot's rotation about Y)
	var az := Vector2(sin(yaw), cos(yaw))    # local +Z = the front
	var w: float = spec["w"]
	var d: float = spec["d"]
	var size := t.size_m()
	if at.x < 25 or at.y < 25 or at.x > size.x - 25 or at.y > size.y - 25:
		return _no("edge")
	for b in buildings:
		if _overlap(at, ax, az, w * 0.5 + 1.6, d * 0.5 + 1.6, b):
			return _no("overlap")
	var hmin := 1e9
	var hmax := -1e9
	var steps_x := int(w + 1.0)
	var steps_z := int(d + 1.0)
	for ix in steps_x + 1:
		for iz in steps_z + 1:
			var lx := -w * 0.5 - 0.5 + ix * (w + 1.0) / steps_x
			var lz := -d * 0.5 - 0.5 + iz * (d + 1.0) / steps_z
			var q := at + ax * lx + az * lz
			if roads.edge_at(q) < 0.5 and not force:
				return _no("road")
			if t.flow[t.idx(q.x, q.y)] > 900.0 and not force:
				return _no("stream")
			var hh := t.h(q.x, q.y)
			hmin = minf(hmin, hh)
			hmax = maxf(hmax, hh)
	if hmax - hmin > 3.4 and not force:
		return _no("steep")
	spec["at"] = at
	spec["yaw"] = yaw
	spec["ax"] = ax
	spec["az"] = az
	buildings.append(spec)
	return true


func _no(why: String) -> bool:
	rejects[why] = int(rejects.get(why, 0)) + 1
	return false


## Oriented-rectangle overlap (separating axes), b grown by nothing (a carries the padding).
static func _overlap(at: Vector2, ax: Vector2, az: Vector2, hx: float, hz: float, b: Dictionary) -> bool:
	var bax: Vector2 = b.get("ax", Vector2.RIGHT)
	var baz: Vector2 = b.get("az", Vector2.DOWN)
	var bhx: float = float(b["w"]) * 0.5 + 0.3
	var bhz: float = float(b["d"]) * 0.5 + 0.3
	var dv: Vector2 = b["at"] - at
	for axis in [ax, az, bax, baz]:
		var ra := hx * absf(ax.dot(axis)) + hz * absf(az.dot(axis))
		var rb := bhx * absf(bax.dot(axis)) + bhz * absf(baz.dot(axis))
		if absf(dv.dot(axis)) > ra + rb:
			return false
	return true


## Fit each building to the slope: the floor sits a little above the average ground (part-way up the
## slope); the terrain is cut down where it rises above the floor (a small terrace on the uphill side);
## the stone base reaches down to the lowest ground; steps go down from the door.
func _fit() -> void:
	var n := t.nx
	var sp := TerrainGen.SPACING
	var hg := t.hgt
	for b in buildings:
		var at: Vector2 = b["at"]
		var ax: Vector2 = b.get("ax", Vector2.RIGHT)
		var az: Vector2 = b.get("az", Vector2.DOWN)
		var w: float = b["w"]
		var d: float = b["d"]
		var hmin := 1e9
		var hmax := -1e9
		var acc := 0.0
		var cnt := 0
		for ix in 5:
			for iz in 5:
				var q: Vector2 = at + ax * (ix / 4.0 - 0.5) * w + az * (iz / 4.0 - 0.5) * d
				var hh := t.h(q.x, q.y)
				hmin = minf(hmin, hh)
				hmax = maxf(hmax, hh)
				acc += hh
				cnt += 1
		var fy := maxf(acc / cnt + 0.25, hmax - 0.6)
		if b["kind"] == "well":
			fy = t.h(at.x, at.y)
		b["floor_y"] = fy
		b["plinth"] = fy - hmin + 0.6
		# Cut the uphill side down to the floor, blending out over 3 m (never into a road bed)
		var reach := maxf(w, d) * 0.75 + 4.0
		var c0 := Vector2i(int((at.x - reach) / sp), int((at.y - reach) / sp))
		var c1 := Vector2i(int((at.x + reach) / sp) + 1, int((at.y + reach) / sp) + 1)
		for z in range(maxi(c0.y, 0), mini(c1.y, t.nz)):
			for x in range(maxi(c0.x, 0), mini(c1.x, n)):
				var i := z * n + x
				if roads.edge_d[i] < 0.3:
					continue
				var rel := Vector2(x * sp, z * sp) - at
				var ex := maxf(absf(rel.dot(ax)) - w * 0.5, 0.0)
				var ez := maxf(absf(rel.dot(az)) - d * 0.5, 0.0)
				var wgt := 1.0 - smoothstep(1.0, 4.0, Vector2(ex, ez).length())
				var target := fy - 0.1
				if wgt > 0.0 and hg[i] > target:
					hg[i] = lerpf(hg[i], target, wgt)
	t.hgt = hg
	# Ground in front of each door, after the cuts: steps down to it
	for b in buildings:
		if b["kind"] == "well":
			continue
		var at: Vector2 = b["at"]
		var az: Vector2 = b["az"]
		var q: Vector2 = at + az * (float(b["d"]) * 0.5 + 1.4)
		b["step_drop"] = maxf(float(b["floor_y"]) - t.h(q.x, q.y), 0.0)


## A search window (cells) round two points, grown by `pad` metres.
func _window(a: Vector2, b: Vector2, pad: float) -> Rect2i:
	var r := Rect2(a, Vector2.ZERO).expand(b).grow(pad)
	var sp := TerrainGen.SPACING
	return Rect2i(int(r.position.x / sp), int(r.position.y / sp), int(r.size.x / sp) + 1, int(r.size.y / sp) + 1) \
		.intersection(Rect2i(1, 1, t.nx - 2, t.nz - 2))


## Validators: overlapping building pairs (want 0).
func overlaps() -> int:
	var bad := 0
	for i in buildings.size():
		for j in range(i + 1, buildings.size()):
			var a: Dictionary = buildings[i]
			if _overlap(a["at"], a.get("ax", Vector2.RIGHT), a.get("az", Vector2.DOWN),
					float(a["w"]) * 0.5, float(a["d"]) * 0.5, buildings[j]):
				bad += 1
	return bad
