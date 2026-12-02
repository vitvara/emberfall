# New hero start: level 1, naked, a stick

**Status:** plan only. Nothing here is in code yet.

**Goal:** a new hero begins at **level 1 with no armour**, holding a **beginner weapon** and nothing else. Gear is
earned: first wood, then rusted iron, then the real sets (Emberguard etc., `GEAR_PROGRESSION.md`).

## Today

- `Races.STARTER` dresses every new hero in a full class set (top, legs, boots, gloves, pauldrons, belt, helm).
  Used by `menu_ui` (creation preview), `wardrobe.gd`, `hero_rig.gd`.
- Each class starts with a class weapon (`warden_sword`, `arms_greatsword`, `blademaster_daggers`,
  `oracle_staff`, `arcanist_focus`).
- Slots (`Items.SLOT_NAMES`): head, shoulders, chest, hands, waist, legs, feet, weapon. **No off-hand slot.**
- Shield exists only as a visual on classes (`hero_rig`, `weapon_models`), not as an item.

## The tiers

| Tier | ilvl | Weapons | Off-hand | Armour | Source |
|---|---|---|---|---|---|
| **Beginner** | 1 | wooden stick, wooden staff (mage / oracle), wooden club, wooden dagger | wooden shield (warden / arms) | none (bare body, rags optional) | start |
| **Rusted** | 2-3 | rusted sword, rusted greatsword, rusted dagger | rusted shield | rusted top, legs, boots, gloves, helm (iron, pitted, brown) | first quests, rat/boar drops, farm chest |
| **Real sets** | 4+ | Warden's Longsword etc. | | Emberguard, ranger, arcanist, acolyte | later villages |

Class mapping for the beginner weapon:

| Class | Starts with |
|---|---|
| Warden | wooden stick + wooden shield |
| Arms | wooden club (two-hand) |
| Blademaster | two wooden daggers (sticks) |
| Arcanist | wooden staff (focus) |
| Oracle | wooden staff |

## Work

| # | Task | Kind | Needs |
|---|---|---|---|
| N1 | `Races.STARTER` becomes empty; hero spawns with no armour. Creation preview shows the bare body. Check nothing assumes `starter()` has a chest (`wardrobe`, `hero_rig` fall-backs, skin shader layers, hair under helm) | code | none |
| N2 | New heroes start at level 1 (check XP/level in `Progression`; stats from the level curve, not the L20 reference set) | code | N1 |
| N3 | **Off-hand slot** `offhand` in `Items.SLOT_NAMES`, inventory UI, `wardrobe`/`hero_rig` shows the item's shield mesh; shield mitigation or block stat via `Items.stats_for` | code, UI | none |
| N4 | Beginner weapon items (stick, club, wooden staff, wooden daggers) + icons; each class's start weapon switched to them | data | none |
| N5 | Beginner weapon meshes in `weapon_models.gd` (code-built, wood, a few facets; no plain circles) | art | N4 |
| N6 | Wooden shield mesh (plank round-rect with iron-less rim, strap) | art | N3 |
| N7 | Rusted weapon items + meshes (sword, greatsword, dagger): pitted blade, brown/orange rust, chipped | art, data | N4 |
| N8 | Rusted shield item + mesh | art, data | N3 |
| N9 | Rusted armour set (top, legs, boots, gloves, helm) on the existing armour-kit pipeline with a rusted palette (`armor_kit.py`, `Items.textures`); texture density rule 1.4 px/mm | art, data | N1 |
| N10 | Drops: rusted pieces from the Millbrook questline (rewards, rats, farm chest); real sets move to the later villages. Sets `ilvl` 2-3, rarity common | data | N7-N9 |
| N11 | Balance rough: a bare level-1 hero vs a rat must be a fair fight (no sim sweeps, `balance-rough-only`) | dev | N2, N4 |
| N12 | Existing heroes: leave their gear as is (no wipe) | decision | none |

**Order:** N1, N2, N4 first (a naked hero with a stick works end to end), then N3, N5, N6 (wood tier shield),
then N7-N10 (rusted tier), N11 last. N5-N9 are modelling and can run one at a time on the art lane.

## Questions

1. **Bare body:** truly naked (underwear mesh / shader layer) or plain cloth rags? I suggest simple brown
   under-garments painted on the body texture, as the armour already does.
2. **Existing heroes:** keep their current gear (N12 default) or reset to naked too?
3. **Mage/Oracle weapon:** one "wooden staff" for both, or different (arcanist focus stays a stick-with-stone)?
4. **Shield:** only Warden + a shield, or Oracle and others may also take one in the off-hand?

---

## Levels come from quests, not XP (user decision, 2026-12-02)

No XP bar, no mob XP. The hero levels up **only by finishing set quests**, and each level unlocks more skills.

| Level | Reached by | Where |
|---|---|---|
| 1 | new hero | start |
| 2 | **Rats in the Granary** (`mb_rats`, ends with the Rat King kill) | Millbrook |
| 3 | **The First Seal** (`mb_seal`, the last Millbrook quest) | Millbrook |
| 4+ | one marquee quest per later village (Hollowmere `hm_seal`, ...) | decide later |

Today: `HeroProgress.add_xp` + `Progression.xp_to_next / mob_xp / quest_xp` give XP; all five classes get their whole `abilities` list at once (`GameData.CLASSES`).

| # | Task | Kind | Needs |
|---|---|---|---|
| L1 | Quest reward field `"level_up": true` (or `"level": N`) in `WorldData.QUESTS`; `QuestLog` calls `HeroProgress.set_level` on completion; banner "Level 2!" | code | none |
| L2 | Remove XP gain (mob kills, quest xp); hide the XP bar; `add_xp` stays only as a no-op for old saves | code, UI | L1 |
| L3 | Skill unlock table per class: level 1 = 2 skills, level 2 = +2, level 3 = +2 (class has ~7); action bar shows locked slots greyed with "Level N" | code, UI | L1 |
| L4 | Old heroes: migrate their level (XP level → nearest quest level, or keep all skills) | decision | L1 |
| L5 | Balance: stats per level = the level curve (`Progression`), only 3 levels in the first two villages; dungeon `level_min/max` for Rat King = 2 | data | L1 |
| L6 | Bots / dungeon party: bots take the leader's level; `--level` dev flag still forces a level | code | L1 |

### Status 2026-12-02: village one done (L1, L2, L3 for Millbrook)

- Level 2 = `mb_rats` (after the Rat King), level 3 = `mb_seal`: `reward.level` in `WorldData.QUESTS`, `QuestLog._grant_quest_xp` -> `HubWorld.grant_level` -> `HeroProgress.set_level`.
- XP is off: `grant_xp` is a no-op in `HubWorld` and `DungeonWorld`; the XP bar stays hidden.
- Skills: `GameData.CLASSES[cid]["unlock"]` (level per ability, same order as `abilities`); `Unit.can_use` says "Needs level N"; the action bar shows locked slots dark with "Lv N". Level 1: 2 skills, 2: +2, 3: +2, 4: the last one (village two).
- Not done: L4 old heroes (they keep their level, so all skills), L5 balance, Hollowmere level 4, online (the realm still has its own level).
