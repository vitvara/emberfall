"""Tone textures for the fantasy trees (art/models/fantasy_trees.py): leaf atlases and barks painted in
GREY TONES (0 dark .. 1 light, light painted in from the top left), not colours. The game colours them
with the biome palette's ramps (scripts/procgen/palettes.gd: "foliage" for leaves, "bark" for bark,
moss from "foliage"), so one tree serves every biome: green, autumn, mystic...

  <atlas>_rleaf.png   2 x 2 cells of 512 px, RGBA: tone in RGB (grey), alpha cutout
     willow   canopy clumps of long slim leaves (cells 0-1), hanging leaf curtains (cells 2-3, stem at top)
     elder    dense clouds of small rounded leaves (4 cells)
     parasol  flat feathery pads seen from above (cells 0-1) and from the side, drooping (cells 2-3)
     savanna  spiky tufts of narrow pointed leaves (4 cells)
  <bark>_rbark_tone.png   tone in R, moss mask in G; <bark>_rbark_nrm.png
     twisted  deep, slanting streaks (it wraps a twisting trunk) with mossy patches
     smooth   pale, smooth bark with a few soft streaks

Run:  blender -b --python-exit-code 1 -P art/tex/fantasy_trees.py   (art/models/fantasy_trees.py runs it)
Preview (coloured with two biome palettes): art/out/fantasy_tex_preview.png
"""
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402
import cartoon as K  # noqa: E402

C = K.C
OUT = os.path.join(P.ROOT, "assets", "env", "trees", "tex")
GREY = ("#202020", "#686868", "#b0b0b0", "#f4f4f4")   # dark, mid, light, sun (tones, not colours)


def grey_ramp():
    return P.ramp([(0.0, GREY[0]), (0.45, GREY[1]), (0.8, GREY[2]), (1.0, GREY[3])])


# ------------------------------------------------------------------ leaves

def clump(rng, size, width, count, puffs=7, spread=0.2):
    return K.leafy_clump(rng, *GREY, count=count, size=size, width=width, puffs=puffs, spread=spread)


def curtain(rng):
    """Hanging willow strands: 5-7 curving strings of slim leaves from the top edge down, longest in the
    middle, the left (lit) side lighter, tips catching the light."""
    cv = K.Canvas()
    ramp = grey_ramp()
    n = int(rng.integers(9, 13))
    xs = np.sort(rng.uniform(0.08, 0.92, n)) * C
    order = rng.permutation(n)
    for k in order:
        x0 = xs[k]
        length = C * rng.uniform(0.7, 0.98) * (1.0 - 0.3 * abs(x0 / C - 0.5))
        sway = rng.uniform(-0.12, 0.12) * C
        base_t = 0.38 + 0.22 * (1.0 - x0 / C) + rng.uniform(-0.06, 0.06)
        steps = int(length / 7)
        for i in range(steps):
            s = i / max(steps - 1, 1)                      # 0 top .. 1 tip
            y = s * length
            x = x0 + sway * s * s + np.sin(s * 5 + k) * 6
            for side in (-1, 1):
                if rng.random() < 0.08:
                    continue
                ang = np.pi / 2 + side * rng.uniform(0.35, 0.8)   # pointing down and out
                L = rng.uniform(34, 52) * (1.0 - 0.3 * s)
                t = float(np.clip(base_t + 0.25 * s + rng.normal(0, 0.05) - 0.08 * (side > 0), 0, 1))
                cv.leaf(x, y, L, L * rng.uniform(0.26, 0.34), ang, ramp(t), -side)
    cv.col = P.blur3(cv.col, 0.5)
    return cv


def _feather(cv, ramp, x0, y0, ang, length, width, t0, rng):
    """A tapered feathery frond from (x0, y0) along ang: serrated leaflets along both edges, the upper
    (lit) edge lighter."""
    x, y = cv.x, cv.y
    ca, sa = np.cos(ang), np.sin(ang)
    u = ((x - x0) * ca + (y - y0) * sa) / length            # 0 base .. 1 tip
    v = (-(x - x0) * sa + (y - y0) * ca)
    env = width * np.clip(u * 5.0, 0, 1) ** 0.5 * np.clip(1.0 - u, 0, 1) ** 0.8
    k = rng.uniform(9, 12)
    saw = (u * k + np.abs(v) / max(width, 1) * 0.4) % 1.0
    half = env * (0.45 + 0.55 * saw ** 1.4)
    inside = (u > 0.0) & (u < 1.0)
    cov = np.clip(half - np.abs(v) + 0.75, 0, 1) * inside
    if not cov.any():
        return
    rel = v / np.maximum(env, 1.0)
    lit = -np.sign(sa * 0.0 + 1.0) * rel * (1 if ca > 0 else -1)
    t = t0 + 0.14 * lit + 0.12 * u - 0.14 * (1.0 - P.smooth(saw, 0.0, 0.3))
    cv.over(cov, ramp(K.bands(np.clip(t, 0, 1), 4, 0.5)))


def pad_top(rng):
    """A flat foliage pad from above: 11-15 feathery fronds radiating from the centre, back to front."""
    cv = K.Canvas()
    ramp = grey_ramp()
    for layer, (n, lo, hi, tb) in enumerate(((22, 0.36, 0.48, 0.38), (16, 0.24, 0.36, 0.55), (9, 0.12, 0.22, 0.72))):
        angs = rng.uniform(0, 2 * np.pi, n)
        for a in angs[np.argsort(np.sin(angs))]:             # (lower ones first)
            L = C * rng.uniform(lo, hi)
            t0 = tb + 0.14 * (-np.cos(a) * 0.6 - np.sin(a) * 0.6) + rng.uniform(-0.05, 0.05)
            c = C * 0.5 + rng.uniform(-14, 14, 2)
            _feather(cv, ramp, c[0], c[1], a, L, L * rng.uniform(0.3, 0.38), t0, rng)
    cv.col = P.blur3(cv.col, 0.6)
    return cv


def pad_side(rng):
    """A pad's rim from the side: fronds from a line near the top, arching out and drooping."""
    cv = K.Canvas()
    ramp = grey_ramp()
    n = int(rng.integers(9, 13))
    for i in range(n):
        x0 = C * (0.08 + 0.84 * i / (n - 1)) + rng.uniform(-12, 12)
        a = np.pi / 2 + rng.uniform(-0.9, 0.9)
        L = C * rng.uniform(0.3, 0.5)
        _feather(cv, ramp, x0, C * rng.uniform(0.18, 0.28), a, L, L * 0.22, 0.45 + rng.uniform(-0.05, 0.1), rng)
    top = K.Canvas()
    for i in range(n):   # the top of the pad: a band of short fronds lying flat, lit
        x0 = C * (0.05 + 0.9 * i / (n - 1))
        _feather(top, ramp, x0, C * 0.22, rng.uniform(-0.3, 0.3) + (0 if i % 2 else np.pi), C * 0.2, C * 0.05, 0.72, rng)
    cv.over(top.a, top.col)
    cv.col = P.blur3(cv.col, 0.6)
    return cv


def tuft(rng):
    """A spiky tuft: 3-5 bursts of narrow pointed leaves fanning up and out, tips catching the sun."""
    cv = K.Canvas()
    ramp = grey_ramp()
    bursts = int(rng.integers(3, 6))
    for b in range(bursts):
        cx = C * (0.5 + rng.uniform(-0.2, 0.2))
        cy = C * (0.8 + rng.uniform(-0.08, 0.06))
        base = 0.3 + 0.12 * b / bursts
        n = int(rng.integers(34, 50))
        for i in np.argsort(rng.uniform(0, 1, n)):
            a = -np.pi / 2 + rng.normal(0, 0.95)               # mostly up
            L = rng.uniform(120, 220) * (1.0 - 0.3 * abs(np.sin(a + np.pi / 2)))
            t = float(np.clip(base + 0.25 * (-np.sin(a)) * 0.6 + 0.2 * (np.cos(a) < 0) + rng.normal(0, 0.05), 0, 1))
            cv.leaf(cx, cy, L, L * rng.uniform(0.12, 0.17), a, ramp(t), 1.0 if np.cos(a) < 0 else -1.0)
    cv.col = P.blur3(cv.col, 0.5)
    return cv


def atlas(cells):
    rows = [np.concatenate([cells[0].finish(), cells[1].finish()], axis=1),
            np.concatenate([cells[2].finish(), cells[3].finish()], axis=1)]
    return np.concatenate(rows, axis=0)


# ------------------------------------------------------------------ bark

def bark_tone(rng, slant, grooves, moss, n=512):
    """Tone (R) and moss mask (G) of a painted bark; grain along V, slanted by `slant` (wraps a twist)."""
    broad = K.streaks(n, rng, 150, 6.0)
    mid = K.streaks(n, rng, 90, 3.0)
    yy = np.arange(n)[:, None]
    shift = (np.arange(n)[None, :] + (yy * slant)).astype(np.int64) % n
    broad = broad[yy, shift]
    mid = mid[yy, shift]
    groove = P.smooth(1.0 - K.streaks(n, rng, 170, 3.5), 0.7, 0.9)[yy, shift]
    h = P.norm(broad * 0.6 + mid * 0.25 + P.noise(n, 60, rng) * 0.15 - groove * grooves)
    tone = K.bands(0.18 + 0.7 * h, 5, 0.6)
    m = P.smooth(P.noise(n, 70, rng) * 0.75 + (1.0 - h) * 0.25, 0.62, 0.8) * moss * 0.8
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 2.0
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 2.0
    nrm = np.stack([-gx, gy, np.ones_like(h)], axis=-1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    return P.blur(tone, 1.0), m, nrm * 0.5 + 0.5


# ------------------------------------------------------------------ build + preview

def palette(biome):
    src = open(os.path.join(P.ROOT, "scripts", "procgen", "palettes.gd")).read()
    block = src[src.index('"%s": {' % biome):]
    block = block[:block.index("},")]
    return {k: [P.hexc(c) for c in re.findall(r'"(#[0-9a-fA-F]{6})"', v)]
            for k, v in re.findall(r'"(\w+)":\s*\[([^\]]*)\]', block)}


def to_ramp(tone, ramp):
    cs = np.array(ramp, np.float32)
    x = np.clip(tone, 0, 1) * 3.0
    return np.stack([np.interp(x, [0, 1, 2, 3], cs[:, k]) for k in range(3)], axis=-1)


def build():
    rng = np.random.default_rng(1129)
    leaves = {
        "willow": [clump(rng, (56, 84), (0.2, 0.26), 230), clump(rng, (56, 84), (0.2, 0.26), 230),
                   curtain(rng), curtain(rng)],
        "elder": [clump(rng, (34, 52), (0.42, 0.5), 340, puffs=8, spread=0.21) for _ in range(4)],
        "parasol": [pad_top(rng), pad_top(rng), pad_side(rng), pad_side(rng)],
        "savanna": [tuft(rng) for _ in range(4)],
    }
    shown = []
    for name, cells in leaves.items():
        a = atlas(cells)
        P.save_png(os.path.join(OUT, name + "_rleaf.png"), a)
        shown.append(a)
        print("leaves", name)
    barks = {"twisted": (0.3, 0.55, 0.7), "smooth": (0.08, 0.2, 0.25)}
    btiles = []
    for name, (slant, grooves, moss) in barks.items():
        tone, m, nrm = bark_tone(rng, slant, grooves, moss)
        P.save_png(os.path.join(OUT, name + "_rbark_tone.png"), np.stack([tone, m, np.zeros_like(tone)], axis=-1))
        P.save_png(os.path.join(OUT, name + "_rbark_nrm.png"), nrm.astype(np.float32))
        btiles.append((tone, m))
        print("bark", name)
    # Preview: each atlas in two biome palettes (top: hills, bottom: autumn), barks on the right
    rows = []
    for biome in ("hills", "autumn"):
        pal = palette(biome)
        tiles = []
        for a in shown:
            small = a[::2, ::2]
            col = to_ramp(small[..., 0], pal["foliage"])
            bg = np.full_like(col, 0.55)
            tiles.append(col * small[..., 3:4] + bg * (1 - small[..., 3:4]))
        for tone, m in btiles:
            col = to_ramp(tone, pal["bark"])
            col = col * (1 - m[..., None]) + to_ramp(tone, pal["foliage"]) * m[..., None]
            tiles.append(col)
        rows.append(np.concatenate(tiles, axis=1))
    P.save_png(os.path.join(P.ROOT, "art", "out", "fantasy_tex_preview.png"),
               np.concatenate(rows, axis=0).astype(np.float32))


if __name__ == "__main__":
    build()
