class_name WorldData
extends RefCounted
## The open world's generated zones, in order along the road from the Ashen Causeway (north) down to
## Brannoc's farm (south). Each entry is a short description that ZoneRegion turns into a map:
## terrain, a winding road, camps with monsters, forests, ruins and rocks. To add a zone, add an entry
## (the farm moves further south by itself).
##
## Fields:
##   id, name, sub          zone id, title and subtitle (shown when the hero walks in)
##   length                 metres of road through the zone
##   half_width             walkable land either side of the road
##   daylight               0 = the Outpost's ash night .. 1 = the farm's clear day (the sky blends between zones)
##   ground                 "grass" | "ash" | "dirt": the land's colour around the road
##   road                   {"wind": sideways swing (m), "turns": how many bends}
##   features               list of:
##     {"type": "camp", "name", "at": [x, z] from the zone centre, "tents", "bonfire", "enemies", "leader"}
##     {"type": "forest", "trees": "dead" | "pine" | "common" | "mixed", "density": 0..1, "edge": "west" | "east" | "both"}
##     {"type": "ruins", "towers": n}                  broken stone towers on the hills
##     {"type": "rocks", "count": n}

## Story places off the main road, placed anywhere on the map (hub-local x, z) and joined by ROADS.
##   type "village": buildings around a square, villagers, quest NPCs
##   type "jungle": dense trees and undergrowth, clearings with beasts
const PLACES := {
	"millbrook": {
		"type": "village", "name": "Millbrook", "sub": "A farming village east of the fields",
		"at": [235.0, 405.0], "radius": 40.0, "daylight": 1.0,
		"npcs": {
			"elder": {"name": "Elder Maren", "look": "elder", "at": [6.0, -6.0]},
		},
		"villagers": 6,
	},
	"thornwood": {
		"type": "jungle", "name": "Thornwood", "sub": "A tangled jungle where great beasts make their lairs",
		"at": [300.0, 615.0], "size": [180.0, 170.0], "daylight": 0.8,
		"beasts": [
			{"id": "thornback", "name": "Thornback the Devourer", "kind": "drake", "at": [-45.0, 30.0],
				"last_words": "You fight well, little one... but the Horde is coming. Millbrook will burn, and you with it!"},
			{"id": "mirefang", "name": "Mirefang", "kind": "brute", "at": [48.0, 45.0],
				"last_words": "Kill me... it changes nothing. Our army gathers beyond the mountains. Your village is already ash!"},
		],
		"wildlife": 6,
	},
}

## Roads between places: hub-local waypoints (the road curves through them). "from"/"to" name places,
## the farm ("farm") or a fixed point. "surface": "cobble" or "dirt" (the default).
## "woods": stretches of big oak forest, [from, to] as fractions of the road's length: rows of oaks lean
## in over the road from both sides (a leafy tunnel), more oaks and undergrowth behind them.
const ROADS := [
	{"id": "farm_millbrook", "name": "The Millbrook Road", "from": "farm", "to": "millbrook",
		"via": [[52.0, 368.0], [105.0, 352.0], [160.0, 392.0], [198.0, 402.0]], "woods": [[0.26, 0.74]]},
	{"id": "millbrook_thornwood", "name": "The Jungle Track", "from": "millbrook", "to": "thornwood",
		"via": [[240.0, 444.0], [252.0, 482.0], [288.0, 505.0], [298.0, 528.0]]},
]

## The story after the farm, one step at a time. Step types:
##   talk:  speak to an NPC (dialog pages); reach: walk into a place; kill: defeat the listed beasts
const STORY := [
	{"id": "meet_elder", "title": "News for Millbrook", "goal": "Travel east to Millbrook and speak with Elder Maren",
		"type": "talk", "npc": "elder", "pages": [
			"A stranger, and armed! Brannoc's farm burning, you say? Then the smoke we saw was no harvest fire.",
			"Something drives the beasts of Thornwood out of the jungle. Two of them, huge and cruel, have taken our road south: Thornback and Mirefang.",
			"Slay them, and Millbrook will owe you everything. The jungle track starts at the south end of the village."]},
	{"id": "beasts", "title": "Beasts of Thornwood", "goal": "Slay Thornback and Mirefang in Thornwood",
		"type": "kill", "targets": ["thornback", "mirefang"]},
	{"id": "report", "title": "Ill Tidings", "goal": "Return to Elder Maren in Millbrook",
		"type": "talk", "npc": "elder", "pages": [
			"You live! And the beasts are dead? Then why do you look so grim?",
			"An army... a Horde of monsters, gathering beyond the mountains. If that is true, Millbrook cannot stand alone.",
			"You must go to the Kingdom of Aldmere and beg the King for soldiers. Cross the jungle, then the mountain pass. Hurry, friend."]},
	{"id": "to_kingdom", "title": "Help from the Crown", "goal": "Cross the jungle and the mountains to the Kingdom of Aldmere",
		"type": "reach", "place": "kingdom"},
]

const ZONES := [
	{
		"id": "ashen_wilds",
		"name": "The Ashen Wilds",
		"sub": "Scorched hills where the Cinderbound gather",
		"length": 170.0,
		"half_width": 44.0,
		"daylight": 0.4,
		"ground": "ash",
		"road": {"wind": 12.0, "turns": 1.5},
		"features": [
			{"type": "camp", "name": "Cinderbound Camp", "at": [-22.0, 6.0], "tents": 6, "bonfire": true,
				"enemies": 12, "leader": "Ashbinder Vorra"},
			{"type": "forest", "trees": "dead", "density": 0.6, "edge": "west"},
			{"type": "forest", "trees": "pine", "density": 0.35, "edge": "east"},
			{"type": "ruins", "towers": 3},
			{"type": "rocks", "count": 40},
		],
	},
]
