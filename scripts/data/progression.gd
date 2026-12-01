class_name Progression
extends RefCounted
## The formula module of docs/GEAR_PROGRESSION.md: one place for every progression number.
## Pure static functions, no state. Level 20 is the reference (P(20) = 1).

const G := 1.15  ## growth per level
const LEVEL_CAP := 20
const LEVEL_SHARE := 0.55  ## share of a hero's stats that comes from the level
const GEAR_SHARE := 0.45  ## share that comes from a full on-level rare set

## Stats that scale with level and gear. crit and haste are percentages: never scaled.
const SCALED := ["str", "agi", "int", "sta", "spi", "armor"]

const SLOT_W := {"head": 0.9, "shoulders": 0.75, "chest": 1.0, "hands": 0.75,
	"waist": 0.6, "legs": 0.9, "feet": 0.75, "weapon": 1.5}
const ARMOR_SLOTS := ["head", "shoulders", "chest", "hands", "waist", "legs", "feet"]
const ARMOR_W_SUM := 5.65  ## sum of SLOT_W over ARMOR_SLOTS
const RARITY_M := {"common": 0.7, "uncommon": 0.85, "rare": 1.0, "epic": 1.2}
## Armour per point of W at ilvl 0, display only
const ARMOR_A := {"plate": 65.0, "leather": 30.0, "cloth": 13.0}

const D20 := 350.0  ## reference DPS of a damage hero at level 20
const HD20 := 2800.0  ## reference HP of a damage hero
const HT20 := 4700.0  ## reference HP of a tank
const MOB_ARMOR20 := 3000.0
const ARMOR_K20 := 4000.0

## Seconds one on-level hero needs to kill a mob of this rank
const TTK := {"normal": 8.0, "elite": 20.0, "miniboss": 60.0, "dungeon_boss": 450.0}
## Seconds a lone damage hero survives a mob of this rank
const TTD := {"normal": 30.0, "elite": 24.0, "miniboss": 8.0}
const BOSS_TANK_SURVIVE := 20.0
## TTD per armour type (user decision C2.6): TTD[rank] is the leather hero's; plate lasts longer, cloth less
const TTD_ARMOR := {"plate": 1.3, "leather": 1.0, "cloth": 0.6}
## TTK per role: a tank's solo damage is a fraction of a damage hero's (C2.6, measured)
const TTK_ROLE := {"tank": 1.0}
const CLASS_ARMOR := {"warden": "plate", "arms": "plate", "blademaster": "leather", "oracle": "cloth",
	"arcanist": "cloth"}

## Archetypes move power around: hp x dmg stays about 1
const ARCHETYPE := {
	"balanced": {"hp": 1.0, "dmg": 1.0, "swing": 2.0, "ranged": false},
	"swarm": {"hp": 0.7, "dmg": 0.7, "swing": 1.4, "ranged": false},
	"brute": {"hp": 1.5, "dmg": 0.67, "swing": 3.0, "ranged": false},
	"caster": {"hp": 0.8, "dmg": 1.25, "swing": 2.5, "ranged": true},
}

const RANK_XP := {"normal": 1.0, "elite": 3.0, "miniboss": 8.0, "dungeon_boss": 25.0}
const DROP_ILVL_BONUS := {"normal": 0, "elite": 1, "miniboss": 2, "dungeon_boss": 3}

## Loot per rank: odds in order common, uncommon, rare, epic (sum 1), chance of a drop, item count
const LOOT := {
	"normal": {"odds": [0.70, 0.25, 0.05, 0.0], "chance": 0.10, "count": 1},
	"elite": {"odds": [0.0, 0.60, 0.38, 0.02], "chance": 0.40, "count": 1},
	"miniboss": {"odds": [0.0, 0.0, 0.85, 0.15], "chance": 1.0, "count": 1},
	"dungeon_boss": {"odds": [0.0, 0.0, 0.75, 0.25], "chance": 1.0, "count": 2},
}
const RARITY_ORDER := ["common", "uncommon", "rare", "epic"]


## Power at a level relative to level 20.
static func P(level: float) -> float:
	return pow(G, level - LEVEL_CAP)


## The reference hero of a level: class stats at level 20 scaled by P(level).
static func reference_stats(cid: String, level: float) -> Dictionary:
	var s20: Dictionary = GameData.CLASSES[cid]["stats"]
	var out: Dictionary = s20.duplicate()
	var p := P(level)
	for k in SCALED:
		out[k] = float(s20.get(k, 0)) * p
	return out


## Stats of one item for a class (class-relative): GEAR_SHARE x S20 x P(ilvl) x W / 5.65 x M.
## item = {"slot", "ilvl", "rarity"}. Crit and haste are not on items.
static func item_stats(item: Dictionary, cid: String) -> Dictionary:
	var s20: Dictionary = GameData.CLASSES[cid]["stats"]
	var f: float = GEAR_SHARE * P(float(item.get("ilvl", 1))) \
		* float(SLOT_W.get(item.get("slot", ""), 0.0)) / ARMOR_W_SUM \
		* float(RARITY_M.get(item.get("rarity", "rare"), 1.0))
	var out := {}
	for k in SCALED:
		out[k] = float(s20.get(k, 0)) * f
	return out


## Hero stats: the level part plus every worn item. crit and haste stay the class values.
static func hero_stats(cid: String, level: float, worn: Array) -> Dictionary:
	var s20: Dictionary = GameData.CLASSES[cid]["stats"]
	var out: Dictionary = s20.duplicate()
	var f := LEVEL_SHARE * P(level)
	for k in SCALED:
		out[k] = float(s20.get(k, 0)) * f
	for it in worn:
		var st := item_stats(it, cid)
		for k in SCALED:
			out[k] += st[k]
	return out


## Armour shown on an item (display only; the real armour comes from item_stats).
static func item_armor_display(ilvl: float, slot: String, armor_type: String) -> float:
	return float(ARMOR_A.get(armor_type, 0.0)) * pow(G, ilvl) * float(SLOT_W.get(slot, 0.0))


## Share of damage blocked by armour against an attacker of that level.
static func mitigation(armor: float, attacker_level: float) -> float:
	return armor / (armor + ARMOR_K20 * P(attacker_level))


## A mob's numbers: hp, hit (pre-armour damage per swing), swing, armor, ranged.
static func mob(level: float, rank: String, archetype: String = "balanced") -> Dictionary:
	var a: Dictionary = ARCHETYPE[archetype]
	var p := P(level)
	var hit: float
	if rank == "dungeon_boss":
		hit = HT20 * p / BOSS_TANK_SURVIVE * a["swing"] / (1.0 - 0.60) * a["dmg"]
	else:
		hit = HD20 * p / TTD[rank] * a["swing"] / (1.0 - 0.40) * a["dmg"]
	return {"hp": D20 * p * TTK[rank] * a["hp"], "hit": hit, "swing": a["swing"],
		"armor": MOB_ARMOR20 * p, "ranged": a["ranged"]}


## Balance-test target (T1): seconds a lone hero of this class (level hl) survives a mob of level ml.
## TTD[rank] is the leather hero's on-level time; armour type, archetype damage, the level gap (G^-gap) and the
## G5 armour shift (mitigation follows the attacker's level) move it.
static func ttd_target(cid: String, rank: String, archetype: String, hl: float, ml: float) -> float:
	var a: Dictionary = ARCHETYPE[archetype]
	var base: float = BOSS_TANK_SURVIVE if rank == "dungeon_boss" \
		else float(TTD[rank]) * float(TTD_ARMOR[CLASS_ARMOR.get(cid, "leather")])
	var armor: float = float(GameData.CLASSES[cid]["stats"]["armor"]) * P(hl)
	var shift := (1.0 - mitigation(armor, ml)) / (1.0 - mitigation(armor, hl))
	return base / a["dmg"] * pow(G, hl - ml) / shift


## Balance-test target (T1): seconds one hero of this class (level hl) needs to kill a mob of level ml.
## phys = share of the hero's damage that is physical (meets the mob's armour, which follows the mob's level).
static func ttk_target(cid: String, rank: String, archetype: String, hl: float, ml: float, phys: float) -> float:
	var on := 1.0 - mitigation(MOB_ARMOR20 * P(ml), ml)
	var gap := 1.0 - mitigation(MOB_ARMOR20 * P(ml), hl)
	var shift := phys * on / gap + (1.0 - phys)
	return float(TTK[rank]) * float(ARCHETYPE[archetype]["hp"]) * float(TTK_ROLE.get(GameData.CLASSES[cid]["role"], 1.0)) \
		* pow(G, ml - hl) * shift


## XP needed to go from this level to the next.
static func xp_to_next(level: int) -> int:
	return roundi(400.0 * pow(1.12, level - 1))


## XP for killing a mob of this level and rank.
static func mob_xp(level: int, rank: String) -> float:
	return xp_to_next(level) / 30.0 * RANK_XP[rank]


## XP for one main quest.
static func quest_xp(level: int) -> float:
	return xp_to_next(level) * 0.25


## Item level of a drop from a mob.
static func drop_ilvl(level: int, rank: String) -> int:
	return level + int(DROP_ILVL_BONUS[rank])


## Rolls the drop of one kill: a rarity name, or "" for no drop.
static func roll_rarity(rank: String, rng: RandomNumberGenerator) -> String:
	var l: Dictionary = LOOT[rank]
	if rng.randf() >= float(l["chance"]):
		return ""
	var r := rng.randf()
	var acc := 0.0
	var odds: Array = l["odds"]
	for i in odds.size():
		acc += float(odds[i])
		if r < acc and float(odds[i]) > 0.0:
			return RARITY_ORDER[i]
	# float slack: the last rarity with odds
	for i in range(odds.size() - 1, -1, -1):
		if float(odds[i]) > 0.0:
			return RARITY_ORDER[i]
	return ""


## Weighted average item level of the worn items: sum(ilvl x W x M) / sum(W).
static func gear_score(worn: Array) -> float:
	var num := 0.0
	var den := 0.0
	for it in worn:
		var w: float = SLOT_W.get(it.get("slot", ""), 0.0)
		num += float(it.get("ilvl", 0)) * w * float(RARITY_M.get(it.get("rarity", "rare"), 1.0))
		den += w
	return num / den if den > 0.0 else 0.0


## Hero power relative to the reference hero of his level (1.0 = a full on-level rare set): the primary stats
## (str, agi, int, sta, spi) of hero_stats over those of reference_stats.
static func hero_power_ratio(cid: String, level: float, worn: Array) -> float:
	var h := hero_stats(cid, level, worn)
	var r := reference_stats(cid, level)
	var hs := 0.0
	var rs := 0.0
	for k in ["str", "agi", "int", "sta", "spi"]:
		hs += float(h[k])
		rs += float(r[k])
	return hs / rs if rs > 0.0 else 1.0


## The level a hero plays at: level + log(power ratio) / log(G). Ratio = hero power / reference power.
static func effective_level(level: float, hero_power_ratio: float) -> float:
	return level + log(hero_power_ratio) / log(G)
