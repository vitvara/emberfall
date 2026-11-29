"""Painted tileable textures for props: planks, dark posts, stone, iron (512 px, wood grain runs along V).

Run:  blender -b --python-exit-code 1 -P art/tex/props.py   (art/models/props.py runs it too)
Writes assets/env/props/tex/<name>_alb.png and <name>_nrm.png.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

N = 512
OUT = os.path.join(P.ROOT, "assets", "env", "props", "tex")


def _grain(rng, boards):
    """Vertical wood grain: noise stretched along V, split into boards with dark seams."""
    g = P.norm(P.blur(rng.standard_normal((N, N)) * 1.0, 1.0))
    # stretch: average along V with a periodic box filter (roll-sum)
    acc = np.zeros_like(g)
    for k in range(-24, 25, 3):
        acc += np.roll(g, k, axis=0)
    grain = P.norm(acc)
    x = np.arange(N)[None, :] / N
    warp = P.noise(N, 40, rng) * 0.03
    seam = np.abs(((x + warp) * boards) % 1.0 - 0.5) * 2.0         # 1 at the seams
    seams = P.smooth(seam, 0.9, 0.97)
    plank = np.floor(((x + warp) * boards) % boards)
    shade = P.per_cell(np.broadcast_to(plank.astype(np.int32), (N, N)), rng)
    return grain, seams, shade


def wood(rng):
    grain, seams, shade = _grain(rng, 4)
    knots = P.pebbles(N, rng, count=10, size=(5, 9))
    h = P.norm(grain * 0.5 + (1 - seams) * 0.5 - knots * 0.2)
    pal = P.ramp([(0.0, "#5a3a20"), (0.5, "#8a5e34"), (1.0, "#b98a52")])
    col = pal(np.clip(grain * 0.55 + shade * 0.35 + 0.1, 0, 1))
    col = P.mix(col, P.ramp([(0, "#2a1a0e"), (1, "#3a2414")])(grain), seams * 0.9 + knots * 0.6)
    return P.finish(col, h, rough=0.85, light=0.7, cavity=0.7, bump=3.0)


def wood_dark(rng):
    grain, seams, shade = _grain(rng, 1)
    rough = P.noise(N, 3, rng)
    h = P.norm(grain * 0.7 + rough * 0.3)
    pal = P.ramp([(0.0, "#2b1d13"), (0.5, "#4d3522"), (1.0, "#6e5034")])
    col = pal(np.clip(grain * 0.7 + rough * 0.2 + shade * 0.1, 0, 1))
    moss = P.smooth(P.noise(N, 30, rng), 0.65, 0.85)
    col = P.tint(col, "#4c6a26", moss * 0.6)
    return P.finish(col, h, rough=0.9, light=0.7, cavity=0.7, bump=3.0)


def stone(rng):
    big = P.noise(N, 30, rng)
    fine = P.noise(N, 3, rng)
    cracks, edge, _ = P.voronoi_stones(N, 6, rng)
    h = P.norm(big * 0.5 + fine * 0.3 + P.smooth(edge, 0.0, 0.03) * 0.2)
    pal = P.ramp([(0.0, "#4a463f"), (0.5, "#7a7266"), (1.0, "#a59b8a")])
    col = pal(np.clip(big * 0.6 + fine * 0.4, 0, 1))
    col = P.tint(col, "#506b2a", P.smooth(P.noise(N, 25, rng), 0.6, 0.8) * 0.7)   # moss
    return P.finish(col, h, rough=0.9, light=0.75, cavity=0.7, bump=4.0)


def iron(rng):
    big = P.noise(N, 20, rng)
    fine = P.noise(N, 2, rng)
    h = P.norm(big * 0.5 + fine * 0.5)
    pal = P.ramp([(0.0, "#1d1b1a"), (0.6, "#34302c"), (1.0, "#55504a")])
    col = pal(h)
    col = P.tint(col, "#6b3d1f", P.smooth(big, 0.65, 0.85) * 0.5)   # rust
    return P.finish(col, h, rough=0.6, light=0.6, cavity=0.5, bump=2.0)


TEXTURES = [("wood", wood), ("wood_dark", wood_dark), ("stone", stone), ("iron", iron)]


def build():
    os.makedirs(OUT, exist_ok=True)
    for i, (name, fn) in enumerate(TEXTURES):
        alb, nrm = fn(np.random.default_rng(300 + i))
        P.save_png(os.path.join(OUT, name + "_alb.png"), alb)
        P.save_png(os.path.join(OUT, name + "_nrm.png"), nrm)


if __name__ == "__main__":
    build()
