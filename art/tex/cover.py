"""Biome ground cover: the painted alpha cards scattered near the camera (scripts/world/ground_cover.gd), one row
of four cells per biome, every colour from the biome's palette (scripts/procgen/palettes.gd).

Run:  blender -b --python-exit-code 1 -P art/tex/cover.py
Writes assets/env/foliage/cover_biomes.png: 4 cells (512 px) across, one row per biome in the order of
PrologueData.GROUND_BIOMES (meadow, hills, autumn, mystic, highland); RGBA, straight alpha, the root at the bottom
centre of each cell. Plus art/out/cover_preview.png (over each biome's soil).

  cell     0 short grass   1 tall grass / sprigs   2 flowers A             3 flowers B
  meadow   lush blades     tall wispy grass        buttercups              daisies and violets
  hills    fine turf       tall grass, bracken     bluebells               daisies
  autumn   golden grass    bronze bracken          red toadstools          fallen-leaf grass
  mystic   teal blades     curled glow fronds      glowing bell-flowers    glowcap mushrooms
  highland straw tussock   heather sprigs          gorse                   thistles

Cells 2 and 3 of the mystic row glow a little in the game (GroundCover marks them).
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import foliage as F  # noqa: E402
import painter as P  # noqa: E402
from biome_ground import palette, tones  # noqa: E402

C = F.C
OUT = os.path.join(P.ROOT, "assets", "env", "foliage")
BIOMES = ["meadow", "hills", "autumn", "mystic", "highland"]   # PrologueData.GROUND_BIOMES


def blades_in(pal, refs):
    """Set the blade colours (root, mid, tip, sunlit tip) from palette tones."""
    F.ROOT_COL, F.MID_COL, F.TIP_COL, F.SUN_COL = [np.array(c, np.float32) for c in tones(pal, refs)]


def spike(cell, rng, x0, length, lean, col_dark, col_light, dots=26, r=(5, 8), stem_w=2.2):
    """A stem with small blossoms clustered up its top half (heather, foxglove-like sprigs)."""
    F.blade(cell, rng, x0, length, lean, stem_w, 0.6, 0.0, stem=True)
    y0 = C - 2.0
    for k in range(dots):
        t = 0.45 + 0.55 * (k / dots) + rng.uniform(-0.03, 0.03)
        x = x0 + lean * length * t * t + rng.uniform(-6, 6) * (1.2 - t)
        y = y0 - length * t * (1.0 - 0.28 * abs(lean))
        c = P.mix(col_dark, col_light, rng.uniform(0.2, 1.0) * (0.5 + 0.5 * t))
        cell.stamp(x, y, rng.uniform(r[0], r[1]) * (1.15 - 0.4 * t), c, light_dir=(-0.8, -0.6))


def bells(cell, rng, n, col_dark, col_light, stem_h=(0.5, 0.8)):
    """Arching stems with small bells hanging down one side (bluebells, glow bells)."""
    for _ in range(n):
        x0 = C * (0.5 + rng.uniform(-0.14, 0.14))
        lean = rng.uniform(0.25, 0.5) * rng.choice([-1, 1])
        ln = rng.uniform(stem_h[0], stem_h[1]) * C
        F.blade(cell, rng, x0, ln, lean, 2.4, 0.6, 0.0, stem=True)
        for k in range(5):
            t = 0.55 + 0.09 * k
            x = x0 + lean * ln * t * t
            y = C - 2.0 - ln * t * (1.0 - 0.28 * abs(lean)) + 22
            c = P.mix(col_dark, col_light, rng.uniform(0.3, 1.0))
            cell.stamp(x, y, rng.uniform(9, 12), c * 0.85, light_dir=(-0.8, -0.6))
            cell.stamp(x - 2, y - 4, rng.uniform(5, 7), c, light_dir=(-0.8, -0.6))


def mushroom(cell, rng, cx, h, r, cap_dark, cap_light, stalk, spots=None):
    """A toadstool: a pale stalk and a domed cap lit from the top-left, white spots if given."""
    y0 = C - 2.0
    for i in range(int(h)):
        cell.stamp(cx + np.sin(i * 0.05) * 2, y0 - i, r * 0.22 * (1.1 - 0.2 * i / h), stalk, light_dir=(-0.8, -0.6))
    top = y0 - h
    for j in range(int(r * 0.7)):
        t = j / (r * 0.7)
        w = r * np.sqrt(max(1.0 - t * t, 0.0))
        c = P.mix(cap_dark, cap_light, 0.3 + 0.7 * t)
        for x in np.arange(-w, w + 1, 3.0):
            cell.stamp(cx + x, top - j + 6, 3.2, c * (1.0 + 0.15 * (-x / max(w, 1))), None)
    if spots is not None:
        for _ in range(int(r / 4)):
            a = rng.uniform(-0.8, 0.8)
            cell.stamp(cx + np.sin(a) * r * 0.7, top - r * 0.35 * np.cos(a) + 4, rng.uniform(2.5, 4.5), spots)


def fronds(cell, rng, n, col_dark, col_light, tip_col, length=(0.6, 0.9)):
    """Curled fern fronds: a stem rising and rolling into a spiral at the tip, leaflets along it."""
    for _ in range(n):
        x0 = C * (0.5 + rng.uniform(-0.12, 0.12))
        side = rng.choice([-1, 1])
        ln = rng.uniform(length[0], length[1]) * C
        steps = 60
        x, y = x0, C - 2.0
        ang = -np.pi / 2 + side * rng.uniform(0.05, 0.3)
        seg = ln / steps
        for k in range(steps):
            t = k / steps
            ang += side * (0.01 + 0.5 * max(t - 0.62, 0) ** 1.2)
            x += np.cos(ang) * seg * (1.0 - 0.5 * max(t - 0.7, 0))
            y += np.sin(ang) * seg * (1.0 - 0.5 * max(t - 0.7, 0))
            c = P.mix(col_dark, col_light, t)
            cell.stamp(x, y, 3.4 * (1.0 - 0.6 * t) + 0.8, c, (-0.8, -0.6))
            if k % 3 == 1 and t < 0.75:
                for s in (-1, 1):   # a leaflet: a short tapering stroke out from the stem, curving up
                    ll = 34 * (1.0 - t) + 8
                    for j in range(10):
                        u = j / 9
                        a2 = ang + s * (1.3 - 0.5 * u)
                        cell.stamp(x + np.cos(a2) * ll * u, y + np.sin(a2) * ll * u - 4 * u, 4.5 * (1.0 - 0.7 * u) + 0.6,
                                   P.mix(col_dark, col_light, t * 0.7 + 0.3 * u), (-0.8, -0.6))
        cell.stamp(x, y, 6, tip_col, None)


def leaf_tufts(cell, rng, n, cols, size=(10, 16)):
    """Fallen leaves caught in the grass: flat ellipses near the ground, a few tipped up."""
    for _ in range(n):
        cx = C * (0.5 + rng.uniform(-0.17, 0.17))
        cy = C - rng.uniform(C * 0.05, C * 0.3)
        rx = rng.uniform(size[0], size[1])
        c = np.array(cols[rng.integers(len(cols))], np.float32) * rng.uniform(0.9, 1.05)
        for k in range(int(rx)):
            t = k / rx - 0.5
            cell.stamp(cx + t * rx * 2 * np.cos(0.3), cy + t * rx * 0.5, rx * 0.42 * np.sqrt(max(0.25 - t * t, 0)) * 2 + 0.6,
                       c, (-0.8, -0.6))


def row(biome, rng):
    pal = palette(biome)
    acc = pal["accent"]
    cells = [F.Cell() for _ in range(4)]
    if biome == "meadow":
        blades_in(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])
        F.grass(cells[0], rng, 72, (0.45, 0.85), 0.6, (6.0, 9.5))
        F.grass(cells[1], rng, 46, (0.7, 0.98), 0.55, (4.5, 7.0), root_w=0.12)
        F.grass(cells[2], rng, 40, (0.35, 0.7), 0.8, (6.0, 9.0))
        F.flowers(cells[2], rng, 6, [acc[0]], acc[1], (0.6, 0.9), 0.4)
        F.grass(cells[2], rng, 12, (0.25, 0.45), 0.9, (6.0, 8.5))
        F.grass(cells[3], rng, 40, (0.35, 0.7), 0.8, (6.0, 9.0))
        F.flowers(cells[3], rng, 5, [acc[2], acc[2], acc[3]], acc[0], (0.5, 0.8), 0.45)
        F.grass(cells[3], rng, 12, (0.25, 0.45), 0.9, (6.0, 8.5))
    elif biome == "hills":
        blades_in(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])
        F.grass(cells[0], rng, 90, (0.3, 0.6), 0.75, (5.0, 8.0))
        F.grass(cells[1], rng, 40, (0.65, 0.95), 0.5, (4.5, 7.0), root_w=0.12)
        fronds(cells[1], rng, 3, pal["foliage"][1], pal["foliage"][2], pal["foliage"][3], (0.5, 0.7))
        F.grass(cells[2], rng, 34, (0.3, 0.6), 0.8, (5.0, 8.0))
        bells(cells[2], rng, 6, acc[3] * 0.7, acc[3])
        F.grass(cells[3], rng, 40, (0.3, 0.6), 0.8, (5.0, 8.0))
        F.flowers(cells[3], rng, 6, [acc[2]], acc[0], (0.4, 0.65), 0.45)
    elif biome == "autumn":
        blades_in(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])
        F.grass(cells[0], rng, 70, (0.45, 0.85), 0.65, (6.0, 9.5))
        F.grass(cells[1], rng, 20, (0.6, 0.9), 0.5, (4.5, 7.0), root_w=0.12)
        fronds(cells[1], rng, 4, pal["foliage"][0], pal["foliage"][2], pal["foliage"][3], (0.6, 0.9))
        F.grass(cells[2], rng, 26, (0.25, 0.5), 0.9, (5.0, 8.0))
        for k in range(3):
            mushroom(cells[2], rng, C * (0.35 + 0.15 * k + rng.uniform(-0.04, 0.04)), rng.uniform(70, 150),
                     rng.uniform(40, 62), acc[1] * 0.7, acc[1], acc[2] * 0.9, spots=acc[2])
        F.grass(cells[2], rng, 10, (0.15, 0.3), 0.9, (5.0, 8.0))
        F.grass(cells[3], rng, 50, (0.4, 0.75), 0.75, (6.0, 9.0))
        leaf_tufts(cells[3], rng, 14, pal["foliage"][1:4])
    elif biome == "mystic":
        blades_in(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])
        F.grass(cells[0], rng, 60, (0.4, 0.8), 0.7, (6.0, 9.5))
        fronds(cells[1], rng, 4, pal["grass"][1], pal["grass"][3], pal["foliage"][3], (0.55, 0.9))
        F.grass(cells[2], rng, 24, (0.3, 0.6), 0.8, (5.0, 8.0))
        bells(cells[2], rng, 6, acc[0] * 0.7, acc[1])
        F.grass(cells[3], rng, 20, (0.2, 0.45), 0.9, (5.0, 8.0))
        for k in range(4):
            mushroom(cells[3], rng, C * (0.3 + 0.13 * k + rng.uniform(-0.03, 0.03)), rng.uniform(80, 190),
                     rng.uniform(28, 46), pal["foliage"][2], pal["foliage"][3], pal["soil"][3], spots=acc[2])
    elif biome == "highland":
        blades_in(pal, ["soil:1", "grass:1", "grass:2", "grass:3"])
        F.grass(cells[0], rng, 80, (0.4, 0.75), 1.0, (4.0, 6.5), root_w=0.1)
        F.grass(cells[1], rng, 16, (0.3, 0.6), 0.8, (4.0, 6.0))
        for _ in range(7):
            spike(cells[1], rng, C * (0.5 + rng.uniform(-0.14, 0.14)), rng.uniform(0.45, 0.75) * C, rng.uniform(-0.35, 0.35),
                  acc[0] * 0.8, acc[1])
        F.grass(cells[2], rng, 18, (0.3, 0.55), 0.8, (4.0, 6.0))
        for _ in range(6):
            spike(cells[2], rng, C * (0.5 + rng.uniform(-0.12, 0.12)), rng.uniform(0.5, 0.85) * C, rng.uniform(-0.4, 0.4),
                  acc[3] * 0.85, acc[3], dots=34, r=(6, 10), stem_w=3.0)
        F.grass(cells[3], rng, 30, (0.35, 0.65), 0.8, (4.0, 6.5))
        F.flowers(cells[3], rng, 4, [acc[0], acc[1]], pal["foliage"][1], (0.6, 0.9), 0.35)
    return [F.finish(c) for c in cells]


def main():
    rng = np.random.default_rng(77)
    rows, prev = [], []
    for b in BIOMES:
        cells = row(b, rng)
        r = np.concatenate(cells, axis=1)
        rows.append(r)
        soil = np.broadcast_to(palette(b)["soil"][1], r.shape[:2] + (3,))
        prev.append(P.mix(soil, r[..., :3], r[..., 3]))
        print("cover", b)
    atlas = np.concatenate(rows, axis=0)
    P.save_png(os.path.join(OUT, "cover_biomes.png"), atlas)
    sheet = np.concatenate(prev, axis=0)[::2, ::2]
    P.save_png(os.path.join(P.ROOT, "art", "out", "cover_preview.png"), sheet)


main()
