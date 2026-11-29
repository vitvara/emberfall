"""Painted sprites for the open world's atmosphere (scripts/world/atmosphere.gd).

Run:  blender -b --python-exit-code 1 -P art/tex/atmos.py
Writes assets/env/atmos/:
  leaves.png        2x2 atlas of falling leaves (oak, long ovate, round birch, autumn oak), painted light
  motes.png         2x2 atlas in white (tinted per particle): dandelion fluff, ash flake, ember sliver, firefly
  ray.png           a sunbeam's streaks, tiling along the shaft (white, alpha = brightness)
Also art/out/atmos_preview.png.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

ROOT = P.ROOT
OUT = os.path.join(ROOT, "assets", "env", "atmos")
rng = np.random.default_rng(606)


def grid(n):
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    return (x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0   # -1..1, y down


# ------------------------------------------------------------------ leaves

def leaf(n, shape, base, light, edge, rot):
    """A single leaf seen flat: outline from a polar profile, a midrib and veins, lit from the top left."""
    x, y = grid(n)
    c, s = np.cos(rot), np.sin(rot)
    u = x * c - y * s           # along the leaf (stem at u = -1)
    v = x * s + y * c
    t = np.clip((u + 0.86) / 1.66, 0.0, 1.0)          # 0 at the stem, 1 at the tip
    if shape == "oak":
        w = 0.42 * np.sin(np.pi * t) ** 0.8 * (0.78 + 0.22 * np.cos(t * np.pi * 9.0))   # lobes
    elif shape == "long":
        w = 0.3 * np.sin(np.pi * t ** 0.85) ** 1.1
    else:  # round (birch)
        w = 0.46 * np.sin(np.pi * t ** 0.75) ** 0.7 * (0.95 + 0.05 * np.cos(t * np.pi * 22.0))  # fine teeth
    inside = (np.abs(v) < w) & (u > -0.86) & (u < 0.8)
    a = P.smooth(w - np.abs(v), -0.01, 0.025) * inside
    stem = (np.abs(v) < 0.022) & (u > -0.98) & (u <= -0.84)
    a = np.maximum(a, stem.astype(np.float32))
    a = P.blur(a, 0.6)
    a = np.clip(a, 0, 1)
    # Painted light: a curl (the leaf bends along its midrib), lit side up-left
    curl = np.clip(1.0 - np.abs(v) / np.maximum(w, 1e-3), 0, 1)
    lit = 0.35 + 0.3 * curl + 0.22 * (v < 0) - 0.2 * t      # one half of the leaf faces the light
    col = P.mix(np.broadcast_to(base, (n, n, 3)), np.broadcast_to(light, (n, n, 3)), np.clip(lit, 0, 1))
    col = P.mix(col, np.broadcast_to(edge, (n, n, 3)), P.smooth(1.0 - curl, 0.7, 1.0) * 0.6)
    rib = np.exp(-(v / 0.018) ** 2) * (u > -0.9) * (u < 0.7)
    col = P.mix(col, np.broadcast_to(np.clip(light * 1.15, 0, 1), (n, n, 3)), np.clip(rib * 0.55, 0, 1))
    col = np.clip(col * (0.92 + 0.12 * P.noise(n, 6, rng))[..., None], 0, 1)
    return np.concatenate([col, a[..., None]], axis=-1)


def leaves_atlas():
    n = 128
    cells = [
        leaf(n, "oak", P.hexc("#3e6b1f"), P.hexc("#a5c94a"), P.hexc("#24461a"), 0.6),
        leaf(n, "long", P.hexc("#557a22"), P.hexc("#c7d65a"), P.hexc("#2f5218"), -0.4),
        leaf(n, "round", P.hexc("#6f8f22"), P.hexc("#e0d860"), P.hexc("#3c5a16"), 1.1),
        leaf(n, "oak", P.hexc("#a8561c"), P.hexc("#f0b444"), P.hexc("#6b3012"), -0.9),
    ]
    top = np.concatenate([cells[0], cells[1]], axis=1)
    bot = np.concatenate([cells[2], cells[3]], axis=1)
    return np.concatenate([top, bot], axis=0)


# ------------------------------------------------------------------ motes (white, tinted per particle)

def fluff(n):
    """A dandelion seed: a tiny seed and stalk below a dome of fine hairs that fan out from one point."""
    x, y = grid(n)
    a = np.zeros((n, n), np.float32)
    hub = np.array([0.0, -0.05])
    for k in range(26):
        ang = -np.pi * 0.95 + np.pi * 0.9 * k / 25 + rng.normal() * 0.03
        d = np.array([np.cos(ang), np.sin(ang)])
        px, py = x - hub[0], y - hub[1]
        along = px * d[0] + py * d[1]
        across = px * d[1] - py * d[0]
        ln = 0.8 + rng.random() * 0.12
        hair = np.exp(-(across / 0.012) ** 2) * (along > 0) * (along < ln) * (0.45 + 0.55 * along / ln)
        a = np.maximum(a, hair)
        a = np.maximum(a, np.exp(-((px - d[0] * ln) ** 2 + (py - d[1] * ln) ** 2) / 0.0012) * 0.8)  # tufted tips
    stalk = np.exp(-(x / 0.014) ** 2) * (y > -0.05) * (y < 0.55)
    seed = np.exp(-((x / 0.05) ** 2 + ((y - 0.66) / 0.13) ** 2))
    a = np.clip(np.maximum(np.maximum(a, stalk * 0.9), seed), 0, 1)
    lum = np.clip(0.85 + 0.15 * (-y) - seed * 0.45, 0, 1)
    return lum, a


def ash_flake(n):
    """A curled flake of ash: an irregular torn shape, pale in the middle with charred, darker edges."""
    x, y = grid(n)
    ang = np.arctan2(y, x)
    r = np.sqrt(x * x + y * y)
    prof = 0.5 + 0.12 * np.sin(ang * 3 + 0.7) + 0.08 * np.sin(ang * 7 + 2.1) + 0.05 * np.sin(ang * 13)
    prof *= 1.0 - 0.35 * np.abs(np.sin(ang))   # longer than wide
    a = P.smooth(prof - r, -0.02, 0.03)
    holes = P.noise(n, 3.5, rng)
    a *= P.smooth(holes, 0.12, 0.22)
    lum = 0.55 + 0.35 * np.clip(1.0 - r / np.maximum(prof, 1e-3), 0, 1) - 0.2 * P.noise(n, 2, rng)
    return np.clip(lum, 0, 1), np.clip(a, 0, 1)


def ember(n):
    """A glowing ember sliver: a bright hot core along a short jagged streak."""
    x, y = grid(n)
    u = x * 0.8 + y * 0.6
    v = -x * 0.6 + y * 0.8
    w = 0.09 * (1.0 - (u / 0.6) ** 2) * (0.8 + 0.2 * np.sin(u * 30))
    core = P.smooth(w - np.abs(v), -0.03, 0.03) * (np.abs(u) < 0.6)
    halo = np.exp(-(u * u / 0.3 + v * v / 0.04)) * 0.5
    a = np.clip(core + halo, 0, 1)
    lum = np.clip(0.55 + core * 0.45, 0, 1)
    return lum, a


def firefly(n):
    """A firefly's glow: a hot point with a soft halo and a faint four-point glint."""
    x, y = grid(n)
    r2 = x * x + y * y
    core = np.exp(-r2 / 0.006)
    halo = np.exp(-r2 / 0.12) * 0.55
    glint = (np.exp(-(x / 0.02) ** 2) * np.exp(-(y / 0.5) ** 2) + np.exp(-(y / 0.02) ** 2) * np.exp(-(x / 0.5) ** 2)) * 0.35
    a = np.clip(core + halo + glint, 0, 1)
    return np.clip(0.6 + core * 0.4, 0, 1), a


def motes_atlas():
    n = 128
    cells = []
    for fn in (fluff, ash_flake, ember, firefly):
        lum, a = fn(n)
        cells.append(np.concatenate([np.repeat(lum[..., None], 3, axis=-1), a[..., None]], axis=-1).astype(np.float32))
    top = np.concatenate([cells[0], cells[1]], axis=1)
    bot = np.concatenate([cells[2], cells[3]], axis=1)
    return np.concatenate([top, bot], axis=0)


# ------------------------------------------------------------------ sunbeam

def ray():
    """Soft streaks across the shaft that drift and swell along it; tiles top to bottom (the shader
    fades the ends, scrolls it slowly and adds the drifting dust)."""
    wd, ht = 128, 256
    x = (np.arange(wd, dtype=np.float32) + 0.5) / wd
    y = (np.arange(ht, dtype=np.float32) + 0.5) / ht
    X, Y = np.meshgrid(x, y)
    a = np.zeros((ht, wd), np.float32)
    for k in range(14):
        c = rng.uniform(0.12, 0.88)
        s = rng.uniform(0.015, 0.09)
        f2 = rng.integers(1, 3)
        ph1, ph2 = rng.uniform(0, 2 * np.pi, 2)
        cx = c + 0.008 * np.sin(2 * np.pi * Y + ph1)                       # (barely wanders: shafts are straight)
        amp = 0.55 + 0.45 * np.sin(2 * np.pi * f2 * Y + ph2)              # (and swells and thins)
        a += np.exp(-((X - cx) / s) ** 2) * amp * rng.uniform(0.35, 1.0)
    a = a / a.max()
    across = np.sin(np.pi * X) ** 1.2                                     # soft sides
    a = (0.28 + 0.72 * a) * across
    a = np.clip(a, 0, 1).astype(np.float32)
    return np.concatenate([np.ones((ht, wd, 3), np.float32), a[..., None]], axis=-1)


def main():
    lv = leaves_atlas()
    mo = motes_atlas()
    ry = ray()
    P.save_png(os.path.join(OUT, "leaves.png"), lv)
    P.save_png(os.path.join(OUT, "motes.png"), mo)
    P.save_png(os.path.join(OUT, "ray.png"), ry)
    # Preview over a mid-green
    bg = np.broadcast_to(P.hexc("#35562a"), (256, 256, 3))
    def over(img):
        return img[..., :3] * img[..., 3:4] + bg * (1 - img[..., 3:4])
    ray_p = over(np.concatenate([ry, ry], axis=1))
    prev = np.concatenate([over(lv), over(mo), ray_p], axis=1)
    P.save_png(os.path.join(ROOT, "art", "out", "atmos_preview.png"), np.clip(prev, 0, 1).astype(np.float32))
    print("atmos textures written")


main()
