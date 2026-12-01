# Handoff: pauldrons (shoulders slot), 2026-11-30

User wants terse replies ("caveman ultra"). Nothing committed (branch `environment-art`).

## State
Working, in game, all 4 bodies (human/elf × male/female). User's last verdict: side view good; then asked
more shoulder cover + thicker plates → done, not yet reviewed by user.

User feedback history (do not regress):
1. Smooth dome = "look like a bowl" → layered framed plates.
2. "narrow, converging in bottom; no layer and depth" → shield taper, back plate, keel, crest fan.
3. "side is good, want more to cover the shoulder" + "adjust ratio and thickness" → lower, full wrap, thick.
Refs: layered gold-framed pauldron with boss + stacked lames; skull pauldron (shield outline); WoW plate.

## Files
- `art/models/pauldrons.py` (new): plates from formulas: `back` (stepped under cap), `cap` (keel, tapered
  foot, pointed corners), `lame0/1`, `crest`/`crest1` (neck fan, clavicle 0.6/spine_03 0.4), `Boss`
  (4 spikes). Each plate = thick shell + raised frame + rounded wall + lining. Same verts/UVs every body.
  Key knobs at top: GAP, R0/RY/PHI, TH_HI/TH_LO, TAPER, KEEL, BACK, LAMES, CRESTS, THICK, FRAME_E/R.
  `place()` pushes pad off body along contact normal (up/out only). Painter `paint_warrior` (Tidesteel:
  teal panels, copper frames+rivets, pale-blue waves, boss spiral).
- `scripts/visuals/pad_hinge.gd` (new): `PadHinge` SkeletonModifier3D; adds `pauldron_l/r` bones at
  runtime, `fit_rest` from skin bind; swings pad 0.2→0.45 of arm swing from idle + lift.
- `char_model.gd`: bones+hinge in `_build_dressed`; `set_outfit` loops feet/hands/shoulders; hide mask
  only for HIDE_SLOTS (feet, hands).
- `hero_rig.gd`: moves `cm.pad_hinge` after HeroIK.
- `wardrobe.gd` (look/dressed), `inventory_ui.gd` (Wearing list), `items.gd` (`warrior_pauldrons`),
  `item_slot.gd` (icon shape "pauldrons").
- `scripts/visuals/dev/piece_sheet.gd`: `--shoulders=`, `--view=shoulders` (idle/jog + 8 clips posed at
  highest-arm frame).
- Assets: `assets/chars/pauldrons/pauldrons_<body>.glb`, `warrior_{basecolor,normal,orm}.png` (+.import
  patched: compress/mode=2, mipmaps on, normal_map=1 on normal).

## Commands
```
blender -b --python art/models/pauldrons.py -- [bodies=male] [out=<preview dir>]     # ~25 s, all bodies
~/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --import
~/Applications/Godot.app/Contents/MacOS/Godot --path . --always-on-top --position 0,0 --resolution 360x360 \
  --script res://scripts/visuals/dev/piece_sheet.gd -- --out=<png> --cell=360 \
  --shoulders=warrior_pauldrons --hands=warrior_gloves --view=shoulders --zoom=1.25
# in game: -- --prologue=warden --race=human --wear=warrior_pauldrons --inventory --screenshot=<png>
```
Sheet is 4320 px wide: crop halves with `sips -c 1440 2160 --cropOffset 0 {0|2160}`.

## Gotchas
- Godot window must stay on top (macOS stops drawing occluded window → sheet hangs).
- New PNG imports default to lossless/no mipmaps: patch .import as above, reimport.
- Measure arm raise vs torso up, not world up (clips lean).
- Blender previews show elf horns; game removes them.

## Open
- Wait user review of latest (more cover + thicker).
- Texture 1.1 px/mm at 1024: maybe res=2048 if blurry.
- Only warrior texture: emberguard/arcanist/ranger/acolyte painters + `Races.STARTER` 5th entry.
- Back-plate ends stick out a bit front/back mid-height (user hasn't commented).
- No head keep-out clamp in PadHinge (none needed in sheet so far).
- Commit when user OKs.
