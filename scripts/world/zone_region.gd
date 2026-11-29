class_name ZoneRegion
extends WorldRegion
## A zone generated from a WorldData description: the land and its colour, a winding road, camps of
## tents around a bonfire guarded by monster groups and a leader, forests along its edges, ruined towers
## on the hills, and boulders. Its monsters respawn a while after they're cleared.
##
## Placement rules: nothing on the road, nothing on a camp, trees and towers on the hills off the
## walkable ground, blockers for anything solid heroes could walk into.

var spec: Dictionary
var length := 170.0
var half_width := 44.0
var _camps: Array = []        # [Vector3 centre (local), radius]
var _groups := 0


func build(hub: HubWorld, s: Dictionary) -> ZoneRegion:
	world = hub
	spec = s
	length = float(s["length"])
	half_width = float(s["half_width"])
	position = Vector3(0, 0, float(s["zc"]))
	zone_name = String(s.get("name", ""))
	zone_sub = String(s.get("sub", ""))
	daylight = float(s.get("daylight", 0.5))
	respawns = true
	_rng.seed = hash(String(s.get("id", zone_name)))
	_init_materials()
	_lay_ground()
	# Camps first: everything else keeps clear of them
	for f in s.get("features", []):
		if f["type"] == "camp":
			_camp(f)
	for f in s.get("features", []):
		match String(f["type"]):
			"forest":
				_forest(f)
			"ruins":
				_ruins(f)
			"rocks":
				_rocks(f)
	print("[world] %s: %d monsters, %d camps" % [zone_name, mobs.size(), _camps.size()])
	return self


func in_area(p: Vector3) -> bool:
	return absf(p.z - position.z) <= length * 0.5 and absf(p.x) <= half_width + 4.0


func respawn_point() -> Vector3:
	var z := position.z - length * 0.5 + 5.0   # back at the zone's north end, on the road
	return Vector3(WorldLayout.road_x(z), 0, z)


func _process(delta: float) -> void:
	if world != null and world.player != null:
		_tick_region(minf(delta, 0.1))


# ------------------------------------------------------------------ rules

## Hub-local x of the road at a local z.
func _road_x(lz: float) -> float:
	return WorldLayout.road_x(lz + position.z)


## Is a local point clear of the road and the camps (with a margin)?
func _clear(p: Vector3, margin: float) -> bool:
	if absf(p.x - _road_x(p.z)) < 3.0 + margin:
		return false
	for c in _camps:
		if Vector2(p.x - c[0].x, p.z - c[0].z).length() < float(c[1]) + margin:
			return false
	return true


func _walkable(p: Vector3) -> bool:
	return absf(p.x) <= half_width and absf(p.z) <= length * 0.5


func _ground_y(p: Vector3) -> float:
	return WorldTerrain.height(p.x, p.z + position.z) if world.terrain != null else 0.0


# ------------------------------------------------------------------ the land and the road

func _lay_ground() -> void:
	if world.terrain == null:
		return
	var tex: int = {"ash": WorldTerrain.Tex.ASH, "dirt": WorldTerrain.Tex.DIRT}.get(String(spec.get("ground", "grass")), -1)
	if tex >= 0:
		var z0 := position.z - length * 0.5
		world.terrain.paint_areas.append([Rect2(-half_width - 90.0, z0, (half_width + 90.0) * 2.0, length), tex, 0.95])
	# The road: a winding dirt track painted into the ground, lined with stones
	var z := -length * 0.5 - 6.0
	var prev := Vector2(_road_x(z), z + position.z)
	var stones: Array = []
	while z < length * 0.5 + 6.0:
		z += 6.0
		var cur := Vector2(_road_x(z), z + position.z)
		world.terrain.paint_paths.append([prev, cur, 1.7])
		prev = cur
		if _day:
			for side in [-1.0, 1.0]:
				if _rng.randf() < 0.5:
					stones.append(["RockPath_Round_Small_%d" % _rng.randi_range(1, 3),
						Vector3(_road_x(z) + float(side) * _rng.randf_range(2.0, 2.8), 0, z), _rng.randf() * TAU, _rng.randf_range(0.35, 0.55)])
	if _day and not stones.is_empty():
		_scatter(stones, 50.0, false)


# ------------------------------------------------------------------ camps

func _camp(f: Dictionary) -> void:
	var at: Array = f.get("at", [0.0, 0.0])
	var c := Vector3(float(at[0]), 0, float(at[1]))
	var tents := int(f.get("tents", 5))
	var radius := 8.0 + tents * 0.8
	_camps.append([c, radius + 4.0])
	# Tents in a ring, doors facing the fire
	for i in tents:
		var a := TAU * i / tents + _rng.randf_range(-0.15, 0.15)
		var p := c + Vector3(cos(a), 0, sin(a)) * radius
		var hub_p := p + position
		world._tent(hub_p, atan2(c.x - p.x, c.z - p.z) + PI, i % 2 == 0, 0.75)
	# The bonfire: logs, a roaring fire and its light
	if f.get("bonfire", true):
		for k in 5:
			var ka := TAU * k / 5.0
			Models.part(self, Models.cyl(0.14, 0.18, 2.2), _wood_dark, c + Vector3(cos(ka) * 0.5, 0.45, sin(ka) * 0.5),
				Vector3(cos(ka) * 0.9, 0, sin(ka) * 0.9))
		var ring := Models.cyl(1.4, 1.5, 0.3)
		ring.radial_segments = 10
		Models.part(self, ring, _stone, c + Vector3(0, 0.15, 0))
		_fire(c + Vector3(0, 0.6, 0), Vector3(0.8, 0.8, 0.8), 3.0, 16.0)
		_block(c.x, c.z, 1.6)
	# Banners at the camp's mouth (toward the road)
	var to_road := Vector3(_road_x(c.z) - c.x, 0, 0).normalized()
	if to_road == Vector3.ZERO:
		to_road = Vector3.RIGHT
	for sx in [-1.0, 1.0]:
		var bp := c + to_road * (radius + 3.0) + Vector3(0, 0, float(sx) * 3.0)
		Models.part(self, Models.cyl(0.1, 0.13, 4.6), _wood_dark, bp + Vector3(0, 2.3, 0))
		world._banner(bp + position + Vector3(0, 4.4, 0.08), atan2(to_road.x, to_road.z), 2.0)
		_block(bp.x, bp.z, 0.3)
	# Guards: groups of three around the tents, the leader by the fire
	var n := int(f.get("enemies", 9))
	var made := 0
	var gi := 0
	while made < n:
		_groups += 1
		var ga := TAU * gi / maxf(1.0, ceilf(n / 3.0)) + 0.4
		var gc := c + Vector3(cos(ga), 0, sin(ga)) * (radius * 0.55)
		for k in mini(3, n - made):
			var p := gc + Vector3(_rng.randf_range(-2.5, 2.5), 0, _rng.randf_range(-2.5, 2.5))
			if made % 4 == 3:
				_whelp(p, _rng.randf() * TAU, _groups)
			else:
				_mob("Cinderbound Zealot", ZEALOT, ZEALOT_LOOKS[made % ZEALOT_LOOKS.size()], p, _rng.randf() * TAU, _groups, true)
			made += 1
		gi += 1
	if String(f.get("leader", "")) != "":
		_groups += 1
		var boss := _mob(String(f["leader"]), LEADER, LEADER_LOOK, c + Vector3(2.5, 0, 0), 0.0, _groups, false, 1.18, "Claymore.fbx")
		var br := boss.brain as MobBrain
		br.nova_every = float(LEADER["nova"])
		br.nova_damage = float(LEADER["nova_dmg"])
		br.aggro_radius = 14.0


# ------------------------------------------------------------------ forests, ruins, rocks

func _forest(f: Dictionary) -> void:
	if not _day:
		return
	var kinds := {"dead": ["DeadTree_1", "DeadTree_2", "DeadTree_3", "DeadTree_4", "DeadTree_5"],
		"pine": ["Pine_1", "Pine_2", "Pine_3", "Pine_4", "Pine_5"],
		"common": ["CommonTree_1", "CommonTree_2", "CommonTree_3", "CommonTree_4", "CommonTree_5"]}
	var pool: Array = kinds.get(String(f.get("trees", "mixed")), kinds["pine"] + kinds["common"] + kinds["dead"])
	var sides: Array = {"west": [-1.0], "east": [1.0]}.get(String(f.get("edge", "both")), [-1.0, 1.0])
	var band := 60.0   # from the walkable edge out onto the hills
	var count := int(float(f.get("density", 0.5)) * length * band * sides.size() / 70.0)
	var trees: Array = []
	for i in count:
		var side: float = sides[i % sides.size()]
		var x := side * _rng.randf_range(half_width - 14.0, half_width + band)
		var p := Vector3(x, 0, _rng.randf_range(-length * 0.5, length * 0.5))
		if not _clear(p, 4.0):
			continue
		var nm: String = pool.pick_random()
		var k := _rng.randf_range(0.8, 1.15) if nm.begins_with("Dead") else _rng.randf_range(1.2, 1.8)
		trees.append([nm, p, _rng.randf() * TAU, k])
		if _walkable(p):
			_block(p.x, p.z, 0.7)
	_scatter(trees, 85.0, true, true, 0.25)


func _ruins(f: Dictionary) -> void:
	var stone := EnvKit.stone_material()
	for i in int(f.get("towers", 2)):
		var side := -1.0 if i % 2 == 0 else 1.0
		var p := Vector3(side * _rng.randf_range(half_width + 16.0, half_width + 42.0), 0,
			_rng.randf_range(-length * 0.42, length * 0.42))
		p.y = _ground_y(p) - 0.6
		var root := Node3D.new()
		root.position = p
		root.rotation = Vector3(_rng.randf_range(-0.05, 0.05), _rng.randf() * TAU, _rng.randf_range(-0.05, 0.05))
		add_child(root)
		var r := _rng.randf_range(2.6, 3.6)
		var h := _rng.randf_range(6.0, 11.0)
		var body := Models.cyl(r * 0.92, r, h)
		body.radial_segments = 10
		Models.part(root, body, stone, Vector3(0, h * 0.5, 0))
		# Broken crown: a few merlons left standing on one side
		for k in 10:
			if k % 3 == 0 or _rng.randf() < 0.35:
				continue
			var a := TAU * k / 10.0
			var mh := _rng.randf_range(0.6, 1.8)
			Models.part(root, Models.box(1.1, mh, 0.9), stone, Vector3(cos(a) * r * 0.85, h + mh * 0.5, sin(a) * r * 0.85),
				Vector3(0, -a, 0))
		Models.part(root, Models.box(1.3, 2.4, 0.3), Models.mat(Color(0.04, 0.03, 0.03)), Vector3(0, 1.2 + 0.6, -r - 0.02))  # doorway
		# Fallen blocks around its foot
		var rubble: Array = []
		for k in 7:
			var a2 := _rng.randf() * TAU
			var rp := p + Vector3(cos(a2), 0, sin(a2)) * _rng.randf_range(r + 1.0, r + 6.0)
			rp.y = 0.0
			if _day:
				rubble.append(["Rock_Medium_%d" % _rng.randi_range(1, 3), rp, _rng.randf() * TAU, _rng.randf_range(0.3, 0.6)])
		if not rubble.is_empty():
			_scatter(rubble, 170.0, true, false, 0.5)


func _rocks(f: Dictionary) -> void:
	if not _day:
		return
	var rocks: Array = []
	for i in int(f.get("count", 20)):
		var p := Vector3(_rng.randf_range(-half_width - 40.0, half_width + 40.0), 0, _rng.randf_range(-length * 0.5, length * 0.5))
		if not _clear(p, 3.0):
			continue
		var k := _rng.randf_range(0.5, 1.3)
		rocks.append(["Rock_Medium_%d" % _rng.randi_range(1, 3), p, _rng.randf() * TAU, k])
		if _walkable(p):
			_block(p.x, p.z, 1.4 * k)
	_scatter(rocks, 170.0, true, false, 0.5)
