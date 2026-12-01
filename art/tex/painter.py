"""Small numpy toolkit for painted, tileable textures (used by the art/tex/*.py generators in Blender).

Every field is periodic so textures tile: noise is white noise filtered in the frequency domain, and
cell/stamp distances wrap around the edges.
"""
import os

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


# ------------------------------------------------------------------ fields

def norm(a):
    lo, hi = float(a.min()), float(a.max())
    return (a - lo) / max(hi - lo, 1e-6)


def smooth(x, e0, e1):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def blur(a, sigma):
    n = a.shape[0]
    k = np.fft.fftfreq(n)
    g = np.exp(-2.0 * (np.pi * sigma) ** 2 * (k[:, None] ** 2 + k[None, :] ** 2))
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def blur3(img, sigma):
    return np.stack([blur(img[..., c], sigma) for c in range(img.shape[-1])], axis=-1).astype(np.float32)


def noise(n, sigma, rng):
    """Smooth periodic noise in 0..1; sigma is the blob size in pixels."""
    return norm(blur(rng.standard_normal((n, n)), sigma))


def _wrap_d(n, px, py):
    x = np.arange(n, dtype=np.float32)
    dx = np.abs(x[None, :] - px)
    dy = np.abs(x[:, None] - py)
    dx = np.minimum(dx, n - dx)
    dy = np.minimum(dy, n - dy)
    return dx * dx + dy * dy


def _points(n, count, rng, jitter=0.8):
    g = max(1, int(round(np.sqrt(count))))
    cell = n / g
    pts = []
    for j in range(g):
        for i in range(g):
            pts.append(((i + 0.5 + (rng.random() - 0.5) * jitter) * cell,
                        (j + 0.5 + (rng.random() - 0.5) * jitter) * cell))
    return pts, cell


def voronoi(n, count, rng, jitter=0.8):
    """F1, F2 (distances to the nearest and second-nearest point), the nearest point's id, cell size."""
    pts, cell = _points(n, count, rng, jitter)
    f1 = np.full((n, n), 1e12, np.float32)
    f2 = np.full((n, n), 1e12, np.float32)
    ids = np.zeros((n, n), np.int32)
    for i, (px, py) in enumerate(pts):
        d = _wrap_d(n, px, py)
        closer = d < f1
        f2 = np.where(closer, f1, np.minimum(f2, d))
        ids = np.where(closer, i, ids)
        f1 = np.where(closer, d, f1)
    return np.sqrt(f1), np.sqrt(f2), ids, cell


def cells_soft(n, count, rng, power=1.5):
    """Soft round lumps (grass clumps, moss cushions)."""
    f1, _, _, cell = voronoi(n, count, rng)
    return norm(np.clip(1.0 - (f1 / (cell * 0.75)) ** power, 0.0, 1.0))


def voronoi_stones(n, count, rng):
    """Rounded stones: (dome height, distance-to-gap 0..1, stone id)."""
    f1, f2, ids, cell = voronoi(n, count, rng, jitter=0.7)
    edge = (f2 - f1) / cell
    dome = smooth(edge, 0.0, 0.35) * (1.0 - 0.35 * (f1 / cell) ** 2)
    return norm(dome), edge, ids


def per_cell(ids, rng):
    return rng.random(int(ids.max()) + 1)[ids]


def streaks(n, rng, count, length, width, angle):
    """Short brush strokes (grass blades): dark at the root, light at the tip."""
    buf = np.zeros((n, n), np.float32)
    x0 = rng.random(count) * n
    y0 = rng.random(count) * n
    ln = rng.uniform(length[0], length[1], count)
    an = rng.uniform(angle[0], angle[1], count)
    steps = int(np.ceil(length[1]))
    for s in range(steps):
        t = s / (steps - 1)
        ok = t * length[1] <= ln
        xs = x0 + np.cos(an) * ln * t
        ys = y0 + np.sin(an) * ln * t
        for ox in ([0.0] if width < 1.0 else [0.0, 1.0]):
            xi = (xs + ox).astype(np.int64) % n
            yi = ys.astype(np.int64) % n
            np.maximum.at(buf, (yi[ok], xi[ok]), 0.35 + 0.65 * t)
    return norm(blur(buf, 0.7))


def tufts(n, rng, count, blades, length, spread):
    """Fans of painted blades growing from a point (grass tufts): (height 0..1, tip-ness 0..1).
    Blades are tapered strokes, dark at the root and light at the tip; later tufts paint over earlier ones."""
    h = np.zeros((n, n), np.float32)
    tip = np.zeros((n, n), np.float32)
    steps = int(np.ceil(length[1] * 1.2))
    for _ in range(count):
        cx, cy = rng.random() * n, rng.random() * n
        k = rng.integers(blades[0], blades[1] + 1)
        an = -np.pi / 2 + rng.uniform(-spread, spread, k) * np.sqrt(rng.random(k))   # most blades near upright
        ln = rng.uniform(length[0], length[1], k) * (1.0 - 0.4 * np.abs(an + np.pi / 2) / spread)
        bend = rng.uniform(-0.25, 0.25, k)
        for s in range(steps):
            t = s / (steps - 1)
            ok = t * length[1] * 1.2 <= ln
            a = an + bend * t
            xs = cx + np.cos(a) * ln * t
            ys = cy + np.sin(a) * ln * t
            wid = 1.6 * (1.0 - t) + 0.4
            for ox in (-1, 0, 1):
                m = ok & (abs(ox) <= wid)
                xi = (xs[m] + ox).astype(np.int64) % n
                yi = ys[m].astype(np.int64) % n
                h[yi, xi] = 0.35 + 0.65 * t
                tip[yi, xi] = t
    return h, tip


def _stamp_ellipse(rx, ry, rot):
    r = int(np.ceil(max(rx, ry))) + 1
    y, x = np.mgrid[-r:r + 1, -r:r + 1].astype(np.float32)
    c, s = np.cos(rot), np.sin(rot)
    u = (x * c + y * s) / rx
    v = (-x * s + y * c) / ry
    d = u * u + v * v
    return np.clip(1.0 - d, 0.0, 1.0), r


def pebbles(n, rng, count, size):
    """Scattered rounded pebbles (height 0..1, 0 where there are none)."""
    buf = np.zeros((n, n), np.float32)
    for _ in range(count):
        rx = rng.uniform(size[0], size[1])
        dome, r = _stamp_ellipse(rx, rx * rng.uniform(0.6, 1.0), rng.uniform(0, np.pi))
        dome = np.sqrt(dome)
        cx, cy = rng.integers(0, n, 2)
        yi = (np.arange(-r, r + 1) + cy) % n
        xi = (np.arange(-r, r + 1) + cx) % n
        sub = buf[np.ix_(yi, xi)]
        buf[np.ix_(yi, xi)] = np.maximum(sub, dome)
    return buf


def leaves(n, rng, count, size, colors):
    """Fallen leaves stamped on top of each other: (height, colour image)."""
    h = np.zeros((n, n), np.float32)
    col = np.zeros((n, n, 3), np.float32)
    pal = [hexc(c) for c in colors]
    for i in range(count):
        rx = rng.uniform(size[0], size[1])
        m, r = _stamp_ellipse(rx, rx * rng.uniform(0.35, 0.5), rng.uniform(0, np.pi))
        cx, cy = rng.integers(0, n, 2)
        yi = (np.arange(-r, r + 1) + cy) % n
        xi = (np.arange(-r, r + 1) + cx) % n
        mask = m > 0.0
        layer = 0.4 + 0.6 * (i / count) * 0 + 0.3 * np.sqrt(m) + 0.3 * rng.random()
        sub_h = h[np.ix_(yi, xi)]
        sub_c = col[np.ix_(yi, xi)]
        c = pal[rng.integers(len(pal))] * rng.uniform(0.8, 1.15)
        sub_h = np.where(mask, np.clip(layer, 0, 1), sub_h)
        sub_c = np.where(mask[..., None], c * (0.85 + 0.15 * m[..., None]), sub_c)
        h[np.ix_(yi, xi)] = sub_h
        col[np.ix_(yi, xi)] = sub_c
    return h, col


# ------------------------------------------------------------------ colour

def hexc(h):
    if not isinstance(h, str):   # (already a colour)
        return np.array(h, np.float32)
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)


def ramp(stops):
    xs = np.array([s[0] for s in stops], np.float32)
    cs = np.array([hexc(s[1]) for s in stops], np.float32)

    def f(t):
        t = np.clip(t, 0.0, 1.0)
        return np.stack([np.interp(t, xs, cs[:, k]) for k in range(3)], axis=-1).astype(np.float32)
    return f


def mix(a, b, t):
    t = np.asarray(t, np.float32)
    if t.ndim == 2:
        t = t[..., None]
    return a * (1.0 - t) + b * t


def tint(col, hex_color, amount):
    return mix(col, np.broadcast_to(hexc(hex_color), col.shape), amount)


# ------------------------------------------------------------------ output

def finish(col, h, rough=0.9, light=0.6, cavity=0.6, bump=5.0):
    """Bake the painted light into the albedo and build the normal map.
    Returns (albedo RGBA with height in A, normal RGBA with roughness in A)."""
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * bump
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * bump
    nrm = np.stack([-gx, gy, np.ones_like(h)], axis=-1)   # OpenGL style (green up)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    L = np.array([-0.45, 0.55, 0.7], np.float32)
    L /= np.linalg.norm(L)
    shade = (nrm @ L - L[2]) * 2.0                              # 0 on flat ground
    lit = 1.0 + light * np.clip(shade, -0.6, 0.6)
    c = col * lit[..., None]
    c += np.clip(shade, -1, 0)[..., None] * light * np.array([0.03, 0.02, -0.04])  # cool shadows
    crev = h - blur(h, 6.0)
    c *= (1.0 + cavity * np.clip(crev * 2.5, -0.45, 0.2))[..., None]
    c *= (1.0 - cavity * 0.35 * (1.0 - h))[..., None]
    alb = np.concatenate([np.clip(c, 0, 1), h[..., None]], axis=-1)
    nm = np.concatenate([nrm * 0.5 + 0.5, np.full_like(h, rough)[..., None]], axis=-1)
    return alb.astype(np.float32), nm.astype(np.float32)


def save_png(path, arr):
    import bpy
    os.makedirs(os.path.dirname(path), exist_ok=True)
    hgt, wid = arr.shape[:2]
    if arr.shape[2] == 3:
        arr = np.concatenate([arr, np.ones((hgt, wid, 1), np.float32)], axis=-1)
    img = bpy.data.images.new(os.path.basename(path), wid, hgt, alpha=True)
    img.alpha_mode = "STRAIGHT"
    img.pixels.foreach_set(np.ascontiguousarray(np.flipud(arr), np.float32).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)
