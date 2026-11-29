"""Smooth, cartoony painting for the generated trees: big soft shapes and broad painted light instead of
fine detail.

  puff_clump  a leaf clump made of a few round "puffs", each lit like a dome from the top left in soft
              colour bands, with pointed leaf tips only along its rim (front puffs overlap the back ones,
              so the clump reads as layered lumps of foliage, not as hundreds of separate leaves)
  frond       a pine spray as one tapered, serrated frond (stem along U), lit on its upper side
  bark        long soft vertical streaks in flat painted bands, a nearly flat normal map

Used by art/tex/oak.py and art/tex/trees.py.
"""
import numpy as np

import painter as P

C = 512                                                     # leaf atlas cell size (px)
L3 = np.array([-0.55, -0.62, 0.56], np.float32)            # light, image space (x right, y down, z out)
L3 /= np.linalg.norm(L3)


def bands(t, n=4, soft=0.3):
    """Soft posterize: t in 0..1 settles into n flat bands with smooth steps between them."""
    q = np.clip(t, 0.0, 1.0) * n
    f = q - np.floor(q)
    return np.clip((np.floor(q) + P.smooth(f, 0.5 - soft * 0.5, 0.5 + soft * 0.5)) / n, 0.0, 1.0)


def _tip_wave(theta, k, ph, ph2, sharp=1.3):
    """~1 at the pointed leaf tips round a rim (broad, of uneven length), 0 in the rounded hollows."""
    w = np.abs(np.sin(k * 0.5 * theta + ph + 0.35 * np.sin(3.0 * theta + ph2)))
    return (1.0 - w) ** sharp * (0.6 + 0.4 * np.sin(1.7 * k * 0.5 * theta + ph2 * 2.0) ** 2)


class Canvas:
    def __init__(self, n=C):
        self.n = n
        self.col = np.zeros((n, n, 3), np.float32)
        self.a = np.zeros((n, n), np.float32)
        y, x = np.mgrid[0:n, 0:n].astype(np.float32)
        self.x, self.y = x, y

    def over(self, cov, colour, alpha=1.0):
        m = (cov * alpha)[..., None]
        self.col = self.col * (1.0 - m) + colour * m
        self.a = np.maximum(self.a, cov * (1.0 if alpha >= 0.99 else 0.0))

    def leaf(self, cx, cy, length, width, ang, colour, lit_side):
        """One simple pointed leaf from its stem at (cx, cy) along ang: the half facing the light a little
        lighter, a faint midrib, and a soft dark rim so it reads against the leaves behind it."""
        r = int(length) + 2
        n = self.n
        x0, x1 = max(int(cx) - r, 0), min(int(cx) + r + 1, n)
        y0, y1 = max(int(cy) - r, 0), min(int(cy) + r + 1, n)
        if x0 >= x1 or y0 >= y1:
            return
        x, y = self.x[y0:y1, x0:x1], self.y[y0:y1, x0:x1]
        ca, sa = np.cos(ang), np.sin(ang)
        u = ((x - cx) * ca + (y - cy) * sa) / length            # 0 at the stem .. 1 at the tip
        v = -(x - cx) * sa + (y - cy) * ca
        uc = np.clip(u, 0.0, 1.0)
        prof = np.sin(np.pi * uc ** 0.75) ** 1.1 * width * ((u > 0.02) & (u < 0.995))   # (a pointed tip)
        inside = prof - np.abs(v)
        cov = np.clip(inside + 0.7, 0.0, 1.0) * (prof > 0)
        if not cov.any():
            return
        c = np.broadcast_to(np.asarray(colour, np.float32), cov.shape + (3,)).copy()
        c *= (1.0 + 0.1 * np.sign(v) * lit_side)[..., None]                   # lit half
        c *= (1.0 - 0.14 * np.exp(-(v / 0.9) ** 2) * (u < 0.85))[..., None]   # midrib
        c *= (0.86 + 0.14 * uc)[..., None]                                    # darker toward the stem
        c *= (0.72 + 0.28 * P.smooth(inside, 0.0, 2.5))[..., None]            # soft dark rim
        m = cov[..., None]
        self.col[y0:y1, x0:x1] = self.col[y0:y1, x0:x1] * (1 - m) + c * m
        self.a[y0:y1, x0:x1] = np.maximum(self.a[y0:y1, x0:x1], cov)

    def finish(self):
        """RGBA with straight alpha; transparent pixels take the nearby colour (no dark mip fringes)."""
        a = self.a
        fill = P.blur3(self.col * a[..., None], 8.0) / np.maximum(P.blur(a, 8.0), 1e-4)[..., None]
        col = np.where(a[..., None] > 0.02, self.col, np.clip(fill, 0, 1))
        return np.concatenate([np.clip(col, 0, 1), a[..., None]], axis=-1).astype(np.float32)


def puff(cv, cx, cy, r, ramp, tips, tip_len, rng, lift=0.0, alpha=1.0, glow=0.0):
    """One dome of foliage at (cx, cy), radius r (px), its rim cut into `tips` pointed leaf tips that
    reach `tip_len` (fraction of r) beyond it. lift: brightens it (front puffs, highlights)."""
    dx, dy = cv.x - cx, (cv.y - cy) * 1.18                  # (a little wider than tall)
    d = np.sqrt(dx * dx + dy * dy)
    th = np.arctan2(dy, dx)
    lump = 0.07 * np.sin(2.0 * th + rng.uniform(0, 6.28)) + 0.05 * np.sin(3.0 * th + rng.uniform(0, 6.28))
    rim = r * (1.0 + lump - tip_len * 0.3 + tip_len * _tip_wave(th, tips, rng.uniform(0, 6.28), rng.uniform(0, 6.28)))
    cov = np.clip(rim - d + 0.75, 0.0, 1.0)
    if not cov.any():
        return
    # Dome lighting: the normal of a sphere of radius r (flattened past the rim, where the tips are)
    u = np.clip(d / r, 0.0, 1.0)
    nz = np.sqrt(np.clip(1.0 - u * u * 0.92, 0.0, 1.0))
    nx, ny = dx / r, dy / r
    nl = np.clip((nx * L3[0] + ny * L3[1] + nz * L3[2]) / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-6), -1, 1)
    t = nl * 0.42 + 0.4 + lift
    # The tips at the rim a touch darker (they curl away), a soft occlusion at the bottom
    t -= 0.12 * P.smooth(u, 0.75, 1.15)
    col = ramp(bands(t, 4, 0.45))
    col += glow * P.hexc("#fff2a0") * P.smooth(nl, 0.7, 0.95)[..., None] * 0.1
    cv.over(cov, col, alpha)


def puff_clump(rng, dark, mid, light, sun, puffs=7, tips=(13, 19), tip_len=0.2, spread=0.21, size=(0.15, 0.22),
               highlights=2):
    """A cartoony leaf clump filling a C x C cell. Back puffs first (darker), front ones over them."""
    cv = Canvas()
    ramp = P.ramp([(0.0, dark), (0.45, mid), (0.8, light), (1.0, sun)])
    cx, cy = C * 0.5, C * 0.52
    items = [(cx, cy, C * 0.26, 0.5)]   # (x, y, radius, depth 0 back .. 1 front)
    for i in range(puffs - 1):
        a = i / (puffs - 1) * 2 * np.pi + rng.uniform(-0.35, 0.35)
        dist = C * rng.uniform(spread * 0.8, spread * 1.15)
        items.append((cx + np.cos(a) * dist, cy + np.sin(a) * dist * 0.85, C * rng.uniform(*size),
                      rng.uniform(0.0, 1.0)))
    # The lit top-left puffs sit in front; paint back to front
    items.sort(key=lambda p: p[3] + 0.4 * ((p[0] - cx) * L3[0] + (p[1] - cy) * L3[1]) / C)
    for k, (x, y, r, depth) in enumerate(items):
        lift = -0.12 + 0.16 * k / max(len(items) - 1, 1)
        puff(cv, x, y, r, ramp, rng.integers(*tips), tip_len, rng, lift=lift)
    # A few small sunny puffs on the lit side: highlight clusters with their own tips
    for _ in range(highlights):
        a = np.arctan2(L3[1], L3[0]) + rng.uniform(-0.9, 0.9)
        dist = C * rng.uniform(0.08, 0.2)
        puff(cv, cx + np.cos(a) * dist, cy + np.sin(a) * dist, C * rng.uniform(0.08, 0.12), ramp,
             rng.integers(9, 13), tip_len * 1.2, rng, lift=0.1, alpha=0.8, glow=1.0)
    cv.col = P.blur3(cv.col, 0.8)
    return cv


def _layout(rng, puffs, spread, size):
    cx, cy = C * 0.5, C * 0.52
    items = [(cx, cy, C * 0.26, 0.5)]   # (x, y, radius, depth 0 back .. 1 front)
    for i in range(puffs - 1):
        a = i / (puffs - 1) * 2 * np.pi + rng.uniform(-0.35, 0.35)
        dist = C * rng.uniform(spread * 0.8, spread * 1.15)
        items.append((cx + np.cos(a) * dist, cy + np.sin(a) * dist * 0.85, C * rng.uniform(*size),
                      rng.uniform(0.0, 1.0)))
    items.sort(key=lambda p: p[3] + 0.4 * ((p[0] - cx) * L3[0] + (p[1] - cy) * L3[1]) / C)
    return items


def leafy_clump(rng, dark, mid, light, sun, count=190, size=(52, 82), width=(0.27, 0.35), puffs=7, spread=0.2,
                psize=(0.15, 0.21)):
    """A painted clump of medium leaves whose colours follow one smooth light field (a few domes lit from
    the top left, in soft bands), so it reads as a lit mass of foliage with leaves in it, not as noise.
    The outer leaves point outward and make a ragged, leafy outline."""
    # The light field: puffs painted with grey "colours" (t itself)
    field = Canvas()
    grey = lambda t: np.repeat(np.asarray(t, np.float32)[..., None], 3, axis=-1)
    items = _layout(rng, puffs, spread, psize)
    for k, (x, y, r, _) in enumerate(items):
        puff(field, x, y, r, grey, 9, 0.05, rng, lift=-0.12 + 0.16 * k / max(len(items) - 1, 1))
    tf, ta = field.col[..., 0], field.a
    ramp = P.ramp([(0.0, dark), (0.45, mid), (0.8, light), (1.0, sun)])
    cv = Canvas()
    # Underneath, the field itself a shade darker and shrunk: gaps between leaves read as depth, not holes
    inner = P.smooth(P.blur(ta, 6.0), 0.86, 0.9)
    cv.over(inner, ramp(np.clip(tf - 0.12, 0, 1)))
    ys, xs = np.nonzero(ta > 0.5)
    idx = rng.choice(len(xs), count)
    px = xs[idx] + rng.uniform(-0.5, 0.5, count)
    py = ys[idx] + rng.uniform(-0.5, 0.5, count)
    t_at = tf[ys[idx], xs[idx]]
    cx, cy = xs.mean(), ys.mean()
    R = np.sqrt(len(xs) / np.pi)
    # Shaded leaves first, the sunlit ones over them
    for i in np.argsort(t_at + rng.uniform(-0.15, 0.15, count)):
        d = np.hypot(px[i] - cx, py[i] - cy) / R
        out = np.arctan2(py[i] - cy, px[i] - cx)
        ang = out + rng.normal(0, 0.45 if d > 0.6 else 1.2)
        ang = np.arctan2(np.sin(ang) + 0.3, np.cos(ang))      # leaves droop a little
        L = rng.uniform(*size) * (1.0 - 0.15 * d)
        colour = ramp(float(np.clip(t_at[i] + rng.normal(0, 0.045), 0, 1)))
        lit_side = 1.0 if np.sin(ang) * L3[0] - np.cos(ang) * L3[1] > 0 else -1.0
        cv.leaf(px[i] - np.cos(ang) * L * 0.3, py[i] - np.sin(ang) * L * 0.3, L, L * rng.uniform(*width),
                ang, colour, lit_side)
    cv.col = P.blur3(cv.col, 0.5)
    return cv


# ------------------------------------------------------------------ pine fronds

def frond(rng, dark, mid, light, sun):
    """A drooping conifer spray as one tapered frond: stem from the cell's left edge to its right
    (V grows down in the image), serrated edges sweeping toward the tip, the upper side in the sun."""
    cv = Canvas()
    ramp = P.ramp([(0.0, dark), (0.4, mid), (0.75, light), (1.0, sun)])
    x, y = cv.x, cv.y
    s = x / C                                                # 0 at the base .. 1 at the tip
    stem = C * 0.5 + (s ** 2) * C * 0.12
    env = C * 0.3 * np.clip(s * 4.0, 0, 1) ** 0.5 * (1.0 - s) ** 0.75
    rel = (y - stem) / np.maximum(env, 1.0)                  # -1 top edge .. +1 bottom edge
    # Tiers: broad pointed lobes along each edge, each sweeping forward to a tip and overlapping the next
    k = rng.uniform(6.5, 8.0)
    ph = rng.uniform(0, 1)
    saw = (s * k + np.abs(rel) * 0.35 + ph) % 1.0             # 0 where a tier starts .. 1 at its tip
    half = env * (0.5 + 0.5 * saw ** 1.6)
    cov = np.clip(half - np.abs(y - stem) + 0.75, 0, 1) * (s > 0.02) * (s < 0.985)
    t = 0.55 - 0.3 * rel - 0.15 * np.abs(rel) ** 2 + 0.1 * s
    t -= 0.16 * (1.0 - P.smooth(saw, 0.0, 0.35))              # each tier shaded where the one before overlaps it
    col = ramp(bands(t, 4, 0.5))
    cv.over(cov, col)
    # The stem: a soft dark line along the middle
    sc = np.clip(4.0 * (1.0 - s) + 1.0 - np.abs(y - stem), 0, 1) * (s < 0.97)
    cv.over(sc, P.hexc("#3a2717"), 0.8)
    cv.col = P.blur3(cv.col, 0.8)
    return cv


# ------------------------------------------------------------------ bark

def streaks(n, rng, reach, sigma):
    """Noise smeared along V (bark grain), periodic."""
    g = rng.standard_normal((n, n)).astype(np.float32)
    acc = np.zeros_like(g)
    for k in range(-reach, reach + 1, 2):
        acc += np.roll(g, k, axis=0)
    return P.norm(P.blur(acc, sigma))


def bark(rng, stops, n=512, moss=None, marks=0, grooves=0.35, nbands=5):
    """Smooth painted bark: broad vertical streaks of colour in soft flat bands, a few long soft grooves.
    moss: (hex colour, amount) patches; marks: soft dark horizontal dashes (birch)."""
    broad = streaks(n, rng, 140, 7.0)
    mid = streaks(n, rng, 90, 3.5)
    patches = P.noise(n, 60, rng)
    warp = (P.noise(n, 40, rng) - 0.5) * 30.0
    xi = (np.arange(n)[None, :] + warp).astype(np.int64) % n
    broad = broad[np.arange(n)[:, None], xi]
    groove = P.smooth(1.0 - streaks(n, rng, 160, 4.0), 0.72, 0.9)
    h = P.norm(broad * 0.6 + mid * 0.2 + patches * 0.2 - groove * grooves)
    col = P.ramp(stops)(bands(h, nbands, 0.6))
    if moss:
        m = P.smooth(P.noise(n, 45, rng) * 0.75 + (1.0 - h) * 0.25, 0.58, 0.72)
        col = P.tint(col, moss[0], m * moss[1])
    if marks:
        dash = np.zeros((n, n), np.float32)
        for _ in range(marks):
            cx, cy = rng.integers(0, n, 2)
            ln = int(rng.uniform(30, 90))
            th = int(rng.integers(5, 10))
            xs = (np.arange(ln) + cx) % n
            for t in range(th):
                dash[(cy + t) % n, xs] = 1.0
        dash = P.smooth(P.blur(dash, 2.5), 0.25, 0.55)
        col = P.mix(col, P.hexc("#2b2622"), dash * 0.8)
        h = P.norm(h - dash * 0.3)
    col = P.blur3(col, 1.2)
    return P.finish(col, P.blur(h, 3.0), rough=0.95, light=0.35, cavity=0.25, bump=2.0)
