# Biome art and the roads between the villages

Two roadmap items for the Prologue Isle: each biome gets its own ground, 3D ground cover and props, and the
roads between the villages get waystones, fences, carts and shrines. Everything follows the palette rule
(`scripts/procgen/palettes.gd`): every colour is a tone of one of the biome's (or village's) ramps.

Nothing here needs a re-bake of the island. The props are placed at load time, on a worker thread, from the
baked layout and control map, and the same layout always gives the same placement. The realm server is not
affected: it only checks walk bounds, and the new blockers are client-side like the houses and trees.

## 1. Ground textures per biome

`art/tex/biome_ground.py` paints a grass and a forest-floor texture for each of the five ground biomes into
`assets/env/terrain/biome/<biome>_{grass,forest}_{alb,nrm}.png`:

| biome    | grass                                                   | forest floor                                  |
|----------|---------------------------------------------------------|-----------------------------------------------|
| meadow   | lush long blades, clover, buttercups, daisies, violets  | broad brown leaves, twigs, green shoots       |
| hills    | short sheep-cropped turf, moss, grey stones with lichen | pine needles, cones, moss cushions            |
| highland | wiry straw tussocks, heather and gorse, scree           | needles and grit, flat stones with lichen     |
| autumn   | olive-gold grass strewn with red, orange and gold leaves | a deep drift of autumn leaves over dark soil |
| mystic   | indigo-violet velvet moss lit teal at the tips, small lilac and rose glimmer-blossoms | violet loam, moss, fallen fronds, fungi |

Each texture is painted as layers (mask, tone and the ramp it reads). The light is painted into the tone,
never by darkening a colour. `WorldTerrain._biome_textures` loads them into the biome slots
(`PrologueData.tex_id`). Dirt and moss still use the palette recolour of the shared textures. The loading
screen makes them ready one per frame (`WorldTerrain.ground_jobs`, `[path, []]` entries).

Regenerate: `Blender -b --python-exit-code 1 -P art/tex/biome_ground.py [-- meadow_grass ...]`. The preview
is `art/out/biome_ground_preview.png`.

## 2. The 3D ground layer

`art/tex/cover.py` paints `assets/env/foliage/cover_biomes.png`, with four cards per biome (one row each, in
the `PrologueData.GROUND_BIOMES` order):

| biome    | 0 short     | 1 tall               | 2 flowers A          | 3 flowers B             |
|----------|-------------|----------------------|----------------------|-------------------------|
| meadow   | lush blades | tall wispy grass     | buttercups           | daisies and violets     |
| hills    | fine turf   | grass and a fern     | bluebells            | daisies                 |
| autumn   | golden      | bronze bracken       | red toadstools       | grass with fallen leaves |
| mystic   | violet blades | violet fern fronds | glowing lilac bells  | glowcap mushrooms       |
| highland | straw       | heather sprigs       | gorse                | thistles                |

`GroundCover` runs in biome mode on the island. Each tuft looks up the biome under it through
`WorldTerrain.biome_at` (the control map sampled every 8 m, jittered so the samples don't show as squares).
`BIOME_COVER` sets per biome how much tall cover and how many flowers there are, card sizes and which
cards glow. `shaders/grass.gdshader` picks the atlas row, melts each root into its biome's ground colour, and
gives the mystic flowers a little emission. The layer is about 1.7 times as dense as before, and the cards are 1.4 times bigger, so the clumps read. It is still
clumps and accents, not a carpet. Faceted pebbles in the biome's rock tones are new: built in code, half sunk,
along the path edges and on the moors.

Glimmerwood's grass ramp (`palettes.gd`, mystic `grass`) is indigo-violet with teal tips, not teal-green: under its
night light the old teal grass clashed with the violet paths and sky, and a saturated blue ramp turned electric blue.

## 3. The wild: biome props

`art/models/wild_props.py` (Blender) writes `assets/env/wild/`: `boulder_1..3`, `rock_slab`, `log_fallen`,
`stump`, `bush_round`, `bush_bloom`, `fern`, `heather`, `toadstools` and `reeds`. Their material slots are
the biome ramps: `rock` (the new `crag` tone texture with big painted facets), `bark`, `moss`, `leaf`,
`bloom` and `fruit`. So one boulder is grey-green in the hills and violet-grey in Glimmerwood, and one fern is
green in the meadow and orange bracken in the autumn woods. `BuildingGen.materials("city@biome")` picks the
biome palette.

`WildScatter` (`scripts/procgen/wild_scatter.gd`) places about 10,000 of them on a 6 m jittered grid,
clustered by noise. It decides by what the ground is (the baked control bits): woods pieces on leaf litter,
open pieces on grass, only rocks on bare rock, and never on a track, a yard, paving, a river bed, the beach,
a village, a hut, a lookout or a tree. Rocks and logs settle into the slope. Each biome has its own mix
(`BIOME_WILD`), with Glimmerwood's glowcaps and crystals from the village decor, and reeds line the rivers.
Boulders, slabs, logs and stumps block heroes. Bushes, ferns and flowers don't.

## 4. The roads: waystones, fences, carts, shrines

`wild_props.py` also writes `assets/env/way/`: `fingerpost`, `milestone`, `rail_fence`, `wagon` (a
trader's covered wagon), `cart_broken`, `way_bench`, and one shrine per village style: `shrine_meadow` (an
oak post with a thatched box, a figure, flowers and candles), `shrine_hills` (a carved standing stone on
steps, with ribbons and a cairn), `shrine_autumn` (a brick niche with a copper lantern, a wreath and
pumpkins) and `shrine_mystic` (a moonstone ring holding a glowing crystal).

`WayDecor` (`scripts/procgen/way_decor.gd`) walks each trunk road:
- **milestones** about every 120 m, on alternating sides, in the nearest village's style (Millbrook's
  milepost, Hollowmere's waystone, Glimmerwood's rune marker and path crystal, or the new milestone)
- **fence runs** of 3–7 pieces on the verge, outside the trodden fringe. They are sheared so the posts stay
  upright while the rails follow the ground, and gaps are left at trees, streams and side roads
- **carts**: up to two per leg (a wagon, a broken cart or Millbrook's hay cart), each with something
  unloaded beside it
- **one shrine per leg**, in a clearing, styled after the village the leg starts from, with a bench and an
  offering. Shrines show on the full map as small gold marks
- **fingerposts** where a spur or trail leaves the road, and where the road leaves each village

The pieces stay off every road, the water, the trees, the villages and each other. Shrines and crystals get
a dim light (`WayDecor.LIGHTS`).

## Cost

`PrologueWorld` builds both sets as MultiMeshes per piece, palette and 128 m patch, 200 groups a frame while
the loading screen waits (`pending()`). The placement takes about 0.5 s on a worker thread and about 20 ms on
the main thread. Small plants draw to 75 m, rocks to 150 m and roadside pieces to 130 m. Big pieces cast
shadows. M1 at 1600×900, same camera, before → after: meadow 60 → 63, hills 50 → 50, autumn 59 → 60,
mystic 47 → 47 (within noise). Dev: `--perfoff=wild` hides the props and roadside pieces, `--perfoff=grass`
hides the cover.

## Look at it

- Gallery: `Godot --path . --resolution 1600x900 res://scenes/dev/decor_gallery.tscn -- --out=<dir> --set=wild|way [--only=<biome|city>]`
- In game: `--prologue=warden --at=x,z --orbit="x;z,9,3.5,0,<deg>,1.2" --screenshot=<png>`. The shrines in
  the current bake are at meadow -486,2529, hills 4,1469, autumn 295,762 and mystic -53,287.
