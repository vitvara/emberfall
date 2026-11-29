class_name VillageDecor
extends RefCounted
## Dresses a laid-out village (VillageGen) from its theme (VillageThemes): gardens first (they need the
## most room), then lanterns along the streets and round the square, the town pieces (the big ones on
## the square, the small ones by the houses' doors), and the path pieces (fence runs on the outskirts, the
## other two now and then by the road). Writes vg.decor = [[piece, local Vector2, yaw]] and
## vg.gardens = [{kind, at, yaw, w, d, ax, az}]. Pieces are art/models/village_decor.py; their sizes and
## where they go are VillageThemes.DECOR.
##
## Yaw: Godot's rotation about Y. A piece's front (local +Z) faces dir when yaw = atan2(dir.x, dir.y); its
## local +X runs along dir when yaw = atan2(-dir.y, dir.x).

const FENCE := 3.0   # every fence piece is a 3 m run along its local +X, from x = 0

var vg: VillageGen
var t: TerrainGen
var th: Dictionary
var edge: Callable          # (Vector2) -> metres outside the nearest road of ANY kind (< 0 on one)
var rng := RandomNumberGenerator.new()
var discs: Array = []       # [Vector2, radius]: placed pieces
var decor: Array = []
var gardens: Array = []


func _init(village: VillageGen, edge_at: Callable, seed_: int) -> void:
	vg = village
	t = vg.t
	th = VillageThemes.of(vg.city)
	edge = edge_at
	rng.seed = seed_


func run() -> void:
	if th.is_empty():
		return
	_gardens()
	_lanterns()
	_town()
	_way()
	vg.decor = decor
	vg.gardens = gardens


# ------------------------------------------------------------------ placing

static func yaw_facing(dir: Vector2) -> float:
	return atan2(dir.x, dir.y)


static func yaw_along(dir: Vector2) -> float:
	return atan2(-dir.y, dir.x)


func _put(piece: String, at: Vector2, yaw: float) -> void:
	decor.append([piece, at, yaw])
	discs.append([at, _r(piece)])


func _r(piece: String) -> float:
	return float(VillageThemes.DECOR.get(piece, [0.6])[0])


## Room for a piece of radius r at p: off every road, out of houses, gardens and other pieces, on dry,
## not-too-steep ground inside the map.
func _free(p: Vector2, r: float, road_gap := 0.4) -> bool:
	var size := t.size_m()
	if p.x < 20 or p.y < 20 or p.x > size.x - 20 or p.y > size.y - 20:
		return false
	if float(edge.call(p)) < r + road_gap:
		return false
	if t.flow[t.idx(p.x, p.y)] > 900.0 or t.slope_at(p.x, p.y) > 0.5:
		return false
	for b in vg.buildings:
		if VillageGen._overlap(p, Vector2.RIGHT, Vector2.DOWN, r, r, b):
			return false
	for g in gardens:
		if VillageGen._overlap(p, Vector2.RIGHT, Vector2.DOWN, r, r, g):
			return false
	for d in discs:
		if p.distance_to(d[0]) < r + float(d[1]) + 0.3:
			return false
	return true


# ------------------------------------------------------------------ gardens

## At least two fenced gardens (the theme's kinds in turn) beside or behind houses, planted in rows.
func _gardens() -> void:
	var kinds: Array = th["gardens"]
	var want := maxi(2, kinds.size()) + 1   # (one more where there is room)
	var houses: Array = vg.buildings.filter(func(b): return String(b["kind"]) == "house")
	houses.shuffle()
	houses.sort_custom(func(a, b): return (a["at"] as Vector2).distance_to(vg.centre) < (b["at"] as Vector2).distance_to(vg.centre))
	var n := 0
	for b in houses:
		if n >= want:
			break
		var kind: String = kinds[n % kinds.size()]
		var gdef: Dictionary = VillageThemes.GARDENS[kind]
		var sz: Vector2 = gdef["size"]
		var ax: Vector2 = b["ax"]
		var az: Vector2 = b["az"]
		var hw := float(b["w"]) * 0.5
		var hd := float(b["d"]) * 0.5
		var sides := [[-az, hd + 2.0 + sz.y * 0.5], [ax, hw + 2.0 + sz.x * 0.5], [-ax, hw + 2.0 + sz.x * 0.5]]
		for sd in sides:
			var c: Vector2 = (b["at"] as Vector2) + (sd[0] as Vector2) * float(sd[1])
			if c.distance_to(vg.centre) > VillageGen.R + 10.0:
				continue
			var g := {"kind": kind, "at": c, "yaw": float(b["yaw"]), "ax": ax, "az": az, "w": sz.x, "d": sz.y}
			if _garden_fits(g):
				gardens.append(g)
				_fill_garden(g)
				n += 1
				break
	if n < 2:
		push_warning("village decor: only %d gardens fit in %s" % [n, vg.city])


func _garden_fits(g: Dictionary) -> bool:
	var at: Vector2 = g["at"]
	var ax: Vector2 = g["ax"]
	var az: Vector2 = g["az"]
	var w := float(g["w"])
	var d := float(g["d"])
	var hmin := 1e9
	var hmax := -1e9
	for ix in 7:
		for iz in 6:
			var q: Vector2 = at + ax * (ix / 6.0 - 0.5) * (w + 1.0) + az * (iz / 5.0 - 0.5) * (d + 1.0)
			var size := t.size_m()
			if q.x < 20 or q.y < 20 or q.x > size.x - 20 or q.y > size.y - 20:
				return false
			if float(edge.call(q)) < 1.0 or t.flow[t.idx(q.x, q.y)] > 900.0:
				return false
			var hh := t.h(q.x, q.y)
			hmin = minf(hmin, hh)
			hmax = maxf(hmax, hh)
	if hmax - hmin > 1.8:
		return false
	for b in vg.buildings:
		if VillageGen._overlap(at, ax, az, w * 0.5 + 1.0, d * 0.5 + 1.0, b):
			return false
	for o in gardens:
		if VillageGen._overlap(at, ax, az, w * 0.5 + 1.5, d * 0.5 + 1.5, o):
			return false
	return true


## The fence (the theme's first path piece) round all four sides with a gateway in the front, and the
## crop in rows inside; a scarecrow in the first of Millbrook's gardens.
func _fill_garden(g: Dictionary) -> void:
	var at: Vector2 = g["at"]
	var ax: Vector2 = g["ax"]
	var az: Vector2 = g["az"]
	var w := float(g["w"])
	var d := float(g["d"])
	var fence: String = th["way"][0]
	# Sides as [start corner, direction, length, is the front] in garden space (x along ax, y along az);
	# they run round the plot, the front (+az) side last but one
	for s in [[Vector2(-w, -d) * 0.5, Vector2(1, 0), w, false], [Vector2(w, -d) * 0.5, Vector2(0, 1), d, false],
			[Vector2(w, d) * 0.5, Vector2(-1, 0), w, true], [Vector2(-w, d) * 0.5, Vector2(0, -1), d, false]]:
		var start: Vector2 = s[0]
		var dir: Vector2 = s[1]
		var segs := int(round(float(s[2]) / FENCE))
		for k in segs:
			if s[3] and k == segs / 2:
				continue   # (the gateway)
			var ls: Vector2 = start + dir * FENCE * k
			var ws: Vector2 = at + ax * ls.x + az * ls.y
			var wdir: Vector2 = ax * dir.x + az * dir.y
			decor.append([fence, ws, yaw_along(wdir)])
	var gdef: Dictionary = VillageThemes.GARDENS[g["kind"]]
	var crop: String = gdef["crop"]
	var keep := Vector2(1e9, 1e9)
	if th["town"].has("scarecrow") and not decor.any(func(e): return e[0] == "scarecrow"):
		keep = at + az * 0.3
		decor.append(["scarecrow", keep, float(g["yaw"]) + PI])
	var row := float(gdef["row"])
	var gap := float(gdef["gap"])
	var lz := -d * 0.5 + 1.1
	while lz <= d * 0.5 - 1.0:
		var lx := -w * 0.5 + 1.0 + (gap * 0.5 if int((lz + d) / row) % 2 == 1 else 0.0)
		while lx <= w * 0.5 - 0.9:
			var q: Vector2 = at + ax * (lx + rng.randf_range(-0.1, 0.1)) + az * (lz + rng.randf_range(-0.1, 0.1))
			if q.distance_to(keep) > 0.9:
				decor.append([crop, q, rng.randf() * TAU])
			lx += gap
		lz += row


# ------------------------------------------------------------------ lanterns

## Along every village street every ~16 m, sides taking turns, the arm out over the road; and four round the square.
func _lanterns() -> void:
	var lamp: String = th["lantern"]
	var r := _r(lamp)
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0 + rng.randf_range(-0.25, 0.25)
		for tries in 6:
			var p := vg.centre + Vector2.from_angle(a + tries * 0.18) * (VillageGen.SQUARE + 0.9)
			if _free(p, r, 0.2 - r):   # (it stands on the square's rim, not across a street)
				_put(lamp, p, yaw_along(vg.centre - p))
				break
	for road in vg.roads.roads:
		if String(road["kind"]) == "square":
			continue
		var pts: PackedVector2Array = road["pts"]
		var hw := float(road["hw"])
		var acc := 8.0
		var side := 1.0
		for k in range(2, pts.size() - 2):
			acc += pts[k].distance_to(pts[k - 1])
			if acc < 16.0:
				continue
			var dc := pts[k].distance_to(vg.centre)
			if dc > VillageGen.R or dc < VillageGen.SQUARE + 4.0:
				continue
			var tg := (pts[k + 2] - pts[k - 2]).normalized()
			var nrm := Vector2(-tg.y, tg.x) * side
			var p := pts[k] + nrm * (hw + 0.75)
			if _free(p, r, -0.2):
				_put(lamp, p, yaw_along(-nrm))
				acc = 0.0
				side = -side


# ------------------------------------------------------------------ town pieces

## The square's pieces round its rim (once or twice each), the door pieces by the houses, round-robin so
## every one shows up; a square piece with no room on the square goes by a house instead.
func _town() -> void:
	var square_p: Array = []
	var door_p: Array = []
	for piece in th["town"]:
		var spot := String(VillageThemes.DECOR.get(piece, [0.6, "door"])[1])
		if spot == "square":
			square_p.append(piece)
		elif spot == "door":
			door_p.append(piece)
	var homeless: Array = []
	for piece in square_p:
		var placed := 0
		for k in 2:
			if _on_square(piece):
				placed += 1
		if placed == 0:
			homeless.append(piece)
	var houses: Array = vg.buildings.filter(func(b): return String(b["kind"]) in ["house", "inn"])
	houses.shuffle()
	var pool: Array = homeless + door_p
	if pool.is_empty():
		return
	var turn := rng.randi() % pool.size()
	for b in houses:
		var n := 2 if String(b["kind"]) == "inn" else (1 if rng.randf() < 0.75 else 0)
		for j in n:
			var piece: String = pool[turn % pool.size()]
			if _by_house(piece, b):
				turn += 1
				if homeless.has(piece):
					pool.erase(piece)
					homeless.erase(piece)


func _on_square(piece: String) -> bool:
	var r := _r(piece)
	var a0 := rng.randf() * TAU
	for k in 16:
		var p := vg.centre + Vector2.from_angle(a0 + TAU * k / 16.0) * (VillageGen.SQUARE + r + 0.6)
		if _free(p, r, 0.1):
			_put(piece, p, yaw_facing(vg.centre - p) + rng.randf_range(-0.2, 0.2))
			return true
	return false


func _by_house(piece: String, b: Dictionary) -> bool:
	var r := _r(piece)
	var at: Vector2 = b["at"]
	var ax: Vector2 = b["ax"]
	var az: Vector2 = b["az"]
	var hw := float(b["w"]) * 0.5
	var hd := float(b["d"]) * 0.5
	var spots := [[ax * (hw - r - 0.3) + az * (hd + r + 0.35), az], [-ax * (hw - r - 0.3) + az * (hd + r + 0.35), az],
		[ax * (hw + r + 0.4) + az * (hd - r - 0.2), ax], [-ax * (hw + r + 0.4) + az * (hd - r - 0.2), -ax],
		[ax * (hw + r + 0.4) - az * (hd - r - 0.2), ax], [-ax * (hw + r + 0.4) - az * (hd - r - 0.2), -ax]]
	spots.shuffle()
	for s in spots:
		var p: Vector2 = at + (s[0] as Vector2)
		if _free(p, r, 0.1):
			_put(piece, p, yaw_facing(s[1]) + rng.randf_range(-0.35, 0.35))
			return true
	return false


# ------------------------------------------------------------------ path pieces

## On the outskirts: runs of 2-4 fence pieces beside the lanes with gaps between, and the theme's other
## two path pieces by the road every ~24 m.
func _way() -> void:
	var fence: String = th["way"][0]
	var others: Array = (th["way"] as Array).slice(1)
	var turn := 0
	for road in vg.roads.roads:
		if String(road["kind"]) == "square":
			continue
		var pts: PackedVector2Array = road["pts"]
		var hw := float(road["hw"])
		for side in [-1.0, 1.0]:
			var run := rng.randi_range(2, 4)
			var gap := rng.randf_range(4.0, 12.0)
			var k := 2
			while k < pts.size() - 3:
				var dc := pts[k].distance_to(vg.centre)
				if dc < VillageGen.R * 0.55 or dc > VillageGen.R + 30.0:
					k += 1
					continue
				if gap > 0.0:
					gap -= pts[k].distance_to(pts[k + 1])
					k += 1
					continue
				var tg := (pts[k + 2] - pts[k - 2]).normalized()
				var nrm := Vector2(-tg.y, tg.x) * float(side)
				var a := pts[k] + nrm * (hw + 1.3)
				var e := a + tg * FENCE
				if _free(a, 0.3, 0.6) and _free((a + e) * 0.5, 0.3, 0.6) and _free(e, 0.3, 0.6):
					decor.append([fence, a, yaw_along(tg)])
					discs.append([(a + e) * 0.5, 1.4])
					run -= 1
					if run <= 0:
						run = rng.randi_range(2, 4)
						gap = rng.randf_range(5.0, 14.0)
					# step on ~3 m
					var walked := 0.0
					while walked < FENCE and k < pts.size() - 3:
						walked += pts[k].distance_to(pts[k + 1])
						k += 1
				else:
					run = rng.randi_range(2, 4)
					gap = rng.randf_range(2.0, 6.0)
					k += 1
		# The other two path pieces now and then
		var acc := 10.0
		for k in range(2, pts.size() - 2):
			acc += pts[k].distance_to(pts[k - 1])
			var dc := pts[k].distance_to(vg.centre)
			if acc < 24.0 or dc < VillageGen.R * 0.35 or dc > VillageGen.R + 40.0 or others.is_empty():
				continue
			var tg := (pts[k + 2] - pts[k - 2]).normalized()
			var nrm := Vector2(-tg.y, tg.x) * (1.0 if turn % 2 == 0 else -1.0)
			var piece: String = others[turn % others.size()]
			var p := pts[k] + nrm * (hw + 0.6 + _r(piece))
			if _free(p, _r(piece), 0.2):
				_put(piece, p, yaw_facing(-nrm) + rng.randf_range(-0.3, 0.3))
				acc = 0.0
				turn += 1
