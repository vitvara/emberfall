class_name WorkSites
extends RefCounted
## Where villagers WORK, so nobody kneels or harvests on a road (the street is for walking and talking):
##   farm     the village's own fenced gardens (VillageDecor): the worker stands in the gateway margin, facing the rows
##   timber   an open-sided workshop (posts, plank walls, a shingle lean-to roof, a bench with a saw and planks, a log pile)
##   craft    the same shed as a cloth and pottery shop (dye rack with hanging cloth, a table of baskets and pots)
## Sheds stand behind or beside a house, off every road, and are solid. Everything is painted (WorkTex), not flat colour.
## plan() finds the sites and their standing slots; take() hands a slot out; build() makes the sheds and the
## baskets and buckets beside the farm slots.

const W := 5.0           # shed width (m)
const D := 3.4           # shed depth
const SLOTS := [-1.5, 0.0, 1.5]   # standing places along the bench
const KINDS := ["timber", "craft", "timber", "craft"]


## {"farm": [slot], "timber": [slot], "craft": [slot], "sheds": [{at, yaw, kind, y}], "nextf": 0, ...};
## a slot is {"spot": Vector2, "look": Vector2}.
static func plan(v: Dictionary, houses: Array) -> Dictionary:
	var out := {"farm": [], "timber": [], "craft": [], "sheds": []}
	var roads := _village_roads(v)
	out["roads"] = roads
	var c: Vector2 = v["centre"]
	for g in v.get("gardens", []):
		var at: Vector2 = g["at"]
		var f := PrologueWorld._front(g)
		var side := Vector2(f.y, -f.x)
		var w := float(g["w"])
		var d := float(g["d"])
		var edge := at + f * (d * 0.5 - 0.65)
		for off in [0.0, -2.2, 2.2]:
			if absf(float(off)) > w * 0.5 - 1.2:
				continue
			var s: Vector2 = edge + side * float(off)
			out["farm"].append({"spot": s, "look": s - f * 3.0, "garden": at})
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("sheds|" + String(v["id"]))
	var made := 0
	for h in houses:
		if made >= KINDS.size():
			break
		var f := PrologueWorld._front(h)
		var side := Vector2(f.y, -f.x)
		var hw := float(h["w"]) * 0.5
		var hd := float(h["d"]) * 0.5
		var dirs := []
		for gap in [2.2, 4.2]:
			for dd in [[-f, hd], [side, hw], [-side, hw]]:
				dirs.append([dd[0], float(dd[1]) + gap])
		for dr in dirs:
			var dir: Vector2 = dr[0]
			var cen: Vector2 = (h["at"] as Vector2) + dir * (float(dr[1]) + D * 0.5)
			var yaw := atan2(dir.x, dir.y)   # (the open front faces away from the house)
			if cen.distance_to(c) > VillageGen.R:
				continue
			if not _shed_fits(v, out, roads, cen, yaw):
				continue
			var kind: String = KINDS[made]
			var sf := Vector2(sin(yaw), cos(yaw))
			var ss := Vector2(sf.y, -sf.x)
			out["sheds"].append({"at": cen, "yaw": yaw, "kind": kind})
			for sx in SLOTS:
				var s: Vector2 = cen + sf * 1.05 + ss * float(sx)
				out[kind].append({"spot": s, "look": s - sf * 2.0})
			made += 1
			break
	return out


## Next free slot of a kind ("farm", "timber", "craft"), or {} when none is left.
static func take(pl: Dictionary, kind: String) -> Dictionary:
	var list: Array = pl.get(kind, [])
	if list.is_empty():
		if kind == "craft":
			return take(pl, "timber")   # (no craft shed fits: a workshop will do)
		return {}
	return list.pop_front()


static func _village_roads(v: Dictionary) -> Array:
	var c: Vector2 = v["centre"]
	var out: Array = []
	for r in PrologueData.layout.get("roads", []):
		var pts: PackedVector2Array = r["pts"]
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c) < VillageGen.R + 20.0:
				out.append([a, b, float(r["hw"])])
	return out


static func _road_gap(roads: Array, p: Vector2) -> float:
	var best := 1e9
	for r in roads:
		best = minf(best, Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) - float(r[2]))
	return best


static func _shed_fits(v: Dictionary, pl: Dictionary, roads: Array, cen: Vector2, yaw: float) -> bool:
	var f := Vector2(sin(yaw), cos(yaw))
	var s := Vector2(f.y, -f.x)
	var hmin := 1e9
	var hmax := -1e9
	for ix in range(-3, 4):
		for iz in range(-2, 3):
			var p := cen + s * (ix / 3.0) * (W * 0.5 + 0.3) + f * (iz / 2.0) * (D * 0.5 + 0.5)
			if not PrologueWorld._spot_clear(v, p, [], 0.5):
				return false
			if _road_gap(roads, p) < 1.2:
				return false
			for g in v.get("gardens", []):
				if _in_rect(p, g["at"], PrologueWorld._front(g), float(g["w"]) * 0.5 + 1.0, float(g["d"]) * 0.5 + 1.0):
					return false
			for o in pl["sheds"]:
				if p.distance_to(o["at"]) < W * 0.5 + 0.8:
					return false
			var hh := PrologueData.height(p.x, p.y)
			hmin = minf(hmin, hh)
			hmax = maxf(hmax, hh)
	return hmax - hmin < 1.3


static func _in_rect(p: Vector2, c: Vector2, f: Vector2, hw: float, hd: float) -> bool:
	var rel := p - c
	return absf(rel.dot(Vector2(f.y, -f.x))) < hw and absf(rel.dot(f)) < hd


# ------------------------------------------------------------------ the visuals

static func build(node: Node3D, pl: Dictionary, world: HubWorld) -> void:
	var holder := Node3D.new()
	holder.name = "WorkSites"
	node.add_child(holder)
	print("[work] %d sheds, %d garden slots, %d timber / %d craft slots left" % [pl["sheds"].size(), pl["farm"].size(), pl["timber"].size(), pl["craft"].size()])
	var k := 0
	for sh in pl["sheds"]:
		var at: Vector2 = sh["at"]
		var yaw := float(sh["yaw"])
		var f := Vector2(sin(yaw), cos(yaw))
		var ground := 1e9
		for ix in range(-1, 2):
			for iz in range(-1, 2):
				var p := at + Vector2(f.y, -f.x) * ix * W * 0.5 + f * iz * D * 0.5
				ground = minf(ground, PrologueData.height(p.x, p.y))
		var n := Node3D.new()
		n.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, ground, at.y))
		holder.add_child(n)
		_ground(holder, at, yaw, pl["roads"], k)
		_shed(n, String(sh["kind"]), k)
		_shed_blockers(world, n.transform)
		k += 1
	for i in pl["farm"].size():   # (a basket or a bucket by each place in the garden)
		var sl: Dictionary = pl["farm"][i]
		var s: Vector2 = sl["spot"]
		var look: Vector2 = sl["look"]
		var fwd := (look - s).normalized()
		var side := Vector2(-fwd.y, fwd.x)
		var q := s + side * 0.75 + fwd * 0.1
		var y := PrologueData.walk_y(q.x, q.y)
		var it := Node3D.new()
		it.position = Vector3(q.x, y, q.y)
		holder.add_child(it)
		if i % 2 == 0:
			_basket(it, Vector3.ZERO, i)
		else:
			_bucket(it, Vector3.ZERO)


static func _shed_blockers(world: HubWorld, xf: Transform3D) -> void:
	var a: Vector3 = xf * Vector3(-W * 0.5, 0, -D * 0.5)
	var b: Vector3 = xf * Vector3(W * 0.5, 0, -D * 0.5)
	world._block_line(a, b, 0.3)                                      # the back wall
	world._block_line(a, xf * Vector3(-W * 0.5, 0, 0.2), 0.25)         # the side walls
	world._block_line(b, xf * Vector3(W * 0.5, 0, 0.2), 0.25)
	world._block_line(xf * Vector3(-W * 0.5 + 0.7, 0, 0.0), xf * Vector3(W * 0.5 - 0.7, 0, 0.0), 0.4)   # the bench
	for sx in [-W * 0.5, W * 0.5]:
		var p: Vector3 = xf * Vector3(sx, 0, D * 0.5)
		world._block(p.x, p.z, 0.2)


static func _shed(n: Node3D, kind: String, k: int) -> void:
	var plank := WorkTex.mat("planks", 0.9, Color(1, 1, 1))
	var plank_d := WorkTex.mat("planks", 0.9, Color(0.62, 0.55, 0.5))
	var roof := WorkTex.mat("shingle", 0.8, Color(1, 1, 1) if kind == "timber" else Color(0.9, 0.82, 0.78))
	var deck := WorkTex.mat("planks_h", 0.9, Color(0.8, 0.74, 0.66))
	# the deck, sunk below the ground so a slope never leaves a gap
	Models.part(n, Models.box(W + 0.4, 0.45, D + 0.2), deck, Vector3(0, -0.2, 0))
	# the back wall and two half side walls
	Models.part(n, Models.box(W, 2.35, 0.14), plank, Vector3(0, 1.1, -D * 0.5))
	for sx in [-1.0, 1.0]:
		Models.part(n, Models.box(0.12, 1.25, D * 0.55), plank, Vector3(sx * W * 0.5, 0.55, -D * 0.5 + D * 0.275))
	# four posts (the two front ones carry the roof's front edge)
	for px in [-W * 0.5, -W * 0.17, W * 0.17, W * 0.5]:
		Models.part(n, Models.box(0.16, 2.9, 0.16), plank_d, Vector3(px, 1.0, D * 0.5 - 0.05))
	# the roof: a lean-to, high at the front and sloping down to the back
	var slope := atan2(0.55, D + 0.9)
	var rf := Models.part(n, Models.box(W + 0.9, 0.14, D + 1.1), roof, Vector3(0, 2.62, -0.05), Vector3(slope, 0, 0))
	rf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	Models.part(n, Models.box(W + 1.0, 0.1, 0.18), plank_d, Vector3(0, 2.45, D * 0.5 + 0.35))    # the front fascia
	Models.part(n, Models.box(W + 0.5, 0.2, 0.16), roof, Vector3(0, 2.1, -D * 0.5 + 0.05))        # a ridge cap at the back
	if kind == "timber":
		_timber(n, k)
	else:
		_craft(n, k)
	# a lantern under the front edge, lit (a flat glow: lights are for the lamps)
	Models.part(n, Models.box(0.18, 0.26, 0.18), Models.mat(Color(1.0, 0.8, 0.45), 1.6), Vector3(W * 0.5 - 0.4, 2.2, D * 0.5 - 0.1))


static func _timber(n: Node3D, k: int) -> void:
	var top := WorkTex.mat("planks_h", 1.1, Color(1.05, 0.95, 0.85))
	var leg := WorkTex.mat("planks", 1.0, Color(0.6, 0.5, 0.45))
	var steel := Models.mat(Color(0.55, 0.57, 0.6), 0.0, 0.45)
	var bark := WorkTex.mat("bark", 1.2, Color.WHITE)
	var cut := WorkTex.mat("planks_h", 1.2, Color(1.1, 1.0, 0.9))
	# the bench: a thick top on trestle legs, with a vice at one end
	Models.part(n, Models.box(W - 1.2, 0.13, 0.75), top, Vector3(0, 0.62, 0.0))
	for sx in [-1.0, 1.0]:
		Models.part(n, Models.box(0.14, 0.62, 0.62), leg, Vector3(sx * (W * 0.5 - 0.85), 0.31, 0.0))
	Models.part(n, Models.box(W - 1.5, 0.08, 0.1), leg, Vector3(0, 0.22, 0.0))
	Models.part(n, Models.box(0.18, 0.2, 0.3), steel, Vector3(-W * 0.5 + 0.9, 0.78, 0.05))
	# on it: a plank half cut, a saw, a mallet
	Models.part(n, Models.box(1.5, 0.05, 0.28), cut, Vector3(0.35, 0.71, 0.05), Vector3(0, 0.08, 0))
	Models.part(n, Models.box(0.5, 0.025, 0.1), steel, Vector3(0.1, 0.75, -0.22), Vector3(0, 0.3, 0))
	Models.part(n, Models.box(0.14, 0.03, 0.04), leg, Vector3(-0.15, 0.75, -0.17), Vector3(0, 0.3, 0))
	Models.part(n, Models.box(0.12, 0.09, 0.09), leg, Vector3(-1.2, 0.72, 0.2))
	Models.part(n, Models.box(0.22, 0.04, 0.04), leg, Vector3(-1.1, 0.72, 0.2))
	# a log pile at the end and a plank rack on the back wall
	for i in 3:
		Models.part(n, Models.cyl(0.19, 0.19, 1.0), bark, Vector3(W * 0.5 - 0.5 + 0.12 * (i % 2), 0.2 + (0.3 if i == 2 else 0.0), -D * 0.5 + 0.55 + (0.0 if i < 2 else 0.2)) + Vector3(0, 0, 0.36 * (i % 2)),
			Vector3(0, 0, PI / 2.0))
	for i in 4:
		Models.part(n, Models.box(1.7, 0.06, 0.24), cut, Vector3(-W * 0.5 + 1.2, 0.5 + 0.13 * i, -D * 0.5 + 0.3), Vector3(0, 0.0, 0.02 * (i - 1)))
	# tools hung on the back wall
	for i in 4:
		Models.part(n, Models.box(0.05, 0.62, 0.025), leg, Vector3(-0.7 + i * 0.45, 1.5, -D * 0.5 + 0.09), Vector3(0, 0, 0.1 * (i - 2)))
		Models.part(n, Models.box(0.2, 0.08, 0.03), steel, Vector3(-0.7 + i * 0.45, 1.84, -D * 0.5 + 0.09))


static func _craft(n: Node3D, k: int) -> void:
	var top := WorkTex.mat("planks_h", 1.1, Color(0.95, 0.88, 0.8))
	var leg := WorkTex.mat("planks", 1.0, Color(0.6, 0.5, 0.45))
	var cloths := ["cloth_red", "cloth_blue", "cloth_ochre", "cloth_green"]
	# a long table, a rail along the back wall hung with dyed cloth
	Models.part(n, Models.box(W - 1.0, 0.1, 0.8), top, Vector3(0, 0.66, 0.0))
	for sx in [-1.0, 1.0]:
		Models.part(n, Models.box(0.12, 0.66, 0.66), leg, Vector3(sx * (W * 0.5 - 0.7), 0.33, 0.0))
	Models.part(n, Models.box(W - 0.4, 0.1, 0.1), leg, Vector3(0, 1.9, -D * 0.5 + 0.35))
	for i in 7:
		var cl: StandardMaterial3D = WorkTex.mat(cloths[(i + k) % 4], 1.0, Color.WHITE)
		var h := 0.85 + 0.12 * ((i * 5) % 3)
		Models.part(n, Models.box(0.5, h, 0.03), cl, Vector3(-W * 0.5 + 0.55 + i * 0.66, 1.85 - h * 0.5, -D * 0.5 + 0.36), Vector3(0, 0, 0.02 * (i % 3 - 1)))
	# on the table: folded cloth, a basket, clay pots
	for i in 3:
		Models.part(n, Models.box(0.55, 0.07 + 0.0 * i, 0.4), WorkTex.mat(cloths[(i + 1 + k) % 4], 0.9, Color.WHITE), Vector3(-1.5 + 0.1 * i, 0.76 + 0.07 * i, 0.0), Vector3(0, 0.2 * i, 0))
	_basket(n, Vector3(0.7, 0.71, 0.0), k)
	for i in 3:
		Models.part(n, Models.cyl(0.13, 0.09, 0.26), WorkTex.mat("clay", 1.0, Color.WHITE), Vector3(1.2 + 0.28 * i, 0.84, 0.05 * (i - 1)))
	# a floor mat and a stack of baskets at the end
	Models.part(n, Models.box(2.8, 0.03, 0.9), WorkTex.mat("cloth_ochre", 1.2, Color(0.8, 0.75, 0.7)), Vector3(0, 0.03, 0.95))
	for i in 2:
		_basket(n, Vector3(W * 0.5 - 0.6, 0.0 + 0.3 * i, -D * 0.5 + 0.7), k + i)


static func _basket(n: Node3D, at: Vector3, k := 0) -> void:
	var m := WorkTex.mat("wicker", 1.4, Color.WHITE)
	Models.part(n, Models.cyl(0.27, 0.2, 0.28), m, at + Vector3(0, 0.14, 0))
	Models.part(n, Models.box(0.44, 0.05, 0.44), WorkTex.mat("cloth_ochre", 1.4, Color(0.85, 0.8, 0.7)), at + Vector3(0, 0.26, 0), Vector3(0, 0.6 + k, 0))


static func _bucket(n: Node3D, at: Vector3) -> void:
	var w := WorkTex.mat("planks", 1.4, Color(0.95, 0.85, 0.75))
	Models.part(n, Models.cyl(0.19, 0.15, 0.34), w, at + Vector3(0, 0.17, 0))
	Models.part(n, Models.cyl(0.2, 0.2, 0.025), Models.mat(Color(0.2, 0.32, 0.45), 0.0, 0.2), at + Vector3(0, 0.34, 0))
	Models.part(n, Models.cyl(0.205, 0.205, 0.03), Models.mat(Color(0.4, 0.4, 0.42), 0.0, 0.5), at + Vector3(0, 0.12, 0))


## A trodden yard under and in front of the shed, and a hand-bent path from its front to the nearest road.
static func _ground(holder: Node3D, at: Vector2, yaw: float, roads: Array, k: int) -> void:
	var f := Vector2(sin(yaw), cos(yaw))
	_decal(holder, at + f * 0.7, yaw, Vector2(W + 2.6, D + 3.2))
	var start := at + f * (D * 0.5 + 1.2)
	var best := Vector2.INF
	var bd := 1e9
	var bhw := 1.6
	for r in roads:
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(start, r[0], r[1])
		if q.distance_to(start) < bd:
			bd = q.distance_to(start)
			best = q
			bhw = float(r[2])
	if best.x == INF or bd > 60.0 or bd < 1.0:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("path%d|%d" % [k, int(at.x * 10.0)])
	var end := best + (start - best).normalized() * bhw * 0.4
	var side := Vector2(-(end - start).y, (end - start).x).normalized()
	var ctl := (start + end) * 0.5 + side * rng.randf_range(-1.0, 1.0) * minf(5.0, bd * 0.25)   # (bent, never a straight line)
	var n := int(ceil(bd / 1.3))
	for i in n + 1:
		var t := float(i) / n
		var p := (1.0 - t) * (1.0 - t) * start + 2.0 * (1.0 - t) * t * ctl + t * t * end
		var tg := (2.0 * (1.0 - t) * (ctl - start) + 2.0 * t * (end - ctl)).normalized()
		_decal(holder, p, atan2(tg.x, tg.y), Vector2(rng.randf_range(1.9, 2.5), 2.6))


static func _decal(holder: Node3D, p: Vector2, yaw: float, size: Vector2) -> void:
	var d := Decal.new()
	d.size = Vector3(size.x, 3.0, size.y)
	d.texture_albedo = WorkTex.texture("dirt_soft")
	d.position = Vector3(p.x, PrologueData.height(p.x, p.y) + 0.5, p.y)
	d.rotation.y = yaw
	d.upper_fade = 0.4
	d.lower_fade = 0.4
	d.distance_fade_enabled = true
	d.distance_fade_begin = 70.0
	d.distance_fade_length = 20.0
	holder.add_child(d)
