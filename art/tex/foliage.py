"""Painted ground-cover cards (alpha cutout) for the grass and flowers scattered near the camera.

Run:  blender -b --python-exit-code 1 -P art/tex/foliage.py
Writes assets/env/foliage/cover_atlas.png: four 512x512 cells side by side (RGBA, straight alpha):
  0 short dense grass, 1 tall wispy grass, 2 grass with yellow flowers, 3 grass with orange flowers.
The root sits at the bottom centre of each cell; the cards' meshes are built in scripts/world/ground_cover.gd.
Also art/out/foliage_preview.png (the atlas over a soil colour).

Like the terrain, the light is painted in: back blades darker and cooler, front blades lighter, each blade
lit on its left edge, dark at the root and sunlit yellow-green at the tip.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

C = 512
ROOT = P.ROOT
OUT = os.path.join(ROOT, "assets", "env", "foliage")

ROOT_COL = P.hexc("#173d14")
MID_COL = P.hexc("#2f7322")
TIP_COL = P.hexc("#86bf3e")
SUN_COL = P.hexc("#c2dc5c")


class Cell:
    def __init__(self):
        self.col = np.zeros((C, C, 3), np.float32)
        self.a = np.zeros((C, C), np.float32)

    def stamp(self, cx, cy, r, colour, light_dir=None):
        """A soft disc of radius r; light_dir (unit 2D) brightens the side facing it."""
        ri = int(np.ceil(r)) + 1
        x0, x1 = max(int(cx) - ri, 0), min(int(cx) + ri + 1, C)
        y0, y1 = max(int(cy) - ri, 0), min(int(cy) + ri + 1, C)
        if x0 >= x1 or y0 >= y1:
            return
        y, x = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        dx, dy = x - cx, y - cy
        d = np.sqrt(dx * dx + dy * dy)
        cov = np.clip(r + 0.5 - d, 0.0, 1.0)
        c = np.broadcast_to(colour, cov.shape + (3,)).copy()
        if light_dir is not None and r > 0.8:
            s = (dx * light_dir[0] + dy * light_dir[1]) / max(r, 1e-3)
            c *= (1.0 + 0.22 * np.clip(s, -1, 1))[..., None]
        m = cov[..., None]
        self.col[y0:y1, x0:x1] = self.col[y0:y1, x0:x1] * (1 - m) + c * m
        self.a[y0:y1, x0:x1] = np.maximum(self.a[y0:y1, x0:x1], cov)


def blade(cell, rng, x0, length, lean, width, depth, hue, stem=False):
    """A tapered, curving blade from (x0, bottom); depth 0 = at the back (darker), 1 = in front."""
    y0 = C - 2.0
    tip_x = x0 + lean * length
    ctrl_x = x0 + lean * length * 0.25
    tip_y = y0 - length * (1.0 - 0.28 * abs(lean))
    ctrl_y = y0 - length * 0.7
    droop = rng.uniform(0.0, 0.12) * length * np.sign(lean)
    steps = int(length / 1.2) + 2
    shade = 0.62 + 0.38 * depth
    for i in range(steps):
        t = i / (steps - 1)
        x = (1 - t) ** 2 * x0 + 2 * (1 - t) * t * ctrl_x + t * t * (tip_x + droop)
        y = (1 - t) ** 2 * y0 + 2 * (1 - t) * t * ctrl_y + t * t * tip_y
        if stem:
            r = width * (1.0 - 0.3 * t)
            c = P.mix(ROOT_COL, MID_COL, 0.4 + 0.4 * t)
        else:
            r = width * (1.0 - t) ** 0.8 + 0.6
            c = P.mix(ROOT_COL, MID_COL, min(t * 2.0, 1.0)) if t < 0.5 else P.mix(MID_COL, TIP_COL, (t - 0.5) * 2.0)
            c = P.mix(c, SUN_COL, max(t - 0.7, 0) * 1.4 * depth)
        c = c * (1.0 + hue) * shade
        cell.stamp(x, y, r, c, light_dir=(-0.8, -0.6))


def grass(cell, rng, count, length, spread, width, root_w=0.18):
    order = sorted(range(count), key=lambda _: rng.random())
    for k, _ in enumerate(order):
        depth = k / max(count - 1, 1)
        x0 = C * (0.5 + rng.uniform(-root_w, root_w))
        lean = rng.uniform(-spread, spread) * np.sqrt(rng.random()) + (x0 / C - 0.5) * 0.8
        ln = rng.uniform(length[0], length[1]) * C * (1.0 - 0.25 * abs(lean))
        blade(cell, rng, x0, ln, lean, rng.uniform(width[0], width[1]), depth, rng.uniform(-0.08, 0.1))


def flower(cell, rng, cx, cy, r, petal, centre):
    # Five rounded petals round a darker centre, lit from the top-left
    rot = rng.uniform(0, np.pi)
    for i in range(5):
        a = rot + i * 2 * np.pi / 5
        px, py = cx + np.cos(a) * r * 0.62, cy + np.sin(a) * r * 0.5
        lit = 1.0 + 0.18 * (-np.cos(a) * 0.8 - np.sin(a) * 0.6)
        cell.stamp(px, py, r * 0.55, petal * lit * rng.uniform(0.92, 1.05), light_dir=(-0.8, -0.6))
    cell.stamp(cx, cy, r * 0.32, centre)
    cell.stamp(cx - r * 0.1, cy - r * 0.1, r * 0.12, centre * 1.6)


def flowers(cell, rng, n, petals, centre, height, spread):
    heads = []
    for _ in range(n):
        x0 = C * (0.5 + rng.uniform(-0.12, 0.12))
        lean = rng.uniform(-spread, spread)
        ln = rng.uniform(height[0], height[1]) * C
        blade(cell, rng, x0, ln, lean, rng.uniform(2.2, 3.0), 0.6, 0.0, stem=True)
        heads.append((x0 + lean * ln, C - 2.0 - ln * (1.0 - 0.28 * abs(lean))))
    for (hx, hy) in sorted(heads, key=lambda h: h[1]):
        pc = petals[rng.integers(len(petals))]
        flower(cell, rng, hx, hy, rng.uniform(18, 27), P.hexc(pc), P.hexc(centre))


def finish(cell):
    """Fill the transparent pixels with nearby colour (no dark fringes once mipmapped)."""
    x = np.arange(C, dtype=np.float32)
    edge = P.smooth(np.minimum(x, C - 1 - x), 2.0, 40.0)   # (blades fade out before the cell's edge)
    a = cell.a * edge[None, :]
    fill = P.blur3(cell.col * a[..., None], 6.0) / np.maximum(P.blur(a, 6.0), 1e-4)[..., None]
    col = np.where(a[..., None] > 0.02, cell.col, np.clip(fill, 0, 1))
    return np.concatenate([np.clip(col, 0, 1), a[..., None]], axis=-1)


def main():
    rng = np.random.default_rng(31)
    cells = []
    # 0: short dense grass
    c = Cell()
    grass(c, rng, 70, (0.45, 0.85), 0.6, (6.0, 9.5))
    cells.append(c)
    # 1: tall wispy grass
    c = Cell()
    grass(c, rng, 46, (0.7, 0.98), 0.55, (4.5, 7.0), root_w=0.12)
    cells.append(c)
    # 2: grass with yellow flowers
    c = Cell()
    grass(c, rng, 40, (0.35, 0.7), 0.8, (6.0, 9.0))
    flowers(c, rng, 6, ["#f6c62e", "#ffd84a", "#f2b521"], "#b5651a", (0.6, 0.9), 0.4)
    grass(c, rng, 12, (0.25, 0.45), 0.9, (6.0, 8.5))
    cells.append(c)
    # 3: grass with orange flowers (and a yellow one or two)
    c = Cell()
    grass(c, rng, 40, (0.35, 0.7), 0.8, (6.0, 9.0))
    flowers(c, rng, 6, ["#f08a24", "#f47b1c", "#f5a631", "#f6c62e"], "#6e3410", (0.6, 0.9), 0.4)
    grass(c, rng, 12, (0.25, 0.45), 0.9, (6.0, 8.5))
    cells.append(c)
    atlas = np.concatenate([finish(c) for c in cells], axis=1)
    P.save_png(os.path.join(OUT, "cover_atlas.png"), atlas)
    soil = np.broadcast_to(P.hexc("#4a3a24"), atlas.shape[:2] + (3,))
    prev = P.mix(soil, atlas[..., :3], atlas[..., 3])
    P.save_png(os.path.join(ROOT, "art", "out", "foliage_preview.png"), prev)
    print("foliage: wrote", OUT)


if __name__ == "__main__":
    main()
