class_name Appearance
extends RefCounted
## How a hero looks beyond race and body: hair style and colour, beard, eye colour, skin tone, skin details
## (freckles, scars, war paint...) and build (slim .. heavy). Chosen at creation, kept on the hero record
## and sent with the race in the realm's roster, so everyone sees the same hero.
##
## A look is a Dictionary: {"hair", "hair_color", "beard", "eyes", "skin", "detail", "weight"}; the colours
## and details are indexes into the lists below, weight is -1 (slim) .. 1 (heavy). Missing keys = defaults,
## so heroes made before this keep looking as they did.

## Hair styles per race and body (art: the base characters' hair packs; elves also keep their own).
## "Bald" has no mesh.
const HAIR := {
	"human:Male": ["SimpleParted", "Buzzed", "Long", "Buns", "Bald"],
	"human:Female": ["Long", "Buns", "SimpleParted", "BuzzedFemale", "Bald"],
	"elf:Male": ["Elf", "Long", "SimpleParted", "Buns", "Buzzed", "Bald"],
	"elf:Female": ["Elf", "Long", "Buns", "SimpleParted", "BuzzedFemale", "Bald"],
}
const HAIR_NAMES := {"SimpleParted": "Parted", "Buzzed": "Buzzed", "BuzzedFemale": "Cropped", "Long": "Long",
	"Buns": "Buns", "Bald": "Shaved", "Elf": "Glimmerwood"}

## [name, tint]: the tint multiplies the hair's neutral grey texture (so > 1 lightens it).
const HAIR_COLORS := [
	["Raven", Color(0.12, 0.11, 0.11)],
	["Dark brown", Color(0.25, 0.16, 0.1)],
	["Brown", Color(0.42, 0.27, 0.16)],
	["Chestnut", Color(0.58, 0.25, 0.12)],
	["Copper", Color(0.9, 0.34, 0.12)],
	["Ginger", Color(1.1, 0.55, 0.22)],
	["Dark blond", Color(0.78, 0.6, 0.36)],
	["Golden", Color(1.2, 0.92, 0.5)],
	["Platinum", Color(1.3, 1.24, 1.08)],
	["Ash grey", Color(0.72, 0.72, 0.72)],
	["White", Color(1.5, 1.5, 1.48)],
	["Silver-blue", Color(0.85, 1.0, 1.3)],
	["Midnight", Color(0.17, 0.2, 0.45)],
	["Moss", Color(0.38, 0.58, 0.3)],
	["Amethyst", Color(0.6, 0.32, 0.8)],
]
## Iris colours (the eye texture's iris recoloured, its light and dark kept).
const EYE_COLORS := [
	["Brown", Color(0.42, 0.22, 0.09)],
	["Hazel", Color(0.52, 0.4, 0.15)],
	["Amber", Color(0.88, 0.55, 0.12)],
	["Green", Color(0.25, 0.52, 0.2)],
	["Blue", Color(0.25, 0.46, 0.85)],
	["Grey", Color(0.52, 0.57, 0.62)],
	["Ice", Color(0.62, 0.88, 0.98)],
	["Violet", Color(0.52, 0.3, 0.8)],
	["Gold", Color(1.0, 0.78, 0.25)],
]
## Skin tones per race, in the body texture's own terms: the skin is recoloured by tone / the texture's
## typical skin colour (AppearanceTex.skin_ref: humans ~(0.66, 0.46, 0.32), elves ~(0.76, 0.51, 0.37)), so
## the default entry (Light, Fair) is the body as made.
const SKIN := {
	"human": [
		["Porcelain", Color(0.8, 0.62, 0.5)],
		["Fair", Color(0.74, 0.54, 0.41)],
		["Light", Color(0.66, 0.46, 0.32)],
		["Olive", Color(0.6, 0.45, 0.28)],
		["Tan", Color(0.55, 0.37, 0.23)],
		["Brown", Color(0.43, 0.27, 0.17)],
		["Dark", Color(0.31, 0.19, 0.12)],
		["Deep", Color(0.22, 0.135, 0.085)],
	],
	"elf": [
		["Moonpale", Color(0.86, 0.68, 0.6)],
		["Fair", Color(0.76, 0.51, 0.37)],
		["Golden", Color(0.76, 0.56, 0.32)],
		["Bronze", Color(0.54, 0.35, 0.22)],
		["Ashen", Color(0.64, 0.6, 0.62)],
		["Twilight", Color(0.54, 0.45, 0.55)],
		["Sylvan", Color(0.6, 0.6, 0.42)],
	],
}
## Skin details: painted overlays on the body's own texture (art/tex/skin_details.py ->
## assets/chars/skin/<id>_<body>.png). "" = none.
const DETAILS := [["", "Smooth"], ["freckles", "Freckled"], ["weathered", "Weathered"], ["scars", "Scarred"],
	["woad", "War paint"], ["tattoo", "Tattooed"]]

const KEYS := ["hair", "hair_color", "beard", "eyes", "skin", "detail", "weight"]


## The look's defaults for a race and body (what heroes made before this look like).
static func defaults(race: String, sex: String) -> Dictionary:
	var elf := race == "elf"
	return {"hair": 0, "hair_color": 7 if elf else 2, "beard": 1 if sex == "Male" and not elf else 0,
		"eyes": 3 if elf else 0, "skin": 1 if elf else 2, "detail": 0, "weight": 0.0}


static func hair_styles(race: String, sex: String) -> Array:
	return HAIR.get("%s:%s" % [race, sex], HAIR["human:Male"])


static func skins(race: String) -> Array:
	return SKIN.get(race, SKIN["human"])


## A record's look, complete and in range ({} race -> {}).
static func of(rec: Dictionary, race: String, sex: String) -> Dictionary:
	if race == "":
		return {}
	var d := defaults(race, sex)
	var src = rec.get("look", rec)
	if src is String:
		src = decode(src)
	if not (src is Dictionary):
		return d
	for k in KEYS:
		if (src as Dictionary).has(k):
			d[k] = src[k]
	return clamp_look(d, race, sex)


static func clamp_look(d: Dictionary, race: String, sex: String) -> Dictionary:
	d["hair"] = clampi(int(d["hair"]), 0, hair_styles(race, sex).size() - 1)
	d["hair_color"] = clampi(int(d["hair_color"]), 0, HAIR_COLORS.size() - 1)
	d["beard"] = 1 if int(d["beard"]) != 0 else 0
	d["eyes"] = clampi(int(d["eyes"]), 0, EYE_COLORS.size() - 1)
	d["skin"] = clampi(int(d["skin"]), 0, skins(race).size() - 1)
	d["detail"] = clampi(int(d["detail"]), 0, DETAILS.size() - 1)
	d["weight"] = snappedf(clampf(float(d["weight"]), -1.0, 1.0), 0.05)
	return d


## Compact form for the realm (and its accounts file): "h.c.b.e.s.d.w" (w in hundredths).
static func encode(d: Dictionary) -> String:
	if d.is_empty():
		return ""
	return "%d.%d.%d.%d.%d.%d.%d" % [int(d.get("hair", 0)), int(d.get("hair_color", 0)), int(d.get("beard", 0)),
		int(d.get("eyes", 0)), int(d.get("skin", 0)), int(d.get("detail", 0)), roundi(float(d.get("weight", 0.0)) * 100.0)]


static func decode(s: String) -> Dictionary:
	var p := s.split(".")
	if p.size() != KEYS.size():
		return {}
	var d := {}
	for i in KEYS.size():
		if not p[i].is_valid_int():
			return {}
		d[KEYS[i]] = int(p[i])
	d["weight"] = float(d["weight"]) / 100.0
	return d


## The game-side values CharModel needs: {hair_style, beard, hair_tint, eye_tint, skin_tone, detail, weight}.
static func resolve(d: Dictionary, race: String, sex: String) -> Dictionary:
	if d.is_empty():
		return {}
	var c := clamp_look(d.duplicate(), race, sex)
	return {"hair_style": hair_styles(race, sex)[c["hair"]], "beard": c["beard"] == 1,
		"hair_tint": HAIR_COLORS[c["hair_color"]][1], "eye_tint": EYE_COLORS[c["eyes"]][1],
		"skin_tone": skins(race)[c["skin"]][1], "detail": DETAILS[c["detail"]][0], "weight": c["weight"]}


## A random look for this race and body (the creation screen's dice).
static func random(race: String, sex: String) -> Dictionary:
	var d := {"hair": randi() % hair_styles(race, sex).size(), "hair_color": randi() % HAIR_COLORS.size(),
		"beard": randi() % 2 if sex == "Male" else 0, "eyes": randi() % EYE_COLORS.size(),
		"skin": randi() % skins(race).size(), "detail": randi() % DETAILS.size(),
		"weight": snappedf(randf_range(-0.6, 0.8), 0.05)}
	if race == "human" and randf() < 0.7:     # (people mostly have hair of people's colours)
		d["hair_color"] = randi() % 11
	return d
