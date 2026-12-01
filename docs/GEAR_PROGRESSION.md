# Gear progression and monster power

**Status:** plan only. Nothing here is in code yet. The task list is at the end.

**The goal:** gear power and monster power grow by **the same formula**, so a hero wearing gear from the
current zone always needs about the same time to kill a monster, and survives about as long. Gear from one
village makes the next village doable. Gear from the village after that makes it easy.

**Anchor:** the numbers in `scripts/data/game_data.gd` today (class stats, the dragon raid) become **level
20 with full rare gear**. Every other level is scaled down from there.

---

## Tasks (extracted)

| # | Task | Kind | Depends on |
|---|---|---|---|
| G1 | Add `level` to heroes and monsters; XP and a level curve | code | none |
| G2 | Hero stats = level base + gear (`Progression.hero_stats(class, level, gear)`) | code | G1 |
| G3 | Item stats from the formula: `ilvl`, slot weight, rarity, armour type | code, data | G2 |
| G4 | Monster stats from the formula: level × rank (`Progression.mob(level, rank)`) | code | G1 |
| G5 | Armour mitigation scales with the attacker's level | code | G1 |
| G6 | Loot table: drop ilvl and rarity from the monster's level and rank | code | G3, G4 |
| G7 | Gear score and effective level shown in the character window | UI | G3 |
| G8 | Gear sets per story tier (names, looks, dye palettes) | data, art | G3 |
| G9 | Monster roster per zone (levels, ranks, stats from G4) | data | G4, `docs/STORY.md` |
| M1–M14 | Modelling tasks: monsters and gear | art | see below |
| T1 | A test scene: a hero at level L vs a mob at level L, logs time-to-kill and time-to-die | dev | G2, G4 |

Suggested order: **G1 → G4 → G2 → G5 → T1** (prove the curve), then **G3 → G6 → G7**, then **G8, G9** and
the modelling in parallel.

---

## 1. One growth rate

Everything grows by **g = 1.15 per level** (+15%).

```
P(L) = 1.15 ^ (L - 20)          # power at level L, relative to level 20 (P(20) = 1)
```

| Level | 1 | 3 | 5 | 7 | 9 | 12 | 15 | 17 | 20 |
|---|---|---|---|---|---|---|---|---|---|
| P(L) | 0.070 | 0.093 | 0.123 | 0.163 | 0.215 | 0.327 | 0.497 | 0.658 | 1.000 |

One level gap ≈ 15% stronger or weaker. Two levels (one village) ≈ 32%. Five levels ≈ 2×.

---

## 2. Hero power = level + gear

```
hero_stat(L, gear) = S20 × P(L) × 0.55            # the level part (from the class table)
                   + Σ item stats                  # the gear part, 45% at on-level rare
```

`S20` is the class's current stat line in `GameData.CLASSES`. A hero at level L in a full set of **rare
gear of item level L** has exactly `S20 × P(L)`, the reference hero for that level.

Rarity changes the gear part only:

| Rarity | Multiplier M | Hero power at full set, same ilvl |
|---|---|---|
| common | 0.70 | 0.865 |
| uncommon | 0.85 | 0.93 |
| rare | 1.00 | 1.00 (reference) |
| epic | 1.20 | 1.09 |

So full epic gear ≈ half a level up; full common gear ≈ one level down.

---

## 3. Item formula

```
item_points(ilvl, slot, rarity) = 3.3 × 1.15^ilvl × W[slot] × M[rarity]
item_armor (ilvl, slot, type)   = A[type] × 1.15^ilvl × W[slot]
```

| Slot | head | shoulders | chest | hands | waist | legs | feet | weapon (later) |
|---|---|---|---|---|---|---|---|---|
| W | 0.90 | 0.75 | 1.00 | 0.75 | 0.60 | 0.90 | 0.75 | 1.50 |

| Armour type | A | Classes | Full set at ilvl 20 |
|---|---|---|---|
| Plate | 65 | Warden, Arms Warden | ≈ 6000 armour (today's Warden) |
| Leather | 30 | Blademaster | ≈ 2800 |
| Cloth | 13 | Oracle, Arcanist | ≈ 1200 (today's Oracle) |

**Implementation note:** `Progression.item_stats` is class-relative: `0.45 × class stat × P(ilvl) × W / 5.65 × M`,
so a full on-level rare set at level 20 equals the reference stats exactly. The `3.3` and the armour `A`
constants above are display approximations only. Mob armour is `800 × P(level)`.

**Points** are split into stats by the class's own stat ratio (a plate item gives str/sta, a cloth item
int/sta/spi). One point = one stat point. A rare chest at ilvl 1 has 4 points, at ilvl 9 12 points, at
ilvl 20 54 points.

**Gear score** (G7): the weighted average item level, and the **effective level** that the hero plays at:

```
GS        = Σ (ilvl × W × M) / Σ W
eff_level = L + log(hero_power / P(L)) / log(1.15)
```

---

## 4. Monster formula (derived from the hero)

A monster is built from the **reference hero of its level**, so the two can never drift apart:

```
D(L)   = 350  × P(L)       # reference DPS of a damage hero (level 20: ~350, from the dragon fight)
Hd(L)  = 2800 × P(L)       # reference HP of a damage hero
Ht(L)  = 4700 × P(L)       # reference HP of a tank

mob_hp(L, rank)  = D(L) × TTK[rank]
mob_hit(L, rank) = Hd(L) / TTD[rank] × swing / (1 - 0.40)       # pre-armour, so a leather hero takes the target
boss_hit(L)      = Ht(L) / 20 × swing / (1 - 0.60)              # tank survives ~20 s without heals
```

| Rank | TTK: seconds for one on-level hero to kill it | TTD: seconds a lone damage hero survives | For |
|---|---|---|---|
| normal | 8 | 30 | solo, pulls of 1 to 3 |
| elite | 25 | 12 | solo with care, or 2 heroes |
| mini-boss | 60 | 8 | a party of 3, or a strong solo |
| dungeon boss | 5 heroes × 90 | tank 20 | the 5-hero party |
| raid boss | hand-tuned (the dragon) | | |

Resulting numbers (swing 2 s):

| Level | Mob HP normal | elite | mini-boss | dungeon boss | Hit normal | elite | boss on tank |
|---|---|---|---|---|---|---|---|
| 1 | 200 | 615 | 1 480 | 11 100 | 22 | 55 | 83 |
| 3 | 260 | 815 | 1 950 | 14 600 | 29 | 72 | 109 |
| 5 | 345 | 1 075 | 2 580 | 19 400 | 38 | 96 | 145 |
| 7 | 455 | 1 420 | 3 410 | 25 600 | 51 | 126 | 191 |
| 9 | 600 | 1 880 | 4 510 | 33 900 | 67 | 167 | 253 |
| 12 | 915 | 2 860 | 6 870 | 51 500 | 102 | 254 | 384 |
| 15 | 1 390 | 4 350 | 10 440 | 78 300 | 155 | 387 | 584 |
| 17 | 1 840 | 5 750 | 13 810 | 103 600 | 205 | 511 | 773 |
| 20 | 2 800 | 8 750 | 21 000 | 157 500 | 311 | 778 | 1 175 |

**Why it works:** `mob_hp ∝ P(L)` and `hero DPS ∝ P(L)`, so on-level TTK is always 8 s. Over-levelled by
2 → the mob dies in 6 s and hits 25% softer. Under-levelled by 2 → 10.6 s and 32% harder.

### Armour across levels (G5)

Today: `damage × (1 - armor / (armor + 4000))`. The 4000 is right only at level 20. Make it follow the
attacker:

```
K(L_attacker) = 4000 × P(L_attacker)
mitigation    = armor / (armor + K)
```

Then on-level plate always blocks ~60%, leather ~41%, cloth ~23%, at any level.

### Loot (G6)

```
drop_ilvl = mob_level + {normal: 0, elite: +1, mini-boss: +2, dungeon boss: +3}
```

| Rank | common | uncommon | rare | epic | Drop chance |
|---|---|---|---|---|---|
| normal | 70% | 25% | 5% | 0 | 10% |
| elite | 0 | 60% | 38% | 2% | 40% |
| mini-boss | 0 | 0 | 85% | 15% | 100% |
| dungeon boss | 0 | 0 | 75% | 25% | 100%, 2 items |
| raid boss | 0 | 0 | 0 | 100% | 100%, 3 items |

Quest rewards: ilvl = the zone's top level, uncommon (village quests) or rare (the last quest of a village).

---

## 5. Levels by story zone

About 2 levels per village (about 20 minutes each, see `docs/STORY.md`).

| Zone | Levels | Gear tier (set) | Rarity | Mesh family |
|---|---|---|---|---|
| Millbrook | 1–3 | **Farmhand** | common / uncommon | cloth + leather basics |
| Hollowmere | 3–5 | **Shepherd's Wool** (Lissa's cloak) | uncommon | cloth, leather |
| Emberleaf | 5–7 | **Orchard Hand** | uncommon / rare | leather |
| Glimmerwood | 7–9 | **Moonward** | rare | cloth with moonstone trim |
| Act 1: Causeway | 10–13 | **Black Reeve** (taken from the enemy) | rare | plate, leather |
| Act 1: Ashenhold Keep | 13–15 | **Crownbreaker** | rare / epic | plate, all types |
| Act 2: the coast | 15–17 | **Tidesteel** (exists: teal warrior boots and gloves) | rare | plate |
| Act 2: Drakmar crossing | 17–19 | **Hearthmother's** (orc-made) | rare / epic | leather, cloth |
| Dragon raid | 20 | **Emberguard** (exists: epic) | epic | plate |

Existing items fit into the table: Acolyte (common), Woodsman (uncommon), Arcanist (rare), Tidesteel
(rare), Emberguard (epic). Their stats come from the formula once they get an `ilvl`.

**Art budget:** a new **mesh family** only where the look must change. Tiers inside a family are a **dye
palette + trim** swap (`art/tex/outfit_dye.py`), not a new model.

---

## 6. Monster roster (G9)

| Zone | Monster | Lvl | Rank | Model needed |
|---|---|---|---|---|
| Millbrook | Giant rat | 1–2 | normal | **M1 rat** |
| Millbrook | Rat Queen | 3 | elite | M1 (scaled, crown of straw) |
| Millbrook | Crow | 1–2 | normal | **M2 crow** (flying) |
| Millbrook | Wild boar | 2–3 | normal | **M3 boar** |
| Hollowmere | Grey wolf | 3–5 | normal | **M4 wolf** |
| Hollowmere | Old Greymuzzle | 5 | mini-boss | M4 (bigger, scarred) |
| Hollowmere | Black Reeve guard | 4–5 | normal | humanoid + **M10 Black Reeve kit** |
| Hollowmere | Sergeant Garrick Slade | 5 | elite | humanoid + M10 |
| Emberleaf | Forest spider | 5–7 | normal | **M5 spider** |
| Emberleaf | Broodmother | 7 | elite | M5 (bigger) |
| Emberleaf | Pumpkin boar | 6 | elite | M3 (orange) |
| Emberleaf | Black Reeve raider | 6–7 | normal | humanoid + M10 |
| Glimmerwood | Wild wisp | 7–8 | normal | **M6 wisp** (VFX + crystal core, no ball) |
| Glimmerwood | Crystal wraith | 8–9 | normal / elite | **M7 crystal wraith** |
| Act 1 | King's soldier, crossbowman | 10–14 | normal | humanoid + M10 |
| Act 1 | Overseer Crane | 13 | mini-boss | humanoid + M10 |
| Act 1 | King Malrec the Ruthless | 15 | dungeon boss | **M11 Malrec** (black iron plate, crown) |
| Act 2 | Shore crab | 15–16 | normal | **M8 crab** |
| Act 2 | Branded orc | 15–18 | normal | Orc (Quaternius) + **M12 branded rags** |
| Act 2 | Gorged orc | 16–19 | elite | Orc scaled ×1.6 + **M13 Gorged spiked plate** |
| Act 2 | Ruuk the Collector | 18 | dungeon boss | M13 + **M14 Ruuk extras** |
| Raid | Vyrathax | 20 | raid boss | exists |

---

## 7. Modelling tasks

Rule for every model: low-poly faceted, painted textures from a palette of 20+ colours, **no plain balls or
domes**, cartoony and heavy shapes (see the art notes). Check the CC0 Quaternius packs first; build in a
Blender script (`art/models/<name>.py`) when nothing fits.

| # | Model | Rig / animations | Notes |
|---|---|---|---|
| M1 | Giant rat | quadruped: idle, run, bite, die | big head, long tail, mangy patches |
| M2 | Crow | bird: fly, glide, peck, die | ragged wing silhouettes |
| M3 | Boar | quadruped: idle, charge, gore, die | tusks, bristle ridge; orange variant |
| M4 | Wolf | quadruped: idle, run, bite, howl, die | grey coat; scarred big variant |
| M5 | Forest spider | 8-leg: idle, skitter, bite, die | autumn colours, hair tufts |
| M6 | Wisp | no rig: floating crystal core + VFX trail | faceted shard, not a sphere |
| M7 | Crystal wraith | humanoid-ish floating: idle, slash, die | moonstone shards, glowing seams |
| M8 | Shore crab | 6-leg: idle, sidestep, pinch, die | barnacled shell |
| M9 | Weapons per tier | none | sword, greatsword, staff, daggers × tiers (dye swaps) |
| M10 | Black Reeve kit | armour pieces on the hero body | black tabard, iron crown emblem, kettle helm |
| M11 | King Malrec | humanoid + boss scale | black iron plate, iron crown, cloak |
| M12 | Branded orc rags | outfit on the Orc body | chains, glowing brand rune on the chest |
| M13 | Gorged orc plate | outfit on the scaled Orc body | spiked plate, red glowing veins (emission) |
| M14 | Ruuk the Collector | extras on M13 | trophy chains, collector's hook |
| M15 | Gear mesh families | as the armour kit | per §5: Farmhand, Shepherd, Orchard Hand, Moonward, Black Reeve, Crownbreaker, Hearthmother |

Priority: **M4 wolf, M1 rat, M3 boar** first (shared quadruped rig), then **M10** (most enemies in Act 1
are humans), then M5, M7, M6, then the Act 2 set.

---

## 8. Implementation phases

### What the code does today (the starting point)

- `Unit._compute_stats()` turns the class's fixed stat line (`GameData.CLASSES[cid].stats`) into HP, attack
  power, spell power, crit, armour. There are no levels.
- Every hit and heal goes through **one function**, `Unit.roll(base, coef, school)`: `base + coef × power`.
  The `base` values are flat level-20 numbers (an auto attack is `60 + 0.4 × AP`).
- Armour: `take_damage` applies `1 - armor / (armor + 4000)`.
- Monsters get a hard-coded HP and armour from each region (`PlaceRegion.BEAST`, `WorldRegion` whelps,
  `FarmRegion`, the training dummy) through `Unit.setup_mob(name, hp, armor, ...)`.
- Items (`scripts/data/items.gd`) have a slot, rarity and look but **no stats**. The bag and what the
  hero wears (`Wardrobe`) are saved on this computer (`user://client.cfg`), not on the realm.
- The open world runs **on the client**; only the party and raid run on the realm. The raid uses the
  class stat lines as they are.
- Quests: `QuestLog` plays `WorldData.STORY` as a straight line of talk / kill / reach steps.

**Rule for every phase:** the dragon raid must play exactly as today. A level-20 hero in reference gear
has exactly today's stats, and the raid keeps using that reference hero until Phase 7.

---

### Phase 0: the formula module (no gameplay change)

**Goal:** one place for every number in this doc.

- New `scripts/data/progression.gd` (`class_name Progression`), pure static functions:
  `P(level)`, `hero_stats(cid, level, worn)`, `reference_stats(cid, level)`, `item_stats(item)`,
  `mob(level, rank, archetype)`, `mitigation(armor, attacker_level)`, `xp_to_next(level)`,
  `mob_xp(level, rank)`, `drop_ilvl(level, rank)`, `gear_score(worn)`, `effective_level(...)`.
- All constants at the top (g, the 55/45 split, W, M, A, TTK, TTD, D20, Hd20, Ht20).
- A headless check script `scripts/dev/progression_check.gd` prints the tables from §1–§4 and asserts
  `reference_stats(cid, 20) == GameData.CLASSES[cid].stats` for every class.

**Done when:** the printed tables match this doc and the level-20 check passes. Size: small.

---

### Phase 1: hero levels and XP

**Goal:** heroes have a level; everything about them scales with it.

- `Unit.level` (default 20, so nothing that doesn't set it changes).
- `_compute_stats()` uses `Progression.hero_stats(cid, level, worn)` instead of the raw class line.
- **Scale the flat numbers:** in `Unit.roll()`, `base × P(level)` (the one choke point for every damage
  and heal). Absorb shields and other flat amounts in `_apply` the same way. Resource flow scales too
  (C2.5b): mana cost × `P(caster level)` (`Unit.ability_cost`; the pool already scales via INT), rage
  gained from damage taken/dealt ÷ `P(level)` of the unit gaining it. Energy (fixed 100 pool, 10/s
  regen, flat costs) is unchanged: its flow is time-based, and per-cast damage already scales. P(20) = 1.
- Save the level and XP per hero next to the wardrobe in `client.cfg` (`[hero:<name>] level, xp`).
- XP:

  ```
  xp_to_next(L) = round(400 × 1.12^(L-1))
  mob_xp(L, rank) = xp_to_next(L) / 30 × {normal 1, elite 3, mini-boss 8, dungeon boss 25}
  quest_xp(L)     = xp_to_next(L) × 0.25          # each main quest
  ```

  A village (5 quests ≈ 1.25 levels, about 25 normal kills ≈ 0.8 levels) gives about **2 levels**, as §5
  plans.
- Level up: full heal, a banner and a sound, stats recomputed.
- The raid: party members join at level 20 with reference stats (unchanged).

**Done when:** a level-1 hero has `P(1)` of today's stats, a level-20 hero has today's exact stats, and the
raid is unchanged. Size: medium.

---

### Phase 2: monster levels, ranks and the balance test

**Goal:** every monster's numbers come from `Progression.mob(level, rank, archetype)`.

- `setup_mob` takes `level` and `rank` and looks up HP, hit and swing. The hard-coded tables in the regions
  (`BEAST`, the farm, the whelps in the open world) become `{"level", "rank", "archetype"}`.
- **Archetypes** move power around without changing it (`hp × damage` stays 1; a swarm monster is half
  that, but they always come in pairs or more):

  | Archetype | HP | Damage | Swing | Example |
  |---|---|---|---|---|
  | balanced | 1.0 | 1.0 | 2.0 s | wolf, soldier |
  | swarm | 0.7 | 0.7 | 1.4 s | rat, spider (in packs) |
  | brute | 1.5 | 0.67 | 3.0 s | boar charge, Gorged orc |
  | caster | 0.8 | 1.25 | 2.5 s, ranged | wisp, crossbowman |

- Armour (G5): `take_damage` uses `Progression.mitigation(armor, source.level)`.
- Nameplates show the level, coloured by the gap to the player: grey (−5 or lower), green (−3), yellow
  (±2), orange (+3), red (+5 or higher).
- **T1, the balance test:** `scenes/dev/balance_sim.tscn`, headless. It spawns one hero of each class at
  level L in reference gear against each rank at level L, L+2, L−2, lets the existing bot AI fight, and
  writes `art/out/balance.csv` (TTK, TTD). Targets: TTK and TTD within ±20% of §4.
  **Calibrate D20 here** (the 350 DPS is an estimate).

**Done when:** the CSV is within the targets for every class at levels 1, 5, 10, 15, 20. Size: medium.

---

### Phase 3: item stats

**Goal:** items give stats from the formula, and wearing them changes the hero.

- Item templates (`Items.ITEMS`) get `armor_type` (plate, leather, cloth: today's `"type"` text) and a
  default `ilvl`. Stats are **computed, not stored**, so changing the formula retunes every item.
- **Item instances:** a dropped item has its own ilvl and rarity. The bag keeps a string per slot,
  `"<id>@<ilvl>:<rarity>"` (e.g. `"ranger_top@4:uncommon"`). A plain `"ranger_top"` (old saves) reads as the
  template's defaults, so old bags keep working.
- Who can wear what: plate classes wear plate, leather and cloth; the Blademaster leather and cloth; the
  cloth classes cloth only. Items the hero can't wear are greyed out.
- `Wardrobe.equip/unequip` → the player's Unit recomputes its stats (`Unit.refresh_gear()`).
- Tooltips: ilvl, armour, stats, and a green/red comparison against what is worn.
- Give the existing items their tier ilvl (Acolyte 2, Woodsman 5, Arcanist 9, Tidesteel 16, Emberguard 20).

**Done when:** putting on the Emberguard set raises the hero's armour and stats by the formula, and taking
it off lowers them. Size: medium.

---

### Phase 4: loot

**Goal:** monsters drop gear of their power.

- On death, roll the drop chance and rarity from §4 Loot. ilvl = `drop_ilvl(level, rank)`.
- The item pool comes from the zone's gear tier (§5). Pieces of the player's armour type are weighted 3:1
  so most drops are wearable.
- A small loot sparkle on the corpse; walk over it or press F to pick it up into the bag. Bag full: the
  item stays on the corpse until it disappears.
- Quest rewards use the same item instances (quest-reward ilvl and rarity from §4).

**Done when:** killing a level-5 elite drops a level-6 uncommon or rare piece of the right tier. Size:
medium.

---

### Phase 5: character window and gear score

- A character panel (next to the bag, key C): level, XP bar, every stat, armour with the % it blocks
  against an on-level monster, gear score and **effective level**.
- An XP bar under the action bar.

**Done when:** the numbers on the panel match `Progression` for the worn set. Size: small.

---

### Phase 6: content (needs the art and the story quests)

- **G8 gear sets:** the item entries for each tier in §5 (names, ilvl, armour type, dye palette). Tiers
  inside a mesh family are dye swaps (`art/tex/outfit_dye.py`).
- **G9 monster roster:** the spawns per village from §6 with their level, rank and archetype. Monsters
  without a model yet use a stand-in (a Quaternius body or the procedural fallback), so this can start
  before the art is done.
- **Story quest track (separate):** the Prologue in `docs/STORY.md` needs `QuestLog` to handle five
  quests per village with talk / kill / collect / escort / sneak steps. Quest XP and item rewards come from
  Phases 1 and 4.

**Done when:** Millbrook plays from level 1 to 3 with its monsters, its quests and Farmhand drops. Then
the next village. Size: large, ongoing.

---

### Phase 7: online (later)

- Store level, XP and the bag on the realm (the character record in `accounts.json`), not in
  `client.cfg`, and sync what each hero wears, so others see it.
- The realm grants XP and loot (so a client can't edit its own gear).
- The raid uses each hero's real stats instead of the reference hero, with a minimum level of 18.

Size: large.

---

### Art track (parallel to Phases 2–6)

| Step | Models | Needed by |
|---|---|---|
| A1 | Quadruped rig + **wolf, rat, boar** (M4, M1, M3) | Millbrook, Hollowmere |
| A2 | **Black Reeve kit** (M10) | Hollowmere, Emberleaf, Act 1 |
| A3 | **Spider, crystal wraith, wisp** (M5, M7, M6), crow (M2) | Emberleaf, Glimmerwood |
| A4 | Gear families: Farmhand, Shepherd, Orchard Hand, Moonward (M15) | Phase 6 Prologue sets |
| A5 | Malrec (M11), Crownbreaker, weapons per tier (M9) | Act 1 |
| A6 | Crab, Branded orc, Gorged orc, Ruuk (M8, M12–M14), Hearthmother gear | Act 2 |

### Order and dependencies

```
P0 formulas ─► P1 hero levels ─► P2 monsters + balance test ─► P3 item stats ─► P4 loot ─► P5 UI
                                        │                                             │
                                        └──────────► P6 content ◄─────────────────────┘
                                                      ▲        ▲
                                    art A1–A6 ────────┘        └──── story quest track
P7 online: after P6 works offline
```

Phases 0 to 2 are the core and prove the curve; after them the numbers are fixed and the content can be
built on them.
