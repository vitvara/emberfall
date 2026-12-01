class_name WildScatter
extends RefCounted
## The wild between the villages (docs/BIOME_ART.md): each biome's own props scattered over the island, in
## clusters, by what the ground is (the baked Terrain3D control map): mossy boulders and tumbled rocks, ferns,
## fallen logs and stumps in the woods, flowering bushes in the meadows, heather and slabs on the moors,
## toadstool rings under the autumn trees, glowcaps and crystals in Glimmerwood, reeds along the rivers.
## Never on a road, a yard, a square, in a village, in the water or on a tree.
##
## Pure data and deterministic, so it runs on a worker thread and needs no bake. Hub-local metres.
##   var items := WildScatter.place(PrologueData.layout, PrologueData.ground_image("control"))
##   # → [[piece, dir, Transform3D, material key ("city@biome"), blocker (0 none | radius | [a, b, r])]]

const DIR := "res://assets/env/wild/"
const PIECES := ["boulder_1", "boulder_2", "boulder_3", "rock_slab", "log_fallen", "stump", "bush_round", "bush_bloom",
	"fern", "heather", "toadstools", "reeds"]
## The materials each biome's props take: a village's palette for anything man-made, the biome's for the rest.
const MATERIAL := {"meadow": "millbrook@meadow", "hills": "hollowmere@hills", "autumn": "emberleaf@autumn",
	"mystic": "glimmerwood@mystic", "highland": "hollowmere@highland"}
## Per biome: [piece, weight, where ("open" grass, "woods" leaf litter, "any")]. "decor:" = a village decoration.
const BIOME_WILD := {
	"meadow": [["bush_bloom", 3.0, "open"], ["bush_round", 2.0, "any"], ["boulder_1", 1.0, "open"], ["boulder_3", 0.8, "open"],
		["fern", 3.0, "woods"], ["log_fallen", 1.0, "woods"], ["stump", 1.0, "woods"], ["toadstools", 0.5, "woods"]],
	"hills": [["boulder_1", 2.5, "any"], ["boulder_3", 2.0, "any"], ["rock_slab", 2.0, "open"], ["boulder_2", 0.8, "open"],
		["fern", 4.0, "woods"], ["bush_round", 1.5, "any"], ["stump", 1.0, "woods"], ["log_fallen", 1.0, "woods"]],
	"autumn": [["toadstools", 2.5, "woods"], ["log_fallen", 1.5, "woods"], ["stump", 1.5, "any"], ["fern", 4.0, "any"],
		["bush_round", 2.0, "open"], ["boulder_1", 0.8, "open"], ["bush_bloom", 0.8, "open"]],
	"mystic": [["fern", 3.0, "any"], ["decor:glowcaps", 2.0, "woods"], ["decor:crystal_cluster", 0.8, "any"],
		["toadstools", 1.0, "woods"], ["boulder_1", 1.0, "open"], ["boulder_3", 0.8, "open"], ["bush_round", 1.5, "open"],
		["log_fallen", 0.8, "woods"]],
	"highland": [["heather", 5.0, "open"], ["rock_slab", 3.0, "any"], ["boulder_3", 2.0, "any"], ["boulder_2", 1.0, "any"],
		["boulder_1", 1.5, "any"], ["bush_bloom", 1.0, "open"]],
}
## Blocking radius per piece at scale 1 (0: heroes walk through it). Logs block along their length.
const RADIUS := {"boulder_1": 1.05, "boulder_2": 0.8, "boulder_3": 1.0, "rock_slab": 1.3, "stump": 0.5, "log_fallen": 0.42,
	"decor:glowcaps": 0.6, "decor:crystal_cluster": 0.8}
## Big pieces cast shadows; small ones don't (cheap).
const SHADOW := ["boulder_1", "boulder_2", "boulder_3", "rock_slab", "log_fallen", "stump", "bush_round", "bush_bloom"]
const STEP := 6.0            # candidate grid (m)

var L: Dictionary
var rng := RandomNumberGenerator.new()
var out: Array = []
var _bits := PackedInt32Array()
var _nx := 0
var _nz := 0
var _trees := {}
var _clump: FastNoiseLite


static func place(layout: Dictionary, control: Image) -> Array:
	var w := WildScatter.new()
	w.L = layout
	w.rng.seed = int(layout.get("seed", 11)) * 53 + 3
	if control == null:
		return []
	w._bits = control.get_data().to_int32_array()
	w._nx = control.get_width()
	w._nz = control.get_height()
	w._clump = FastNoiseLite.new()
	w._clump.seed = int(layout.get("seed", 11)) + 900
	w._clump.frequency = 0.018
	for e in layout.get("trees", []):
		var p: Vector3 = e[1]
		var k := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
		if not w._trees.has(k):
			w._trees[k] = []
		w._trees[k].append(Vector2(p.x, p.z))
	w._scatter()
	w._reeds()
	return w.out


static func dir_of(piece: String) -> String:
	return BuildingGen.DECOR if piece.begins_with("decor:") else DIR


## What the ground is at p: [biome name or "", kind ("grass", "dirt", "moss", "forest", "rock", "sand", "paved"), blend].
func _ground(p: Vector2) -> Array:
	var o: Vector2 = PrologueData.origin
	var sp := float(L.get("spacing", 2.0))
	var ix := clampi(roundi((p.x - o.x) / sp), 0, _nx - 1)
	var iz := clampi(roundi((p.y - o.y) / sp), 0, _nz - 1)
	var b := _bits[iz * _nx + ix]
	var base := (b >> 27) & 0x1F
	var over := (b >> 22) & 0x1F
	var bl := float((b >> 14) & 0xFF) / 255.0
	var shown := over if bl > 0.5 else base
	var biome := ""
	for t in [shown, base, over]:
		if t >= 8 and t < 8 + PrologueData.GROUND_BIOMES.size() * 4:
			biome = PrologueData.GROUND_BIOMES[(t - 8) / 4]
			break
	var kind := "grass"
	if shown >= 8 and shown < 28:
		kind = PrologueData.GROUND_KINDS[(shown - 8) % 4]
	elif shown == PrologueData.BASE_ROCK:
		kind = "rock"
	elif shown == PrologueData.BASE_SAND:
		kind = "sand"
	else:
		kind = "paved"
	# A dirt overlay showing at all is a track or a yard; a forest overlay at all is the woods
	var ov := ""
	if over >= 8 and over < 28:
		ov = PrologueData.GROUND_KINDS[(over - 8) % 4]
	if ov == "dirt" and bl > 0.3:
		kind = "dirt"
	elif ov == "forest" and bl > 0.3 and kind != "dirt":
		kind = "forest"
	elif over == PrologueData.BASE_COBBLE or base == PrologueData.BASE_COBBLE or over >= 28:
		kind = "paved"
	if over == PrologueData.BASE_ROCK and base >= 8 and base < 28 and (base - 8) % 4 == 1:
		kind = "paved"   # (a river bed: rock over dirt)
	return [biome, kind, bl]


func _near_tree(p: Vector2, gap: float) -> bool:
	var c := Vector2i(floori(p.x / 8.0), floori(p.y / 8.0))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for t in _trees.get(c + Vector2i(dx, dz), []):
				if p.distance_to(t) < gap:
					return true
	return false


func _in_settlement(p: Vector2) -> bool:
	for v in L["villages"]:
		if p.distance_to(v["centre"]) < VillageGen.R + 4.0:
			return true
	for b in L.get("huts", []):
		if p.distance_to(b["at"]) < maxf(float(b["w"]), float(b["d"])) + 4.0:
			return true
	for lk in L.get("lookouts", []):
		if p.distance_to(lk["at"]) < 8.0:
			return true
	return false


func _slope(p: Vector2) -> float:
	var hx := PrologueData.height(p.x + 1.0, p.y) - PrologueData.height(p.x - 1.0, p.y)
	var hz := PrologueData.height(p.x, p.y + 1.0) - PrologueData.height(p.x, p.y - 1.0)
	return Vector2(hx, hz).length() * 0.5


func _scatter() -> void:
	var r: Rect2 = PrologueData.rect
	var z := r.position.y + STEP * 0.5
	while z < r.end.y:
		var x := r.position.x + STEP * 0.5
		while x < r.end.x:
			var p := Vector2(x, z) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * STEP
			x += STEP
			var roll := rng.randf()
			var pick := rng.randf()
			var g := _ground(p)
			if String(g[0]) == "" or String(g[1]) in ["dirt", "sand", "paved"]:
				continue
			var woods := String(g[1]) == "forest"
			var cl := _clump.get_noise_2d(p.x, p.y)
			var chance := (0.4 if woods else 0.11) * (0.25 + 1.5 * smoothstep(-0.25, 0.45, cl))
			if String(g[1]) == "rock":
				chance *= 0.5
			if roll > chance:
				continue
			if not PrologueData.walkable(p.x, p.y) or PrologueData.height(p.x, p.y) < PrologueData.SEA_Y + 1.2:
				continue
			if _in_settlement(p):
				continue
			var biome := String(g[0])
			var piece := _pick(biome, woods, pick, String(g[1]) == "rock")
			if piece == "":
				continue
			var k := rng.randf_range(0.8, 1.2)
			if piece.begins_with("boulder") or piece == "rock_slab":
				k = rng.randf_range(0.7, 1.45)
			var rad := float(RADIUS.get(piece, 0.0)) * k
			if _near_tree(p, maxf(rad, 0.6) + 0.9):
				continue
			var sl := _slope(p)
			if sl > (0.9 if piece.begins_with("boulder") or piece == "rock_slab" else 0.5):
				continue
			var yaw := rng.randf() * TAU
			if piece == "log_fallen" and not _log_fits(p, yaw):
				continue
			out.append(_item(piece, biome, p, k, rad, yaw))
		z += STEP


func _pick(biome: String, woods: bool, roll: float, rocky: bool) -> String:
	var list: Array = BIOME_WILD.get(biome, [])
	var total := 0.0
	var ok: Array = []
	for e in list:
		var where := String(e[2])
		if where == "any" or (where == "woods") == woods:
			if rocky and not (String(e[0]).begins_with("boulder") or String(e[0]) == "rock_slab"):
				continue
			ok.append(e)
			total += float(e[1])
	var r := roll * total
	for e in ok:
		r -= float(e[1])
		if r <= 0.0:
			return String(e[0])
	return ""


## Room for a 4 m log lying from p (no tree, road or water on it, not too steep along it).
func _log_fits(p: Vector2, yaw: float) -> bool:
	var tip := p + Vector2(sin(yaw), cos(yaw)) * -4.0
	for f in [0.33, 0.66, 1.0]:
		var q := p.lerp(tip, f)
		var g := _ground(q)
		if String(g[1]) in ["dirt", "sand", "paved"] or _near_tree(q, 1.2) or not PrologueData.walkable(q.x, q.y):
			return false
	return absf(PrologueData.height(tip.x, tip.y) - PrologueData.height(p.x, p.y)) < 0.8


func _item(piece: String, biome: String, p: Vector2, k: float, rad: float, yaw: float) -> Array:
	var y := PrologueData.height(p.x, p.y)
	var b := Basis(Vector3.UP, yaw)
	var rocky := piece.begins_with("boulder") or piece == "rock_slab" or piece == "log_fallen" or piece == "stump"
	if rocky:   # (rocks and logs settle into the slope; plants grow upright)
		var n := Vector3(PrologueData.height(p.x - 1.0, p.y) - PrologueData.height(p.x + 1.0, p.y), 2.0,
			PrologueData.height(p.x, p.y - 1.0) - PrologueData.height(p.x, p.y + 1.0)).normalized()
		var tilt := Vector3.UP.cross(n)
		if tilt.length() > 0.001:
			b = Basis(tilt.normalized(), Vector3.UP.angle_to(n) * 0.7) * b
	var sink := 0.12 * k if rocky else 0.03
	var xf := Transform3D(b.scaled(Vector3.ONE * k), Vector3(p.x, y - sink, p.y))
	var blk: Variant = 0.0
	if piece == "log_fallen":
		var tip := xf * Vector3(0, 0, -4.0)
		blk = [p, Vector2(tip.x, tip.z), rad]
	elif rad > 0.0:
		blk = rad
	return [piece, dir_of(piece), xf, MATERIAL.get(biome, "hollowmere@hills"), blk]


## Reeds along the river banks, in clumps, never at a ford or a bridge.
func _reeds() -> void:
	var skip: Array = []
	for f in L.get("fords", []):
		skip.append(f["at"])
	for br in L.get("bridges", []):
		skip.append((br["a"] + br["b"]) * 0.5)
	for r in L.get("rivers", []):
		var pts: PackedVector2Array = r["pts"]
		var k := 2
		while k < pts.size() - 2:
			var p := pts[k]
			k += rng.randi_range(2, 5)
			if rng.randf() > 0.5:
				continue
			if skip.any(func(q): return p.distance_to(q) < 14.0):
				continue
			var d := (pts[mini(k - 1, pts.size() - 1)] - pts[maxi(k - 3, 0)]).normalized()
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var q: Vector2 = p + Vector2(-d.y, d.x) * side * (float(r["hw"][mini(k, pts.size() - 1)]) + rng.randf_range(0.4, 1.4))
			var g := _ground(q)
			if String(g[0]) == "" or String(g[1]) in ["dirt", "paved"] or _in_settlement(q) or _near_tree(q, 1.0):
				continue
			out.append(_item("reeds", String(g[0]), q, rng.randf_range(0.8, 1.3), 0.0, rng.randf() * TAU))
