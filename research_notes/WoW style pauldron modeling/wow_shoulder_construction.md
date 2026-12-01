# How World of Warcraft builds, textures and attaches shoulder armour (classic → modern)

Scope note: these notes are for learning the technique so the team can make original pauldrons in the same genre. They describe data layouts and rendering behaviour as documented by the format-research community and open-source viewers. They do not cover, and should not be used for, extracting or reusing Blizzard assets.

Source-access note: wowdev.wiki (the main community format wiki) returned HTTP 403 to every automated fetch, including archive.org. Format facts below therefore come from wowdev's own machine-readable repositories (WoWDBDefs, pywowlib) and from the source code of the open-source viewers WoW Model Viewer (WMV) and wow.export. These implement the wowdev documentation and are at least as precise, but all of it is community reverse-engineering, not Blizzard documentation. Blizzard has published almost nothing about how its armour is built.

Reference screenshot (read for this task): an oversized, dark gunmetal dome on each shoulder with darker painted segment lines and soft painted highlights. A thick, flat, copper/red-brown band runs around the outer edge, with a lighter painted top bevel and a darker underside. A raised red plate stands toward the neck like a collar. Spikes and red-and-silver banding on the chest are painted onto the body texture. The look fits vanilla-era tier plate. The domes clearly float above and outside the body silhouette.

---

## Q1. Are shoulders separate models on attachment points? Which bone, rigid or not, left/right handling, per-race/sex scaling

### Takeaway
Yes. In every era a shoulder item is two separate, rigid M2 models, one per side. The client places each model at the character model's attachment point **ShoulderRight (ID 5)** or **ShoulderLeft (ID 6)**. An attachment is a bone index plus a position offset, and the attached model takes that bone's full transform. In classic, the item record named the two model files (`lshoulder_*` / `rshoulder_*`) directly. From the Legion-era data layout on, it names a "model resource" that resolves to per-race, per-sex, per-side files via ComponentModelFileData (`PositionIndex` 0/1 = the two sides). Per-race fit comes from each race model's own attachment bone and offset, plus optional race-specific shoulder files in modern data.

### Cited Findings
**Attachment points (M2 format)**
- The M2 attachment ID list starts: 0 Shield/MountMain, 1 HandRight, 2 HandLeft, 3 ElbowRight, 4 ElbowLeft, **5 ShoulderRight, 6 ShoulderLeft**, 7 KneeRight, 8 KneeLeft, 9 HipRight, 10 HipLeft, 11 Helm, 12 Back, **13 ShoulderFlapRight, 14 ShoulderFlapLeft**, 15 ChestBloodFront … and later **51 AlteredShoulderR, 52 AlteredShoulderL**, 53 BeltBuckle, 57 Backpack — [pywowlib m2_enums.py (wowdev)](https://github.com/wowdev/pywowlib/blob/master/enums/m2_enums.py)
- The M2Attachment struct is `id` (uint32), `bone` (uint16, "attachment base"), `unknown` (uint16), `position` (vec3, "relative to bone; Often this value is the same as bone's pivot point"), and `animate_attached` (an M2Track<bool>: "whether or not the attached model is animated when this model is … default is true") — [pywowlib m2_format.py](https://github.com/wowdev/pywowlib/blob/master/file_formats/m2_format.py)
- WMV renders an attached model by multiplying in the parent bone's full animated matrix and then translating by the attachment position: `glMultMatrixf(model->bones[bone].mat); glTranslatef(pos.x, pos.y, pos.z);`. The pad is therefore a rigid child of one bone, not skinned to the body — [WMV ModelAttachment.cpp](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/ModelAttachment.cpp)
- WMV names attachments 13/14 `ATT_RIGHT/LEFT_SHOULDER_HORIZONTAL` and 51/52 `ATT_ALTERED_SHOULDER_R/L`. Its key-bone enum lists `BONE_LSHOULDER // 2, ShoulderL: Left Shoulder / deltoid area` and `BONE_RSHOULDER // 3` — [WMV wow_enums.h](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/wow_enums.h)
- One modding forum notes that attachment offsets are added on top of the model's origin point, so a wrong Z offset on a helmet bone can push it far above the head. This is from a search snippet; the thread was not read in full — [elijahketchersid.com WoW modding archive, thread 7](https://elijahketchersid.com/forums/thread-7.html)
- Players describe only helmets and shoulders (later also belts) as real 3D item models. Other armour slots are textures painted onto body regions plus geoset toggles: "The _only_ armor pieces in WoW that even have models are hats and shoulders." This is a 2014 player post, but it matches the data layout below — [MMO-Champion thread 1550402](https://www.mmo-champion.com/threads/1550402-1-000-000-Poly-models-wearing-gear-made-of-12-and-a-half-polygons/page3); also [ZeWorkshop: Recreating WoW's character textures in Unity (2018)](https://zeworkshop.wordpress.com/2018/10/24/recreating-world-of-warcrafts-character-textures-in-unity/) ("Helmets, shoulders and belt buckles are separate models", with their own textures, "attached to the right bone").

**Left/right handling**
- Classic data: the ItemDisplayInfo layout used by builds 0.x–3.x (vanilla, TBC and Wrath) has `ModelName[2]`, `ModelTexture[2]`, `InventoryIcon[2]`, `GeosetGroup[3]`, `Flags`, `SpellVisualID`, `GroupSoundIndex`, `HelmetGeosetVisID[2]`, `Texture[8]` (body-region textures), `ItemVisual` and `ParticleColorID`. A shoulder display therefore carries two model names and two textures, one per side — [WoWDBDefs ItemDisplayInfo.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ItemDisplayInfo.dbd)
- Classic shoulder model files come as separate left and right files, e.g. `l/rshoulder_plate_d_02.m2` for "Dawnbringer Shoulders" in WMV's Classic notes, and paths such as `item/objectcomponents/shoulder/rshoulder_plate_raidwarrior_c_01.m2` — [WMV docs: classic-beta equipment fixes](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/docs/classic-beta/equipment-and-blood-elf-fixes.md); [BluFis/WowWithUnity file paths](https://github.com/BluFis/WowWithUnity)
- Modern data (layouts from 7.3.5/8.0.1 on): ItemDisplayInfo no longer stores file names. It holds `ModelResourcesID[2]`, `ModelMaterialResourcesID[2]`, `ModelType[2]` (10.2.7+), `GeosetGroup[4→6]` and `AttachmentGeosetGroup[4→6]`. `ModelResourcesID` links to ModelFileData (`FileDataID`, `Flags`, `LodCount`, `ModelResourcesID`) — [WoWDBDefs ItemDisplayInfo.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ItemDisplayInfo.dbd); [ModelFileData.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ModelFileData.dbd)
- ComponentModelFileData has `ID` (FileDataID), `ClassID`, `GenderIndex`, `PositionIndex` and `RaceID`. One model resource can therefore list several files, each tagged with race, sex, class (used for Demon Hunter variants) and side. WoWDBDefs documents it from build 7.3.0 (Legion) onward and in the Classic re-release clients (1.13+). Its exact first patch was not verified — [WoWDBDefs ComponentModelFileData.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ComponentModelFileData.dbd)
- WMV picks the shoulder file for a character with a fallback chain: exact race and sex first, then the race's fallback model race, then `RaceID = 0` (any race). It orders by GenderIndex so sex-specific files beat generic ones. For sides, a code comment says: "It looks like shoulders are always in pairs, with PositionIndex values 0 and 1 … Noting this in case in the future it turns out this assumption isn't always right." The left file goes to `ATT_LEFT_SHOULDER` and the right file to `ATT_RIGHT_SHOULDER` — [WMV WoWItem.cpp](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/WoWItem.cpp)
- In modern data a shoulder item also drives a body geoset: WMV sets `itemGeosets_[CG_GEOSET2600] = 1 + geosetGroup[0]` with the comment "Shoulder: {geosetGroup[0] = 2601}". pywowlib lists geoset group 26xx as "Shoulders", marked "Legion/BFA/SL +" — [WMV WoWItem.cpp](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/WoWItem.cpp); [pywowlib m2_enums.py](https://github.com/wowdev/pywowlib/blob/master/enums/m2_enums.py)
- Since patch 9.1.0 (2021-06-29), "Each shoulder can now be transmogrified separately", so the two sides can come from different items. This is the warcraft.wiki.gg changelog as quoted in a search snippet — [warcraft.wiki.gg Transmogrification](https://warcraft.wiki.gg/wiki/Transmogrification). Players reported in 10.2.6 that for some items the per-side option still acts as one unified appearance — [Blizzard forums, "Transmog each shoulder separately does not work on certain items"](https://us.forums.blizzard.com/en/wow/t/transmog-each-shoulder-separately-does-not-work-on-certain-items/1845112)
- WMV flips the front-face winding when it mirrors a model with a negative scale ("necessary when model is being mirrored or it appears inside-out"). Mirroring is a viewer feature here, not evidence that the client mirrors pads — [WMV WoWModel.cpp](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/WoWModel.cpp)

**Which bone / per-race fit**
- When the revamped (Warlords of Draenor) models launched, players reported that pads "were previously attached to the shoulders but now attach to the upper arm". Pads then followed the arm during the mount animation, exposed the shoulder, and floated "several inches" off Undead and male Draenei. These are player observations dated 2014-12-06; the Blizzard post they mention is not quoted — [MMO-Champion thread 1650865](https://www.mmo-champion.com/threads/1650865-Shoulder-positions-on-the-new-models-Please-fix)
- 2024 player analysis: Nightborne use the Night Elf rig but with narrower shoulders, so the Night Elf shoulder positions sit too far out. On female Worgen and Tauren the neck, hump and mane leave "little room on the shoulders for an armor anchor point", so pads float beside the shoulder and "has been enlarged to compensate". No Blizzard reply — [Blizzard EU forums, "Please fix the shoulder positions"](https://eu.forums.blizzard.com/en/wow/t/please-fix-the-shoulder-positions/514664)

### Inferences
- Since an attached pad takes the full bone matrix plus a per-race-model offset (`position`), each race/sex skeleton sets where and at what angle the same pad sits. Per-race size differences probably come from the attachment bone's rest transform and scale, and in modern data from race-specific files. This is inferred from the attachment math; Blizzard has not documented it.
- Shipping separate L and R files (rather than mirroring at runtime) lets artists make asymmetric pairs, such as a big pauldron on one side and a small cap on the other, at no engine cost. It also explains why separate per-side transmog was possible later.
- Indie recipe (Godot-style engine): put a `BoneAttachment3D` (or equivalent) on a dedicated shoulder/clavicle-follow bone, not the upper-arm bone. Give each race/body type its own local offset/rotation/scale for the socket. Load `pad_L` and `pad_R` as separate rigid meshes, which may be the same mesh mirrored at bake time.

### Gaps
- Which exact bone the classic (2004–2014) character models used for attachments 5/6 (a clavicle/"shoulder" bone vs the upper arm) could not be confirmed from a primary source. The only evidence is players contrasting old and new models.
- What attachments 13/14 (ShoulderFlap / "shoulder horizontal") and 51/52 (AlteredShoulder) are used for in-game was not found.
- What body geosets 2601/2602 actually show or hide was not found.
- Whether the classic client applied any explicit per-race scale factor to shoulder models (beyond the bone/attachment transform) was not found. wowdev.wiki was inaccessible.

---

## Q2. Polygon/triangle budgets and texture sizes (classic vs modern); developer/artist quotes

### Takeaway
No Blizzard source gives triangle counts or texture sizes for shoulder pieces in any era. The only official numbers cover whole character bodies. The WoD revamp took models "in some cases from less than 1,000 to over 5,000" polygons and "more than doubled" texture resolution. Community claims are about 256×256 for most gear textures from T6 (TBC) onward and 512×512 for some recent shoulders, with vanilla body skins at 256×256. Treat all shoulder-specific numbers as unverified.

### Cited Findings
- Blizzard (via press coverage of the revamped models) said polygon counts rose "in some cases going from less than 1,000 to over 5,000", with texture resolution more than doubled and more bones for animation/faces. Reported examples: gnome 956 → 5,408 polygons, dwarf 1,160 → 7,821 ("Most of it is in their beards"). These come from search snippets of gameskinny/Tentonhammer; GameSpot's article returned 403 — [GameSkinny: WoD updated character models](https://www.gameskinny.com/a4gii/warlords-of-draenor-updated-character-models); [Tentonhammer](https://www.tentonhammer.com/articles/new-character-models-and-game-impact); [warcraft.wiki.gg Updated character models](https://warcraft.wiki.gg/wiki/Updated_character_models)
- A 2014 player claimed the new models "are in the 6000 - 9000 range" (unmeasured) — [MMO-Champion 1550402](https://www.mmo-champion.com/threads/1550402-1-000-000-Poly-models-wearing-gear-made-of-12-and-a-half-polygons/page3)
- A 2018 player claimed: "Starting T6 standard gear texture's resolutions are 256x256 and 256x128", and that "quality and complexity of head, shoulder and belt models improved/increased over the time", mainly as "additional geometry on our raid sets", while "the rest of our equipment still reuses decade old models" — [MMO-Champion 2383465](https://www.mmo-champion.com/threads/2383465-Would-you-like-to-see-Wow-s-Vanilla-Wrath-items-updated-to-today-graphical-standard)
- A 2026 player claimed: "99% of shields uses a 256x256 texture image" and "some shoulderpads (at least recent ones) usually have a 512x512 texture resolution" (no Blizzard reply) — [Blizzard forums, shield textures thread](https://us.forums.blizzard.com/en/wow/t/texture-resolutions-of-shields-is-256x256-literally-why/2262378)
- Stock vanilla body skins are 256×256, and the base skin sets the atlas size for composited armour layers. This is from an issue on a private-client mod project — [GitHub jhinzuo2/benilla-twow issue #20](https://github.com/jhinzuo2/benilla-twow/issues/20)
- BLP textures must have power-of-two dimensions but need not be square (modding forum) — [WoWInterface archive](https://www.wowinterface.com/forums/archive/index.php/t-57076.html)
- A forum post says a Blizzard art challenge stated a 2,000 max poly count for WoW characters, and other posters doubted it (search snippet only) — [3DTotal forums](https://forums.3dtotal.com/showthread.php?t=48852)
- Blizzard character artist Yekaterina Bourykina (WoW characters, creatures, weapons) says in-game models are low poly though "many now are getting more mid-poly". She packs UVs tightly because "the textures will be shrunk down in-game so I can't waste space", texturing is "mostly hand-painted", and she bakes skylight/AO from the sculpt as a painting base. Her tools: 3ds Max/Maya, ZBrush, UVLayout, Topogun/xNormal, 3D Coat, Photoshop, Marmoset. On shoulders: "Not a fan of weird edge loops in the shoulder area, design better be worth it if it does." She also redrew a jacket concept without shoulder armour when the two didn't fit — [80.lv: Blizzard Artist on Building Better Characters](https://80.lv/articles/building-better-characters)
- Samwise Didier (Blizzard senior art director) on his career in 2019: "It's been a lot of shoulder pads and a lot of work." The article credits him with the series' oversized shoulders, hands and feet but gives no rationale in his own words — [Shacknews, 2019-05-14](https://www.shacknews.com/article/111727/samwise-didier-discusses-the-history-of-warcrafts-art)
- Modern WoD/BfA-era model-file data has `LodCount` per model file, so modern item models can ship LODs — [WoWDBDefs ModelFileData.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ModelFileData.dbd)

### Inferences
- If a whole classic character body was about 950–1,200 polygons (gnome/dwarf figures above), a classic shoulder pad had to be a small fraction of that. A few dozen to low hundreds of triangles per side is a plausible working budget for a vanilla-faithful pad. This is an inference, not a measured Blizzard figure; measure your own pieces against your own body mesh.
- A practical "classic" texture budget consistent with the community claims is one 256×256 (or 256×128) texture shared by the L/R pair, or 128-ish per side. A "modern" budget is about 512×512. Both are unverified for vanilla shoulders specifically.
- In the reference look, the silhouette (dome, flat rim flange, collar plate) carries the read. Detail such as segment lines and rivets lives in paint, which is how a low poly budget still reads as heavy plate.

### Gaps
- No primary source (GDC talk, BlizzCon art-panel transcript, Blizzard blog) with shoulder-specific triangle counts or texture sizes was found for any era. The BlizzCon 2013 character-model presentation itself was not retrieved.
- Shoulder-specific numbers could only be confirmed by measuring models in a viewer. That was deliberately not done, as it would mean handling Blizzard asset files.
- ArtStation portfolios of Blizzard armour artists (e.g. Natacha Nielsen's Blood Elf heritage armour, Antoine Dupuis's armour sets) returned 403 and could not be checked for tri counts.

---

## Q3. Classic vs modern texturing; emissive/glow and environment-map ("env" shine) layers

### Takeaway
Classic WoW armour is a hand-painted diffuse texture: lighting, highlights, bevels and segment lines are painted in, with no normal maps. The engine adds a "shine" through a second texture layer sampled with a view-dependent sphere/env-map coordinate. In the common armour shader combinations, the diffuse texture's alpha channel masks where that reflection appears (low alpha = metal that reflects). Glow is a separate unlit/additive mesh or texture layer, plus per-item visuals and particle effects referenced from ItemDisplayInfo. Modern gear keeps the same hand-painted base at higher resolution and with more geometry. No reliable source confirms normal maps on WoW armour.

### Cited Findings
**Env-map "shine" mechanism (as implemented by open-source renderers)**
- M2 vertex-shader variants include `Diffuse_Env`, `Diffuse_T1_Env`, `Diffuse_Env_T1`, `Diffuse_Env_Env`, `Diffuse_T1_Env_T1`, `Diffuse_T1_Env_T2` and `Diffuse_EdgeFade_Env`. "Env" texture coordinates are computed per vertex from the view-space reflection vector: `r = reflect(normalize(pos_view), normalize(normal_view)); m = 2*sqrt(r.x² + r.y² + (r.z+1)²); uv = r.xy/m + 0.5`. This is the classic sphere-map formula — [wow.export m2.vertex.shader](https://github.com/Kruithne/wow.export/blob/main/src/shaders/m2.vertex.shader)
- The pixel combiners that pair with `Diffuse_T1_Env` include `Combiners_Opaque_Mod2xNA_Alpha`, `Combiners_Opaque_AddAlpha` and `Combiners_Opaque_AddAlpha_Alpha` — [wow.export ShaderMapper.js](https://github.com/Kruithne/wow.export/blob/main/src/js/3D/ShaderMapper.js)
- wow.export implements those combiners as follows (tex1 = diffuse, tex2 = env) — [wow.export m2.fragment.shader](https://github.com/Kruithne/wow.export/blob/main/src/shaders/m2.fragment.shader):
  - `Opaque_Mod2xNA_Alpha`: `color = mix(tex1.rgb * tex2.rgb * 2.0, tex1.rgb, tex1.a)`. Where diffuse alpha = 1 you get plain paint; where alpha = 0 the paint is multiplied ×2 by the env map.
  - `Opaque_AddAlpha`: `diffuse = tex1.rgb; specular = tex2.rgb * tex2.a` (additive env).
  - `Opaque_AddAlpha_Alpha`: `specular = tex2.rgb * tex2.a * (1.0 - tex1.a)`, so the additive env shine is masked by inverted diffuse alpha.
  - `Opaque_Mod2xNA_Alpha_Add`: the Mod2x env multiply plus an additive third texture.
- M2 texture types: 2 = OBJECT_SKIN ("Item, Capes"), 3 = WEAPON_BLADE ("… Armor Reflect?"), 5 = ENVIRONMENT ("(OBSOLETE) … Please remove from source art"). Render flags: Unlit 0x1, Unfogged 0x2, TwoSided 0x8. Blend modes: Opaque, Mod, Decal, Add, Mod2X, Fade — [pywowlib m2_enums.py](https://github.com/wowdev/pywowlib/blob/master/enums/m2_enums.py)
- WMV applies the item's texture to the model's OBJECT_SKIN slot. For "data without that table (Classic / Classic Era)" it also fills the WEAPON_BLADE slot as a "LEGACY FALLBACK", while retail data selects materials per slot through ItemDisplayInfoMaterialRes — [WMV WoWItem.cpp](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/WoWItem.cpp); [WoWDBDefs ItemDisplayInfoMaterialRes.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ItemDisplayInfoMaterialRes.dbd) (`ItemDisplayInfoID`, `MaterialResourcesID`, `ComponentSection`)

**Glow / effects hooks in item data**
- Classic ItemDisplayInfo has `SpellVisualID`, `ItemVisual` and `ParticleColorID`. Modern adds `StateSpellVisualKitID`, `SheathedSpellVisualKitID`, `UnsheathedSpellVisualKitID` and keeps `ItemVisual`/`ParticleColorID`. So effects and particle tints are data-driven per display rather than baked into one texture — [WoWDBDefs ItemDisplayInfo.dbd](https://github.com/wowdev/WoWDBDefs/blob/master/definitions/ItemDisplayInfo.dbd)
- Modern M2 bones have a `kinematic_bone` flag (0x400, "MoP+: allow physics to influence this bone"), so attached models can carry physics-driven dangling parts — [pywowlib m2_enums.py](https://github.com/wowdev/pywowlib/blob/master/enums/m2_enums.py)

**Hand-painted, no normal maps**
- Bourykina chooses hand-painted vs current-gen/PBR before sculpting. Hand-painted work lets her sculpt more loosely because flaws "can be fixed in the diffuse-only texture"; texturing is "mostly hand-painted" over baked AO/skylight — [80.lv](https://80.lv/articles/building-better-characters)
- A 2014 Polycount thread on Siege of Orgrimmar (MoP) texturing reportedly has a Blizzard-side texture artist saying there are no normal maps, only a heightmap, while another poster insists WoW uses specular maps. This was seen only as a search snippet (the page returned 403), the poster's identity is unverified, and it concerns environment art — [Polycount: Texturing Siege of Orgrimmar](https://polycount.com/discussion/125737/texturing-siege-of-orgrimmar-wow)
- Secondary/fan analyses describe original WoW as hand-painted albedo only, so metal "glare" is painted. A student thesis names WoW as the archetype of a single painted colour map with no normal/specular maps — [Experience Points: Altar of Kings](https://www.exp-points.com/artem-altar-of-kings-ue4-stylized); [Bubenová thesis, Helsinki](https://www.theseus.fi/bitstream/10024/107534/1/Thesis_ZuzanaBubenova.pdf)
- In retail data no shoulder display lists a body-region texture. In Classic Era (1.15.9) 26 shoulder displays also list a chest texture, which WMV chooses not to paint — [WMV WoWItem.cpp comment](https://github.com/wowmodelviewer/wowmodelviewer/blob/develop/Source/games/wow/WoWItem.cpp)

### Inferences
- How to get the "WoW metal" look on an original pauldron:
  - Paint full lighting into the diffuse: the top-lit dome gradient, dark painted segment grooves with a 1–2 px light edge, and a lighter top-bevel stripe and darker underside on the copper rim.
  - Put a reflectivity mask in the diffuse alpha (dark = shiny steel, white = matte leather/cloth/painted trim).
  - Sample a small, blurry grey/blue sphere-map texture through view-space reflection UVs, and combine as `mix(diffuse * env * 2, diffuse, alpha)`, or add `env * (1 - alpha)`.
  - In Godot this is a ~10-line `ShaderMaterial`: env UV from `reflect(VIEW, NORMAL)` in view space, as above.
- Glow (gems, runes, fel trim) should be a separate unlit/additive submesh or a separate emissive mask channel, not painted brightness. This mirrors the M2 Unlit flag and Add blend mode.
- For the reference: the dark steel dome is the reflective (low-alpha) region, the copper/red rim flange is mostly painted (high alpha, little env), and the segment lines are paint only, not geometry.

### Gaps
- Which shader combination Blizzard's classic shoulders actually use, and how authors set it in their pipeline (3ds Max plugin/exporter), is not documented by Blizzard. The behaviour above comes from community renderers.
- Whether any modern (Legion → Midnight) armour uses normal or specular maps could not be confirmed from a reliable source.
- No Blizzard source describes the actual env-map texture art (e.g. classic "armorreflect" textures). Their content and resolution are unverified.

---

## Q4. How WoW deals with pads clipping into head/neck/arms during animation

### Takeaway
Mostly it doesn't solve it procedurally. Pads are rigid models hung on a bone with a fixed offset and pushed outward and upward to float clear of the body; the large, round, outward-flaring shapes help. Fixes are per race/model (moving the attachment), and players have reported clipping and floating since the 2014 model revamp. Blizzard also held back per-side transmog at Shadowlands launch, reportedly because of clipping.

### Cited Findings
- On the revamped models, pads attached to the upper arm follow the arm in animations such as mounting, exposing the shoulder. Players also reported large vertical gaps and pads floating "several inches away" (Undead, male Draenei, visible on /sleep and character select). These are player observations, 2014-12-06 — [MMO-Champion 1650865](https://www.mmo-champion.com/threads/1650865-Shoulder-positions-on-the-new-models-Please-fix)
- An earlier MMO-Champion commenter argued that pads are parented to the mesh and "their position must be counter-animated to avoid clipping". This is a user's explanation, not a developer's, and was seen as a search snippet only — [MMO-Champion "Blizzard Needs to Fix Clipping on Player Models"](https://www.mmo-champion.com/threads/2377788-Blizzard-Needs-to-Fix-Clipping-on-Player-Models)
- A player-compiled list of model flaws reports female troll shoulder armour positioned too far back, so the front clips through the shoulder on several sets, and suggests repositioning (search snippet) — [Bluetracker: The great character model flaw compendium](https://www.bluetracker.gg/wow/topic/gb-en/16070117840-the-great-character-model-flaw-compendium/)
- Per-race anchor problems: Worgen/Tauren females have little shoulder area free of neck, hump and mane, so pads float beside the shoulder and are enlarged to compensate. Nightborne reuse the Night Elf rig's shoulder positions on a narrower body (2024 players) — [Blizzard EU forums 514664](https://eu.forums.blizzard.com/en/wow/t/please-fix-the-shoulder-positions/514664)
- Per-side shoulder transmog was dropped from Shadowlands launch, reportedly to avoid clipping because some shoulders were not designed to be used separately, and shipped in 9.1.0. The clipping reason comes from search-result summaries; the Wowhead article returned 403 and the exact developer quote was not retrieved — [Wowhead news 316170](https://www.wowhead.com/news=316170/transmog-each-shoulder-separately-in-shadowlands); [warcraft.wiki.gg Transmogrification](https://warcraft.wiki.gg/wiki/Transmogrification)
- A Blizzard character artist lists "rigging and animation problems, clipping, shader and engine errors" among common production issues, and avoids awkward shoulder edge loops — [80.lv](https://80.lv/articles/building-better-characters)
- The attachment track `animate_attached` and per-bone flags exist, but there is no documented runtime collision or constraint system for pads — [pywowlib m2_format.py](https://github.com/wowdev/pywowlib/blob/master/file_formats/m2_format.py); [pywowlib m2_enums.py](https://github.com/wowdev/pywowlib/blob/master/enums/m2_enums.py)

### Inferences
- The classic recipe that produces the reference look:
  - Make the pad big and domed, with its inner surface well outside the deltoid, its bottom rim flaring outward, and its top/collar plate leaning away from the neck. Then any arm raise or neck turn happens under or inside the shell rather than through it.
  - Accept some intersection on extreme poses; a pad that floats is the classic WoW trade-off.
- Attachment bone choice is the main lever:
  - A clavicle/shoulder-girdle bone keeps the pad stable when the arm lifts, but the deltoid can poke out below.
  - The upper-arm bone tracks the arm but swings off the shoulder (the 2014 complaint).
  - A cheap middle ground for an indie engine is a helper bone driven at about 50% of the upper-arm rotation. That is not documented as Blizzard practice.
- Tune per-race/body socket offsets against a set of worst-case animations (mounting, two-hand overhead swing, cast with raised arms, /sleep, sitting) rather than the idle pose.

### Gaps
- No Blizzard developer statement or GDC material on their shoulder anti-clipping technique (helper bones, constraints or animation rules) was found.
- The exact bone assignment for the old (pre-WoD) attachment 5/6 is not confirmed.

---

## Q5. Community documentation and tools

### Takeaway
The authoritative community references are wowdev.wiki (M2, .skin, ItemDisplayInfo and related pages; blocked to automated fetch here), its machine-readable companions WoWDBDefs (versioned DB layouts from 0.5.3 to 12.x) and pywowlib (M2 enums/structs), and the source code of WoW Model Viewer and wow.export, which implement attachment, item and shader behaviour. These are best used to understand the technique; none is a Blizzard source.

### Cited Findings
- WoWDBDefs gives versioned DB layouts. ItemDisplayInfo spans build 0.5.3.3368 through 12.1.7. It also defines ComponentModelFileData, ComponentTextureFileData (`ClassID`, `GenderIndex`, `RaceID`), ModelFileData and ItemDisplayInfoMaterialRes — [WoWDBDefs definitions](https://github.com/wowdev/WoWDBDefs/tree/master/definitions)
- pywowlib holds M2 enums: attachment IDs, texture types, blend modes, render flags, bone flags and geoset ranges (including Legion+ "Shoulders" 2601–2602). Its `M2Attachment` struct has field comments taken from wowdev — [pywowlib](https://github.com/wowdev/pywowlib)
- WoW Model Viewer (open source) contains shoulder L/R resolution via ComponentModelFileData, race/sex fallback order, attachment transform, slot texture-layer ordering (`CS_SHOULDER` layer 13) and Classic-vs-retail material fallbacks — [WMV source](https://github.com/wowmodelviewer/wowmodelviewer/tree/develop/Source/games/wow)
- wow.export (open source) contains GLSL ports of the M2 vertex and pixel shader permutations, including the env-map ones — [wow.export shaders](https://github.com/Kruithne/wow.export/tree/main/src/shaders)
- Format pages exist at wowdev.wiki (`/M2`, `/DB/ItemDisplayInfo`, `/DB/CreatureDisplayInfoExtra`), but the wiki was not readable by automated fetch during this research — [wowdev.wiki M2](https://wowdev.wiki/M2)
- Icy Veins keeps per-armour-type shoulder model lists, useful as visual reference for silhouettes rather than technique — [Icy Veins: warrior plate shoulders model list](https://www.icy-veins.com/wow/transmogrification-warrior-plate-shoulders-item-model-list)

### Inferences
- For an original-asset pipeline, the useful takeaways from these docs are architectural, not asset-level:
  - Items reference per-side, per-race/sex model variants through an indirection table.
  - Attachment = bone + offset per body model.
  - Diffuse alpha doubles as a reflection mask.
  - Effects (glow and particles) are data-driven per display.
- All of this can be rebuilt with in-house data in Godot without touching Blizzard files.

### Gaps
- The prose explanations on wowdev.wiki (e.g. notes on M2 texture-unit/shader IDs and the attachment table's in-game usage) could not be read directly. Facts here rely on code that implements them.
- No Blizzard-authored technical documentation of the item/attachment pipeline exists publicly, as far as this search could find.
