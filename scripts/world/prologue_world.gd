class_name PrologueWorld
extends WorldRegion
## The prologue's open world in the hub (docs/PROCGEN.md), built from the bake (PrologueData.layout):
##   villages    code-built shells (BuildingGen, aged, palette materials), merged per 48 m patch, made on a
##               worker thread one village at a time, nearest first, so the hero can walk while they appear;
##               kit pieces (doors, windows, signs) as MultiMeshes drawn to 90 m
##   huts        the scenery huts on the long leg
##   trees       the baked trees, fantasy species in their biome's palette, near/shadow/far MultiMeshes
##   water       a flowing ribbon on each river (shaders/river.gdshader), stepping stones at the fords,
##               a stone bridge over the deep river
##   lookouts    a cairn on each mountain's lookout
##   clouds      a ring of cloud round the tallest mountains (MountainClouds)
## Houses, bridge parapets and tree trunks block heroes (HubWorld blockers). Lives at the hub origin, so its
## local coordinates are hub-local.

const PATCH := 48.0
const KIT_END := 90.0
const TREE_PATCH := 96.0
const TREE_NEAR := 110.0
const TREE_FAR := 420.0
const KIT := ["door_arch", "window_shutter", "window_arch", "chimney_cap", "sign"]

var layout: Dictionary
var _queue: Array = []        # village indices still to build, nearest first
var _task := -1               # WorkerThreadPool task building _task_k
var _task_k := -1
var _result: Array = []       # the worker's output for _task_k
var _kit := {}                # "piece|city" → Mesh (made on the main thread)
var _props_task := -1         # WorkerThreadPool task placing the wild and the roadside pieces
var _props: Array = []        # its output: [wild items, way items]
var _groups: Array = []       # [key, [Transform3D]] still to build (a few hundred a frame: no hitch)
var _wild_node: Node3D
var _life: VillageLife
var _amb_before := 0
var _heat_statics: Array = []   # (dev, NPC_DUMP) where this village's standing people are
var _strollers: Array = []   # Strollers, one per village
var _plan := {}            # the village being built: its work sites (WorkSites.plan)
var _ambient: Array = []   # townsfolk (VillageFolk): {def, spot, look, unit}, made only while the hero is near
var _amb_t := 0.0
var folk_off := false     # (dev --perfoff=folk: no townsfolk Units at all)
const AMB_NEAR := 50.0   # townsfolk exist only this close to the hero (cheaper than the 70 m before)
const AMB_FAR := 65.0
const AMB_SHADOW := 25.0 # beyond this their shadows are off
const AMB_FREEZE := 35.0 # beyond this the ones who never move stop animating
var npcs := {}                # npc id -> Unit (the named people of the villages)
var shrines: Array = []       # hub-local Vector2 of each wayside shrine (WorldMap marks them)
var _inns: Array = []         # the walk-in inns built so far (see _build_inn)
var _inn_solids := {}         # inn "at" → its camera-occlusion box (HubWorld solids; off while the hero is inside)
## Named people per village id: [npc id, name, OutfitDye role, idle clip, ring angle (deg), ring distance from the square's centre].
const PEOPLE := {
	# The village cast from docs/STORY.md ("People and how they are linked"): [id, name, look role, idle clip,
	# spot]. Spot: "well" (by the square's well), "inn" / "door" (at the inn's / the next house's door, facing
	# the street), "with:<id>" (a step from that person, the two facing each other: a conversation).
	# Ids are what QuestLog "talk" steps name; "elder" is Marta.
	"millbrook": [["elder", "Elder Marta Greaves", "elder", "Idle_Talking", "well"],
		["odo", "Odo Pike", "farmer", "Idle_Talking", "with:elder"],
		["elsie", "Elsie Brannock", "villager", "Idle_Talking", "door"],
		["tobin", "Tobin Ashby", "villager", "Idle_Talking", "with:elsie"],
		["hal", "Hal Brannock", "farmer", "Fixing_Kneeling", "door"],
		["nan", "Old Nan Hollis", "elder", "Farm_Harvest", "door"]],
	"hollowmere": [["brenna", "Headwoman Brenna Flint", "elder", "Idle_Talking", "well"],
		["lissa", "Lissa Flint", "villager", "Idle_Talking", "with:brenna"],
		["bram", "Bram Cotter", "farmer", "Idle_FoldArms", "door"],
		["agna", "Mother Agna Cotter", "priest", "Farm_Harvest", "door"],
		["garrick", "Sergeant Garrick Slade", "guard", "Idle_FoldArms", "door"],
		["will", "Will Ashby", "villager", "Idle", "door"]],
	"emberleaf": [["rosalind", "Rosalind Thorne", "merchant", "Idle_FoldArms", "inn"],
		["pruett", "Guildmaster Aldous Pruett", "noble", "Idle_Talking", "well"],
		["fenn", "Fenn Pruett", "villager", "Idle_Talking", "with:pruett"],
		["mags", "Mags the Cooper", "merchant", "Fixing_Kneeling", "door"]],
	"glimmerwood": [["seraphine", "Keeper Seraphine Vale", "priest", "Idle_Talking", "well"],
		["ilyra", "Ilyra Vale", "hunter", "Idle_Talking", "with:seraphine"],
		["wick", "Old Wick the Lamplighter", "villager", "Idle", "door"]],
}
const WILD_PATCH := 128.0
const GROUPS_PER_FRAME := 200
## Visibility of the scattered pieces: small plants go first, rocks and roadside pieces carry further
const WILD_SMALL := ["fern", "heather", "toadstools", "reeds", "decor:glowcaps"]
const WILD_NEAR := 75.0
const WILD_FAR := 150.0
const WAY_FAR := 130.0


func build(hub: HubWorld) -> void:
	world = hub
	name = "Prologue"
	_init_materials()
	layout = PrologueData.layout
	daylight = 1.0
	var t0 := Time.get_ticks_msec()
	var cities := {}
	for v in layout["villages"]:
		cities[String(v["city"])] = true
	for b in layout.get("huts", []):
		cities[String(b["city"])] = true
	for c in cities:
		BuildingGen.materials(c)   # (made here: the worker threads only build data)
		for piece in KIT:
			_kit["%s|%s" % [piece, c]] = BuildingGen.kit_mesh(piece, c)
	for v in layout["villages"]:   # the village's decorations and garden crops (VillageThemes)
		var c := String(v["city"])
		for e in v.get("decor", []):
			var key := "%s|%s" % [e[0], c]
			if not _kit.has(key):
				_kit[key] = BuildingGen.kit_mesh(String(e[0]), c, BuildingGen.DECOR)
	_clear_inn_doors()
	_blockers()
	_huts()
	_stairs()
	_rivers()
	_bridges()
	_fords()
	_lookouts()
	MountainClouds.build(self, layout)   # (round the tallest peaks; the snow is painted on the ground: WorldTerrain)
	_trees()
	# The wild and the roadside pieces (WildScatter, WayDecor): placed on a worker thread, built when ready
	var ctl := PrologueData.ground_image("control")
	_props_task = WorkerThreadPool.add_task(func():
		_props = [WildScatter.place(layout, ctl), WayDecor.place(layout)], false, "prologue wild")
	# Villages: nearest to the start first (new heroes start in the first one)
	var from := PrologueData.spawn()
	var order: Array = range(layout["villages"].size())
	order.sort_custom(func(a, b): return Vector2(from.x, from.z).distance_to(layout["villages"][a]["centre"]) \
		< Vector2(from.x, from.z).distance_to(layout["villages"][b]["centre"]))
	_queue = order
	print("[world] prologue set up in %d ms (%d villages queued)" % [Time.get_ticks_msec() - t0, _queue.size()])


## Villages still to build (queued or on a worker thread now).
func pending() -> int:
	return _queue.size() + (1 if _task >= 0 else 0) + (1 if _props_task >= 0 or not _groups.is_empty() else 0)


## The village being built now (for the loading screen).
func building_name() -> String:
	var k := _task_k if _task >= 0 else (int(_queue[0]) if not _queue.is_empty() else -1)
	return String(layout["villages"][k]["name"]) if k >= 0 else "the villages"


## Build the village nearest the hero first, the rest after it.
func start_near(p: Vector3) -> void:
	_queue.sort_custom(func(a, b): return Vector2(p.x, p.z).distance_to(layout["villages"][a]["centre"]) \
		< Vector2(p.x, p.z).distance_to(layout["villages"][b]["centre"]))


func _process(delta: float) -> void:
	if world != null and world.player != null:
		_tick_region(minf(delta, 0.1))   # (quest monsters' corpses and comebacks, quest pickups)
	if _props_task >= 0 and WorkerThreadPool.is_task_completed(_props_task):
		WorkerThreadPool.wait_for_task_completion(_props_task)
		_props_task = -1
		_finish_props()
	if not _groups.is_empty():
		_build_groups(GROUPS_PER_FRAME)
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_finish_village(_task_k, _result)
		_result = []
	if _queue.is_empty():
		return
	_task_k = int(_queue.pop_front())
	_task = WorkerThreadPool.add_task(_village_job.bind(_task_k), false, "prologue village")


func _physics_process(_delta: float) -> void:
	_tick_inns()
	for sc in _strollers:
		(sc as Strollers).step(_delta)
	_tick_ambient(_delta)


func in_area(p: Vector3) -> bool:
	return PrologueData.inside(p.x, p.z) and p.z > WorldLayout.CAUSEWAY_END + 10.0


## A fallen hero gets up beside the bound well, else on the square of the nearest village.
func respawn_point() -> Vector3:
	var bs := bound_spot()
	if bs.x < INF:
		return bs
	var p := world.player.position if world != null and world.player != null else PrologueData.spawn()
	var best := PrologueData.spawn()
	var bd := INF
	for v in layout["villages"]:
		var c: Vector2 = v["centre"]
		var d := Vector2(p.x, p.z).distance_to(c)
		if d < bd:
			bd = d
			best = _square_spot(v)
	return best


# ------------------------------------------------------------------ wells (respawn points)

const WELL_REACH := 4.0       # metres from the well to bind it
const WELL_CLICK_PX := 70.0   # how near the well's screen position a click or hover counts
const WELL_GOLD := Color(1.0, 0.82, 0.35)


## Where a village's hero stands on its square (a little off the well).
func _square_spot(v: Dictionary) -> Vector3:
	var q: Vector2 = v["centre"] + Vector2(4.0, 6.0)
	return Vector3(q.x, PrologueData.walk_y(q.x, q.y), q.y)


## The village id this hero bound (offline, kept per hero in client.cfg), "" if none.
func bound_id() -> String:
	if world == null or world.online or not HeroProgress.active:
		return ""
	var cf := ConfigFile.new()
	cf.load(HeroProgress.path)
	return String(cf.get_value("hero:" + HeroProgress.hero, "well", ""))


## The bound village's index in layout["villages"], -1 if none.
func bound_index() -> int:
	var id := bound_id()
	if id == "":
		return -1
	for i in layout["villages"].size():
		if String(layout["villages"][i]["id"]) == id:
			return i
	return -1


## Beside the bound well (Vector3.INF if no well is bound).
func bound_spot() -> Vector3:
	var k := bound_index()
	return _square_spot(layout["villages"][k]) if k >= 0 else Vector3.INF


## The village whose well is under this screen point (index), -1 if none; offline only.
func well_pick(cam: Camera3D, sp: Vector2) -> int:
	if world == null or world.online or layout.is_empty():
		return -1
	var best := -1
	var bd := WELL_CLICK_PX
	for i in layout["villages"].size():
		var c: Vector2 = layout["villages"][i]["centre"]
		var wp := Vector3(c.x, PrologueData.walk_y(c.x, c.y) + 1.0, c.y)
		if cam.is_position_behind(wp):
			continue
		var d := cam.unproject_position(wp).distance_to(sp)
		if d < bd:
			bd = d
			best = i
	return best


## The hero clicked village k's well: bind it (within WELL_REACH), else "Too far".
func bind_well(k: int) -> void:
	var v: Dictionary = layout["villages"][k]
	var c: Vector2 = v["centre"]
	var pl: Unit = world.player
	if Vector2(pl.position.x, pl.position.z).distance_to(c) > WELL_REACH:
		world.float_text(pl, "Too far", Color(1, 0.6, 0.4), false)
		return
	var cf := ConfigFile.new()
	cf.load(HeroProgress.path)
	cf.set_value("hero:" + HeroProgress.hero, "well", String(v["id"]))
	cf.save(HeroProgress.path)
	var at := Vector3(c.x, PrologueData.walk_y(c.x, c.y), c.y)
	Vfx.light_column(world, at, WELL_GOLD, 4.5, 0.7, 1.4)
	Vfx.sparkles(world, at + Vector3(0, 1.0, 0), WELL_GOLD, 1.1, 36)
	Vfx.star_flash(world, at + Vector3(0, 1.4, 0), WELL_GOLD, 2.2)
	world._say("%s well bound" % String(v["name"]), WELL_GOLD)
	world.float_text(pl, "%s well bound" % String(v["name"]), WELL_GOLD, true)


# ------------------------------------------------------------------ villages

static func _xf(b: Dictionary) -> Transform3D:
	var at: Vector2 = b["at"]
	return Transform3D(Basis(Vector3.UP, float(b.get("yaw", 0.0))), Vector3(at.x, float(b.get("floor_y", 0.0)), at.y))


## (worker thread) Every shell of a village, as surface data per 48 m patch, with its kit details.
func _village_job(k: int) -> void:
	var v: Dictionary = layout["villages"][k]
	var bg := BuildingGen.new(String(v["city"]))
	var patches := {}
	var inns: Array = []
	for b in v["buildings"]:
		if String(b["kind"]) == "inn":   # (built on its own: a walk-in room in layers, see _build_inn)
			var spec: Dictionary = (b as Dictionary).duplicate()
			spec["hollow"] = true
			bg.begin()
			bg.add(spec, _xf(b))
			inns.append([bg.commit_arrays(), bg.details.duplicate(), b])
			continue
		var at: Vector2 = b["at"]
		var key := Vector2i(floori(at.x / PATCH), floori(at.y / PATCH))
		if not patches.has(key):
			patches[key] = []
		patches[key].append(b)
	var out: Array = []
	for key in patches:
		bg.begin()
		for b in patches[key]:
			bg.add((b as Dictionary).duplicate(), _xf(b))
		out.append([bg.commit_arrays(), bg.details.duplicate()])
	out.append(inns)
	_result = out


func _finish_village(k: int, patches: Array) -> void:
	var t0 := Time.get_ticks_msec()
	var v: Dictionary = layout["villages"][k]
	var city := String(v["city"])
	var node := Node3D.new()
	node.name = "Village_" + String(v["id"])
	add_child(node)
	var placed := {}   # "piece|cx|cz" → [Transform3D]
	for inn in patches.pop_back():
		_build_inn(node, inn[0], inn[1], inn[2], v)
	for p in patches:
		var mi := MeshInstance3D.new()
		mi.mesh = BuildingGen.mesh_from(p[0], city)
		node.add_child(mi)
		for dt in p[1]:
			var xf: Transform3D = dt[1]
			var key := "%s|%d|%d" % [dt[0], floori(xf.origin.x / PATCH), floori(xf.origin.z / PATCH)]
			if not placed.has(key):
				placed[key] = []
			placed[key].append(xf)
	for e in v.get("decor", []):   # decorations and crops, grouped per patch like the kit
		var at: Vector2 = e[1]
		var key := "%s|%d|%d" % [e[0], floori(at.x / PATCH), floori(at.y / PATCH)]
		if not placed.has(key):
			placed[key] = []
		placed[key].append(Transform3D(Basis(Vector3.UP, float(e[2])), Vector3(at.x, float(e[3]) - 0.03, at.y)))
	_kit_mmis(node, placed, city)
	_decor_lights(node, v)
	var solo := _village_people(v)
	WorkSites.build(node, _plan, world)
	if _life == null:
		_life = VillageLife.new().setup(world)
		add_child(_life)
	_life.add_village(v, node, placed, solo)
	if not world.online:   # (the quest chains run offline: QuestLog on the island, see main._watch_island)
		_spawn_quest_things(String(v["id"]))
	print("[world] %s built (%d patches, %d ms on the main thread)" % [v["name"], patches.size(), Time.get_ticks_msec() - t0])


# ------------------------------------------------------------------ the walk-in inns

## Hub-local point `out` metres in front of an inn's doorway.
static func _inn_door_out(b: Dictionary, out: float) -> Vector2:
	var p := _xf(b) * Vector3(BuildingGen.inn_door_x(b), 0, float(b["d"]) * 0.5 + out)
	return Vector2(p.x, p.z)


## No decoration in the way in: drop the ones the bake put on the walk from the square to the inn's door.
func _clear_inn_doors() -> void:
	for v in layout["villages"]:
		for b in v["buildings"]:
			if String(b["kind"]) != "inn":
				continue
			var a := _inn_door_out(b, 0.0)
			var e := _inn_door_out(b, 3.5)
			v["decor"] = (v.get("decor", []) as Array).filter(func(it):
				var r := float(VillageThemes.DECOR.get(String(it[0]), [0.5])[0])
				return Geometry2D.get_closest_point_to_segment(it[1], a, e).distance_to(it[1]) > r * 0.8 + 1.5)


## An inn as its layers (BuildingGen "hollow"): the room ("lo"), the floor above and the roof ("up"), each
## ground-floor wall ("w0".."w3") and its knee-high stub ("s0".."s3", hidden until the wall is cut away),
## each with its kit pieces; the hearth's and the counter's lights.
func _build_inn(parent: Node3D, surfaces: Array, dets: Array, b: Dictionary, v: Dictionary) -> void:
	var city := String(v["city"])
	var root := Node3D.new()
	root.name = "Inn"
	parent.add_child(root)
	var layers := {}
	for e in surfaces:
		var ln := String(e[0]).get_slice("^", 1)
		if not layers.has(ln):
			layers[ln] = []
		layers[ln].append(e)
	var nodes := {}
	for ln in ["lo", "up", "w0", "w1", "w2", "w3", "s0", "s1", "s2", "s3"]:
		var n := Node3D.new()
		n.name = ln
		root.add_child(n)
		nodes[ln] = n
		if layers.has(ln):
			var mi := MeshInstance3D.new()
			mi.mesh = BuildingGen.mesh_from(layers[ln], city)
			n.add_child(mi)
		n.visible = not ln.begins_with("s")
	for dt in dets:
		var piece := String(dt[0])
		var key := "%s|%s" % [piece, city]
		if not _kit.has(key):
			_kit[key] = BuildingGen.kit_mesh(piece.trim_prefix("decor:"), city, BuildingGen.DECOR if piece.begins_with("decor:") else BuildingGen.KIT)
		if _kit[key] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = _kit[key]
		mi.transform = dt[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if not piece.begins_with("decor:") else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		Lod.fade(mi, KIT_END)
		(nodes.get(String(dt[2]), nodes["lo"]) as Node3D).add_child(mi)
		var glow: Array = VillageThemes.LIGHTS.get(piece.trim_prefix("decor:"), [])
		if not glow.is_empty():
			_add_light(nodes["lo"], dt[1], [glow[0], glow[1] * 0.8, glow[2], glow[3], glow[4]], _light_cols(city))
	var xf := _xf(b)
	var P := BuildingGen.inn_plan(b, city)
	for l in P["lights"]:
		var info := [Vector3.ZERO, l[1], l[2], "lamp", l[3]]   # (hearth and counter lantern: warm at night)
		_add_light(nodes["lo"], xf * Transform3D(Basis(), l[0] + Vector3(0, BuildingGen.INN_FLOOR, 0)), info, _light_cols(city))
	var normals := [Vector3(0, 0, 1), Vector3(-1, 0, 0), Vector3(0, 0, -1), Vector3(1, 0, 0)]
	var walls: Array = []
	for i in 4:
		var n: Vector3 = normals[i]
		var on := Vector3(n.x * float(P["hx"]), 0, n.z * float(P["hz"]))
		walls.append([nodes["w%d" % i], nodes["s%d" % i], xf * on, xf.basis * n])
	_inns.append({"name": String(v["name"]), "xf": xf, "inv": xf.affine_inverse(), "hx": float(P["hx"]), "hz": float(P["hz"]),
		"up": nodes["up"], "walls": walls, "solid": _inn_solids.get(b["at"]), "inside": false})
	var door := _inn_door_out(b, -2.0)
	print("[world] %s inn: door %s, inside %s" % [v["name"], _inn_door_out(b, 0.0).snapped(Vector2.ONE * 0.01),
		door.snapped(Vector2.ONE * 0.01)])


## A village's light colours ("glow", "crystal", "lamp": VillageThemes.LIGHTS) and how much of a night
## scene it is ("night": its lamps burn brighter and warm, VillageThemes.NIGHT_LIGHT).
func _light_cols(city: String) -> Dictionary:
	var pal := Palettes.city(city)
	var nk := VillageThemes.night(city)
	var glow := Color(pal["accent"][0])
	var t := VillageThemes.of(city)
	var lamp := glow.lerp(Color(String(t["night_lamp"])), nk) if t.has("night_lamp") else glow
	return {"glow": glow, "crystal": Color(pal["cloth"][3]), "lamp": lamp, "night": nk}


## Hero inside an inn: its upper floor and roof go, and so does each wall between the camera and the room
## (a knee-high stub shows where it stands); the camera stops treating the inn as solid.
func _tick_inns() -> void:
	if _inns.is_empty() or world == null or world.player == null:
		return
	var p := world.player.position
	var cam := get_viewport().get_camera_3d()
	for inn in _inns:
		var lp: Vector3 = (inn["inv"] as Transform3D) * p
		var m := 0.0 if inn["inside"] else 0.15
		var inside := absf(lp.x) < float(inn["hx"]) - m and absf(lp.z) < float(inn["hz"]) - m and lp.y > -1.0 and lp.y < 3.0
		if inside != inn["inside"]:
			inn["inside"] = inside
			(inn["up"] as Node3D).visible = not inside
			var sol: Variant = inn["solid"]
			if sol is Array:   # (y range parked far below while inside, so camera_clip never hits it)
				if inside:
					inn["solid_y"] = [sol[4], sol[5]]
					sol[4] = -1e6
					sol[5] = -1e6 + 0.1
				elif inn.has("solid_y"):
					sol[4] = inn["solid_y"][0]
					sol[5] = inn["solid_y"][1]
		for w in inn["walls"]:
			var cut: bool = inside and cam != null and (to_local(cam.global_position) - (w[2] as Vector3)).dot(w[3]) > -0.3
			(w[0] as Node3D).visible = not cut
			(w[1] as Node3D).visible = cut


## A quest NPC (or null). (Same name as PlaceRegion.npc.)
func npc(npc_id: String) -> Unit:
	return npcs.get(npc_id)


## The village's named people (PEOPLE): talkers in pairs facing each other (by the well or at a door), the
## others at a house door facing the street, busy with their own idle (kneeling at work, gathering...).
func _village_people(v: Dictionary) -> Array:
	var c: Vector2 = v["centre"]
	var solo: Array = []   # (people who stand alone: VillageLife lets them wander a little)
	var paired := {}
	var people: Array = (PEOPLE.get(String(v["id"]), []) as Array).duplicate()
	var inn_b := {}
	for b in v["buildings"]:
		if String(b["kind"]) == "inn":
			inn_b = b
			break
	if not inn_b.is_empty() and not people.any(func(e): return String(e[4]) == "inn"):   # (MB14: every bar has a keeper)
		people.append(["innkeeper_" + String(v["id"]), "Innkeeper", "merchant", "Idle_FoldArms", "inn"])
	for e in people:
		if String(e[4]).begins_with("with:"):
			paired[String(e[4]).substr(5)] = true
			paired[String(e[0])] = true
	var taken: Array = []
	var inn_y := {}   # npc id -> y (those standing inside the inn, on its floor boards)
	var spots := {}   # npc id -> Vector2
	var houses: Array = v["buildings"].filter(func(b): return String(b["kind"]) == "house")
	houses.sort_custom(func(x, y): return (x["at"] as Vector2).distance_to(c) < (y["at"] as Vector2).distance_to(c))
	_plan = WorkSites.plan(v, houses)
	var hi := [0]
	for b in v["buildings"]:   # (nobody stands in front of the inn's open door)
		if String(b["kind"]) == "inn":
			taken.append(_inn_door_out(b, 1.2))
	for e in people:
		var id := String(e[0])
		var where := String(e[4])
		var spot := Vector2.INF
		var look := Vector2.INF   # the point the person faces
		var clip := String(e[3])
		if WorkProps.is_work(clip):   # (work happens at a work site, never on the street)
			var slot := WorkSites.take(_plan, WorkProps.kind(clip, String(e[0])))
			if slot.is_empty():
				clip = "Idle_FoldArms"
			else:
				spot = slot["spot"]
				look = slot["look"]
		if spot.x < INF:
			pass
		elif where.begins_with("with:") and spots.has(where.substr(5)):
			var pid := where.substr(5)
			var p: Vector2 = spots[pid]
			spot = _beside(v, p, c, taken)
			look = p
			npcs[pid].rotation.y = _yaw_to(p, spot)   # (the partner turns to face them back)
		elif where == "inn" and not inn_b.is_empty():   # behind the bar, facing the room
			var kp := _keeper_spot(inn_b, String(v["city"]))
			spot = Vector2(kp.x, kp.z)
			look = spot + _front(inn_b) * 4.0
			inn_y[id] = kp.y
		elif where == "well":
			spot = _ring_spot(v, c, 3.2, hash(id), taken)
			look = c
		else:
			var kind := "inn" if where == "inn" else "house"
			var pool: Array = v["buildings"].filter(func(b): return String(b["kind"]) == "inn") if kind == "inn" else houses
			var start: int = 0 if kind == "inn" else hi[0]
			for i in range(start, pool.size()):
				var d := _door_spot(v, pool[i], taken)
				if d.x < INF:
					spot = d
					look = d + _front(pool[i]) * 4.0
					if kind == "house":
						hi[0] = i + 1
					break
		if spot.x == INF:   # (no free door: the square, facing the well)
			spot = _ring_spot(v, c, 6.0, hash(id), taken)
			look = c
		taken.append(spot)
		spots[id] = spot
		var u := Unit.new()
		u.world = world
		var rig := MobRig.new().build(_person_look(String(e[1]), String(e[2])))
		rig.idle_clip = clip
		world.add_child(u)
		u.setup_mob(String(e[1]), 500.0, 0.0, 0.5, rig, 2.25, 1.2)
		u.team = "npc"
		u.role = "npc"
		u.untargetable = true
		u.nameplate.modulate = UITheme.GOLD
		u.nameplate.no_depth_test = false   # (houses and carts hide a name, like anything else)
		if where.begins_with("with:"):
			u.nameplate.offset.y += 70.0   # (two names side by side: lift the second, in screen space, off the first)
		u.position = Vector3(spot.x, float(inn_y.get(id, PrologueData.walk_y(spot.x, spot.y))), spot.y)
		u.rotation.y = _yaw_to(spot, look)
		world._block(spot.x, spot.y, 0.5)
		npcs[id] = u
		if not paired.has(id) and where != "well" and where != "inn" and not WorkProps.is_work(clip):
			solo.append(u)
	_village_folk(v, houses, taken)
	return solo


## Where the keeper stands: behind the bar counter (world x, y = the inn floor, z), in the middle of its length.
static func _keeper_spot(b: Dictionary, city: String) -> Vector3:
	var P := BuildingGen.inn_plan(b, city)
	var co: Array = P["counter"]
	var local := Vector3((float(co[0]) + float(co[1])) * 0.5, BuildingGen.INN_FLOOR, float(co[2]) - 0.75)
	return _xf(b) * local


## A Unit rotation.y that turns a person at `from` to face `to` (units look down their -Z, see Unit.face_point).
static func _yaw_to(from: Vector2, to: Vector2) -> float:
	return atan2(-(to.x - from.x), -(to.y - from.y))


## A building's front (its local +Z, where VillageGen puts the door and the street).
static func _front(b: Dictionary) -> Vector2:
	var yaw := float(b.get("yaw", 0.0))
	return Vector2(sin(yaw), cos(yaw))


## A free spot on the street in front of the building's door (sliding along the wall if a prop is there), or INF.
func _door_spot(v: Dictionary, b: Dictionary, taken: Array) -> Vector2:
	var f := _front(b)
	var side := Vector2(f.y, -f.x)
	var base: Vector2 = (b["at"] as Vector2) + f * (float(b["d"]) * 0.5 + 1.6)
	var door := BuildingGen.inn_door_x(b) if String(b["kind"]) == "inn" else INF
	for off in [0.0, 1.5, -1.5, 3.0, -3.0]:
		if absf(float(off) - door) < BuildingGen.INN_DOOR_W * 0.5 + 1.0:   # (never in the inn's doorway)
			continue
		var q: Vector2 = base + side * float(off)
		if _spot_clear(v, q, taken, 1.0):
			return q
	return Vector2.INF


## A free spot on a ring round `c`, starting at an angle from `sd` and turning round.
func _ring_spot(v: Dictionary, c: Vector2, dist: float, sd: int, taken: Array) -> Vector2:
	var a0 := float(absi(sd) % 360) * PI / 180.0
	for ring in 6:
		for k in 16:
			var a := a0 + TAU * k / 16.0
			var q := c + Vector2(cos(a), sin(a)) * (dist + ring * 1.0)
			if _spot_clear(v, q, taken, 1.0):
				return q
	return c + Vector2(cos(a0), sin(a0)) * dist


## A conversation partner's spot: 1.7 m from `p`, tried first on the side away from the square's centre.
func _beside(v: Dictionary, p: Vector2, c: Vector2, taken: Array) -> Vector2:
	var out := (p - c).normalized() if p.distance_to(c) > 0.1 else Vector2.RIGHT
	var others := taken.filter(func(t): return (t as Vector2).distance_to(p) > 0.1)
	for k in 12:
		var a := ((k + 1) >> 1) * (1 if k % 2 == 0 else -1) * TAU / 12.0
		var q := p + out.rotated(a) * 1.7
		if _spot_clear(v, q, others, 1.0):
			return q
	return p + out * 1.7


static var _ring_tex: GradientTexture2D

## Q2.2d: the watchers of a sneak step: a guard stands at each (facing `face`, arms folded) with a faint red vision ring
## on the ground (a decal: follows the hills). `list` = [{"pos": Vector3, "radius": float}]. Free the returned node to remove them.
func make_watchers(list: Array, face: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Watchers"
	world.add_child(root)
	if _ring_tex == null:
		_ring_tex = GradientTexture2D.new()
		var gr := Gradient.new()
		gr.offsets = PackedFloat32Array([0.0, 0.84, 0.89, 0.93, 0.98])
		gr.colors = PackedColorArray([Color(1, 1, 1, 0.1), Color(1, 1, 1, 0.14), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.0)])
		_ring_tex.gradient = gr
		_ring_tex.fill = GradientTexture2D.FILL_RADIAL
		_ring_tex.fill_from = Vector2(0.5, 0.5)
		_ring_tex.fill_to = Vector2(1.0, 0.5)
		_ring_tex.width = 128
		_ring_tex.height = 128
	var i := 0
	for w in list:
		var pos: Vector3 = w["pos"]
		var r := float(w["radius"])
		var y := PrologueData.walk_y(pos.x, pos.z)
		var u := Unit.new()
		u.world = world
		var rig := MobRig.new().build(_person_look("Watcher%d" % i, "guard"))
		rig.idle_clip = "Idle_FoldArms"
		root.add_child(u)
		u.setup_mob("Watcher", 500.0, 0.0, 0.5, rig, 2.25, 1.2)
		u.team = "npc"
		u.role = "npc"
		u.untargetable = true
		u.nameplate.visible = false
		u.position = Vector3(pos.x, y, pos.z)
		u.rotation.y = _yaw_to(Vector2(pos.x, pos.z), Vector2(face.x, face.z))
		var dc := Decal.new()
		dc.size = Vector3(r * 2.2, 12.0, r * 2.2)
		dc.texture_albedo = _ring_tex
		dc.modulate = Color(1.0, 0.28, 0.18, 0.7)
		dc.position = Vector3(pos.x, y, pos.z)
		root.add_child(dc)
		i += 1
	return root


func _person_look(nm: String, role: String) -> Dictionary:
	if not CharModel.dressed_available():
		return {"race": "Elf_Male", "outfit": "Peasant", "opts": {"tint": Color(0.55, 0.5, 0.72),
			"cloth_tex": "T_Peasant_2_BaseColor.png"}}
	return OutfitDye.npc(role if OutfitDye.ROLES.has(role) else "villager", hash(nm))


## The clear walkable spot nearest `q` in or round village `v` (rings 1.5 m apart, out to 30 m), else `q`.
static func clear_spot(v: Dictionary, q: Vector2) -> Vector2:
	if _spot_clear(v, q, [], 1.5):
		return q
	for ring in range(1, 21):
		var n := 8 + ring * 4
		for k in n:
			var a := TAU * k / n
			var p := q + Vector2(cos(a), sin(a)) * ring * 1.5
			if _spot_clear(v, p, [], 1.5):
				return p
	return q


## Clear of the village's houses (their footprint plus `pad`), decorations and the people already placed.
static func _spot_clear(v: Dictionary, q: Vector2, taken: Array, pad := 2.0) -> bool:
	for b in v["buildings"]:
		var yaw := float(b.get("yaw", 0.0))
		var rel: Vector2 = q - (b["at"] as Vector2)
		var lx := rel.x * cos(yaw) - rel.y * sin(yaw)
		var lz := rel.x * sin(yaw) + rel.y * cos(yaw)
		if absf(lx) < float(b["w"]) * 0.5 + pad and absf(lz) < float(b["d"]) * 0.5 + pad:
			return false
	for e in v.get("decor", []):
		if (e[1] as Vector2).distance_to(q) < 1.5:
			return false
	for t in taken:
		if (t as Vector2).distance_to(q) < 2.5:
			return false
	return PrologueData.walkable(q.x, q.y)


## The wild and the roadside pieces: MultiMeshes per piece, palette and 96 m patch (drawn to WILD_NEAR /
## WILD_FAR / WAY_FAR), the solid ones blocking heroes, lights on the shrines and crystals.
func _finish_props() -> void:
	var t0 := Time.get_ticks_msec()
	var node := Node3D.new()
	node.name = "Wild"
	add_child(node)
	var groups := {}   # "dir|piece|material key|cx|cz" → [Transform3D]
	var counts := [0, 0]
	for set_k in 2:
		for e in _props[set_k]:
			var xf: Transform3D = e[2]
			var key := "%d|%s|%s|%s|%d|%d" % [set_k, e[1], e[0], e[3], floori(xf.origin.x / WILD_PATCH), floori(xf.origin.z / WILD_PATCH)]
			if not groups.has(key):
				groups[key] = []
			groups[key].append(xf)
			counts[set_k] += 1
			_prop_blocker(xf, e[4])
			if set_k == 1 and String(e[0]).begins_with("shrine_"):
				shrines.append(Vector2(xf.origin.x, xf.origin.z))
			if set_k == 1 and WayDecor.LIGHTS.has(String(e[0])):
				var pal := Palettes.city(String(e[3]).get_slice("@", 0))
				_add_light(node, xf, WayDecor.LIGHTS[String(e[0])], {"glow": pal["accent"][0], "crystal": pal["cloth"][3]})
	for key in groups:
		_groups.append([key, groups[key]])
	_wild_node = node
	print("[world] the wild: %d props, the roads: %d pieces, %d groups (%d ms on the main thread)" % [counts[0], counts[1],
		groups.size(), Time.get_ticks_msec() - t0])
	_props = []


func _build_groups(n: int) -> void:
	for _i in mini(n, _groups.size()):
		var g: Array = _groups.pop_back()
		var parts := String(g[0]).split("|")
		var way := parts[0] == "1"
		var piece := parts[2]
		var mkey := "%s|%s|%s" % [parts[1], piece, parts[3]]
		if not _kit.has(mkey):
			_kit[mkey] = BuildingGen.kit_mesh(piece.trim_prefix("decor:"), parts[3], parts[1])
		var km: Mesh = _kit[mkey]
		if km == null:
			continue
		var xfs: Array = g[1]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = km
		mm.instance_count = xfs.size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, xfs[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		var shadow := (way and not "fence" in piece and not "wall" in piece) or piece in WildScatter.SHADOW
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(mmi, WAY_FAR if way else (WILD_NEAR if piece in WILD_SMALL else WILD_FAR))
		_wild_node.add_child(mmi)


func _prop_blocker(xf: Transform3D, blk: Variant) -> void:
	if blk is Array:
		world._block_line(Vector3(blk[0].x, 0, blk[0].y), Vector3(blk[1].x, 0, blk[1].y), float(blk[2]))
	elif float(blk) > 0.0:
		world._block(xf.origin.x, xf.origin.z, float(blk))
	elif float(blk) < 0.0:   # a fence: a line along its 3 m run (local +X)
		var tip := xf * Vector3(VillageDecor.FENCE, 0, 0)
		world._block_line(xf.origin, tip, 0.25)


## A dim pool of light at every lamp, brazier and glowing crystal (VillageThemes.LIGHTS), in the village
## palette's colours; brighter, wider and warm in a night village (Glimmerwood). No shadows, short ranges,
## faded out with distance: clustered lights stay cheap.
const LIGHT_FADE := 45.0


func _decor_lights(node: Node3D, v: Dictionary) -> void:
	var cols := _light_cols(String(v["city"]))
	var n := 0
	for e in v.get("decor", []):
		var info: Array = VillageThemes.LIGHTS.get(String(e[0]), [])
		if info.is_empty():
			continue
		var at: Vector2 = e[1]
		var xf := Transform3D(Basis(Vector3.UP, float(e[2])), Vector3(at.x, float(e[3]), at.y))
		_add_light(node, xf, info, cols)
		n += 1
	if n > 0:
		print("[world] %s: %d decoration lights" % [v["name"], n])


func _add_light(node: Node3D, xf: Transform3D, info: Array, cols: Dictionary) -> void:
	var l := OmniLight3D.new()
	l.position = xf * (info[0] as Vector3)
	var nk := float(cols.get("night", 0.0))
	var N := VillageThemes.NIGHT_LIGHT
	l.omni_range = float(info[1]) * lerpf(1.0, float(N["range"]), nk)
	l.omni_attenuation = lerpf(1.4, float(N["attenuation"]), nk)
	l.light_energy = float(info[2]) * lerpf(1.0, float(N["energy"]), nk)
	l.light_color = cols[String(info[3])]
	l.light_specular = lerpf(0.15, float(N["specular"]), nk)
	l.shadow_enabled = false
	l.distance_fade_enabled = true
	l.distance_fade_begin = LIGHT_FADE
	l.distance_fade_length = 15.0
	node.add_child(l)
	if info.size() > 4 and String(info[4]) != "":
		_decor_fx(node, String(info[4]), l.position, l.light_color)


## A light's few particles, faint and slow (seen up close only).
func _decor_fx(node: Node3D, kind: String, at: Vector3, c: Color) -> void:
	var clear := Color(c.r, c.g, c.b, 0.0)
	var o := {}
	match kind:
		"motes":     # dust and moths in the lamplight
			o = {"amount": 3, "lifetime": 3.2, "vmin": 0.05, "vmax": 0.18, "spread": 180.0, "sphere": 0.4, "size": 0.07,
				"gravity": Vector3(0, 0.03, 0), "damping": 0.05, "colors": [clear, c, clear]}
		"embers":    # sparks lifting off the coals
			o = {"amount": 6, "lifetime": 1.8, "vmin": 0.45, "vmax": 0.95, "spread": 14.0, "sphere": 0.25, "size": 0.07,
				"gravity": Vector3(0, 0.15, 0), "colors": [Color(1, 0.9, 0.6, 0.9), c, clear], "tangential": 0.3}
		"sparkle":   # glints on the crystal
			o = {"amount": 3, "lifetime": 2.2, "vmin": 0.02, "vmax": 0.12, "spread": 180.0, "sphere": 0.45, "size": 0.14,
				"tex": "star", "spin": 90.0, "colors": [clear, Color(1, 1, 1, 0.9), c, clear]}
		"spores":    # spores drifting up off the caps
			o = {"amount": 4, "lifetime": 4.5, "vmin": 0.04, "vmax": 0.12, "spread": 60.0, "sphere": 0.8, "size": 0.06,
				"gravity": Vector3(0, 0.02, 0), "colors": [clear, c, clear]}
		_:
			return
	o["one_shot"] = false
	var p := Vfx.emitter(o)
	p.position = at
	p.visibility_aabb = AABB(Vector3(-2, -1.5, -2), Vector3(4, 5, 4))
	p.visibility_range_end = 40.0
	p.visibility_range_end_margin = 6.0
	p.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	node.add_child(p)


func _kit_mmis(node: Node3D, placed: Dictionary, city: String) -> void:
	for key in placed:
		var km: Mesh = _kit.get("%s|%s" % [String(key).get_slice("|", 0), city])
		if km == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = km
		mm.instance_count = placed[key].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, placed[key][i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(mmi, KIT_END)
		node.add_child(mmi)


## Houses (and huts, towers, wells) are solid: a capsule along each one's long side.
func _blockers() -> void:
	var all: Array = layout.get("huts", []).duplicate()
	for v in layout["villages"]:
		all.append_array(v["buildings"])
	for b in all:
		var at: Vector2 = b["at"]
		var yaw := float(b.get("yaw", 0.0))
		var w := float(b["w"])
		var d := float(b["d"])
		# The camera can't see through it either: walls to the ridge (a box round the whole house)
		var fy := float(b.get("floor_y", PrologueData.height(at.x, at.y)))
		var top := fy + int(b.get("floors", 1)) * BuildingGen.STOREY + minf(w, d) * 0.5 * float(b.get("pitch", 1.1)) + 0.4
		if String(b["kind"]) == "tower":
			top += minf(w, d) * 0.9
		elif String(b["kind"]) == "well":
			top = fy + 3.0
		world.add_solid(at, yaw, w + 0.8, d + 0.8, fy - float(b.get("plinth", 0.5)), top)
		if String(b["kind"]) == "inn":   # walk-in: its walls (the doorway open) and furniture block, not the whole
			_inn_solids[at] = world._solids.back()
			var ixf := _xf(b)
			for e in BuildingGen.inn_plan(b)["blocks"]:
				var p0: Vector2 = e[0]
				var p1: Vector2 = e[1]
				world._block_line(ixf * Vector3(p0.x, 0, p0.y), ixf * Vector3(p1.x, 0, p1.y), float(e[2]))
			continue
		if String(b["kind"]) in ["well", "tower"]:
			world._block(at.x, at.y, w * 0.5 + 0.1)
			continue
		var ax := Vector2(cos(yaw), -sin(yaw))
		var az := Vector2(sin(yaw), cos(yaw))
		var along := ax if w >= d else az
		var half := absf(w - d) * 0.5
		var a := at - along * half
		var e := at + along * half
		world._block_line(Vector3(a.x, 0, a.y), Vector3(e.x, 0, e.y), minf(w, d) * 0.5 + 0.1)
	# Decorations that stand in the way: a disc each; fences a line along their 3 m run
	for v in layout["villages"]:
		for e in v.get("decor", []):
			var info: Array = VillageThemes.DECOR.get(String(e[0]), [0.5, "door", false])
			if not bool(info[2]):
				continue
			var at: Vector2 = e[1]
			if String(info[1]) == "fence":
				var yaw := float(e[2])
				var tip := at + Vector2(cos(yaw), -sin(yaw)) * VillageDecor.FENCE
				world._block_line(Vector3(at.x, 0, at.y), Vector3(tip.x, 0, tip.y), 0.25)
			else:
				world._block(at.x, at.y, float(info[0]) * 0.8)


func _huts() -> void:
	var by_city := {}
	for b in layout.get("huts", []):
		var c := String(b["city"])
		if not by_city.has(c):
			by_city[c] = []
		by_city[c].append(b)
	for c in by_city:
		var bg := BuildingGen.new(c)
		bg.begin()
		for b in by_city[c]:
			bg.add((b as Dictionary).duplicate(), _xf(b))
		var mi := MeshInstance3D.new()
		mi.name = "Huts_" + c
		mi.mesh = bg.commit()
		add_child(mi)
		var placed := {}
		for dt in bg.details:
			var key := "%s|0|0" % dt[0]
			if not placed.has(key):
				placed[key] = []
			placed[key].append(dt[1])
		_kit_mmis(self, placed, c)


## A stone step every metre where a road is steeper than a ramp should be (as the city POC).
func _stairs() -> void:
	var bg := BuildingGen.new(String(layout["villages"][0]["city"]))
	bg.begin()
	bg.use("stone")
	var any := false
	for r in layout["roads"]:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var st: PackedByteArray = r["stair"]
		var hw := float(r["hw"])
		for k in range(1, pts.size() - 1):
			if st[k] == 0:
				continue
			any = true
			var tg := (pts[k + 1] - pts[k - 1]).normalized()
			var side := Vector3(-tg.y, 0, tg.x) * hw * 0.85
			var y := ys[k] + 0.12
			bg.cuboid(Vector3(pts[k].x, y - 0.45, pts[k].y), side, Vector3(0, 0.45, 0), Vector3(tg.x, 0, tg.y) * 0.52, 0.5)
	if any:
		var mi := MeshInstance3D.new()
		mi.name = "Stairs"
		mi.mesh = bg.commit()
		add_child(mi)


# ------------------------------------------------------------------ trees

func _trees() -> void:
	var t0 := Time.get_ticks_msec()
	var groups := {}
	var trunk_r: Dictionary = HubWorld.TRUNK
	var cleared := AreaDress.areas()   # (the corrupted monster areas are clearings)
	for e in layout.get("trees", []):
		var p: Vector3 = e[1]
		var skip := false
		for ar in cleared:
			if Vector2(p.x, p.z).distance_to(ar[0]) < float(ar[1]) * 1.1:
				skip = true
				break
		if skip:
			continue
		var key := "%s|%s|%d|%d" % [e[0], e[4], floori(p.x / TREE_PATCH), floori(p.z / TREE_PATCH)]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(Basis(Vector3.UP, float(e[2])).scaled(Vector3.ONE * float(e[3])), p))
		var species := String(e[0]).substr(5).get_slice("_", 0)
		var r := float(trunk_r.get(species, 0.4)) * float(e[3])
		world._trunks.append([Vector2(p.x, p.z), Vector2(p.x, p.z), r])
		world.all_trees.append([Vector2(p.x, p.z), float(e[3]), String(e[0])])
	var n := 0
	for key in groups:
		var nm := String(key).get_slice("|", 0)
		var biome := String(key).get_slice("|", 1)
		var info := SettlementGround.tree_mesh(nm, biome)
		var full := _mmi(info[0], info[1], groups[key])
		full.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(full, TREE_NEAR)
		var sh := _mmi(WorldRegion._nat_mesh(nm + "_shadow")[0], info[1], groups[key])
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		sh.visibility_range_end = 60.0
		var far := _mmi(SettlementGround.tree_mesh(nm + "_far", biome)[0], info[1], groups[key])
		far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Lod.fade(far, TREE_FAR, 0.0, 25.0)
		far.visibility_range_begin = TREE_NEAR - Lod.FADE
		far.visibility_range_begin_margin = 0.5
		n += 1
	print("[world] prologue trees: %d in %d groups (%d ms)" % [layout.get("trees", []).size(), n, Time.get_ticks_msec() - t0])


func _mmi(mesh: Mesh, inner: Transform3D, xforms: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for k in xforms.size():
		mm.set_instance_transform(k, (xforms[k] as Transform3D) * inner)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)
	return mmi


# ------------------------------------------------------------------ water, bridges, fords, lookouts

## A ribbon of water along each river, a little wider than the bed (its edges tuck under the banks). One
## system for rivers and their branches (brooks, PrologueGen._branch): the same mesh, river.gdshader and
## palette (a branch takes its parent's), registered with WaterFx so heroes wade it. Where a branch leaves or
## rejoins its parent it starts inside the parent's water and fades in across the parent's edge (vertex
## alpha), so the two surfaces blend with no seam; both stand at the same level there (PrologueGen._levels).
func _rivers() -> void:
	var all: Array = layout.get("rivers", [])
	for r in all:
		var pts: PackedVector2Array = r["pts"]
		var ys: PackedFloat32Array = r["y"]
		var hws: PackedFloat32Array = r["hw"]
		if pts.size() < 2:
			continue
		var branch: bool = r.has("parent")
		var par: Dictionary = all[int(r["parent"])] if branch else r
		var tuck := 0.45 if branch else 0.7
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var dist := 0.0
		var prev: Array = []
		var wsum := 0.0
		for k in pts.size():
			var tg := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var nrm := Vector2(-tg.y, tg.x)
			var w := hws[k] + tuck   # (tucks just under the banks)
			wsum += w * 2.0
			if k > 0:
				dist += pts[k].distance_to(pts[k - 1])
			var y := ys[k] + 0.03
			var l := Vector3(pts[k].x + nrm.x * w, y, pts[k].y + nrm.y * w)
			var rr := Vector3(pts[k].x - nrm.x * w, y, pts[k].y - nrm.y * w)
			var cur := [l, rr, dist, tg, _fade_in(r, par, Vector2(l.x, l.z)), _fade_in(r, par, Vector2(rr.x, rr.z))]
			if not prev.is_empty():
				for q in [[prev[0], 0.0, prev[2], prev[3], prev[4]], [prev[1], 1.0, prev[2], prev[3], prev[5]], [rr, 1.0, dist, tg, cur[5]],
						[prev[0], 0.0, prev[2], prev[3], prev[4]], [rr, 1.0, dist, tg, cur[5]], [l, 0.0, dist, tg, cur[4]]]:
					st.set_normal(Vector3.UP)
					st.set_color(Color(1, 1, 1, q[4]))
					st.set_uv(Vector2(q[1], q[2]))
					st.set_uv2(q[3])   # (downstream direction: the shader turns its ripples with it)
					st.add_vertex(q[0])
			prev = cur
		var mi := MeshInstance3D.new()
		mi.name = "River_%s" % r["kind"]
		mi.mesh = st.commit()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/river.gdshader")
		m.set_shader_parameter("noise_tex", Vfx.noise_tex())
		m.set_shader_parameter("normal_tex", WaterFx.normal_tex())
		var pp: PackedVector2Array = par["pts"]
		var pal := Palettes.biome(_biome_near(pp[pp.size() / 2]))
		m.set_shader_parameter("shallow", pal["water"][1])
		m.set_shader_parameter("deep", pal["water"][0])
		m.set_shader_parameter("width", wsum / pts.size())
		m.set_shader_parameter("speed", 1.0 if String(r["kind"]) == "deep" else (1.2 if branch else 1.6))
		m.set_shader_parameter("foam_depth", 0.4 if branch else 1.0)   # (a brook is shallow all over: foam only at the very edge)
		mi.material_override = m
		add_child(mi)
		var wy := PackedFloat32Array()
		var ww := PackedFloat32Array()
		for k in pts.size():
			wy.append(ys[k] + 0.03)
			ww.append(hws[k] + tuck)
		world.water_fx.add_river(pts, wy, ww)
		world.water_fx.add_material(m)


## A branch's ribbon opacity at point p: 0 inside its parent's water, 1 once past the parent's edge (where the
## parent's own ribbon ends), so the branch fades in across the bank opening. 1 for a plain river.
func _fade_in(r: Dictionary, par: Dictionary, p: Vector2) -> float:
	if not r.has("parent"):
		return 1.0
	var pp: PackedVector2Array = par["pts"]
	var phw: PackedFloat32Array = par["hw"]
	var a := 1.0
	for k0 in [int(r["from_k"]), int(r["to_k"])]:
		if k0 < 0:
			continue
		for k in range(maxi(k0 - 12, 0), mini(k0 + 13, pp.size())):
			a = minf(a, smoothstep(phw[k] - 1.0, phw[k] + 0.7, p.distance_to(pp[k])))
	return a


func _biome_near(p: Vector2) -> String:
	var best := "hills"
	var bd := INF
	for v in layout["villages"]:
		var d := p.distance_to(v["centre"])
		if d < bd:
			bd = d
			best = String(v["biome"])
	return best


func _city_near(p: Vector2) -> String:
	var best := String(layout["villages"][0]["city"])
	var bd := INF
	for v in layout["villages"]:
		var d := p.distance_to(v["centre"])
		if d < bd:
			bd = d
			best = String(v["city"])
	return best


## A stone bridge over the deep river: a humped deck from bank to bank, low parapets, and a spandrel
## wall down to an arch over the water. Heroes walk the deck (PrologueData.walk_y); the parapets block.
func _bridges() -> void:
	for br in layout.get("bridges", []):
		if String(br.get("style", "stone")) == "plank":
			_plank_bridge(br)
			continue
		var a: Vector2 = br["a"]
		var b: Vector2 = br["b"]
		var hw := float(br["hw"])
		var y0 := float(br["y0"])
		var y1 := float(br["y1"])
		var length := a.distance_to(b)
		var dir := (b - a) / maxf(length, 0.01)
		var side := Vector2(-dir.y, dir.x)
		var bg := BuildingGen.new(_city_near((a + b) * 0.5))
		bg.begin()
		bg.use("stone")
		var water := INF
		for r in layout.get("rivers", []):
			if String(r["kind"]) == "deep":
				var pts: PackedVector2Array = r["pts"]
				for k in range(0, pts.size(), 2):
					if pts[k].distance_to((a + b) * 0.5) < 30.0:
						water = minf(water, float(r["y"][k]))
		if water == INF:
			water = minf(y0, y1) - 2.5
		var steps := maxi(int(length / 1.0), 2)
		var hump := PrologueData.deck_hump(length)
		for s in steps:
			var f := (s + 0.5) / steps
			var p := a + dir * length * f
			var y := lerpf(y0, y1, f) + hump * sin(PI * f)
			var c3 := Vector3(p.x, y, p.y)
			var ax := Vector3(dir.x, 0, dir.y) * (length / steps * 0.5 + 0.02)
			var az := Vector3(side.x, 0, side.y)
			bg.cuboid(c3 + Vector3(0, -0.22, 0), ax, Vector3(0, 0.22, 0), az * hw, 0.55)           # deck
			for sg in [-1.0, 1.0]:                                                               # parapets
				bg.cuboid(c3 + az * float(sg) * (hw - 0.2) + Vector3(0, 0.45, 0), ax, Vector3(0, 0.45, 0), az * 0.22, 0.5)
			# Spandrel down to the arch (a half ellipse over the water) or into the bank
			var ground := PrologueData.height(p.x, p.y)
			var arch := water + (y - 0.6 - water) * sqrt(maxf(1.0 - pow(2.0 * f - 1.0, 2.0), 0.0))
			var bottom := minf(maxf(arch, ground - 0.8), y - 0.6)
			if y - 0.44 - bottom > 0.05:
				var hh := (y - 0.44 - bottom) * 0.5
				bg.cuboid(Vector3(p.x, bottom + hh, p.y), ax, Vector3(0, hh, 0), az * (hw - 0.05), 0.42)
		var mi := MeshInstance3D.new()
		mi.name = "Bridge"
		mi.mesh = bg.commit()
		add_child(mi)
		for sg in [-1.0, 1.0]:
			var o := side * float(sg) * (hw - 0.2)
			world._block_line(Vector3(a.x + o.x, 0, a.y + o.y), Vector3(b.x + o.x, 0, b.y + o.y), 0.25)


## A plank footbridge over a brook (PrologueGen._footbridge): square across the water, its ends resting on the
## ground past each bank. Two stringers under cross planks (a slight hump, as PrologueData.bridge_y walks it);
## posts planted in the ground (in the bed mid-stream) every ~1.6 m along both sides, a hand rail and a knee
## rail running post centre to post centre so every joint meets. The rails block like the stone parapets.
func _plank_bridge(br: Dictionary) -> void:
	var a: Vector2 = br["a"]
	var b: Vector2 = br["b"]
	var hw := float(br["hw"])
	var y0 := float(br["y0"])
	var y1 := float(br["y1"])
	var hump := float(br.get("hump", 0.12))
	var length := a.distance_to(b)
	var dir := (b - a) / maxf(length, 0.01)
	var side := Vector2(-dir.y, dir.x)
	var d3 := Vector3(dir.x, 0, dir.y)
	var s3 := Vector3(side.x, 0, side.y)
	var deck := func(f: float) -> float: return lerpf(y0, y1, f) + hump * sin(PI * f)
	var bg := BuildingGen.new(_city_near((a + b) * 0.5))
	bg.begin()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(a.x * 13.0 + a.y * 7.0)
	# cross planks, end to end from bank to bank (deck surface = deck(f))
	bg.use("plank")
	var n := maxi(int(length / 0.34), 3)
	for i in n:
		var f := (i + 0.5) / n
		var p := a + dir * length * f
		var y: float = deck.call(f) - 0.05
		var w := hw - rng.randf_range(0.0, 0.08)
		bg.cuboid(Vector3(p.x, y, p.y) + s3 * rng.randf_range(-0.04, 0.04), d3 * (length / n * 0.5 - 0.015), Vector3(0, 0.05, 0), s3 * w, 0.6)
	# stringers under the planks, a segment per plank pair so they follow the hump; their ends sit on the ground
	bg.use("timber")
	var m := maxi(n / 2, 2)
	for sg in [-1.0, 1.0]:
		for i in m:
			var f0 := float(i) / m
			var f1 := float(i + 1) / m
			var p0 := a + dir * length * f0 + side * float(sg) * (hw - 0.22)
			var p1 := a + dir * length * f1 + side * float(sg) * (hw - 0.22)
			var q0 := Vector3(p0.x, deck.call(f0) - 0.2, p0.y)
			var q1 := Vector3(p1.x, deck.call(f1) - 0.2, p1.y)
			bg.cuboid((q0 + q1) * 0.5, (q1 - q0) * 0.5 + d3 * 0.03, Vector3(0, 0.1, 0), s3 * 0.09, 0.6)
	# posts both sides, planted 0.35 m into the ground or the bed, up to rail height; rails post to post
	var np := maxi(int(ceilf(length / 1.6)), 2)
	for sg in [-1.0, 1.0]:
		var tops: Array = []
		var knees: Array = []
		for i in np + 1:
			var f := float(i) / np
			var p := a + dir * length * f + side * float(sg) * (hw + 0.06)
			var dy: float = deck.call(f)
			var foot := minf(PrologueData.height(p.x, p.y), dy - 0.3) - 0.35
			var top := dy + 0.95
			bg.cuboid(Vector3(p.x, (foot + top) * 0.5, p.y), d3 * 0.07, Vector3(0, (top - foot) * 0.5, 0), s3 * 0.07, 0.6)
			tops.append(Vector3(p.x, top - 0.06, p.y))
			knees.append(Vector3(p.x, dy + 0.45, p.y))
		for rail in [tops, knees]:
			for i in np:
				var r0: Vector3 = rail[i]
				var r1: Vector3 = rail[i + 1]
				bg.cuboid((r0 + r1) * 0.5 + s3 * float(sg) * 0.06, (r1 - r0) * 0.5, Vector3(0, 0.045, 0), s3 * 0.035, 0.6)
	var mi := MeshInstance3D.new()
	mi.name = "Footbridge"
	mi.mesh = bg.commit()
	add_child(mi)
	for sg in [-1.0, 1.0]:
		var o := side * float(sg) * (hw + 0.06)
		world._block_line(Vector3(a.x + o.x, 0, a.y + o.y), Vector3(b.x + o.x, 0, b.y + o.y), 0.2)


## Stepping stones across each ford, beside the road's line through the water.
func _fords() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var stones: Array = []
	for f in layout.get("fords", []):
		var at: Vector2 = f["at"]
		var dir: Vector2 = f["dir"]
		var side := Vector2(-dir.y, dir.x)
		var hw := float(f["hw"])
		var y := float(f["y"])
		var s := -hw - 0.4
		while s <= hw + 0.4:
			var q := at + dir * s + side * (1.6 + rng.randf_range(-0.25, 0.25))
			var gy := PrologueData.height(q.x, q.y)
			stones.append(["env/border_stone_%d" % rng.randi_range(1, 3), Vector3(q.x, maxf(y + 0.12 - gy, 0.0) - 0.15, q.y),
				rng.randf() * TAU, rng.randf_range(1.5, 1.9)])
			s += rng.randf_range(1.1, 1.4)
	if not stones.is_empty():
		_scatter(stones, 70.0, false)


## A cairn of rough stones on each lookout ledge.
func _lookouts() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var bg := BuildingGen.new("hollowmere")
	bg.begin()
	bg.use("stone")
	for lk in layout.get("lookouts", []):
		var at: Vector2 = lk["at"]
		var face: Vector2 = lk["face"]
		var c := at - face * 3.0
		var y := PrologueData.height(c.x, c.y)
		var sz := 0.75
		for k in 5:
			var hh := sz * 0.45
			var yaw := rng.randf() * TAU
			var ax := Vector3(cos(yaw), 0, sin(yaw))
			var az := Vector3(-ax.z, 0, ax.x)
			bg.cuboid(Vector3(c.x + rng.randf_range(-0.08, 0.08), y + hh, c.y + rng.randf_range(-0.08, 0.08)),
				ax * sz, Vector3(0, hh, 0), az * sz * rng.randf_range(0.8, 1.0), 0.4 + 0.05 * k)
			y += hh * 2.0 - 0.04
			sz *= 0.78
		world._block(c.x, c.y, 1.0)
	var mi := MeshInstance3D.new()
	mi.name = "Cairns"
	mi.mesh = bg.commit()
	add_child(mi)


# ------------------------------------------------------------------ townsfolk

## Places the village's unnamed townsfolk (VillageFolk): each household at its house's door (a couple chatting side
## by side), the rest on the street. Their Units are made when the hero comes near (_tick_ambient).
func _village_folk(v: Dictionary, houses: Array, taken: Array) -> void:
	var c: Vector2 = v["centre"]
	var folk := VillageFolk.folk(String(v["id"]), (v["buildings"] as Array).size(), PEOPLE.get(String(v["id"]), []).size())
	var names := {}
	for e in PEOPLE.get(String(v["id"]), []):
		names[String(e[0])] = String(e[1])
	for p in folk:
		names[String(p["id"])] = String(p["name"])
	print("[folk] %s: %d named + %d townsfolk" % [v["name"], PEOPLE.get(String(v["id"]), []).size(), folk.size()])
	var door_of := {}   # household → [door spot of its first member, house]
	var rings := 0
	_amb_before = _ambient.size()
	var want_walk := int(folk.size() * 0.45)
	var sim := Strollers.make(v, want_walk)
	_strollers.append(sim)
	var sk := 0
	for p in folk:
		var spot := Vector2.INF
		var look := Vector2.INF
		var hi := (int(p["house"]) * houses.size() / maxi(int(folk.back()["house"]) + 1, 1)) % maxi(houses.size(), 1)   # (spread over all the houses, not just the inner ones)
		var idle := String(p["idle"])
		if WorkProps.is_work(idle):   # (workers go to a garden or a shed: only walkers and talkers are on the street)
			var slot := WorkSites.take(_plan, WorkProps.kind(idle, String(p["trade"])))
			if slot.is_empty():
				idle = "Idle_FoldArms"
			else:
				spot = slot["spot"]
				look = slot["look"]
		var walker: Variant = null
		if spot.x == INF and idle in ["Idle", "Idle_FoldArms"] and not bool(p["chat"]) and sk < sim.walkers.size():
			walker = sim.walkers[sk]   # (a walker of the village roads, not a doorstep sitter)
			sk += 1
			spot = walker["pos"]
			look = c
		if spot.x < INF:
			pass
		elif bool(p["chat"]) and door_of.has(p["house"]):
			var first: Vector2 = door_of[p["house"]]
			spot = _beside(v, first, c, taken)
			look = first
		elif not houses.is_empty():
			var h: Dictionary = houses[hi]
			spot = _door_spot(v, h, taken)
			if spot.x < INF:
				look = spot + _front(h) * 4.0
				if not door_of.has(p["house"]):
					door_of[p["house"]] = spot
		if spot.x == INF:   # (no free door: out on the street, facing the square)
			rings += 1
			spot = _ring_spot(v, c, 8.0 + float(rings % 7) * 4.0, hash(String(p["id"])), taken)
			look = c
		if walker == null:
			taken.append(spot)
		var lines := VillageFolk.lines(p, names)
		if walker == null:
			_heat_statics.append(spot)
		_ambient.append({"p": p, "idle": idle, "sim": walker, "spot": spot, "look": look, "lines": lines, "unit": null, "city": String(v["city"])})

	_fill_quiet_cells(v, folk, names, taken, sim)
	if OS.has_environment("NPC_DUMP"):
		var st: Array = _heat_statics.duplicate()
		for e in PEOPLE.get(String(v["id"]), []):
			if npcs.has(String(e[0])):
				st.append(Vector2(npcs[String(e[0])].position.x, npcs[String(e[0])].position.z))
		NpcHeat.render(v, st, sim)
	print("[folk] %s total: %d (named %d + townsfolk %d + quiet-corner %d)" % [v["name"], PEOPLE.get(String(v["id"]), []).size() + _ambient.size() - _amb_before, PEOPLE.get(String(v["id"]), []).size(), folk.size(), _ambient.size() - _amb_before - folk.size()])
	_heat_statics.clear()


## Every 14 m square of the village that has a road in it and no walker or stander gets somebody beside the road
## (never out in a field; at most QUIET_MAX per village).
const QUIET_MAX := 30
func _fill_quiet_cells(v: Dictionary, folk: Array, names: Dictionary, taken: Array, sim: Strollers) -> void:
	var c: Vector2 = v["centre"]
	var cell := 14.0
	var covered := {}
	for rt in sim.routes:
		for q in (rt["pts"] as PackedVector2Array):
			covered[Vector2i(floori((q.x - c.x) / cell), floori((q.y - c.y) / cell))] = true
	for t in taken:
		covered[Vector2i(floori((t.x - c.x) / cell), floori((t.y - c.y) / cell))] = true
	for e in PEOPLE.get(String(v["id"]), []):
		if npcs.has(String(e[0])):
			var np: Vector3 = npcs[String(e[0])].position
			covered[Vector2i(floori((np.x - c.x) / cell), floori((np.z - c.y) / cell))] = true
	var roads := WorkSites._village_roads(v)
	var spots: Array = []
	var empties: Array = []
	for ix in range(-6, 6):
		for iz in range(-6, 6):
			var mid := Vector2((ix + 0.5) * cell, (iz + 0.5) * cell)
			if mid.length() <= 70.0 and not covered.has(Vector2i(ix, iz)):
				empties.append(mid)
	empties.sort_custom(func(a, b): return a.length() < b.length())
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("quiet|" + String(v["id"]))
	var looks: Array = []
	for mid in empties:
		if spots.size() >= QUIET_MAX:
			break
		# only beside a road (never out in a field): a point on a road inside this cell, stepped off its edge
		var cands: Array = []
		for r in roads:
			var a: Vector2 = r[0]
			var b: Vector2 = r[1]
			var n := int(a.distance_to(b) / 2.0) + 1
			for i in n + 1:
				var q: Vector2 = a.lerp(b, float(i) / n)
				var rel := q - c
				if absf(rel.x - mid.x) < cell * 0.5 and absf(rel.y - mid.y) < cell * 0.5:
					cands.append([q, (b - a).normalized(), float(r[2])])
		cands.shuffle()
		for cd in cands.slice(0, 10):
			var side := Vector2(-(cd[1] as Vector2).y, (cd[1] as Vector2).x) * (1.0 if rng.randf() < 0.5 else -1.0)
			var q: Vector2 = (cd[0] as Vector2) + side * (float(cd[2]) + rng.randf_range(1.0, 2.0))
			if not _spot_clear(v, q, taken, 1.6) or WorkSites._road_gap(roads, q) < 0.6:
				continue
			var in_garden := false
			for g in v.get("gardens", []):
				if WorkSites._in_rect(q, g["at"], _front(g), float(g["w"]) * 0.5 + 1.0, float(g["d"]) * 0.5 + 1.0):
					in_garden = true
			if in_garden:
				continue
			spots.append(q)
			looks.append(cd[0])
			taken.append(q)
			break
	if spots.is_empty():
		return
	var more := VillageFolk.extras(String(v["id"]), spots.size(), folk)
	for p in more:
		names[String(p["id"])] = String(p["name"])
	for i in more.size():
		var p: Dictionary = more[i]
		var q: Vector2 = spots[i]
		_heat_statics.append(q)
		_ambient.append({"p": p, "idle": String(p["idle"]), "sim": null, "spot": q, "look": looks[i], "lines": VillageFolk.lines(p, names),
			"unit": null, "city": String(v["city"])})


func _tick_ambient(delta: float) -> void:
	if folk_off:
		for a in _ambient:
			if a["unit"] != null and is_instance_valid(a["unit"]):
				(a["unit"] as Node).queue_free()
			a["unit"] = null
		return
	for a in _ambient:   # (a walker's Unit follows its simulation every frame)
		var sm: Variant = a["sim"]
		if sm == null:
			continue
		a["spot"] = sm["pos"]
		var wu = a["unit"]
		if wu != null and is_instance_valid(wu):
			var q: Vector2 = sm["pos"]
			(wu as Unit).position = Vector3(q.x, PrologueData.walk_y(q.x, q.y), q.y)
			(wu as Unit).rotation.y = lerp_angle((wu as Unit).rotation.y, float(sm["heading"]), clampf(delta * 6.0, 0.0, 1.0))
			if a.has("rig") and is_instance_valid(a["rig"]):
				(a["rig"] as MobRig).idle_clip = String(sm["idle"])
	_amb_t -= delta
	if _amb_t > 0.0 or _ambient.is_empty() or world == null or world.player == null:
		return
	_amb_t = 0.4
	var hp := Vector2(world.player.position.x, world.player.position.z)
	var made := 0
	for a in _ambient:
		var u = a["unit"]
		var d := hp.distance_to(a["spot"])
		if u != null and not is_instance_valid(u):
			a["unit"] = null
			u = null
		if u != null:
			_folk_lod(a, u, d)
		if u == null and d < AMB_NEAR and made < 3:
			a["unit"] = _make_folk(a)
			made += 1
		elif u != null and d > AMB_FAR:
			(u as Node).queue_free()
			a["unit"] = null


## Distance LOD for a townsperson's Unit: cheaper meshes sooner (lod_bias), no shadow past AMB_SHADOW, and the ones
## who stay put (talkers and workers) freeze their animation past AMB_FREEZE.
func _folk_lod(a: Dictionary, u: Unit, d: float) -> void:
	var far := d > AMB_SHADOW
	if a.get("far", false) != far:
		a["far"] = far
		for m in u.find_children("*", "MeshInstance3D", true, false):
			(m as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if far \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var idle := String(a["idle"])
	if a["sim"] == null and (idle == "Idle_Talking" or WorkProps.is_work(idle)):
		var frozen := d > AMB_FREEZE
		u.process_mode = Node.PROCESS_MODE_DISABLED if frozen else Node.PROCESS_MODE_INHERIT


func _make_folk(a: Dictionary) -> Unit:
	var p: Dictionary = a["p"]
	var spot: Vector2 = a["spot"]
	var look: Dictionary = OutfitDye.npc(String(p["role"]), hash(String(p["id"])), String(p["race"]), String(p["body"])) \
		if CharModel.dressed_available() else _person_look(String(p["name"]), String(p["role"]))
	var u := Unit.new()
	u.world = world
	var rig := MobRig.new().build(look)
	for m in rig.find_children("*", "MeshInstance3D", true, false):
		(m as MeshInstance3D).lod_bias = 0.35   # (townsfolk drop to the cheaper mesh levels early)
	rig.idle_clip = String(a["idle"])
	a["rig"] = rig
	world.add_child(u)
	u.setup_mob(String(p["name"]), 500.0, 0.0, 0.5, rig, 2.25, 1.2)
	u.team = "npc"
	u.role = "npc"
	u.untargetable = true
	# (townsfolk are background: a small, faint name that houses hide and that only shows close up)
	u.nameplate.modulate = Color(0.92, 0.88, 0.78, 0.6)
	u.nameplate.outline_modulate = Color(0, 0, 0, 0.5)
	u.nameplate.no_depth_test = false
	u.nameplate.font_size = 16
	u.nameplate.outline_size = 3
	u.nameplate.visibility_range_end = 9.0
	u.nameplate.visibility_range_end_margin = 3.0
	u.nameplate.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	u.position = Vector3(spot.x, PrologueData.walk_y(spot.x, spot.y), spot.y)
	u.rotation.y = _yaw_to(spot, a["look"])
	u.set_meta("trade", String(p["trade"]))
	u.set_meta("relations", a["lines"])
	if a["sim"] == null and not a.get("blocked", false):
		a["blocked"] = true
		world._block(spot.x, spot.y, 0.5)
	if a["sim"] == null and String(a["idle"]) in ["Idle", "Idle_FoldArms"]:
		_life.add_walker(u)
	return u
