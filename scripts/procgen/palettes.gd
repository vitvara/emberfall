class_name Palettes
extends RefCounted
## Every biome and every settlement style has its own palette. Terrain, foliage, buildings and props
## take their colours ONLY from it. Each palette is a set of named ramps of 4 tones, dark → light:
## [shadow, mid, lit, highlight]. Shading picks a tone from the ramp instead of darkening a colour,
## so nothing outside the palette is drawn. At least 20 colours per palette (biomes 7 ramps × 4 = 28,
## settlements 6 × 4 = 24, plus a ramp for a themed material where a village has one: thatch, brick,
## moon; see VillageThemes).

## Biome palettes: the ground and nature.
const BIOME := {
	"meadow": {   # soft lowland: deep saturated greens, olive-brown soil, pale pebbles
		"grass":   ["#1e4a1d", "#2f6c22", "#4f9030", "#93b947"],
		"soil":    ["#35281a", "#563f27", "#7b5c39", "#a98a5c"],
		"rock":    ["#3a3a40", "#5c5a5d", "#86827a", "#b5af9e"],
		"water":   ["#1a4866", "#2f7591", "#b9a878", "#e2d6a6"],   # deep, shallow, wet sand, dry sand
		"foliage": ["#12331a", "#1f4f24", "#3a7a2b", "#76aa3b"],
		"accent":  ["#e9c63b", "#e07b2b", "#f3f0df", "#9a60b2"],   # flowers, lights
		"bark":    ["#2c1f16", "#4d3626", "#735339", "#9c7a57"],
	},
	"hills": {    # temperate forest hills: cooler greens, darker loam, mossy grey stone
		"grass":   ["#173f22", "#255e2a", "#3f8034", "#7aa847"],
		"soil":    ["#2e2219", "#4b3826", "#6c5236", "#937652"],
		"rock":    ["#34383a", "#545a58", "#7c807a", "#a9ab9f"],
		"water":   ["#173f5a", "#2a6a82", "#a59a72", "#cfc59a"],
		"foliage": ["#0f2c19", "#1a4622", "#2f6a2c", "#5f963a"],
		"accent":  ["#f0d24a", "#c9572c", "#eef0e4", "#6f7fc8"],
		"bark":    ["#261b14", "#433022", "#654a33", "#8c6c4d"],
	},
	"highland": { # cold uplands: olive and straw grass, slate rock, heather
		"grass":   ["#2c3d21", "#46592b", "#6c7b3a", "#a4a35a"],
		"soil":    ["#2d2621", "#4a3d31", "#6b5a47", "#968067"],
		"rock":    ["#2f3138", "#4f525c", "#777b84", "#a8abb0"],
		"water":   ["#1b3a52", "#2f5f78", "#8f8a78", "#bdb59c"],
		"foliage": ["#152a1e", "#22412a", "#365c35", "#5f7f45"],
		"accent":  ["#8a4f8c", "#c47bb0", "#e8e6dc", "#d9b846"],   # heather, snow, gorse
		"bark":    ["#24201d", "#3f3730", "#5f5448", "#887a68"],
	},
	"coast": {    # sunny coast: bright greens, sandy soil, pale cliffs, turquoise sea
		"grass":   ["#22501f", "#367627", "#5b9a34", "#a2c255"],
		"soil":    ["#4a3820", "#6e5532", "#977649", "#c2a473"],
		"rock":    ["#4a4640", "#6f6a61", "#9a9384", "#cbc3ae"],
		"water":   ["#0f4f6e", "#1f8ea6", "#cdbb85", "#efe3b5"],
		"foliage": ["#163a1c", "#255a25", "#438230", "#86b445"],
		"accent":  ["#f2d04a", "#e88a3a", "#fbf8ec", "#4fb5c9"],
		"bark":    ["#33281d", "#57452f", "#80684a", "#ad916b"],
	},
	"autumn": {   # golden autumn woods: olive-gold grass, orange and red crowns, dark wet bark
		"grass":   ["#3a3a1a", "#5c5a24", "#868034", "#b8ad52"],
		"soil":    ["#33241a", "#55392a", "#7a553c", "#a37c58"],
		"rock":    ["#3a3634", "#5c5652", "#86807a", "#b0a99f"],
		"water":   ["#1e3f52", "#336a7c", "#a89870", "#d0c296"],
		"foliage": ["#5a1e12", "#9a3a16", "#d8701f", "#f4b43e"],
		"accent":  ["#f2d04a", "#c4402a", "#f6eedc", "#7a4a9a"],
		"bark":    ["#1e1612", "#3a2a20", "#5a4232", "#7e6148"],
	},
	"mystic": {   # enchanted glade: indigo-violet moss lit teal at the tips, teal crowns with pale mint light, violet bark
		"grass":   ["#241e3a", "#383056", "#4a4c70", "#6e8e96"],
		"soil":    ["#2a2230", "#443850", "#665a76", "#9488a6"],
		"rock":    ["#2c2a3a", "#48465c", "#6c6a84", "#9a98b2"],
		"water":   ["#14365a", "#2a6a96", "#8aa4b0", "#c2d6da"],
		"foliage": ["#0e2e34", "#17585a", "#2f9a86", "#9cf0c8"],
		"accent":  ["#b48cff", "#ff9ad6", "#eafff6", "#6ae0ff"],
		"bark":    ["#221c2e", "#3e3352", "#615478", "#9286a8"],
	},
}

## Settlement palettes: buildings, roofs, cloth and trim.
const CITY := {
	"millbrook": {   # timber-and-plaster farming village
		"plaster": ["#8f7f62", "#b8a681", "#dacba0", "#f1e7c6"],
		"timber":  ["#2a1b12", "#43291a", "#633f26", "#8a5d38"],
		"roof":    ["#4a1e16", "#73301f", "#9c4a2a", "#c87443"],   # red clay shingles
		"stone":   ["#3e3b39", "#615c56", "#8a8378", "#b5ad9b"],
		"cloth":   ["#3f2a4d", "#5f3f6e", "#8a6595", "#c1a3c4"],
		"accent":  ["#ffcf7a", "#2e5a7a", "#c9a23a", "#1c1410"],   # window glow, door paint, brass, iron
		"thatch":  ["#6a5426", "#9a7e3c", "#c4a456", "#e6cc84"],   # golden straw
	},
	"highland_hold": {   # grey stone and dark slate, little timber
		"plaster": ["#5d5d5c", "#7f7e79", "#a3a198", "#c7c4b8"],
		"timber":  ["#23190f", "#3a2a1a", "#563e26", "#7a5a38"],
		"roof":    ["#1d222b", "#2f3744", "#465263", "#6c7a8c"],   # slate
		"stone":   ["#2f2f33", "#4c4c52", "#717179", "#9c9ca2"],
		"cloth":   ["#4a1616", "#6e2420", "#9a3a2e", "#c96a50"],
		"accent":  ["#ffc66b", "#6b4c2a", "#b8b8b8", "#141416"],
	},
	"castle": {   # pale limestone keep, blue roofs, royal banners
		"plaster": ["#8c8576", "#b0a894", "#d1c9b2", "#ebe4cf"],
		"timber":  ["#2b1d13", "#45301f", "#664a30", "#8d6a46"],
		"roof":    ["#1b2a4a", "#2a4170", "#3f5e9a", "#6f8fc4"],
		"stone":   ["#55504a", "#7a746a", "#a29b8c", "#c9c2af"],
		"cloth":   ["#5a1218", "#861e24", "#b4312e", "#e0b04a"],   # crimson and gold
		"accent":  ["#ffd27e", "#2c2c34", "#d6b45a", "#101014"],
	},
	"hollowmere": {   # hill village: grey fieldstone, whitewash, blue-grey slate, oak
		"plaster": ["#8a8a80", "#adaa9c", "#cfcbb8", "#ece8d6"],
		"timber":  ["#24190f", "#3d2a1a", "#5b3f27", "#7f5c3a"],
		"roof":    ["#1f2a36", "#33465a", "#4d6780", "#7690a6"],   # blue-grey slate
		"stone":   ["#3a3c3c", "#5c5f5c", "#858780", "#b0b0a4"],
		"cloth":   ["#1f3a2c", "#2f5a40", "#4a8058", "#86b084"],
		"accent":  ["#ffd07e", "#3a5a6e", "#b89a52", "#141414"],
	},
	"emberleaf": {   # autumn village: ochre plaster, dark timber, deep red-brown roofs, copper
		"plaster": ["#8c6a40", "#b48c56", "#d8b276", "#f0d6a2"],
		"timber":  ["#1e130c", "#352014", "#53331f", "#764b2e"],
		"roof":    ["#3e1410", "#62201a", "#8c3424", "#b85436"],   # deep red clay
		"stone":   ["#3c3530", "#5e544a", "#847868", "#ab9d88"],
		"cloth":   ["#5a2410", "#8a3a16", "#c0601e", "#eea040"],
		"accent":  ["#ffc066", "#6a2a1a", "#c88a3a", "#160e0a"],
		"brick":   ["#4c2216", "#7c3a22", "#a65a36", "#cc8456"],   # orange-red brick (not the roof's deep red)
	},
	"glimmerwood": {   # mystic village: lilac plaster, violet timber, teal slate, mint lamps
		"plaster": ["#7a6e92", "#9c90b6", "#c0b6d6", "#e4ddf2"],
		"timber":  ["#1e1630", "#32264c", "#4c3c6e", "#6c5a92"],
		"roof":    ["#123a40", "#1c5a60", "#2c8686", "#5cbab0"],   # teal slate
		"stone":   ["#2e2c3e", "#4a4860", "#6c6a86", "#9896b2"],
		"cloth":   ["#3a1a5a", "#5a2a86", "#8a4ab8", "#c48ae8"],
		"accent":  ["#9cf0d0", "#2a1e48", "#b48cff", "#0e0c18"],   # mint lamp glow
		"moon":    ["#5e5a80", "#8c88b0", "#bcb8dc", "#e8e6fa"],   # moonstone
	},
	"camp": {   # canvas tents, hide, rope and poles
		"plaster": ["#6e6248", "#958664", "#bcac85", "#ddd0a8"],   # canvas
		"timber":  ["#2e2116", "#4a3522", "#6b4e33", "#8f6c49"],
		"roof":    ["#4d3b26", "#6e5434", "#937245", "#b9965e"],   # hide
		"stone":   ["#3b3835", "#5b5650", "#807a70", "#a8a091"],
		"cloth":   ["#4d1f12", "#7a311a", "#a84b24", "#d27a3d"],
		"accent":  ["#ffb35a", "#d8c690", "#9a8a6a", "#1a140f"],
	},
}

## Settlement styles: which tone textures and kit pieces a settlement uses (its colours come from CITY).
## age: how crooked its buildings are (BuildingGen._warp: lean, bellied walls, sagging ridges).
const STYLE := {
	"millbrook":     {"roof_tex": "shingle", "window": "window_shutter", "age": 0.9},
	"highland_hold": {"roof_tex": "slate", "window": "window_shutter", "age": 0.6},
	"castle":        {"roof_tex": "slate", "window": "window_arch", "age": 0.3},
	"camp":          {"roof_tex": "shingle", "window": "window_shutter", "age": 0.5},
	"hollowmere":    {"roof_tex": "slate", "window": "window_shutter", "age": 0.7},
	"emberleaf":     {"roof_tex": "shingle", "window": "window_shutter", "age": 0.95},
	"glimmerwood":   {"roof_tex": "scale", "window": "window_arch", "age": 0.85},
}

const RAMPS_BIOME := ["grass", "soil", "rock", "water", "foliage", "accent", "bark"]
const RAMPS_CITY := ["plaster", "timber", "roof", "stone", "cloth", "accent"]


static func biome(id: String) -> Dictionary:
	return _colors(BIOME[id])


static func city(id: String) -> Dictionary:
	return _colors(CITY[id])


## ramp name → Array[Color] (4 tones)
static func _colors(p: Dictionary) -> Dictionary:
	var out := {}
	for k in p:
		var ramp: Array = []
		for hx in p[k]:
			ramp.append(Color.html(hx))
		out[k] = ramp
	return out


## Every colour in a palette, flat (for swatches and for checking).
static func all_colors(p: Dictionary) -> Array:
	var out: Array = []
	for k in p:
		out.append_array(p[k])
	return out
