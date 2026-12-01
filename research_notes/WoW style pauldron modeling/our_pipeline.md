# Our pipeline: what exists for WoW-style pauldrons (shoulder armour) and what a new piece must plug into

Scope: the repo at /Users/grid/Documents/gamerpg (read-only survey, 2026-11-30) plus the project memory files. Citations are
file:line links into the repo or memory. Note: `art/models/armor_kit.py`, `boots.py`, `gloves.py`, `scripts/data/items.gd`,
`scripts/core/wardrobe.gd` are untracked in git (git status "??"), so there is no commit history for them.

Target piece (from the user's screenshot, /var/folders/5k/3d8ckp8j7bl303dmqkb8t5sc0000gn/T/herdr-drops/1796043430789-Screenshot 2569-11-30 at 19.57.09.png):
a huge rounded dark-gunmetal dome per shoulder with lighter painted segment/panel lines curving over it; a thick, flat
copper/rust-red rim flange with a bevelled lit edge running round the dome's lower/front edge; and a raised copper plate
standing up on the neck side (a collar plate). The pauldron is roughly head-width and reads as a separate hard shell over
the shoulder (my own viewing of the image).

---

## 1. art/models/armor_kit.py: what pauldron code and shared helpers already exist

### Takeaway
armor_kit.py already contains FOUR pauldron builders (`pauldron`, `war_pauldron`, `tower_pauldron`, plus the unused `dome`
and `flange` primitives) and every geometric primitive the reference needs (ellipsoid dome, flat bevelled grid plates,
trim tubes, extruded/framed outlines). All of them are **rigid**: fixed upperarm/clavicle weight dicts, built in the
T-pose, never fitted per body after the fact. Only `pauldron()` (plate set) and `tower_pauldron()` (knight set) are
called; `dome()`, `flange()` and `war_pauldron()` are defined but never called. None of them is part of the newer
"one mesh per slot + texture per item" Godot item system: they only ever went out baked into whole-set GLBs.

### Cited Findings
**Design statement**
- Module docstring: body-hugging pieces are skinned with the body's own weights, "hard pieces (pauldrons, a helm) follow one bone" — [armor_kit.py:1-11](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `paint_on_skin` docstring: "The head, hands and feet keep their skin (gloves, boots, pauldrons and the belt are 3D pieces on top)" — [armor_kit.py:2281-2287](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**Fitting core**
- `class Fit` (89-131): the body in world space (rest pose = T-pose): a BVH of the body, per-vertex weights `self.w`, each vertex's dominant bone `self.dom`; `bone(name, tail=False)` gives a bone's world head/tail; `push_out(verts, offset)` moves verts to at least `offset` off the skin along the nearest skin normal; `weights_at(p)` gives inverse-distance weights from the nearest body face — [armor_kit.py:89-131](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `ARM_AXIS = [1.456, 0.07]`: the upper arm's height and depth in the T-pose (base male) — [armor_kit.py:394](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `skin(ob, fit, rigid=None)`: per vertex either the body's weights under it (`fit.weights_at`) or a fixed `rigid` dict; keeps the top 4, normalises, parents to the armature with an Armature modifier — [armor_kit.py:442-457](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `shell(...)`: copies the body faces whose verts pass `keep(co, bone)`, smooths, pushes out `offset`, optional `shape(co)` nudge, `pin` (edge stays exactly on the skin, offset ramps up over `pin` rings: "no slit to see into the hollow body"), `weld` (join verts split along glTF UV seams), solidify `thick`, bevel, trim tubes; appends its keep test to `COVERS` so the body under it is cut at export — [armor_kit.py:460-552](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**Shape primitives relevant to the target**
- `dome(fit, name, c, axis, rx, ry, rz, cut=0.15, ...)`: "A hard dome (a pauldron's cap, a knee cop): the part of an ellipsoid above `cut` (along axis), oriented by axis, kept off the skin, with a trim band on its rim; rigid weights." Lat/long grid `seg=28, rings=14`, `fit.push_out(bm.verts, offset)` (582), a `_tube` trim on the last ring (585-588), solidify `thick` (590-594) — [armor_kit.py:555-598](/Users/grid/Documents/gamerpg/art/models/armor_kit.py). Never called anywhere (grep of art/models/*.py finds only the definition).
- `_tube(bm, pts, outs, rw, rh, closed, ns=8)`: a flattened tube along a polyline = the trim band used for every rim — [armor_kit.py:420-439](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `_grid_piece(fit, name, rows, mat, trim, rigid, thick, ..., flat, bevel, bevel_seg, ...)`: a plate from a grid of points; faces flipped to point away from the body (687-692); a trim tube round its outline (`ns=4` when `flat`: a flat square trim) (693-696); rivets along chosen rows; SOLIDIFY + BEVEL (angle limit 20°) applied headless; `flat` → `_soft_facets`; skinned with the `rigid` dict — [armor_kit.py:675-723](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `_soft_facets(ob, angle=55)`: smooth shading with hard edges only above the angle ("Facets that read soft") — [armor_kit.py:668-672](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `wrap(fit, name, a, b, ref, s0, s1, half, off, ..., radius=None)`: a plate wrapped round a limb axis a→b, ±half radians; with `radius=` given it is "an independent piece: its own shape, not the body's" (872-874); options `point`, `point0`, `flare`, `bulge`, `ridge`, `flat` (thick ≥ 0.014, grid × CURVE_RES 2.2) — [armor_kit.py:844-909](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `_prism(bm, outline, c, a, b, n, z0, z1, curv, w)`: an outline extruded along n, sides bent back by `curv` (a gently curved plate); `_frame(...)`: a raised frame between an outer and inset outline; `_inset(outline, d)`: polygon inset — [armor_kit.py:1364-1414](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `_loft_blade` (a tapered flattened blade, the "beak") — [armor_kit.py:1273-1290](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `_spike` (curved cone) — [armor_kit.py:726-739](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**`pauldron()` — the plate set's (called)**
- "A heavy layered pauldron (own design, genre-typical): a crested cap with a pointed rim over the shoulder, three chevron-edged lames wrapping the upper arm below it, each tucked under the one above, gold-trimmed and riveted, spikes along the crest." — [armor_kit.py:742-745](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- Frame: `H = upperarm head`, `u` = down the arm, `w` = world up, `v = u×w` (front/back) (747-750). Weights `rig_cap = {"upperarm_": 0.55, "clavicle_": 0.45}`, `rig_arm = {"upperarm_": 0.85, "clavicle_": 0.15}` (751-752).
- Lames: 3 × `_grid_piece` 21×6, radius = ray distance to skin (`skin_r`, 755-758) + offset, chevron lower edge (760-780).
- Cap: an ellipsoid frame tilted toward the arm `a = (w + u*0.45)` (782), radii `0.17, 0.165, 0.13 × size` (786), per-azimuth extent `tmax` that points front/back and is cut high on the neck side (`- 0.42*max(0,-cos ph)^1.5`) (794), a crest bump (796), whole cap `push_out(0.035*size)` (804), solidify 0.01 (834-838), gold rim tube + rivets + crest band + spikes (818-832) — [armor_kit.py:781-841](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- Used once: `plate_set` → `pauldron(fit, s, steel, gold, size=1.15)` — [armor_kit.py:1096-1097](/Users/grid/Documents/gamerpg/art/models/armor_kit.py). The plate set's torso shell explicitly leaves the shoulder joint to the pauldron: `if abs(co.x) > 0.195: return False  # (the shoulder joint: the pauldron's)` — [armor_kit.py:1045-1048](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- plate_set's gorget (a collar ring round the neck): `ring_band(..., "Gorget", 1.47, 1.575, ..., inside=True, bones={"spine_03": 0.7, "neck_01": 0.3}, rmax=0.085)` — [armor_kit.py:1067-1069](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**`flange()` — a neck-side standing plate (NOT called)**
- "A raised flange on the pauldron's neck side: a plate standing up beside the head, curving out, pointed at the top, gold-edged." 3×5 grid; base = upperarm head + (−sx·0.05, u·0.19, 0.06) i.e. 5 cm in toward the neck, 6 cm up; skin top found by a downward ray, +5 cm; rises `0.1*(1-|u|*1.6)+0.02` (pointed); weights `{"clavicle_": 0.6, "upperarm_": 0.4}`; `thick=0.014, flat=True, bevel=0.004, trim_w=0.011, trim_h=0.007` — [armor_kit.py:1252-1270](/Users/grid/Documents/gamerpg/art/models/armor_kit.py). This is the closest existing analogue to the reference's raised collar plate.

**`war_pauldron()` — an independent accessory (NOT called)**
- "an independent piece like an accessory: its own shape round the shoulder joint (not fitted to the body), scaled by the character's shoulder width, held by the shoulder bones." — [armor_kit.py:1293-1298](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- Scale: `k = abs(upperarm_l.x - upperarm_r.x) / 0.424  # (1.0 on the male base)`; `R0 = 0.07*k  # (the ideal arm under it)`; weights `rig_cap` 0.55/0.45, `rig` upperarm 0.75 / clavicle 0.25 (1303-1306). Lames and `PauldronCap_` built with `wrap(..., flat=True, radius=R0)`; the cap spans s = −0.08k…0.11k along the arm (starts 8 cm inboard of the shoulder joint), ±128° round it, `bulge=0.03k, ridge=0.028k, thick=0.02, trim_w=0.015, trim_h=0.01` (1308-1317); beak, diamond plaque, ember relief (1318-1360) — [armor_kit.py:1299-1361](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**`tower_pauldron()` — the knight set's (called)**
- "A tall framed pauldron ... independent of the body: its own shape on the shoulder joint, scaled by the shoulder width, held by the shoulder bones." Weights `rig = {"upperarm_": 0.8, "clavicle_": 0.2}`, `rig_top = {"clavicle_": 0.8, "upperarm_": 0.2}` — [armor_kit.py:1417-1430](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- Orientation lesson in a comment: "the outer plate: in the T-pose it lies along the top of the upper arm (its top edge toward the neck), so with the arm hanging it stands upright on the outside of the shoulder" — [armor_kit.py:1433-1434](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- A separate top plate "follows the collarbone" (`st, ft`, 1432) built "from the outer plate's top edge in toward the neck" and weighted mostly to the clavicle (`PauldronTop_`, `PauldronTopFrame_` with `rig_top`) — [armor_kit.py:1449-1459, 1470-1476](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); tassels weighted clavicle 0.7 / spine_03 0.3 — [armor_kit.py:1477-1486](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- Called by `faceted_set` (set=knight): `out += tower_pauldron(fit, s, silver, gold, darksteel, blue)` — [armor_kit.py:1606-1610](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

**Set plumbing, texturing, painting**
- Sets: `{"plate": plate_set, "test_legs": faceted_legs, "knight": faceted_set, "top": top_set}`; non-plate sets paint rivets instead of modelling them (`RIVETS_PAINTED = []`) — [armor_kit.py:2690-2692](/Users/grid/Documents/gamerpg/art/models/armor_kit.py), rivet collection in `_rivets` — [armor_kit.py:397-417](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `SLOT_OF`: names starting "Pauldron"/"Flange" go to slot "Arms" (with sleeves, gloves, vambraces) — [armor_kit.py:1624-1631](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `join_pieces` tags faces with slot + a per-plate height gradient `lz` — [armor_kit.py:1641-1660](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `split_slots` cuts back into slot meshes — [armor_kit.py:1663-1682](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `cut_body`: "A face goes only when ONE piece covers all its corners ... so no hole opens between them" — [armor_kit.py:1703-1722](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); plate set instead uses `head_only` (body cut to head+neck) — [armor_kit.py:1685-1700, 2731-2735](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `unwrap(ob)`: Smart UV Project, 60°, margin 0.002 — [armor_kit.py:1725-1733](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `BAKE_PLAN` (samples, size divisor per map) and `bake_maps(ob, res, skip)`: Cycles CPU emission bakes of position, normal, pointiness (curvature), material id, `lz`, a bevel edge mask, AO, and an optional `rg` colour attribute, returned as numpy arrays upscaled to `res` — [armor_kit.py:1754-1829](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `MAT_IDS` incl. "steel", "gold", "darksteel" — [armor_kit.py:1621](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `PAINT` per-material colours: "darksteel": base (0.26,0.28,0.33), light (0.5,0.53,0.6), cavity (0.07,0.07,0.1), edge (0.75,0.78,0.85); "gold" (0.82,0.56,0.17)… — [armor_kit.py:1843-1855](/Users/grid/Documents/gamerpg/art/models/armor_kit.py). No copper/red-metal entry exists.
- `paint_armor(maps, ...)`: "Hand-painted-game metal from the baked maps: a base colour lit from above (the normal's z) and from the upper front, AO and cavities in a dark cool tone, convex edges in a bright highlight line, broad tonal variation and chips along the edges" — [armor_kit.py:2065-2070](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `painted_material(ob, img, nimg, oimg)`: one Blender material (basecolor also as emission ×0.15, normal map, ORM: G→roughness, B→metallic) — used for Blender previews — [armor_kit.py:2250-2278](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `export_outfit` (GLB, skins, no animations) — [armor_kit.py:2602-2613](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- `lower_arms(deg=65)`: "Pose the arms hanging (about a game idle) for previews: pauldrons are made to be seen that way." — [armor_kit.py:2616-2631](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `preview()` renders views incl. a dedicated `"shoulder"` camera — [armor_kit.py:2634-2668](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- The painted (on-skin) Emberguard top already paints things at the shoulder: mail sleeves wherever upperarm/lowerarm weight ≥ 0.5 and "the mail's rim at the shoulders" — [armor_kit.py:2300-2306, 2330-2345](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); the cowl hem extends "over the shoulders and the top of the plates" — [armor_kit.py:1490-1502](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)

### Inferences
- The reference maps closely onto existing parts: dome → `dome()` or `pauldron()`'s cap frame (tilted ellipsoid, push_out, solidify); thick flat bevelled rim flange → `_grid_piece(flat=True, bevel=…)`/`wrap(flat=True, radius=…)` or `_tube(..., ns=4)` as a wide flat band; raised collar plate → `flange()` (already positioned beside the neck with clavicle-heavy weights) or `_prism`/`_frame` like tower_pauldron's top plate.
- The scaling idiom `k = shoulder width / 0.424` (war/tower pauldron) is the established way to size an "independent" piece per body; the boots/gloves route (template + per-body fit) is the alternative (see §2).
- All existing pauldron weights are 2-bone rigid blends (upperarm 0.55–0.85 / clavicle 0.15–0.45 for arm-side parts; clavicle 0.6–0.8 for neck-side parts). A WoW-style dome would likely reuse "cap = 0.55/0.45, collar plate = clavicle-heavy".
- Painting for the old sets is material-id based (`paint_armor` + `PAINT` table); the newer item pieces use the `Paint` class from boots.py instead (§2), which is the better fit for a per-item texture on a shared mesh.

### Gaps
- There are no rendered previews of `pauldron()`, `war_pauldron()`, `tower_pauldron()` in art/out (no `armor_*` files there) and no memory note about the user's reaction to `war_pauldron`/`flange`/`dome` specifically; why they are unused (superseded vs rejected) is not recorded. The only recorded verdict is that the knight set (which uses `tower_pauldron`) was the "approved look" (see §5).
- Not verified by running Blender (read-only task): how well the 2-bone rigid weights hold up when the Quaternius clips raise the arm.

---

## 2. The boots/gloves "one template mesh fitted to every body + one texture per item" recipe: what a pauldron reuses vs needs new

### Takeaway
boots.py defines the recipe (template from the male base body → bake once → paint N item textures → mirror for the right
side → fit the same vertices/UVs onto 4 bodies by bones → skin → hide mask → export one GLB per body); gloves.py reuses it
and adds an analytic layout (an ellipse fitted to the limb by rays, then offsets) because normal-pushing made spikes at
3–4 cm, plus per-part BVHs and a rigid-weight blend. A pauldron can reuse nearly all of the plumbing; the parts that are
shoulder-specific (the shape/coordinate frame, a bake context with pauldron coordinates, painters, maybe a hide mask) are new.

### Cited Findings
**boots.py**
- Docstring recipe: built from the base body's own lower leg, welded, smoothed, top edge "stays on the skin on one smooth curve, so the boot is part of the character (nothing floats, no gap)"; "The left boot is unwrapped once; the right is its mirror (same UVs: one texture paints both)"; fitted onto other bodies "by their bones ... kept at the same height off their skin: same vertices, same UVs, so every texture of a mesh fits every body"; body hidden by a per-body hide mask. Writes `assets/chars/<mesh>/<mesh>_<body>.glb`, `hide_<body>.png`, `<item>_{basecolor,normal,orm}.png` — [boots.py:1-18](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `BODIES = [("male","base","Male"), ("female","base","Female"), ("elf_male","quat","Elf_Male"), ("elf_female","quat","Elf_Female")]` — [boots.py:31-32](/Users/grid/Documents/gamerpg/art/models/boots.py); `load_body(kind, name)` — [boots.py:48-55](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `template(fit, prof)`: `K.shell(..., thick=0.0, pin=2, weld=True, shape=shape)`, then `clean_top`, `round_shaft`, `smooth_foot`; then strips vertex groups, ALL the body's UV maps (one fresh "UVMap"), colour attributes, modifiers and parent — [boots.py:76-126](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `clean_top` (edge on one smooth curve, slid along the skin) — [boots.py:135-162](/Users/grid/Documents/gamerpg/art/models/boots.py); `round_shaft` (ellipse per 1 cm height bin: "no shin bone or calf muscle showing through") — [boots.py:165-193](/Users/grid/Documents/gamerpg/art/models/boots.py); `_push_min` — [boots.py:129-132](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `mirrored(ob, name)`: x-mirror + reverse faces → right side with identical UVs — [boots.py:208-219](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `offsets(objs, fit)`: signed distance of each vertex off the skin — [boots.py:222-231](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `bone_maps(src_arm, tgt_arm)`: per bone, template rest → target rest, "stretched along the bone by their length ratio" (clamped 0.6–1.8) — [boots.py:236-246](/Users/grid/Documents/gamerpg/art/models/boots.py); `follow_bones(X, w, co)`: weighted blend of those bone maps — [boots.py:249-257](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `fit_onto(...)`: each vertex follows its bones, then is re-placed at the same offset off the target's own-leg skin — [boots.py:260-277](/Users/grid/Documents/gamerpg/art/models/boots.py); `own_leg` / `skin_own_leg` (one leg's BVH so close legs never grab each other) — [boots.py:280-309](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `assign_weights(ob, W, arm, its=3)`: weights smoothed over the piece's surface ("a thick piece bends evenly, no pinching at a joint"), top 4, Armature modifier — [boots.py:312-338](/Users/grid/Documents/gamerpg/art/models/boots.py); `finish` joins L+R into one mesh — [boots.py:341-354](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `hide_mask(fit, body, prof, res)`: bakes the BODY's position + an `rg` bone mask on the body's own UVs; masks texels below the boot's top curve per texel — [boots.py:357-380](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `bake_ctx(ob, fit, prof, res)`: unwraps and bakes the template once; per texel: P, N, light, up, AO (`occ`), convex `edge` (pointiness band-pass), plus piece coordinates (`t` metres below the top edge, `ang` round the shin, `sx` arc length, `fy`, `foot`, `sole`) — [boots.py:385-416](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `class Paint`: painted light base (`__init__`), `fill` (recolour region), `groove` ("A dark groove with a lit line beside it (one plate's edge over the next, a seam)"), `shape` (outlined painted shape), `band` ("A raised band (a trim) ... rounded, dark edges, a lit line along it"), `dots` (painted rivets/studs), `stitches`, `creases`, `wear` (scratches via `K._scratches`), `sole`, `save` (basecolor PNG, normal from the height field via `K._height_normal(h, 4.0)`, ORM = (0.35+0.65·AO, rough, metal)) — [boots.py:419-540](/Users/grid/Documents/gamerpg/art/models/boots.py)
- Per-item painters + `PAINTERS` table (warrior teal "Tidesteel", emberguard silver/gold/blue enamel, arcanist, ranger, acolyte) — [boots.py:543-740](/Users/grid/Documents/gamerpg/art/models/boots.py)
- `export(path, arm, objs)`: GLB, skins, no animations, `export_materials="NONE"` (Godot assigns the material) — [boots.py:745-754](/Users/grid/Documents/gamerpg/art/models/boots.py); `build(...)` order: template → bake_ctx → paint items → mirror → offsets → per body (fit_onto/finish/hide_mask/export) → optional Blender preview — [boots.py:757-802](/Users/grid/Documents/gamerpg/art/models/boots.py); default `res=1024` — [boots.py:805-813](/Users/grid/Documents/gamerpg/art/models/boots.py)

**gloves.py (newer ideas)**
- Reuses boots: `import boots as B` (Paint, mirrored, export, bone_maps, follow_bones, assign_weights, load_body, BODIES) — [gloves.py:30-31](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `class Frame`: per-arm local coordinates (s along the forearm from the wrist, ang round it, `np_coords` for texels) — [gloves.py:60-88](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `template(fit)`: `shape(co)` analytic size profile; `smooth_w` keeps fingers' shape; `K.shell(..., pin=1, weld=True, smooth_w=...)` — "pin=1: the top edge on the skin, the next ring already at full size: the bracer's thick rim, not a funnel into the arm"; subdivides bracer faces once (body rings too far apart for the ring to show) — [gloves.py:98-165](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `bracer(bm, fit, F)`: "laid out round the arm, not pushed off it along its normals (the forearm's bumps and the body's coarse rings made corners and spikes at this size): at each height an ellipse fitted to the arm's skin (sampled by rays), every bracer vertex on it plus bracer_off" — [gloves.py:214-264](/Users/grid/Documents/gamerpg/art/models/gloves.py); `bracer_off` profile — [gloves.py:198-206](/Users/grid/Documents/gamerpg/art/models/gloves.py); `bracer_on` reapplies it on each fitted body — [gloves.py:267-274](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `class ArmParts`: one BVH per part (hand + each finger), faces keep their body vertex ids, `nearest()` and `weights()` per part — [gloves.py:288-322](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `fit_onto(...)`: bracer verts "only follow the bones: 3-4 cm out, re-placing them along another arm's normals scrambles their order round it; bracer_on() then lays them round this arm" — [gloves.py:347-366](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `rigid_bracer(w, x)`: the bracer rides the forearm only ("plate: a wrist bend would shear the ring into spikes"), blending back to body weights across the wrist — [gloves.py:369-381](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `hide_mask(fit, body, gloves)`: reads each fitted glove's own open edge per angle (exact on every body) — [gloves.py:402-432](/Users/grid/Documents/gamerpg/art/models/gloves.py)
- `bake_ctx`: "the painted light, as if the arm hung down at the side (T-pose +x down to -z) ... (the right glove is the left one mirrored: one texture for both)" via a normal remap `Nh` — [gloves.py:437-512](/Users/grid/Documents/gamerpg/art/models/gloves.py) (light remap at 497-501)
- Rebuild/review commands are recorded: `blender -b --python art/models/gloves.py -- [items=a,b] [bodies=..] [out=<preview dir>]` (~15 s) — [gloves-mesh.md:30-32](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md)

### Inferences
- **Reuse as-is:** `K.reset/args/Fit/_soft_facets/_tube/_grid_piece/_prism/_frame/unwrap/bake_maps/painted_material/lower_arms/preview`; `B.BODIES/load_body/mirrored/bone_maps/follow_bones/assign_weights/export/Paint` (its `groove` = the dome's painted segment lines, `band` = rim trims, `dots` = rivets, `fill` = copper vs steel regions, `wear`, `save`).
- **Needs new:** (a) the pauldron's shape builder in a shoulder frame (dome + flat rim flange + collar plate), most likely analytic like `bracer()`/`war_pauldron()` rather than a `shell()` of skin, since the dome stands far off the body (gloves recorded normal-pushing spikes at 3–4 cm); (b) a `bake_ctx` with pauldron coordinates (dome latitude/longitude for segment lines, distance to the rim, a part id separating dome / flange / collar so the painter can colour copper vs dark steel) — the `rg` colour-attribute trick used by gloves' bake_ctx (445-450) is the existing way to bake a part id; (c) the arm-hanging light remap (as gloves 497-501), because the piece is built in the T-pose but seen with arms down; (d) per-item painters; (e) a fitting step: for a rigid piece the simplest consistent option is `bone_maps`/`follow_bones` with the rigid dict (or the `k`-scale idiom) rather than "same offset off the skin"; (f) rigid weights via a dict, like `rigid_bracer`/`skin(rigid=...)`, then `assign_weights` smoothing if blended.
- **Hide mask:** boots/gloves hide the body because their mesh replaces the skin; a dome that sits off the shoulder may not need one, but if any part joins the skin (e.g. a collar plate meeting the trapezius) a mask like gloves' "read the piece's own open edge" approach applies.
- **Joined vs floating:** boots/gloves deliberately pin an edge onto the skin (`pin`, `clean_top`/`clean_edge`). A WoW pauldron is by nature a shell over the shoulder; the existing precedent for that is `war_pauldron`/`tower_pauldron` ("independent ... held by the shoulder bones"). Which of the two the user wants for shoulders is a decision to confirm (see §5).

### Gaps
- No existing code computes "pauldron coordinates" for texels (a dome lat/long frame); this has to be designed.
- No measurements exist in the repo of how far the shoulder dome must stand off the deltoid to avoid clipping in the UAL clips (attack swings, arms up).

---

## 3. Godot side: what adding a "shoulders" mesh item requires

### Takeaway
The slot already exists in the data and UI (`Items.SLOT_NAMES`, `Wardrobe.SLOTS`, inventory left column, a "shoulders"
ghost outline), and `CharModel._set_mesh_piece(slot, id)` is generic. But every place that actually dresses a hero
hard-codes the four slots chest/legs/feet/hands, so a "shoulders" item would currently be stored but never shown.
About eight small edits (listed below) plus the assets are needed.

### Cited Findings
**Already generic / ready**
- `SLOT_NAMES` includes `"shoulders": "Shoulders"` — [items.gd:17-18](/Users/grid/Documents/gamerpg/scripts/data/items.gd)
- Mesh item format (boots/gloves): `{"name", "slot", "rarity", "tex": "<mesh>/<item>", "mesh": "<mesh>", "type", "desc", "icon": {"shape", "main", "second", "trim", ...}}` — e.g. warrior_gloves [items.gd:70-73](/Users/grid/Documents/gamerpg/scripts/data/items.gd)
- `Items.textures(id, body)`: for a mesh item returns basecolor/normal/orm at `res://assets/chars/<tex>_*.png` plus `mesh = res://assets/chars/<mesh>/<mesh>_<body lowercased>.glb` and `hide = res://assets/chars/<mesh>/hide_<body>.png` — [items.gd:113-126](/Users/grid/Documents/gamerpg/scripts/data/items.gd). The body key is `look["tex"]` = "Male"/"Female"/"Elf_Male"/"Elf_Female" — [char_model.gd:205](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd), so 4 GLBs (`male, female, elf_male, elf_female`) are expected, matching `B.BODIES`.
- `Wardrobe.SLOTS` includes "shoulders"; new items are auto-added to old saved bags — [wardrobe.gd:11, 61-66](/Users/grid/Documents/gamerpg/scripts/core/wardrobe.gd)
- Inventory: `LEFT_SLOTS := ["head", "shoulders", "chest", "hands"]`; drag/drop and click equip are slot-agnostic via `Items.slot_of` — [inventory_ui.gd:8, 311-333](/Users/grid/Documents/gamerpg/scripts/ui/inventory_ui.gd)
- `ItemSlot.draw_ghost` already has a "shoulders" outline — [item_slot.gd:267-276](/Users/grid/Documents/gamerpg/scripts/ui/item_slot.gd)
- `CharModel._set_mesh_piece(slot, id)`: "A piece with its own mesh (boots: "feet", gloves: "hands"): the mesh fitted to this body, rebound to the skeleton by bone names, its item's textures; the body's own surface under it hidden (the shader's <slot>_hide mask)." Frees the previous piece, sets `<slot>_hide_on` / `<slot>_hide` on the body shader, instantiates the GLB, takes the first MeshInstance3D's mesh+skin, builds a StandardMaterial3D (albedo, normal, ORM red → AO, roughness 0.72, metallic 0.1, metallic_specular 0.25, `stylize(m, 0.1)`, `EMISSION_OP_MULTIPLY`, rim 0.12), adds it under the Skeleton3D — [char_model.gd:210-255](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd)

**Hard-coded to the four existing slots (must change)**
- `CharModel.set_outfit`: calls `_set_mesh_piece("feet", …)` and `_set_mesh_piece("hands", …)` only — [char_model.gd:272-286](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd)
- `CharModel.dressed_assets` (threaded preloading): `for part in ["chest", "legs", "feet", "hands"]` — [char_model.gd:102-114](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd)
- `Wardrobe.dressed()` checks `["chest", "legs", "feet", "hands"]`; `Wardrobe.look()` returns only body/chest/legs/feet/hands — [wardrobe.gd:123-135](/Users/grid/Documents/gamerpg/scripts/core/wardrobe.gd)
- `Races.STARTER` entries are `[top, leggings, boots, gloves]`; `starter()` maps index 2→feet, 3→hands — [races.gd:21-56](/Users/grid/Documents/gamerpg/scripts/data/races.gd)
- Inventory "Wearing:" label lists `["chest", "hands", "legs", "feet"]` — [inventory_ui.gd:256-260](/Users/grid/Documents/gamerpg/scripts/ui/inventory_ui.gd); the preview model is built from `Wardrobe.look()` and updated with `set_outfit(look)` — [inventory_ui.gd:267-295](/Users/grid/Documents/gamerpg/scripts/ui/inventory_ui.gd)
- Body shader: only `feet_hide_on/feet_hide` and `hands_hide_on/hands_hide` uniforms and the discard test — [outfit_layers.gdshader:24-36](/Users/grid/Documents/gamerpg/shaders/outfit_layers.gdshader)
- Item icons: `draw_icon` match has shapes cuirass, robe, tunic, vestment, boots, gloves, softboots — no pauldron/shoulder shape — [item_slot.gd:150-243](/Users/grid/Documents/gamerpg/scripts/ui/item_slot.gd) (branch lines 157, 167, 181, 194, 207, 223, 243)
- Review tool `piece_sheet.gd` only takes `--chest --legs --feet --hands` and passes those four keys to `create_dressed`; views: front ¾ / side / back / walk, or `--view=hands` (incl. a `Sword_Regular_Combo` frame), `--focus=<bone>` aims at a bone — [piece_sheet.gd:1-14, 45-65](/Users/grid/Documents/gamerpg/scripts/visuals/dev/piece_sheet.gd)

**Hero rig / animation**
- `HeroRig._build_skinned`: dressed humans/elves → `CharModel.create_dressed(d)` with `d` = worn pieces or `Races.starter(cid)` when `dressed` has no "chest" — [hero_rig.gd:156-178](/Users/grid/Documents/gamerpg/scripts/visuals/hero_rig.gd)
- Bone attachments: `Head`, `hand_l`, `hand_r` (181-183); warden shield on `lowerarm_l` (195); HeroIK bones cached: spine_01..03, upperarm/lowerarm/hand l/r, legs — **no clavicle** — [hero_rig.gd:181-195](/Users/grid/Documents/gamerpg/scripts/visuals/hero_rig.gd)
- `HeroIK` (SkeletonModifier3D) just calls `rig.modify_skeleton` after the animation — [hero_ik.gd:1-11](/Users/grid/Documents/gamerpg/scripts/visuals/hero_ik.gd); `modify_skeleton` spreads a torso twist over spine_01..03 — [hero_rig.gd:909-922](/Users/grid/Documents/gamerpg/scripts/visuals/hero_rig.gd); `_ik_arm` sets upperarm/lowerarm/hand global poses for the greatsword grip — [hero_rig.gd:1105-1115](/Users/grid/Documents/gamerpg/scripts/visuals/hero_rig.gd)
- Legacy: the old Quaternius outfit path has its own "Pauldron" meshes toggled by `opts.pauldron` — [char_model.gd:121-123, 306-308](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd); class looks set `"pauldron": true/false` — [hero_rig.gd:77-86](/Users/grid/Documents/gamerpg/scripts/visuals/hero_rig.gd). Not used by dressed heroes.

**Import settings of existing mesh-item assets** (from the gloves' `.import` files)
- basecolor: `compress/mode=2` (VRAM), `mipmaps/generate=true`; normal: `compress/normal_map=1`; hide mask: `compress/mode=0` (lossless) — /Users/grid/Documents/gamerpg/assets/chars/gloves/warrior_basecolor.png.import, warrior_normal.png.import, hide_male.png.import
- GLB import: `meshes/ensure_tangents=true`, `meshes/generate_lods=true` — /Users/grid/Documents/gamerpg/assets/chars/gloves/gloves_male.glb.import
- Memory: ".import for these set to VRAM compressed + mipmaps (+normal_map=1) by sed; new class_names need `Godot --headless --import` to register" — [inventory-equipment.md:22-23](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/inventory-equipment.md)

### Inferences
Minimum change list for a "shoulders" mesh item (e.g. `mesh: "pauldrons"`, `tex: "pauldrons/<item>"`):
1. Assets: `assets/chars/pauldrons/pauldrons_{male,female,elf_male,elf_female}.glb` (+ `hide_<body>.png` unless the code is changed), `<item>_{basecolor,normal,orm}.png`, imported with the settings above.
2. `items.gd`: new entries with `"slot": "shoulders", "mesh": "pauldrons"` and an icon spec.
3. `char_model.gd` `set_outfit`: `_set_mesh_piece("shoulders", …)`; `dressed_assets`: add "shoulders" to the part list.
4. `wardrobe.gd` `look()`/`dressed()`: include "shoulders".
5. `races.gd` STARTER/`starter()`: optional 5th entry → "shoulders" (this is also what remote players see, since the wardrobe is not synced: [wardrobe.gd:9](/Users/grid/Documents/gamerpg/scripts/core/wardrobe.gd)).
6. `outfit_layers.gdshader`: a `shoulders_hide_on/shoulders_hide` pair only if the piece hides skin. Otherwise `_set_mesh_piece` still does `res(tex["hide"])` unconditionally when the mesh exists (char_model.gd:221-222), so a missing hide PNG would produce a load error. Either ship an all-black mask or make the hide optional.
7. `item_slot.gd`: a "pauldron" icon branch (an unknown shape matches no branch, so the icon would come out blank).
8. `inventory_ui.gd` "Wearing:" list; `piece_sheet.gd`: a `--shoulders=` arg and a shoulder-focused view (e.g. `--focus=upperarm_l` / a combat clip, like HAND_VIEWS).
- Nothing in HeroRig needs to change for a skinned piece: it rides the skeleton under the same Skeleton3D, and HeroIK edits upperarm poses before skinning, so a pauldron weighted to upperarm/clavicle follows the IK automatically. One thing to check visually: the Arms greatsword pose (IK) and the torso twist (spine only, clavicles inherit).

### Gaps
- I did not check whether `ShaderMaterial.set_shader_parameter` for a uniform the shader doesn't declare (`shoulders_hide_on`) logs a warning in this Godot version; it is believed to be ignored, but that wasn't verified.
- The hub/world call path that passes `Wardrobe.look()` into `HeroRig.build(..., dressed)` was not traced in full (only `_build_skinned` was read).

---

## 4. The skeleton around the shoulder (Quaternius base and elf bodies)

### Takeaway
All four dressable bodies share the same 65-joint UE-style skeleton. Near the shoulder there are only `spine_03` →
`clavicle_l/r` → `upperarm_l/r` → `lowerarm_l/r`, and `spine_03` → `neck_01` → `Head`. There are **no twist bones** and
no shoulder helper bones, so a pauldron can only follow upperarm and clavicle (and spine_03/neck_01 for collar parts).
Shoulder widths differ a lot between bodies (male 0.424 m vs elf female 0.262 m between the upperarm heads).

### Cited Findings
- Joint list (65), Superhero_Male_FullBody.gltf: root, pelvis, spine_01, spine_02, spine_03, neck_01, Head, clavicle_l, upperarm_l, lowerarm_l, hand_l, finger chains (index/middle/pinky/ring/thumb 01-03 + 04_leaf) ×2, clavicle_r, upperarm_r, lowerarm_r, hand_r, thigh/calf/foot/ball/ball_leaf ×2. No `*twist*` or `*shoulder*` joints — parsed from /Users/grid/Documents/gamerpg/assets/models/quaternius/base/Superhero_Male_FullBody.gltf (skins[0].joints); the same 65 in Superhero_Female_FullBody.gltf, Elf_Male.glb and Elf_Female.glb.
- Hierarchy: `spine_03` children = neck_01, clavicle_l, clavicle_r; `clavicle_l` child = upperarm_l; `neck_01` child = Head — same file (node children).
- Rest (T-pose) world heads, glTF Y-up metres (x, height, z), computed by composing node transforms:

| body | spine_03 | neck_01 | Head | clavicle_l | upperarm_l | lowerarm_l | 2×upperarm x (k vs 0.424) |
|---|---|---|---|---|---|---|---|
| Superhero_Male | (0, 1.311, 0.007) | (0, 1.520, −0.041) | (0, 1.600, −0.017) | (0.031, 1.495, 0.033) | (0.212, 1.455, −0.065) | (0.463, 1.455, −0.073) | 0.424 (1.00) |
| Superhero_Female | (0, 1.291, −0.002) | (0, 1.485, −0.041) | (0, 1.550, −0.011) | (0.029, 1.430, 0.016) | (0.152, 1.418, −0.054) | (0.392, 1.418, −0.059) | 0.304 (0.72) |
| Elf_Male | (0, 1.311, −0.007) | (0, 1.520, −0.041) | (0, 1.600, −0.017) | (0.019, 1.472, 0.033) | (0.184, 1.425, −0.055) | (0.466, 1.425, −0.068) | 0.368 (0.87) |
| Elf_Female | (0, 1.311, −0.018) | (0, 1.470, −0.076) | (0, 1.534, −0.064) | (0.019, 1.435, −0.013) | (0.131, 1.400, −0.082) | (0.375, 1.400, −0.099) | 0.262 (0.62) |

  (sources: the four model files under /Users/grid/Documents/gamerpg/assets/models/quaternius/ and .../base/)
- The male values match the constants in the code: `ARM_AXIS = [1.456, 0.07]` (upper-arm height/depth in Blender Z-up, −Y-forward coordinates) — [armor_kit.py:394](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); `k = |upperarm_l.x − upperarm_r.x| / 0.424  # (1.0 on the male base)` — [armor_kit.py:1303](/Users/grid/Documents/gamerpg/art/models/armor_kit.py), [armor_kit.py:1427](/Users/grid/Documents/gamerpg/art/models/armor_kit.py)
- The clavicle bone's head is near the sternum/neck base (x ≈ 0.02–0.03) and its child upperarm sits at the shoulder joint, so the clavicle spans neck base → shoulder joint (table above).
- CharModel calls it "one 65-bone humanoid skeleton" shared by all parts — [char_model.gd:3-4](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd); pieces are rebound "by bone names" — [char_model.gd:210-212](/Users/grid/Documents/gamerpg/scripts/visuals/char_model.gd)
- Memory: "Universal Base Characters ... same UE skeleton as the UAL clips" — [armor-kit-faceted.md:11-12](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md)

### Inferences
- Without twist bones, any arm roll in the clips rotates the whole upperarm, so a pauldron weighted mostly to upperarm turns with the arm's roll. Blending in clavicle (as all existing pauldrons do) is the only damping available.
- Because female and elf-female shoulders are ~30–40% narrower, a dome sized for the male must either scale per body (the `k` idiom) or be fitted per body (the boots/gloves route). "Huge oversized" on the male could swamp the female head-to-shoulder gap. The collar plate's x position especially must come from each body's own clavicle/neck positions.
- `lower_arms(65°)` about the front-back axis approximates the idle pose for Blender previews — [armor_kit.py:2616-2631](/Users/grid/Documents/gamerpg/art/models/armor_kit.py); the real check is the in-game piece_sheet with actual clips.

### Gaps
- I did not inspect the UAL animation clips to measure how much `clavicle_*` actually moves (shrugs, arms raised in attacks/casting). That determines how much clavicle weight the dome can take before it clips the head/neck.
- Bone tails/rolls were not extracted (only heads); the `u` arm axis in the code uses upperarm head→lowerarm head.

---

## 5. Constraints and preferences recorded in project memory and docs

### Takeaway
The user wants a WoW-genre look (big pauldrons explicitly named) that is original, not copied. Armour must not open
see-through holes or float like the rejected cowl, and must be built as reusable meshes with per-item textures, reviewed
in-game with piece_sheet. Shoulders are explicitly the next piece on the user's list after boots and gloves.

### Cited Findings
- WoW style defined: "original hand-painted, exaggerated stylized fantasy (big pauldrons/hands, painted textures, saturated colours), never copied Blizzard assets/characters" — [visual-style-feedback.md:19-20](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/visual-style-feedback.md); the repo is public, "only CC0/CC-BY or self-made assets can be committed" — [visual-style-feedback.md:16-18](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/visual-style-feedback.md); the user judges from screenshots against WoW raid visuals — [visual-style-feedback.md:33](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/visual-style-feedback.md)
- Gloomy world lighting (overcast, dimmer sun, bloom/glare −30%) is a world/lighting rule — [visual-style-feedback.md:28-31](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/visual-style-feedback.md)
- Heroic proportions wanted: "big traps/shoulders/forearms/hands" — [generated-characters.md:23](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/generated-characters.md)
- Shoulders are next: "Still 3D (next): pauldrons/shoulders, gloves, belt, boots — to sit on top of the painted body" — [armor-kit-faceted.md:28](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md); "Next per user: other 3D pieces (shoulders, gloves, belt) the same way" — [boots-mesh-pieces.md:40](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md); "Next per user's list: shoulders, belt" — [gloves-mesh.md:34](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md); "Head, Shoulders and Waist are still empty" — [inventory-equipment.md:25-26](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/inventory-equipment.md)
- Rejected: the earlier shell approach "caused see-through holes at shoulders, waist, crotch and a 'floating' cowl; user rejected it" — [armor-kit-faceted.md:29-31](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md); "Why: user wants a WoW-genre look; painted-on-body can't open holes or float. How to apply: build the 3D shoulder/glove/belt/boot pieces over `set=painted`; keep cloth/plate painted." — [armor-kit-faceted.md:36-37](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md)
- Approved earlier look: "`set=knight`: faceted knight (approved look: chunky plates close to the body, wide gold trims, painted rivets, soft painted edges, ember medallion — own emblem)" (this set uses `tower_pauldron`) — [armor-kit-faceted.md:32-33](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md)
- Joined to the character + reusable mesh: user quote "boot armor do not separate the boot completely, combine with character model ... create mesh and will be reuse for different texture. first do for the warrior" — [boots-mesh-pieces.md:11-12](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md); user "fix small details until fine, will reuse a lot" — [boots-mesh-pieces.md:24](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md)
- Size direction from the gloves: user "make mesh bigger like this", "more longer and bigger at the end" — [gloves-mesh.md:11-15](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md)
- Technical gotchas: keep ONE fresh UV map and no colour layers (the boot once copied the body's 2 UV maps and "game read the wrong one"); StandardMaterial emission defaults to ADD → use `EMISSION_OP_MULTIPLY` — [boots-mesh-pieces.md:21-23](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md); glTF body is split along UV seams → `shell(weld=True)`; whole-triangle hiding let leggings poke through as "teeth" → hide per texel — [boots-mesh-pieces.md:24-28, 35](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md); "Pushing out along the normals made spikes at 3-4 cm" — [gloves-mesh.md:19-21](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md); "brown/tan on a hand reads as bare skin" — [gloves-mesh.md:28-29](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md)
- Review process: "`scripts/visuals/dev/piece_sheet.gd` (4 bodies × front¾/side/back/walk, real CharModel) — use it for every new piece" — [boots-mesh-pieces.md:29-30](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md); the sheet needs 2 `frame_post_draw` after moving the camera — [gloves-mesh.md:31-32](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md)
- Item sets: each class has a set (warrior "Tidesteel" teal, emberguard silver/gold/blue, arcanist, ranger, acolyte); STARTER gives each class its set's pieces — [boots-mesh-pieces.md:31-39](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/boots-mesh-pieces.md), [gloves-mesh.md:26-27](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/gloves-mesh.md)
- Elves wear outfit pieces; orcs are not dressable — [hero-races-creation.md:19-21](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/hero-races-creation.md), [inventory-equipment.md:26](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/inventory-equipment.md); the generated (art/models/characters.py) elf is to be ignored for armour — [armor-kit-faceted.md:34](/Users/grid/.claude/projects/-Users-grid-Documents-gamerpg/memory/armor-kit-faceted.md)
- No project doc in docs/ or README.md mentions pauldrons (grep for "pauldron" in docs/ and README.md: no hits).

### Inferences
- "Joined to the body" vs "a WoW pauldron floats over the shoulder" is the main tension. The safest reading of the memory: the piece must have no visible gap or see-through hole where it meets the body (no looking into the hollow under the dome from normal camera angles), and nothing may hover detached. In practice: the dome's underside/inner rim sits close to the deltoid/trapezius, and the collar plate meets the neck-side shoulder. This needs confirming with the user on the first piece_sheet render.
- The reference's copper/rust-red rim next to the neck could read as skin, the same issue as the brown/tan gloves gotcha. A saturated red-copper with strong metal highlights (Paint `band` with bright `hi`) is safer than a tan-copper.
- Following the boots/gloves pattern, the first item would be "warrior" (as the user said "first do for the warrior" for boots), then the other set painters reusing the same mesh.

### Gaps
- No memory entry records the user's verdict on any pauldron shape on its own, only on the whole knight set and on boots/gloves.
- Whether the user wants a pauldron per class set (5 painters on one mesh, like boots/gloves) or this one reference look first is not recorded; the precedent suggests one mesh with the warrior item first.
