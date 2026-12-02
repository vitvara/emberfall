# Dungeons: one per village, a dungeon finder, 5-hero parties

User request 2026-12-02. Decisions so far:

- **One dungeon per village.** Millbrook first; then Hollowmere, Emberleaf and Glimmerwood use the same pattern.
- **Party: 1 tank, 1 healer, 3 dps.** Bots fill any empty seat.
- **Entrance:** a cave mouth in the hills near the village with a portal inside it.
- **Layout:** placed by hand from a shared cave kit, so every run of a dungeon has the same layout.
- **Length:** short, about 10 minutes: 3–4 monster packs and 1 boss.
- **Offline first:** the solo finder fills the 4 other seats with bots straight away. The online finder on the realm comes later.
- **Dungeon 1 (Millbrook): defeat the Rat King.**

## 1. The flow

1. The hero walks into the cave mouth and touches the portal. The **Dungeon Finder** window opens.
2. The window shows the dungeon's name, level, the boss, a short story line, and the hero's role, taken from the class.
   - Warden = tank, Oracle = healer, every other class = dps.
3. Press **Find group**.
   - Offline: the finder adds 4 bots right away, choosing classes that fill the missing roles: tank, healer, 3 dps.
   - Online (later): the realm queues players by role and fills the rest with bots after a wait.
4. **Dungeon ready → Enter.** A loading screen, then the party stands at the dungeon entrance.
5. Fight through the packs to the boss.
   - **Wipe:** everyone returns to the entrance, and packs already killed stay dead.
   - **Win:** boss loot and XP, then an exit portal opens. It returns the hero to the cave mouth in the overworld.

The game already has the base for this:
- 5-seat parties (`Net.PARTY_SIZE`)
- bots that fill missing roles (`Net._suggest_class`, `_build_roster`)
- per-party instanced worlds (`RaidWorld`, `server_start_raid`)
- bot AI (`bot_brain.gd`)
- the raid portal, which opens the party window
- the dungeon-boss rank, already in `docs/GEAR_PROGRESSION.md`: HP 5 heroes × 90, drops 2 items, XP ×25

## 2. What is new

| Piece | What |
|---|---|
| `DungeonWorld` | An instanced world built from a dungeon's layout data. It has rooms and tunnels, monster packs, a boss room, an entrance and an exit. Same `net_role` idea as `RaidWorld` (offline / server / client), but it has many fights instead of one arena. |
| Party bots in tunnels | Bots follow the tank through the tunnels on a navmesh. The tank pulls a pack, the healer heals, and the dps attack the tank's target. Bots must never pull a pack nobody has pulled yet. This is the riskiest part: today's bots only fight in an open arena. |
| Cave kit | Low-poly pieces in the gloomy style: tunnel, bend, chamber, ramp, rope bridge, pillars. Light comes from torches, glowing fungus and cracks. Every piece follows the world-dressing rules: solid, no floating parts, joined, no plain circles. |
| Cave mouth + portal | A cave in a hillside outside the village, off the roads, joined to a footpath. The portal glows inside the mouth. |
| Dungeon Finder UI | The window described in the flow above. Small and in the same style as the current UI. |
| Dungeon data | `WorldData.DUNGEONS[village]`: name, level, rooms, packs (monster ids from `MONSTERS`), boss id, loot. |

## 3. Dungeon 1: Millbrook, *the Rat Warrens*

**Story hook:** the Rat Queen in the Granary was only the start. Under Millbrook's old mill, the drains open into a warren dug long before the village was built. The rats are fed by the rot spreading from the king's moonstone carts (the corruption theme). At the bottom waits **the Rat King**.

**Level:** the dungeon is level 3. The finder needs level 3, which a hero reaches through the Millbrook quests. The Rat King is level 4 with the dungeon-boss rank.

**Story gate (DG12):** the Millbrook gate is locked until Hal sends the hero. `WorldData.DUNGEONS` carries `"unlock": {"quest": "mb_rats", "step": 3}`: the gate is open once quest `mb_rats` is finished or at step 3 or later (Hal's "the rats came from below" talk after the Queen). Locked, the panel shows "Hal has not sent you here yet" and disables Find group and Enter (`DungeonPanel.locked`, `QuestLog.dungeon_open`/`gate_open`). The Rat King is quest step 3 (`rat_king`, one kill); the hub is gone while the hero is in the dungeon, so `DungeonWorld._victory` calls `QuestLog.record_saved_kill`, which advances the saved quest state; back at Hal for the reward, then Odo's crow quest. Dev: `--dungeon=`, `--dgenter`, `--dgfind`, `--xpbot` skip the lock (`DungeonPanel.dev_unlock`); `--xpbot` fakes the King kill. Check: `scripts/dev/dg12_check.gd`.

**Rooms (about 10 minutes):**
1. **Drain mouth:** the entrance, a short tunnel and the first pack, 3 giant rats.
2. **Flooded cistern:** a shallow water chamber. The pack has 4 rats and a *rat shaman* (elite; it heals the other rats, so the dps should kill it first).
3. **Bone tunnel:** a narrow passage with 2 small packs that need careful pulls, plus a side niche with a loot sack.
4. **The Rat King's hall:** a big root-hung chamber with a throne of junk and bones.

**The Rat King: look (user chose (a), 2026-12-02):**
- **(a) Folklore rat king:** a huge rat with a mass of smaller rats knotted to its tail and back, squirming. It's strange and creepy, and fits the gloomy style. The extra rats need their own wiggle animation.
- **(b) Crowned brute:** a giant upright rat, larger than the Queen, wearing a crown of scrap iron and a sack-cloth cloak and carrying a rusty cleaver. Cheaper to make; it reuses the rat skeleton plus props.

**The Rat King fight (rule: every dungeon boss has at least 3 mechanics, each asking something different of the party):**
1. **Tail swap (jump check):** the King winds up (1.5 s tell, tail glows and a line shows along the floor) and sweeps his tail low across the whole arena. Everyone must **jump** to clear it. Anyone who does not jump takes 50% of max HP and is knocked down. Needs: jump timing (all roles).
2. **"Rise, my children!"** every 25 s: a rat swarm comes out of the wall holes. The dps switch to the swarm and the healer heals through the bites. Needs: target switching (dps / healer).
3. **Plague pools (below 50% HP):** green puddles of rot appear under heroes. Step out of them. Needs: positioning (all).
4. **Tank cleave (optional 4th):** frontal cone, so the tank turns him away from the party. Needs: tank facing.
- Enrage at 3 minutes: soft, just more damage.

**Loot:** dungeon-boss drop rules, 2 items at item level 7 (mob level 4 + 3). Possibly one named item, the Rat King's crown, as a cosmetic helm.

## 4. Later dungeons

Each later dungeon needs its own boss choice from the user. Rough ideas, tied to each village's monsters:
- **Hollowmere:** the wolf den under the lookout, or the Black Reeve's quarry.
- **Emberleaf:** the Broodmother's nest, a spider cave.
- **Glimmerwood:** a crystal grotto with crystal wraiths.

## 5. Open questions

- ~~The Rat King look~~ decided: (a) folklore rat king (2026-12-02).
- Should a dungeon be repeatable for loot? Suggestion: yes, with the boss loot only once per day.
- Should an online party be able to queue together as a pre-made group (2–5 friends), with the finder filling the rest? Suggestion: yes, when the online finder is built.
