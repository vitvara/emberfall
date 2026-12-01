class_name Loot
extends RefCounted
## Loot roll for one kill (docs/GEAR_PROGRESSION.md §4 Loot, Phase 4).
## Chance + rarity from Progression.LOOT, ilvl = Progression.drop_ilvl(level, rank), the piece from the
## gear tier of the mob's zone (§5). Pieces of the hero's armour type weigh 3:1 so most drops are wearable.
## Returns item instances "id@ilvl:rarity" (Items.base_of / ilvl_of / rarity_color read them).

const WEARABLE_WEIGHT := 3.0

## Gear tiers of the story zones (§5): item id prefix, zone levels. Items are "<prefix>_<piece>" in Items.ITEMS.
## Until later tiers exist, levels above the last one use the last tier.
const TIERS := [
	{"prefix": "farmhand", "zone": "Millbrook", "min": 1, "max": 3},
	{"prefix": "shepherd", "zone": "Hollowmere", "min": 3, "max": 5},
	{"prefix": "orchard", "zone": "Emberleaf", "min": 5, "max": 7},
	{"prefix": "moonward", "zone": "Glimmerwood", "min": 7, "max": 9},
]


## The tier for a mob level: the highest tier whose zone starts at or below it (5 -> Emberleaf, not Hollowmere).
static func tier_for_level(level: int) -> Dictionary:
	var best: Dictionary = TIERS[0]
	for t in TIERS:
		if level >= int(t["min"]):
			best = t
	return best


## The tier of a zone by name ("Millbrook"); {} if the zone has none.
static func tier_for_zone(zone: String) -> Dictionary:
	for t in TIERS:
		if String(t["zone"]) == zone:
			return t
	return {}


## Template ids of a tier's pieces.
static func pool(tier: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var pre := String(tier.get("prefix", "")) + "_"
	for id in Items.ITEMS:
		if String(id).begins_with(pre):
			out.append(String(id))
	return out


## Picks one template id; pieces of armor_type ("plate" / "leather" / "cloth", "" = no preference) weigh 3:1.
static func pick(ids: Array[String], armor_type: String, rng: RandomNumberGenerator) -> String:
	if ids.is_empty():
		return ""
	var weights: Array[float] = []
	var total := 0.0
	for id in ids:
		var w := WEARABLE_WEIGHT if armor_type != "" and Items.armor_type_of(id) == armor_type else 1.0
		weights.append(w)
		total += w
	var r := rng.randf() * total
	for i in ids.size():
		r -= weights[i]
		if r < 0.0:
			return ids[i]
	return ids[-1]


## The drop of one kill: [] or 1+ instances "id@ilvl:rarity". zone "" = tier by the mob's level.
static func roll(level: int, rank: String, armor_type: String, rng: RandomNumberGenerator, zone := "") -> Array[String]:
	var out: Array[String] = []
	if not Progression.LOOT.has(rank):
		return out
	var tier := tier_for_zone(zone) if zone != "" else {}
	if tier.is_empty():
		tier = tier_for_level(level)
	var ids := pool(tier)
	var ilvl := Progression.drop_ilvl(level, rank)
	var count := int(Progression.LOOT[rank]["count"])
	for n in count:
		# one chance roll per kill; extra items of a multi-item drop always come
		var rarity := Progression.roll_rarity(rank, rng) if n == 0 else _rarity_only(rank, rng)
		if rarity == "":
			break
		var id := pick(ids, armor_type, rng)
		if id != "":
			out.append("%s@%d:%s" % [id, ilvl, rarity])
	return out


## A rarity from the rank's odds, without the drop-chance roll.
static func _rarity_only(rank: String, rng: RandomNumberGenerator) -> String:
	var odds: Array = Progression.LOOT[rank]["odds"]
	var r := rng.randf()
	var acc := 0.0
	for i in odds.size():
		acc += float(odds[i])
		if r < acc and float(odds[i]) > 0.0:
			return Progression.RARITY_ORDER[i]
	for i in range(odds.size() - 1, -1, -1):
		if float(odds[i]) > 0.0:
			return Progression.RARITY_ORDER[i]
	return ""
