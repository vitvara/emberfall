# Handoff: 2026-12-01 evening (Millbrook slice fixes + crow)

Board: Paca EMBE (http://localhost) + `docs/TASKS.md`. Branch `progression`. Last commit 78309f4.

## Running when this was written (background agents, both Opus)

| Agent | Task | State | Files it owns |
|---|---|---|---|
| crow | **A2** crow model: `crow_body.py` + bird rig `bird.py` + clips (fly, glide, peck, die, idle) → `assets/models/quaternius/monsters/crow/crow.glb`, `M2` in `Models.make_monster` | resumed after a rate limit; untracked `art/models/bird.py`, `crow_body.py` | `art/models/*`, `scripts/visuals/models.gd`, `creature_rig.gd` |
| river | **Q2.2c.4** river system v2, then **Q2.2c.5** footpaths + bridge via RoadGen (separate commits) | mid-work, prologue rebaked (`assets/world/prologue/*.res` modified) | `prologue_gen.gd`, `prologue_world.gd`, `prologue_data.gd`, `bake_prologue.gd`, `area_dress.gd`, `world_terrain.gd`, `river.gdshader`, `PROCGEN.md` |

The agents commit only their own files. If a session ends before they finish, the uncommitted work stays in the
tree: check `git status`, finish or rerun from the task brief on the board.

**Main session uncommitted:** `docs/TASKS.md` (new rows) and the haystack cap fix in `area_dress.gd:622` (cap
is a child of the body and sits on its top). The river agent's commit will pick up both. If it doesn't, commit them
yourself.

## Queue (order matters: same files)

1. **Q2.2c.4** river v2 (◐, river agent): brooks are branches of real rivers, leave the river's side, same
   river.gdshader, carved by `_carve_rivers`. **Rule: water only flows down or stays level** (bake check).
2. **Q2.2c.5** (river agent next): footpaths and farm tracks through RoadGen like `_trunk_roads`; remove the
   `WorldTerrain._paths` painter; the East Field bridge comes from the `_fords` ford/bridge builder
   (across the water, bank to bank, grounded).
3. **H7** (Opus, Blocked by Q2.2c.5): props grounded, joined and solid. Rebuild the `AreaDress._shack` wreck
   (roof floats, beams stick out, a slab in mid-air, walls at y=0 on slopes); every solid prop gets a
   `HubWorld._blockers` disc or capsule; audit the other prop sources.
4. **Q2.2c.6** (Opus, Blocked by Q2.2c.5): corrupted ground blends into the grass (`_blight` cuts grass cover
   at a 0.1–0.5 hard edge; wide band, yellowed thinning grass, outlying patches).
5. **H8** (main session, after Q2.2c.4/5, H7): write skill `.claude/skills/world-dressing/SKILL.md`, a checklist
   so these mistakes don't come back (water, paths, crossings, nothing floats, every solid prop blocks, style, verify
   with a top-down + hero-height shot + walk test).
6. **H6** (Sonnet, Todo): XP UI + system on the island (+N XP floaters, level-up banner/glow, real numbers in C).
7. **A2** second half (Sonnet): crow flying AI (circle, dive, peck, climb; on the ground when idle) in the East Field.

## Why tokens drained fast this session

- **Two Opus agents at once** on the heaviest kind of work (Blender modelling plus a world rebake with screenshot
  loops). Each re-reads big files and images on every turn; this is most of the spend.
- **The main session is Opus too**, with a long context: 6 user screenshots plus Paca tool output (every
  create/update echoes the full task back).
- **Mid-run messages to agents** ("also do the bridge", "also paths") grow their context and keep them running
  longer.
- The rate limit hit mid-run, so part of the crow work was paid twice when it resumed.

**Next time:**
- One Opus agent at a time.
- Main session on Sonnet (`/model sonnet`).
- `/clear` after each batch.
- Batch screenshot feedback into one message, then one agent run.
- Give agents a hard cap ("≤3 screenshot reads, ≤2 rebakes").
- Queue new requests on the board instead of sending them to a running agent.

## Start the next session with

```
/clear
read reports/handoff_2026-12-01_evening.md, check git status + agents, continue the queue
```
