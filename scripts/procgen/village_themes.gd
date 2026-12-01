class_name VillageThemes
extends RefCounted
## Every village has a THEME: what its houses are built of, what its roofs are, what its streets are
## paved with, and its own set of decorations and gardens. A theme only picks materials, shapes and
## props; the colours still come from the village's palette (Palettes.CITY) under the palette rule.
##
##   walls    [[material, weight], ...]: the ground-floor wall of each house is drawn by weight.
##            Materials (BuildingGen.MATERIALS): plaster (wattle and daub, timber-framed), render
##            (whitewash over stone, no frame), stone (ashlar), fieldstone (rubble), brick, boards
##            (weatherboard siding), moonstone (big dressed blocks). "a/b" = a on the ground floor,
##            b on the floors above (a brick base under a timber-framed upper storey).
##   inn, tower  the walls of the inn on the square and of the watchtower.
##   roofs    [[material, weight], ...]: roof (the palette's roof ramp in the style's roof_tex),
##            roof_wood (wooden shingles), thatch (straw, thick and soft-edged).
##   path     the village's streets and lanes (inside the village; outside it they turn back to dirt):
##            dirt, flagstone, brick (herringbone), hexpave (moonstone hexes with glowing seams).
##   square   the same for the square round the well.
##   lantern  the village's lantern (one of its town decorations).
##   town     7 decorations for the streets and the square (proof 2: art/models/village_decor.py).
##   way      3 decorations along the paths: a fence, and two more.
##   gardens  at least 2 garden kinds; each village gets at least 2 gardens.

const THEMES := {
	"millbrook": {
		"name": "Harvest Hamlet", "biome": "meadow",
		"blurb": "A farming hamlet: wattle-and-daub cottages in oak frames, plank barns, deep straw thatch, and dirt lanes worn by carts.",
		"walls": [["plaster", 0.55], ["boards", 0.3], ["fieldstone", 0.15]],
		"roofs": [["thatch", 0.65], ["roof", 0.35]],
		"inn": "fieldstone/plaster", "tower": "fieldstone",
		"path": "dirt", "square": "dirt",
		"lantern": "crook_lantern",
		"town": ["crook_lantern", "hay_cart", "scarecrow", "trough_wood", "grain_sacks", "hay_stack", "flower_tub"],
		"way": ["wattle_fence", "straw_bale", "milepost"],
		"gardens": ["cabbage_patch", "sunflower_patch"],
	},
	"hollowmere": {
		"name": "Shepherd's Hold", "biome": "hills",
		"blurb": "Grey fieldstone cottages and whitewashed walls under blue-grey slate, flagstone lanes, dry-stone walls across the hills.",
		"walls": [["fieldstone", 0.5], ["render", 0.35], ["boards", 0.15]],
		"roofs": [["roof", 0.8], ["roof_wood", 0.2]],
		"inn": "fieldstone/render", "tower": "fieldstone",
		"path": "flagstone", "square": "flagstone",
		"lantern": "pillar_lantern",
		"town": ["pillar_lantern", "pump_trough", "wool_bales", "millstone", "stone_bench", "log_pile", "slate_stack"],
		"way": ["drystone_wall", "waystone", "hurdle_gate"],
		"gardens": ["herb_beds", "kale_beds"],
	},
	"emberleaf": {
		"name": "Cider Town", "biome": "autumn",
		"blurb": "Red brick and ochre plaster under deep-red clay tiles, herringbone brick streets, copper lamps and wrought iron, cider in every cellar.",
		"walls": [["brick", 0.45], ["brick/plaster", 0.3], ["plaster", 0.25]],
		"roofs": [["roof", 0.75], ["roof_wood", 0.25]],
		"inn": "brick/plaster", "tower": "brick",
		"path": "brick", "square": "brick",
		"lantern": "scroll_lantern",
		"town": ["scroll_lantern", "cider_barrels", "apple_crates", "pumpkin_pile", "brazier", "cider_press", "harvest_banner"],
		"way": ["iron_railing", "cider_barrel", "brick_bollard"],
		"gardens": ["pumpkin_patch", "apple_orchard"],
	},
	"glimmerwood": {
		"name": "Moonstone Grove", "biome": "mystic",
		"blurb": "Pale moonstone halls and carved violet wood under teal fish-scale roofs, hex-paved paths with glowing seams, crystals and mint lamplight.",
		"walls": [["moonstone", 0.45], ["plaster", 0.35], ["boards", 0.2]],
		"roofs": [["roof", 1.0]],
		"inn": "moonstone/plaster", "tower": "moonstone",
		"path": "hexpave", "square": "hexpave",
		"lantern": "crystal_lantern",
		"night_lamp": "#ffb46e", "night_window": "#ffb35e",   # warm lamplight and windows in the moonlit night
		"town": ["crystal_lantern", "glowcaps", "rune_monolith", "crystal_cluster", "chime_arch", "root_bench", "star_planter"],
		"way": ["root_fence", "path_crystal", "rune_marker"],
		"gardens": ["moonflower_bed", "glowcap_garden"],
	},
}


## Paving (Terrain3D textures, art/tex/terrain.py): painted tone, uv scale (tiles per metre), and the
## palette tones of the village using it, dark → light (the joints take the first one: Glimmerwood's
## glow colour makes its seams shine).
const PATHS := {
	"brick": {"tex": "brick_path", "uv": 0.45, "tones": ["timber:0", "brick:0", "brick:1", "brick:2", "brick:3"]},
	"flagstone": {"tex": "flagstone", "uv": 0.42, "tones": ["timber:0", "stone:0", "stone:1", "stone:2", "stone:3"]},
	"hexpave": {"tex": "hexpave", "uv": 0.3, "tones": ["accent:0", "stone:2", "moon:0", "moon:1", "moon:2"]},
}
## Garden kinds: the crop planted in rows (art/models/village_decor.py), row and plant spacing (metres),
## and the plot size (whole fence pieces: 3 m).
const GARDENS := {
	"cabbage_patch": {"crop": "cabbage", "row": 1.0, "gap": 0.75, "size": Vector2(9, 6)},
	"sunflower_patch": {"crop": "sunflower", "row": 1.1, "gap": 0.8, "size": Vector2(6, 6)},
	"herb_beds": {"crop": "herb_tuft", "row": 0.9, "gap": 0.6, "size": Vector2(9, 6)},
	"kale_beds": {"crop": "kale", "row": 1.0, "gap": 0.7, "size": Vector2(9, 6)},
	"pumpkin_patch": {"crop": "pumpkin_vine", "row": 1.5, "gap": 1.3, "size": Vector2(9, 6)},
	"apple_orchard": {"crop": "apple_tree", "row": 3.6, "gap": 3.6, "size": Vector2(12, 9)},
	"moonflower_bed": {"crop": "moonflower", "row": 0.8, "gap": 0.55, "size": Vector2(6, 6)},
	"glowcap_garden": {"crop": "glowcap_small", "row": 0.9, "gap": 0.7, "size": Vector2(9, 6)},
}
## Each decoration: [footprint radius (m), where it goes (lamp, square, door, way, fence, crop), blocks heroes].
## (VillageDecor places them; PrologueWorld makes the blocking ones solid.)
const DECOR := {
	"crook_lantern": [0.45, "lamp", true], "hay_cart": [1.9, "square", true], "scarecrow": [0.6, "garden", true],
	"trough_wood": [1.2, "square", true], "grain_sacks": [0.75, "door", true], "hay_stack": [1.5, "door", true],
	"flower_tub": [0.6, "door", true], "wattle_fence": [0.3, "fence", true], "straw_bale": [0.8, "way", true],
	"milepost": [0.45, "way", true], "cabbage": [0.3, "crop", false], "sunflower": [0.3, "crop", false],
	"pillar_lantern": [0.5, "lamp", true], "pump_trough": [1.4, "square", true], "wool_bales": [0.95, "door", true],
	"millstone": [0.9, "door", true], "stone_bench": [1.05, "square", true], "log_pile": [1.0, "door", true],
	"slate_stack": [0.95, "door", true], "drystone_wall": [0.35, "fence", true], "waystone": [0.5, "way", true],
	"hurdle_gate": [1.1, "way", true], "herb_tuft": [0.25, "crop", false], "kale": [0.3, "crop", false],
	"scroll_lantern": [0.45, "lamp", true], "cider_barrels": [1.0, "door", true], "apple_crates": [0.95, "door", true],
	"pumpkin_pile": [0.95, "door", true], "brazier": [0.65, "square", true], "cider_press": [1.0, "square", true],
	"harvest_banner": [0.7, "square", true], "iron_railing": [0.3, "fence", true], "cider_barrel": [0.5, "way", true],
	"brick_bollard": [0.35, "way", true], "pumpkin_vine": [0.45, "crop", false], "apple_tree": [0.4, "crop", true],
	"crystal_lantern": [0.45, "lamp", true], "glowcaps": [0.85, "door", true], "rune_monolith": [0.75, "square", true],
	"crystal_cluster": [0.85, "square", true], "chime_arch": [1.3, "square", false], "root_bench": [1.1, "square", true],
	"star_planter": [0.75, "door", true], "root_fence": [0.3, "fence", true], "path_crystal": [0.3, "way", true],
	"rune_marker": [0.4, "way", true], "moonflower": [0.25, "crop", false], "glowcap_small": [0.3, "crop", false],
}
## Decorations that give light: [where the glow sits (piece space, Godot axes), range (m), energy, colour,
## particles]. Particles (a few each, PrologueWorld._decor_fx): motes drifting round a lamp, embers rising
## from a fire, sparkles on a crystal, spores floating off glowcaps.
## Colour: "glow" = the village palette's lamp colour (accent 0), "crystal" = its brightest cloth tone,
## "lamp" = lanterns and fires: the glow colour by day, the theme's warm "night_lamp" in a night village.
## Small and dim on purpose by day: pools of light for mood, not daylight (PrologueWorld adds them, no
## shadows). In a night village (its biome's Atmosphere mood has "night") they burn brighter: NIGHT_LIGHT.
const LIGHTS := {
	"crook_lantern": [Vector3(0.62, 2.45, 0), 6.0, 0.9, "lamp", "motes"],
	"pillar_lantern": [Vector3(0, 1.75, 0), 5.5, 0.9, "lamp", "motes"],
	"scroll_lantern": [Vector3(0.85, 2.28, 0), 6.0, 0.9, "lamp", "motes"],
	"crystal_lantern": [Vector3(0, 3.15, 0), 6.0, 0.9, "lamp", "sparkle"],
	"brazier": [Vector3(0, 1.3, 0), 6.5, 1.3, "lamp", "embers"],
	"crystal_cluster": [Vector3(0, 1.0, 0), 4.5, 0.7, "crystal", "sparkle"],
	"path_crystal": [Vector3(0, 0.55, 0), 3.0, 0.55, "glow", "sparkle"],
	"rune_monolith": [Vector3(0, 1.6, 0.6), 4.0, 0.6, "glow", "motes"],
	"rune_marker": [Vector3(0, 0.45, 0.5), 2.5, 0.45, "glow", "motes"],
	"star_planter": [Vector3(0, 1.05, 0), 3.5, 0.55, "glow", "sparkle"],
	"glowcaps": [Vector3(0, 1.45, 0), 4.0, 0.55, "glow", "spores"],
}
## A night village's lights (scale on the LIGHTS values; the lamp, window and crystal materials glow
## brighter too: BuildingGen.NIGHT_GLOW). Day villages keep the plain values.
const NIGHT_LIGHT := {"energy": 7.0, "range": 1.5, "attenuation": 1.6, "specular": 0.35}
const PATH_SLOT0 := 28   # Terrain3D slots after the 8 base + 5 biomes × 4 (PrologueData); 32 at most


## City → its paving's Terrain3D slot (villages on dirt have none).
static func path_slots() -> Dictionary:
	var out := {}
	for c in THEMES:
		if String(THEMES[c].get("path", "dirt")) != "dirt":
			out[c] = PATH_SLOT0 + out.size()
	return out


static func of(city: String) -> Dictionary:
	return THEMES.get(city, {})


## How much a city's village is a night scene (0 day .. 1 night): its biome mood's "night" (Glimmerwood).
static func night(city: String) -> float:
	var t := of(city)
	if t.is_empty():
		return 0.0
	return clampf(float(Atmosphere.mood(String(t.get("biome", "hills"))).get("night", 0.0)), 0.0, 1.0)


## A weighted pick from [[value, weight], ...] (or `fallback` when the list is empty).
static func pick(list: Array, rng: RandomNumberGenerator, fallback: String) -> String:
	if list.is_empty():
		return fallback
	var total := 0.0
	for e in list:
		total += float(e[1])
	var r := rng.randf() * total
	for e in list:
		r -= float(e[1])
		if r <= 0.0:
			return String(e[0])
	return String(list[-1][0])


## "brick/plaster" → ["brick", "plaster"]; "fieldstone" → ["fieldstone", "fieldstone"].
static func wall_pair(w: String) -> Array:
	if "/" in w:
		return [w.get_slice("/", 0), w.get_slice("/", 1)]
	return [w, w]
