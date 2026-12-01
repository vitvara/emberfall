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


def _warped_cells(n, count, rng, wx, wy, jitter=0.9):
    """Voronoi over warped coordinates (cell edges bend, not straight): nearest and second distances, the
    nearest cell's id and the offset to its centre (dx, dy), and the cell size. Periodic."""
    pts, cell = P._points(n, count, rng, jitter)
    X = np.arange(n, dtype=np.float32)[None, :] + wx
    Y = np.arange(n, dtype=np.float32)[:, None] + wy
    f1 = np.full((n, n), 1e12, np.float32)
    f2 = np.full((n, n), 1e12, np.float32)
    ids = np.zeros((n, n), np.int32)
    ox = np.zeros((n, n), np.float32)
    oy = np.zeros((n, n), np.float32)
    for k, (px, py) in enumerate(pts):
        dx = (X - px + n / 2) % n - n / 2
        dy = (Y - py + n / 2) % n - n / 2
        d2 = dx * dx + dy * dy
        closer = d2 < f1
        f2 = np.where(closer, f1, np.minimum(f2, d2))
        f1 = np.where(closer, d2, f1)
        ids = np.where(closer, k, ids)
        ox = np.where(closer, dx, ox)
        oy = np.where(closer, dy, oy)
    return np.sqrt(f1), np.sqrt(f2), ids, ox, oy, cell


def rock(rng):
    """Hand-painted mountain stone (the cliffs; projected from the side by Terrain3D). Broad, smooth planes
    of stone, each gently domed and tilted its own way, meeting at soft creases: painted light gives the
    chunky, rounded look of big boulders. Pale cracks run along the creases and branch across the planes,
    each with a soft darker edge. Faint lighter marbling plays over the faces, the broad tones lean cool or
    warm, rain streaks run down and moss sits in the deepest creases. The old warm-grey stone tones."""
    n = N
    wx = (P.noise(n, 45, rng) - 0.5) * 120.0
    wy = (P.noise(n, 45, rng) - 0.5) * 120.0
    # Planes: domed, tilted facets, softened at their meeting lines
    f1, f2, ids, ox, oy, cell = _warped_cells(n, 10, rng, wx, wy)
    ta = (P.per_cell(ids, rng) - 0.5) * 1.4
    tb = (P.per_cell(ids, rng) - 0.5) * 1.4
    lift = P.per_cell(ids, rng)
    r2 = (ox * ox + oy * oy) / (cell * cell)
    planes = (ta * ox + tb * oy) / cell - r2 * 0.9 + lift * 0.35
    crease = 1.0 - P.smooth((f2 - f1) / cell, 0.0, 0.12)
    planes = P.blur(planes - crease * 0.25, 5.0)
    # Cracks: the facets' edges, and a finer network across them, fading in and out
    g1, g2, _, _, _, gcell = _warped_cells(n, 42, rng, wx * 0.6 + (P.noise(n, 12, rng) - 0.5) * 20.0,
                                           wy * 0.6 + (P.noise(n, 12, rng) - 0.5) * 20.0)
    e_big = (f2 - f1) / cell
    e_small = (g2 - g1) / gcell
    fade = P.smooth(P.noise(n, 50, rng), 0.35, 0.65)
    crack = np.maximum((1.0 - P.smooth(e_big, 0.0, 0.012)) * (0.25 + 0.75 * fade),
                       (1.0 - P.smooth(e_small, 0.0, 0.02)) * fade * fade * 0.8)
    edge = np.maximum((1.0 - P.smooth(e_big, 0.012, 0.045)) * (0.25 + 0.75 * fade),
                      (1.0 - P.smooth(e_small, 0.02, 0.06)) * fade * fade * 0.8)
    mid = P.noise(n, 16, rng)
    fine = P.noise(n, 3, rng)
    big = P.noise(n, 120, rng)
    h = P.norm(planes) * 0.8 + mid * 0.12 + fine * 0.03 - crack * 0.05
    h = P.norm(h)
    pal = P.ramp([(0.0, "#463f38"), (0.35, "#6a6157"), (0.7, "#90857a"), (1.0, "#b2a796")])
    col = pal(np.clip(h * 0.6 + lift * 0.15 + big * 0.2 + mid * 0.1 - 0.02, 0, 1))
    col = P.tint(col, "#6c6f72", P.smooth(P.noise(n, 110, rng), 0.55, 0.85) * 0.35)   # cooler grey patches
    col = P.tint(col, "#8c7559", P.smooth(P.noise(n, 110, rng), 0.6, 0.9) * 0.3)      # warmer ochre ones
    # Marbling: faint lighter web over the faces (as light plays on wet stone)
    marb = 1.0 - P.smooth(np.abs(P.noise(n, 9, rng) - 0.5), 0.0, 0.035)
    col = P.tint(col, "#b9ad99", marb * P.smooth(P.noise(n, 40, rng), 0.4, 0.8) * 0.18)
    # Rain streaks down the face, moss deep in the creases
    rain = P.blur(np.repeat(rng.random((1, n)).astype(np.float32), n, axis=0), 5.0)
    col = P.tint(col, "#3e3a33", P.smooth(rain, 0.65, 0.95) * P.noise(n, 40, rng) * 0.2)
    col = P.tint(col, "#56653a", crease * P.smooth(P.noise(n, 20, rng), 0.55, 0.8) * 0.45)
    # Cracks: pale core, soft darker lip
    col = P.tint(col, "#3f3832", np.clip(edge - crack, 0, 1) * 0.35)
    col = P.tint(col, "#d3c7b1", crack * 0.55)
    col = P.blur3(col, 0.6)
    return P.finish(col, h, rough=0.85, light=0.6, cavity=0.35, bump=2.5)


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


# ------------------------------------------------------------------ village paving (VillageThemes path kinds)
# Painted in neutral greys/browns: the game re-colours them by luminance from the village palette
# (WorldTerrain._path_textures), so what matters here is the tone: joints darkest, faces mid to light.

def _lat(x, y):
    return ((x + y) % 2 == 0) & ((x - y) % 4 == 0)


def brick_path(rng):
    """Herringbone brick (Emberleaf): 2:1 bricks, 8 brick-lengths per tile, pillowy faces, each brick its
    own shade, deep joints with a little soil and moss."""
    u = N / 16.0                                              # one unit = half a brick (period 4 units)
    y, x = np.mgrid[0:N, 0:N].astype(np.float32) / u
    cx, cy = np.floor(x).astype(np.int64), np.floor(y).astype(np.int64)
    # Which brick owns each cell: H bricks on the lattice (1,1),(2,-2) cover (o, o+(1,0)); V bricks at
    # o+(-1,0) cover (o, o+(0,1))
    ox = np.zeros_like(cx)
    oy = np.zeros_like(cy)
    hor = np.zeros(cx.shape, bool)
    for dx, dy, hv, m in [(0, 0, True, _lat(cx, cy)), (-1, 0, True, _lat(cx - 1, cy)),
                          (0, 0, False, _lat(cx + 1, cy)), (0, -1, False, _lat(cx + 1, cy - 1))]:
        ox = np.where(m, cx + dx, ox)   # (exactly one of the four owns each cell)
        oy = np.where(m, cy + dy, oy)
        hor = np.where(m, hv, hor)
    w = np.where(hor, 2.0, 1.0)
    hh = np.where(hor, 1.0, 2.0)
    lx = x - ox
    ly = y - oy
    d = np.minimum(np.minimum(lx, w - lx), np.minimum(ly, hh - ly)) * u   # px to the brick's edge
    bid = (ox * 7919 + oy * 104729 + hor * 13) % 9973
    shade = np.asarray(rng.random(9973), np.float32)[bid]
    fine = P.noise(N, 3, rng)
    h = P.smooth(d, 2.0, 11.0) * (0.85 + 0.15 * shade) * (0.92 + 0.08 * fine)
    chips = P.smooth(P.noise(N, 5, rng), 0.84, 0.9)
    h = P.norm(h * (1.0 - chips * 0.5))
    pal = P.ramp([(0.0, "#5a3a2a"), (0.5, "#8c5a40"), (1.0, "#b8805c")])
    col = pal(np.clip(shade * 0.65 + fine * 0.25 + P.noise(N, 40, rng) * 0.2, 0, 1))
    gaps = 1.0 - P.smooth(d, 1.0, 4.0)
    col = P.mix(col, P.ramp([(0.0, "#1e1610"), (1.0, "#34261a")])(fine), gaps)
    return P.finish(col, h, rough=0.85, light=0.7, cavity=0.75, bump=4.0)


def flagstone(rng):
    """Big irregular flagstones (Hollowmere): flat, slightly tilted slabs, worn soft edges, dark soil joints."""
    f1, f2, ids, cell = P.voronoi(N, 36, rng, jitter=0.9)
    edge = (f2 - f1) / cell
    tone = P.per_cell(ids, rng)
    lift = P.per_cell(ids, rng) * 0.15
    fine = P.noise(N, 3, rng)
    h = P.smooth(edge, 0.02, 0.12) * (0.82 + lift + 0.06 * fine)
    h = P.norm(h)
    pal = P.ramp([(0.0, "#4a4844"), (0.5, "#6c6964"), (1.0, "#949089")])
    col = pal(np.clip(tone * 0.6 + fine * 0.2 + P.noise(N, 30, rng) * 0.25, 0, 1))
    gaps = 1.0 - P.smooth(edge, 0.0, 0.05)
    col = P.mix(col, P.ramp([(0.0, "#1a1712"), (1.0, "#2e2a20")])(fine), gaps)
    return P.finish(col, h, rough=0.88, light=0.7, cavity=0.75, bump=4.0)


def hexpave(rng):
    """Moonstone hexes (Glimmerwood): a hex lattice of softly domed pavers, the joints the darkest tone
    (the game maps it to the palette's glow colour), a few cracked or sunk tiles."""
    cols, rows = 10, 12
    pts = []
    for j in range(rows):
        for i in range(cols):
            pts.append(((i + 0.5 * (j % 2) + 0.5) * N / cols, (j + 0.5) * N / rows))
    f1 = np.full((N, N), 1e12, np.float32)
    f2 = np.full((N, N), 1e12, np.float32)
    ids = np.zeros((N, N), np.int32)
    for k, (px, py) in enumerate(pts):
        dd = P._wrap_d(N, px, py)
        closer = dd < f1
        f2 = np.where(closer, f1, np.minimum(f2, dd))
        ids = np.where(closer, k, ids)
        f1 = np.where(closer, dd, f1)
    f1, f2 = np.sqrt(f1), np.sqrt(f2)
    cell = N / cols
    edge = (f2 - f1) / cell
    tone = P.per_cell(ids, rng)
    sunk = (P.per_cell(ids, rng) > 0.9).astype(np.float32)
    fine = P.noise(N, 3, rng)
    h = P.smooth(edge, 0.03, 0.2) * (1.0 - 0.15 * (f1 / cell) ** 2) * (1.0 - 0.25 * sunk) * (0.94 + 0.06 * fine)
    h = P.norm(h)
    pal = P.ramp([(0.0, "#6a6870"), (0.5, "#8e8c96"), (1.0, "#b4b2bc")])
    col = pal(np.clip(tone * 0.55 + fine * 0.2 + P.noise(N, 40, rng) * 0.25, 0, 1))
    gaps = 1.0 - P.smooth(edge, 0.0, 0.07)
    col = P.mix(col, np.broadcast_to(P.hexc("#0c0c10"), col.shape), gaps)
    return P.finish(col, h, rough=0.8, light=0.6, cavity=0.4, bump=4.0)


EXTRA = [("brick_path", brick_path), ("flagstone", flagstone), ("hexpave", hexpave)]   # not Terrain3D's base 8

TEXTURES = [  # (name, maker): the order is Terrain3D's texture ids (WorldTerrain.Tex)
    ("grass", grass), ("dirt", dirt), ("rock", rock), ("ash", ash),
    ("moss", moss), ("forest", forest_floor), ("cobble", cobble), ("sand", sand),
]


def main():
    os.makedirs(OUT, exist_ok=True)
    previews = []
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []   # e.g. `-- sand`: build just these
    for i, (name, fn) in enumerate(TEXTURES + EXTRA):
        if only and name not in only:
            continue
        alb, nrm = fn(np.random.default_rng(100 + i if i < len(TEXTURES) else 200 + i))
        P.save_png(os.path.join(OUT, name + "_alb.png"), alb)
        P.save_png(os.path.join(OUT, name + "_nrm.png"), nrm)
        previews.append(alb[::4, ::4, :3])
        if name == "grass":
            P.save_png(os.path.join(ROOT, "art", "out", "grass_crop.png"), alb[:512, :512, :3])
        print("wrote", name)
    sheet = np.concatenate(previews, axis=1)
    P.save_png(os.path.join(ROOT, "art", "out", "terrain_preview.png" if not only else "terrain_preview_part.png"), sheet)


main()
