<div align="center">

# Emberfall

**A lightweight open-world raid RPG, in the spirit of the classic MMORPGs.**

Walk a hand-painted island from village to village, gather a war party, and bring down
**Vyrathax, the Cinder Tyrant**, a three-phase fire dragon, solo with bots or with friends on your own realm.

![Godot 4.7](https://img.shields.io/badge/Godot-4.7-478cbf?logo=godotengine&logoColor=white)
![GDScript](https://img.shields.io/badge/GDScript-100%25-355570)
![macOS | Windows](https://img.shields.io/badge/platform-macOS%20%7C%20Windows-555)
![Co-op](https://img.shields.io/badge/co--op-5%20heroes-c0392b)

![Walking up Emberleaf's brick street into the low autumn sun](docs/media/journey.webp)

*Walking up Emberleaf's herringbone street into the autumn sun.
[Watch the full journey: woods, village and bridge (video) →](docs/media/journey.mp4)*

[Download](#download-and-play) · [The World](#the-prologue-isle) · [Heroes](#heroes) · [The Raid](#the-raid) ·
[Play Online](#play-together) · [Roadmap](#roadmap) · [Design Doc](DESIGN.md)

</div>

---

## Why Emberfall

The best memories of the old MMORPGs are the long walk to the dungeon, the village at the crossroads, the
party wiping on the last pull and trying again. Emberfall keeps that and leaves out the rest: no grind,
no install, no subscription. It's a small, fast game you can host yourself, built entirely in Godot and
GDScript.

- **An open world, not a menu.** One continuous island with four villages, rivers, a stone bridge, forests,
  mountains with lookouts, and the sea all round. No loading screens once you're in.
- **A real raid.** A giant dragon with three phases, telegraphed ground attacks, adds, an interruptible
  cataclysm and a hard enrage, tuned for five heroes. Empty seats are filled by bots that tank, heal and dodge.
- **Made by code, painted by hand.** Terrain, rivers, roads, villages, houses, gardens and decorations are
  generated from a seed and a palette, then dressed with hand-painted textures and models.
- **Play your way.** Solo with four bots offline, or online on a realm you run with your friends: accounts,
  a roster of heroes, war parties, chat and rejoin after a disconnect.

## A walk across the island

<table>
<tr>
<td width="50%"><img src="docs/media/woods.webp" alt="Walking through the dreaming woods past a sunbeam"></td>
<td width="50%"><img src="docs/media/bridge.jpg" alt="Crossing the stone bridge over the deep river"></td>
</tr>
<tr>
<td><em>The dreaming woods: sunbeams pour through gaps in the canopy and light the road.</em></td>
<td><em>The only way over the deep river: the old stone bridge.</em></td>
</tr>
</table>

Roads run two to four minutes' walk from one village to the next. They wind over the hills, ford the
shallow streams and cross the deep river at the bridge. Every biome has its own air: golden haze in the
autumn woods, mist and fireflies under the dreaming trees, warm light over the meadows.

[**▶ The village tour (video)**](docs/media/tour.mp4): a slow flight over all four villages.

## The Prologue Isle

<p align="center"><img src="docs/media/map.png" width="560" alt="The map of the Prologue Isle"></p>

*The whole island as the generator bakes it: the biome zones (meadow, hills, autumn woods, the mystic
glade), the four villages, the roads between them with their walking time in minutes, the rivers, the
bridge and the fords, and the three mountains with their lookouts. New heroes start in Millbrook, in the
south; the road ends at the Ashen Causeway in the north. Press **M** in game for the world map.*

Every village is generated from the same rules, but each has its own **theme**: what its houses are built of,
what its roofs are, what its streets are paved with, its lantern, its decorations and its gardens.

| | |
|---|---|
| ![Millbrook](docs/media/millbrook.jpg) | ![Hollowmere](docs/media/hollowmere.jpg) |
| **Millbrook, the Harvest Hamlet.** Timber-framed wattle-and-daub cottages, plank barns, deep golden thatch, dirt lanes, hay carts, scarecrows and cabbage patches. | **Hollowmere, the Shepherd's Hold.** Fieldstone and whitewash under blue-grey slate, flagstone lanes, dry-stone walls, wool bales, herb beds. |
| ![Emberleaf](docs/media/emberleaf.jpg) | ![Glimmerwood](docs/media/glimmerwood.jpg) |
| **Emberleaf, the Cider Town.** Red brick and ochre plaster under deep-red clay tiles, herringbone brick streets, copper lamps, cider presses, a pumpkin patch and an orchard. | **Glimmerwood, the Moonstone Grove.** Pale moonstone halls under teal fish-scale roofs, hex-paved streets with glowing seams, crystal lanterns, rune stones, moonflowers. |

![Glimmerwood's square at night](docs/media/square.jpg)

*Glimmerwood's square. Every lamp, brazier and crystal casts its own small light, with a few motes, embers or
sparkles drifting round it.*

### How the world is made

Nothing on the island is placed by hand. A seed and a set of palettes produce everything:

```
palette ─► terrain ─► rivers ─► roads ─► village sites ─► plots ─► buildings ─► decoration ─► ground & trees
            fBm +     springs   A* with    the best       houses     one         lanterns,       painted ground,
            erosion   to sea,   grade cost ground for     along the  parametric  gardens,        biome trees,
            and       bridges,  (switch-   a village,     roads, fit house       fences and      grass, sunbeams
            biomes    fords     backs)     a watchtower   to slope   recipe      props by theme
```

- **The palette rule.** Every biome and every village has a palette of at least 20 colours, and everything
  is drawn only from it. Textures are painted as *tones*, and a shader picks the colour from the palette, so a
  new village is a new palette and a new theme, not new art.
- **Houses that look lived in.** One recipe builds every house, inn and watchtower: sharp, bevelled or round
  corners, gable, hip or cone roofs, jettied upper floors, timber frames. Then an age field makes them
  crooked: walls belly out, ridges sag, towers lean.
- **Hand-made details.** 48 decorations and garden crops are modelled by script in Blender, ten for each
  village (seven for the town and three for its paths) plus their crops, all coloured by the village palette.
- **Painted light.** Biome moods grade the sky, sun, haze and volumetric fog. Sunbeams pour through gaps in
  the canopy along the woodland roads.

Full write-up: [docs/PROCGEN.md](docs/PROCGEN.md).

## Heroes

| Class | Role | Resource | Plays like |
|---|---|---|---|
| **Warden** | Tank | Rage | Charge in, slam with the shield, hold the dragon with taunts and cooldowns. |
| **Arms Warden** | Melee DPS | Rage | Two-handed greatsword: gash, sunder and cleave. |
| **Oracle** | Healer | Mana | Heal, shield, and raise the fallen. |
| **Blademaster** | Melee DPS | Energy + combo | Build combo points, spend them on finishers, interrupt the cataclysm. |
| **Arcanist** | Ranged DPS | Mana | Frost and fire from afar, blink, counterspell, ground-targeted storms. |

Seven skills each, with rigged and animated characters, real weapons and shields, and a skill effect for
every ability. Every number lives in [`scripts/data/game_data.gd`](scripts/data/game_data.gd) and the full
rules are in the [design doc](DESIGN.md).

![Skill effects: Frost Storm, Mortal Blow, Steel Cyclone, Sundering Blow](docs/media/skills.gif)

## The Raid

![The raid: the party fights the giant dragon Vyrathax](docs/media/raid.gif)

**Vyrathax, the Cinder Tyrant.** 340,000 health, a six-minute enrage, three phases:

1. **The Tyrant Wakes.** Rending claws on the tank, a flame-breath cone, a tail lash behind, burning pools underfoot.
2. **Sky of Ash.** The dragon takes to the sky. Meteors rain on marked heroes and waves of Ember Whelps attack.
3. **Final Inferno.** Every ability, faster, with party-wide fire pulses and a **Cataclysm** that wipes the
   raid unless someone interrupts it.

Tanks hold aggro with taunts, healers keep everyone up, and everyone moves out of the fire. Bots play every
role, so you can practise alone.

## Play together

<table>
<tr>
<td width="33%"><img src="docs/media/login.jpg" alt="Login"></td>
<td width="33%"><img src="docs/media/heroes.jpg" alt="Character select"></td>
<td width="33%"><img src="docs/media/create.jpg" alt="Create a hero"></td>
</tr>
<tr>
<td><em>Log in to your realm, or play offline.</em></td>
<td><em>Up to six heroes per account.</em></td>
<td><em>Pick a class and name your hero.</em></td>
</tr>
</table>

1. **Run a realm** with `./run.sh server`, or join a friend's. Accounts live on the realm: passwords are
   stored as salted PBKDF2-SHA256 hashes and the connection is DTLS-encrypted.
2. **Log in** (or **Create Account**). The realm address is under **Change Realm**.
3. **Choose a hero**, or create one. Hero names are unique on the realm.
4. **Enter World.** You arrive where you last stood: the realm saves every hero's position, and after a
   raid you're back where you joined it. Press **Enter** to chat with everyone on the realm.
5. **Esc → War Party.** Create a party or join one. The leader adds bots, picks their classes and starts
   the raid. Several parties can raid at once.
6. **Dropped mid-fight?** Log in again: **Rejoin Raid** takes your hero back from the bot that held it.

Offline works the same way: your heroes and their positions are kept on your computer, and **Esc → Face
the Dragon** starts the raid with four bots.

## Roadmap

Emberfall grows in layers: first a world worth walking through, then reasons to walk through it.

**Done**
- [x] Procedural terrain: fBm, ridges, hydraulic and thermal erosion, biomes, mountains with lookouts
- [x] Trees: fantasy species per biome (willow, elder, parasol, savanna, crook), recoloured by palette
- [x] Rivers: springs to the sea, a deep river with a stone bridge, shallow fords
- [x] Villages: four themed villages built from one parametric recipe, aged and fitted to the slopes
- [x] Ambience: per-biome moods, painted sky, volumetric fog, sunbeams through the canopy
- [x] Light: every lamp, brazier and crystal lights its surroundings, with subtle particles
- [x] Decoration: 40 themed decorations, gardens and crops, themed paving and building materials
- [x] The raid, five classes, bots, online realms, MMO-style login and hero roster, saved positions
- [x] Biome art: each biome's own painted grass and forest floor, a 3D ground layer of grass, flowers and
      pebbles per biome, and ~10,000 wild props (boulders, logs, ferns, heather, toadstools, glowcaps, reeds)
- [x] Decoration along the paths: milestones, fingerposts, fences, wagons and a wayside shrine on every road
      between villages, each in its village's style ([docs/BIOME_ART.md](docs/BIOME_ART.md))
- [x] **Millbrook's story:** the first village's questline, from Tobin's broken cart to the First Seal, with
      levels earned from quests, loot and an inventory
- [x] **Monsters:** giant rats, the Rat Queen, flying crows that dive at you, wild boars and grey wolves
- [x] **The first dungeon, the Rat Warrens:** a cavern under the granary with packs, a rat shaman and the
      Rat King (tail swap, swarm, plague pools), a dungeon finder that fills the party with bots, and a parchment map
- [x] Inns with a keeper behind every bar

**Next**
- [ ] **Mountains and terrain:** more realistic, more beautiful mountains, cliffs and valleys
- [ ] **Trader huts, phase one:** huts along the roads with a merchant NPC who sells to heroes
- [ ] **Trader huts, phase two:** step inside; with items, weapons and armour, heroes repair their gear there
- [ ] **Story:** the other three villages' questlines, on to the Ashen Causeway and the dragon
- [ ] **Dungeons 2–4:** one under each of the other villages
- [ ] **Kingdom generation:** castles, towns and kingdoms generated by the same pipeline as the villages

## Download and play

Get the latest build from the [Releases page](https://github.com/vitvara/emberfall/releases). There's
nothing to install.

- **Windows:** download `Emberfall-windows.zip`, unzip it and run `Emberfall.exe`. Keep the `.dll` next to
  the `.exe` (it's the terrain library). If SmartScreen warns, click **More info → Run anyway**.
- **macOS:** download `Emberfall-macos.dmg`, open it and drag `Emberfall.app` to Applications. The first
  time, **right-click → Open** (or System Settings → Privacy & Security → **Open Anyway**), because the app
  isn't notarized. If macOS says the app is damaged, run
  `xattr -dr com.apple.quarantine /Applications/Emberfall.app` once.

### Controls

| | |
|---|---|
| Move · jump · camera | **WASD** · **Space** · right-drag to turn, mouse wheel to zoom, **V** to switch view |
| Target | left-click or **Tab** · **F1–F5** for party members |
| Skills | **1–7** (7 is a ground skill: click to place it) · hover a button for its tooltip |
| Windows | **C** character sheet · **M** world map · **Enter** chat · **F** answer a dialog |
| Esc | Game menu: War Party, Character Select, Log Out, Exit (in a raid: Surrender, Quit) |

**Aggro:** a taunt (the Warden's Challenging Shout) holds a monster on the tank for 20 s. Without one, a
monster attacks whoever has dealt it the most damage.

## Run from source

```sh
./run.sh                  # play
./run.sh editor           # open in the Godot editor
./run.sh server           # dedicated realm on port 24565 (no window)
./run.sh sim arcanist 5   # headless balance test: 5 all-bot fights
```

Godot 4.7 is expected at `~/Applications/Godot.app`; set `GODOT=/path/to/Godot` to use another copy.

**Rebuild the world** (it's baked to `assets/world/prologue/`, shared by clients and the realm):

```sh
Godot --headless --path . --script res://scripts/procgen/dev/bake_prologue.gd   # about a minute
```

**Rebuild the art** (Blender scripts paint the textures and build the models):

```sh
blender -b --python-exit-code 1 -P art/tex/building.py          # building tone textures
blender -b --python-exit-code 1 -P art/tex/terrain.py           # ground and paving
blender -b --python-exit-code 1 -P art/models/village_decor.py  # decorations and crops
blender -b --python-exit-code 1 -P art/models/building_kit.py   # doors, windows, chimneys, signs
```

### Art packs (not in this repo)

Characters, animations, nature and some props come from [Quaternius](https://quaternius.com) packs. Some of
their licences don't allow sharing the raw files, so they're git-ignored and ship only inside the game
builds. Without them the game still runs, with simple shapes instead. To get the full look from source,
download the free (Standard) versions and copy their glTF/GLB exports into `assets/models/quaternius/`:

| Pack | Copy into |
|---|---|
| Characters - Fantasy Races Kit (GLB) | `assets/models/quaternius/` (the four race `.glb` files and their textures) |
| Modular Character Outfits - Fantasy (glTF) | `assets/models/quaternius/outfits/` |
| Universal Animation Library and Universal Animation Library 2 (Unreal-Godot GLB) | `assets/models/quaternius/anim/` |
| Stylized Nature MegaKit (glTF and textures) | `assets/models/quaternius/nature/` |
| Fantasy Props MegaKit (glTF) | `assets/models/quaternius/props/` |
| Medieval village buildings (FBX) | `assets/models/quaternius/buildings/` |

Then run `./run.sh editor` once so Godot imports them.

### Dev flags

After `--`:

| Flag | What it does |
|---|---|
| `--prologue=<class> [--at=<village>\|bridge\|ford\|wade\|lookout0\|x,z]` | Start on the island as a new hero, anywhere (`wade`: walk back and forth across the ford, after `--wade-delay=<sec>`, at `--wade-speed=<m/s>`) |
| `--prologuebot [--pshots=<dir>]` | A bot walks the whole island road and reports leg times, stuck spots and FPS |
| `--autostart=<class> [--autoplay]` | Start the raid right away (bots can play your hero) |
| `--menu=<screen>`, `--menu=demo [--sel=N]` | Open a menu screen; `demo` shows character select with sample heroes |
| `--orbit=<village>[,r,h,deg/s,start,up] --clean` | A camera circling a village (speed 0 for a still), UI hidden |
| `--walkshot=woods\|village\|bridge [--walkvillage=<id>] --clean` | The hero walks a stretch of road with a film camera |
| `--herocam=x,y,z`, `--cam=x,y,z,lx,ly,lz` | Fixed camera following the hero, or at a world position |
| `--screenshot=<file.png> --shot-at=<sec> [--shot-after-load=<sec>] [--shots=N --shot-every=<sec>]` | Screenshots and frame series (they wait for the world to load) |
| `--uitest=<port> [--shots=<dir>]`, `--uitestoff` | Front-end round trip against a local realm (register, heroes, positions, raid), or offline |
| `--perf [--perfoff=fx,shadow,terrain,glow,lights,grass,atmos,rays]` | Print FPS, draw calls and triangles; switch parts off to compare |
| `--fxtest=<skill_id>`, `--speed=4`, `--zoom=6` | Loop a skill's visuals, speed up time, set the camera distance |

Smooth clips come from Godot's movie mode, e.g.
`Godot --path . --write-movie out/f.png --fixed-fps 30 -- --prologue=warden --walkshot=woods --clean --quit-at=18`.

## Code map

| Path | What it does |
|---|---|
| `scripts/data/game_data.gd` | Class stats, skills, auras and boss numbers |
| `scripts/core/` | Combat: units (stats, casting, auras, aggro), the raid loop, ground telegraphs, ground skills |
| `scripts/ai/` | Bot AI for every role, the dragon's phases, whelps, open-world monsters |
| `scripts/player/player_controller.gd` | Input, camera, targeting |
| `scripts/main.gd` | Modes (offline, online client, dedicated realm), the menu backdrop, headless sim, dev flags |
| `scripts/net/net.gd` | Networking: accounts and heroes, saved positions, the shared world, war parties, chat, raid sync |
| `scripts/net/accounts.gd` | Realm accounts (PBKDF2) and each account's heroes |
| `scripts/ui/menu_ui.gd` | Login, Change Realm, character select and create, game menu, War Party window, rejoin |
| `scripts/ui/loading_screen.gd` | The loading screen, which lifts only when every village is built |
| `scripts/ui/hud.gd`, `ui_theme.gd`, `cursors.gd` | Raid HUD, the medieval UI kit generated in code, painted cursors |
| `scripts/procgen/terrain_gen.gd` | Heightmaps: fBm, ridges, erosion, flow, site scores |
| `scripts/procgen/road_gen.gd` | Roads: A* with grade cost, smoothing, carving, stairs |
| `scripts/procgen/village_gen.gd` | Village layout: main roads, lanes, the square, plots, fitting houses to the slope |
| `scripts/procgen/building_gen.gd` | The parametric house, inn, tower and well, with palette materials and the age field |
| `scripts/procgen/village_themes.gd` | Village themes: materials, paving, lanterns, decorations, gardens, lights |
| `scripts/procgen/village_decor.gd` | Places the gardens, lanterns and decorations |
| `scripts/procgen/prologue_gen.gd` | The island: route, terrain, rivers, roads, villages, ground and trees (baked) |
| `scripts/procgen/palettes.gd` | Every biome's and village's palette |
| `scripts/world/prologue_world.gd`, `prologue_data.gd` | The baked island in the game: villages, trees, water, bridge, lights |
| `scripts/world/hub_world.gd` | The open world: loading, other players, chat, sky |
| `scripts/world/world_terrain.gd` | Terrain3D ground, biome and paving textures |
| `scripts/world/atmosphere.gd` | Moods, haze, fog, drifting seeds and leaves, fireflies, sunbeams |
| `scripts/world/world_map.gd`, `ground_cover.gd` | World map and minimap, grass and flower tufts |
| `scripts/visuals/` | Rigged heroes and monsters, weapons, the dragon, skill effects, projectiles, trails |
| `shaders/` | Palette ramp, leaves, rivers, sea, lava, sky, sunbeams, shields, portal |
| `art/tex/`, `art/models/` | Blender scripts that paint textures and build trees, houses, decorations |

## Credits

| | |
|---|---|
| [Terrain3D](https://github.com/TokisanGames/Terrain3D) 1.1 | MIT (`addons/terrain_3d/`) |
| [Godot Road Generator](https://github.com/TheDuckCow/godot-road-generator) 0.9.5 | MIT (`addons/road-generator/`) |
| Medieval Weapons Pack by Quaternius | CC0 (`assets/models/weapons/`) |
| Boss model "DRAGO" by Oscar Creativo | CC BY 4.0, see `assets/models/dragon/CREDITS.md` (client only) |
| Skill icons from game-icons.net | CC BY 3.0, see `assets/icons/CREDITS.md` |
| Cinzel and IM Fell English | SIL Open Font License (`assets/fonts/`) |
| Characters, animations, nature, props | [Quaternius](https://quaternius.com) (git-ignored, in builds only) |
