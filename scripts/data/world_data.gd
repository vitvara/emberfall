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

## Quests: an Array of chains (Array of quests); quests in a chain unlock in order. Filled by the story work.
##   quest: {id, title, village, giver (npc id), steps: [...], reward: {xp (fraction of a level), item}}
##   step types (all have "type" and "goal"): talk {npc, pages}; kill {targets: {name: count}};
##   collect {item, count, at?: [[x, z], ...]}; reach {place} or {at: [x, z], radius}; escort {npc, to: [x, z], radius};
##   sneak {to, radius, watchers: [{at, radius}]}; cutscene {pages, speaker?}
## (The old STORY above still plays as a legacy chain.)
const QUESTS := []

## Dev test chain using every step type; not active unless QuestLog.use_chains(WorldData.QUEST_TEST) is called.
const QUEST_TEST := [[
	{"id": "t_one", "title": "Test One", "village": "millbrook", "giver": "elder", "reward": {"xp": 0.25, "item": "", "loot": {"zone": "Millbrook", "rank": "elite", "level": 5}}, "steps": [
		{"type": "cutscene", "goal": "Watch", "pages": ["A", "B"]},
		{"type": "talk", "goal": "Talk to the elder", "npc": "elder", "pages": ["Hello", "Go on"]},
		{"type": "kill", "goal": "Kill rats", "targets": {"rat": 2, "crow": 1}},
		{"type": "collect", "goal": "Gather wheels", "item": "wheel", "count": 2, "at": [[10.0, 10.0]]},
	]},
	{"id": "t_two", "title": "Test Two", "village": "millbrook", "giver": "elder", "reward": {"xp": 0.5, "item": "sword"}, "steps": [
		{"type": "reach", "goal": "Go to the well", "at": [50.0, 50.0], "radius": 5.0},
		{"type": "escort", "goal": "Bring Tobin home", "npc": "tobin", "to": [100.0, 0.0], "radius": 4.0},
		{"type": "sneak", "goal": "Slip past the guards", "to": [200.0, 0.0], "radius": 4.0,
			"watchers": [{"at": [150.0, 0.0], "radius": 10.0}]},
	]},
]]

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


## Monster roster (GEAR_PROGRESSION.md §6, Prologue zones). Key = snake_case id.
##   name, zone (zone id), level_min/level_max (inclusive), rank (progression.gd RANK keys: "normal" | "elite" |
##   "miniboss" | "dungeon_boss"; the doc's "mini-boss" is "miniboss"), archetype (progression.gd ARCHETYPE keys:
##   "balanced" | "swarm" | "brute" | "caster"), model ("M1".."M10", or "humanoid+M10" for a humanoid in the kit).
## Feed the numbers to Progression.mob(level_min, rank, archetype).
const MONSTERS := {
	"giant_rat": {"name": "Giant rat", "zone": "millbrook", "level_min": 1, "level_max": 2,
		"rank": "normal", "archetype": "swarm", "model": "M1"},
	"rat_queen": {"name": "Rat Queen", "zone": "millbrook", "level_min": 3, "level_max": 3,
		"rank": "elite", "archetype": "swarm", "model": "M1"},
	"crow": {"name": "Crow", "zone": "millbrook", "level_min": 1, "level_max": 2,
		"rank": "normal", "archetype": "swarm", "model": "M2"},
	"wild_boar": {"name": "Wild boar", "zone": "millbrook", "level_min": 2, "level_max": 3,
		"rank": "normal", "archetype": "brute", "model": "M3"},
	"grey_wolf": {"name": "Grey wolf", "zone": "hollowmere", "level_min": 3, "level_max": 5,
		"rank": "normal", "archetype": "balanced", "model": "M4"},
	"old_greymuzzle": {"name": "Old Greymuzzle", "zone": "hollowmere", "level_min": 5, "level_max": 5,
		"rank": "miniboss", "archetype": "balanced", "model": "M4"},
	"black_reeve_guard": {"name": "Black Reeve guard", "zone": "hollowmere", "level_min": 4, "level_max": 5,
		"rank": "normal", "archetype": "balanced", "model": "humanoid+M10"},
	"sergeant_garrick_slade": {"name": "Sergeant Garrick Slade", "zone": "hollowmere", "level_min": 5, "level_max": 5,
		"rank": "elite", "archetype": "balanced", "model": "humanoid+M10"},
	"forest_spider": {"name": "Forest spider", "zone": "emberleaf", "level_min": 5, "level_max": 7,
		"rank": "normal", "archetype": "swarm", "model": "M5"},
	"broodmother": {"name": "Broodmother", "zone": "emberleaf", "level_min": 7, "level_max": 7,
		"rank": "elite", "archetype": "swarm", "model": "M5"},
	"pumpkin_boar": {"name": "Pumpkin boar", "zone": "emberleaf", "level_min": 6, "level_max": 6,
		"rank": "elite", "archetype": "brute", "model": "M3"},
	"black_reeve_raider": {"name": "Black Reeve raider", "zone": "emberleaf", "level_min": 6, "level_max": 7,
		"rank": "normal", "archetype": "balanced", "model": "humanoid+M10"},
	"wild_wisp": {"name": "Wild wisp", "zone": "glimmerwood", "level_min": 7, "level_max": 8,
		"rank": "normal", "archetype": "caster", "model": "M6"},
	"crystal_wraith": {"name": "Crystal wraith", "zone": "glimmerwood", "level_min": 8, "level_max": 9,
		"rank": "normal", "archetype": "caster", "model": "M7"},
	"crystal_wraith_elite": {"name": "Crystal wraith (elite)", "zone": "glimmerwood", "level_min": 8, "level_max": 9,
		"rank": "elite", "archetype": "caster", "model": "M7"},
}


## One roster entry by id (snake_case key of MONSTERS); empty Dictionary if unknown.
static func monster(id: String) -> Dictionary:
	return MONSTERS.get(id, {})
