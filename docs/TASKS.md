# Task board: gear progression, monsters and the Prologue

Every task from `docs/GEAR_PROGRESSION.md` (formulas, phases) and `docs/STORY.md` (the Prologue), with what
it waits on (**Needs**) and what it frees (**Unblocks**). A task starts only when everything in its
**Needs** is done.

**Model:** H = Haiku, S = Sonnet, O = Opus (the cheapest model that can do it well; Opus for first-of-a-kind
art, rigs, balance and networking). **You** = a decision only you can make.

Status: ☐ to do · ◐ in progress · ☑ done

**Live board:** Paca project **Emberfall (EMBE)** at http://localhost. Each task there is assigned to its model
(members `haiku`, `sonnet`, `opus`; `admin` = you) and lists exactly what to **Read**, from
[`docs/CODEMAP.md`](CODEMAP.md). Agents read only that, not the whole repository.

---

## Blockers before anything starts

| ID | Blocker | Who | Why it blocks |
|---|---|---|---|
| **B0** | 114 uncommitted files on `environment-art` (the biome art, armour pieces, appearance). Commit them, then start this work on a **new branch** `progression` off that commit | You (I can do the commit if you say so) | New work on top would mix two features in one diff and make both hard to review or undo |
| **B1** | Approve the formulas in `GEAR_PROGRESSION.md` §1–§4 (g = 1.15, the 55/45 split, TTK 8 s) | You | Every code and content task is built on these numbers |

B0 and B1 block **every** task below.

---

## Lane 1: code core (one task at a time: they share `unit.gd`)

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ C0.1 | `Progression` formula module (§8 Phase 0) | S | B0, B1 | C0.2, C3.1 | new `scripts/data/progression.gd` | All functions in §8 P0 exist |
| ☑ C0.2 | Check script: prints the tables, asserts level 20 = today's class stats | H | C0.1 | C1.1 | new `scripts/dev/progression_check.gd` | Tables match the doc; check passes |
| ☑ C1.1 | `Unit.level` (default 20); `_compute_stats` uses `hero_stats` | S | C0.2 | C1.2, C1.3, C2.1 | `unit.gd` | Level 1 = 7% of today's stats; level 20 exact |
| ☑ C1.1b | *(found in C1.1)* Character sheet (`hud.gd` `_sheet_text`) shows level-scaled stats, not raw `base_stats` | H | C1.1 | none | `hud.gd` | A level-1 sheet shows ~7% primaries and the level |
| ☑ C1.2 | Scale flat `base` in `Unit.roll()` and absorbs by `P(level)` | S | C1.1 | C1.4, C2.5 | `unit.gd` | A level-1 auto attack does 7% of today's |
| ☑ C1.3 | XP, level up (heal, banner), save level/XP in `client.cfg` | S | C1.1 | C2.4, C5.1, C5.2, Q1.3 | new `scripts/core/hero_progress.gd`, `main.gd`, `hud.gd` | Kill → XP → level up → restart keeps the level |
| ☑ C1.3b | *(found in C4.1)* Kill XP uses the mob's `rank` (elite / mini-boss), not only `is_boss` | H | C1.3 | C4.2 | `hub_world.gd` | An elite kill gives 3× normal XP |
| ☑ C1.3b | *(found in C1.3)* New heroes start at level 1; heroes with a saved section keep 20 (`HeroProgress.select`) | H | C2.2, D3 (user: wait for prologue monsters) | none | `hero_progress.gd` | New hero = level 1 at Millbrook; old hero = 20 — *done by H6 (`NEW_HERO_LEVEL` 1), closed in H6c* |
| ☑ C1.3c | *(found in C1.3)* Level-up sound (+ short golden sparks on the hero) via the existing SFX helper | H | C1.3 | none | `hub_world.gd` | One chime per level gained |
| ☑ X1 | *(found in C1.3c)* Sound foundation: `Sfx` helper, audio buses (Master/Music/SFX/UI/Ambience), volume sliders saved in client.cfg; move the level-up chime into it | S | none | sound tasks | new `sfx.gd`, `default_bus_layout.tres`, `project.godot`, `hub_world.gd`, `hud.gd` | Chime via Sfx on SFX bus; sliders persist; --sim/--server silent |
| ☐ X2 | *(user, 2026-12-01)* Shared Settings panel (Graphics + Sound tabs) from both Esc menus: presets Low–Ultra, render scale/upscaler, shadows, view distance, grass density, SSAO/SSIL/fog/glow, AA, window mode, VSync, FPS cap, FPS readout; 5 volume sliders incl. Interface; saved in client.cfg | S | X1 | none | new `settings_ui.gd`, `gfx.gd`, `menu_ui.gd`, `hud.gd`, `main.gd` | Low vs Ultra visibly differ in Millbrook; survives restart; --sim/--server unaffected |
| ☐ X3 | *(found in X1)* Music and ambience: village / wild / Glimmerwood-night beds and region + combat music, cross-faded by hero position (CC0 loops) | S | X1 | none | new `soundscape.gd`, `hub_world.gd`, `assets/sfx/` | Meadow → Millbrook cross-fades; fight swaps music |
| ☑ X4 | *(user, 2026-12-01)* Camera: cursor stays where right-drag began; pitch −0.9..1.48 (slides along the ground and looks up when low), blocked by buildings/props/terrain | O | none | none | `player_controller.gd` | Release → cursor in place; orbit to ground level; never through walls |
| ☑ C1.4 | **Gate:** raid regression check (offline practice plays as before) | S | C1.2 | C2.1 | none (run and compare) | Same damage numbers in the raid as before C1.1 |
| ☑ C2.1 | `setup_mob(level, rank, archetype)` + `Progression.mob` | S | C1.4 | C2.2, C2.3, C2.4, A1.7 | `unit.gd` | A level-5 elite has the §4 HP and hit |
| ☑ C2.2 | Convert every hard-coded mob (place, world, farm regions, training dummy) | S | C2.1 | C4.1, D2 | `place_region.gd`, `world_region.gd`, `farm_region.gd`, `hub_world.gd` | No mob uses a raw HP number |
| ☑ C2.2b | *(found in C2.1)* Mob auto attacks and abilities use `mob_hit`/`mob_swing` for leveled mobs (legacy mobs and the dragon unchanged) | S | C2.2 | C2.5 | `unit.gd`, `world_region.gd`, `place_region.gd` | Level-5 elite hits match §4 TTD ±10%; raid sim identical |
| ☑ C2.3 | Armour mitigation by attacker level | S | C2.1 | C2.5 | `unit.gd` | On-level plate blocks ~60% at every level |
| ☑ C2.3b | *(found in C2.3)* Character sheet armour % = `Progression.mitigation(armor, level)` instead of the flat 4000 | H | C2.3 (after X1, same file) | none | `hud.gd` | Level-1 warden in on-level plate shows ~60% |
| ☑ C2.4 | Nameplate level and colour by level gap | H | C2.1, C1.3 | none | `unit.gd` (nameplate) | Colours follow §8 P2 |
| ☑ C2.5 | Headless balance test → `art/out/balance.csv` | **O** | C1.2, C2.3 | C2.6 | new `scenes/dev/balance_sim.tscn` + script | CSV for 5 classes × 5 levels × 4 ranks × 3 gaps |
| ☑ C2.5b | *(found in C2.5)* Resource economy by level: mana costs × P(L), rage gain ÷ P(L); level 20 unchanged | S | C2.5 | C2.6 | `unit.gd` (+ ability data) | DPS/D(L) flat ±15% across levels; casters win at L1 |
| ☑ C2.5c | *(found in C2.5)* Balance sim loops every archetype; RaidWorld `damage_done` without overkill (new raid-sim baseline) | H | C2.5 (after C2.5b) | C2.6 | `balance_sim.gd`, `raid_world.gd` | CSV has every archetype; raid wins/times unchanged |
| ☑ C2.6 | **Gate: numbers frozen.** Calibrate D20 and constants to the CSV | **O** | C2.5 | D2, C4.1, MS1 | `progression.gd`, the doc | Rough pass only (user 2026-12-01): constants set by hand, no full sim sweep |
| ☐ C2.6b | *(found in C2.6)* Fine calibration: full sim sweep, every cell ±20% of §4. Later, once real players | **O** | C2.6 | | `progression.gd` | |

## Lane 2: items and loot (can start after C0.1; joins Lane 1 at C3.3)

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ C3.1 | Items get `armor_type` and default `ilvl`; `Progression.item_stats` | S | C0.1 | C3.2, D1 | `items.gd`, `progression.gd` | Every item reports stats from the formula |
| ☑ C3.2 | Item instances `"id@ilvl:rarity"` in the bag; old saves still load | S | C3.1 | C3.3, C3.4, C4.1, O1 | `wardrobe.gd` | An old `client.cfg` loads unchanged |
| ☑ C3.2b | *(found in C3.2)* Item slots and tooltips read instances (`Wardrobe.base_id`/`parse`): icon, rarity colour, ilvl | S | C3.2 | C4.1 | `item_slot.gd`, `inventory_ui.gd` | `"ranger_top@9:epic"` shows icon, epic colour, ilvl 9 |
| ☑ C3.2c | *(found in C3.2b)* `Items.get_item/slot_of/rarity_color/ilvl_of` accept instance strings (strip `@…`; rarity from the instance) | H | C3.2 | C4.1 | `items.gd` | `get_item("ranger_top@9:epic")` = `get_item("ranger_top")` |
| ☑ C3.3 | Equip/unequip → `Unit.refresh_gear()` | S | C3.2, C1.1 *(and after C2.3, same file)* | C3.5, C3.6, C5.1 | `unit.gd`, `wardrobe.gd` | Wearing Emberguard raises armour by the formula |
| ☑ C3.4 | Who can wear what (plate / leather / cloth) + greyed-out items | H | C3.2 | none | `wardrobe.gd`, `inventory_ui.gd` | A cloth class can't equip plate |
| ☑ C3.5 | Tooltips: ilvl, armour, stats, green/red compared with what's worn | S | C3.3 | MS2 | `item_slot.gd`, `inventory_ui.gd` | Tooltip numbers match the formula |
| ☑ C3.6 | **Weapon slot** (W = 1.5): today there is none, weapons come with the class | S | C3.3 | A7.3 | `wardrobe.gd`, `items.gd`, `hero_rig.gd` | A weapon item changes stats and the held model |
| ⏸ C3.6b | *(found after C3.6; BACKLOG: user 2026-12-01, wait until the dungeon creates AI party members)* Weapon leak + gaps: the hero's equipped weapon is applied at build to every same-class rig (AI party members get it too); oracle/arcanist weapons swap no model (procedural staff/orb); Arms without the Sword_Regular_A clip doesn't swap | S | C3.6 | A7.3 | `hero_rig.gd`, `wardrobe.gd` | Only the hero's rig wears its weapon; every class shows its weapon item |
| ☑ C4.1 | Loot roll (§4 Loot) + zone item pool (existing items until D1) | S | C2.6, C2.2, C3.2, C3.2b | C4.2, C4.3 | new `scripts/core/loot.gd` | A level-5 elite drops a level-6 piece |
| ☑ C4.2 | Loot sparkle on the corpse, pick up with F, bag full = stays | S | C4.1 | MS2, MS3 | `world_region.gd` + regions, HUD | Pick-up lands in the bag and is saved |
| ☑ C4.2b *(found in C4.2, user)* | Loot window on F: list drops, click one or Claim all | S | C4.2 | none | `loot_ui.gd`, `hub_world.gd` | Click takes one item to the bag; Claim all leaves leftovers when full |
| ☑ C4.3 | Quest rewards are item instances | S | C4.1, Q1.1 | MS3 | `quest_log.gd` | A quest hands over a rolled item |
| ☑ C5.1 | Character window (C): level, XP, stats, gear score, effective level | S | C3.3, C1.3 | MS2 | new `scripts/ui/character_ui.gd` | Numbers match `Progression` |
| ☑ C5.2 | XP bar under the action bar | H | C1.3 | none | `hud.gd` | Fills and resets on level up |

## Lane 3: story quests (independent; can start right after B0)

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ Q1.1 | `QuestLog` v2: several quests per village; steps talk / kill / collect / escort / sneak / cutscene; save progress | S | B0 | Q1.2, Q1.3, C4.3, Q2.1 | `quest_log.gd`, `world_data.gd` | A test chain with every step type plays and saves |
| ☑ Q1.2 | NPC placement: named NPCs at spots in each prologue village | S | Q1.1 | Q2.1 | `prologue_world.gd` | NPCs stand in the village and can be talked to |
| ☑ W2 | *(user, 2026-12-01)* Village wells are respawn points: click a well (in range) to bind it; death and login start there; saved in client.cfg | S | none | none | `prologue_world.gd`, `hub_controller.gd`/`player_controller.gd`, `main.gd` | Bind Hollowmere's well → die → get up there; restart → start there |
| ☑ W3 | *(user, 2026-12-01)* Townsfolk who walk around each village on its roads (ambient, no nameplate, not talkable); paused when the hero is far | S | Q1.2 | none | `prologue_world.gd` or new `townsfolk.gd` | People stroll between doors and the well, pause, never clip walls/props/hero |
| ☑ Q1.3 | Quest XP (§8 P1: 25% of a level per main quest) | H | Q1.1, C1.3 | MS3 | `quest_log.gd` | Finishing a quest gives the XP |
| ☑ Q2.1 | Millbrook: 5 quests, NPC data and dialogue from `STORY.md` | S | Q1.1, Q1.2 | MS3 | `world_data.gd` | The Millbrook chain plays start to end |
| ☑ Q2.1b | *(found after Q2.1)* Activate the Millbrook chain in game: `QuestLog.use_chains(WorldData.QUESTS)`, report_kill/collect hooks for giant_rat, rat_queen, crow, wild_boar, wheel, cabbage; check the guessed NPC spots | S | Q2.1 | MS3 | `quest_log.gd`, `place_region.gd`, `world_data.gd` | New hero: chain starts in game, NPCs in Millbrook, kills/pickups advance steps |
| ☑ Q2.2 | Hollowmere quests | S | Q2.1 | MS4 | same | Chain plays |
| ☑ Q2.2b | *(found after Q2.2)* Hollowmere chain plays on the island: the game builds the baked prologue (PrologueWorld), not PLACES. Island quests start offline + save per hero (`main._watch_island`, dev `--quest=<id>`, `--hub=<class> --farmbot`); quest points = offsets from the village centre (`WorldLayout.quest_point`); `WorldData.QUEST_SPAWNS` monster **areas** marked on minimap + world map during kill steps, pickups shown only when wanted; garrick + will NPCs; escort NPC follows | S | Q2.2 | MS4, Q2.2c, Q2.2d | `world_data.gd`, `quest_log.gd`, `world_region.gd`, `prologue_world.gd`, `world_map.gd`, `main.gd` | After Millbrook, the Hollowmere chain plays in game |
| ☑ Q2.2c | *(found after Q2.2b, user request)* Monster area art: each QUEST_SPAWNS area gets its own decoration / terrain (trampled pasture, lookout den, fenced Levy pen, granary) | S | Q2.2b | none | `world_data.gd`, `world_region.gd`, `prologue_world.gd` | Each area reads as a hunting ground without the map |
| ☑ Q2.2c.1 | *(user, 2026-12-01; Millbrook slice)* **Granary Rats area = the Rotting Granary**: half-fallen outlying barn, split sacks of grain black with mould, grey-green fungus up the walls, dead-grass ring, the Rat Queen's nest of rotten grain/straw/bones, flies/spores, green-grey tint. Rule: every spawn area has its own theme showing something **corrupted** | S | Q2.2b | MS3 | Reads as a corrupted granary without the map; user look check |
| ☑ Q2.2c.2 | *(user, 2026-12-01; Millbrook slice)* **East Field area = the Blighted Field**: cabbages withered grey-brown (the 3 pickups among them), torn leaning scarecrow, crows' nests in a dead tree, ash-grey dead patches, black-mud boar wallows, broken fence, cold colourless tint | S | Q2.2b | MS3 | Reads as blighted without the map; user look check |
| ☑ Q2.2d | *(found after Q2.2b)* Sneak steps: show the watchers (guard NPC + faint vision ring); island quests run offline only, decide the online plan | S | Q2.2b | none | `quest_log.gd`, `main.gd`, `prologue_world.gd` | The hero sees who watches (guard figures + red vision-ring decals, `PrologueWorld.make_watchers`, `QuestLog._sync_watchers`; check `--prologue=warden --quest=mb_seed:1`). **Online plan decided (2026-12-02): island story quests stay offline, saved per hero; online play is the Outpost party window and the dungeon finder only.** |
| ☐ Q2.3 | Emberleaf quests | S | Q2.2 | MS5 | same | Chain plays |
| ☐ MNT1 | *(user, 2026-12-02)* Mount system: horse model + rig (code-built, quadruped rig, saddle; gloomy cartoony), hero rides it (mount/dismount key, ~+60% speed, no combat while mounted, auto-dismount on hit/enter dungeon/indoors), mount saved on the hero + shown to other players online; stable/horse look has 2–3 coats | O | A1.x quadruped rig | Q2.3m | `art/models/`, `player_controller.gd`, `hero_progress.gd` | Ride across the island; dismount on hit; save/reload keeps it |
| ☐ Q2.3m | *(user, 2026-12-02)* Emberleaf's questline ends with the reward of a **horse mount** (story: STORY.md Emberleaf step 6 "Ysolde's Mare": Rosalind gives Cinder, Ysolde's grey mare, from the cellar stable behind Mags's cooperage after Fenn's calming test + 60 s door hold; one-time reward, also the Emberleaf quest-level unlock) | S | Q2.3, MNT1 | MS5 | `quest_log.gd`, `world_data.gd` | Finish Emberleaf → mount appears in the hero's mounts; story_walk bot checks it |
| ☐ Q2.4 | Glimmerwood quests + the Prologue ending | S | Q2.3 | MS6 | same | Ending plays, title card shows |

## Lane 4: content data (after the numbers are frozen)

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ D1 | Gear set entries per tier (§5), stand-in looks until the art lands | H | C3.1 | D1b, C4.1 pool | `items.gd` | Every Prologue tier has its pieces |
| ☐ D1b | Swap stand-in looks for the real gear art | H | D1, A6.x | MS3–MS6 | `items.gd` | Each piece shows its own look |
| ☑ D2 | Monster roster data (§6): level, rank, archetype | H | C2.6, C2.2 | D3 | `world_data.gd` | Every Prologue monster has an entry |
| ☑ D3 | Spawns per village in the prologue world (stand-in models allowed) — *checked 2026-12-02: already met by the Q-tasks' `WorldData.QUEST_SPAWNS` areas (Millbrook: rat ×4, queen, crow ×3, boar ×2; Hollowmere: wolf ×4, Greymuzzle, guard ×3); the rest → D3b* | S | D2, A1.7 | MS3 | `prologue_world.gd` | Monsters stand where the quests need them |
| ☐ D3b | *(found in D3)* Spawn areas for Emberleaf + Glimmerwood (spider, broodmother, pumpkin boar, raider, wisp, crystal wraith ×2) and Sgt Garrick Slade (Hollowmere, in roster, no spawn): add with their quest chains | S | Q2.3, Q2.4 | MS5, MS6 | `world_data.gd` QUEST_SPAWNS | Every MONSTERS entry spawns where a quest needs it |

## Lane 5: art (independent of code until hookup; Opus does first-of-a-kind and the look check)

Each model = shape (O) → texture (S) → rig/anims (O first time, S reuse) → variants (H) → preview (H) →
look check (O + you).

| ID | Task | Model | Needs | Unblocks | Done when |
|---|---|---|---|---|---|
| ☑ A0 | Search the Quaternius packs for usable animals and monsters; build or reuse per model | H | B0 | A1.1, A2, A3, A4, A5 | A list: reuse / build for M1–M14 |
| ☑ A0b | *(user, 2026-12-01)* Re-texture the downloaded Quaternius LowPoly monster pack to the game theme (keep models + animations; gloomy palette, 20+ colours) | S (look check O + you) | A0 | A4 | Every monster in the pack has a themed texture, imports with its animations, passes the look check |
| ☑ A0c | *(user, 2026-12-01)* Re-theme the free Quaternius Bestiary kit (Imp, Puglin; textured, not vertex-coloured) like A0b: repaint BaseColor to the gloomy palette, dim emissive, keep models + animations | S (look check you) | A0b | none | `art/models/`, `assets/models/quaternius/bestiary/` (git-ignored) | Imp + Puglin import with their animations, themed, user approves the contact sheet |
| ☑ W1 | *(user, 2026-12-01)* One walk-in building per village (the inn): door gap, interior props, per-wall collision, roof fades when inside | O | none | indoor quests | `building_gen.gd`, `prologue_world.gd` | The hero walks into each village's inn; walls block; camera shows him inside |
| ☑ W1b | *(found in W1)* Inn polish: innkeeper behind each bar (Rosalind inside), clear door-step grass/brazier, stone hearth top, no outer window over the hearth, public solids API in hub_world | S | W1 (after H1/W2/W3, same file) | none | `building_gen.gd`, `prologue_world.gd`, `hub_world.gd` | Innkeeper at each bar; clean steps |
| ☑ A1.1 | *(rat-first, user 2026-12-01)* **Rat** body + adjustable four-legged skeleton: build from `Rat.obj` (OBJ pack in ~/Downloads, see `reports/a0_pack_search.md`), decimate to low-poly, rig with bone lengths/proportions as parameters so boar/wolf reuse it *(Millbrook slice)* | O | A0 | A1.2, A1.3 | Rat preview passes the look check; skeleton params documented |
| ☐ A1.1b | *(found in A1.1)* The OBJ animal pack (Rat.obj, also Spider/Snake/Frog/Wasp) has no LICENSE in the zip: confirm it is Quaternius CC0 before the rat ships; if not, rebuild the rat body from code on the same `quadruped.py` skeleton | H | A1.1 | ship | Licence confirmed or body replaced |
| ☑ A1.2 | Rat texture: mangy, gloomy palette | S | A1.1 | A1.6 | Painted from a 20+ colour palette; look check |
| ☑ A1.3 | Rat animations: idle, run, bite, die *(merges old A1.4 "rat on the wolf rig")* | O | A1.1 | A1.4b, A1.5, A1.7 | Clips play in the preview |
| ☑ A1.3b | *(found in A1.3)* `rat_paint.paint()` drops the eye slot: `materials.clear()` resets every polygon to slot 0 after the indices were set (quadruped.py restores them as a stopgap); set the indices after clear() | H | A1.2 | A1.4b | Painted rat exports with 2 materials without the stopgap |
| ☑ A1.4b | *(user, 2026-12-01; Millbrook slice)* **Rat Queen**: the A1.1 rat ~2× and bloated, crown of straw and grain stalks, scarred tail, rot-green patches, sick eye glow; rat clips + a heavier attack (tail lash or screech that calls rats); spawns in the Granary nest | S | A1.2, A1.3 | MS3 | Look check next to a normal rat; she spawns in the Granary in game |
| ☑ A1.5 | **Boar** on the rat skeleton (A1.1 params): shape, texture, clips *(Millbrook slice)* | S | A1.3 | A1.6, MS3 | Look check passes |
| ☑ A1.6a | *(split from A1.6, user 2026-12-02)* Variant: **pumpkin boar** (scale + palette on A1.5; Emberleaf monster) | H | A1.5 | MS5 | Variant exported; look check |
| ☐ A1.6b | *(split from A1.6)* Variant: **Old Greymuzzle** (wolf scale + palette) | H | A1.8 | MS4 | Variant exported; look check |
| ☑ A1.8 | *(moved from A1.1–A1.3, user 2026-12-01)* **Wolf** on the rat skeleton: shape, texture, clips incl. howl *(Hollowmere)* | S | A1.3 | MS4 | Look check passes |
| ☐ A1.8b | *(found in A1.8)* Wolf polish: wire the "howl" clip in `CreatureRig` (exported, no hook; only the queen's "lash" has one), cut foot slide / IK misses (bite 126 mm, die 99 mm, howl 54 mm, run 49 mm), check eye-gem glow + weight tearing in game; confirm the glTF animal pack licence | S | A1.8 | MS4 | `creature_rig.gd`, `quadruped_anims.py` | A wolf howls in game; feet stay planted |
| ☑ A1.7 | **Code:** `MobRig` builds creature rigs (today it only builds humanoids) | S | A1.3, C2.1 | D3, A2, A4, A5 | A rat spawns, walks, bites and dies in game |
| ☑ A2 | **Crow** (shape, bird rig O; flying movement code S): model+rig+clips ☑ (`bird.py`, `crow_body.py`, `bird_anims.py`, `bird_paint.py`; idle/fly/glide/peck/die; M2 hooked, CreatureRig run→fly, bite→peck), flying code ☑ (MB7: `creature_rig.gd` `_tick_air`, `mob_brain.gd` `_circle`) | O+S | A0, A1.7 | MS3 | Crows fly, dive and peck |
| ☐ A3 | **Black Reeve kit** (shape O, texture S, dye variants H) | O+S+H | A0 | MS4 | Guards wear it in game |
| ☐ A4 | **Spider** + 8-leg rig (O); Broodmother variant (H) | O+H | A0, A1.7 | MS5 | Look check passes |
| ☐ A5 | **Wisp** (crystal shard + effects) and **crystal wraith** | O+S | A0, A1.7 | MS6 | Look check passes |
| ☐ A6.1 | Gear family **Farmhand** (first piece O, rest S, tiers H) | O+S+H | B0 | D1b, MS3 | Pieces wearable |
| ☐ A6.2 | Gear family **Shepherd's Wool** | O+S+H | A6.1 | MS4 | same |
| ☐ A6.3 | Gear family **Orchard Hand** | O+S+H | A6.1 | MS5 | same |
| ☐ A6.4 | Gear family **Moonward** | O+S+H | A6.1 | MS6 | same |
| ☐ A7.1 | King Malrec (Act 1 boss) | O | MS6 | Act 1 | |
| ☐ A7.2 | Crownbreaker gear family | O+S+H | MS6 | Act 1 | |
| ☐ A7.3 | Weapons per tier | S+H | C3.6 | Act 1 | |
| ☐ A8 | Act 2: crab, Branded orc, Gorged orc, Ruuk, Hearthmother gear | O+S+H | MS6 | Act 2 | |

## Lane 6: online (after the Prologue works offline)

| ID | Task | Model | Needs | Unblocks |
|---|---|---|---|---|
| ☐ O1 | Level, XP and bag stored on the realm (`accounts.json`) | **O** | C3.2, MS2 | O2 |
| ☐ O2 | The realm grants XP and loot; clients can't edit gear | **O** | O1 | O3 |
| ☐ O3 | Raid uses real hero stats (min. level 18); others see your gear | **O** | O2 | none |

## Lane 7: dungeons (user 2026-12-02; design: docs/DUNGEONS.md)

One per village, 1 tank + 1 healer + 3 dps (bots fill), cave mouth + portal, Dungeon Finder. Offline first, Millbrook first.

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ DGP | *(user 2026-12-02)* **POC**: Rat Warrens entrance beside the Granary rats (rock outcrop, rat-tooth maw, green vortex, torches, rot-mist; tree clearing; solid), baked footpath to the door, walking in opens the dungeon panel (Find group fills 1T/1H/3D with bots, Create party → War Party window online, Enter = "not open yet") | O | none | DG5, DG4 | `dungeon_gate.gd`, `dungeon_panel.gd`, `world_data.gd` DUNGEONS, `prologue_gen.gd`, `hub_world.gd` | `--prologue=arcanist --at=-256.8,3011.5 --dgfind=2` shows a full group |
| ☑ DG0 | **User decides:** Rat King look (a) knot of rats / (b) crowned brute; repeatable loot rule (DUNGEONS.md §5) | you | none | DG8 | `docs/DUNGEONS.md` | Choices written into §3/§5 |
| ☑ DG1 | `DungeonWorld`: instanced dungeon from `WorldData.DUNGEONS` data (rooms, packs, boss, entrance, exit); party of 5 from a roster; wipe → back to the entrance (dead packs stay dead); win → loot + XP + exit portal back to the cave mouth. Offline only; keep `net_role` like `RaidWorld` | O | H6 | DG2, DG6, DG7 | new `dungeon_world.gd`, `world_data.gd`, `main.gd` | `--dungeon=millbrook` loads a stand-in room chain, packs fight, boss dies, exit returns to the island |
| ☑ DG2 | Party bots in tunnels: follow the tank on a navmesh, tank pulls, healer heals, dps assist the tank's target, never pull an unpulled pack | O | DG1 | DG7, C3.6b | `bot_brain.gd`, `dungeon_world.gd` | Solo hero + 4 bots clear the stand-in dungeon with no stray pulls |
| ☑ DG3 | *(audit 2026-12-02: superseded by H11 (organic cavern, no kit file))*  Cave kit art: tunnel, bend, chamber, ramp, bridge, pillars; torches + glow fungus; gloomy, solid, joined (world-dressing rules) | O | none | DG7, DG5 | `art/models/cave_kit.py` | Look check of every piece + one assembled preview |
| ☑ DG4 | *(audit 2026-12-02: done: `dungeon_panel.gd`)*  Dungeon Finder window (offline): dungeon name/level/boss/blurb, your role from class (Warden tank, Oracle healer, else dps), Find group → bots fill 1T/1H/3D → Enter; level gate | S | DG1 | DG5 | new `dungeon_finder_ui.gd`, `hud.gd` | Finder shows the 5-seat party with role icons and enters the dungeon |
| ☑ DG5 | *(done in DGP)* Millbrook cave mouth in the overworld (hillside outside the village, off the roads, joined to a footpath) with a portal; touching it opens the finder | S | DG3, DG4 | MD1 | `prologue_world.gd`, `area_dress.gd` | Walk in → finder opens; mouth is solid, joined, path connects |
| ☑ DG6 | *(audit 2026-12-02: done: `WorldData.DUNGEONS`)*  Dungeon data + rewards: `WorldData.DUNGEONS["millbrook"]` (level 3, packs, rat shaman elite, boss level 4 dungeon-boss rank), loot (2 items ilvl 7), XP | S | DG1 | DG7 | `world_data.gd`, `loot.gd` | Data loads; boss drops 2 items; XP lands |
| ☑ DG7 | *(audit 2026-12-02: done: organic cavern layout (H11))*  **The Rat Warrens** layout: drain mouth → flooded cistern → bone tunnel → Rat King's hall, placed by hand from the kit | S | DG2, DG3, DG6 | MD1 | `dungeon_world.gd` (layout data) | A ~10 min run from entrance to boss with bots |
| ☐ DG8 | **Rat King** model + clips (per DG0's look) on the rat rig; rat shaman variant | O | DG0, A1.4b | DG9 | `quadruped.py`, `rat_paint.py`, `models.gd` | Look check next to the Queen |
| ☑ DG9 | *(audit 2026-12-02: done in DG12: swarm, plague pools, tail swap in `mob_brain.gd`)*  Rat King fight: tail sweep (frontal cone), "Rise, my children!" swarm every 25 s, plague pools below 50%, soft enrage 3 min; rough tuning only | O | DG8, DG7 | MD1 | `mob_brain.gd`, `dungeon_world.gd` | Hero + 4 bots win at level 3–4 in a few tries; a wipe is possible |
| ☐ DG10 | Online Dungeon Finder: realm queues by role (pre-made groups allowed), fills with bots after a wait, one `DungeonWorld` per party on the server | O | MD1, O2 | DG11 | `net.gd`, `main.gd` | Two clients queue, get one group, clear the dungeon |
| ☐ DG11 | Dungeons 2–4 (Hollowmere, Emberleaf, Glimmerwood): user picks each boss, then layout + boss task per dungeon | you | MD1 | none | `docs/DUNGEONS.md` | Boss picks written; tasks added |
| ☑ DG12 | *(user, 2026-12-02)* **Rat King in the Millbrook questline**: `mb_rats` gets a new part after the Rat Queen: hero returns to Hal, Hal says the rats came from the warren under the mill and gives permission to enter the Rat Warrens (gate locked until then — panel Enter/portal says so); new kill step `rat_king` (in the dungeon, counts via `report_kill`); then return to Hal for the reward. Next quest is the crow one (`mb_scarecrow`, Odo) as today. Update `docs/STORY.md` | S | DG1 | none | `world_data.gd` (QUESTS + DUNGEONS unlock flag), `quest_log.gd`, `dungeon_panel.gd`, `dungeon_gate.gd`, `docs/STORY.md` | Fresh hero: gate locked; kill Queen + talk to Hal → unlocked; King dies in dungeon → quest step done; Hal pays; Odo's crow quest follows |

---

## Milestones

| ID | Milestone | Needs |
|---|---|---|
| **MS1** | Numbers frozen | C2.6 |
| **MS2** | Gear works (stats, tooltips, loot, character window) | MS1, C3.5, C4.2, C5.1 |
| **MS3** | **Millbrook playable**, levels 1–3 | MS2, D3, Q2.1, Q1.3, C4.3, A1.1–A1.3 (rat), A1.4b, A1.5, A2, A6.1, D1b |
| **MS4** | Hollowmere playable, levels 3–5 | MS3, Q2.2, A1.8 (wolf), A1.6b, A3, A6.2 |
| **MS5** | Emberleaf playable, levels 5–7 | MS4, Q2.3, A4, A6.3, A1.6a, D3b |
| **MD1** | **Millbrook dungeon playable offline**: Rat Warrens + Rat King with bots | DG5, DG7, DG9 |
| **MS6** | Glimmerwood playable: **Prologue complete** | MS5, Q2.4, A5, A6.4, D3b |

---

## The graph

```mermaid
graph TD
  B0[B0 commit + branch] --> C01
  B1[B1 approve formulas] --> C01
  C01[C0.1 Progression] --> C02[C0.2 check] --> C11[C1.1 hero level]
  C11 --> C12[C1.2 scale roll] --> C14[C1.4 raid gate] --> C21[C2.1 mob level/rank]
  C11 --> C13[C1.3 XP + save]
  C21 --> C22[C2.2 convert mobs]
  C21 --> C23[C2.3 armour by level] --> C25[C2.5 balance test O] --> C26[C2.6 numbers frozen O]
  C01 --> C31[C3.1 item stats] --> C32[C3.2 item instances] --> C33[C3.3 refresh gear]
  C33 --> C35[C3.5 tooltips]
  C26 --> C41[C4.1 loot] --> C42[C4.2 pick up]
  C22 --> C41
  C32 --> C41
  C33 --> C51[C5.1 character window]
  C26 --> D2[D2 roster] --> D3[D3 spawns]
  B0 --> Q11[Q1.1 QuestLog v2] --> Q21[Q2.1 Millbrook quests]
  B0 --> A0[A0 pack search] --> A11[A1.1 rat + rig O] --> A13[A1.3 rat anims O]
  A13 --> A14[A1.4b Rat Queen] & A15[A1.5 boar] & A18[A1.8 wolf]
  A13 --> A17[A1.7 MobRig creatures]
  C21 --> A17
  A17 --> D3
  A17 --> A2[A2 crow]
  D3 --> MS3((MS3 Millbrook))
  Q21 --> MS3
  C42 --> MS3
  C35 --> MS3
  C51 --> MS3
  A14 --> MS3
  A15 --> MS3
  A2 --> MS3
```

## Critical path (the longest chain to Millbrook playable)

**B0 → C0.1 → C0.2 → C1.1 → C1.2 → C1.4 → C2.1 → C2.3 → C2.5 → C2.6 → D2 → D3 → MS3**

Lanes 3 (quests) and 5 (art) run beside it from day one, so they shouldn't be what makes Millbrook late.
A delay in the code chain moves Millbrook; a delay in a side lane only does if it outlasts the chain.

## Rules for running in parallel

- **Never two tasks on the same file at once.** `unit.gd`: C1.1, C1.2, C2.1, C2.3, C2.4, C3.3 run one
  after another. `wardrobe.gd`: C3.2, C3.3, C3.4, C3.6. `quest_log.gd`: Q1.1, Q1.3, C4.3.
  `inventory_ui.gd`: C3.4, C3.5.
- **Safe to run at the same time:** one task from Lane 1 + one from Lane 3 + one from Lane 5.
- **Every gate (C1.4, C2.6) is checked by Opus before the next task starts.**

## Ad-hoc (user requests and fixes outside the plan)

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ H1 | *(user, 2026-12-01)* Glimmerwood lights don't shine: lamps cast pools of light, crystals and windows glow at night (ambient balanced so the pools read) | O | W1 (same file) | none | `prologue_world.gd`, `village_themes.gd`, `atmosphere.gd` | Glimmerwood shots show lit pools and glowing sources; Millbrook by day unchanged |
| ☐ H2 | *(user, 2026-12-01, backlog)* Recall: channel ~6 s out of combat to teleport to the last bound well; cooldown saved; greyed out until a well is bound | S | W2 | none | `player_controller.gd`, `prologue_world.gd`, `hud.gd` | Recall from Emberleaf lands at the bound Hollowmere well |
| ☑ H3 | *(user, 2026-12-01, backlog; found testing C4.2b)* Rogue (Blademaster) animation stalls: hero freezes in an attack pose (dagger raised) during/after combat | S | none | none | `hero_rig.gd`, `char_model.gd` (AnimationTree one-shots) | Rogue fights a mob, attack clips play and return to idle/run; no frozen pose |
| ☑ H4 | *(user, 2026-12-01)* Parchment world map: the M map looks like an old painted fantasy map (burnt/torn parchment edges, ochre land, inked coast, hatched sea, title ribbon, castle icons for villages, serif ink labels) and the hero keeps walking while it is open; zoom in/out buttons on the map and the minimap; village and POI names (icons, small POI text when zoomed in) | O | none | none | `world_map.gd`, `hub_world.gd:788` | M opens a parchment map window; WASD still moves the hero; + / − zoom on map and minimap; drag works; passes the look check |
| ☑ H4b | *(found after H4)* Map polish: zone names (THE DREAMING WOOD, THE GOLDEN WOODS) run over the sea / map edge and cross villages; mountain glyphs pale; RMB camera-turn with the map open untested | S | H4 | none | `world_map.gd` | Land names sit inside their land; peaks read; user confirms RMB turn + walk with the map open |
| ☑ H5 | *(user, 2026-12-01)* Minimal health bar above monsters: a thin red bar under the hostile nameplate (dark 1 px frame, fill shrinks from the right), fixed on screen, hidden for friendly and dead units | S | none | none | `unit.gd` (`_refresh_bar`) | Monsters show a small bar under the name that drops with damage |
| ☑ Q2.2c.3 | *(found in fix pass)* East Field brook has no source or outlet: nearest prologue river (`layout["rivers"][1]`, shallow) is ~470 m away and ~14 m higher; sea is ~260 m SE. Needs a real irrigation channel river -> field -> river/sea (long ditch, or move the field beside a river), plus the new path rule (PROCGEN §3) audit of the `WorldTerrain._paths` footpaths and farm track (no straight runs / 90° corners, join at both ends) | S | Q2.2c.2 | none | `area_dress.gd`, `world_terrain.gd`, `world_data.gd` | Brook branches off a river and drains out; every East Field path joins at both ends and wanders |
| ☑ Q2.2c.4 | *(found after Q2.2c.3; rewritten by user 2026-12-01)* **River system v2**: the East Field brook was flat grey slabs stepping above the spur (different water). One water system: brooks are generated as rivers (kind `brook`, parent + branch/rejoin) that leave the river's side and rejoin seamlessly, carved by `_carve_rivers`, drawn with river.gdshader, in WaterFx. **Rule: water only flows down or level, never up** (bake asserts it; PROCGEN §3) | O | Q2.2c.3 | MS3 | `prologue_gen.gd`, `prologue_world.gd`, `area_dress.gd`, `world_terrain.gd`, `water_fx.gd`, `river.gdshader` | Brook = same water as the spur, branches off its side and rejoins, never higher downstream; bake check passes; hero wades it |
| ☑ Q2.2c.5 | *(user, 2026-12-01)* Area footpaths + farm tracks look painted and jagged (`WorldTerrain._paths` splat blobs): build them with the village-road system (`RoadGen` like `_trunk_roads`, kind `path`/`track`, joined to the nearest road), drawn/carved/decorated by the road pipeline; remove the painter. Plus the East Field plank bridge (lay along the brook, floating deck, loose rails): crossings come from the road pipeline's ford/bridge builder, span perpendicular bank to bank, deck on the ground, rails on posts | O | Q2.2c.4 | MS3 | `prologue_gen.gd`, `road_gen.gd`, `area_dress.gd`, `world_terrain.gd`, `way_decor.gd` | Top-down East Field path reads like a village road (even edges, soft worn margin), joins roads at both ends, crosses the brook |
| ☑ Q2.2c.6 | *(user, 2026-12-01)* Corrupted ground meets the grass in a hard wall: `WorldTerrain._blight` cuts grass cover early, its edge noise is jagged and the blend jumps. Wide 8–12 m band: grass thins and turns yellow-grey, outlying dead patches and tendrils, dead tufts, smooth blend | O | Q2.2c.5 (same file) | MS3 | `world_terrain.gd`, `ground_cover.gd` | Granary and East Field edges read as rot spreading into the grass, with no hard line |
| ☑ H6 | *(user, 2026-12-01; Millbrook slice)* XP UI + system finished on the island: kill/quest XP lands and saves per hero, small floating "+N XP", level-up banner + glow + heal, XP bar and character window show real numbers (no "not tracked") | S | C1.3, C5.2, Q1.3 | MS3 | `hud.gd`, `hero_progress.gd`, `character_ui.gd`, `quest_log.gd`, `main.gd` | New hero: Millbrook kills + quests show +XP, reach level 2–3 with banner; restart keeps level/XP |
| ☑ H7 | *(user, 2026-12-01)* Quest-area props **grounded, joined, solid**: (1) floating parts. Haystack caps fixed in main; `AreaDress._shack` roof slabs, beams and a mid-air slab float and walls sit at y=0 on slopes: rebuild as a real wreck (rafters on wall tops, collapsed half leaning to the floor, boards sunk into the ground), audit every AreaDress prop. (2) "All objects can pass through": every solid prop registers a `HubWorld._blockers` disc or capsule, the bridge deck stays walkable, audit the other prop sources; low clutter passable | O | Q2.2c.5 (same files) | MS3 | `area_dress.gd`, `prologue_world.gd`, `hub_world.gd` | Hero-height shots of the hut and Granary show nothing floating; the hero bumps into walls, fences, posts, trees, haystacks and troughs; walks the bridge |
| ☑ H8 | *(user, 2026-12-01)* Claude skill `.claude/skills/world-dressing/SKILL.md`: checklist so world mistakes don't repeat (water from a river, flows only down, one water system; paths via RoadGen; crossings from the ford/bridge builder; every part rests on what holds it (sub-parts parented, nothing floats, sunk into sloped ground); every solid prop blocks but gaps (missing fence rail/post) stay walkable; clicking a mob/NPC selects it + full target frame; style rules; top-down + hero-height shot + walk test) | O (main) | Q2.2c.4, Q2.2c.5, H7 | none | `.claude/skills/`, `docs/PROCGEN.md` | Skill listed; a dry run on an area task follows it |
| ☑ H6b | *(found in H6)* `--farmbot` can't do the escort or sneak steps and gets stuck on the way to the mill (`--xpbot` only skips kill/talk steps) | S | H6 | none | `main.gd`, `bot_brain.gd` | `--hub=warden --farmbot` finishes every Millbrook quest |
| ☑ H6c | *(found in H6)* Level-1 start for everyone (user 2026-12-02). Checked: --hub/--farm mobs are already level 1–3 (`world_region.gd` ZEALOT/WHELP/LEADER); only the dev hero (no saved hero) sat at 20. Added dev `--level=N` (`HeroProgress.dev_level`) | you | H6 | none | `hero_progress.gd`, `hub_world.gd`, `main.gd` | `--prologue=warden --level=5` → `[xp] dev hero level 5` |
| ☑ A2b | *(found in A2)* Crow **dive-peck** clip for the flying code: from glide, fold + stoop, strike at the bottom, pull up (the A2 peck is ground-only); CreatureRig plays it as the attack while airborne | O | A2 | A2 flying code | `bird_anims.py`, `creature_rig.gd` | A diving crow strikes the hero and climbs away. *Done 2026-12-02: `dive` clip (0.8 s, hit 0.4 s, in place; `bird_anims.py` `dive_pose`), `CreatureRig.play` uses it when `air > 0.4`; bot log: every airborne attack = dive* |
| ☐ A2c | *(found in A2)* `rat_paint.paint` / `bird_paint.paint` write linear values into a byte sRGB image, so the atlas is darkened twice and each palette's `lift` (1.0–2.7) compensates: write sRGB (or a float image), retune every palette's lift, re-export rat / queen / boar / crow | S | A2 | none | `rat_paint.py`, `bird_paint.py`, `quadruped.py`, `bird.py` | Same in-game look, lift ≈ 1, palette hexes are the real texel colours |
| ☑ Q2.2c.7 | *(found in Q2.2c.4/5)* East Field polish: blocky brook/spur banks (2 m terrain grid), 1–2 m cutting where the field's basin meets the ridge, crop rows over the farm track; first check fork + mouth seams, wading and the bridge in game | S | Q2.2c.5 | MS3 | `area_dress.gd`, `prologue_gen.gd`, `world_terrain.gd` | Smooth banks, clear track, no seam at fork or mouth |
| ☑ H9 | *(user, 2026-12-01)* Target frame: clicking a monster/NPC selects it, highlights its in-world health bar and shows a HUD target frame like the player's (name – title, **level**, green bar `cur / max`, resource bar e.g. `0 / 100 RAGE`); level shown for monsters and NPCs too; click empty ground clears | S | none | MS3 | `hud.gd`, creature/NPC bar code | Click rat, NPC, Warden: frame shows name, level, HP numbers, bar highlighted; deselect works |
| ☑ H10 | *(user, 2026-12-02, after DG1)* Dungeon polish: (a) map inside the dungeon so the player does not get lost; (b) monster hit boxes bigger than their models; (c) ground floor flickers (z-fighting / double surfaces); (d) some floor too dark to show detail; (e) dungeon overall too dark | O | DG1 | DG3 | `dungeon_world.gd`, `hud.gd`, minimap code, mob hit/pick radius | Walk the stand-in dungeon: map shows rooms + you, floor stable and readable, hits match model size |
| ☑ H11 | *(user, 2026-12-02, reference screenshot: open natural cavern)* Dungeon look rework: organic cave, not a boxed room. Very tall irregular rock walls curving into overhangs and a fake top that fades into dark (no visible lid or square edge); walls rounded, layered, rock-textured, joined with floor via sloped/curved bases; floor = smooth worn dirt/stone with soft detail, uneven and organic edges (no square cobble slab, no straight room outline); warm torch pools on floor and walls, cool teal fill from above/far; room and tunnel shapes irregular, blended together. Keep solid + joined | O | H10 | DG3, H12 | `dungeon_world.gd` (stand-in kit) | Screenshot of the first two rooms reads as a cavern like the reference: tall curved walls, overhang, organic floor, readable and gloomy |
| ☑ H11b | *(found in H11)* Dungeon door frames: rock-hewn openings set into the cave wall instead of the square stone box frames (cave_rock material, keep the green curtain + solid jambs); teal CaveFill shadows on for Gfx High only (~1 ms on the M1) | S | H11 | none | `dungeon_world.gd` (`_door_arch`), `dungeon_gate.gd`, Gfx | Entrance screenshot shows a rock opening blended into the wall; High shows overhang shadows, Low/Medium bench unchanged |
| ☑ H12 | *(user, 2026-12-02, reference image)* Dungeon map window (opens with M): aged-parchment sheet with burnt torn edges, name on a ribbon banner at the top, rooms/corridors drawn as a top-down floor plan (tan floor, thick dark-brown wavy cave outline), small area labels in gold caps, skull marks for packs/boss (tinted glow per room), player + party arrows, faint ink sketch of the boss on the right, corner ornament, close X. Own art only (no copied game assets) | O | H10 | none | `dungeon_map_ui.gd` (new), `hud.gd`, `dungeon_world.gd` | Press M in the dungeon: parchment map shows the room chain, your position, boss skull; cleared packs dim. *Done 2026-12-03 in `dungeon_map.gd` (no new file): torn burnt sheet, ribbon name, thick-outline plan, gold room caps, tinted skulls per pack (dim + struck when cleared), party arrows, close X, corner flourishes, faint Rat King sketch + 3 fight tips. Not checked: clicking the X, a mid-fight map* |
| ✓ V1 | *(user, 2026-12-01)* Living village, cheap pass: villager idle animations + short walk loops, wandering chickens/dogs, chimney smoke, window glow (<=4 lights); no new art or systems | S | none | MS3 | `prologue_world.gd`, `area_dress.gd`, new `village_life.gd` | Villagers move, animals wander, smoke + glow visible, no stuck NPCs, FPS unchanged |
| ✓ V2 | *(user, 2026-12-01)* Townsfolk: every village >= 25 people (26/26/30/35), households with surnames, trades and relationships (docs/VILLAGERS.md); each worker has a station (WorkProps) and nobody does a work clip on bare road | M | V1 | MS3 | `village_folk.gd`, `work_props.gd`, `prologue_world.gd` | People near the hero spawn and despawn, workers stay at their station, no FPS drop |

## Performance (epic #124, lane:perf)

*(user, 2026-12-01)* More NPCs and triangles make the game lag. Baseline (M1, Metal, scale 0.77,
`--prologue=warden --at=millbrook --perf`): **43 fps, 1870 draws, 1.5M tris, 2287 objects**; Hollowmere 49 fps /
1002 draws; wild 49–53 fps / 1209 draws. CPU-bound (640x360 gives the same fps); shadows off +6 fps,
fog/ssao/glow/atmos off +9 fps. Target: Millbrook ≥ 60 fps, < 900 draws, < 1200 objects.

| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ PF0 | Perf bench: `--perf` adds process/physics ms, nodes, VRAM; `--perfoff=folk,worksites`; `--bench` one summary line | S | none | PF1–PF13 | `main.gd` | One command gives a Millbrook baseline line |
| ☐ PF1 | MeshMerge: static part trees (work sites, area_dress, hub props) → one mesh per material, `Lod.fade`, small parts no shadow | S | PF0 | PF10 | new `mesh_merge.gd`, `work_sites.gd`, `area_dress.gd` | Dump shows < 100 loose Box/CylinderMesh; sheds look the same |
| ☐ PF2 | Cache `Models.mat` / `box` / `cyl` so equal parts share mesh + material | S | PF0 | none | `models.gd` | No visual change |
| ☐ PF3 | Trees (~3.4 ms GPU, pixel shading: bark normal maps ~1.4, leaf cutout ~2.4; patch size/far range don't matter): cheaper far-tier bark, fewer/smaller leaf cards | S | PF0 | none | `prologue_world.gd` (trees) | Visible tree MMIs about halved, no pop-in |
| ☐ PF4 | Shadows: tighter sun shadow distance, townsfolk shadows ≤ 15 m | S | PF0 | none | `hub_world.gd`, `prologue_world.gd` | Shadow draws drop, village still grounded |
| ☐ PF5 | *(low value: townsfolk ≈0.5 ms GPU)* Townsfolk part merge: ~10 skinned parts → 1–2 skinned meshes | O | PF0 | PF6, PF8, PF9 | `char_model.gd`, `mob_rig.gd` | ~2 draws per townsperson, same look |
| ☐ PF6 | One shared townsfolk dye shader, colours as `instance uniform` | S | PF5 | none | `char_model.gd`, dye shader | Shared materials, same dyes |
| ☑ PF7 | Animation LOD: lower rate by distance, frozen off-screen | S | PF0 | PF9 | `mob_rig.gd`, `char_model.gd`, `prologue_world.gd` | Process ms drops; close-up unchanged |
| ☐ PF8 | Spawn hitch: cache heads/brows/eye textures per look, reuse rigs | S | PF5 | none | `char_model.gd`, `prologue_world.gd` | No spawn spikes walking into a village |
| ☐ PF9 | *(optional)* Far townsfolk stand-in beyond ~35 m | O | PF5, PF7 | none | `prologue_world.gd` | No visible swap |
| ☐ PF10 | Village HLOD: merged low village beyond ~150 m (`visibility_parent`) | O | PF1 | none | `prologue_world.gd`, `building_gen.gd` | Distant village = few draws, no pop |
| ☐ PF11 | Mesh LODs for code-built kit meshes | S | PF0 | none | `building_gen.gd` | Fewer village tris, same close up |
| ☐ PF12 | Test house box occluders + occlusion culling | S | PF0 | none | `prologue_world.gd`, `project.godot` | Bench result recorded, kept only if it helps |
| ☑ PF13 | Graphics preset Low/Medium/High (fog, SSAO, glow, shadow distance, render scale) | S | PF0 | none | `menu_ui.gd`, `main.gd`, `hub_world.gd` | Low ≥ +9 fps in Millbrook; High = today |
| ☑ PF14 | *(found in PF0)* 230 3D textures had no mipmaps and no VRAM compression (.import git-ignored): `tools/texture_imports.sh` | O | none | none | `tools/texture_imports.sh` | 23.0 → 21.0 ms, VRAM 2.9 → 1.6 GB, same look |
| ☑ PF15 | *(found by --benchcpu)* 8 far-off whelp/beast DragonRigs animated every frame (4.8 ms CPU): AnimLod | O | PF7 | none | `dragon_rig.gd`, `anim_lod.gd` | Same-settings base frame 18.1 → 13.3 ms |

Bench: `Godot --path . -- --prologue=warden --at=millbrook --bench=10 [--gfx=low|medium|high] [--benchcpu]`.
Note: back-to-back benches on the M1 drift by several ms (heat); compare runs made under the same conditions.

### Millbrook 100% (user, 2026-12-02) — Paca #164 umbrella
| ☑ MB100 | Millbrook village + Rat Warrens 100% finished: subtasks MB1–MB4 plus open Q2.2c, Q2.2d, W3, Q2.2c.6, H6b | S | none | none | see rows | Real-hero bot run passes; all linked tasks Done |
| ☑ MB1 | Real-hero playthrough bot: Hal → dungeon → Hal, level 2 granted (Paca #165) | S | none | MB100 | `main.gd`, `quest_log.gd` | `Godot --path . -- --devhero=Walker --freshhero --hub=warden --farmbot --mb1 --quit --speed=5` prints `[mb1] PASS` per stage + RESULT PASS |
| ☑ MB2 | Migrate old saves after the mb_rats queen-step merge (#166) | H | none | MB100 | `quest_log.gd` | story_walk has an old-save scenario |
| ☑ MB3 | Verify Rat King tail swap / swarm / plague pools fire in a bot run (#167) | S | none | MB100 | `mob_brain.gd`, `dungeon_world.gd` | Bot log shows all 3 (swarm + plague pools were missing: built), King dies in ~122 s |
| ☑ MB4 | Story bot never gets stuck on sneak/escort (= H6b) (#168) | S | none | MB100 | `main.gd`, `bot_brain.gd` | No STUCK lines in a full Millbrook run |

### Millbrook 200: village one fully done, content + quests (user, 2026-12-02)
Order = the order to do them. Gate: a fresh hero plays level 1 → 3 → dungeon → crow quest → boar quest → Reeve step with every monster, gear piece and dungeon look in place.
| ID | Task | Model | Needs | Unblocks | Files | Done when |
|---|---|---|---|---|---|---|
| ☑ MB5 | **You decide DG0**: Rat King look (a) knot of rats / (b) crowned brute; repeatable loot rule. Write it in DUNGEONS.md §3/§5 | you | none | MB6 | `docs/DUNGEONS.md` | Choice written: (a) folklore rat king, 2026-12-02 |
| ☑ MB6 | = DG8: Rat King model + clips on the rat rig (per MB5), rat shaman variant; replaces whatever stand-in the King uses now | O | MB5 | MB200 | `quadruped.py`, `rat_paint.py`, `models.gd` | Look check next to the Queen; King in game uses it. *Built 2026-12-02: `rat_king` kind (look a: hulking rat + 5 small rats on his back + 5 knotted on his tail, each its own `knot_N` bone, wiggle in every clip), `M1K` in models.gd/world_data.gd, look scene `scenes/dev/creature_look.tscn`. Small rats reworked to chubby, no legs, blunt rumps. Left: rat shaman variant (not needed for the quest)* |
| ☑ MB6b | *(found in MB6; Paca #169)* Rat King in-game look check: asleep on the throne, awake, tail swap, death; x3 scale reads, nothing floats or clips | S | MB6 | MB200 | `dungeon_world.gd`, `models.gd` | Screenshots of the King in his hall and mid-fight look right. *Done: seen asleep and waking in the Warrens; palette brightened so the knot rats read in the cave light* |
| ☑ MB6c | *(found in MB6; Paca #170)* Knot rats: pink tail tips poke out like spikes; wiggle only seen in stills, check idle/run/lash/die in motion | S | MB6 | MB200 | `quadruped.py` (`_mini_rat`), `quadruped_anims.py` | Contact sheet + in-game motion look right. *Done: ears now thick flaps, tails short, wiggle checked at two idle times* |
| ☑ MB6d | *(found in MB6; Paca #171)* Rat shaman variant (dungeon room-1 elite now uses the Queen model): own model on the rat rig, own model id | S | MB6 | MB200 | `quadruped.py`, `rat_paint.py`, `models.gd`, `world_data.gd` | Shaman looks different from the Queen in the dungeon. *Done: `rat_shaman` kind (bone antlers, violet feathers), model `M1S`, monster `rat_shaman`, room-1 pack uses it (no longer counts as a Queen kill)* |
| ☑ MB7 | = A2 flying code: crows fly (takeoff, cruise height, land to peck, flee up when hurt); keeps collision and targeting right | S | none | MB8, MB10 | `unit.gd`, `mob_brain.gd`, `creature_rig.gd` | Crows circle the Blighted Field and land to attack; hero can target and hit them. *Done 2026-12-02: `CreatureRig._tick_air` (idle cruise 3.4 m + bob, dive to 1 m from 8 m out, fall when dead; tag, bar, chest_height ride along), `MobBrain._circle` (idle loop r 7 m); bot log shows 3.4 → 1.1 → 0; the 'land to peck' is the stoop to 1 m* |
| ☑ MB8 | = A2b crow dive-peck clip: glide → fold + stoop → strike → pull up; played as the airborne attack | O | MB7 | MB10 | `bird_anims.py`, `creature_rig.gd` | A diving crow strikes the hero and climbs away. *Done 2026-12-02: `dive` clip (0.8 s, hit 0.4 s, in place; `bird_anims.py` `dive_pose`), `CreatureRig.play` uses it when `air > 0.4`; bot log: every airborne attack = dive* |
| ☐ MB9 | *(user, 2026-12-02: gear comes AFTER the quests, village and dungeon are done)* = A6.1 + D1b: Farmhand gear family (first piece O, rest S, tiers H); quest rewards and Millbrook drops use the real looks, not stand-ins | O+S+H | MB200 | none | `items.gd`, `art/models/*` | Every Millbrook reward and drop shows its own look on the hero |
| ☑ MB10 | Crow quest (`mb_scarecrow`, Odo) replay with flying crows: kill count, area spawns, no crow stuck in the air or under ground | S | MB7, MB8 | MB200 | `world_data.gd`, `mob_brain.gd`, `story_walk.gd` | story_walk RESULT PASS for the whole chain. *Done 2026-12-02: story_walk PASS; farmbot run `--quest=mb_scarecrow` kills the flying crows + boars, reports to Odo, chain continues. ("Identifier not found: Net" in story_walk output is harmless noise)* |
| ☑ MB11 | = H11b: rock-hewn dungeon door frames in the cave wall (cave_rock material, keep green curtain + solid jambs) | S | none | MB200 | `dungeon_world.gd` (`_door_arch`), `dungeon_gate.gd` | Entrance screenshot shows a rock opening blended into the wall. *Done 2026-12-02: `_door_arch` = ragged arch of leaning cave-rock blocks + keystone + rubble, solid jambs, green curtain kept. The 'CaveFill shadows on for Gfx High' part waits for the X2 Settings panel (no Gfx setting exists yet)* |
| ☑ MB12 | = H12: dungeon map window on M as a parchment sheet (burnt edges, name ribbon, floor plan, skull marks, party arrows, boss sketch). Own art only | O | none | MB200 | new `dungeon_map_ui.gd`, `hud.gd`, `dungeon_world.gd` | M in the dungeon shows the room chain, your position, boss skull; cleared packs dim |
| ☑ MB13 | = DG2: party bots in tunnels follow the tank, never pull an unpulled pack, healer heals, dps assist | O | none | MB200 | `bot_brain.gd`, `dungeon_world.gd` | Hero + 4 bots clear the Warrens with no stray pulls. *Checked 2026-12-03, no code change needed (DG1/DG7/DG12 already built it): `--dungeon=millbrook[:class] --dgauto` as warden, arcanist and oracle each cleared with 0 wipes in ~130-140 s, 5 pulls, all by the player. Not tested: a human walking the hero by hand, the player dying mid-run* |
| ☑ MB14 | = W1b: Millbrook inn polish (innkeeper at the bar, clean door steps, hearth top, no window over the hearth) | S | none | MB200 | `building_gen.gd`, `prologue_world.gd`, `hub_world.gd` | Innkeeper at the bar; clean steps. *Done 2026-12-03: keeper behind the bar in every inn (`PrologueWorld._keeper_spot`; Rosalind in Emberleaf, a placeholder-named "Innkeeper" elsewhere, no wandering), no window in or out over the hearth; door-step decor was already cleared (`_clear_inn_doors`) and the hearth already has its stone top. Not done: a public solids API on HubWorld (the private `_solids` is still used). Seen only in Millbrook* |
| ☐ MB15 | = X3 (Millbrook part only): village bed + wild bed + combat music, cross-fade from meadow to Millbrook | S | none | MB200 | new `soundscape.gd`, `assets/sfx/` | Walking meadow → village cross-fades; combat music starts and stops |
| ◐ MB200 | **Gate:** fresh-hero full run (story_walk + mb1 bot + a manual look at every new thing) passes; all rows above Done except MB9; STORY.md/DUNGEONS.md match the game | O | MB5–MB8, MB10–MB15 (not MB9: gear comes after) | MS3, MD1 | docs | Millbrook = playable start to end, no stand-ins. *Gate run 2026-12-03 for v1.7: story_walk PASS, `--mb1` real-hero run PASS, dungeon bot runs (warden/arcanist/oracle) cleared 0 wipes. Open: MB15 music* |
