# Procedural settlements: research and plan

Goal: give a biome and a seed, get terrain, then a village or castle on it: buildings from reusable
templates, placed on the slopes (not a flat pad), joined by paths that climb and fall with the ground.
Nothing hand-placed. Each stage is proved on its own before the next one starts.

```
0 PALETTE ─► every stage draws ONLY palette colours
biome + seed ─► 1 TERRAIN ─► 2 SITE ─► 3 ROADS ─► 4 PLOTS ─► 5 BUILDINGS ─► 6 GROUND FIT
                heightmap     score     A* with    lots along   templates      pads, plinths,
                + erosion     map       slope cost the roads    + style        stairs, carving
```

## 0. Palettes first (rule)

Every biome and every settlement style gets a palette **before** anything is built: at least 20 colours,
stored as named ramps of 4 tones (shadow, mid, lit, highlight) in `scripts/procgen/palettes.gd`.
Biome ramps are grass, soil, rock, water/sand, foliage and accent. City ramps are plaster, timber, roof,
stone, cloth and accent. Terrain, textures, buildings and props use only these colours. Shading
**picks a darker or lighter tone from the ramp** and never darkens a colour mathematically. The
proof renders check this and count the off-palette pixels, which must be 0.

## 1. Terrain from a biome

| Technique | Use it for | Notes |
|---|---|---|
| fBm noise (FastNoiseLite, built in) | rolling hills, meadows | octaves, lacunarity and gain per biome |
| Ridged multifractal | highland ridges, cliffs | `FRACTAL_RIDGED`, mixed in by a biome weight |
| Domain warping | natural, non-grid shapes | FastNoiseLite domain warp |
| Height curve (power or terrace) | flat valley floors, sharp peaks | cheap and gives the biome its character |
| Hydraulic erosion (droplets, after Beyer 2015) | gullies, smooth valley floors | about 30k droplets in GDScript, done once at generation |
| Thermal erosion (talus angle) | scree, softens spikes | a few passes |
| Flow accumulation | where streams run and where a village wants water | D8 flow over the eroded map |

A biome is a data table (`TerrainGen.BIOMES`): noise settings, ridge mix, warp, erosion amount,
sea level, plus texture rules for grass, rock and sand by slope and height.

**The prologue's mountains** (`PrologueGen._mountain`, `after_erosion`) are massifs, not cones: the
outline is domain-warped; spurs run down from the top (`1 - |cos(n/2·θ)|`: sharp crests, U-shaped
valleys between that bite deeper toward the foot); ridged noise adds crests and gullies. Each mountain is
one of three kinds (`MT_KINDS`, in `MT_ORDER`). A **range** is a long ridge beside the road (1.45 × 0.68 of
its radius) with a row of summits along it. A **horn** is one sharp summit with 2-3 lesser horns on its ridges.
A **table** is short and broad: a flat top on sheer, buttressed walls, a lone stack on top, and one ramp up
the side facing the road. The old cones' heights times `MT_TALL` (1.3) set the scale, and each kind's `tall` scales that. Thermal erosion leaves them standing
(`TerrainGen.hard`). After the erosion, their steep ground is cut into tilted cliff bands, a ledge and then
a wall, 15-22 m a band. Rivers that come off them fall down the bands as waterfalls. Last, `_smooth_mountains()` shaves any cell
standing more than 0.6 m proud of its neighbours, then blurs three times, so no spikes are left on the 2 m grid.
The horn tips are rounded too. The rock texture uses
Terrain3D's projection on faces steeper than 45° so it doesn't smear. The cliffs wall off much of each mountain,
so `_lookouts()` tries the best ten spots in turn and keeps the first a trail reaches. Trails never cross the
deep river.

## 2. Choosing a site

Score every cell, then pick the best one ([Colyar and Matthews](https://history.siggraph.org/?p=136742)
for castles, Emilien et al. for villages):
- **Village**: gentle slope over about a 40 m radius (sloped ground is fine, cliffs are not), near water
  (flow accumulation), above the sea, not on a peak.
- **Castle**: prominence (height above the surrounding 120 m) with a buildable top. It defends better
  and looks better.

## 3. Roads and paths that go up and down

- **A\* on the heightmap with a slope cost**: `cost = length · (1 + k·grade²)`, with a hard cap on grade.
  Switchbacks appear by themselves on steep hills (Galin et al. 2010, *Procedural generation of roads*).
  We already have a grid A* in WorldLayout.path.
- Roads first, then houses (Emilien et al. 2012, *Procedural generation of villages on arbitrary
  terrains*): seeds of interest (well, gate, inn) are joined to the main road. Branches grow out until
  the village has enough frontage.
- **Rule (user, 2026-12-01): every path connects and looks hand-made.** No dead ends and no floating
  segments: every footpath, track and farm path joins a road or another path at both ends (or ends at a
  real destination: a door, a gate, a field, a lookout). No ruler-straight runs and no 90° corners. Paths
  wander gently, bend round obstacles and the slope, widen and fray at junctions, and meet other paths at
  an angle, the way people's feet wear them. The same goes for water: a brook branches off a real river
  and drains back out (see the rivers in `PrologueGen.layout()`).
  The East Field's brook is one (see the water rule below).
  Footpaths and farm tracks are built like the roads (`PrologueGen._area_paths`, a `RoadGen` of their own):
  from each quest area's gate or edge the cheapest way over the ground (grade cost, a price per stream cell,
  a wiggle field so they wander) to the first road or path they meet, Chaikin-smoothed, resampled,
  profiled and carved, painted from the same edge field as the roads (clean edge, soft worn verge), kinds
  `"path"` (stored road end first) and `"track"`, tagged `"area": "<village>/<id>"` in `layout["roads"]`
  (`AreaDress.path_points` / `farm_track` read them). WayDecor puts a fingerpost where a path leaves a
  trunk road or village street. Where a path crosses a brook, `_square_crossings` bends it onto the line
  square across the current and `_fords` builds a plank footbridge there (`_footbridge`: `"style": "plank"`
  in `layout["bridges"]`, bank to bank, deck ends on the ground; `PrologueWorld._plank_bridge` draws posts
  planted in the ground and rails post to post; PrologueData walks heroes on it).
- **Rule (user, 2026-12-01): water only flows down or level, never up.** One water system: every river and
  every branch (brook, mill race) is an entry of `layout["rivers"]`, drawn by `PrologueWorld._rivers` with
  `shaders/river.gdshader`, carved by `PrologueGen._carve_rivers` and waded via `WaterFx`. Along each one the
  surface is monotonic non-increasing (`PrologueGen._levels`); a branch starts no higher than its parent at
  the fork and meets the water it drains into exactly at its level. Where the ground rises the bed is cut
  deeper (its banks eased back further), the water is never lifted. `bake_prologue.gd` checks this
  (`PrologueGen.river_errors()`) and refuses to save a bake that breaks it.
  Branches come from `PrologueGen._branch(parent, from_k, to, hw, via, wander)`: the branch starts on the
  parent's centre line, inside its water, leaves its SIDE at about 45° downstream (one carved bank opening),
  wanders through the via points and rejoins the parent downstream the same way (or runs to the sea). It
  fades in across the parent's edge (vertex alpha), so the two waters blend without a seam.
  The East Field's brook is the first user: `PrologueGen._spur_river()` adds a small wadeable spur river
  (`"spur": true`) from the mountain nearest Millbrook, down past the field and on to the sea; its meander is
  swayed so no run is straight. `_east_field_brook()` branches the brook (`"kind": "brook"`,
  `"brook": "east_field"`) off the spur north-east of the field, round its north, west and south sides along
  the fence (the footpath crosses it on the west, on its footbridge) and back into the spur downstream. The field lies in a
  shallow basin with a low ridge to the south, so the brook runs in a 1-2 m cutting there.
- Smooth the result (Chaikin or Catmull-Rom). **Carve** it into the terrain: level the road across its
  width, but keep the slope along it. Where the grade is above the cap inside the village, put in
  **stairs** (a stair mesh plus a terrace wall) instead of a ramp.

## 4. Plots and placing houses

- Cut lots along each road side: frontage width plus jitter, depth set by how steep the ground is.
  Houses face the road. Very steep lots are left as gardens, trees or empty ground.
- Place by priority: the landmark (inn, chapel, keep) first on the best lot, then houses.
  A lot is rejected if it overlaps a road, another building or the water.
- **Not flat**: each building gets its own small pad. The terrain is cut and filled under the footprint
  only, and the downhill side gets a stone plinth or stilts down to the ground. A slight slope changes
  the floor height. A steep one turns into a terrace with a retaining wall.

## 5. Building templates (house, castle parts, camp, tent)

A parametric mesh builder (a code version of CGA shape grammars, Müller et al. 2006): one recipe for
each building type, driven by a parameter set, built at runtime with SurfaceTool. No hand-modelled
variants, and none of the git-ignored kit is needed.

```
BuildingSpec { type: house | hall | tower | wall | gate | tent | camp_hut
               footprint w×d, floors, storey height
               roof: gable | hip | cone | flat | tent;  pitch, overhang
               corner: sharp | bevel | round (segments)
               style: palette (wall, trim, roof textures + tint + shade)
               openings: door side, window rhythm, chimney, porch, dormers
               plinth height (from the terrain fit) }
```

- One shared texture atlas for each material family (plaster, timber, stone, thatch, shingle, canvas).
  It is painted by `art/tex/painter.py` like the terrain, so it uses the same painted-light style.
  A **style** (village, highland, castle) picks textures and adds tint and shade, so the same recipes
  make different-looking towns.
- Corners: sharp = box; bevel = cut corner; round = n-segment arc. The same footprint code is used for
  walls, plinths and roofs.
- Castle = the same parts: curtain wall segments along the hull or contour of the hilltop, towers at the
  corners (round or square by style), a gatehouse where the main road meets the wall, and a keep on the
  highest point.
- Scale: doors at about 1.5× hero height (see the memory note on scale), checked next to a hero.

## 6. Proof plan (one at a time, each shown before going on)

1. **Terrain + biome + site** (DONE, art/out/proof1_terrain.png): heightmaps for 4 biomes with erosion; village and castle sites marked.
   Top-down debug images. → `scripts/procgen/terrain_gen.gd`
   **City POC** (DONE, art/out/poc_*.png): `scripts/procgen/dev/city_poc.gd` runs terrain → site → roads
   (road_gen.gd) → plots + slope fit (village_gen.gd) → code-built buildings (building_gen.gd) in 3D.
   The ground is a code-built palette-coloured stand-in for Terrain3D. hills/millbrook: 41 buildings;
   highland/highland_hold: 24 buildings and 11 m of stairs. About 3 s to generate, 0.4 s for meshes.
   **Detail kit** (DONE, art/out/kit_*.png): Blender `art/models/building_kit.py` → assets/env/building/
   (door_arch, window_shutter, window_arch, chimney_cap, sign; 68-240 faces each, material slots named
   after the game's keys). `art/tex/building.py` paints TONE textures (plaster, timber, stone, shingle,
   slate, plank). `shaders/palette_ramp.gdshader` colours them from the city palette ramp. The code
   shell has continuous UVs and a flared WoW-style roof; kit pieces go in as MultiMeshes.
   **Real ground + trees** (DONE, art/out/t3d_*.png): `scripts/procgen/settlement_ground.gd` builds Terrain3D
   from the carved heightmap with the game's ground textures (WorldTerrain.setup_textures, now static):
   dirt tracks, yards, a cobbled square, rock on slopes, leaf litter in the woods. It plants the game's
   generated trees per biome (woods by noise, sparse in the village, clear of roads, walls and streams;
   near/shadow/far MultiMeshes in 48 m patches). The POC now runs as a scene:
   `Godot --path . --resolution 1600x900 res://scenes/dev/city_poc.tscn -- --out=<dir> [--biome --city --seed]`.
   **Fantasy trees** (DONE, art/out/ftrees_*.png): `art/models/fantasy_trees.py` (willow, elder, parasol,
   savanna, crook, 2 variants each + _shadow/_far) and `art/tex/fantasy_trees.py` (grey TONE leaf
   atlases + barks). Colours come from the biome palette: leaves via shaders/leaves_ramp.gdshader
   ("foliage" ramp), bark via palette_ramp ("bark" ramp + moss). Biome palettes gained a "bark" ramp,
   and there are new biomes "autumn" and "mystic". `SettlementGround.tree_mesh(nm, biome)` plus
   BIOME_TREES pick the species. Gallery: `res://scenes/dev/tree_gallery.tscn -- --out=<dir> [--variant=2]`.
   **Biome ground + aged buildings** (DONE): `SettlementGround.biome_textures` recolours the painted
   ground albedos through biome palette tones (GROUND_RAMPS: luminance 1 %/50 %/99 % → dark/mid/light;
   normals and heights kept; about 0.13 s per texture, cached), so autumn gets olive-gold turf and mystic
   gets teal turf with violet tracks. Ash is not recoloured. `BuildingGen` has an age field (spec "age", or the
   style's `age` in Palettes.STYLE, with a random spread per house): lean, curl (a crooked tower tip),
   walls that belly out, a sagging ridge, roof planes that swell, and a slow wobble. Faces are tessellated
   to 1 m (SUB) so the curves show. Normals follow the field, and kit pieces move and tilt with their
   wall. Nothing changes at or below the floor line. Cost on hills/millbrook: +260 k tris, about 2-6 fps
   uncapped, and shell build time 2.4 → 4.6 s. Knob: SUB.
   **Biome mood** (DONE): `scripts/procgen/settlement_air.gd` (SettlementAir.GRADE) grades the sky, sun
   (colour, energy, pitch), ambient light, haze, volumetric fog, saturation, contrast and glow per biome,
   using Atmosphere's keys. It pours up to 16 sunbeam gaps (the game's light_ray shader and
   Atmosphere._ray_bundle, plus a SpotLight3D pool) through crowns at the edge of the woods. The POC now
   always applies Gfx (volumetric fog and SSAO, as in the game) and adds `poc_house` and `poc_rays` shots.
   After adding a class_name, run `Godot --headless --path . --import` once, or the scene fails to parse.
   **Village themes** (stage 1 DONE): `scripts/procgen/village_themes.gd` gives each village a theme: wall
   and roof materials by weight (BuildingGen.MATERIALS: plaster, render, stone, fieldstone, brick, boards,
   moonstone, thatch, ...; "brick/plaster" = brick below, plaster above), the paving of its streets and
   square (terrain slots 28+: brick_path, flagstone, hexpave, coloured from the village palette), its
   lantern, 7 town and 3 path decorations, and its gardens (stage 2).
2. **Building templates**: a row of variants from one recipe (corners, roofs, styles) + tent/camp,
   next to a hero, in-game.
3. **Roads on slopes**: A* with grade cost on proof-1 terrain; switchbacks; carving; stairs.
4. **Village layout**: lots along roads, houses on pads and plinths, on sloped ground. 3D screenshot.
5. **Castle**: hilltop site, wall along the contour, towers, gate, keep, inner lanes.
6. **Pipeline**: `Settlement.generate(biome, seed)` runs 1→5. Then wire it into the world as a region.

## Sources

- Emilien, Bernhardt, Peytavie, Cani, Galin. *Procedural generation of villages on arbitrary terrains*.
  The Visual Computer, 2012. [HAL](https://hal.archives-ouvertes.fr/hal-00694525),
  [PDF](https://perso.liris.cnrs.fr/egalin/Articles/2012-villages.pdf)
- Galin, Peytavie, Maréchal, Guérin. *Procedural generation of roads*. CGF, 2010.
  [PDF](https://www.cs.purdue.edu/homes/bbenes/papers/Galin11CGF.pdf) (Galin et al., road networks)
- Colyar, Matthews. *Procedural modeling of medieval castles*. [SIGGRAPH](https://history.siggraph.org/?p=136742)
- Smelik et al. *A survey on procedural modelling for virtual worlds*. CGF, 2014.
  [PDF](https://www.cs.princeton.edu/courses/archive/fall16/cos526/papers/smelik14.pdf)
- Müller, Wonka, Haegler, Ulmer, Van Gool. *Procedural modeling of buildings* (CGA shape). SIGGRAPH 2006.
- Parish, Müller. *Procedural modeling of cities*. SIGGRAPH 2001 (L-system road growth).
- Terrain3D API: [Terrain3D](https://terrain3d.readthedocs.io/en/latest/api/class_terrain3d.html),
  heights as FORMAT_RF images through `data.import_images` (what WorldTerrain already does).
