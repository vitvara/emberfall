"""Painted oak textures (smooth and cartoony, art/tex/cartoon.py): tileable bark and a 2x2 atlas of leaf clumps (alpha cutout cards).

Run:  blender -b --python-exit-code 1 -P art/tex/oak.py   (art/models/oak.py runs it too)
Writes assets/env/trees/tex/oak_bark_alb.png, oak_bark_nrm.png and oak_leaves.png (1024 px, four 512 px
cells: two greens, a sunnier yellow-green, a deep shade green). Preview: art/out/oak_leaves_preview.png.

Like the rest of the kit the light is painted in: each clump's puffs are lit from the top left in soft bands,
the back ones darker, with small sunny highlight puffs on the lit side.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402
import cartoon as K  # noqa: E402

N = 512
C = 512
OUT = os.path.join(P.ROOT, "assets", "env", "trees", "tex")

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


def finish(cell):
    """Fill transparent pixels with nearby colour (no dark fringes once mipmapped)."""
    a = cell.a
    fill = P.blur3(cell.col * a[..., None], 8.0) / np.maximum(P.blur(a, 8.0), 1e-4)[..., None]
    col = np.where(a[..., None] > 0.02, cell.col, np.clip(fill, 0, 1))
    return np.concatenate([np.clip(col, 0, 1), a[..., None]], axis=-1)


def leaves(rng):
    """Smooth cartoony clumps (art/tex/cartoon.py): two greens, a sunnier yellow-green, a deep shade green."""
    cells = [
        K.leafy_clump(rng, "#0e2912", "#1f5a1d", "#3f8a27", "#86b83c"),
        K.leafy_clump(rng, "#102e17", "#235f20", "#468f2b", "#8fbd42"),
        K.leafy_clump(rng, "#193614", "#336e1f", "#5e9c2d", "#a6c64a"),   # sunnier
        K.leafy_clump(rng, "#0a2313", "#1a4c1f", "#347928", "#6c9e38"),   # deep shade
    ]
    f = [c.finish() for c in cells]
    return np.concatenate([np.concatenate(f[:2], axis=1), np.concatenate(f[2:], axis=1)], axis=0)


def build():
    os.makedirs(OUT, exist_ok=True)
    alb, nrm = K.bark(np.random.default_rng(510),
                      [(0.0, "#2b1f16"), (0.35, "#4f3826"), (0.7, "#7a5636"), (1.0, "#a67a4e")],
                      moss=("#55702a", 0.45))
    P.save_png(os.path.join(OUT, "oak_bark_alb.png"), alb)
    P.save_png(os.path.join(OUT, "oak_bark_nrm.png"), nrm)
    atlas = leaves(np.random.default_rng(511))
    P.save_png(os.path.join(OUT, "oak_leaves.png"), atlas)
    sky = np.broadcast_to(P.hexc("#8fb4d0"), atlas.shape[:2] + (3,))
    P.save_png(os.path.join(P.ROOT, "art", "out", "oak_leaves_preview.png"), P.mix(sky, atlas[..., :3], atlas[..., 3]))
    print("oak: wrote", OUT)


if __name__ == "__main__":
    build()
