# A0 pack search: monster and gear models (M1-M14)

Redo 2026-12-01 after the user downloaded four new monster and animal packs (see "New packs (2026-12-01)" below). The first search (no animal packs) is kept under "Packs found".

Counts (redo): REUSE 2, ADAPT 8, BUILD 4. (First search: REUSE 1, ADAPT 4, BUILD 9.)

| Model | Verdict | File(s) | Rig / anim source | Missing |
|---|---|---|---|---|
| M1 rat | ADAPT | Rat.obj (ext pack OBJ-…/OBJ/Rat.obj; copy to assets only when built) | none: static OBJ, 8008 tris, mats Grey + Pink | Rig + idle, run, bite, die built in Blender. Decimate toward low-poly. |
| M2 crow | BUILD | none | none; no bird in any pack. Bat.fbx (Flying anim) is not a crow silhouette. | Full bird rig: fly, glide, peck, die. |
| M3 boar | ADAPT | Bull.gltf (glTF pack) | Skin yes. Idle, Idle_2, Walk, Gallop, Attack_Headbutt, Attack_Kick, Eating, Death, HitReact x2 | Retint to boar (orange variant by palette). Hide Horns material. Add tusks and bristle ridge as build. |
| M4 wolf | REUSE | Wolf.gltf (glTF pack) | Skin yes. Idle, Idle_2, Walk, Gallop (run), Attack (bite, verify in Godot), Death, Eating, HitReact x2, Jump_ToIdle | No howl anim. Retexture per A0b (materials are flat colour, no textures). Scarred big variant: scale about x1.3 plus scar paint. |
| M5 spider | ADAPT | Spider.obj (OBJ pack) | none: static OBJ, 5424 tris, 2 mats | 8-leg rig + idle, skitter, bite, die built. Autumn palette and hair tufts by paint. |
| M6 wisp | BUILD | none | none | Unchanged. Crystal core plus VFX trail. |
| M7 crystal wraith | ADAPT | Skeleton.fbx (Monster Pack Animated) | Skin yes. Skeleton_Idle, Skeleton_Running, Skeleton_Attack, Skeleton_Death, Skeleton_Spawn | Weak fit. Retexture ghostly, add floating crystal shards and glowing seams, bob the root to float. |
| M8 crab | BUILD | none | none; no crustacean in any pack | 6-leg rig: idle, sidestep, pinch, die. |
| M9 weapons | REUSE | assets/models/weapons/*.fbx (as before) | static | Unchanged. |
| M10 Black Reeve kit | ADAPT | Superhero_Male_FullBody.gltf, Male_Ranger / Male_Peasant (as before) | UAL1/UAL2 | Unchanged. Tabard, kettle helm, crown are builds. |
| M11 King Malrec | ADAPT | Superhero_Male_FullBody.gltf (as before) | UAL1/UAL2 | Unchanged. Plate, crown, cloak are builds. |
| M12 branded orc rags | ADAPT | Orc_Male.glb, Orc_Female.glb (as before) | check in Godot | Unchanged. Chains and rune are builds. |
| M13 Gorged orc plate | ADAPT | Orc_Male.glb scaled x1.6 (as before) | check in Godot | Unchanged. Spiked plate and emission veins are builds. |
| M14 Ruuk extras | BUILD | none | none | Unchanged. Trophy chains and hook on M13 body. |

Animations: UAL1_Standard.glb and UAL2_Standard.glb (assets/models/quaternius/anim/) are humanoid animation libraries, CC0 Quaternius. Use them for M10 to M13 and the human bodies. Animal anims now come from the glTF pack (Wolf, Bull). Rat, spider and crab have no animation source and need a rig built.

Wolf anim coverage: idle = Idle, run = Gallop/Walk, bite = Attack (confirm in Godot), die = Death. Howl is missing.
Rat, spider: no anims in the pack (static OBJ). Full build of rig and all four states.

## New packs (2026-12-01)

Downloaded to ~/Downloads and extracted only to the scratchpad. Nothing copied into assets/.

- glTF-20261201T090423Z-1-001.zip (glTF/, 12 .gltf, data-URI buffers, no external textures): Alpaca, Bull, Cow, Deer, Donkey, Fox, Horse, Horse_White, Husky, ShibaInu, Stag, Wolf.
  - All skinned (1 skin each). Anim sets: Walk, Gallop, Gallop_Jump, Idle, Idle_2, Death, Eating, Attack(s), HitReact x2, Jump_ToIdle (Horse, Cow, Bull, Deer, Donkey, Stag, Alpaca have 13 anims incl. Attack_Headbutt/Attack_Kick; Fox, Husky, ShibaInu, Wolf have 12 incl. Attack).
  - Verts 3750–7440, tris 1850–3670 per model. Materials are flat baseColorFactor, no textures, no vertex colour (Deer has vertex colour). So retexture is needed (A0b).
  - No LICENSE in zip. Looks like Quaternius animal style. Confirm the licence before ship.
- OBJ-20261201T090455Z-1-001.zip (OBJ/, .obj + .mtl, static): Frog (9840 tris, 4 mats), Rat (8008, 2), Snake (3236, 7), Snake_Angry (3428, 7), Spider (5424, 2), Wasp (7472, 4).
  - No skin, no anims. Tris are high for the low-poly rule: decimate before use. No LICENSE in zip.
- Monster Pack Animated by Quaternius.zip (FBX/ with Blend/ and OBJ/ and Preview.jpg): Bat, Dragon, Skeleton, Slime.
  - Animated FBX, names from the binary strings: Bat = Flying, Attack, Attack2, Hit, Death. Dragon = Flying, Attack, Attack2, Hit, Death. Skeleton = Idle, Running, Attack, Death, Spawn. Slime = Walk, Idle, Attack, Death.
  - Blend files are the source. OBJ folder is static (Bat 2092 tris, Dragon 2688, Skeleton 3620, Slime 2880).
  - No LICENSE in zip. Quaternius, confirm.
- Bestiary - Dungeon Monsters Kit[Standard].zip (Exports/GLB and FBX, plus Textures/): Imp, Puglin.
  - Quaternius Asset License v1.0 (License_Standard.txt): free for personal and commercial games, no credit required, no reselling the assets. Standard = free subset (2 of 7 monsters).
  - Imp.glb: skin yes, 0 anims, 11230 verts, 15232 tris, 4 textures, vertex colour yes. Puglin.glb: skin yes, 0 anims, 4499 verts, 7528 tris, 4 textures.
  - Anims not in the GLB. Would need retarget to the skin's bones or a build.

Extra monster candidates (not in M1-M14, use if a roster slot needs one):
- Bat (FBX, Flying/Attack/Death): good for a cave or night mob. Note it could stand in for a crow only as a placeholder.
- Slime (FBX, Walk/Idle/Attack/Death): a ready blob enemy. Check against the "no plain balls" rule: it is a blob, so it needs faceting.
- Skeleton (FBX, Idle/Running/Attack/Death): bandit or undead, could replace a human mob cheaply.
- Imp, Puglin (GLB, skinned, no anims): Act 2 demon-ish candidates. Rig is there, anims are missing.
- Snake, Wasp, Frog (OBJ, static): mid-tier nature mobs, all need a rig.
- Dragon (FBX): not in scope here (dragon/drago.glb already in use).

## Packs found (first search, kept)

- assets/models/quaternius/ root: Elf_Female.glb, Elf_Male.glb, Orc_Female.glb, Orc_Male.glb (humanoid bodies, anim status unknown from name).
- assets/models/quaternius/anim/: UAL1_Standard.glb, UAL2_Standard.glb (animation libraries).
- assets/models/quaternius/base/: Superhero_Female_FullBody.gltf, Superhero_Male_FullBody.gltf, plus base/hair/ (Eyebrows, Hair_* variants, textures).
- assets/models/quaternius/outfits/: Female_Peasant, Female_Ranger, Male_Peasant, Male_Ranger (.gltf with textures).
- assets/models/quaternius/buildings/: Bell_Tower, Blacksmith, House_1-4, Inn, Mill, Sawmill, Stable (.fbx). Not relevant to M1-M14.
- assets/models/quaternius/nature/: trees, bushes, grass, rocks, plants, mushrooms (.gltf). No animals. Not relevant.
- assets/models/quaternius/props/: Anvil, Barrel, Crate, Lantern, Torch, Workbench, Dummy and similar (.gltf). Not relevant.
- assets/models/weapons/: 25 FBX weapons and shields (Preview.png, LICENSE.txt). Used for M9.
- assets/models/dragon/: drago.glb (dragon) with CREDITS.md. Not in scope.
- First search: no rodent, bird, canine, boar, arachnid, crab, or wraith packs found. Superseded by the 2026-12-01 packs above.
