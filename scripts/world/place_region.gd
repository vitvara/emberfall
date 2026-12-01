class_name PlaceRegion
extends WorldRegion
## A story place generated from a WorldData.PLACES entry, anywhere on the map:
##   village - buildings in a ring around a square with a well, lanterns, villagers and quest NPCs;
##             gaps are left where roads come in
##   jungle  - a wall of big trees and undergrowth with a trail through it (only the trail and the
##             clearings are walkable), beasts in the clearings, wildlife along the way
## Beasts say their last words when nearly dead; their deaths are reported for the story (beast_slain).

signal beast_slain(id: String)
signal item_picked(item: String)   # a quest pickup was taken

## Thornwood beasts: zone bosses of the Millbrook band (levels 1-3)
const BEAST := {"level": 3, "rank": "miniboss", "arch": "brute", "hp": 15000.0, "armor": 900.0, "damage": 160.0, "interval": 2.3, "speed": 5.0}
const BRUTE_LOOK := {"race": "Orc_Male", "outfit": "Peasant", "opts": {"tint": Color(0.3, 0.38, 0.22),
	"skin_tint": Color(0.45, 0.62, 0.3)}}
const VILLAGER_NAMES := ["Oswin", "Bera", "Tamsin", "Hollis", "Wren", "Garrick", "Edda", "Pell"]
const VILLAGER_CLIPS := ["Idle_Talking", "Farm_Harvest", "Idle_FoldArms", "Idle", "Fixing_Kneeling", "Idle_Talking"]

var id := ""
var spec: Dictionary
var npcs := {}          # npc id -> Unit
var beasts := {}        # beast id -> {"unit": Unit, "words": String, "said": bool}
var _pickups: Array = []   # [Node3D, item id]
var _bubbles: Array = []   # [Label3D, seconds left]


func build(hub: HubWorld, place_id: String) -> PlaceRegion:
	world = hub
	id = place_id
	spec = WorldLayout.place(place_id)
	var c: Vector2 = spec["c"]
	position = Vector3(c.x, 0, c.y)
	zone_name = String(spec.get("name", place_id))
	zone_sub = String(spec.get("sub", ""))
	daylight = float(spec.get("daylight", 1.0))
	_rng.seed = hash(place_id)
	_init_materials()
	match String(spec["type"]):
		"village":
			_build_village()
		"jungle":
			respawns = true
			_build_jungle()
	print("[world] %s: %d npcs, %d monsters" % [zone_name, npcs.size(), mobs.size()])
	return self


func in_area(p: Vector3) -> bool:
	var q := Vector2(p.x - position.x, p.z - position.z)
	if spec.has("radius"):
		return q.length() <= float(spec["radius"]) + 4.0
	var half := Vector2(float(spec["size"][0]), float(spec["size"][1])) * 0.5
	return absf(q.x) <= half.x and absf(q.y) <= half.y


func respawn_point() -> Vector3:
	var e: Vector2 = spec.get("entry_n", spec["c"])
	return Vector3(e.x, 0, e.y)


func _process(delta: float) -> void:
	if world == null or world.player == null:
		return
	var d := minf(delta, 0.1)
	_tick_region(d)
	for bid in beasts:
		var b: Dictionary = beasts[bid]
		var u: Unit = b["unit"]
		if not b["said"] and u.alive and u.hp_pct() < 0.2:
			_last_words(b)
	for pk in _pickups.duplicate():
		var n: Node3D = pk[0]
		n.rotation.y += d
		if world.player.alive and world.player.position.distance_to(position + n.position) < 2.5:
			_pickups.erase(pk)
			n.queue_free()
			item_picked.emit(String(pk[1]))
	for bb in _bubbles.duplicate():
		bb[1] = float(bb[1]) - d
		(bb[0] as Label3D).modulate.a = clampf(float(bb[1]), 0.0, 1.0)
		if float(bb[1]) <= 0.0:
			_bubbles.erase(bb)
			(bb[0] as Label3D).queue_free()


func on_unit_died(u: Unit) -> void:
	super.on_unit_died(u)
	for bid in beasts:
		var b: Dictionary = beasts[bid]
		if b["unit"] == u:
			if not b["said"]:
				_last_words(b)
			print("[story] %s slain" % u.unit_name)
			beast_slain.emit(bid)
	if u.has_meta("quest_id"):
		beast_slain.emit(String(u.get_meta("quest_id")))


func _last_words(b: Dictionary) -> void:
	b["said"] = true
	var u: Unit = b["unit"]
	var words := String(b["words"])
	world._say("%s: \"%s\"" % [u.unit_name, words], Color(1, 0.55, 0.35))
	var l := Label3D.new()
	l.text = words
	l.font_size = 34
	l.outline_size = 10
	l.pixel_size = 0.0012
	l.fixed_size = true
	l.no_depth_test = true
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.width = 900.0
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.modulate = Color(1, 0.85, 0.7)
	l.position = Vector3(0, 6.0, 0)
	u.add_child(l)
	_bubbles.append([l, 7.0])


## A quest NPC (or null).
func npc(npc_id: String) -> Unit:
	return npcs.get(npc_id)


# ------------------------------------------------------------------ people

func _person(nm: String, look: Dictionary, p: Vector3, clip: String) -> Unit:
	var u := Unit.new()
	u.world = world
	var rig := MobRig.new().build(look)
	rig.idle_clip = clip
	world.add_child(u)
	u.setup_mob(nm, 500.0, 0.0, 0.5, rig, 2.25, 1.2)
	u.team = "npc"
	u.role = "npc"
	u.untargetable = true
	u.nameplate.modulate = UITheme.GOLD
	u.position = position + p
	_block(p.x, p.z, 0.5)
	return u


## A villager: an outfit NPC (OutfitDye.npc) of the village's people: farmers and villagers, now and then a
## merchant; the same person every visit (seeded by the place and the number).
func _villager_look(i: int) -> Dictionary:
	if not CharModel.dressed_available():
		return _old_villager_look(i)
	var roll := float(hash("%s:%d:role" % [id, i]) % 100) / 100.0
	var role := "farmer" if roll < 0.4 else ("merchant" if roll > 0.9 else "villager")
	return OutfitDye.npc(role, hash("%s:%d" % [id, i]))


## A quest NPC: its spec's "look" as a role (OutfitDye.ROLES: "elder", "guard"...), seeded by its name.
func _npc_look(e: Dictionary) -> Dictionary:
	if not CharModel.dressed_available():
		return {"race": "Elf_Male", "outfit": "Peasant", "opts": {"tint": Color(0.55, 0.5, 0.72),
			"cloth_tex": "T_Peasant_2_BaseColor.png"}}
	var role := String(e.get("look", "villager"))
	return OutfitDye.npc(role if OutfitDye.ROLES.has(role) else "villager", hash(String(e["name"])),
		String(e.get("race", "")), String(e.get("body", "")))


## (Without the base characters installed: the race kit's elves in a tinted outfit, as before.)
func _old_villager_look(i: int) -> Dictionary:
	var female := i % 2 == 1
	var tints := [Color(0.75, 0.62, 0.45), Color(0.55, 0.62, 0.8), Color(0.7, 0.5, 0.5), Color(0.6, 0.7, 0.5)]
	return {"race": "Elf_Female" if female else "Elf_Male", "outfit": "Peasant",
		"opts": {"tint": tints[i % tints.size()], "cloth_tex": "T_Peasant_2_BaseColor.png" if i % 3 == 0 else "T_Peasant_BaseColor.png"}}


# ------------------------------------------------------------------ village

func _build_village() -> void:
	var r := float(spec.get("radius", 40.0))
	var hub_c := Vector2(position.x, position.z)
	if world.terrain != null:
		world.terrain.paint_yards.append([hub_c, r * 0.62, WorldTerrain.Tex.DIRT])
		world.terrain.paint_yards.append([hub_c, r * 0.45, WorldTerrain.Tex.COBBLE])   # a cobbled square
	# Where roads come in: keep those directions open
	var gaps: Array = []
	for line in WorldLayout.roads():
		var pts: PackedVector2Array = line
		for end in [pts[0], pts[pts.size() - 1]]:
			if (end as Vector2).distance_to(hub_c) < 2.0:
				var nxt: Vector2 = pts[1] if end == pts[0] else pts[pts.size() - 2]
				for k in range(1, mini(8, pts.size() - 1)):
					var q: Vector2 = pts[k] if end == pts[0] else pts[pts.size() - 1 - k]
					if q.distance_to(hub_c) > r * 0.7:
						nxt = q
						break
				gaps.append(atan2(nxt.y - hub_c.y, nxt.x - hub_c.x))
	_well(Vector3.ZERO)
	# Buildings in a ring, doors toward the square
	var kit := ["House_1", "Inn", "House_2", "Blacksmith", "House_3", "Bell_Tower", "House_4", "Stable", "House_1", "Sawmill"]
	var have := ResourceLoader.exists(BLD + "House_1.fbx")
	var slots := 9
	var placed := 0
	for i in slots:
		var a := TAU * i / slots + 0.2
		var blocked := false
		for g in gaps:
			if absf(wrapf(a - float(g), -PI, PI)) < 0.42:
				blocked = true
		if blocked:
			continue
		var rr := r * _rng.randf_range(0.72, 0.82)
		var p := Vector3(cos(a) * rr, 0, sin(a) * rr)
		var face := atan2(-p.x, -p.z)   # door (+Z) toward the well
		if have:
			var nm: String = kit[placed % kit.size()]
			_building(nm, p, face, 2.6 if nm in ["Inn", "Stable", "Sawmill", "Blacksmith"] else 2.9)
		else:
			world._tent(p + position, face, placed % 2 == 0, 1.0)
		placed += 1
	if _day:
		_village_trees(r, gaps, slots)
	# Lanterns on posts around the square, crates and barrels by the houses
	for i in 5:
		var a := TAU * i / 5.0 + 0.55
		var lp := Vector3(cos(a), 0, sin(a)) * r * 0.5
		Models.part(self, Models.cyl(0.08, 0.1, 2.4), _wood_dark, lp + Vector3(0, 1.2, 0))
		Models.part(self, Models.box(0.25, 0.32, 0.25), Models.mat(Color(1.0, 0.75, 0.4), 2.0), lp + Vector3(0, 2.45, 0))
		_light(lp + Vector3(0, 2.4, 0), Color(1.0, 0.72, 0.4), 8.0, 0.8)
		_block(lp.x, lp.z, 0.25)
	for i in 3:
		var a := TAU * i / 3.0 + 1.1
		world._supplies(position + Vector3(cos(a), 0, sin(a)) * r * 0.42)
	# The quest NPCs, then villagers going about their day
	var people: Dictionary = spec.get("npcs", {})
	for nid in people:
		var e: Dictionary = people[nid]
		var u := _person(String(e["name"]), _npc_look(e), Vector3(float(e["at"][0]), 0, float(e["at"][1])), "Idle_Talking")
		u.rotation.y = atan2(-u.position.x + position.x, -u.position.z + position.z) + PI
		npcs[nid] = u
	for e in spec.get("stand_ins", []):
		var m := Unit.new()
		m.world = world
		m.setup_mob(String(e[1]), float(WHELP["hp"]), float(WHELP["armor"]), 0.9, Models.make_dragon(0.26), 2.6, 1.7,
				int(WHELP["level"]), String(WHELP["rank"]), String(WHELP["arch"]))
		_add_mob(m, WHELP, Vector3(float(e[2]), 0, float(e[3])), _rng.randf() * TAU, 300 + mobs.size())
		m.set_meta("quest_id", String(e[0]))
		m.set_meta("unique", true)
	for e in spec.get("pickups", []):
		var pk := Node3D.new()
		Models.part(pk, Models.box(0.5, 0.5, 0.5), Models.mat(Color(1.0, 0.85, 0.35), 1.5), Vector3(0, 0.8, 0))
		pk.position = Vector3(float(e[1]), 0, float(e[2]))
		add_child(pk)
		_pickups.append([pk, String(e[0])])
	for i in int(spec.get("villagers", 4)):
		var a := _rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * _rng.randf_range(6.0, r * 0.55)
		var v := _person(VILLAGER_NAMES[i % VILLAGER_NAMES.size()], _villager_look(i), p,
			VILLAGER_CLIPS[i % VILLAGER_CLIPS.size()])
		v.rotation.y = _rng.randf() * TAU


## Trees for a village: a big old oak on the square, trees in the gaps between the houses, and a grove
## all round just outside (mostly oaks and birches, a pine here and there), leaving the roads in open.
func _village_trees(r: float, gaps: Array, slots: int) -> void:
	var trees: Array = []
	var near_road := func(a: float, width: float) -> bool:
		return gaps.any(func(g): return absf(wrapf(a - float(g), -PI, PI)) < width)
	# The village oak: on the square, on the side furthest from the roads
	var best := 0.0
	var best_gap := -1.0
	for k in 16:
		var a := TAU * k / 16.0
		var gap := 99.0
		for g in gaps:
			gap = minf(gap, absf(wrapf(a - float(g), -PI, PI)))
		if gap > best_gap:
			best_gap = gap
			best = a
	var op := Vector3(cos(best), 0, sin(best)) * r * 0.3
	trees.append(["tree/oak_2", op, _rng.randf() * TAU, 0.85, {"special": true, "block": 1.6}])   # (stands on the square)
	# In the gaps between the houses (on the village ground: the trunks block the way)
	for i in slots:
		var a := TAU * (i + 0.5) / slots + 0.2
		if near_road.call(a, 0.45):
			continue
		for k in 1:
			var p := Vector3(cos(a + _rng.randf_range(-0.08, 0.08)), 0, sin(a + _rng.randf_range(-0.08, 0.08))) \
				* r * _rng.randf_range(0.86, 1.05)
			var nm: String = ["tree/oak_1", "tree/birch_1", "tree/birch_2", "tree/oak_2"].pick_random()
			trees.append([nm, p, _rng.randf() * TAU, tree_k(nm, _rng, 0.75), {"block": 0.8}])
	# The grove round the village, thinning out with distance
	var pool := ["tree/oak_1", "tree/oak_2", "tree/oak_1", "tree/birch_1", "tree/birch_2", "tree/birch_1", "tree/pine_2"]
	for i in 75:
		var a := _rng.randf() * TAU
		var d := r * (1.05 + 1.0 * pow(_rng.randf(), 1.6))
		var p := Vector3(cos(a), 0, sin(a)) * d
		if near_road.call(a, 0.22) or WorldLayout.walk_dist(p.x + position.x, p.z + position.z) < 1.0:
			continue
		var nm: String = pool.pick_random()
		trees.append([nm, p, _rng.randf() * TAU, tree_k(nm, _rng, 0.9)])
	_scatter(trees, 110.0, true, true)


func _well(p: Vector3) -> void:
	var ring := Models.cyl(1.0, 1.05, 0.9)
	ring.radial_segments = 10
	Models.part(self, ring, _stone, p + Vector3(0, 0.45, 0))
	Models.part(self, Models.cyl(0.8, 0.8, 0.05), Models.mat(Color(0.05, 0.07, 0.08), 0.0, 0.1), p + Vector3(0, 0.85, 0))
	for sx in [-1.0, 1.0]:
		Models.part(self, Models.box(0.15, 2.0, 0.15), _wood_dark, p + Vector3(float(sx) * 0.9, 1.4, 0))
	Models.part(self, Models.box(2.2, 0.15, 1.4), _wood, p + Vector3(0, 2.45, 0))
	_block(p.x, p.z, 1.1)


# ------------------------------------------------------------------ jungle

func _build_jungle() -> void:
	var half := Vector2(float(spec["size"][0]), float(spec["size"][1])) * 0.5
	var trail := WorldLayout.jungle_trail(spec)
	if world.terrain != null:
		world.terrain.paint_areas.append([Rect2(Vector2(position.x, position.z) - half, half * 2.0), WorldTerrain.Tex.FOREST, 0.9])
		for i in trail.size() - 1:
			world.terrain.paint_paths.append([trail[i], trail[i + 1], 1.4])
		for b in spec.get("beasts", []):
			world.terrain.paint_yards.append([Vector2(position.x, position.z) + Vector2(float(b["at"][0]), float(b["at"][1])),
				11.0, WorldTerrain.Tex.DIRT])
	if _day:
		# A wall of big trees everywhere off the trail, undergrowth crowding its edges
		var trees: Array = []
		var under: Array = []
		var big := ["tree/jungle_1", "tree/jungle_2", "tree/jungle_1", "tree/jungle_2", "tree/oak_1", "tree/oak_2"]
		var plants := ["Fern_1", "Plant_1_Big", "Plant_7_Big", "Bush_Common", "Bush_Common_Flowers", "Plant_1", "Clover_2"]
		for i in 900:
			var p := Vector3(_rng.randf_range(-half.x - 30.0, half.x + 30.0), 0, _rng.randf_range(-half.y - 20.0, half.y + 20.0))
			var wd := WorldLayout.walk_dist(p.x + position.x, p.z + position.z)
			if wd < 3.0:
				continue
			if wd < 14.0 and i % 2 == 0:
				under.append([plants.pick_random(), p, _rng.randf() * TAU, _rng.randf_range(0.7, 1.3)])
			elif trees.size() < 180 and wd > 4.5:
				var nm: String = big.pick_random()
				trees.append([nm, p, _rng.randf() * TAU, tree_k(nm, _rng, 1.0 if nm.contains("jungle") else 1.3)])
		_scatter(trees, 90.0, true, true, 0.25)
		_scatter(under, 50.0, false)
	# The beasts in their clearings
	var gi := 0
	for b in spec.get("beasts", []):
		gi += 1
		var p := Vector3(float(b["at"][0]), 0, float(b["at"][1]))
		var u: Unit
		if String(b.get("kind", "brute")) == "drake":
			u = Unit.new()
			u.world = world
			u.setup_mob(String(b["name"]), float(BEAST["hp"]), float(BEAST["armor"]), 1.6, Models.make_dragon(0.45), 4.0, 2.4,
				int(BEAST["level"]), String(BEAST["rank"]), "balanced")   # the drake: a flier, not a brute
			_add_mob(u, BEAST, p, _rng.randf() * TAU, 100 + gi)
		else:
			u = _mob(String(b["name"]), BEAST, BRUTE_LOOK, p, _rng.randf() * TAU, 100 + gi, false, 1.9, "Hammer_Double.fbx")
		var br := u.brain as MobBrain
		br.aggro_radius = 16.0
		br.leash = 40.0
		if String(b.get("kind", "")) == "brute":
			br.nova_every = 10.0
			br.nova_damage = 340.0
		u.nameplate.modulate = Color(1, 0.55, 0.25)
		u.set_meta("unique", true)   # (beasts stay dead)
		beasts[String(b["id"])] = {"unit": u, "words": String(b.get("last_words", "")), "said": false}
	# Smaller wildlife along the trail
	for i in int(spec.get("wildlife", 4)):
		var t := trail[int(float(i + 1) / (int(spec.get("wildlife", 4)) + 1) * (trail.size() - 1))]
		var p := Vector3(t.x - position.x + _rng.randf_range(-2.0, 2.0), 0, t.y - position.z + _rng.randf_range(-2.0, 2.0))
		_whelp(p, _rng.randf() * TAU, 200 + i)
