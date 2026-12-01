# Hero appearance

A hero's look beyond race and body is chosen in the creation screen's **Appearance** tab and kept on the hero
record: hair style, hair colour, beard, eye colour, skin tone, skin details and build (slim to heavy).

| Piece | Where |
|---|---|
| Lists, defaults, compact code | `scripts/data/appearance.gd` (`Appearance`) |
| Record / roster | `look` on the hero record = `Appearance.encode` (`"h.c.b.e.s.d.w"`); roster `race:Sex:<code>` (`Races`) |
| Applying it | `CharModel._build_dressed` (hair packs, tints, eyes, skin tone, detail, weight) |
| Textures made from the body's own | `scripts/visuals/appearance_tex.gd` (iris recolour, greyed elf hair, skin reference colour) |
| Skin tone + detail | `shaders/outfit_layers.gdshader` (`tone_on`, `skin_tone`, `skin_ref`, `detail_tex`) under every outfit layer |
| Skin details art | `art/tex/skin_details.py` → `assets/chars/skin/<detail>_<body>.png` |
| Build (weight) | `scripts/visuals/body_shape.gd` (`BodyShape`) |
| Review | `scripts/visuals/dev/look_sheet.gd` |

## Build: one fat field, everything follows the skin

`BodyShape` gives every skinned mesh two blend shapes, `Heavy` and `Slim`.

- **The body** is moved by a field around the skeleton (rest pose, metres): belly, love handles, hips and seat,
  thighs, calves, upper arms (most underneath), forearms, a thick neck, full cheeks and jowls, and a round
  wattle. The wattle is an ellipsoid pouch under the chin, measured from each body's own chin and throat, so the
  chin's tip never moves forward.
- **Everything worn** (hair, beard, brows, eyes, boots, gloves, belt, pauldrons, helmet, hood) copies the skin
  under it. Vertices touching the skin (roots) take the skin's move. The rest takes a smooth blend of their
  roots' moves, so a beard or a boot's cuff keeps its shape. Nothing is allowed to sink into the skin.
- Worn meshes' moves are **baked** into `assets/chars/shape/*.bin` (shipped: `include_filter` in
  `export_presets.cfg`). Meshes not in the bake are worked out once and cached in `user://shape/`.

**Rebake** whenever a piece mesh, a hair or the field changes. Raise `BodyShape.FIELD_VERSION` when the field
changes, so old files are ignored:

    Godot --headless --path . --script res://scripts/visuals/dev/bake_shapes.gd

## Skin tone

The skin texel is recoloured by `tone / skin_ref` (in linear light), only where the texel is light and warm,
so underwear and lips mostly stay. Tones are in the texture's own terms: the default (Light for humans, Fair
for elves) is the body as made.

## Skin details

Painted on each body's UVs from every texel's 3D point (so marks are round and lines cross UV seams):

    blender -b --python art/tex/skin_details.py -- [details=freckles,weathered,scars,woad,tattoo] [bodies=male,...]

The PNG's rgb is a colour multiplier / 2 (0.5 = no change) and a is how much.

## Review

    Godot --path . --resolution 300x300 --script res://scripts/visuals/dev/look_sheet.gd -- --out=x.png \
      --looks="weight=-1|weight=0|weight=1,hair=2,hair_color=4" [--rows=0,1,2,3] [--ty=1.6 --zoom=0.14]

Dev runs: `--menu=create --apptab --look=<code>` and `--prologue=<class> --race=human --look=<code>`.

## NPCs in the downloaded outfits (dyed)

NPCs wear the prebuilt outfits from Quaternius "Modular Character Outfits - Fantasy" (CC0): Ranger and Peasant,
man and woman, with an optional hood and pauldron. The head is the hero head, so NPCs get every Appearance
option (hair, eyes, skin, details, build).

| Piece | Where |
|---|---|
| Build one | `CharModel.create_outfit(spec)`, or `MobRig.build({"kind": "outfit", ...})` |
| Roles, dye colours, random NPCs | `scripts/data/outfit_dye.gd` (`OutfitDye.ROLES`, `COLORS`, `npc(role, seed)`) |
| Dye shader | `shaders/outfit_dye.gdshader` |
| Regions + position maps | `art/tex/outfit_dye.py` -> `assets/chars/outfit/` (`<outfit>.json` names the regions) |

- **Regions.** Each outfit atlas is split into material regions by clustering every texel's colour in both of
  the pack's colourings plus its metalness. Ranger: leather, vest (with the hood), clothes, straps, skirt,
  trim, metal, studs. Peasant: breeches (two clusters, one name), shirt, jerkin, belt, metal. Rename or merge
  them in the json's `names`.
- **Dye.** A region's colour is replaced and its painted light and dark are kept. `dye_gain` maps the readable
  dye colours down to the pack's dark albedos.
- **Patterns.** stripes, pinstripe, checks, plaid, quilt and dots, laid out as a 3D lattice on the rest-pose
  body (`<outfit>_<sex>_pos.exr`). They stay even on chest, sleeves and legs, cross UV seams, and move with the
  cloth.
- **Wear.** Fades the colours and adds dirt rising from the hems.

A dye looks like this:

    {"tex": 0|1, "wear": 0.4, "colors": {"vest": "madder", "clothes": "charcoal"},
     "patterns": {"breeches": ["plaid", 0.12, 1.0, "ochre"]}}

Roles: farmer, villager, merchant, guard, hunter, noble, bandit, elder, priest. `OutfitDye.npc(role, seed)` makes
the same person for the same seed (race, body, face, build, dye). A role can fix some of the look; the elder
always has grey or white hair and weathered skin.

Review:

    look_sheet.gd -- --looks="role=guard|role=noble|outfit=Peasant,c.shirt=sky,p.breeches=checks:0.06:0.5:ochre" [--regions]

`--regions` shows each region in a false colour.

Used by: Millbrook's villagers and quest NPCs (`PlaceRegion`, the old world layout). The prologue island's
villages have no NPCs yet.

## Known gaps

- Only the default hairs have hooded (pressed-in) versions (`art/models/hood.py`). Other long styles are
  hidden under a hood; buzzed hair and the beard stay.
- The realm's `create_char` now takes 5 arguments, so the realm server must be redeployed with this client.
