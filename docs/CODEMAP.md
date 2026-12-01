# Code map

**For agents working a task from the Paca board (project EMBE) or `docs/TASKS.md`:** read only the areas your
task lists under **Read**, at the line ranges given. Do not scan the repository. Line numbers are from
2026-12-01; if a range looks off, `grep -n "func <name>"` in that one file instead of reading more.

Godot: `~/Applications/Godot.app/Contents/MacOS/Godot` (alias `Godot` below). Blender: `Blender` on PATH.
Design docs: `docs/GEAR_PROGRESSION.md` (formulas §1–§6, phases §8), `docs/STORY.md`, `docs/TASKS.md`.

---

## [stats] Units, stats, damage: `scripts/core/unit.gd` (908 lines)

| Lines | Symbol | What |
|---|---|---|
| 28–38 | vars | `max_hp_base`, `hp`, `armor`, `attack_power`, `spell_power`, crit |
| 86–118 | `setup_class` | hero from a class: stats, resource, model, nameplate |
| 119–135 | `setup_mob(name, hp, armor, radius, model, plate_h, chest)` | every monster goes through here |
| 136–150 | `_compute_stats` | class stat line → HP (200 + sta×10), AP, SP, crit, dodge, armour, mana |
| 151–167 | `_make_nameplate` | Label3D over the head |
| 246–254 | `total_absorb` | absorb shields |
| 279–327 | `_tick_auras`, `_aura_tick` | auras, absorb amounts (~296) |
| 518–600 | `_apply_effect` | ability effects call `roll` (damage, heal, leap) |
| 601–614 | `roll(base, coef, school, heal)` | **the one choke point**: `base + coef × power`, variance, crit |
| 615–651 | `take_damage` | armour mitigation at ~624: `armor / (armor + 4000)` |

## [data] Numbers: `scripts/data/game_data.gd` (319 lines)

| Lines | Symbol | What |
|---|---|---|
| 28–93 | `CLASSES` | 5 classes: role, resource, `stats` (str/agi/int/sta/spi/crit/haste/armor), auto attack |
| 94–258 | `ABILITIES` | effects with flat `base` + `coef` |
| 259–301 | `AURAS` | |
| 302–319 | `BOSS` | Vyrathax numbers, whelps |

## [items] Items and the bag

| File | Lines | What |
|---|---|---|
| `scripts/data/items.gd` (186) | 11–20 | `RARITY` colours, `SLOT_NAMES` |
| | 21–156 | `ITEMS`: id → name, slot, rarity, tex, mesh, `type` ("Plate", "Cloth", "Leather"), icon |
| | 157–186 | `has`, `get_item`, `slot_of`, `rarity_color`, `textures` |
| `scripts/core/wardrobe.gd` (186) | 11–27 | `SLOTS`, `BAG_SIZE`, `bag`, `worn` (static) |
| | 29–113 | `select`, `ensure_loaded` (reads `user://client.cfg` `[wardrobe:<hero>]`) |
| | 114–186 | `save`, `equip`, `unequip`, `move`, `look` |

## [ui] UI

| File | Lines | What |
|---|---|---|
| `scripts/ui/inventory_ui.gd` (338) | 25–165 | setup, toggle (I), `_build` |
| `scripts/ui/character_ui.gd` (~135) | all | C window: `text_for` (level, XP, stats, armour, gear score, effective level), opened by HUD `_toggle_sheet` |
| | 246–336 | `_refresh`, `_on_click`, `_can_drop`, `_on_drop` |
| `scripts/ui/item_slot.gd` (343) | 25–29 | `set_item` |
| | 76–103 | `_make_custom_tooltip` |
| `scripts/ui/hud.gd` (1158) | 283–307 | `_build_unit_frame` (player frame) |
| | 343–415 | `_build_action_bar` |

## [mobs] Monsters in the open world

| File | Lines | What |
|---|---|---|
| `scripts/world/world_region.gd` (467) | 12–25 | `ZEALOT`, `WHELP`, `LEADER` stat dicts |
| | 106–114 | `on_unit_died` |
| | 189–220 | `_mob`, `_whelp`, `_add_mob` (call `setup_mob`) |
| `scripts/world/place_region.gd` (341) | 10–16 | `beast_slain` signal, `BEAST` stats |
| | 77–87 | `on_unit_died` |
| | ~315–341 | beast spawns (`setup_mob` at 324) |
| `scripts/world/farm_region.gd` (848) | 171–263 | `_spawn_leader`, `_spawn_farmer`, `_spawn_raiders` |
| `scripts/world/hub_world.gd` (2142) | ~1980–1995 | training dummy (`setup_mob` at 1988) |
| | 835–873 | `_tick_dummies` |
| `scripts/visuals/mob_rig.gd` (129) | 26–49 | `build(look, torch, scale, weapon)`: **humanoids only** (CharModel) |
| | 79–129 | `play`, `hit`, `_process` (clips) |
| `scripts/visuals/models.gd` (148) | 125–133 | `make_hero`, `make_dragon` |

## [hero] The player and saving

| File | Lines | What |
|---|---|---|
| `scripts/world/hub_world.gd` | 128–273 | `setup`: prologue world (164), QuestLog (209), player Unit (222) |
| | 583–619 | `set_player_class` |
| `scripts/main.gd` (1809) | 86–102 | `_play_hero` |
| | 139–160 | `_enter_hub` |
| | 410–421 | `_save_offline_pos` (client.cfg pattern) |
| `scripts/visuals/hero_rig.gd` (1759) | 145–263 | `build`, `_build_skinned` |
| | 465–524 | `_sword`, `_greatsword`, `_dagger` (weapons today come with the class) |

## [raid] The raid (must not change until O3)

| File | Lines | What |
|---|---|---|
| `scripts/core/raid_world.gd` (823) | 57–126 | `setup_roster`, `solo_roster` (creates the party Units) |
| | 153–183 | whelps |

## [quests] Quests and the story

| File | Lines | What |
|---|---|---|
| `scripts/world/quest_log.gd` (298) | all | linear `WorldData.STORY` steps: talk / kill / reach, tracker, dialog, `progressed` |
| `scripts/data/world_data.gd` (95) | 24–49 | `PLACES` (old village/jungle) |
| | 59–75 | `STORY` steps |
| `docs/STORY.md` | per village | quests, NPCs, links |

## [prologue] The island

| File | Lines | What |
|---|---|---|
| `scripts/world/prologue_world.gd` (676) | 43–87 | `build` |
| | 151–200 | `_village_job`, `_finish_village` |
| `scripts/world/prologue_data.gd` (200) | 163–193 | `spawn`, `village_at` (village centres from the baked layout) |
| `scripts/procgen/prologue_gen.gd` | 16–22 | village ids, names, legs (don't re-bake) |

## [net] Online (Lane 6 only)

| File | Lines | What |
|---|---|---|
| `scripts/net/accounts.gd` (186) | 53–122 | character records: `chars`, `find_char`, `add_char`, `set_char_pos` |
| `scripts/net/net.gd` (1209) | 390–420 | `_REQUESTS`, `request` (one RPC for client → realm) |

## [art] Art pipeline (Lane 5)

| Path | What |
|---|---|
| `art/models/armor_kit.py`, `boots.py`, `gloves.py`, `belt.py` | armour pieces built by script; copy their structure for new gear |
| `art/models/characters.py` | code-built characters (CharKit) |
| `art/models/wild_props.py` | example of a palette-coloured prop script |
| `art/tex/painter.py` | painting helpers (noise, voronoi, streaks, tufts) |
| `art/tex/outfit_dye.py` | dye palettes → tier variants |
| `assets/models/quaternius/` | CC0 packs (git-ignored): anim, base, outfits, nature, props |
| Style rules | no plain balls/domes, heavy cartoony shapes, palette ≥ 20 colours, ~1.4 px/mm texture density |

Commands:
```
Blender -b --python-exit-code 1 -P art/models/<script>.py
Godot --headless --path . --import
Godot --path . --resolution 1600x900 res://scenes/dev/char_poc.tscn      # look at characters / gear
```

## [new] Files the tasks create

| File | Task |
|---|---|
| `scripts/data/progression.gd` | C0.1 |
| `scripts/dev/progression_check.gd` | C0.2 (run: `Godot --headless --path . --script res://scripts/dev/progression_check.gd`) |
| `scripts/core/loot.gd` | C4.1 (`Loot.roll(level, rank, armor_type, rng, zone)` → `["id@ilvl:rarity"]`; `TIERS` = zone gear tiers) |
| `scripts/dev/loot_pickup_check.gd` | C4.2 (bag pickup: `Wardrobe.take_into_bag`; hub_world `_drop_loot`/`_try_pickup`, F key) |
| `scripts/ui/loot_ui.gd` | C4.2b (loot window: F opens it on a corpse, `LootUI.take_one`; hub_world `loot_take`/`loot_take_all`; pickup check covers take one / claim all / full bag) |
| `scripts/dev/loot_check.gd` | C4.1 (run: `Godot --headless --path . --script res://scripts/dev/loot_check.gd`) |
| `scripts/core/hero_progress.gd` | C1.3 |
| `scenes/dev/balance_sim.tscn` + script | C2.5 |
| `scripts/core/loot.gd` | C4.1 |
| `scripts/ui/character_ui.gd` | C5.1 |
