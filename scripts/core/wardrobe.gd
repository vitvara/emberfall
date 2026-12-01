class_name Wardrobe
extends RefCounted
## The hero's bag and what they wear, kept on this computer per hero (user://client.cfg, section
## [wardrobe:<hero>]). A new hero wears their class's starter outfit (Races.STARTER) with the other pieces
## in the bag.
## Wearing any outfit piece dresses the hero in the base body with the pieces painted on it (see Items,
## CharModel.create_dressed); wearing nothing keeps the class's own look.
##
## Not synced to the realm yet: other players still see the class look.

const SLOTS := ["head", "shoulders", "chest", "hands", "waist", "legs", "feet"]
const BAG_SIZE := 30
const CFG := "user://client.cfg"

static var bag: Array = []          # BAG_SIZE item ids ("" = empty)
static var worn := {}               # slot -> item id
static var body := "Male"           # the dressed hero's body: "Male" | "Female"
static var _loaded := false
static var hero := ""               # whose wardrobe ("" = a shared one: dev scenes)
static var hero_class := "warden"
static var got_shoulders := false   # (the one-time pauldron hand-out done for this hero)
static var got_waist := false       # (the one-time belt hand-out)
static var got_head := false        # (the one-time helm hand-out)
static var got_hood := false        # (the one-time hood hand-out: the cloth classes' head pieces came after the helms)
static var no_save := false         # (dev flags: try pieces on without touching the saved bag)


## Switch to this hero's wardrobe (when they enter the world).
static func select(hero_name: String, cid: String, look := {}) -> void:
	hero = hero_name
	hero_class = cid
	if not look.is_empty():
		body = String(look["sex"])
	_loaded = false
	ensure_loaded()


static func _section() -> String:
	return "wardrobe" if hero == "" else "wardrobe:" + hero


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	cf.load(CFG)
	var sec := _section()
	bag = cf.get_value(sec, "bag", [])
	worn = cf.get_value(sec, "worn", {})
	body = String(cf.get_value(sec, "body", body))
	if not cf.has_section(sec):         # (a new hero: the class's starter outfit on, the rest in the bag)
		var st := Races.starter(hero_class)
		worn = st.duplicate()
		bag = Items.ITEMS.keys().filter(func(id): return not worn.values().has(id))
	for id in worn.values():            # (an item from an older save that no longer exists)
		if not Items.has(String(id)):
			worn.clear()
			break
	bag = bag.filter(func(id): return String(id) == "" or Items.has(String(id)))
	bag.resize(BAG_SIZE)
	for i in BAG_SIZE:
		if bag[i] == null:
			bag[i] = ""
	# (pauldrons arrived after these heroes were made: an empty shoulder slot gets the class's pair, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_shoulders", false) and not worn.has("shoulders") \
			and not worn.is_empty():
		var sh := String(Races.starter(hero_class).get("shoulders", ""))
		if sh != "":
			worn["shoulders"] = sh
			var bi := bag.find(sh)
			if bi >= 0:
				bag[bi] = ""
	got_shoulders = true
	# (belts arrived later still: an empty waist gets the class's belt, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_waist", false) and not worn.has("waist") \
			and not worn.is_empty():
		var wb := String(Races.starter(hero_class).get("waist", ""))
		if wb != "":
			worn["waist"] = wb
			var bi := bag.find(wb)
			if bi >= 0:
				bag[bi] = ""
	got_waist = true
	# (helms arrived later still: an empty head slot gets the class's helm, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_head", false) and not worn.has("head") \
			and not worn.is_empty():
		var hb := String(Races.starter(hero_class).get("head", ""))
		if hb != "":
			worn["head"] = hb
			var bi := bag.find(hb)
			if bi >= 0:
				bag[bi] = ""
	got_head = true
	# (hoods came after the helms: an empty head slot gets the class's hood, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_hood", false) and not worn.has("head") \
			and not worn.is_empty():
		var hd := String(Races.starter(hero_class).get("head", ""))
		if hd != "" and String(Items.get_item(hd).get("mesh", "")) == "hood":
			worn["head"] = hd
			var bi := bag.find(hd)
			if bi >= 0:
				bag[bi] = ""
	got_hood = true
	save()
	# (no loot yet: every hero owns every item; pieces added since this bag was saved arrive in free slots)
	for id in Items.ITEMS.keys():
		if not bag.has(id) and not worn.values().has(id):
			var i := bag.find("")
			if i >= 0:
				bag[i] = id


static func save() -> void:
	if no_save:
		return
	var cf := ConfigFile.new()
	cf.load(CFG)                        # (keep the file's other sections)
	cf.set_value(_section(), "bag", bag)
	cf.set_value(_section(), "worn", worn)
	cf.set_value(_section(), "body", body)
	cf.set_value(_section(), "got_shoulders", got_shoulders)
	cf.set_value(_section(), "got_waist", got_waist)
	cf.set_value(_section(), "got_head", got_head)
	cf.set_value(_section(), "got_hood", got_hood)
	cf.save(CFG)


## Wear the item in bag slot i (what was in its slot goes back into that bag slot).
static func equip(i: int) -> bool:
	ensure_loaded()
	var id := String(bag[i])
	var slot := Items.slot_of(id)
	if slot == "":
		return false
	bag[i] = String(worn.get(slot, ""))
	worn[slot] = id
	save()
	return true


## Take off what is worn in `slot`, into bag slot `to` (or the first free one).
static func unequip(slot: String, to := -1) -> bool:
	ensure_loaded()
	if String(worn.get(slot, "")) == "":
		return false
	if to < 0 or String(bag[to]) != "":
		to = bag.find("")
	if to < 0:
		return false                    # (the bag is full)
	bag[to] = worn[slot]
	worn.erase(slot)
	save()
	return true


## Swap two bag slots (drag and drop).
static func move(a: int, b: int) -> void:
	ensure_loaded()
	var t = bag[a]
	bag[a] = bag[b]
	bag[b] = t
	save()


static func set_body(b: String) -> void:
	ensure_loaded()
	body = b
	save()


## Whether the hero wears any outfit piece (then they are drawn dressed, not in the class's look).
static func dressed() -> bool:
	ensure_loaded()
	for slot in ["chest", "legs", "feet", "hands", "shoulders", "waist", "head"]:
		if String(worn.get(slot, "")) != "":
			return true
	return false


static func look() -> Dictionary:
	ensure_loaded()
	return {"body": body, "chest": String(worn.get("chest", "")), "legs": String(worn.get("legs", "")),
		"feet": String(worn.get("feet", "")), "hands": String(worn.get("hands", "")),
		"shoulders": String(worn.get("shoulders", "")), "waist": String(worn.get("waist", "")),
		"head": String(worn.get("head", ""))}
