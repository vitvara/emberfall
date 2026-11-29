"""Painted textures (smooth and cartoony, art/tex/cartoon.py) for the other generated trees (the oak's are in art/tex/oak.py): a tileable bark per
species (grain along V) and leaf atlases of four 512 px cells (RGBA, straight alpha).

Run:  blender -b --python-exit-code 1 -P art/tex/trees.py   (art/models/trees.py runs it too)
Writes assets/env/trees/tex/<species>_bark_alb.png / _nrm.png for pine, dead, jungle, birch, and
<species>_leaves.png for pine (serrated fronds, stem along U), jungle (three big-tipped clumps + a cell of
hanging vines, stems along V) and birch (small-tipped airy clumps). Preview: art/out/trees_leaves_preview.png.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402
import oak as O  # noqa: E402
import cartoon as K  # noqa: E402

N = 512
C = 512
OUT = O.OUT


# ------------------------------------------------------------------ barks

def bark_pine(rng):
    """Warm reddish-brown, long soft streaks."""
    return K.bark(rng, [(0.0, "#2a1810"), (0.35, "#5a3222"), (0.7, "#8a5538"), (1.0, "#b07a50")], grooves=0.45)


def bark_dead(rng):
    """Bleached silver-grey wood with a few long splits."""
    return K.bark(rng, [(0.0, "#3a352f"), (0.35, "#686055"), (0.7, "#958c7e"), (1.0, "#c2b9a8")], grooves=0.6)


def bark_jungle(rng):
    """Smooth grey-green bark with soft moss."""
    return K.bark(rng, [(0.0, "#2a3024"), (0.35, "#4f5847"), (0.7, "#717a63"), (1.0, "#949b84")],
                  moss=("#3f6a1e", 0.6))


def bark_birch(rng):
    """Chalk-white bark with a few soft dark bands."""
    return K.bark(rng, [(0.0, "#b5ada0"), (0.5, "#dcd6c9"), (1.0, "#f3eee4")], grooves=0.15, marks=45, nbands=3)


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
    f = [c.finish() if isinstance(c, K.Canvas) else O.finish(c) for c in cells]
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
        "pine": atlas([K.frond(rng, "#0b2316", "#1b4a2b", "#3a7535", "#6f9e48"),
                       K.frond(rng, "#0c2516", "#1f502c", "#407c38", "#78a64c"),
                       K.frond(rng, "#0d2818", "#22562f", "#47843b", "#80ad50"),
                       K.frond(rng, "#091f13", "#184228", "#356b31", "#628f42")]),
        "jungle": atlas([K.leafy_clump(rng, "#0c2f16", "#1d5c22", "#3f8c2e", "#93c446", count=80, size=(95, 135)),
                         K.leafy_clump(rng, "#0f3517", "#236626", "#4a9733", "#a0cc4c", count=80, size=(95, 135)),
                         K.leafy_clump(rng, "#0a2a13", "#18521e", "#367c2a", "#7eb040", count=80, size=(95, 135)),
                         vines(rng)]),
        "birch": atlas([K.leafy_clump(rng, "#1f4218", "#3f7524", "#6ca335", "#adc954", count=260, size=(30, 46),
                                      width=(0.4, 0.48), psize=(0.14, 0.2)) for _ in range(4)]),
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
