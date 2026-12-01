class_name Wardrobe
extends RefCounted
## The hero's bag and what they wear, kept on this computer per hero (user://client.cfg, section
## [wardrobe:<hero>]). A new hero wears their class's starter outfit (Races.STARTER) with the other pieces
## in the bag.
## Wearing any outfit piece dresses the hero in the base body with the pieces painted on it (see Items,
## CharModel.create_dressed); wearing nothing keeps the class's own look.
##
## Not synced to the realm yet: other players still see the class look.

const SLOTS := ["head", "shoulders", "chest", "hands", "waist", "legs", "feet", "weapon"]
const BAG_SIZE := 30
const CFG := "user://client.cfg"

static var bag: Array = []          # BAG_SIZE item instances ("" = empty): "id" or "id@ilvl:rarity"
static var worn := {}               # slot -> item instance
static var body := "Male"           # the dressed hero's body: "Male" | "Female"
static var _loaded := false
static var player_unit: Object = null   # (the hero's Unit: gets refresh_gear() whenever the worn set changes)
static var hero := ""               # whose wardrobe ("" = a shared one: dev scenes)
static var hero_class := "warden"
static var got_shoulders := false   # (the one-time pauldron hand-out done for this hero)
static var got_waist := false       # (the one-time belt hand-out)
static var got_head := false        # (the one-time helm hand-out)
static var got_hood := false        # (the one-time hood hand-out: the cloth classes' head pieces came after the helms)
static var no_save := false         # (dev flags: try pieces on without touching the saved bag)


## ---- Item instances: "<id>@<ilvl>:<rarity>" (e.g. "ranger_top@4:uncommon"). A plain "<id>" (old saves) is the
## template's own ilvl and rarity. Either part may be left out: "id@4" or "id@:rare".

## The template id of an instance ("ranger_top@4:uncommon" -> "ranger_top"; a plain id comes back as it is).
static func base_id(inst: String) -> String:
	var at := inst.find("@")
	return inst if at < 0 else inst.substr(0, at)


## An instance as {"id", "ilvl", "rarity"}, defaults filled from the template (unknown item: ilvl 0, rarity "common").
static func parse(inst: String) -> Dictionary:
	var id := base_id(inst)
	var ilvl: int = Items.ilvl_of(id) if Items.has(id) else 0
	var rarity := String(Items.get_item(id).get("rarity", "common")) if Items.has(id) else "common"
	var at := inst.find("@")
	if at >= 0:
		var rest := inst.substr(at + 1)
		var colon := rest.find(":")
		var il := rest if colon < 0 else rest.substr(0, colon)
		if il.is_valid_int():
			ilvl = il.to_int()
		if colon >= 0 and rest.substr(colon + 1) != "":
			rarity = rest.substr(colon + 1)
	return {"id": id, "ilvl": ilvl, "rarity": rarity}


## The string for an instance. A template-default item comes out as the plain id (so old and new saves agree).
static func make(id: String, ilvl: int, rarity: String) -> String:
	if not Items.has(id):
		return id
	var t := Items.get_item(id)
	if ilvl == Items.ilvl_of(id) and rarity == String(t.get("rarity", "common")):
		return id
	return "%s@%d:%s" % [id, ilvl, rarity]


## Armour types each class may wear (who wears what, GEAR_PROGRESSION §8 Phase 3). Plate classes: all three;
## the Blademaster: leather and cloth; the cloth classes: cloth only.
const WEARS := {
	"warden": ["plate", "leather", "cloth"],
	"arms": ["plate", "leather", "cloth"],
	"blademaster": ["leather", "cloth"],
	"oracle": ["cloth"],
	"arcanist": ["cloth"],
}


## Whether the class can wear this bag/worn entry. Items without an armor_type (trinkets) and unknown classes: true.
static func can_wear(inst, class_id: String) -> bool:
	var wc := String(Items.get_item(base_id(String(inst))).get("class", ""))   # (a weapon: made for one class)
	if wc != "" and wc != class_id:
		return false
	var at := Items.armor_type_of(base_id(String(inst)))
	if at == "" or not WEARS.has(class_id):
		return true
	return at in WEARS[class_id]


## Whether the bag/worn entry is a real item (not empty, template known).
static func valid(inst) -> bool:
	return Items.has(base_id(String(inst)))


## Index of the first bag entry of this template (any ilvl/rarity), -1 if none.
static func find_base(id: String) -> int:
	for i in bag.size():
		if String(bag[i]) != "" and base_id(String(bag[i])) == id:
			return i
	return -1


## Whether the hero wears any instance of this template.
static func owns_worn(id: String) -> bool:
	for v in worn.values():
		if base_id(String(v)) == id:
			return true
	return false


## Whether the hero holds (bag or worn) any instance of this template.
static func owns(id: String) -> bool:
	return find_base(id) >= 0 or owns_worn(id)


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
		var ids: Array = Items.ITEMS.keys().filter(func(id): return not owns_worn(id) and can_wear(id, hero_class))
		ids.sort_custom(func(a, b): return Items.slot_of(a) == "weapon" and Items.slot_of(b) != "weapon")   # (weapons first: the bag is short)
		bag = ids
	for id in worn.values():            # (an item from an older save that no longer exists)
		if not valid(id):
			worn.clear()
			break
	bag = bag.filter(func(id): return String(id) == "" or valid(id))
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
			var bi := find_base(sh)
			if bi >= 0:
				bag[bi] = ""
	got_shoulders = true
	# (belts arrived later still: an empty waist gets the class's belt, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_waist", false) and not worn.has("waist") \
			and not worn.is_empty():
		var wb := String(Races.starter(hero_class).get("waist", ""))
		if wb != "":
			worn["waist"] = wb
			var bi := find_base(wb)
			if bi >= 0:
				bag[bi] = ""
	got_waist = true
	# (helms arrived later still: an empty head slot gets the class's helm, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_head", false) and not worn.has("head") \
			and not worn.is_empty():
		var hb := String(Races.starter(hero_class).get("head", ""))
		if hb != "":
			worn["head"] = hb
			var bi := find_base(hb)
			if bi >= 0:
				bag[bi] = ""
	got_head = true
	# (hoods came after the helms: an empty head slot gets the class's hood, once)
	if cf.has_section(sec) and not cf.get_value(sec, "got_hood", false) and not worn.has("head") \
			and not worn.is_empty():
		var hd := String(Races.starter(hero_class).get("head", ""))
		if hd != "" and String(Items.get_item(hd).get("mesh", "")) == "hood":
			worn["head"] = hd
			var bi := find_base(hd)
			if bi >= 0:
				bag[bi] = ""
	got_hood = true
	save()
	# (no loot yet: every hero owns every item; pieces added since this bag was saved arrive in free slots)
	for id in Items.ITEMS.keys():
		if not owns(id):
			var i := bag.find("")
			if i >= 0:
				bag[i] = id


## Puts as many of these instances as fit into free bag slots (saved); returns the ones that did not fit.
static func take_into_bag(items: Array) -> Array[String]:
	ensure_loaded()
	var left: Array[String] = []
	var took := false
	for inst in items:
		var i := bag.find("")
		if i < 0:
			left.append(String(inst))
		else:
			bag[i] = String(inst)
			took = true
	if took:
		save()
	return left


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
	var slot := Items.slot_of(base_id(id))
	if slot == "" or not can_wear(id, hero_class):
		return false
	bag[i] = String(worn.get(slot, ""))
	worn[slot] = id
	save()
	_gear_changed()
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
	_gear_changed()
	return true


## Worn items as Progression items ({"slot", "ilvl", "rarity"}); what the class can't wear gives no stats.
static func worn_items() -> Array:
	ensure_loaded()
	var out := []
	for slot in worn:
		var inst := String(worn[slot])
		if inst == "" or not valid(inst) or not can_wear(inst, hero_class):
			continue
		var p := parse(inst)
		out.append({"slot": String(slot), "ilvl": int(p["ilvl"]), "rarity": String(p["rarity"])})
	return out


## The held weapon's model spec ({"file", "len", "guard", "roll"}), {} = the class's own weapon.
static func weapon_spec() -> Dictionary:
	ensure_loaded()
	var inst := String(worn.get("weapon", ""))
	if inst == "" or not valid(inst) or not can_wear(inst, hero_class):
		return {}
	return Items.get_item(base_id(inst)).get("weapon", {})


static func _gear_changed() -> void:
	if player_unit != null and is_instance_valid(player_unit) and player_unit.has_method("refresh_gear"):
		player_unit.refresh_gear()
		var m = player_unit.get("model")
		if m != null and is_instance_valid(m) and m.has_method("set_weapon"):
			m.set_weapon(weapon_spec())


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
	var d := {"body": body}
	for slot in ["chest", "legs", "feet", "hands", "shoulders", "waist", "head"]:
		d[slot] = base_id(String(worn.get(slot, "")))     # (the look needs the template id, not the instance)
	return d
