class_name OutfitDye
extends RefCounted
## Dyes for the downloaded prebuilt outfits (Quaternius Ranger / Peasant) that NPCs wear (CharModel.create_outfit).
## The outfit's atlas is split into named regions (art/tex/outfit_dye.py -> assets/chars/outfit/<outfit>.json);
## a dye names a colour, a pattern, or both, per region:
##   {"tex": 0 | 1 (the pack's own colouring or its variant), "wear": 0..1,
##    "colors": {region: Color or COLORS name}, "patterns": {region: [kind, size m, strength, Color or name]}}
## Pattern kinds: "stripes" (across), "pinstripe" (down), "checks", "plaid", "quilt", "dots".

const OUTFITS := ["Ranger", "Peasant"]
const DIR := "res://assets/chars/outfit/"
const KINDS := {"stripes": 1, "pinstripe": 2, "checks": 3, "plaid": 4, "quilt": 5, "dots": 6}

## Dye colours (sRGB): a village's cloth, leather and metal.
const COLORS := {
	"undyed": Color(0.62, 0.56, 0.44), "linen": Color(0.78, 0.72, 0.6), "white": Color(0.86, 0.84, 0.8),
	"charcoal": Color(0.16, 0.15, 0.15), "black": Color(0.08, 0.08, 0.09), "ash": Color(0.45, 0.44, 0.42),
	"madder": Color(0.62, 0.14, 0.1), "crimson": Color(0.5, 0.06, 0.08), "rust": Color(0.6, 0.28, 0.12),
	"ochre": Color(0.72, 0.52, 0.18), "saffron": Color(0.86, 0.66, 0.16), "mustard": Color(0.6, 0.5, 0.15),
	"moss": Color(0.3, 0.38, 0.16), "forest": Color(0.12, 0.28, 0.14), "sage": Color(0.48, 0.55, 0.42),
	"teal": Color(0.1, 0.38, 0.4), "woad": Color(0.2, 0.3, 0.55), "navy": Color(0.1, 0.13, 0.3),
	"sky": Color(0.45, 0.6, 0.78), "plum": Color(0.36, 0.14, 0.32), "lilac": Color(0.58, 0.48, 0.7),
	"rose": Color(0.75, 0.45, 0.48), "brown": Color(0.36, 0.22, 0.12), "tan": Color(0.6, 0.44, 0.28),
	"chestnut": Color(0.4, 0.18, 0.1), "oxblood": Color(0.3, 0.08, 0.07),
	"iron": Color(0.5, 0.52, 0.54), "brass": Color(0.72, 0.56, 0.26), "gold": Color(0.85, 0.68, 0.3),
	"copper": Color(0.7, 0.4, 0.24),
}

static var _info := {}


## The outfit's regions: {"names": {name: [slots]}, "ref": [8 sRGB colours], "skin": slot or -1}. (One name can
## take several regions: clustering split one cloth by its painted shading.)
static func info(outfit: String) -> Dictionary:
	if _info.has(outfit):
		return _info[outfit]
	var out := {"names": {}, "ref": [], "skin": -1}
	var f := FileAccess.open(DIR + outfit.to_lower() + ".json", FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			var refs := []
			var vrefs := []
			for r in d.get("regions", []):
				var b: Array = r["base"]
				var v: Array = r.get("variant", b)
				refs.append(Color(b[0], b[1], b[2]))
				vrefs.append(Color(v[0], v[1], v[2]))
			out["ref"] = refs
			out["ref_variant"] = vrefs   # (the pack's other colouring: its regions' own mean colours)
			var names: Dictionary = d.get("names", {})
			for k in names:      # (json: {"0": "tunic", "1": "tunic", ...})
				var nm := String(names[k])
				if not out["names"].has(nm):
					out["names"][nm] = []
				out["names"][nm].append(int(k))
				if nm == "skin":
					out["skin"] = int(k)
	_info[outfit] = out
	return out


static func region_names(outfit: String) -> Array:
	var n: Dictionary = info(outfit)["names"]
	var out := n.keys()
	out.sort_custom(func(a, b): return int(n[a][0]) < int(n[b][0]))
	return out


static func _color(v) -> Color:
	if v is Color:
		return v
	return COLORS.get(String(v), Color.WHITE)


static func _slots(outfit: String, region) -> Array:
	if region is int:
		return [region]
	var s := String(region)
	if s.is_valid_int():
		return [int(s)]
	return info(outfit)["names"].get(s, [])


## The dye shader's parameters for a dye.
static func params(outfit: String, dye: Dictionary) -> Dictionary:
	var inf := info(outfit)
	var ref := PackedVector3Array()
	var dyes := PackedVector4Array()
	var pat := PackedVector3Array()
	var pcol := PackedVector3Array()
	var refs: Array = inf.get("ref_variant", []) if int(dye.get("tex", 0)) == 1 else inf["ref"]
	for i in 8:
		var r: Color = refs[i] if i < refs.size() else Color(0.5, 0.5, 0.5)
		ref.append(Vector3(r.r, r.g, r.b))
		dyes.append(Vector4(1, 1, 1, 0))
		pat.append(Vector3.ZERO)
		pcol.append(Vector3.ONE)
	var cols: Dictionary = dye.get("colors", {})
	for k in cols:
		for i in _slots(outfit, k):
			if i >= 0 and i < 8:
				var c := _color(cols[k])
				dyes[i] = Vector4(c.r, c.g, c.b, 1.0)
	var pats: Dictionary = dye.get("patterns", {})
	for k in pats:
		var p: Array = pats[k]
		for i in _slots(outfit, k):
			if i >= 0 and i < 8 and p.size() >= 4:
				pat[i] = Vector3(float(KINDS.get(String(p[0]), 0)), float(p[1]), float(p[2]))
				var c := _color(p[3])
				pcol[i] = Vector3(c.r, c.g, c.b)
	return {"ref": ref, "dye": dyes, "pat": pat, "pat_col": pcol, "skin_region": int(inf["skin"]),
		"wear": float(dye.get("wear", 0.0))}


# ------------------------------------------------------------------ NPC roles

## Roles an NPC can be dressed for: the outfit, the colours each region picks from, patterns it may have,
## how worn its clothes are, and the hood / pauldron chances. npc() makes a whole NPC from one.
const ROLES := {
	"farmer": {"outfit": "Peasant", "tex": [0, 1], "wear": [0.4, 0.85],
		"colors": {"shirt": ["linen", "undyed", "white", "sage"], "breeches": ["brown", "chestnut", "moss", "ash", "tan"],
			"jerkin": ["tan", "brown", "ochre"], "belt": ["brown", "chestnut"]},
		"patterns": {"shirt": [0.15, ["stripes", 0.05, 0.6], ["sky", "madder", "brown"]]}},
	"villager": {"outfit": "Peasant", "tex": [0, 1], "wear": [0.1, 0.5],
		"colors": {"shirt": ["linen", "sky", "rose", "saffron", "sage", "lilac", "white"],
			"breeches": ["navy", "forest", "brown", "plum", "charcoal", "rust"],
			"jerkin": ["tan", "rust", "madder", "mustard", "teal", "brown"], "belt": ["brown", "chestnut", "black"]},
		"patterns": {"breeches": [0.25, ["checks", 0.06, 0.5], ["charcoal", "ochre", "linen"]],
			"shirt": [0.2, ["stripes", 0.04, 0.7], ["madder", "woad", "forest"]],
			"jerkin": [0.15, ["plaid", 0.09, 0.8], ["ochre", "crimson", "navy"]]}},
	"merchant": {"outfit": "Peasant", "tex": [1], "wear": [0.0, 0.2],
		"colors": {"shirt": ["white", "saffron", "sky"], "breeches": ["plum", "crimson", "navy", "teal"],
			"jerkin": ["oxblood", "plum", "teal", "navy"], "belt": ["chestnut"], "metal": ["gold", "brass"]},
		"patterns": {"breeches": [0.5, ["pinstripe", 0.05, 0.6], ["gold", "linen"]],
			"jerkin": [0.4, ["quilt", 0.07, 0.8], ["gold", "brass"]]}},
	"guard": {"outfit": "Ranger", "tex": [0], "wear": [0.1, 0.4], "pauldron": 1.0,
		"colors": {"vest": ["madder", "crimson", "navy", "woad"], "clothes": ["charcoal", "ash", "black"],
			"skirt": ["oxblood", "navy", "charcoal"], "leather": ["brown", "chestnut", "black"], "straps": ["black", "brown"],
			"metal": ["iron"], "studs": ["iron", "brass"]},
		"patterns": {"vest": [0.3, ["stripes", 0.12, 0.8], ["gold", "white"]]}},
	"hunter": {"outfit": "Ranger", "tex": [0, 1], "wear": [0.3, 0.75], "hood": 0.5,
		"colors": {"vest": ["moss", "forest", "sage", "brown", "rust"], "clothes": ["brown", "forest", "charcoal", "tan"],
			"skirt": ["brown", "tan", "chestnut"], "leather": ["brown", "chestnut", "tan"]}},
	"noble": {"outfit": "Ranger", "tex": [0], "wear": [0.0, 0.1],
		"colors": {"vest": ["crimson", "plum", "navy", "teal"], "clothes": ["white", "charcoal", "linen"],
			"skirt": ["crimson", "plum", "navy", "teal"], "leather": ["black", "oxblood"], "straps": ["black"],
			"metal": ["gold"], "studs": ["gold"], "trim": ["gold"]},
		"patterns": {"skirt": [0.7, ["quilt", 0.06, 0.9], ["gold"]], "vest": [0.3, ["pinstripe", 0.04, 0.5], ["gold"]]}},
	"bandit": {"outfit": "Ranger", "tex": [0, 1], "wear": [0.5, 0.9], "hood": 0.8,
		"colors": {"vest": ["charcoal", "black", "oxblood", "brown"], "clothes": ["black", "charcoal", "brown"],
			"skirt": ["black", "oxblood"], "leather": ["black", "brown"]}},
	"elder": {"outfit": "Peasant", "tex": [1], "wear": [0.1, 0.3],
		"appearance": {"hair_color": [9, 10], "detail": [2], "weight": [-0.3, 0.0, 0.3]},
		"colors": {"shirt": ["linen", "white"], "breeches": ["charcoal", "navy", "plum"], "jerkin": ["oxblood", "forest", "navy"],
			"belt": ["chestnut", "black"], "metal": ["brass"]},
		"patterns": {"jerkin": [0.6, ["quilt", 0.06, 0.7], ["brass", "ochre"]]}},
	"priest": {"outfit": "Peasant", "tex": [0], "wear": [0.0, 0.2],
		"colors": {"shirt": ["white", "linen"], "breeches": ["white", "linen", "sky"], "jerkin": ["saffron", "sky", "white"],
			"belt": ["gold", "chestnut"], "metal": ["gold"]},
		"patterns": {"jerkin": [0.5, ["pinstripe", 0.03, 0.6], ["gold", "sky"]]}},
}


static func _pick(rng: RandomNumberGenerator, a: Array):
	return a[rng.randi() % a.size()]


## A dye for a role (random within it).
static func dye_for(role: String, rng: RandomNumberGenerator) -> Dictionary:
	var r: Dictionary = ROLES.get(role, ROLES["villager"])
	var w: Array = r.get("wear", [0.0, 0.3])
	var d := {"tex": int(_pick(rng, r.get("tex", [0]))), "wear": snappedf(rng.randf_range(w[0], w[1]), 0.05),
		"colors": {}, "patterns": {}}
	for k in r.get("colors", {}):
		d["colors"][k] = _pick(rng, r["colors"][k])
	for k in r.get("patterns", {}):
		var p: Array = r["patterns"][k]
		if rng.randf() < float(p[0]):
			var spec: Array = p[1]
			var cols: Array = p[2]
			d["patterns"][k] = [spec[0], spec[1], spec[2], _pick(rng, cols)]
	return d


## A whole NPC for CharModel.create_outfit (and MobRig: {"kind": "outfit", ...}): race and body, a look
## (Appearance: hair, eyes, skin, build), the role's outfit and a dye from it. seed: the same NPC every time.
## race / body: "" = random (mostly human).
static func npc(role: String, seed: int, race := "", body := "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var r: Dictionary = ROLES.get(role, ROLES["villager"])
	var rc := race if race != "" else ("elf" if rng.randf() < 0.25 else "human")
	var sx := body if body != "" else ("Female" if rng.randf() < 0.5 else "Male")
	var lk := {"weight": snappedf(clampf(rng.randfn(0.1, 0.4), -0.8, 1.0), 0.05)}   # (people come in all builds)
	var styles := Appearance.hair_styles(rc, sx)
	lk["hair"] = rng.randi() % styles.size()
	if styles[lk["hair"]] == "Bald" and rng.randf() < 0.7:     # (a shaved head now and then, not every fifth NPC)
		lk["hair"] = rng.randi() % (styles.size() - 1)
	lk["hair_color"] = rng.randi() % (11 if rc == "human" else Appearance.HAIR_COLORS.size())
	lk["eyes"] = rng.randi() % Appearance.EYE_COLORS.size()
	lk["skin"] = rng.randi() % Appearance.skins(rc).size()
	lk["detail"] = 0 if rng.randf() < 0.55 else rng.randi() % Appearance.DETAILS.size()
	lk["beard"] = 1 if sx == "Male" and rng.randf() < 0.6 else 0
	var fixed: Dictionary = r.get("appearance", {})       # (a role's own looks: an elder's grey hair)
	for k in fixed:
		lk[k] = _pick(rng, fixed[k])
	return {"kind": "outfit", "race": rc, "body": sx, "outfit": r["outfit"], "look": lk, "dye": dye_for(role, rng),
		"hood": rng.randf() < float(r.get("hood", 0.0)), "pauldron": rng.randf() < float(r.get("pauldron", 0.0)),
		"role": role}
