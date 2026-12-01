# A0 pack search: monster and gear models (M1-M14)

Counts: REUSE 1, ADAPT 4, BUILD 9.

| Model | Verdict | File(s) | Notes |
|---|---|---|---|
| M1 rat | BUILD | none | No rodent in the Quaternius packs. Build a quadruped in art/models/rat.py. |
| M2 crow | BUILD | none | No bird. Build a flying bird with fly/glide/peck/die. |
| M3 boar | BUILD | none | No quadruped. Shares the M1/M4 quadruped rig. Orange variant by palette. |
| M4 wolf | BUILD | none | No canine. Shares the M1/M3 quadruped rig. Big scarred variant by scale. |
| M5 spider | BUILD | none | No arachnid. 8-leg rig: idle, skitter, bite, die. |
| M6 wisp | BUILD | none | No-rig faceted crystal core plus VFX trail. Nothing to reuse. |
| M7 crystal wraith | BUILD | none | Floating shard body. Nothing close. Optional: Superhero body with a robe, but a floating wraith needs its own build. |
| M8 crab | BUILD | none | No crustacean. 6-leg rig: idle, sidestep, pinch, die. |
| M9 weapons | REUSE | assets/models/weapons/Sword.fbx, Sword_2.fbx, Sword_Big.fbx, Claymore.fbx, Dagger.fbx, Dagger_2.fbx, Spear.fbx, Scythe.fbx, Axe.fbx, Axe_Double.fbx, Axe_Small.fbx, Hammer_Double.fbx, Hammer_Small.fbx, Bow_Wooden.fbx, Bow_Golden.fbx, Bow_Evil.fbx, Shield_Round.fbx, Shield_Heater.fbx | Static FBX, no animations. Tier swaps by dye/material. Sword_Golden.fbx is a ready-made gold tier. Check weapons/LICENSE.txt before ship. |
| M10 Black Reeve kit | ADAPT | assets/models/quaternius/base/Superhero_Male_FullBody.gltf (body), assets/models/quaternius/outfits/Male_Ranger.gltf or Male_Peasant.gltf (base clothes) | Recolour outfit to black, add tabard and kettle helm via armor kit (code). Iron crown emblem is a small build. Human body has its own rig; animations from UAL1/UAL2. |
| M11 King Malrec | ADAPT | assets/models/quaternius/base/Superhero_Male_FullBody.gltf | Scale the male human body up for boss size. Black iron plate via armor kit. Iron crown and cloak are a build. |
| M12 branded orc rags | ADAPT | assets/models/quaternius/Orc_Male.glb, assets/models/quaternius/Orc_Female.glb | Orc body reused as is. Rags are a recoloured outfit. Chains and glowing brand rune are a build. Orc GLB has no animation in its name, so check the file in Godot. |
| M13 Gorged orc plate | ADAPT | assets/models/quaternius/Orc_Male.glb scaled x1.6 | Spiked plate and red emission veins are a build. Same orc body as M12. |
| M14 Ruuk extras | BUILD | none | Trophy chains and collector's hook have no pack match. Build on top of M13 body. |

Animations: UAL1_Standard.glb and UAL2_Standard.glb (assets/models/quaternius/anim/) are animation libraries, CC0 Quaternius. Use them for humanoid M10 to M14 and for the human bodies. The quadruped and insect models (M1 to M5, M8) have no animation source and need building.

## Packs found

- assets/models/quaternius/ root: Elf_Female.glb, Elf_Male.glb, Orc_Female.glb, Orc_Male.glb (humanoid bodies, anim status unknown from name).
- assets/models/quaternius/anim/: UAL1_Standard.glb, UAL2_Standard.glb (animation libraries).
- assets/models/quaternius/base/: Superhero_Female_FullBody.gltf, Superhero_Male_FullBody.gltf, plus base/hair/ (Eyebrows, Hair_* variants, textures).
- assets/models/quaternius/outfits/: Female_Peasant, Female_Ranger, Male_Peasant, Male_Ranger (.gltf with textures).
- assets/models/quaternius/buildings/: Bell_Tower, Blacksmith, House_1-4, Inn, Mill, Sawmill, Stable (.fbx). Not relevant to M1-M14.
- assets/models/quaternius/nature/: trees, bushes, grass, rocks, plants, mushrooms (.gltf). No animals. Not relevant.
- assets/models/quaternius/props/: Anvil, Barrel, Crate, Lantern, Torch, Workbench, Dummy and similar (.gltf). Not relevant.
- assets/models/weapons/: 25 FBX weapons and shields (Preview.png, LICENSE.txt). Used for M9.
- assets/models/dragon/: drago.glb (dragon) with CREDITS.md. Not in scope.
- No rodent, bird, canine, boar, arachnid, crab, or wraith packs found.
