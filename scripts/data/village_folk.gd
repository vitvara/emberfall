class_name VillageFolk
extends RefCounted
## The unnamed-in-the-story townsfolk of each prologue village (the story's named cast is PrologueWorld.PEOPLE):
## households with a surname, a trade and relationships (family, neighbours, friends, rivals, masters and
## apprentices, sweethearts), made the same every time from the village id. Docs: docs/VILLAGERS.md
## (written by scripts/procgen/dev/village_folk_doc.gd). Entry:
##   {id, name, body "Male"/"Female", race "human"/"elf", trade, role (OutfitDye), idle (clip), house (household
##    index), chat (stands talking beside the previous member), rel: [[kind, other id]]}
## Cross-village links to the named cast are in HOOKS.

const MIN_TOTAL := 25
const PER_BUILDING := 0.75   # total people per building, when that is more than MIN_TOTAL

const MALE := ["Alder", "Bryn", "Cob", "Dunstan", "Edmund", "Fenwick", "Gareth", "Hob", "Ivo", "Jory", "Kit", "Lowell",
	"Merrick", "Nye", "Osric", "Piers", "Quill", "Rufus", "Silas", "Tam", "Ulric", "Wat", "Wystan", "Yorick", "Alaric",
	"Bertram", "Colm", "Doran", "Eldon", "Finn", "Gideon", "Harl", "Isaac", "Jasper", "Kenric", "Leof", "Marlow",
	"Norbert", "Oswin", "Perrin"]
const FEMALE := ["Aldith", "Berta", "Cora", "Dorrit", "Edda", "Freya", "Gwen", "Hilda", "Isolde", "Joan", "Kenna",
	"Lyssa", "Maud", "Nell", "Orla", "Petra", "Quenby", "Rowan", "Sabine", "Thea", "Una", "Verity", "Wilma", "Ysolt",
	"Annis", "Brigid", "Clara", "Dilys", "Elspeth", "Fenella", "Greta", "Hester", "Ingrid", "Jessa", "Kira", "Linnet",
	"Mabel", "Nessa", "Odette", "Philippa"]

## Per village: surnames and trades [trade, OutfitDye role, idle clip].
const TOWNS := {
	"millbrook": {"names": ["Tanner", "Fletcher", "Wheeler", "Thatcher", "Cooke", "Marsh", "Goodwin", "Barlow", "Dunmore", "Haywood"],
		"trades": [["farmer", "farmer", "Farm_Harvest"], ["farmer", "farmer", "Farm_Watering"], ["shepherd", "farmer", "Farm_PlantSeed"],
			["baker", "villager", "Idle_FoldArms"], ["thatcher", "farmer", "Fixing_Kneeling"], ["wheelwright", "farmer", "Fixing_Kneeling"],
			["weaver", "villager", "Fixing_Kneeling"], ["beekeeper", "villager", "Farm_Watering"], ["miller's hand", "farmer", "Idle_FoldArms"]]},
	"hollowmere": {"names": ["Reedman", "Fisher", "Eddy", "Mereford", "Brook", "Sedge", "Holloway", "Pool", "Rushton", "Wade"],
		"trades": [["fisher", "villager", "Idle_FoldArms"], ["net-mender", "villager", "Fixing_Kneeling"], ["reed-cutter", "farmer", "Farm_Harvest"],
			["boatwright", "farmer", "Fixing_Kneeling"], ["eel-trapper", "farmer", "Idle"], ["watchman", "guard", "Idle_FoldArms"],
			["herbalist", "villager", "Farm_Watering"], ["ferryman", "farmer", "Idle_FoldArms"], ["smoker of fish", "villager", "Idle"]]},
	"emberleaf": {"names": ["Ashford", "Coalman", "Emberton", "Gilder", "Hearn", "Kilner", "Ludlow", "Moulder", "Sparrow", "Tinker"],
		"trades": [["smith", "farmer", "Fixing_Kneeling"], ["glassblower", "villager", "Idle_FoldArms"], ["trader", "merchant", "Idle_FoldArms"],
			["clerk", "noble", "Idle"], ["potter", "villager", "Fixing_Kneeling"], ["brewer", "farmer", "Idle_FoldArms"],
			["guild guard", "guard", "Idle_FoldArms"], ["chandler", "villager", "Farm_Watering"], ["cartwright", "farmer", "Fixing_Kneeling"]]},
	"glimmerwood": {"names": ["Thorn", "Hazel", "Bracken", "Dapple", "Linden", "Moss", "Rook", "Sorrel", "Willow", "Yew"],
		"trades": [["hunter", "hunter", "Idle_FoldArms"], ["herbalist", "villager", "Farm_Watering"], ["woodcutter", "farmer", "Idle"],
			["lamp-maker", "villager", "Fixing_Kneeling"], ["bow-maker", "hunter", "Fixing_Kneeling"], ["forager", "villager", "Farm_Harvest"],
			["tanner", "farmer", "Fixing_Kneeling"], ["mushroom-grower", "villager", "Farm_Watering"], ["storyteller", "elder", "Idle"]]},
}

## Links from townsfolk to the named cast: [village, entry index among the village's folk, kind, named id, text for docs].
const HOOKS := [
	["millbrook", 0, "cousin", "odo", "Odo Pike's cousin on his mother's side"],
	["millbrook", 1, "friend", "nan", "buys her cough syrup from Old Nan"],
	["millbrook", 2, "customer", "elsie", "never misses Elsie's morning loaves"],
	["hollowmere", 0, "nephew", "garrick", "the sergeant's nephew, afraid of him"],
	["hollowmere", 1, "friend", "agna", "sings in Mother Agna's choir"],
	["emberleaf", 0, "debtor", "pruett", "owes Guildmaster Pruett for a kiln"],
	["emberleaf", 1, "employer", "mags", "sells the barrels Mags the Cooper makes"],
	["glimmerwood", 0, "student", "seraphine", "learns the lamp-lore from Keeper Seraphine"],
	["glimmerwood", 1, "friend", "wick", "walks the lamp round with Old Wick"],
]

const KIND_TEXT := {
	"spouse": ["Husband of", "Wife of"], "parent": ["Father of", "Mother of"], "child": ["Son of", "Daughter of"],
	"sibling": ["Brother of", "Sister of"], "friend": ["Friend of", "Friend of"], "rival": ["Rival of", "Rival of"],
	"neighbour": ["Neighbour of", "Neighbour of"], "master": ["Teaches", "Teaches"], "apprentice": ["Apprentice of", "Apprentice of"],
	"sweetheart": ["Sweet on", "Sweet on"], "cousin": ["Cousin of", "Cousin of"], "nephew": ["Nephew of", "Niece of"],
	"customer": ["Customer of", "Customer of"], "debtor": ["Debtor to", "Debtor to"], "employer": ["Supplier to", "Supplier to"],
	"student": ["Student of", "Student of"],
}

const INVERSE := {"spouse": "spouse", "parent": "child", "child": "parent", "sibling": "sibling", "friend": "friend",
	"rival": "rival", "neighbour": "neighbour", "master": "apprentice", "apprentice": "master", "sweetheart": "sweetheart"}

static var _cache := {}


## The folk of village `vid` for a village with `buildings` buildings and `named` named people already there.
static func folk(vid: String, buildings: int, named: int) -> Array:
	var key := "%s|%d|%d" % [vid, buildings, named]
	if _cache.has(key):
		return _cache[key]
	var town: Dictionary = TOWNS.get(vid, TOWNS["millbrook"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("folk|" + vid)
	var want := maxi(MIN_TOTAL, int(round(buildings * PER_BUILDING))) - named
	var out: Array = []
	var used := {}
	var surnames: Array = (town["names"] as Array).duplicate()
	var house := 0
	used["_vid"] = vid
	while out.size() < want:
		var sur: String = surnames[house % surnames.size()]
		var kind := rng.randf()
		var members: Array = []
		var elf := rng.randf() < 0.2
		if kind < 0.45:      # a couple, and up to two grown children
			var m := _person(rng, used, sur, "Male", elf)
			var f := _person(rng, used, sur, "Female", elf)
			_link(m, f, "spouse")
			members = [m, f]
			f["chat"] = true
			for i in rng.randi_range(0, 2):
				var c := _person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", elf)
				_link(m, c, "parent")
				_link(f, c, "parent")
				if members.size() > 2:
					_link(members[2], c, "sibling")
				members.append(c)
		elif kind < 0.65:    # a widow or widower, maybe with a grown child
			var o := _person(rng, used, sur, "Male" if rng.randf() < 0.4 else "Female", elf)
			o["elder"] = true
			members = [o]
			if rng.randf() < 0.6:
				var c := _person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", elf)
				_link(o, c, "parent")
				members.append(c)
		elif kind < 0.8:     # a brother and sister (or two of a kind) keeping house
			var a := _person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", elf)
			var b := _person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", elf)
			_link(a, b, "sibling")
			members = [a, b]
		else:                # one on their own
			members = [_person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", elf)]
		for p in members:
			var t: Array = (town["trades"] as Array)[rng.randi() % (town["trades"] as Array).size()]
			p["trade"] = t[0]
			p["role"] = "elder" if p.get("elder", false) else t[1]
			p["idle"] = t[2]
			p["house"] = house
			out.append(p)
		if members.size() > 1 and members[1].get("chat", false):   # (a couple stands talking at their door)
			members[0]["idle"] = "Idle_Talking"
			members[1]["idle"] = "Idle_Talking"
		house += 1
	# neighbours (next household), friends and rivals a little further on, masters and sweethearts
	var by_house := {}
	for p in out:
		if not by_house.has(p["house"]):
			by_house[p["house"]] = []
		by_house[p["house"]].append(p)
	var hn := by_house.size()
	for h in hn:   # (house indices are 0..hn-1)
		var a: Dictionary = by_house[h][0]
		var b: Dictionary = by_house[(h + 1) % hn][0]
		_link(a, b, "neighbour")
		if rng.randf() < 0.5 and hn > 3:
			_link(by_house[h][by_house[h].size() - 1], by_house[(h + 3) % hn][0], "friend" if rng.randf() < 0.7 else "rival")
	for p in out:
		if p.get("elder", false) or int(p["rel"].size()) > 4:
			continue
		for q in out:
			if q["id"] != p["id"] and q["trade"] == p["trade"] and q["house"] != p["house"] and not q.get("elder", false) and rng.randf() < 0.25:
				_link(q, p, "master")
				break
	var singles: Array = []
	for p in out:
		var family := false
		for r in p["rel"]:
			if r[0] in ["spouse", "parent", "child", "sibling"]:
				family = true
		if not family and not p.get("elder", false):
			singles.append(p)
	for i in range(0, singles.size() - 1, 2):
		if singles[i]["body"] != singles[i + 1]["body"] and singles[i]["house"] != singles[i + 1]["house"]:
			_link(singles[i], singles[i + 1], "sweetheart")
	for h in HOOKS:
		if h[0] == vid and int(h[1]) < out.size():
			(out[int(h[1])]["rel"] as Array).append([h[2], h[3]])
	_cache[key] = out
	return out


static func _person(rng: RandomNumberGenerator, used: Dictionary, sur: String, body: String, elf: bool) -> Dictionary:
	var pool: Array = MALE if body == "Male" else FEMALE
	var nm := ""
	for i in 40:
		nm = pool[rng.randi() % pool.size()]
		if not used.has(nm + sur):
			break
	used[nm + sur] = true
	var n := int(used.get("_n", 0))
	used["_n"] = n + 1
	return {"id": "%s_f%02d" % [used["_vid"], n], "name": "%s %s" % [nm, sur], "body": body,
		"race": "elf" if elf else "human", "rel": [], "chat": false}


## `kind` is what a is to b ("parent": a is b's parent); b gets the inverse.
static func _link(a: Dictionary, b: Dictionary, kind: String) -> void:
	a["rel"].append([kind, b["id"]])
	b["rel"].append([INVERSE.get(kind, kind), a["id"]])


## "Wife of Odo Pike" style lines for a person (relations hold the other person's id; `names` maps ids to display names).
static func lines(p: Dictionary, names: Dictionary) -> Array:
	var out: Array = []
	for r in p["rel"]:
		var nm := String(names.get(r[1], r[1]))
		var tx: Array = KIND_TEXT.get(r[0], [r[0].capitalize() + " of", r[0].capitalize() + " of"])
		out.append("%s %s" % [tx[0 if p["body"] == "Male" else 1], nm])
	return out


## `count` more people for the village's quiet corners (PrologueWorld finds the spots): each stands about, a friend
## of somebody in the village.
static func extras(vid: String, count: int, folk: Array) -> Array:
	var town: Dictionary = TOWNS.get(vid, TOWNS["millbrook"])
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("extra|" + vid)
	var used := {"_vid": vid + "_x", "_n": 0}
	for p in folk:
		used[String(p["name"]).replace(" ", "")] = true
	var out: Array = []
	for i in count:
		var sur: String = (town["names"] as Array)[rng.randi() % (town["names"] as Array).size()]
		var p := _person(rng, used, sur, "Male" if rng.randf() < 0.5 else "Female", rng.randf() < 0.2)
		p["trade"] = ["wanderer", "gleaner", "pedlar", "idler", "carter"][rng.randi() % 5]
		p["role"] = "villager"
		p["idle"] = ["Idle", "Idle_FoldArms", "Idle_Talking"][rng.randi() % 3]
		p["house"] = -1
		var other: Dictionary = folk[rng.randi() % folk.size()]
		p["rel"].append(["friend", other["id"]])
		out.append(p)
	return out
