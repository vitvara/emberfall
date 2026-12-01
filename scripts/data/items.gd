class_name Items
extends RefCounted
## Every item the hero can carry and wear. Outfit pieces are painted on the hero's body texture
## (art/models/armor_kit.py: the Emberguard set; art/models/cloth_paint.py: the cloth outfits); each
## outfit is two items, a top (Chest slot) and leggings (Legs slot), worn together or mixed with
## another outfit's. The shader (shaders/outfit_layers.gdshader) layers them on the body.
##
## A piece's textures: res://assets/chars/<tex with male|female>_{basecolor,normal,orm,mask}.png (the
## Emberguard pieces share one set, split by its mask; each cloth piece has its own set)

const RARITY := {
	"common": Color(0.92, 0.9, 0.86),
	"uncommon": Color(0.35, 0.9, 0.3),
	"rare": Color(0.3, 0.6, 1.0),
	"epic": Color(0.72, 0.4, 1.0),
}
const SLOT_NAMES := {"head": "Head", "shoulders": "Shoulders", "chest": "Chest", "hands": "Hands",
	"waist": "Waist", "legs": "Legs", "feet": "Feet", "weapon": "Weapon"}

## icon: shape + colours for the drawn icon (ItemSlot.draw_icon): main, second, trim
const ITEMS := {
	"warden_sword": {"name": "Warden's Longsword", "slot": "weapon", "class": "warden", "rarity": "common", "type": "Weapon", "ilvl": 1,
		"desc": "The warden's plain steel sword.",
		"weapon": {"file": "Sword.fbx", "len": 1.0, "guard": -0.08, "roll": PI / 2.0},
		"icon": {"shape": "blade", "main": Color(0.75, 0.8, 0.88), "second": Color(0.4, 0.28, 0.16), "trim": Color(0.95, 0.72, 0.3)}},
	"warden_golden_sword": {"name": "Gilded Longsword", "slot": "weapon", "class": "warden", "rarity": "rare", "type": "Weapon", "ilvl": 12,
		"desc": "A longsword with a gilded blade and guard.",
		"weapon": {"file": "Sword_Golden.fbx", "len": 1.0, "guard": -0.08, "roll": PI / 2.0},
		"icon": {"shape": "blade", "main": Color(0.95, 0.8, 0.4), "second": Color(0.4, 0.28, 0.16), "trim": Color(0.95, 0.72, 0.3)}},
	"arms_greatsword": {"name": "Arms' Greatsword", "slot": "weapon", "class": "arms", "rarity": "common", "type": "Weapon", "ilvl": 1,
		"desc": "The heavy two-handed blade of the arms warrior.",
		"weapon": {"file": "Sword_Big.fbx", "len": 1.45, "guard": -0.08, "roll": PI / 2.0},
		"icon": {"shape": "blade", "main": Color(0.75, 0.8, 0.88), "second": Color(0.4, 0.28, 0.16), "trim": Color(0.95, 0.72, 0.3)}},
	"arms_claymore": {"name": "Highland Claymore", "slot": "weapon", "class": "arms", "rarity": "rare", "type": "Weapon", "ilvl": 12,
		"desc": "A long claymore with a cross hilt.",
		"weapon": {"file": "Claymore.fbx", "len": 1.5, "guard": -0.08, "roll": PI / 2.0},
		"icon": {"shape": "blade", "main": Color(0.7, 0.74, 0.82), "second": Color(0.3, 0.2, 0.12), "trim": Color(0.95, 0.72, 0.3)}},
	"blademaster_daggers": {"name": "Blademaster's Daggers", "slot": "weapon", "class": "blademaster", "rarity": "common", "type": "Weapon", "ilvl": 1,
		"desc": "A matched pair of fighting daggers.",
		"weapon": {"file": "Dagger_2.fbx", "len": 0.5, "guard": -0.05, "roll": 0.0},
		"icon": {"shape": "blade", "main": Color(0.8, 0.82, 0.88), "second": Color(0.35, 0.22, 0.14), "trim": Color(0.95, 0.72, 0.3)}},
	"blademaster_knives": {"name": "Shadow Knives", "slot": "weapon", "class": "blademaster", "rarity": "rare", "type": "Weapon", "ilvl": 12,
		"desc": "A pair of slim, dark knives.",
		"weapon": {"file": "Dagger.fbx", "len": 0.5, "guard": -0.05, "roll": 0.0},
		"icon": {"shape": "blade", "main": Color(0.5, 0.5, 0.6), "second": Color(0.2, 0.15, 0.2), "trim": Color(0.95, 0.72, 0.3)}},
	"oracle_staff": {"name": "Oracle's Crescent Staff", "slot": "weapon", "class": "oracle", "rarity": "common", "type": "Weapon", "ilvl": 1,
		"desc": "A wooden staff crowned with a golden crescent.",
		"icon": {"shape": "blade", "main": Color(0.55, 0.36, 0.18), "second": Color(1.0, 0.78, 0.3), "trim": Color(0.95, 0.72, 0.3)}},
	"arcanist_focus": {"name": "Arcanist's Frost Focus", "slot": "weapon", "class": "arcanist", "rarity": "common", "type": "Weapon", "ilvl": 1,
		"desc": "A frost crystal that hovers over the open palm.",
		"icon": {"shape": "blade", "main": Color(0.6, 0.85, 1.0), "second": Color(0.4, 0.6, 1.0), "trim": Color(0.95, 0.72, 0.3)}},
	"emberguard_top": {"name": "Emberguard Cuirass", "slot": "chest", "rarity": "epic",
		"tex": "painted/painted_%s", "type": "Plate (painted)", "armor_type": "plate", "ilvl": 20,
		"desc": "A steel breastplate edged in gold with the ember on its chest, a blue cowl, a quilted gambeson and scale-mail sleeves.",
		"icon": {"shape": "cuirass", "main": Color(0.72, 0.76, 0.84), "second": Color(0.2, 0.32, 0.68), "trim": Color(0.95, 0.72, 0.3)}},
	"emberguard_legs": {"name": "Emberguard Quilted Leggings", "slot": "legs", "rarity": "epic",
		"tex": "painted/painted_%s", "type": "Cloth", "armor_type": "cloth", "ilvl": 20,
		"desc": "Padded, diamond-quilted leggings worn under plate.",
		"icon": {"shape": "trousers", "main": Color(0.3, 0.23, 0.29), "second": Color(0.22, 0.17, 0.21), "trim": Color(0.42, 0.33, 0.4)}},
	"arcanist_top": {"name": "Arcanist's Wrap Robe", "slot": "chest", "rarity": "rare",
		"tex": "cloth/arcanist_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Indigo wool wrapped across the chest, a plum mantle with gold-thread runes, a crimson sash and embroidered cuffs.",
		"icon": {"shape": "robe", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32), "sash": Color(0.7, 0.12, 0.14)}},
	"arcanist_legs": {"name": "Arcanist's Trousers", "slot": "legs", "rarity": "rare",
		"tex": "cloth/arcanist_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Soft charcoal-violet trousers with banded ankles.",
		"icon": {"shape": "trousers", "main": Color(0.22, 0.2, 0.27), "second": Color(0.15, 0.13, 0.19), "trim": Color(0.36, 0.3, 0.42)}},
	"ranger_top": {"name": "Woodsman's Tunic", "slot": "chest", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 5,
		"desc": "Forest-green linen with a laced neck and a dagged hem over a cream undershirt, belted with a knotted cloth belt.",
		"icon": {"shape": "tunic", "main": Color(0.24, 0.42, 0.18), "second": Color(0.8, 0.74, 0.6), "trim": Color(0.45, 0.29, 0.16)}},
	"ranger_legs": {"name": "Woodsman's Breeches", "slot": "legs", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 5,
		"desc": "Brown wool breeches, the shins bound in oatmeal cloth wraps.",
		"icon": {"shape": "wraps", "main": Color(0.4, 0.27, 0.16), "second": Color(0.76, 0.68, 0.52), "trim": Color(0.3, 0.2, 0.12)}},
	"acolyte_top": {"name": "Acolyte's Vestment", "slot": "chest", "rarity": "rare",
		"tex": "cloth/acolyte_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 2,
		"desc": "Cream wool with a crimson stole bearing a stitched sun, a twisted rope belt with a tasselled cord.",
		"icon": {"shape": "vestment", "main": Color(0.88, 0.84, 0.74), "second": Color(0.68, 0.12, 0.14), "trim": Color(0.92, 0.7, 0.32)}},
	"warrior_boots": {"name": "Tidesteel Warboots", "slot": "feet", "rarity": "rare",
		"tex": "boots/warrior", "mesh": "boots", "type": "Plate", "armor_type": "plate", "ilvl": 16,
		"desc": "Heavy teal plate from knee to toe, painted with pale-blue flames: a flared cuff, banded shins, an armoured foot.",
		"icon": {"shape": "boots", "main": Color(0.16, 0.3, 0.37), "second": Color(0.55, 0.83, 0.96), "trim": Color(0.12, 0.08, 0.06)}},
	"emberguard_boots": {"name": "Emberguard Sabatons", "slot": "feet", "rarity": "epic",
		"tex": "boots/emberguard", "mesh": "boots", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "Silver plate to the knee banded in riveted gold, a blue enamel panel down the shin bearing the ember.",
		"icon": {"shape": "boots", "main": Color(0.72, 0.76, 0.84), "second": Color(0.95, 0.72, 0.3), "trim": Color(0.16, 0.1, 0.06), "panel": Color(0.2, 0.3, 0.68)}},
	"arcanist_boots": {"name": "Arcanist's Boots", "slot": "feet", "rarity": "rare",
		"tex": "boots/arcanist", "mesh": "boots", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Soft indigo boots, the plum cuff stitched with gold-thread runes, a star on the outside.",
		"icon": {"shape": "boots", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	"ranger_boots": {"name": "Woodsman's Boots", "slot": "feet", "rarity": "uncommon",
		"tex": "boots/ranger", "mesh": "boots", "type": "Leather", "armor_type": "leather", "ilvl": 5,
		"desc": "Worn brown leather laced up the front, a suede cuff folded over.",
		"icon": {"shape": "boots", "main": Color(0.42, 0.26, 0.13), "second": Color(0.62, 0.46, 0.3), "trim": Color(0.78, 0.68, 0.48)}},
	"acolyte_boots": {"name": "Acolyte's Boots", "slot": "feet", "rarity": "common",
		"tex": "boots/acolyte", "mesh": "boots", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Pale tan leather with a crimson cuff dotted in gold and a crimson strap tied over the instep.",
		"icon": {"shape": "boots", "main": Color(0.74, 0.64, 0.48), "second": Color(0.62, 0.1, 0.12), "trim": Color(0.62, 0.1, 0.12)}},
	"warrior_gloves": {"name": "Tidesteel Gauntlets", "slot": "hands", "rarity": "rare",
		"tex": "gloves/warrior", "mesh": "gloves", "type": "Plate", "armor_type": "plate", "ilvl": 16,
		"desc": "Teal plate to mid-forearm painted with pale-blue flames: a flared cuff, a chevron over the knuckles, lamed fingers, a leather palm.",
		"icon": {"shape": "gloves", "main": Color(0.16, 0.3, 0.37), "second": Color(0.55, 0.83, 0.96), "trim": Color(0.2, 0.13, 0.09)}},
	"emberguard_gloves": {"name": "Emberguard Gauntlets", "slot": "hands", "rarity": "epic",
		"tex": "gloves/emberguard", "mesh": "gloves", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "Silver plate banded in riveted gold, the ember on a blue enamel panel down the cuff, a gold band over the knuckles.",
		"icon": {"shape": "gloves", "main": Color(0.72, 0.76, 0.84), "second": Color(0.95, 0.72, 0.3), "trim": Color(0.3, 0.19, 0.11), "panel": Color(0.2, 0.3, 0.68)}},
	"arcanist_gloves": {"name": "Arcanist's Gloves", "slot": "hands", "rarity": "rare",
		"tex": "gloves/arcanist", "mesh": "gloves", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Soft indigo gloves, the flared plum cuff stitched with gold-thread runes, a gold star on the back of the hand.",
		"icon": {"shape": "gloves", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	"ranger_gloves": {"name": "Woodsman's Gloves", "slot": "hands", "rarity": "uncommon",
		"tex": "gloves/ranger", "mesh": "gloves", "type": "Leather", "armor_type": "leather", "ilvl": 5,
		"desc": "Worn brown leather with seams stitched down the back, a green suede cuff laced shut inside the wrist.",
		"icon": {"shape": "gloves", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	"acolyte_gloves": {"name": "Acolyte's Gloves", "slot": "hands", "rarity": "common",
		"tex": "gloves/acolyte", "mesh": "gloves", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Crimson leather with a cream wool cuff dotted in gold and a tan strap knotted round the wrist.",
		"icon": {"shape": "gloves", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	"warrior_pauldrons": {"name": "Tidesteel Pauldrons", "slot": "shoulders", "rarity": "rare",
		"tex": "pauldrons/warrior", "mesh": "pauldrons", "type": "Plate", "armor_type": "plate", "ilvl": 16,
		"desc": "Great teal domes rimmed in riveted copper, a tide of pale-blue waves rolling round them, a copper collar standing beside the neck.",
		"icon": {"shape": "pauldrons", "main": Color(0.16, 0.3, 0.37), "second": Color(0.55, 0.83, 0.96), "trim": Color(0.8, 0.42, 0.22)}},
	"emberguard_pauldrons": {"name": "Emberguard Pauldrons", "slot": "shoulders", "rarity": "epic",
		"tex": "pauldrons/emberguard", "mesh": "pauldrons", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "Silver domes framed in riveted gold, the ember on a blue enamel strip down each, a gold collar beside the neck.",
		"icon": {"shape": "pauldrons", "main": Color(0.72, 0.76, 0.84), "second": Color(0.95, 0.72, 0.3), "trim": Color(0.3, 0.19, 0.11), "panel": Color(0.2, 0.3, 0.68)}},
	"arcanist_pauldrons": {"name": "Arcanist's Mantle", "slot": "shoulders", "rarity": "rare",
		"tex": "pauldrons/arcanist", "mesh": "pauldrons", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Indigo-lacquered shoulders framed in gold, a plum band of gold runes round each, a gold star on the boss.",
		"icon": {"shape": "pauldrons", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	"ranger_pauldrons": {"name": "Woodsman's Shoulderguards", "slot": "shoulders", "rarity": "uncommon",
		"tex": "pauldrons/ranger", "mesh": "pauldrons", "type": "Leather", "armor_type": "leather", "ilvl": 5,
		"desc": "Worn brown leather edged in stitched green suede, a tooled leaf at the crown, a bronze boss with horn spikes.",
		"icon": {"shape": "pauldrons", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	"acolyte_pauldrons": {"name": "Acolyte's Shoulderpads", "slot": "shoulders", "rarity": "common",
		"tex": "pauldrons/acolyte", "mesh": "pauldrons", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Crimson leather pads edged in cream wool dotted with gold, a gold sun on each.",
		"icon": {"shape": "pauldrons", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	"emberguard_helm": {"name": "Emberguard Greathelm", "slot": "head", "rarity": "epic",
		"tex": "helmet/emberguard", "mesh": "helmet", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "A closed silver greathelm framed in riveted gold, a gold spike over the brow, a dark Y-shaped visor.",
		"icon": {"shape": "helmet", "main": Color(0.72, 0.76, 0.84), "second": Color(0.55, 0.85, 1.0), "trim": Color(0.95, 0.72, 0.3)}},
	"templar_helm": {"name": "Templar Greathelm", "slot": "head", "rarity": "epic",
		"tex": "helmet/templar", "mesh": "helmet", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "A tall lavender greathelm, gold-crested and gold-browed, its cheek plates framed in gold.",
		"icon": {"shape": "helmet", "main": Color(0.62, 0.58, 0.84), "second": Color(0.05, 0.04, 0.06), "trim": Color(0.92, 0.66, 0.28)}},
	"warrior_helm": {"name": "Tidesteel Greathelm", "slot": "head", "rarity": "rare",
		"tex": "helmet/warrior", "mesh": "helmet", "type": "Plate", "armor_type": "plate", "ilvl": 16,
		"desc": "A closed teal greathelm framed in copper, a copper spike over the brow, a dark Y-shaped visor.",
		"icon": {"shape": "helmet", "main": Color(0.16, 0.3, 0.37), "second": Color(0.45, 1.0, 0.55), "trim": Color(0.8, 0.42, 0.22)}},
	"arcanist_hood": {"name": "Arcanist's Cowl", "slot": "head", "rarity": "rare",
		"tex": "hood/arcanist", "mesh": "hood", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "A deep indigo hood, its face edged in a plum band of gold-thread runes, a gold star over the brow.",
		"icon": {"shape": "hood", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	"ranger_hood": {"name": "Woodsman's Hood", "slot": "head", "rarity": "uncommon",
		"tex": "hood/ranger", "mesh": "hood", "type": "Cloth", "armor_type": "cloth", "ilvl": 5,
		"desc": "A forest-green wool hood bound in stitched brown leather, patched and weathered.",
		"icon": {"shape": "hood", "main": Color(0.2, 0.34, 0.14), "second": Color(0.42, 0.26, 0.13), "trim": Color(0.85, 0.78, 0.6)}},
	"warrior_belt": {"name": "Tidesteel Girdle", "slot": "waist", "rarity": "rare",
		"tex": "belt/warrior", "mesh": "belt", "type": "Plate", "armor_type": "plate", "ilvl": 16,
		"desc": "A thick teal girdle rimmed in copper, a faceted diamond buckle, chevron plates hung front and back, tassets over the hips.",
		"icon": {"shape": "belt", "main": Color(0.16, 0.3, 0.37), "second": Color(0.55, 0.83, 0.96), "trim": Color(0.8, 0.42, 0.22)}},
	"emberguard_belt": {"name": "Emberguard Girdle", "slot": "waist", "rarity": "epic",
		"tex": "belt/emberguard", "mesh": "belt", "type": "Plate", "armor_type": "plate", "ilvl": 20,
		"desc": "Silver plate studded between gold diamonds, the ember on a blue diamond buckle, blue chevron plates front and back, framed tassets.",
		"icon": {"shape": "belt", "main": Color(0.72, 0.76, 0.84), "second": Color(0.2, 0.3, 0.68), "trim": Color(0.95, 0.72, 0.3)}},
	"arcanist_belt": {"name": "Arcanist's Cincture", "slot": "waist", "rarity": "rare",
		"tex": "belt/arcanist", "mesh": "belt", "type": "Cloth", "armor_type": "cloth", "ilvl": 9,
		"desc": "Indigo-lacquered plates framed in gold, plum chevrons, a gold star on the diamond clasp.",
		"icon": {"shape": "belt", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	"ranger_belt": {"name": "Woodsman's Belt", "slot": "waist", "rarity": "uncommon",
		"tex": "belt/ranger", "mesh": "belt", "type": "Leather", "armor_type": "leather", "ilvl": 5,
		"desc": "Worn brown leather stitched in pale thread, green suede edges, a bronze leaf on the clasp, hanging leather tassets.",
		"icon": {"shape": "belt", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	"acolyte_belt": {"name": "Acolyte's Girdle", "slot": "waist", "rarity": "common",
		"tex": "belt/acolyte", "mesh": "belt", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Crimson leather edged in cream wool dotted with gold, a gold sun on the clasp.",
		"icon": {"shape": "belt", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	"acolyte_legs": {"name": "Acolyte's Trousers", "slot": "legs", "rarity": "common",
		"tex": "cloth/acolyte_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 2,
		"desc": "Plain grey-brown wool trousers.",
		"icon": {"shape": "trousers", "main": Color(0.44, 0.4, 0.36), "second": Color(0.32, 0.29, 0.26), "trim": Color(0.52, 0.48, 0.43)}},
	# Farmhand tier (Millbrook, levels 1-3): ilvl 2, common
	# stand-in look (D1b): acolyte_top
	"farmhand_top": {"name": "Farmhand's Smock", "slot": "chest", "rarity": "common",
		"tex": "cloth/acolyte_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 2,
		"desc": "Plain undyed wool smock cut for field work.",
		"icon": {"shape": "vestment", "main": Color(0.88, 0.84, 0.74), "second": Color(0.68, 0.12, 0.14), "trim": Color(0.92, 0.7, 0.32)}},
	# stand-in look (D1b): acolyte_legs
	"farmhand_legs": {"name": "Farmhand's Trousers", "slot": "legs", "rarity": "common",
		"tex": "cloth/acolyte_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 2,
		"desc": "Plain grey-brown wool trousers, patched at the knee.",
		"icon": {"shape": "trousers", "main": Color(0.44, 0.4, 0.36), "second": Color(0.32, 0.29, 0.26), "trim": Color(0.52, 0.48, 0.43)}},
	# stand-in look (D1b): ranger_hood
	"farmhand_head": {"name": "Farmhand's Cap", "slot": "head", "rarity": "common",
		"tex": "hood/ranger", "mesh": "hood", "type": "Cloth", "armor_type": "cloth", "ilvl": 2,
		"desc": "A plain wool cap pulled low against the rain.",
		"icon": {"shape": "hood", "main": Color(0.2, 0.34, 0.14), "second": Color(0.42, 0.26, 0.13), "trim": Color(0.85, 0.78, 0.6)}},
	# stand-in look (D1b): acolyte_belt
	"farmhand_waist": {"name": "Farmhand's Belt", "slot": "waist", "rarity": "common",
		"tex": "belt/acolyte", "mesh": "belt", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "A worn leather belt with a plain iron buckle.",
		"icon": {"shape": "belt", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	# stand-in look (D1b): acolyte_boots
	"farmhand_feet": {"name": "Farmhand's Boots", "slot": "feet", "rarity": "common",
		"tex": "boots/acolyte", "mesh": "boots", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Scuffed brown leather boots laced to the shin.",
		"icon": {"shape": "boots", "main": Color(0.74, 0.64, 0.48), "second": Color(0.62, 0.1, 0.12), "trim": Color(0.62, 0.1, 0.12)}},
	# stand-in look (D1b): acolyte_gloves
	"farmhand_hands": {"name": "Farmhand's Gloves", "slot": "hands", "rarity": "common",
		"tex": "gloves/acolyte", "mesh": "gloves", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Thick leather gloves for hauling sacks.",
		"icon": {"shape": "gloves", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	# stand-in look (D1b): acolyte_pauldrons
	"farmhand_shoulders": {"name": "Farmhand's Shoulderpads", "slot": "shoulders", "rarity": "common",
		"tex": "pauldrons/acolyte", "mesh": "pauldrons", "type": "Leather", "armor_type": "leather", "ilvl": 2,
		"desc": "Leather pads stitched over a hessian lining.",
		"icon": {"shape": "pauldrons", "main": Color(0.62, 0.1, 0.12), "second": Color(0.92, 0.7, 0.32), "trim": Color(0.74, 0.64, 0.48)}},
	# Shepherd's Wool tier (Hollowmere, levels 3-5): ilvl 4, uncommon
	# stand-in look (D1b): ranger_top
	"shepherd_top": {"name": "Shepherd's Wool Smock", "slot": "chest", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "Thick undyed wool smock, sheep-grease scented.",
		"icon": {"shape": "tunic", "main": Color(0.24, 0.42, 0.18), "second": Color(0.8, 0.74, 0.6), "trim": Color(0.45, 0.29, 0.16)}},
	# stand-in look (D1b): ranger_legs
	"shepherd_legs": {"name": "Shepherd's Wool Breeches", "slot": "legs", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "Heavy wool breeches, the shins bound in wraps.",
		"icon": {"shape": "wraps", "main": Color(0.4, 0.27, 0.16), "second": Color(0.76, 0.68, 0.52), "trim": Color(0.3, 0.2, 0.12)}},
	# stand-in look (D1b): ranger_hood
	"shepherd_head": {"name": "Shepherd's Wool Hood", "slot": "head", "rarity": "uncommon",
		"tex": "hood/ranger", "mesh": "hood", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "A wool hood with a leather-bound edge.",
		"icon": {"shape": "hood", "main": Color(0.2, 0.34, 0.14), "second": Color(0.42, 0.26, 0.13), "trim": Color(0.85, 0.78, 0.6)}},
	# stand-in look (D1b): ranger_belt
	"shepherd_waist": {"name": "Shepherd's Wool Girdle", "slot": "waist", "rarity": "uncommon",
		"tex": "belt/ranger", "mesh": "belt", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "A knotted wool girdle with a horn toggle.",
		"icon": {"shape": "belt", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_boots
	"shepherd_feet": {"name": "Shepherd's Wool Boots", "slot": "feet", "rarity": "uncommon",
		"tex": "boots/ranger", "mesh": "boots", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "Felt-lined boots with a suede cuff.",
		"icon": {"shape": "boots", "main": Color(0.42, 0.26, 0.13), "second": Color(0.62, 0.46, 0.3), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_gloves
	"shepherd_hands": {"name": "Shepherd's Wool Mitts", "slot": "hands", "rarity": "uncommon",
		"tex": "gloves/ranger", "mesh": "gloves", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "Fingerless wool mitts over leather palms.",
		"icon": {"shape": "gloves", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_pauldrons
	"shepherd_shoulders": {"name": "Shepherd's Shoulderwraps", "slot": "shoulders", "rarity": "uncommon",
		"tex": "pauldrons/ranger", "mesh": "pauldrons", "type": "Cloth", "armor_type": "cloth", "ilvl": 4,
		"desc": "Wool shoulder wraps bound with cord.",
		"icon": {"shape": "pauldrons", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# Orchard Hand tier (Emberleaf, levels 5-7): ilvl 6, uncommon, leather
	# stand-in look (D1b): ranger_top
	"orchard_top": {"name": "Orchard Hand's Jerkin", "slot": "chest", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_top", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "A cropped leather jerkin stained with apple juice.",
		"icon": {"shape": "tunic", "main": Color(0.24, 0.42, 0.18), "second": Color(0.8, 0.74, 0.6), "trim": Color(0.45, 0.29, 0.16)}},
	# stand-in look (D1b): ranger_legs
	"orchard_legs": {"name": "Orchard Hand's Breeches", "slot": "legs", "rarity": "uncommon",
		"tex": "cloth/ranger_%s_legs", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "Leather breeches with wrapped shins.",
		"icon": {"shape": "wraps", "main": Color(0.4, 0.27, 0.16), "second": Color(0.76, 0.68, 0.52), "trim": Color(0.3, 0.2, 0.12)}},
	# stand-in look (D1b): ranger_hood
	"orchard_head": {"name": "Orchard Hand's Cap", "slot": "head", "rarity": "uncommon",
		"tex": "hood/ranger", "mesh": "hood", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "A leather cap with a wide brim for the sun.",
		"icon": {"shape": "hood", "main": Color(0.2, 0.34, 0.14), "second": Color(0.42, 0.26, 0.13), "trim": Color(0.85, 0.78, 0.6)}},
	# stand-in look (D1b): ranger_belt
	"orchard_waist": {"name": "Orchard Hand's Belt", "slot": "waist", "rarity": "uncommon",
		"tex": "belt/ranger", "mesh": "belt", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "A broad leather belt holding a pruning knife.",
		"icon": {"shape": "belt", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_boots
	"orchard_feet": {"name": "Orchard Hand's Boots", "slot": "feet", "rarity": "uncommon",
		"tex": "boots/ranger", "mesh": "boots", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "Brown leather boots, dusty from the orchard rows.",
		"icon": {"shape": "boots", "main": Color(0.42, 0.26, 0.13), "second": Color(0.62, 0.46, 0.3), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_gloves
	"orchard_hands": {"name": "Orchard Hand's Gloves", "slot": "hands", "rarity": "uncommon",
		"tex": "gloves/ranger", "mesh": "gloves", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "Leather gloves with cut-off fingertips for picking.",
		"icon": {"shape": "gloves", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# stand-in look (D1b): ranger_pauldrons
	"orchard_shoulders": {"name": "Orchard Hand's Shoulderguards", "slot": "shoulders", "rarity": "uncommon",
		"tex": "pauldrons/ranger", "mesh": "pauldrons", "type": "Leather", "armor_type": "leather", "ilvl": 6,
		"desc": "Leather shoulder guards with a bronze boss.",
		"icon": {"shape": "pauldrons", "main": Color(0.42, 0.26, 0.13), "second": Color(0.3, 0.46, 0.22), "trim": Color(0.78, 0.68, 0.48)}},
	# Moonward tier (Glimmerwood, levels 7-9): ilvl 8, rare, cloth with moonstone trim
	# stand-in look (D1b): arcanist_top
	"moonward_top": {"name": "Moonward Robe", "slot": "chest", "rarity": "rare",
		"tex": "cloth/arcanist_%s_top", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "Indigo wool robe with pale moonstone studs down the front.",
		"icon": {"shape": "robe", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32), "sash": Color(0.7, 0.12, 0.14)}},
	# stand-in look (D1b): arcanist_legs
	"moonward_legs": {"name": "Moonward Trousers", "slot": "legs", "rarity": "rare",
		"tex": "cloth/arcanist_%s_legs", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "Soft charcoal trousers banded at the ankle with silver thread.",
		"icon": {"shape": "trousers", "main": Color(0.22, 0.2, 0.27), "second": Color(0.15, 0.13, 0.19), "trim": Color(0.36, 0.3, 0.42)}},
	# stand-in look (D1b): arcanist_hood
	"moonward_head": {"name": "Moonward Cowl", "slot": "head", "rarity": "rare",
		"tex": "hood/arcanist", "mesh": "hood", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "An indigo cowl with a moonstone set above the brow.",
		"icon": {"shape": "hood", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	# stand-in look (D1b): arcanist_belt
	"moonward_waist": {"name": "Moonward Cincture", "slot": "waist", "rarity": "rare",
		"tex": "belt/arcanist", "mesh": "belt", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "A cloth cincture with a moonstone clasp.",
		"icon": {"shape": "belt", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	# stand-in look (D1b): arcanist_boots
	"moonward_feet": {"name": "Moonward Boots", "slot": "feet", "rarity": "rare",
		"tex": "boots/arcanist", "mesh": "boots", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "Soft indigo boots with a silver star on the outside.",
		"icon": {"shape": "boots", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	# stand-in look (D1b): arcanist_gloves
	"moonward_hands": {"name": "Moonward Gloves", "slot": "hands", "rarity": "rare",
		"tex": "gloves/arcanist", "mesh": "gloves", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "Indigo gloves with a moonstone on the back of the hand.",
		"icon": {"shape": "gloves", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
	# stand-in look (D1b): arcanist_pauldrons
	"moonward_shoulders": {"name": "Moonward Mantle", "slot": "shoulders", "rarity": "rare",
		"tex": "pauldrons/arcanist", "mesh": "pauldrons", "type": "Cloth", "armor_type": "cloth", "ilvl": 8,
		"desc": "Indigo shoulders with a moonstone boss.",
		"icon": {"shape": "pauldrons", "main": Color(0.24, 0.22, 0.6), "second": Color(0.45, 0.14, 0.38), "trim": Color(0.92, 0.7, 0.32)}},
}


static func has(id: String) -> bool:
	return ITEMS.has(id)


## The template id of an entry ("ranger_top@9:epic" -> "ranger_top"; a plain id comes back as it is).
static func base_of(id: String) -> String:
	return id.get_slice("@", 0)


static func get_item(id: String) -> Dictionary:
	return ITEMS.get(base_of(id), {})


static func slot_of(id: String) -> String:
	return String(ITEMS.get(base_of(id), {}).get("slot", ""))


## Rarity colour: an instance's explicit ":rarity" if it has one, else the template's.
static func rarity_color(id: String) -> Color:
	var inst_rarity := id.get_slice(":", 1) if id.contains(":") else ""
	if inst_rarity != "" and RARITY.has(inst_rarity):
		return RARITY[inst_rarity]
	return RARITY.get(String(ITEMS.get(base_of(id), {}).get("rarity", "common")), RARITY["common"])


## The piece's texture paths on a body ("Male" | "Female"): basecolor, normal, orm, mask.
static func textures(id: String, body: String) -> Dictionary:
	var it: Dictionary = ITEMS.get(id, {})
	if it.is_empty():
		return {}
	var t := String(it["tex"])
	var base := "res://assets/chars/" + (t % body.to_lower() if t.contains("%s") else t) + "_"
	var out := {}
	for k in (["basecolor", "normal", "orm"] if it.has("mesh") else ["basecolor", "normal", "orm", "mask"]):
		out[k] = base + k + ".png"
	if it.has("mesh"):     # (a piece with its own mesh: one per body, shared textures; the body under it hidden)
		out["mesh"] = "res://assets/chars/%s/%s_%s.glb" % [it["mesh"], it["mesh"], body.to_lower()]
		out["hide"] = "res://assets/chars/%s/hide_%s.png" % [it["mesh"], body.to_lower()]
	return out


## Item level (default from the template; stats are computed from it, never stored).
static func ilvl_of(id: String) -> int:
	var il := id.get_slice("@", 1).get_slice(":", 0) if id.contains("@") else ""
	if il.is_valid_int():
		return il.to_int()
	return int(ITEMS.get(base_of(id), {}).get("ilvl", 1))


static func armor_type_of(id: String) -> String:
	return String(ITEMS.get(id, {}).get("armor_type", ""))


## Stats of the item for a class id; ilvl -1 / rarity "" = the template's own.
static func stats_for(id: String, cid: String, ilvl: int = -1, rarity: String = "") -> Dictionary:
	var it: Dictionary = ITEMS.get(id, {})
	if it.is_empty():
		return {}
	return Progression.item_stats({"slot": it["slot"], "ilvl": ilvl if ilvl >= 0 else ilvl_of(id),
		"rarity": rarity if rarity != "" else it["rarity"]}, cid)


static func armor_for(id: String, ilvl: int = -1) -> float:
	var it: Dictionary = ITEMS.get(id, {})
	if it.is_empty():
		return 0.0
	return Progression.item_armor_display(float(ilvl if ilvl >= 0 else ilvl_of(id)), it["slot"], armor_type_of(id))
