"""Painted, tileable terrain textures for Terrain3D.

Run:  blender -b --python-exit-code 1 -P art/tex/terrain.py [-- sand ...]   (names: build only those)
Writes assets/env/terrain/<name>_alb.png (RGB albedo + height in A) and <name>_nrm.png (RGB normal +
roughness in A), plus art/out/terrain_preview.png (all albedos side by side).

The look comes from painting the light into the albedo, the way hand-painted games do it: every texture
gets a height field, then colour = palette(height, variation) * baked sun from the top-left + dark
crevices. Everything is periodic (FFT noise, wrapped distances), so it tiles.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

N = 1024
ROOT = P.ROOT
OUT = os.path.join(ROOT, "assets", "env", "terrain")


def grass(rng):
    # Soft painted grass: fans of blades over a mottled, darker undergrowth, muted olive and sage greens,
    # light tips, slightly blurred like a brush painting
    under = P.noise(N, 30, rng)
    mott = P.noise(N, 8, rng)
    h, tip = P.tufts(N, rng, count=3200, blades=(6, 12), length=(26, 64), spread=1.0)
    h = P.blur(h, 1.1)
    tip = P.blur(tip, 1.1)
    bg = P.ramp([(0.0, "#163d16"), (0.5, "#215a1d"), (1.0, "#2e6e22")])(under * 0.6 + mott * 0.4)
    blade = P.ramp([(0.0, "#2c6a22"), (0.5, "#4a9a2e"), (1.0, "#9ccf4c")])(np.clip(tip * 0.85 + mott * 0.2, 0, 1))
    cover = np.clip(h * 1.6, 0, 1)
    col = P.mix(bg, blade, cover)
    col = P.tint(col, "#1d4a3a", P.smooth(under, 0.65, 0.95) * 0.35)   # cool blue-green hollows
    col = P.tint(col, "#b8d85a", P.smooth(P.noise(N, 70, rng), 0.62, 0.92) * 0.35)   # sunlit patches
    col = P.blur3(col, 0.8)
    hh = P.norm(h * 0.7 + under * 0.3)
    return P.finish(col, hh, rough=0.95, light=0.3, cavity=0.25, bump=1.5)


def moss(rng):
    lumps = P.noise(N, 7, rng) * 0.6 + P.noise(N, 20, rng) * 0.4
    fine = P.noise(N, 2, rng)
    var = P.noise(N, 60, rng)
    h = P.norm(lumps * 0.7 + fine * 0.3)
    pal = P.ramp([(0.0, "#1f3313"), (0.5, "#355620"), (0.85, "#567a2c"), (1.0, "#7f9a3c")])
    col = pal(np.clip(h * 0.75 + var * 0.35 - 0.05, 0, 1))
    return P.finish(col, h, rough=0.95, light=0.5, cavity=0.55, bump=2.5)


def dirt(rng):
    # Dark, rich soil: olive-brown mottling, small pale pebbles, a green tinge where moss creeps in
    base = P.noise(N, 40, rng)
    mid = P.noise(N, 12, rng)
    fine = P.noise(N, 3, rng)
    pebbles = P.pebbles(N, rng, count=420, size=(2.5, 6))
    h = P.norm(base * 0.3 + mid * 0.25 + fine * 0.2 + pebbles * 0.5)
    pal = P.ramp([(0.0, "#2e2416"), (0.45, "#4a3a24"), (0.8, "#64502f"), (1.0, "#7a6440")])
    col = pal(np.clip(base * 0.5 + mid * 0.3 + fine * 0.15 + 0.05, 0, 1))
    col = P.tint(col, "#a08d62", np.clip(pebbles, 0, 1) * 0.7)   # pale pebbles
    col = P.tint(col, "#3e5a22", P.smooth(P.noise(N, 25, rng), 0.6, 0.85) * 0.45)   # moss creeping in
    return P.finish(col, h, rough=0.9, light=0.55, cavity=0.5, bump=3.0)


def cobble(rng):
    stones, edge, cell_id = P.voronoi_stones(N, 150, rng)
    var = P.per_cell(cell_id, rng)  # each stone its own shade
    fine = P.noise(N, 3, rng)
    gaps = 1.0 - P.smooth(edge, 0.0, 0.09)
    h = P.norm(stones * (1.0 - gaps) * (0.85 + 0.15 * fine))
    pal = P.ramp([(0.0, "#4a463f"), (0.5, "#6d6556"), (1.0, "#958a75")])
    col = pal(np.clip(var * 0.6 + stones * 0.35 + fine * 0.1, 0, 1))
    col = P.tint(col, "#8f7150", (var > 0.78) * 0.45)  # some warmer sandstone
    moss_n = P.noise(N, 30, rng)
    soil = P.ramp([(0.0, "#3a2a1b"), (1.0, "#5e4a30")])(fine)
    col = P.mix(col, soil, gaps)
    col = P.tint(col, "#4d6b27", gaps * P.smooth(moss_n, 0.45, 0.7) * 0.9)  # moss in the cracks
    return P.finish(col, h, rough=0.85, light=0.7, cavity=0.8)


def rock(rng):
    warp = P.noise(N, 60, rng) * 70
    yy = (np.arange(N)[:, None] + warp) / N
    strata = 0.5 + 0.5 * np.sin(yy * np.pi * 2 * 7)  # 7 layers per tile (periodic)
    cracks, edge, cell_id = P.voronoi_stones(N, 9, rng)
    fine = P.noise(N, 4, rng)
    big = P.noise(N, 45, rng)
    h = P.norm(strata * 0.45 + big * 0.35 + fine * 0.2) * (0.55 + 0.45 * P.smooth(edge, 0.0, 0.02))
    pal = P.ramp([(0.0, "#3d3833"), (0.5, "#6b625a"), (0.85, "#968a7c"), (1.0, "#b8ad9c")])
    col = pal(np.clip(h * 0.8 + P.per_cell(cell_id, rng) * 0.25, 0, 1))
    return P.finish(col, h, rough=0.88, light=0.75, cavity=0.7)


def forest_floor(rng):
    soil = P.noise(N, 30, rng)
    fine = P.noise(N, 3, rng)
    leaves, leaf_col = P.leaves(N, rng, count=5200, size=(6, 11),
                                colors=["#5a3f22", "#6b4a26", "#7a5a2e", "#4b3820", "#5a5a2a", "#3f4a22"])
    h = P.norm(soil * 0.3 + fine * 0.15 + leaves * 0.7)
    base = P.ramp([(0.0, "#24180e"), (1.0, "#4a3420")])(soil * 0.7 + fine * 0.3)
    col = P.mix(base, leaf_col, np.clip(leaves * 1.5, 0, 1) * 0.8)
    return P.finish(col, h, rough=0.93, light=0.55, cavity=0.6)


def ash(rng):
    base = P.noise(N, 50, rng)
    fine = P.noise(N, 3, rng)
    cinders = P.pebbles(N, rng, count=500, size=(2, 6))
    h = P.norm(base * 0.4 + fine * 0.3 + cinders * 0.5)
    pal = P.ramp([(0.0, "#121010"), (0.6, "#2c2522"), (1.0, "#47403b")])
    col = pal(np.clip(base * 0.7 + fine * 0.3, 0, 1))
    return P.finish(col, h, rough=0.95, light=0.5, cavity=0.5)


def sand(rng):
    # Warm beach sand: soft wind ripples, pale and dark grains, a few small shells and pebbles
    base = P.noise(N, 60, rng)
    mid = P.noise(N, 14, rng)
    fine = P.noise(N, 1.5, rng)
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) / N
    warp = P.noise(N, 50, rng) * 2.0
    ripple = 0.5 + 0.5 * np.sin((y * 34.0 + x * 6.0 + warp * 1.6) * 2.0 * np.pi)
    ripple = ripple ** 2.2
    bits = P.pebbles(N, rng, count=160, size=(2, 5))
    h = P.norm(base * 0.3 + mid * 0.2 + ripple * 0.12 + fine * 0.2 + bits * 0.4)
    pal = P.ramp([(0.0, "#a88a5c"), (0.45, "#cdb07a"), (0.8, "#e2c993"), (1.0, "#efdcae")])
    col = pal(np.clip(base * 0.45 + mid * 0.25 + ripple * 0.1 + fine * 0.2, 0, 1))
    col = P.tint(col, "#f4ead0", np.clip(bits, 0, 1) * 0.6)      # shells and pale pebbles
    col = P.tint(col, "#8c7350", P.smooth(fine, 0.75, 0.95) * 0.35)   # darker grains
    return P.finish(col, h, rough=0.95, light=0.45, cavity=0.35, bump=2.0)


TEXTURES = [  # (name, maker): the order is Terrain3D's texture ids (WorldTerrain.Tex)
    ("grass", grass), ("dirt", dirt), ("rock", rock), ("ash", ash),
    ("moss", moss), ("forest", forest_floor), ("cobble", cobble), ("sand", sand),
]


def main():
    os.makedirs(OUT, exist_ok=True)
    previews = []
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []   # e.g. `-- sand`: build just these
    for i, (name, fn) in enumerate(TEXTURES):
        if only and name not in only:
            continue
        alb, nrm = fn(np.random.default_rng(100 + i))
        P.save_png(os.path.join(OUT, name + "_alb.png"), alb)
        P.save_png(os.path.join(OUT, name + "_nrm.png"), nrm)
        previews.append(alb[::4, ::4, :3])
        if name == "grass":
            P.save_png(os.path.join(ROOT, "art", "out", "grass_crop.png"), alb[:512, :512, :3])
        print("wrote", name)
    sheet = np.concatenate(previews, axis=1)
    P.save_png(os.path.join(ROOT, "art", "out", "terrain_preview.png" if not only else "terrain_preview_part.png"), sheet)


main()
