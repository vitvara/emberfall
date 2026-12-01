# Rigging and attaching big pauldrons on a skinned character, and keeping them from clipping (Godot 4.x, Unreal-style humanoid skeleton)

Scope: how to attach large rigid shoulder armour to the Quaternius Universal Base Characters (UE-Mannequin-style skeleton), animated with the Universal Animation Library (UAL) clips, in this project's Godot 4.7 build. The notes cover the attachment options, what shipped games do, the Godot modifier nodes available, and the animation-side fixes.

Local facts checked in this repo (2026-11-30). These come from the project files, not the web.
- The project runs Godot **4.7** with the **Mobile** renderer (`config/features=PackedStringArray("4.7", "Mobile")` in `/Users/grid/Documents/gamerpg/project.godot`).
- The Quaternius skeleton (`/Users/grid/Documents/gamerpg/assets/models/quaternius/base/Superhero_Male_FullBody.gltf`) has **65 joints and no twist or helper bones**. The arm and shoulder chain is `spine_03 → clavicle_l/r → upperarm_l/r → lowerarm_l/r → hand_l/r`, and the head chain is `spine_03 → neck_01 → Head`. Only the male file was checked; the female file is assumed to match.
- The project already uses `BoneAttachment3D` (`scripts/visuals/char_model.gd:547`, `scripts/visuals/char_kit.gd:118`) and a custom `SkeletonModifier3D` (`scripts/visuals/hero_ik.gd`), so both attachment styles are already in the codebase.

---

## Q1. The options compared: (a) rigid attachment to one bone, (b) constant blended skin weights, (c) a helper bone driven between clavicle and upper arm, (d) partially skinned pads, (e) spring bones for hanging lames

### Takeaway
The best-documented approach for a hard, rigid pad is **(c)**: give the pad its own bone, weight the pad 100% to it (or hang a rigid mesh on it), and drive that bone with a fraction of the arm's rotation. The fraction can also be made non-linear as the arm rises. Option (a) on `upperarm` drives the pad into the head and neck on overhead swings. Option (a) on `clavicle` lets the arm poke through the pad. Option (b) bends a rigid plate. Option (d) suits stiff leather. Option (e) is only for dangling lames and tassets.

### Cited Findings
- **The dedicated-bone recipe (Polycount, Eric Chadwick):** "Usually a separate bone is added for hard items like this. Link the pad's bone to the upper arm bone, and weight the pad 100% to the pad bone. Also exclude the pad bone from the rest of the model. Then you can animate this bone independently, as needed." — [Polycount: How do I rig shoulder armor](https://polycount.com/discussion/226657/how-do-i-rig-shoulder-armor). This quote came from the search index; a direct fetch returned HTTP 403.
- **Partial skinning for semi-rigid pads (same reply):** "If the pad is made of stiff leather, so maybe it deforms a little, then you can partially weight one end of it to the upper arm bone. Or if the budget allows, use a 2nd dedicated bone." — [Polycount](https://polycount.com/discussion/226657/how-do-i-rig-shoulder-armor)
- **Unreal's documented anti-clipping fix is a driven pad bone.** The Bone Driven Controller page uses the arm bone as Source and the **shoulder pad bone** as Target. The node is used "to avoid the geometry intersection when no motion occurs on the shoulder pad bone." Its options are a multiplier or driving curve, remap, the modes Add to Input / Replace Component / Add to Reference Pose, and Alpha. — [Epic: Bone Driven Controller](https://dev.epicgames.com/documentation/unreal-engine/animation-blueprint-bone-driven-controller-in-unreal-engine)
- **A pad on the wrong bone, and why a fixed fraction is not enough:** In a 2024 Blender Artists thread, the shoulder armour had been constrained to the upper arm instead of the shoulder bone. The fix was an extra bone for the armour constraint. The author found that "the shoulder pauldrons need to move in a non-linear fashion in relation to the arm, otherwise they would clip." He ended up using a driver on the constraint influence: about **0.195 with the arm lowered and 0.595 with it raised**, computed from an `MCH-pauldron_control` bone that follows the arm's height (`0.195 + 0.4 * (zPos - 1.091) / 1.639`). He reported it "works well over a reasonable range of motion" and still planned to move the pad's "hinge" so it seats better. — [Blender Artists: Help with a pauldron rig](https://blenderartists.org/t/help-with-a-pauldron-rig/1546417)
- **Partial-influence rotation constraints can flip.** A Blender user reports that at 0.4 influence, Copy Rotation jumps when the source crosses ±180°: it applies 72°, then suddenly −72°. The suggested fix is to "sandwich another bone in" rather than stack the constraint on an IK bone. — [Blender Artists: Bone copy rotation glitch](https://blenderartists.org/t/bone-copy-rotation-glitch/1497006). This was read from a search summary, not fetched in full.
- **Physics on pad bones (Unreal):** An older Epic Answers post describes giving the pads bones, adding a physics asset for the body, and simulating the pad bones from Blueprint. — [Epic Answers 275914](https://answers.unrealengine.com/questions/275914/view.html). This was read from a search summary only.
- **Godot's spring bones are meant for hair, cloth and tails.** `SpringBoneSimulator3D` is "used to wiggle hair, cloth, and tails" and "attempts to return the original pose after modification". Chains run from a root bone to an end bone, and Y-shaped branches are not supported. — [Godot 4.4 docs: SpringBoneSimulator3D](https://docs.godotengine.org/en/4.4/classes/class_springbonesimulator3d.html)
- **Our skeleton has no twist bones** (local check above). Twist-bone-based fixes would therefore require adding bones. In UE skeletons, twist bones normally exist per limb segment (upper arm, forearm, thigh, calf). — [Reallusion issue tracker: twist bone hierarchy in UE skeletons](https://www.reallusion.com/FeedBackTracker/Issue/Inconsistent-twist-bone-hierarchy-in-Unreal-Engine-skeletons). This was read from a search summary only.

### Inferences
- **(a) Rigid on `upperarm` (BoneAttachment3D):** The plate never deforms and costs almost nothing. But it rotates fully with the arm. On the overhead swings measured in Q4 (upper arm within about 15° of torso-up), a big pad on the upper arm swings up into the ear, neck and head. It also lifts away from the deltoid and opens a gap on top of the shoulder. This matches the "constrained to the upper arm" failure in the Blender thread.
- **(a) Rigid on `clavicle`:** The pad stays near the torso and never reaches the head. But on any big raise, the upper arm, and any arm armour, rotates out through the underside of the pad. The pad also "floats" because it does not follow the deltoid. The clavicle in UAL moves only about 5–10° in most clips and up to about 29° in sword combos (Q4), which is too little to carry the pad clear of the arm.
- **(b) Constant 50/50 clavicle/upper-arm skin weights:** Linear blend skinning averages the two bone transforms per vertex. When the bones differ by a large angle, a rigid plate bends, shears and shrinks toward the joint, and the metal visibly goes rubbery. This works for cloth and leather, but a "big heavy plate" in WoW style reads wrong. It is also the same cost and setup as (c) without the rigidity, so (c) dominates it.
- **(c) Helper bone parented to the clavicle that takes a fraction k of the upper arm's rotation:** The plate stays perfectly rigid because it has one bone with 100% weight. The pad follows the arm "half-way", like a real pauldron hinged at the shoulder. k can be constant (about 0.3–0.6) or driven by arm elevation, as in the Blender thread's 0.195→0.595. This is the approach both the Unreal docs and the Polycount answer describe. A quaternion slerp in a Godot modifier avoids the ±180° Euler wrap flip reported in Blender.
- **(d) Inner edge skinned, outer plate rigid:** Use this for leather, scale or mail mantles. The inner flap tracks the body and closes the gap at the neck and collar, while the outer plate stays on a rigid bone. It needs a body-skinned mesh plus a helper bone, so it is mostly (c) plus skin weights on a few inner rows.
- **(e) Spring bones:** These fit hanging lames, tassets, fur trim, chains and tabards under a rigid pad, not the main plate. A spring-driven main plate would wobble and still clip. A combination is possible: the main plate on helper bone (c), with lames as short spring chains parented under that helper bone.

### Gaps
- I found no measured comparison (images or metrics) of (a)–(e) on one character. The pros and cons above are inferred from the forum and documentation evidence plus how linear blend skinning works.
- The original Polycount thread could not be fetched (403), so only Eric Chadwick's reply, quoted via the search index, is available.

---

## Q2. How shipped games handle it (WoW, MMOs, Unreal games, GDC talks)

### Takeaway
Primary technical sources are scarce. The pattern that can be documented is: **WoW** treats shoulderpads as separate models placed at **attachment points** on the character, and **Unreal** documents a **driven shoulder-pad bone** to stop intersection. Big customisation games (Destiny, Rumbleverse) rely on pipeline tooling and review tools to catch clipping between gear combinations. No GDC talk dedicated to the "pauldron problem" was found.

### Cited Findings
- **WoW (M2 format):** Attachments are "Special parts of the models where things like helmets, shoulderpads, gloves, weapons or boots can be attached." — [WotLK dev wiki: M2 theory](https://wotlkdev.github.io/wiki/theory/m2)
- **WoW attachment IDs are per-model conventions.** In a WoW-modding thread, one answer says "The attachment id to use is dependent on the model". The same answer says the wowdev.wiki table "just lists the most common uses for each ID". — [WoW modding archive thread 95510](https://elijahketchersid.com/forums/thread-95510.html)
- **WoW's newer, larger shoulders clip with weapons sheathed on the back.** A player says shoulders since about Legion have grown and now "swallow" sword hilts and axe shafts. Heritage shoulders are cited as clipping, along with belt and shoulder clipping on female Lightforged. No Blizzard reply appears in the thread. — [Blizzard forums: Let's talk about shoulder armor and clipping](https://us.forums.blizzard.com/en/wow/t/lets-talk-about-shoulder-armor-and-clipping/1559036)
- **Unreal:** The official AnimGraph example drives a **shoulder pad bone** from the arm bone to avoid intersection (details in Q1). — [Epic: Bone Driven Controller](https://dev.epicgames.com/documentation/unreal-engine/animation-blueprint-bone-driven-controller-in-unreal-engine)
- **Unreal / MetaHuman caution:** In one forum report, adding unskinned helper bones to a MetaHuman broke its RBF-driven upper-arm bones, and removing them fixed it. Epic staff said helper bones must be added through the DNA. — [Epic forums](https://forums.unrealengine.com/t/adding-bones-to-a-metahuman-skeletal-mesh-breaks-the-skin-clusters-of-the-lower-lods/2847058). This was read from a search summary only.
- **Destiny (GDC 2014, "Building Customizable Characters for Bungie's Destiny"):** The talk presents a pipeline for a modular armour system. A write-up says the team built a viewer, "Mantini", to view armour combinations and check for technical issues "like clipping between gear". — [GDC Vault](https://gdcvault.com/play/1020412/Building-Customizable-Characters-for-Bungie); [Game Developer write-up](https://gamedeveloper.com/design/video-building-customizable-characters-for-i-destiny-i-). This was read from a search summary only.
- **Rumbleverse (GDC):** The talk covers a character and accessory system built for maximum customisation "without resulting in broken or unappealing combinations". — [GDC Vault: Building Champions — Character Art Pipeline](https://gdcvault.com/play/1028979/Building-Champions-Character-Art-Pipeline). This was read from a search summary only.

### Inferences
- WoW-style pauldrons are best modelled as **rigid, swappable, per-side models placed at a shoulder attachment**, with per-race or per-body offsets. That fits Godot's BoneAttachment3D or a helper bone. The weak point is the bone the attachment follows (Q1). Big modern WoW shoulders accept some clipping, judging by the player complaints.
- For a game with swappable gear, a **"wardrobe viewer" test scene** is cheap insurance: every shoulder × chest × race, played through the worst-case clips from Q4. This mirrors Destiny's Mantini.

### Gaps
- **WoW details not verified:** wowdev.wiki returned 403. From background knowledge only (unverified): the attachment IDs for ShoulderRight/ShoulderLeft are 5/6; shoulders became separate left and right models; and since patch 9.1.5 players can transmog the two shoulders independently. Which bone the shoulder attachment rides on (upper arm, clavicle or a dedicated bone) could not be confirmed.
- **FFXIV, ESO, GW2, Lost Ark, Diablo, Warhammer (Space Marine 2, Total War, Darktide):** Only player forum complaints turned up: floating or clipping shoulders in FFXIV, and a GW2 player claiming Charr/Norn shoulders sit on a shared "framework" so pieces can be swapped. No developer-authored technical source was found.
- **Paragon / UE5 sample characters:** I could not confirm whether Paragon heroes such as Sevarog or Greystone use dedicated shoulder-pad bones. The UE5 Manny/Quinn skeleton has twist and IK bones but no armour bones, which is consistent with our Quaternius copy lacking them.
- No GDC talk or tech-art article specifically on pauldron clipping was found.

---

## Q3. Godot 4 specifics: BoneAttachment3D, SkeletonModifier3D and the constraint modifiers, SpringBoneSimulator3D, adding helper bones, performance

### Takeaway
Godot 4.5 and later (we are on 4.7) has everything needed for option (c) without custom maths. `CopyTransformModifier3D` (rotation only, relative + additive, with `amount` < 1) or a small custom `SkeletonModifier3D` can drive a helper bone from `upperarm_*`, and the rigid pad mesh follows that bone. `SpringBoneSimulator3D` (4.4+) handles lames. Avoid `BoneAttachment3D.override_pose` together with modifiers.

### Cited Findings
- **Version timeline** (Tokage's 4.6 article): LookAtModifier3D and RetargetModifier3D came in 4.4. BoneConstraint3D and its children AimModifier3D, ConvertTransformModifier3D and CopyTransformModifier3D came in 4.5. TwoBoneIK3D, ChainIK3D, SplineIK3D, FABRIK3D, CCDIK3D, JacobianIK3D, BoneTwistDisperser3D and LimitAngularVelocityModifier3D came in 4.6. In 4.6, BoneConstraint3D can also reference **Node3D** objects, not only bones. — [Godot blog: Inverse kinematics returns to Godot 4.6](https://godotengine.org/article/inverse-kinematics-returns-to-godot-4-6/)
  - **Two version conflicts:**
    - The article summary attributed SpringBoneSimulator3D to 4.5, but a [Godot 4.4 docs page for SpringBoneSimulator3D](https://docs.godotengine.org/en/4.4/classes/class_springbonesimulator3d.html) exists, so it is available from **4.4**.
    - The same summary put the SkeletonModifier3D base class in 4.4, but the [SkeletonModifier3D design article](https://godotengine.org/article/design-of-the-skeleton-modifier-3d/) belongs to the **4.3** cycle. Treat 4.3 as the origin of the base class. None of this matters for a 4.7 project.
- **How SkeletonModifier3D works:** Modifiers run after the AnimationMixer, **in child order** under the Skeleton3D. `influence` is blended by Skeleton3D, so custom code should apply the full effect. The custom hook is `_process_modification()`, and `modifier_callback_mode_process` can be set to Physics. Results are **temporary**: "The modification by SkeletonModifier3D is immediately discarded after it is applied to the skin." To read final poses, use `Skeleton3D.skeleton_updated`, `SkeletonModifier3D.modification_processed` or `AnimationMixer.mixer_applied`. — [Godot blog: Design of the Skeleton Modifier 3D](https://godotengine.org/article/design-of-the-skeleton-modifier-3d/)
- **BoneConstraint3D (4.5):** Each indexed setting has an **apply bone** (the bone modified), a **reference bone** (read only) and an **amount** (`set_amount(index, amount)`). The docs do not explain how amount blends. — [Godot 4.5 docs: BoneConstraint3D](https://docs.godotengine.org/en/4.5/classes/class_boneconstraint3d.html)
- **CopyTransformModifier3D (4.5):** Copies position, rotation and/or scale from the reference bone to the apply bone, with per-axis enable and invert flags.
  - `relative`: "the extracted and applying transform is relative to the rest".
  - `additive`: "the processed transform is added to the pose of the current apply bone".
  - Four modes result: relative+additive, relative+non-additive, absolute+additive, and absolute replace.
  - With one enabled rotation axis the roll of that axis is kept; with two, the roll of the disabled axis is discarded.
  - Source: [Godot 4.5 docs: CopyTransformModifier3D](https://docs.godotengine.org/en/4.5/classes/class_copytransformmodifier3d.html)
- **ModifierBoneTarget3D (4.5):** "The functionality is similar to BoneAttachment3D, but this node adopts the SkeletonModifier3D cycle". It "is intended to be used as another SkeletonModifier3D's target." — [Godot 4.5 docs: ModifierBoneTarget3D](https://docs.godotengine.org/en/4.5/classes/class_modifierbonetarget3d.html)
- **BoneAttachment3D (4.7 docs):** Its properties are `bone_name`, `bone_idx`, `override_pose`, `use_external_skeleton` and `external_skeleton`. When `override_pose` is false it "will always be set to the bone's transform", and `on_skeleton_update()` repositions it on each skeleton update. Warning: override "may cause unintended behavior when used at the same time with SkeletonModifier3D", because it works "interruptively in the skeleton update process using signals due to the old design." — [Godot docs: BoneAttachment3D](https://docs.godotengine.org/en/stable/classes/class_boneattachment3d.html)
- **One-frame trailing:** Users report BoneAttachment3D or bone-reading nodes lagging a frame because they update after the skeleton pose is computed. The suggested fixes are to update attached nodes from `skeleton_updated` or to copy bone transforms directly. — [Godot forum: BoneAttachment3D trailing behind](https://forum.godotengine.org/t/boneattachment3d-trailing-behind-why/112929); [Godot forum: modifier callback mode](https://forum.godotengine.org/t/help-me-understand-skeleton3d-modifier-callback-mode-how-to-get-accurate-bone-position-in-the-process-physics/135842). Both were read from search summaries only.
- **BoneTwistDisperser3D (4.6):** Spreads an end bone's twist across its parent bones without moving any joint's global position. Its modes are even, weighted and custom. Before 4.6 this needed a complex ConvertTransformModifier3D setup "that could only be handled by advanced users." — [Godot 4.6 docs: BoneTwistDisperser3D](https://docs.godotengine.org/en/4.6/classes/class_bonetwistdisperser3d.html); [Godot blog 4.6 IK](https://godotengine.org/article/inverse-kinematics-returns-to-godot-4-6/)
- **SpringBoneSimulator3D settings** ([Godot docs: SpringBoneSimulator3D](https://docs.godotengine.org/en/stable/classes/class_springbonesimulator3d.html)):
  - **Chains:** Each chain runs from a root bone to an end bone. If root and end are the same bone, `set_extend_end_bone()` is needed.
  - **Per-chain parameters:** stiffness (0 means it never returns to pose), drag, gravity (non-zero means it never fully returns to pose), radius and external force. Each can be shaped by a Curve, or set per joint with individual config.
  - **Collisions:** Colliders are child `SpringBoneCollision3D` nodes and do not use PhysicsServer3D.
  - **Rotation axis:** Each joint can be limited to one axis, making it a hinge.
  - **Performance:** `mutable_bone_axes = false` "increases performance slightly" but then ignores pose changes made by earlier modifiers.
  - **Caveats:** Don't scale the simulator, the Skeleton3D or its bones. Call `reset()` after sudden pose jumps.

### Inferences
- **Recommended Godot 4.7 build of option (c):**
  1. Add bones `pauldron_l/r` as **children of `clavicle_l/r`**, with the head at the top of the shoulder (over the upper-arm head, slightly up and out), either in Blender before export or at runtime with `Skeleton3D.add_bone()` + `set_bone_parent()` + `set_bone_rest()`. The UAL clips have no tracks for these bones, so they sit at rest relative to the clavicle until a modifier drives them; animation retargeting is unaffected because tracks are matched by bone name.
  2. Under the Skeleton3D, add a `CopyTransformModifier3D` with apply = `pauldron_*`, reference = `upperarm_*`, copy rotation only, **relative = true, additive = true**, and `amount` about 0.4.
  3. Hang the rigid pad on `pauldron_*`, either as a MeshInstance3D under a BoneAttachment3D (no override) or skinned 100% to that bone.
  - The amount-based blend is presumably a quaternion slerp, so it should not show Blender's ±180° Euler flip. Verify in the editor.
- **For the non-linear "lift as the arm rises" behaviour** from the Blender thread, a **~30-line custom `SkeletonModifier3D`** (the project already has `hero_ik.gd` as a template) is simpler than chaining constraint nodes. In `_process_modification()`:
  - Read `upperarm_*` elevation relative to `spine_03`.
  - Set `k = remap(elevation, low→high, 0.2→0.6)`.
  - Slerp the pad bone's rotation toward the upper arm's by k.
  - Add a small up/out translation as the arm rises.
  - Clamp the result so the pad's inner edge stays out of a "keep-out" cone around `neck_01`/`Head`.
  - Place this modifier **after** any IK modifier (`hero_ik.gd`) in child order so it sees the final arm.
- **A no-new-bones variant:** On `skeleton_updated`, compute the pad transform from the `clavicle` and `upperarm` global poses and set a plain Node3D. BoneConstraint3D's 4.6 Node3D references work the other way (Node3D as reference, bone as target), so they cannot drive a Node3D. This avoids touching the shared skeleton or skin but brings the one-frame-lag caveats above.
- **Performance:** There are no official benchmarks. One constraint or modifier per side means a few quaternion operations per character per frame, which is negligible next to skinning. The real cost on the Mobile renderer is **draw calls**: a separate pad MeshInstance3D per side adds 2 draw calls per hero. Merging both pads into one skinned mesh on the body skeleton (100% weights to `pauldron_l/r`) keeps it at 1.
- **`override_pose` stays false.** The project uses SkeletonModifier3D (hero_ik.gd), so the pad should be driven through the modifier stack, not by a BoneAttachment3D overriding the bone.

### Gaps
- The docs do not say whether a non-override BoneAttachment3D reflects the **post-modifier** pose. Because `on_skeleton_update` runs on skeleton update, it very likely does, but this needs an in-engine check. The quick test: drive `pauldron_l` with a modifier and confirm a BoneAttachment3D on it follows.
- The ConvertTransformModifier3D and AimModifier3D class pages were not fetched, so their exact property lists are not covered here.
- There are no published per-modifier CPU timings for Godot 4.5–4.7.

---

## Q4. Animation-side fixes: limiting arm raise, scaling and tilting pads, pivot placement, keeping a gap

### Takeaway
The UAL clips really do raise the sword arm almost straight overhead (within about 15° of torso-up in the sword combos), and the clavicle shrugs up to about 29°. No attachment choice alone will keep a large pad off the head in those frames. Combine a fractional helper bone (Q1c) with good pivot placement (hinge at the top of the shoulder), outward tilt and a small gap above the deltoid. Then either accept minor clipping in the few extreme frames or soften those clips.

### Cited Findings
- **Measured arm elevation in the UAL clips (local measurement, right arm):**
  - **Method:** Script `/private/tmp/claude-501/-Users-grid-Documents-gamerpg/ede81df1-f3cb-46c7-8180-821266f1b3f6/scratchpad/anim/arm_raise2.py`, run over `/Users/grid/Documents/gamerpg/assets/models/quaternius/anim/UAL1_Standard.glb` and `/Users/grid/Documents/gamerpg/assets/models/quaternius/anim/UAL2_Standard.glb` (43 clips each).
  - **Metric:** The minimum angle between the `upperarm_r → lowerarm_r` direction and the torso-up axis (`spine_03 → neck_01`), measured in `spine_03` space. 0° means straight up beside the head, 90° is horizontal (T-pose reads 90.0°), and 180° is straight down.
  - **Overhead (worst cases):** Sword_Regular_Combo / Sword_Regular_B / Sword_Dash reach **14.6°** with clavicle deviation up to 29.0°. Swim_Fwd_Loop reaches 15.9°, Zombie_Scratch 19.0°, Push_Loop 27.7°, Melee_Hook 34.2° and Sword_Heavy_Combo 39.7°.
  - **High:** Death01 49.2°, Pistol_Aim_Up 59.2°, OverhandThrow 60.2°, Punch_Cross 62.1°, Sword_Attack 65.5°, Sword_Regular_C 66.3° and Sword_Regular_A 68.1°.
  - **Core locomotion and casting stay low:** Idle_Loop 158.4°, Walk_Loop 150.3°, Jog_Fwd_Loop 134.7°, Sprint_Loop 134.3°, Spell_Simple_Shoot 153.9° and Sword_Idle 154.1°.
  - **Clavicle:** Its deviation from rest is about 5–10° in most clips and 17–29° in sword combos and aiming clips.
  - Only the right arm was measured; the left (shield or off-hand) arm was not.
- **Hinge placement matters.** Even after driving the influence, the Blender thread author still had to move the pad's "hinge" so it seats into the arm. — [Blender Artists: Help with a pauldron rig](https://blenderartists.org/t/help-with-a-pauldron-rig/1546417)
- **Non-linear following beats a fixed ratio.** Influence went from 0.195 (arm down) to 0.595 (arm up). — [Blender Artists](https://blenderartists.org/t/help-with-a-pauldron-rig/1546417)
- **Hand-animating the pad bone is an option.** In the Polycount recipe the pad bone can be animated "independently, as needed", for example keyed per clip. — [Polycount](https://polycount.com/discussion/226657/how-do-i-rig-shoulder-armor)
- **Combination testing as a production fix:** Destiny's "Mantini" viewer was used to check gear combinations for clipping. — [Game Developer write-up of Bungie GDC 2014](https://gamedeveloper.com/design/video-building-customizable-characters-for-i-destiny-i-). This was read from a search summary only.

### Inferences
- **Pivot:** Put the pad bone's origin at the **top of the shoulder joint** (above the upper-arm head, roughly at the acromion), not at the clavicle root or the elbow side. Rotating about that point lets the pad's outer rim lift with the arm while its inner (neck-side) edge barely moves, which is what keeps it out of the neck.
- **Shape and tilt:** Model the plate with its **inner edge cut back or flared outward** and the whole pad **tilted outward about 10–20°**. Leave a **visible air gap of about 1–3 cm** (game scale) above the deltoid so the 5–10° clavicle shrug in idle and walk never makes contact. The head-side clearance is what fails at 15° elevation, so a WoW-style "big heavy" pad should get its mass from **outward and downward** extent, not from height near the ear.
- **Scale per body:** The Superhero, regular and teen proportions, and the Human and Elf races, need per-body pad offset and scale, the same per-model attachment offsets WoW uses. Store them as a small table keyed by body or race, alongside the existing boots template approach.
- **Clip-side options, cheapest first:**
  1. Accept clipping in the few overhead frames. They are fast sword strikes, where motion hides it.
  2. Add a per-clip curve or animation track on `pauldron_*` for the worst clips: Sword_Regular_Combo/B, Sword_Dash, Zombie_Scratch, Melee_Hook and Sword_Heavy_Combo.
  3. Clamp `upperarm` elevation with a post-animation modifier while heavy pauldrons are equipped. This changes the gameplay animation look, so it is the least preferred.
  4. Tune the driven-k curve so the pad rotates further (k about 0.6–0.7) only above about 60° elevation.
- **Regression set:** Use the clips listed above, plus Idle_Loop, Walk_Loop, Jog_Fwd_Loop and Spell_Simple_Shoot (common, low raise), and Pistol_Aim_Up and OverhandThrow (mid-high raise).

### Gaps
- There is no external source with numeric guidance (degrees of tilt, gap size, k values) beyond the single Blender example. The numbers in Inferences are starting points to tune visually, not sourced values.
- The left arm and the female skeleton were not measured.
