"""Painted mouse cursors in the game's look (gold and dark iron, an ember glow) — scripts/ui/cursors.gd.

Run:  blender -b --python-exit-code 1 -P art/tex/cursors.py
Writes assets/ui/cursors/ (32 px, painted at 8x and filtered down):
  point.png   the arrow: gilded blade-like arrowhead with a glowing ember set in it (hotspot 1,1)
  attack.png  a sword pointing up-left, over enemies (hotspot 1,1)
  aim.png     a gold rune ring with an ember centre, while placing a ground skill (hotspot 16,16)
Also art/out/cursors_preview.png (4x, on light and dark ground).
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

ROOT = P.ROOT
OUT = os.path.join(ROOT, "assets", "ui", "cursors")
N = 32          # cursor size (px)
SS = 8          # supersampling
H = N * SS

y, x = np.mgrid[0:H, 0:H].astype(np.float32)
X = (x + 0.5) / SS   # cursor pixel units
Y = (y + 0.5) / SS


def c(h):
    return np.array(P.hexc(h), np.float32)


GOLD_HI = c("#fff1b8")
GOLD = c("#e8b850")
GOLD_LO = c("#8a5a1c")
IRON_HI = c("#7a7f8c")
IRON = c("#3c3f48")
IRON_LO = c("#1a1b20")
INK = c("#140c06")
STEEL_HI = c("#ffffff")
STEEL = c("#c9d3e0")
STEEL_LO = c("#6b7686")
LEATHER = c("#5a3418")
EMBER_HI = c("#fff3b0")
EMBER = c("#ff8a1e")
EMBER_LO = c("#b3200c")


# ------------------------------------------------------------------ distance fields (negative inside)

def seg_d(ax, ay, bx, by):
    px, py = X - ax, Y - ay
    vx, vy = bx - ax, by - ay
    t = np.clip((px * vx + py * vy) / (vx * vx + vy * vy), 0, 1)
    return np.hypot(px - vx * t, py - vy * t)


def poly(pts):
    d = np.full(X.shape, 1e9, np.float32)
    inside = np.zeros(X.shape, bool)
    n = len(pts)
    for i in range(n):
        ax, ay = pts[i]
        bx, by = pts[(i + 1) % n]
        d = np.minimum(d, seg_d(ax, ay, bx, by))
        cond = ((ay > Y) != (by > Y)) & (X < (bx - ax) * (Y - ay) / (by - ay + 1e-9) + ax)
        inside ^= cond
    return np.where(inside, -d, d)


def circle(cx, cy, r):
    return np.hypot(X - cx, Y - cy) - r


def capsule(ax, ay, bx, by, r):
    return seg_d(ax, ay, bx, by) - r


def cov(d):
    """Coverage of a field (anti-aliased over one supersample)."""
    return np.clip(0.5 - d * SS, 0, 1)


def normal(d):
    gy, gx = np.gradient(d)
    ln = np.hypot(gx, gy) + 1e-6
    return gx / ln, gy / ln


def metal(d, lo, mid, hi, bevel=1.6, sheen_dir=(-0.7, -0.7)):
    """Bevelled metal: the rim catches the light from the top left, the flat face has a soft diagonal sheen."""
    nx, ny = normal(d)
    rim = np.clip(1.0 + d / bevel, 0, 1)                 # 1 at the edge -> 0 deep inside
    lit = -(nx * sheen_dir[0] + ny * sheen_dir[1])       # facing the light (outward normal points away)
    face = np.clip(0.55 - 0.5 * ((X + Y) / N - 0.6), 0, 1)
    t = np.clip(face * (1 - rim) + rim * (0.5 - 0.5 * lit), 0, 1)
    col = np.where(t[..., None] < 0.5,
                   lo + (mid - lo) * (t[..., None] * 2),
                   mid + (hi - mid) * ((t[..., None] - 0.5) * 2))
    return col


class Canvas:
    def __init__(self):
        self.rgb = np.zeros((H, H, 3), np.float32)
        self.a = np.zeros((H, H), np.float32)

    def put(self, d, col, outline=0.0, ink=INK):
        """Paint a shape (colour array or colour), with an ink outline `outline` px wide outside it."""
        if outline > 0:
            k = cov(d - outline)
            self.rgb = self.rgb * (1 - k[..., None]) + ink * k[..., None]
            self.a = np.maximum(self.a, k)
        k = cov(d)
        col = np.broadcast_to(col, (H, H, 3)) if np.ndim(col) == 1 else col
        self.rgb = self.rgb * (1 - k[..., None]) + col * k[..., None]
        self.a = np.maximum(self.a, k)

    def glow(self, d, col, radius, strength):
        g = np.exp(-np.maximum(d, 0) / radius) * strength * (d > -0.2)
        self.rgb = self.rgb + col * g[..., None] * (1 - self.a[..., None])
        self.a = np.maximum(self.a, np.clip(g, 0, 1))

    def finish(self, shadow=(1.3, 1.8)):
        # drop shadow under everything
        sh = np.roll(np.roll(self.a, int(shadow[1] * SS), 0), int(shadow[0] * SS), 1)
        sh = P.blur(sh, 1.2 * SS) * 0.5
        a = self.a + sh * (1 - self.a)
        rgb = self.rgb * self.a[..., None] / np.maximum(a[..., None], 1e-4)
        img = np.concatenate([rgb, a[..., None]], -1)
        # filter down (box over each SSxSS block; premultiplied so edges stay clean)
        pm = np.concatenate([img[..., :3] * img[..., 3:4], img[..., 3:4]], -1)
        small = pm.reshape(N, SS, N, SS, 4).mean(axis=(1, 3))
        al = small[..., 3:4]
        return np.concatenate([np.clip(small[..., :3] / np.maximum(al, 1e-4), 0, 1), al], -1).astype(np.float32)


def ember(cv, cx, cy, r):
    d = circle(cx, cy, r)
    cv.glow(d, EMBER, 1.2, 0.5)
    cv.put(d, EMBER_LO, 0.7)
    t = np.clip(1 - np.hypot(X - cx + r * 0.3, Y - cy + r * 0.3) / (r * 1.4), 0, 1)[..., None]
    col = EMBER_LO + (EMBER - EMBER_LO) * np.clip(t * 1.6, 0, 1) + (EMBER_HI - EMBER) * np.clip(t * 2 - 1, 0, 1)
    cv.put(circle(cx, cy, r * 0.82), col)
    cv.put(circle(cx - r * 0.35, cy - r * 0.38, r * 0.22), EMBER_HI)


# ------------------------------------------------------------------ cursors

def point():
    cv = Canvas()
    # Arrowhead: long gilded outer blade, dark iron inlay, notched tail
    outer = [(1.2, 1.2), (1.2, 23.5), (6.6, 18.6), (10.6, 27.6), (14.6, 25.8), (10.7, 17.0), (18.2, 16.6)]
    d = poly(outer)
    cv.put(d, metal(d, GOLD_LO, GOLD, GOLD_HI), 1.1)
    inner = [(3.6, 6.4), (3.6, 18.2), (7.4, 14.9), (13.2, 14.6)]
    di = poly(inner) + 0.25
    cv.put(di, metal(di, IRON_LO, IRON, IRON_HI, bevel=1.0, sheen_dir=(0.7, 0.7)), 0.5, GOLD_LO)
    ember(cv, 6.3, 13.3, 1.9)
    # a bright glint along the leading edge
    cv.put(capsule(2.1, 3.0, 2.1, 12.0, 0.35), GOLD_HI)
    return cv.finish()


def attack():
    cv = Canvas()
    s2 = np.sqrt(0.5)
    ux, uy = s2, s2            # along the blade, tip -> hilt
    vx, vy = s2, -s2
    tip = np.array([1.4, 1.4])
    base = tip + np.array([ux, uy]) * 18.5

    def at(t, w):
        p = tip + np.array([ux, uy]) * t + np.array([vx, vy]) * w
        return (float(p[0]), float(p[1]))
    blade = [at(0, 0), at(3.5, 1.9), at(18.5, 1.9), at(18.5, -1.9), at(3.5, -1.9)]
    d = poly(blade)
    cv.put(d, metal(d, STEEL_LO, STEEL, STEEL_HI, bevel=1.2), 1.0)
    # fuller (the groove down the middle) and the edge's glint
    f0, f1 = at(5.5, 0), at(17.5, 0)
    cv.put(capsule(f0[0], f0[1], f1[0], f1[1], 0.35), STEEL_LO)
    e0, e1 = at(1.2, 1.25), at(16.0, 1.25)
    cv.put(capsule(e0[0], e0[1], e1[0], e1[1], 0.28), STEEL_HI)
    # gold crossguard with curled ends, leather grip, pommel with an ember
    g0, g1 = at(19.2, -6.0), at(19.2, 6.0)
    dg = capsule(g0[0], g0[1], g1[0], g1[1], 1.25)
    cv.put(dg, metal(dg, GOLD_LO, GOLD, GOLD_HI, bevel=1.0), 1.0)
    h0, h1 = at(20.8, 0), at(25.6, 0)
    dh = capsule(h0[0], h0[1], h1[0], h1[1], 1.25)
    cv.put(dh, LEATHER, 1.0)
    for t in (21.8, 23.2, 24.6):   # the wrap
        w0, w1 = at(t, -1.1), at(t + 0.5, 1.1)
        cv.put(capsule(w0[0], w0[1], w1[0], w1[1], 0.22), c("#2a160a"))
    pm = at(27.4, 0)
    dp = circle(pm[0], pm[1], 2.2)
    cv.put(dp, metal(dp, GOLD_LO, GOLD, GOLD_HI, bevel=1.0), 1.0)
    ember(cv, pm[0], pm[1], 1.15)
    return cv.finish()


def aim():
    cv = Canvas()
    cx = cy = 16.0
    r = np.hypot(X - cx, Y - cy)
    ang = np.arctan2(Y - cy, X - cx)
    # A gold ring broken into four arcs, four inward-pointing iron fangs, an ember at the centre
    ring = np.abs(r - 10.0) - 1.3
    gaps = (np.abs(((ang + np.pi / 4) % (np.pi / 2)) - np.pi / 4) < 0.28)
    ring = np.where(gaps, np.maximum(ring, 0.6), ring)
    cv.put(ring, metal(ring, GOLD_LO, GOLD, GOLD_HI, bevel=0.9), 1.0)
    for k in range(4):
        a = k * np.pi / 2
        ca, sa = np.cos(a), np.sin(a)

        def rot(px, py):
            return (cx + px * ca - py * sa, cy + px * sa + py * ca)
        fang = [rot(13.4, -1.5), rot(13.4, 1.5), rot(8.2, 0.0)]
        df = poly(fang)
        cv.put(df, metal(df, IRON_LO, IRON, IRON_HI, bevel=0.8), 0.9)
    ember(cv, cx, cy, 1.6)
    return cv.finish()


def main():
    os.makedirs(OUT, exist_ok=True)
    imgs = {"point": point(), "attack": attack(), "aim": aim()}
    for k, im in imgs.items():
        P.save_png(os.path.join(OUT, k + ".png"), im)
    # Preview: each cursor at 4x on a light (grass) and a dark (night) ground
    rows = []
    for bg in ("#7fae4a", "#1b1d26"):
        cells = []
        for im in imgs.values():
            big = np.repeat(np.repeat(im, 4, 0), 4, 1)
            b = np.broadcast_to(c(bg), big.shape[:2] + (3,))
            cells.append(big[..., :3] * big[..., 3:4] + b * (1 - big[..., 3:4]))
        rows.append(np.concatenate(cells, 1))
    prev = np.concatenate(rows, 0)
    P.save_png(os.path.join(ROOT, "art", "out", "cursors_preview.png"), np.clip(prev, 0, 1).astype(np.float32))
    print("cursors written")


main()
