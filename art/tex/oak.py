"""Painted oak textures: tileable bark and a 2x2 atlas of leaf clumps (alpha cutout cards).

Run:  blender -b --python-exit-code 1 -P art/tex/oak.py   (art/models/oak.py runs it too)
Writes assets/env/trees/tex/oak_bark_alb.png, oak_bark_nrm.png and oak_leaves.png (1024 px, four 512 px
cells: two greens, a sunnier yellow-green, a deep shade green). Preview: art/out/oak_leaves_preview.png.

Like the rest of the kit the light is painted in: each clump is lit from the top left, leaves at the back
are darker and cooler, the front ones lighter with sunlit yellow-green tips on the lit side.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

N = 512
C = 512
OUT = os.path.join(P.ROOT, "assets", "env", "trees", "tex")

LIGHT = np.array([-0.62, -0.78], np.float32)   # towards the light, image space (x right, y down)


# ------------------------------------------------------------------ bark

def bark(rng):
    """Deep vertical furrows between broad plates (grain along V), cross cracks, moss in patches."""
    # Ridges: noise stretched hard along V, warped sideways so the furrows wander
    g = rng.standard_normal((N, N)).astype(np.float32)
    acc = np.zeros_like(g)
    for k in range(-40, 41, 2):
        acc += np.roll(g, k, axis=0)
    ridges = P.norm(P.blur(acc, 1.6))
    warp = (P.noise(N, 30, rng) - 0.5) * 18.0
    xi = (np.arange(N)[None, :] + warp).astype(np.int64) % N
    ridges = ridges[np.arange(N)[:, None], xi]
    plates = P.smooth(ridges, 0.35, 0.62)                       # 1 on the plates, 0 in the furrows
    cracks = P.smooth(P.noise(N, 2.5, rng), 0.78, 0.9) * plates  # small cross cracks on the plates
    fine = P.noise(N, 2, rng)
    h = P.norm(plates * 0.75 + fine * 0.15 - cracks * 0.25 + P.noise(N, 40, rng) * 0.15)
    pal = P.ramp([(0.0, "#1a1712"), (0.35, "#3d362c"), (0.7, "#5c5446"), (1.0, "#80786a")])
    col = pal(np.clip(h * 0.85 + fine * 0.15, 0, 1))
    moss = P.smooth(P.noise(N, 26, rng) * 0.7 + (1 - plates) * 0.3, 0.55, 0.8)
    col = P.tint(col, "#4f6d24", moss * 0.65)
    return P.finish(col, h, rough=0.95, light=0.8, cavity=0.8, bump=6.0)


# ------------------------------------------------------------------ leaf clumps

class Cell:
    def __init__(self):
        self.col = np.zeros((C, C, 3), np.float32)
        self.a = np.zeros((C, C), np.float32)

    def leaf(self, cx, cy, length, width, ang, colour, lit_side, lobes=0.18):
        """One stylised oak leaf: a lobed blade from (cx, cy) pointing along ang, its two halves shaded
        apart by the midrib (the half facing the light lighter)."""
        r = int(length) + 2
        x0, x1 = max(int(cx) - r, 0), min(int(cx) + r + 1, C)
        y0, y1 = max(int(cy) - r, 0), min(int(cy) + r + 1, C)
        if x0 >= x1 or y0 >= y1:
            return
        y, x = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        ca, sa = np.cos(ang), np.sin(ang)
        u = ((x - cx) * ca + (y - cy) * sa) / length            # 0 at the stem .. 1 at the tip
        v = (-(x - cx) * sa + (y - cy) * ca)
        uc = np.clip(u, 0.0, 1.0)
        prof = np.sin(np.pi * uc) ** 0.75 * (1.0 - lobes + lobes * np.cos(uc * np.pi * 7.0)) * width   # lobes
        prof *= (u > 0.04) & (u < 0.99)
        cov = np.clip(prof - np.abs(v) + 0.7, 0.0, 1.0) * (prof > 0)
        if not cov.any():
            return
        side = np.sign(v) * lit_side                            # +1 on the lit half
        c = colour[None, None, :] * (1.0 + 0.13 * side[..., None])
        c = c * (1.0 - 0.18 * np.exp(-(v / 0.9) ** 2))[..., None] * (u < 0.92)[..., None] \
            + c * (u >= 0.92)[..., None]                        # a faint darker midrib
        c *= (0.88 + 0.12 * uc)[..., None]                      # base of the leaf a touch darker
        m = cov[..., None]
        self.col[y0:y1, x0:x1] = self.col[y0:y1, x0:x1] * (1 - m) + c * m
        self.a[y0:y1, x0:x1] = np.maximum(self.a[y0:y1, x0:x1], cov)


def clump(rng, dark, mid, light, sun, count=320, size=(38, 56), spread=0.26, width=(0.3, 0.38), leaf_lobes=0.18):
    """A painted clump of leaves; size = leaf length range (px), spread = how loose the clump is."""
    cell = Cell()
    cx, cy, R = C * 0.5, C * 0.5, C * 0.43
    # The clump's outline: a lumpy disc (a few rounded lobes), so the cards don't read as circles
    lobes = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.25, 0.42), rng.uniform(0.55, 0.75)) for _ in range(5)]
    pts = []
    for _ in range(count * 3):
        a, b, s = lobes[rng.integers(len(lobes))]
        px = cx + np.cos(a) * R * b + rng.normal(0, R * spread * s)
        py = cy + np.sin(a) * R * b + rng.normal(0, R * spread * s)
        d = np.hypot(px - cx, py - cy) / R
        if d < 0.95:
            pts.append((px, py, d))
        if len(pts) >= count:
            break
    pal_d, pal_m, pal_l, pal_s = (P.hexc(c) for c in (dark, mid, light, sun))
    # Depth: leaves near the middle stand in front (the clump bulges towards us); paint back to front
    order = sorted(pts, key=lambda p: (1.0 - p[2]) + rng.uniform(-0.25, 0.25))
    n = len(order)
    for k, (px, py, d) in enumerate(order):
        depth = k / max(n - 1, 1)
        rel = np.array([px - cx, py - cy], np.float32) / R
        lit = float(np.clip((rel @ LIGHT) * 0.9 + 0.5, 0.0, 1.0))        # top-left of the clump faces the sun
        t = depth * 0.55 + lit * 0.45
        if t < 0.4:
            colour = P.mix(pal_d, pal_m, t / 0.4)
        elif t < 0.78:
            colour = P.mix(pal_m, pal_l, (t - 0.4) / 0.38)
        else:
            colour = P.mix(pal_l, pal_s, min((t - 0.78) / 0.22, 1.0))
        colour = colour * rng.uniform(0.9, 1.08) * (0.84 + 0.16 * depth)
        colour = colour + np.array([-0.02, 0.0, 0.03]) * (1.0 - depth)   # cooler at the back
        # Outer leaves point outward (a leafy silhouette); inner ones any way
        out = np.arctan2(py - cy, px - cx)
        ang = out + rng.normal(0, 0.5) if d > 0.55 else rng.uniform(0, 2 * np.pi)
        length = rng.uniform(size[0], size[1]) * (1.0 - 0.15 * d)
        lit_side = 1.0 if np.sin(ang) * LIGHT[0] - np.cos(ang) * LIGHT[1] > 0 else -1.0
        cell.leaf(px - np.cos(ang) * length * 0.5, py - np.sin(ang) * length * 0.5, length,
                  length * rng.uniform(width[0], width[1]), ang, np.clip(colour, 0, 1), lit_side, leaf_lobes)
    return cell


def finish(cell):
    """Fill transparent pixels with nearby colour (no dark fringes once mipmapped)."""
    a = cell.a
    fill = P.blur3(cell.col * a[..., None], 8.0) / np.maximum(P.blur(a, 8.0), 1e-4)[..., None]
    col = np.where(a[..., None] > 0.02, cell.col, np.clip(fill, 0, 1))
    return np.concatenate([np.clip(col, 0, 1), a[..., None]], axis=-1)


def leaves(rng):
    cells = [
        clump(rng, "#163d16", "#2f6f22", "#68a832", "#b6d64e"),
        clump(rng, "#1a4318", "#357826", "#73b136", "#c2dc56"),
        clump(rng, "#24481a", "#47852a", "#8fbf3a", "#d6e05c"),   # sunnier
        clump(rng, "#10331a", "#25602a", "#4f9333", "#9cc74a"),   # deep shade
    ]
    f = [finish(c) for c in cells]
    return np.concatenate([np.concatenate(f[:2], axis=1), np.concatenate(f[2:], axis=1)], axis=0)


def build():
    os.makedirs(OUT, exist_ok=True)
    alb, nrm = bark(np.random.default_rng(510))
    P.save_png(os.path.join(OUT, "oak_bark_alb.png"), alb)
    P.save_png(os.path.join(OUT, "oak_bark_nrm.png"), nrm)
    atlas = leaves(np.random.default_rng(511))
    P.save_png(os.path.join(OUT, "oak_leaves.png"), atlas)
    sky = np.broadcast_to(P.hexc("#8fb4d0"), atlas.shape[:2] + (3,))
    P.save_png(os.path.join(P.ROOT, "art", "out", "oak_leaves_preview.png"), P.mix(sky, atlas[..., :3], atlas[..., 3]))
    print("oak: wrote", OUT)


if __name__ == "__main__":
    build()
