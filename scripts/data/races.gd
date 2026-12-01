class_name Races
extends RefCounted
## A hero's race and body, chosen at creation and kept on the hero ({"race", "sex"} in the hero record,
## sent to the realm with the class so everyone sees the same hero).
##   human: the Quaternius base body (Superhero), dressed in outfit pieces (Items): the class's starter
##          outfit until the hero wears pieces from the bag
##   elf, orc: the Quaternius race kit's bodies (CharModel) in the class's outfit
## A hero made before races existed has none: it keeps the class's own look (HeroRig.SKINS).

const ORDER := ["human", "elf"]          # (orc: kept for old heroes and the realm, not offered)
const SEXES := ["Male", "Female"]
const RACES := {
	"human": {"name": "Human", "color": Color(0.95, 0.82, 0.6),
		"desc": "Farmers, smiths and soldiers of the Prologue Isle: steady, stubborn, and quick to take up arms when the fires come."},
	"elf": {"name": "Elf", "color": Color(0.6, 0.9, 0.75),
		"desc": "Long-lived wanderers of the Glimmerwood, light on their feet and old in their memories."},
	"orc": {"name": "Orc", "color": Color(0.55, 0.85, 0.4),
		"desc": "Broad-shouldered clans from the ash hills: blunt, loyal, and fearless in the face of dragonfire."},
}
const ORC_SKIN := Color(0.62, 0.85, 0.42)
## A hero's starting outfit (Items): [top, leggings, boots, gloves], all from one set.
const STARTER := {
	"warden": ["emberguard_top", "emberguard_legs", "emberguard_boots", "emberguard_gloves", "emberguard_pauldrons", "emberguard_belt", "emberguard_helm"],
	"arms": ["emberguard_top", "emberguard_legs", "emberguard_boots", "emberguard_gloves", "emberguard_pauldrons", "emberguard_belt", "emberguard_helm"],
	"arcanist": ["arcanist_top", "arcanist_legs", "arcanist_boots", "arcanist_gloves", "arcanist_pauldrons", "arcanist_belt", "arcanist_hood"],
	"oracle": ["acolyte_top", "acolyte_legs", "acolyte_boots", "acolyte_gloves", "acolyte_pauldrons", "acolyte_belt"],
	"blademaster": ["ranger_top", "ranger_legs", "ranger_boots", "ranger_gloves", "ranger_pauldrons", "ranger_belt", "ranger_hood"],
}

## The local player's hero (set when a hero enters the world; {} = an old hero without a race).
static var player := {}


## {race, sex, look} of a hero record ({} for a hero made before races). look: the Appearance (hair, eyes,
## skin, build...; the record keeps it as Appearance.encode's code under "look"; defaults when missing).
static func of(rec: Dictionary) -> Dictionary:
	var r := String(rec.get("race", ""))
	if not RACES.has(r):
		return {}
	var sex := "Female" if String(rec.get("sex", "")) == "Female" else "Male"
	return {"race": r, "sex": sex, "look": Appearance.of(rec, r, sex)}


static func label(look: Dictionary) -> String:
	if look.is_empty():
		return ""
	return "%s %s" % [RACES[look["race"]]["name"], "woman" if look["sex"] == "Female" else "man"]


## The starter outfit for a class: {chest, legs, feet, hands, shoulders}.
static func starter(cid: String) -> Dictionary:
	var s: Array = STARTER.get(cid, STARTER["warden"])
	var out := {"chest": s[0], "legs": s[1]}
	if s.size() > 2:
		out["feet"] = s[2]
	if s.size() > 3:
		out["hands"] = s[3]
	if s.size() > 4:
		out["shoulders"] = s[4]
	if s.size() > 5:
		out["waist"] = s[5]
	if s.size() > 6:       # (plate classes: a helm; the mage and the rogue: a hood; the oracle: none yet)
		out["head"] = s[6]
	return out


## Compact form for the realm's roster: "elf:Female:<Appearance code>" ("" = none).
static func encode(look: Dictionary) -> String:
	if look.is_empty():
		return ""
	return "%s:%s:%s" % [look["race"], look["sex"], Appearance.encode(look.get("look", {}))]


static func decode(s: String) -> Dictionary:
	var p := s.split(":")
	if p.size() < 2:
		return {}
	return of({"race": p[0], "sex": p[1], "look": p[2] if p.size() > 2 else ""})
