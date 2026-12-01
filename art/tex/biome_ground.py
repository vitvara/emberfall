"""Biome ground: each biome's own painted grass and forest floor for the prologue island's Terrain3D.

Run:  blender -b --python-exit-code 1 -P art/tex/biome_ground.py [-- meadow_grass ...]   (names: only those)
Writes assets/env/terrain/biome/<biome>_<kind>_alb.png (RGB albedo + height in A) and _nrm.png (RGB normal +
roughness in A), plus art/out/biome_ground_preview.png (every texture, one row per biome).

Before this the biomes shared one grass and one leaf-litter pattern, only re-coloured. Now each has its own:
  meadow    lush long-bladed grass, clover, buttercups, daisies and a few violets
  hills     short, sheep-cropped turf, mossy hummocks, small grey stones pushing through
  highland  wiry straw tussocks, heather and gorse, scree pebbles
  autumn    olive-gold grass strewn with fallen red and orange leaves
  mystic    deep velvet moss in swirls, three-leaf glimmer clover, pale glowing specks
and a forest floor each (broad leaves and twigs / pine needles, cones and moss / needles and lichen on stones /
a deep drift of autumn leaves / violet loam with moss and glowing fungus).

The palette rule (scripts/procgen/palettes.gd): every pixel is a tone of one of the biome palette's ramps.
Each texture is painted as LAYERS (a mask, a tone and the ramp it takes its colour from); the light is painted
into the tone (lit from the top-left, dark crevices), never by darkening a colour.
"""
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

N = 1024
OUT = os.path.join(P.ROOT, "assets", "env", "terrain", "biome")
BIOMES = ["meadow", "hills", "highland", "autumn", "mystic"]


def palette(name):
    """A biome palette from the game's palettes.gd (one source of truth): ramp → 4 colours."""
    src = open(os.path.join(P.ROOT, "scripts", "procgen", "palettes.gd")).read()
    block = src[src.index('"%s": {' % name):]
    block = block[:block.index("},")]
    return {k: [P.hexc(c) for c in re.findall(r'"(#[0-9a-fA-F]{6})"', v)]
            for k, v in re.findall(r'"(\w+)":\s*\[([^\]]*)\]', block)}


def tones(pal, refs):
    """["grass:0", "soil:2", ...] → the colours."""
    return [pal[r.split(":")[0]][int(r.split(":")[1])] for r in refs]


def ramp_col(tone, cols):
    """Tone 0..1 → a colour along the tones (dark → light), linear between neighbours."""
    cs = np.array(cols, np.float32)
    xs = np.linspace(0.0, 1.0, len(cols))
    t = np.clip(tone, 0.0, 1.0)
    return np.stack([np.interp(t, xs, cs[:, k]) for k in range(3)], axis=-1).astype(np.float32)


# ------------------------------------------------------------------ stamps

def stamps(rng, count, size, aspect=(0.5, 1.0), petals=0, petal_r=0.55, dome=True):
    """Ellipses (or flowers of `petals` round discs) stamped at random, wrapped, later ones on top.
    Returns (height 0..1, mask 0..1, value: one random 0..1 per stamp, to vary its colour)."""
    h = np.zeros((N, N), np.float32)
    m = np.zeros((N, N), np.float32)
    v = np.zeros((N, N), np.float32)
    for _ in range(count):
        rx = rng.uniform(size[0], size[1])
        ry = rx * rng.uniform(aspect[0], aspect[1])
        rot = rng.uniform(0, np.pi)
        cx, cy = rng.uniform(0, N, 2)
        val = rng.random()
        if petals:
            offs = [(np.cos(rot + k * 2 * np.pi / petals) * rx * 0.6, np.sin(rot + k * 2 * np.pi / petals) * rx * 0.6)
                    for k in range(petals)]
            shapes = [(ox, oy, rx * petal_r, rx * petal_r) for ox, oy in offs]
        else:
            shapes = [(0.0, 0.0, rx, ry)]
        for ox, oy, a, b in shapes:
            d, r = P._stamp_ellipse(max(a, 0.8), max(b, 0.8), rot)
            yi = (np.arange(-r, r + 1) + int(cy + oy)) % N
            xi = (np.arange(-r, r + 1) + int(cx + ox)) % N
            ix = np.ix_(yi, xi)
            inside = d > 0.0
            hv = np.sqrt(d) if dome else np.where(inside, 1.0, 0.0)
            h[ix] = np.where(inside, np.maximum(h[ix] * 0.3, 0.25 + 0.75 * hv), h[ix])
            m[ix] = np.where(inside, np.maximum(m[ix], np.clip(d * 4.0, 0, 1)), m[ix])
            v[ix] = np.where(inside, val, v[ix])
    return h, m, v


def strands(rng, count, length, width=1.0):
    """Thin straight strokes at any angle (pine needles, twigs, wiry grass): (height, mask)."""
    h = np.zeros((N, N), np.float32)
    x0 = rng.random(count) * N
    y0 = rng.random(count) * N
    ln = rng.uniform(length[0], length[1], count)
    an = rng.uniform(0, 2 * np.pi, count)
    steps = int(np.ceil(length[1]))
    for s in range(steps):
        t = s / max(steps - 1, 1)
        ok = t * length[1] <= ln
        xs = x0 + np.cos(an) * ln * t
        ys = y0 + np.sin(an) * ln * t
        for ox in ([0] if width <= 1.0 else [0, 1]):
            xi = (xs[ok] + ox).astype(np.int64) % N
            yi = ys[ok].astype(np.int64) % N
            h[yi, xi] = np.maximum(h[yi, xi], 0.6 + 0.4 * np.sin(np.pi * t))
    h = P.blur(h, 0.6)
    return np.clip(h * 1.6, 0, 1), np.clip(h * 2.5, 0, 1)


def swirls(rng, sigma=40.0, rings=6.0):
    """Soft curling bands (the mystic moss): contour lines of warped noise."""
    a = P.noise(N, sigma, rng)
    w = P.noise(N, sigma * 1.6, rng)
    f = np.sin((a + w * 0.6) * np.pi * 2 * rings)
    return f * 0.5 + 0.5


# ------------------------------------------------------------------ light and output

def light(h, bump=2.0):
    """(shade: 0 on flat ground, + facing the top-left sun, - away; crevice: + on bumps, - in hollows; normals)."""
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * bump
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * bump
    nrm = np.stack([-gx, gy, np.ones_like(h)], axis=-1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    L = np.array([-0.45, 0.55, 0.7], np.float32)
    L /= np.linalg.norm(L)
    shade = (nrm @ L - L[2]) * 2.0
    crev = h - P.blur(h, 6.0)
    return shade, crev, nrm


def compose(layers, h, lit=0.35, cav=0.3, bump=2.0, rough=0.93):
    """layers: [(mask or None for the base, tone, colours)] in paint order. The painted light shifts the tone."""
    shade, crev, nrm = light(h, bump)
    dt = lit * np.clip(shade, -0.6, 0.6) + cav * np.clip(crev * 2.5, -0.45, 0.2) - cav * 0.25 * (1.0 - h)
    col = None
    for mask, tone, cols in layers:
        c = ramp_col(tone + dt, cols)
        col = c if col is None else P.mix(col, c, np.clip(mask, 0, 1))
    alb = np.concatenate([np.clip(col, 0, 1), h[..., None]], axis=-1)
    nm = np.concatenate([nrm * 0.5 + 0.5, np.full_like(h, rough)[..., None]], axis=-1)
    return alb.astype(np.float32), nm.astype(np.float32)


def soft_edges(m, s=0.8):
    return np.clip(P.blur(m, s), 0, 1)


# ------------------------------------------------------------------ grass, per biome

def meadow_grass(rng, pal):
    # Lush, long blades over a dark undergrowth; clover patches; buttercups, daisies, a few violets
    under = P.noise(N, 30, rng)
    mott = P.noise(N, 9, rng)
    sun = P.smooth(P.noise(N, 80, rng), 0.55, 0.9)
    bh, tip = P.tufts(N, rng, count=3400, blades=(7, 13), length=(30, 70), spread=1.0)
    bh, tip = P.blur(bh, 1.0), P.blur(tip, 1.0)
    cover = np.clip(bh * 1.7, 0, 1)
    patch = P.smooth(P.noise(N, 26, rng), 0.55, 0.75)
    ch, cm, cv = stamps(rng, 1300, (6, 9), petals=3, petal_r=0.6)
    cm *= patch
    fh, fm, fv = stamps(rng, 260, (4.5, 7), petals=5, petal_r=0.5, dome=True)
    fm *= P.smooth(P.noise(N, 40, rng), 0.5, 0.7)
    h = P.norm(bh * 0.65 + under * 0.25 + ch * cm * 0.3 + fh * fm * 0.4)
    gr = tones(pal, ["foliage:0", "grass:0", "grass:1", "grass:2", "grass:3"])
    base = 0.18 + under * 0.25 + mott * 0.1
    blade = np.clip(0.35 + tip * 0.55 + mott * 0.12 + sun * 0.15, 0, 1)
    pick = (fv * 10).astype(int) % 10
    yellow, white, violet = fm * (pick < 6), fm * ((pick >= 6) & (pick < 9)), fm * (pick == 9)
    layers = [(None, base, gr), (cover, blade, gr),
              (cm, 0.45 + ch * 0.4, tones(pal, ["grass:1", "grass:2", "grass:3"])),
              (yellow, 0.5 + fh * 0.5, tones(pal, ["accent:1", "accent:0", "accent:0"])),
              (white, 0.4 + fh * 0.6, tones(pal, ["rock:3", "accent:2", "accent:2"])),
              (violet, 0.4 + fh * 0.6, tones(pal, ["accent:3", "accent:3", "accent:2"]))]
    return compose(layers, h, lit=0.32, cav=0.3, bump=1.6, rough=0.95)


def hills_grass(rng, pal):
    # Short, cropped turf (sheep country): fine dense blades, mossy hummocks, grey stones poking through
    under = P.noise(N, 22, rng)
    hum = P.noise(N, 55, rng)
    bh, tip = P.tufts(N, rng, count=6500, blades=(5, 9), length=(12, 30), spread=1.2)
    bh, tip = P.blur(bh, 0.9), P.blur(tip, 0.9)
    cover = np.clip(bh * 1.8, 0, 1)
    moss = P.smooth(P.noise(N, 18, rng) * 0.6 + hum * 0.4, 0.55, 0.75)
    sh, sm, sv = stamps(rng, 70, (7, 16), aspect=(0.55, 0.9))
    sm = np.clip(sm * 1.5, 0, 1) * P.smooth(P.noise(N, 60, rng), 0.45, 0.6)
    dh, dm, _ = stamps(rng, 140, (3.5, 5), petals=6, petal_r=0.45)
    dm *= P.smooth(P.noise(N, 50, rng), 0.55, 0.72)
    h = P.norm(bh * 0.45 + hum * 0.35 + under * 0.15 + sh * sm * 0.8)
    gr = tones(pal, ["foliage:0", "grass:0", "grass:1", "grass:2", "grass:3"])
    layers = [(None, 0.2 + under * 0.2 + hum * 0.15, gr),
              (cover, np.clip(0.3 + tip * 0.5 + hum * 0.2, 0, 1), gr),
              (moss, 0.35 + P.noise(N, 3, rng) * 0.45, tones(pal, ["foliage:1", "foliage:2", "foliage:3"])),
              (sm, 0.25 + sh * 0.55 + sv * 0.15, tones(pal, ["rock:0", "rock:1", "rock:2", "rock:3"])),
              (sm * P.smooth(sh, 0.0, 0.45) * P.smooth(P.noise(N, 6, rng), 0.5, 0.7), 0.5,
               tones(pal, ["foliage:2", "foliage:3"])),   # lichen on the stones
              (dm, 0.5 + dh * 0.5, tones(pal, ["accent:0", "accent:2", "accent:2"]))]
    return compose(layers, h, lit=0.35, cav=0.35, bump=1.8)


def highland_grass(rng, pal):
    # Moorland: wiry straw tussocks, purple heather and yellow gorse in clumps, scree pebbles in the gaps
    under = P.noise(N, 25, rng)
    bh, tip = P.tufts(N, rng, count=2600, blades=(9, 16), length=(22, 55), spread=1.4)
    bh, tip = P.blur(bh, 0.8), P.blur(tip, 0.8)
    cover = np.clip(bh * 1.6, 0, 1)
    heath = P.smooth(P.noise(N, 35, rng), 0.55, 0.7)
    hh, hm, hv = stamps(rng, 3500, (2.5, 4.5), aspect=(0.7, 1.0))
    hm *= heath
    gorse = P.smooth(P.noise(N, 45, rng), 0.68, 0.8) * (1.0 - heath)
    gh, gm, _ = stamps(rng, 1400, (2.5, 4), aspect=(0.7, 1.0))
    gm *= gorse
    ph = P.pebbles(N, rng, count=500, size=(3, 8))
    pm = np.clip(ph * 3, 0, 1) * (1.0 - cover) * P.smooth(P.noise(N, 30, rng), 0.4, 0.6)
    h = P.norm(bh * 0.55 + under * 0.25 + hh * hm * 0.35 + gh * gm * 0.35 + ph * pm * 0.5)
    gr = tones(pal, ["soil:1", "grass:0", "grass:1", "grass:2", "grass:3"])
    layers = [(None, 0.15 + under * 0.3, tones(pal, ["soil:0", "soil:1", "grass:0", "grass:1"])),
              (cover, np.clip(0.3 + tip * 0.6 + under * 0.1, 0, 1), gr),
              (pm, 0.3 + ph * 0.6, tones(pal, ["rock:0", "rock:1", "rock:2", "rock:3"])),
              (hm, 0.3 + hh * 0.5 + hv * 0.2, tones(pal, ["foliage:0", "accent:0", "accent:1"])),
              (gm, 0.5 + gh * 0.5, tones(pal, ["grass:2", "accent:3", "accent:3"]))]
    return compose(layers, h, lit=0.35, cav=0.35, bump=1.7)


def autumn_grass(rng, pal):
    # Olive-gold grass going over, fallen leaves blown across it in drifts, a little bare earth
    under = P.noise(N, 28, rng)
    bh, tip = P.tufts(N, rng, count=3000, blades=(6, 12), length=(24, 58), spread=1.1)
    bh, tip = P.blur(bh, 1.0), P.blur(tip, 1.0)
    cover = np.clip(bh * 1.7, 0, 1)
    drift = P.smooth(P.noise(N, 45, rng), 0.35, 0.75)
    lh, lm, lv = stamps(rng, 2300, (6, 11), aspect=(0.38, 0.55))
    lm *= np.clip(drift * 1.2 + 0.1, 0, 1)
    bare = P.smooth(P.noise(N, 20, rng), 0.7, 0.85) * (1.0 - cover)
    h = P.norm(bh * 0.55 + under * 0.2 + lh * lm * 0.5)
    gr = tones(pal, ["soil:0", "grass:0", "grass:1", "grass:2", "grass:3"])
    red = lm * (lv < 0.35)
    orange = lm * ((lv >= 0.35) & (lv < 0.75))
    yellow = lm * (lv >= 0.75)
    vein = P.smooth(lh, 0.3, 0.7)
    layers = [(None, 0.2 + under * 0.25, gr),
              (bare, 0.3 + under * 0.4, tones(pal, ["soil:0", "soil:1", "soil:2"])),
              (cover, np.clip(0.3 + tip * 0.6 + under * 0.1, 0, 1), gr),
              (red, 0.25 + vein * 0.5, tones(pal, ["foliage:0", "foliage:1", "foliage:2"])),
              (orange, 0.25 + vein * 0.55, tones(pal, ["foliage:1", "foliage:2", "foliage:3"])),
              (yellow, 0.3 + vein * 0.6, tones(pal, ["foliage:2", "foliage:3", "accent:0"]))]
    return compose(layers, h, lit=0.35, cav=0.32, bump=1.6)


def mystic_grass(rng, pal):
    # Deep velvet moss in slow swirls, three-leaf glimmer clover, pale glowing specks (spores, tiny blooms)
    sw = swirls(rng, 50, 5)
    under = P.noise(N, 14, rng)
    fine = P.noise(N, 2.5, rng)
    bh, tip = P.tufts(N, rng, count=2200, blades=(5, 10), length=(16, 40), spread=1.3)
    bh, tip = P.blur(bh, 1.1), P.blur(tip, 1.1)
    cover = np.clip(bh * 1.4, 0, 1) * P.smooth(P.noise(N, 40, rng), 0.35, 0.6)
    # (small lilac and rose glimmer-blossoms in a few patches, not white blobs)
    ch, cm, cv = stamps(rng, 600, (4, 7), petals=3, petal_r=0.62)
    cm *= P.smooth(P.noise(N, 30, rng), 0.55, 0.72)
    sh, sm, sv = stamps(rng, 260, (1.5, 2.6), aspect=(0.8, 1.0))
    sm *= P.smooth(P.noise(N, 60, rng), 0.45, 0.7)
    h = P.norm(sw * 0.1 + under * 0.45 + fine * 0.15 + bh * cover * 0.3 + ch * cm * 0.3)
    gr = tones(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])
    tips = tones(pal, ["grass:1", "grass:2", "grass:3", "foliage:2"])
    layers = [(None, np.clip(0.15 + under * 0.4 + sw * 0.07 + fine * 0.1, 0, 1), gr),
              (cover, np.clip(0.3 + tip * 0.6, 0, 1), tips),
              (cm * (cv < 0.7), 0.35 + ch * 0.5, tones(pal, ["bark:2", "accent:0", "bark:3"])),
              (cm * (cv >= 0.7), 0.35 + ch * 0.5, tones(pal, ["bark:2", "accent:1"])),
              (sm * 0.7, 0.3 + sh * 0.6, tones(pal, ["grass:3", "foliage:3"]))]
    return compose(layers, h, lit=0.3, cav=0.3, bump=1.4, rough=0.9)


# ------------------------------------------------------------------ forest floor, per biome

def meadow_forest(rng, pal):
    # Broad brown leaves of last year, twigs, a few green shoots
    soil = P.noise(N, 30, rng)
    fine = P.noise(N, 3, rng)
    lh, lm, lv = stamps(rng, 4200, (8, 14), aspect=(0.45, 0.65))
    th, tm = strands(rng, 160, (30, 70), width=2)
    gh, tip = P.tufts(N, rng, count=500, blades=(4, 8), length=(16, 40), spread=1.0)
    gm = np.clip(gh * 1.8, 0, 1)
    h = P.norm(soil * 0.25 + fine * 0.1 + lh * lm * 0.6 + th * 0.4 + gh * 0.3)
    vein = P.smooth(lh, 0.3, 0.75)
    layers = [(None, 0.1 + soil * 0.35 + fine * 0.15, tones(pal, ["soil:0", "soil:1", "soil:2"])),
              (lm * (lv < 0.7), 0.2 + vein * 0.6 + lv * 0.2, tones(pal, ["soil:1", "soil:2", "soil:3"])),
              (lm * (lv >= 0.7), 0.2 + vein * 0.6, tones(pal, ["foliage:0", "foliage:1", "soil:2"])),
              (tm, 0.2 + th * 0.5, tones(pal, ["bark:0", "bark:1", "bark:2", "bark:3"])),
              (gm, 0.3 + tip * 0.6, tones(pal, ["grass:0", "grass:1", "grass:2", "grass:3"]))]
    return compose(layers, h, lit=0.4, cav=0.5, bump=2.2)


def hills_forest(rng, pal):
    # Pine needles over dark loam, cones, cushions of moss
    soil = P.noise(N, 24, rng)
    nh, nm = strands(rng, 26000, (10, 22))
    nh2, nm2 = strands(rng, 12000, (10, 22))
    mh = P.noise(N, 3, rng)
    moss = P.smooth(P.noise(N, 28, rng) + (mh - 0.5) * 0.35, 0.5, 0.78) * (0.55 + 0.45 * mh)
    ch, cm, cv = stamps(rng, 90, (8, 13), aspect=(0.55, 0.7))
    h = P.norm(soil * 0.25 + nh * 0.35 + nh2 * 0.2 + moss * (0.4 + mh * 0.2) + ch * cm * 0.6)
    layers = [(None, 0.1 + soil * 0.3, tones(pal, ["soil:0", "soil:1", "soil:2"])),
              (nm, 0.3 + nh * 0.5, tones(pal, ["soil:1", "soil:2", "bark:3", "soil:3"])),
              (nm2, 0.3 + nh2 * 0.4, tones(pal, ["bark:1", "bark:2", "soil:2"])),
              (moss, 0.3 + mh * 0.6, tones(pal, ["foliage:0", "foliage:1", "foliage:2", "foliage:3"])),
              (cm, 0.2 + ch * 0.6 + np.sin(ch * 30) * 0.08, tones(pal, ["bark:0", "bark:1", "bark:2", "bark:3"]))]
    return compose(layers, h, lit=0.4, cav=0.5, bump=2.2)


def highland_forest(rng, pal):
    # Needles and grit, flat stones crusted with pale lichen
    soil = P.noise(N, 20, rng)
    nh, nm = strands(rng, 18000, (8, 18))
    sh, sm, sv = stamps(rng, 140, (12, 30), aspect=(0.5, 0.85))
    lich = P.smooth(P.noise(N, 5, rng), 0.55, 0.7) * sm
    ph = P.pebbles(N, rng, count=900, size=(2, 5))
    h = P.norm(soil * 0.25 + nh * 0.3 + sh * sm * 0.7 + ph * 0.25)
    layers = [(None, 0.1 + soil * 0.3 + ph * 0.3, tones(pal, ["soil:0", "soil:1", "soil:2", "rock:2"])),
              (nm, 0.3 + nh * 0.5, tones(pal, ["soil:1", "bark:2", "grass:2"])),
              (sm, 0.25 + sh * 0.5 + sv * 0.2, tones(pal, ["rock:0", "rock:1", "rock:2", "rock:3"])),
              (lich, 0.5 + soil * 0.4, tones(pal, ["grass:2", "grass:3", "accent:2"]))]
    return compose(layers, h, lit=0.42, cav=0.5, bump=2.4)


def autumn_forest(rng, pal):
    # A deep drift of autumn leaves, red, orange and gold, over dark wet soil
    soil = P.noise(N, 30, rng)
    l1h, l1m, l1v = stamps(rng, 3800, (8, 14), aspect=(0.45, 0.62))
    l2h, l2m, l2v = stamps(rng, 2600, (9, 15), aspect=(0.45, 0.62))
    th, tm = strands(rng, 90, (30, 60), width=2)
    h = P.norm(soil * 0.2 + l1h * l1m * 0.45 + l2h * l2m * 0.6 + th * 0.3)
    v1, v2 = P.smooth(l1h, 0.3, 0.75), P.smooth(l2h, 0.3, 0.75)
    deep = tones(pal, ["foliage:0", "foliage:1", "foliage:2"])
    warm = tones(pal, ["foliage:1", "foliage:2", "foliage:3"])
    gold = tones(pal, ["foliage:2", "foliage:3", "accent:0"])
    layers = [(None, 0.1 + soil * 0.3, tones(pal, ["soil:0", "soil:1", "soil:2"])),
              (l1m * (l1v < 0.5), 0.15 + v1 * 0.5, tones(pal, ["soil:1", "foliage:0", "foliage:1"])),   # older, browner
              (l1m * (l1v >= 0.5), 0.15 + v1 * 0.6, deep),
              (l2m * (l2v < 0.45), 0.2 + v2 * 0.65, warm),
              (l2m * ((l2v >= 0.45) & (l2v < 0.8)), 0.2 + v2 * 0.65, deep),
              (l2m * (l2v >= 0.8), 0.25 + v2 * 0.7, gold),
              (tm, 0.2 + th * 0.5, tones(pal, ["bark:0", "bark:1", "bark:2", "bark:3"]))]
    return compose(layers, h, lit=0.4, cav=0.45, bump=2.2)


def mystic_forest(rng, pal):
    # Violet loam, teal moss cushions, fallen fronds, and pale fungus dots that glow in the gloom
    soil = P.noise(N, 26, rng)
    fine = P.noise(N, 3, rng)
    mh = P.noise(N, 4, rng)
    moss = P.smooth(P.noise(N, 22, rng) + (mh - 0.5) * 0.35, 0.45, 0.75) * (0.5 + 0.5 * mh)
    fh, fm, fv = stamps(rng, 1000, (7, 13), aspect=(0.3, 0.42))
    fm *= 1.0 - moss
    gh, gm, gv = stamps(rng, 1100, (2.5, 5.5), aspect=(0.75, 1.0))
    gm *= P.smooth(P.noise(N, 18, rng), 0.5, 0.68)
    h = P.norm(soil * 0.3 + fine * 0.1 + moss * (0.35 + mh * 0.25) + fh * 0.3 + gh * gm * 0.4)
    layers = [(None, 0.1 + soil * 0.35 + fine * 0.15, tones(pal, ["soil:0", "soil:1", "soil:2", "soil:3"])),
              (moss, 0.3 + mh * 0.6, tones(pal, ["grass:0", "grass:1", "grass:2", "grass:3"])),
              (fm * 0.9, 0.1 + fv * 0.35 + P.smooth(fh, 0.2, 0.9) * 0.45, tones(pal, ["soil:1", "foliage:0", "foliage:1", "foliage:2"])),
              (gm * 0.9, 0.35 + gh * 0.6, tones(pal, ["soil:3", "accent:0", "foliage:3"]))]
    return compose(layers, h, lit=0.35, cav=0.45, bump=2.0, rough=0.9)


TEXTURES = {
    "meadow_grass": meadow_grass, "hills_grass": hills_grass, "highland_grass": highland_grass,
    "autumn_grass": autumn_grass, "mystic_grass": mystic_grass,
    "meadow_forest": meadow_forest, "hills_forest": hills_forest, "highland_forest": highland_forest,
    "autumn_forest": autumn_forest, "mystic_forest": mystic_forest,
}


def main():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    rows = []
    for b in BIOMES:
        pal = palette(b)
        row = []
        for kind in ("grass", "forest"):
            name = "%s_%s" % (b, kind)
            prev = os.path.join(OUT, name + "_alb.png")
            if only and name not in only:
                if os.path.exists(prev):
                    import bpy
                    img = bpy.data.images.load(prev)
                    arr = np.flipud(np.array(img.pixels[:], np.float32).reshape(img.size[1], img.size[0], 4))
                    bpy.data.images.remove(img)
                    row.append(arr[::4, ::4, :3])
                continue
            rng = np.random.default_rng(1000 + list(TEXTURES).index(name))
            alb, nrm = TEXTURES[name](rng, pal)
            P.save_png(prev, alb)
            P.save_png(os.path.join(OUT, name + "_nrm.png"), nrm)
            print("texture", name)
            row.append(alb[::4, ::4, :3])
        if row:
            rows.append(np.concatenate([np.concatenate([r, r], axis=0) for r in row], axis=1))
    if rows and all(r.shape == rows[0].shape for r in rows):
        sheet = np.concatenate(rows, axis=0)
        P.save_png(os.path.join(P.ROOT, "art", "out", "biome_ground_preview.png"), sheet)


if __name__ == "__main__":
    main()
