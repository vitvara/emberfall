"""Painted textures for the other generated trees (the oak's are in art/tex/oak.py): a tileable bark per
species (grain along V) and leaf atlases of four 512 px cells (RGBA, straight alpha).

Run:  blender -b --python-exit-code 1 -P art/tex/trees.py   (art/models/trees.py runs it too)
Writes assets/env/trees/tex/<species>_bark_alb.png / _nrm.png for pine, dead, jungle, birch, and
<species>_leaves.png for pine (needle sprays, stem along U), jungle (three clumps of broad leaves + a cell of
hanging vines, stems along V) and birch (small round leaves, loose clumps). Preview: art/out/trees_leaves_preview.png.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402
import oak as O  # noqa: E402

N = 512
C = 512
OUT = O.OUT


# ------------------------------------------------------------------ barks

def _stretched(rng, reach, sigma):
    """Noise smeared along V (bark grain), periodic."""
    g = rng.standard_normal((N, N)).astype(np.float32)
    acc = np.zeros_like(g)
    for k in range(-reach, reach + 1, 2):
        acc += np.roll(g, k, axis=0)
    return P.norm(P.blur(acc, sigma))


def bark_pine(rng):
    """Reddish-brown plates split by dark vertical fissures."""
    f1, f2, ids, cell = P.voronoi(N, 40, rng, jitter=0.9)
    edge = (f2 - f1) / cell
    plates = P.smooth(edge, 0.02, 0.18)
    # Squash the plates: taller than wide
    plates = np.repeat(plates[::2, :], 2, axis=0)
    ids = np.repeat(ids[::2, :], 2, axis=0)
    flake = P.per_cell(ids, rng)
    fine = P.noise(N, 2, rng)
    h = P.norm(plates * 0.75 + fine * 0.15 + flake * 0.1)
    pal = P.ramp([(0.0, "#1c120d"), (0.4, "#5a3322"), (0.75, "#8a5638"), (1.0, "#a8724c")])
    col = pal(np.clip(h * 0.8 + flake * 0.2, 0, 1))
    return P.finish(col, h, rough=0.95, light=0.8, cavity=0.8, bump=6.0)


def bark_dead(rng):
    """Bleached silver-grey wood, bark peeled away: long splits, darker grain."""
    grain = _stretched(rng, 60, 1.0)
    splits = P.smooth(_stretched(rng, 90, 0.8), 0.78, 0.9)
    fine = P.noise(N, 2, rng)
    h = P.norm(grain * 0.6 + fine * 0.2 - splits * 0.5)
    pal = P.ramp([(0.0, "#2a2622"), (0.35, "#5f5850"), (0.75, "#8f877b"), (1.0, "#b3ab9c")])
    col = pal(np.clip(h, 0, 1))
    col = P.tint(col, "#3a2a1e", P.smooth(P.noise(N, 30, rng), 0.62, 0.85) * 0.5)   # patches of old bark
    return P.finish(col, h, rough=0.9, light=0.75, cavity=0.8, bump=5.0)


def bark_jungle(rng):
    """Smooth grey-green bark with vertical streaks, thick moss and lichen."""
    streak = _stretched(rng, 50, 2.0)
    big = P.noise(N, 40, rng)
    fine = P.noise(N, 2.5, rng)
    h = P.norm(streak * 0.5 + big * 0.3 + fine * 0.2)
    pal = P.ramp([(0.0, "#252a20"), (0.4, "#4b5343"), (0.75, "#6f7662"), (1.0, "#8d9480")])
    col = pal(np.clip(h, 0, 1))
    moss = P.smooth(P.noise(N, 22, rng) * 0.8 + fine * 0.2, 0.5, 0.72)
    col = P.tint(col, "#3f6a1e", moss * 0.75)
    lichen = P.smooth(P.noise(N, 6, rng), 0.8, 0.88)
    col = P.tint(col, "#a7b17a", lichen * 0.5)
    return P.finish(col, P.norm(h + moss * 0.3), rough=0.9, light=0.75, cavity=0.7, bump=5.0)


def bark_birch(rng):
    """Chalk-white bark with black horizontal lenticels and dark knots, greyer and rougher in places."""
    base = P.noise(N, 30, rng)
    fine = P.noise(N, 2, rng)
    col = P.ramp([(0.0, "#bdb6a8"), (0.6, "#e3ddd0"), (1.0, "#f4efe4")])(np.clip(base * 0.6 + fine * 0.4, 0, 1))
    dash = np.zeros((N, N), np.float32)
    for _ in range(260):
        cx, cy = rng.integers(0, N, 2)
        ln = int(rng.uniform(8, 40))
        th = int(rng.integers(1, 4))
        xs = (np.arange(ln) + cx) % N
        for t in range(th):
            dash[(cy + t) % N, xs] = 1.0
    dash = np.clip(P.blur(dash, 0.6) * 2.0, 0, 1)
    knots = P.pebbles(N, rng, count=6, size=(10, 18))
    dark = np.clip(dash + P.smooth(knots, 0.2, 0.6), 0, 1)
    col = P.mix(col, P.hexc("#1b1714"), dark * 0.9)
    h = P.norm(base * 0.3 + fine * 0.3 - dark * 0.4)
    return P.finish(col, h, rough=0.8, light=0.6, cavity=0.5, bump=3.0)


# ------------------------------------------------------------------ painting helpers

class Cell(O.Cell):
    def disc(self, cx, cy, r, colour):
        ri = int(np.ceil(r)) + 1
        x0, x1 = max(int(cx) - ri, 0), min(int(cx) + ri + 1, C)
        y0, y1 = max(int(cy) - ri, 0), min(int(cy) + ri + 1, C)
        if x0 >= x1 or y0 >= y1:
            return
        y, x = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        cov = np.clip(r + 0.5 - np.sqrt((x - cx) ** 2 + (y - cy) ** 2), 0.0, 1.0)[..., None]
        self.col[y0:y1, x0:x1] = self.col[y0:y1, x0:x1] * (1 - cov) + np.asarray(colour) * cov
        self.a[y0:y1, x0:x1] = np.maximum(self.a[y0:y1, x0:x1], cov[..., 0])

    def stroke(self, x0, y0, x1, y1, w0, w1, c0, c1):
        """A tapered line from (x0, y0) to (x1, y1), colour c0 -> c1."""
        n = int(max(abs(x1 - x0), abs(y1 - y0)) / 0.8) + 2
        for i in range(n):
            t = i / (n - 1)
            self.disc(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, (w0 + (w1 - w0) * t) * 0.5, c0 + (c1 - c0) * t)


# ------------------------------------------------------------------ needle sprays (pine)

def spray(rng, dark, mid, light):
    """A drooping conifer spray: a stem from the cell's left edge to its right, side twigs angled forward,
    each thick with needles (dark at the base, light at the tips; the upper side catches the sun)."""
    cell = Cell()
    d, m, l = P.hexc(dark), P.hexc(mid), P.hexc(light)
    cy = C * 0.5
    stem = lambda x: cy + ((x / C) ** 2) * C * 0.12          # droops toward the tip
    twigs = []
    x = C * 0.04
    while x < C * 0.92:
        for side in (-1, 1):
            if rng.random() < 0.9:
                reach = (1.0 - x / C) * 0.55 + 0.25
                ln = rng.uniform(0.3, 0.44) * C * reach
                ang = np.radians(rng.uniform(30, 55)) * side
                twigs.append((x, stem(x), ln, ang, side))
        x += rng.uniform(16, 24)
    twigs.sort(key=lambda t: -t[4])   # lower twigs (in shade) first, upper ones over them
    for (x0, y0, ln, ang, side) in twigs:
        tx, ty = x0 + np.cos(ang) * ln, y0 + np.sin(ang) * ln + ln * 0.15
        up = side < 0                  # (image y grows down: the upper twigs face the sun)
        for k in range(int(ln / 3.2)):
            t = k / max(int(ln / 3.2) - 1, 1)
            px, py = x0 + (tx - x0) * t, y0 + (ty - y0) * t
            for s in (-1, 1):
                na = ang + np.radians(rng.uniform(40, 70)) * s
                nl = rng.uniform(20, 30) * (1.0 - 0.35 * t)
                shade = 0.75 + 0.25 * (1.0 if up else 0.0) + rng.uniform(-0.08, 0.08)
                c0 = d * shade
                c1 = P.mix(m, l, 0.5 + 0.5 * (1.0 if (s < 0) == up else 0.0)) * shade
                cell.stroke(px, py, px + np.cos(na) * nl, py + np.sin(na) * nl, 3.2, 1.2, c0, c1)
        cell.stroke(x0, y0, tx, ty, 3.0, 1.5, P.hexc("#3b2617"), P.hexc("#4a3220"))
    for i in range(40):
        x0 = C * 0.02 + i * C * 0.024
        cell.stroke(x0, stem(x0), x0 + C * 0.026, stem(x0 + C * 0.026), 7.0 - i * 0.12, 6.8 - i * 0.12,
                    P.hexc("#3b2617"), P.hexc("#4e3522"))
    return cell


# ------------------------------------------------------------------ vines (jungle)

def vines(rng):
    """Three hanging vines side by side, top to bottom, small heart-shaped leaves along them."""
    cell = Cell()
    for k in range(3):
        cx = C * (k + 0.5) / 3.0
        ph = rng.uniform(0, 6.28)
        pts = [(cx + np.sin(y / C * 9.0 + ph) * 10.0, y) for y in np.linspace(0, C - 4, 60)]
        for (x0, y0), (x1, y1) in zip(pts[:-1], pts[1:]):
            cell.stroke(x0, y0, x1, y1, 4.0, 4.0, P.hexc("#3c3a1c"), P.hexc("#4c4a24"))
        for j, (x0, y0) in enumerate(pts[1:-2:2]):
            s = 1 if j % 2 else -1
            ang = np.pi / 2 + s * rng.uniform(0.6, 1.1)
            col = P.mix(P.hexc("#24521c"), P.hexc("#6fa83a"), rng.uniform(0.2, 1.0) * (1.0 - 0.3 * y0 / C))
            ln = rng.uniform(26, 36) * (1.0 - 0.3 * y0 / C)
            cell.leaf(x0, y0, ln, ln * 0.45, ang, col, 1.0 if s < 0 else -1.0, lobes=0.0)
    return cell


def atlas(cells):
    f = [O.finish(c) for c in cells]
    return np.concatenate([np.concatenate(f[:2], axis=1), np.concatenate(f[2:], axis=1)], axis=0)


def build():
    os.makedirs(OUT, exist_ok=True)
    for i, (name, fn) in enumerate([("pine", bark_pine), ("dead", bark_dead), ("jungle", bark_jungle),
                                    ("birch", bark_birch)]):
        alb, nrm = fn(np.random.default_rng(600 + i))
        P.save_png(os.path.join(OUT, name + "_bark_alb.png"), alb)
        P.save_png(os.path.join(OUT, name + "_bark_nrm.png"), nrm)
    rng = np.random.default_rng(611)
    leaves = {
        "pine": atlas([spray(rng, "#0e2a1a", "#245a33", "#5f9a4a"), spray(rng, "#0f2c19", "#2a6334", "#6aa44c"),
                       spray(rng, "#10301c", "#2e6a38", "#78ae52"), spray(rng, "#0b2516", "#1f5030", "#538c44")]),
        "jungle": atlas([O.clump(rng, "#0c2f14", "#1d5a1f", "#3f8a2c", "#8cbf3c", count=150, size=(80, 120),
                                 spread=0.32, width=(0.34, 0.42), leaf_lobes=0.0),
                         O.clump(rng, "#0f3516", "#236524", "#4a9631", "#9cc844", count=150, size=(80, 120),
                                 spread=0.32, width=(0.34, 0.42), leaf_lobes=0.0),
                         O.clump(rng, "#0a2a12", "#18501c", "#357a28", "#78ac38", count=150, size=(80, 120),
                                 spread=0.32, width=(0.34, 0.42), leaf_lobes=0.0),
                         vines(rng)]),
        "birch": atlas([O.clump(rng, "#2d5a1c", "#5c9a2e", "#9cca48", "#e0ea70", count=200, size=(24, 34),
                                spread=0.3, width=(0.38, 0.46), leaf_lobes=0.05) for _ in range(4)]),
    }
    prev = []
    for name, img in leaves.items():
        P.save_png(os.path.join(OUT, name + "_leaves.png"), img)
        sky = np.broadcast_to(P.hexc("#8fb4d0"), img.shape[:2] + (3,))
        prev.append(P.mix(sky, img[..., :3], img[..., 3]))
    P.save_png(os.path.join(P.ROOT, "art", "out", "trees_leaves_preview.png"), np.concatenate(prev, axis=1))
    print("trees: wrote", OUT)


if __name__ == "__main__":
    build()
