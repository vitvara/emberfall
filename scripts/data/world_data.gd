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
			"elder": {"name": "Elder Marta Greaves", "look": "elder", "at": [6.0, -6.0]},
			"tobin": {"name": "Tobin Ashby", "look": "villager", "at": [-3.0, 14.0]},
			"hal": {"name": "Hal Brannock", "look": "villager", "at": [-14.0, -10.0]},
			"elsie": {"name": "Elsie Brannock", "look": "villager", "at": [-10.0, -4.0]},
			"odo": {"name": "Odo Pike", "look": "farmer", "at": [14.0, 5.0]},
			"nan": {"name": "Old Nan Hollis", "look": "elder", "at": [12.0, 14.0]},
			"slade": {"name": "Reeve Corvin Slade", "look": "guard", "at": [-12.0, -15.0]},
			"edric": {"name": "Captain Edric Vane", "look": "guard", "at": [3.0, -20.0]},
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
	{"id": "meet_elder", "title": "News for Millbrook", "goal": "Travel east to Millbrook and speak with Elder Marta",
		"type": "talk", "npc": "elder", "pages": [
			"A stranger, and armed! Brannoc's farm burning, you say? Then the smoke we saw was no harvest fire.",
			"Something drives the beasts of Thornwood out of the jungle. Two of them, huge and cruel, have taken our road south: Thornback and Mirefang.",
			"Slay them, and Millbrook will owe you everything. The jungle track starts at the south end of the village."]},
	{"id": "beasts", "title": "Beasts of Thornwood", "goal": "Slay Thornback and Mirefang in Thornwood",
		"type": "kill", "targets": ["thornback", "mirefang"]},
	{"id": "report", "title": "Ill Tidings", "goal": "Return to Elder Marta in Millbrook",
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
## Points ([x, z]) are metres from the centre of the quest's village (WorldLayout.quest_point: the baked prologue
## village, else the PLACES entry; on the island they slide to clear walkable ground). village "" = hub-local.
## (The old STORY above still plays as a legacy chain.)
const QUESTS := [MILLBROOK, HOLLOWMERE]

## Millbrook (docs/STORY.md section 1): 5 quests. Points are offsets from the village centre (see QUESTS).
const MILLBROOK := [
	{"id": "mb_stranger", "title": "A Stranger on the Road", "village": "millbrook", "giver": "tobin", "reward": {"xp": 0.0, "item": ""}, "steps": [
		{"type": "talk", "goal": "Talk to Tobin and his broken cart", "npc": "tobin", "pages": [
			"Oh! A traveller! Mind the cart, the wheel came off in the ditch. I am Tobin. Tobin Ashby. I deliver hay. Mostly.",
			"Could you fetch the wheel? It rolled down the ditch just there. I will talk the whole way, I always do."]},
		{"type": "collect", "goal": "Pick up the cart wheel in the ditch", "item": "wheel", "count": 1, "at": [[-20.0, 35.0]]},
		{"type": "escort", "goal": "Walk Tobin to the village square", "npc": "tobin", "to": [0.0, 0.0], "radius": 8.0},
		{"type": "talk", "goal": "Meet Elder Marta on the square", "npc": "elder", "pages": [
			"Tobin, you are late again. And you have brought a stranger. Welcome to Millbrook, friend. Armed, I see.",
			"We are a poor place now. The Black Reeve took the tithe, and the seed grain went with it. Without seed there is no harvest next year.",
			"If you want to help, Hal the miller has trouble in his mill. Rats. Go and see him."]},
	]},
	{"id": "mb_rats", "title": "Rats in the Granary", "village": "millbrook", "giver": "hal", "reward": {"xp": 0.0, "item": "sword", "level": 2}, "steps": [
		{"type": "talk", "goal": "Talk to Hal the miller", "npc": "hal", "pages": [
			"Please, keep your voice down. Giant rats. The mill is full of them, eating the last of our flour.",
			"I am no fighter. Elsie says I would faint. Clear the mill, then the rat queen in the cellar. I will pay you."]},
		{"type": "kill", "goal": "Clear the mill: giant rats and the Rat Queen (any order)", "targets": {"giant_rat": 4, "rat_queen": 1}},
		{"type": "talk", "goal": "Tell Hal the Queen is dead", "npc": "hal", "pages": [
			"The Queen is dead? Then why do I still hear scratching? They came from below, from the old warren under the mill.",
			"The gate at the granary is yours to open now. Go down, find whatever wears the crown. Please. I will wait up here."]},
		{"type": "kill", "goal": "Slay the Rat King in the Rat Warrens", "targets": {"rat_king": 1}},
		{"type": "talk", "goal": "Return to Hal", "npc": "hal", "pages": [
			"It is quiet. Merciful grain, it is quiet! Take this loaf from Elsie's oven, and my old sword. It is not much, but it is honest.",
			"Odo is looking for someone with a strong arm. Do not let him talk you into a war."]},
	]},
	{"id": "mb_scarecrow", "title": "The Scarecrow Watch", "village": "millbrook", "giver": "odo", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Millbrook", "rank": "normal"}}, "steps": [
		{"type": "talk", "goal": "Talk to Odo Pike", "npc": "odo", "pages": [
			"You are the one who cleared Hal's mill? Good. Crows and boars are wrecking the cabbage fields at the edge of the meadow.",
			"Take this pitchfork. If the Reeves will not guard us, we guard ourselves. That is all I am saying. For now."]},
		{"type": "kill", "goal": "Drive off the crows and wild boars", "targets": {"crow": 3, "wild_boar": 2}},
		{"type": "collect", "goal": "Gather the ruined cabbages for the pigs", "item": "cabbage", "count": 3, "at": [[150.0, 20.0]]},
		{"type": "talk", "goal": "Report to Odo", "npc": "odo", "pages": [
			"Fields safe, and nobody asked a Reeve for permission. Feels good, does it not?",
			"Marta wants a word with you. Something about the tithe wagon at the north gate."]},
	]},
	{"id": "mb_seed", "title": "The Seed Grain", "village": "millbrook", "giver": "elder", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Millbrook", "rank": "elite"}}, "steps": [
		{"type": "talk", "goal": "Speak with Elder Marta", "npc": "elder", "pages": [
			"The tithe wagon stands at the north gate, with our seed sacks on it. Without them Millbrook starves by spring.",
			"Take the sacks back. Quietly, no bloodshed. Reeve Slade's men are watching the road. Do not be seen."]},
		{"type": "sneak", "goal": "Sneak to the tithe wagon, unseen", "to": [0.0, -33.0], "radius": 3.0,
			"watchers": [{"at": [-8.0, -29.0], "radius": 6.0}, {"at": [9.0, -25.0], "radius": 6.0}]},
		{"type": "cutscene", "goal": "Captain Edric Vane", "speaker": "Captain Edric Vane", "pages": [
			"Hold. You, with the sack in your hand.",
			"...",
			"The wagon was counted at forty sacks. I count forty-one. Take the extra one, it is a mistake.",
			"He turns his back and studies the sky, very closely."]},
		{"type": "talk", "goal": "Bring the seed grain to Elder Marta", "npc": "elder", "pages": [
			"Forty-one? An honest-looking captain, in that coat? Strange. Then the Crown is not all Slade.",
			"Millbrook has seed. Thank you. You have done what I could not."]},
	]},
	{"id": "mb_seal", "title": "The First Seal", "village": "millbrook", "giver": "elder", "reward": {"xp": 0.0, "item": "", "level": 3, "loot": {"zone": "Millbrook", "rank": "elite"}}, "steps": [
		{"type": "talk", "goal": "Come to Elder Marta's table", "npc": "elder", "pages": [
			"I have written the Four Seals Petition. Give back the seed grain, end the Hard Tithe, return the sons of the Levy.",
			"I seal it with Millbrook's wheat seal. Alone, the king hangs us. Four villages together, he has to listen.",
			"Take it to Headwoman Brenna in Hollowmere. And Nan has something to tell you before you go."]},
		{"type": "talk", "goal": "Hear Old Nan Hollis", "npc": "nan", "pages": [
			"Take this salve for the road. My sister Agna lives in Hollowmere. She will give you a bed.",
			"Tobin's brother Will was taken in the Levy. Tobin will beg to come. He is small, but he never stops. Look after him."]},
		{"type": "talk", "goal": "Say goodbye to Tobin", "npc": "tobin", "pages": [
			"Please. I just want to see him. I will not be any trouble. Well. Not much trouble.",
			"Hollowmere, then. Follow the road east, past the fields. I will be right behind you!"]},
	]},
]

## Hollowmere (docs/STORY.md section 2): 5 quests. Points are offsets from the village centre (see QUESTS).
const HOLLOWMERE := [
	{"id": "hm_wool", "title": "Wool and Warnings", "village": "hollowmere", "giver": "brenna", "reward": {"xp": 0.0, "item": ""}, "steps": [
		{"type": "talk", "goal": "Present the petition to Headwoman Brenna", "npc": "brenna", "pages": [
			"Millbrook bakers want to write letters to a king. Prove you are worth trusting first, stranger.",
			"Bram Cotter keeps the sheep on the high pastures. Wolves are taking them. Go and see him."]},
	]},
	{"id": "hm_howl", "title": "The Grey Howl", "village": "hollowmere", "giver": "bram", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Hollowmere", "rank": "normal"}}, "steps": [
		{"type": "talk", "goal": "Talk to Bram Cotter", "npc": "bram", "pages": [
			"Wolves. Taking my ewes from the high pastures, one a night. Pip knows the pack's trail. He will follow you.",
			"Kill the wolves, then Old Greymuzzle, the alpha. He holds the lookout up the mountain."]},
		{"type": "kill", "goal": "Hunt the wolves of the high pastures", "targets": {"grey_wolf": 4}},
		{"type": "kill", "goal": "Slay Old Greymuzzle at the lookout", "targets": {"old_greymuzzle": 1}},
		{"type": "talk", "goal": "Return to Bram", "npc": "bram", "pages": [
			"The flock sleeps easy tonight. Pip likes you, and he is a fine judge.",
			"From the lookout you saw the road north. Black smoke, over Ashenhold. Tell Brenna. The mothers have a trouble for you."]},
	]},
	{"id": "hm_letters", "title": "Letters That Never Came", "village": "hollowmere", "giver": "brenna", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Hollowmere", "rank": "elite"}}, "steps": [
		{"type": "talk", "goal": "Speak with Headwoman Brenna", "npc": "brenna", "pages": [
			"Not one son has written home. Not one, in all the years of the Levy.",
			"Sergeant Garrick keeps the garrison ledger in his office. Search it. Quietly. He enjoys his work too much."]},
		{"type": "sneak", "goal": "Sneak into Sergeant Garrick's office, unseen", "to": [28.0, -34.0], "radius": 3.0,
			"watchers": [{"at": [20.0, -26.0], "radius": 6.0}, {"at": [35.0, -24.0], "radius": 6.0}]},
		{"type": "collect", "goal": "Take the Levy Ledger", "item": "levy_ledger", "count": 1, "at": [[28.0, -36.0]]},
		{"type": "talk", "goal": "Show the ledger to Brenna", "npc": "brenna", "pages": [
			"Every boy's name. And beside each, the same words: Shipped. Ashenhold Quay.",
			"Shipped where? Nobody here can say. Keep it hidden, stranger."]},
	]},
	{"id": "hm_pen", "title": "The Levy Pen", "village": "hollowmere", "giver": "lissa", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Hollowmere", "rank": "elite"}}, "steps": [
		{"type": "talk", "goal": "Talk to Lissa Flint", "npc": "lissa", "pages": [
			"Will is marched out at dawn. Tobin and I have begged every door in the hold. Please, you must free him tonight.",
			"Break the lock on the pen. Run with him to the ford south of the hold."]},
		{"type": "kill", "goal": "Fight the guards at the Levy pen", "targets": {"black_reeve_guard": 3}},
		{"type": "escort", "goal": "Run with Will to the ford", "npc": "will", "to": [10.0, 125.0], "radius": 6.0},
		{"type": "cutscene", "goal": "Captain Edric Vane at the ford", "speaker": "Captain Edric Vane", "pages": [
			"He looks at Will. Then at you. He is alone on his horse.",
			"The Levy counts by name. I will write that this one drowned in the ford.",
			"Go to Emberleaf. Find Rosalind at the Copper Kettle. Tell her Vane sent you."]},
	]},
	{"id": "hm_seal", "title": "The Ram's Horn Seal", "village": "hollowmere", "giver": "brenna", "reward": {"xp": 0.0, "item": "", "loot": {"zone": "Hollowmere", "rank": "elite"}}, "steps": [
		{"type": "talk", "goal": "Return to Headwoman Brenna", "npc": "brenna", "pages": [
			"The ledger, and the boy alive. I see.",
			"I seal the petition with the ram's horn. My Davin was shipped. I want to know where."]},
	]},
]

## What the quest chains need in the world, per village:
##   areas    monster spawn areas: {id, name, at: [x, z], radius, monsters: [[id, name, count], ...]}. The
##            monsters roam inside the area (level/rank/archetype from MONSTERS when the id is there; stand-in
##            models until the real ones, A1.x). While a kill step needs an area's monsters, the area (not
##            each monster) is marked on the minimap and the world map for the hero to go and hunt in.
##            Later: each area gets its own decoration / terrain (dens, pens, trampled pasture).
##   pickups  [item id, x, z]; one shows only while a collect step wants it.
## Points as in QUESTS. Areas lie OUTSIDE the villages (baked villages are 85 m round: keep areas ~120 m out,
## off the roads); no monsters inside a village. Quest monsters come back a while after they fall (killed too early, they would block
## the chain).
## Each area also has a "theme" (AreaDress builds it: every spawn area shows something corrupted).
const QUEST_SPAWNS := {
	"millbrook": {
		"areas": [
			{"id": "granary", "name": "Granary Rats", "at": [-92.0, 77.0], "radius": 24.0, "theme": "rotting_granary",
				"monsters": [["giant_rat", "Giant rat", 4], ["rat_queen", "Rat Queen", 1]]},
			{"id": "east_field", "name": "The East Field", "at": [150.0, 20.0], "radius": 32.0, "rect": [70.0, 55.0], "theme": "blighted_field",
				"monsters": [["crow", "Crow", 3], ["wild_boar", "Wild boar", 2]]},
		],
		"pickups": [["wheel", -20.0, 35.0], ["cabbage", 147.0, 16.0], ["cabbage", 153.0, 23.0], ["cabbage", 151.0, 13.0]],
	},
	"hollowmere": {
		"areas": [
			{"id": "high_pastures", "name": "The High Pastures", "at": [-116.0, -18.0], "radius": 16.0, "theme": "trampled_pasture",
				"monsters": [["grey_wolf", "Grey wolf", 4]]},
			{"id": "greymuzzle_lookout", "name": "Greymuzzle's Lookout", "at": [-150.0, -45.0], "radius": 8.0, "theme": "wolf_den",
				"monsters": [["old_greymuzzle", "Old Greymuzzle", 1]]},
			{"id": "levy_pen", "name": "The Levy Pen", "at": [92.0, -77.0], "radius": 9.0, "theme": "levy_pen",
				"monsters": [["black_reeve_guard", "Black Reeve guard", 3]]},
		],
		"pickups": [["levy_ledger", 28.0, -36.0]],
	},
}


## The monster areas whose monsters include `monster_id`, as [village id, area] pairs.
static func quest_areas(monster_id: String) -> Array:
	var out: Array = []
	for vid in QUEST_SPAWNS:
		for a in (QUEST_SPAWNS[vid] as Dictionary).get("areas", []):
			for m in a["monsters"]:
				if String(m[0]) == monster_id:
					out.append([vid, a])
					break
	return out


## Dev test chain using every step type (village "": hub-local points); not active unless QuestLog.use_chains(WorldData.QUEST_TEST) is called.
const QUEST_TEST := [[
	{"id": "t_one", "title": "Test One", "village": "", "giver": "elder", "reward": {"xp": 0.25, "item": "", "loot": {"zone": "Millbrook", "rank": "elite", "level": 5}}, "steps": [
		{"type": "cutscene", "goal": "Watch", "pages": ["A", "B"]},
		{"type": "talk", "goal": "Talk to the elder", "npc": "elder", "pages": ["Hello", "Go on"]},
		{"type": "kill", "goal": "Kill rats", "targets": {"rat": 2, "crow": 1}},
		{"type": "collect", "goal": "Gather wheels", "item": "wheel", "count": 2, "at": [[10.0, 10.0]]},
	]},
	{"id": "t_two", "title": "Test Two", "village": "", "giver": "elder", "reward": {"xp": 0.5, "item": "sword"}, "steps": [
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
## Dungeons, one per village (docs/DUNGEONS.md). The entrance is a cave mouth in a rock outcrop next to the village's
## monster area `near`; "at" is village-relative like QUEST_SPAWNS, the mouth faces "face" (a village-relative point).
## A footpath joins it to the roads (PrologueGen._area_paths, tag "<vid>/<id>"), bending round `near` by "side".
## Walking into the mouth opens the dungeon panel (DungeonPanel); its Enter builds the inside (DungeonWorld).
## "layout" is the inside (DG1 stand-in rooms; DG7 replaces it with the cave kit), in dungeon-local metres x/z
## (the party enters at "entrance" and heads toward -z):
##   rooms    [{"id", "at": [x, z] centre, "size": [w, d]}] axis-aligned chambers
##   tunnels  [[room i, room j]]: a tunnel TUNNEL_HW wide from centre to centre (only its part between the rooms shows)
##   packs    [{"room", "at", "mobs": [[MONSTERS id, count, name override?]], "aggro"?}] pull together
##   boss     {"mob": MONSTERS id, "at", "aggro"}; exit: where the way out opens when the boss falls
const DUNGEONS := {
	"millbrook": {"id": "rat_warrens", "name": "The Rat Warrens", "at": [-124.0, 104.0], "face": [-92.0, 77.0],
		"near": "granary", "side": 1.0, "level": 3, "boss": "The Rat King",
		"unlock": {"quest": "mb_rats", "step": 3},   # (the gate opens when Hal sends the hero: quest mb_rats at step 4, or finished)
		"blurb": "Under the rotting granary the drains open into a warren older than Millbrook. Something down there feeds the rats, and something wears a crown.",
		"layout": {
			"rooms": [
				{"id": "drain_mouth", "at": [0.0, -14.0], "size": [14.0, 24.0]},
				{"id": "cistern", "at": [10.0, -50.0], "size": [24.0, 20.0]},
				{"id": "bone_tunnel", "at": [-3.0, -84.0], "size": [11.0, 22.0]},
				{"id": "kings_hall", "at": [2.0, -124.0], "size": [30.0, 28.0]},
			],
			"tunnels": [[0, 1], [1, 2], [2, 3]],
			"entrance": [0.0, -9.0],
			"packs": [
				{"room": 0, "at": [1.0, -22.0], "mobs": [["giant_rat", 3]]},
				{"room": 1, "at": [12.0, -52.0], "mobs": [["giant_rat", 4], ["rat_shaman", 1]]},
				{"room": 2, "at": [-3.0, -78.0], "mobs": [["giant_rat", 2]], "aggro": 6.0},
				{"room": 2, "at": [-2.0, -90.0], "mobs": [["giant_rat", 2]], "aggro": 6.0},
			],
			"boss": {"mob": "rat_king", "at": [2.0, -127.0], "aggro": 12.0},
			"exit": [2.0, -136.0],
		}},
}


const MONSTERS := {
	"giant_rat": {"name": "Giant rat", "zone": "millbrook", "level_min": 1, "level_max": 2,
		"rank": "normal", "archetype": "swarm", "model": "M1"},
	"rat_queen": {"name": "Rat Queen", "zone": "millbrook", "level_min": 3, "level_max": 3,
		"rank": "elite", "archetype": "swarm", "model": "M1Q"},
	"rat_shaman": {"name": "Rat shaman", "zone": "millbrook", "level_min": 3, "level_max": 3,
		"rank": "elite", "archetype": "swarm", "model": "M1S"},   # (MB6d: the Warrens' room-1 elite; the Queen stays the quest's)
	"rat_king": {"name": "The Rat King", "zone": "millbrook", "level_min": 4, "level_max": 4,
		"rank": "dungeon_boss", "archetype": "brute", "model": "M1K"},   # (DG8: his own glb, art/models/quadruped.py rat_king)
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
		"rank": "elite", "archetype": "brute", "model": "M3P"},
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
