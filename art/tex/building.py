"""Tone textures for generated buildings: WoW-style, big chunky shapes with painted light, little detail.

Each texture is a TONE map, not a colour: 0 = the darkest tone of a palette ramp, 1 = the lightest.
shaders/palette_ramp.gdshader maps tone → the settlement's palette ramp (scripts/procgen/palettes.gd),
so one texture set serves every city and nothing outside the palette is ever drawn.

Run:  blender -b --python-exit-code 1 -P art/tex/building.py
Writes assets/env/building/tex/<name>_tone.png + <name>_nrm.png and art/out/building_tex_preview.png
(each texture coloured with the Millbrook palette, as the game would show it).
"""
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import painter as P  # noqa: E402

N = 512
OUT = os.path.join(P.ROOT, "assets", "env", "building", "tex")
L = np.array([-0.5, 0.6, 0.62], np.float32)   # painted light: from the top left
L /= np.linalg.norm(L)


def _normals(h, bump):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * bump
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * bump
    n = np.stack([-gx, gy, np.ones_like(h)], axis=-1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True)


def _lit(h, bump):
    """Painted light from the height field: > 0 on faces turned to the light, < 0 away (0 when flat)."""
    return (_normals(h, bump) @ L - L[2]) * 2.0


def _stretch(a, axis, reach, step=2):
    acc = np.zeros_like(a)
    for k in range(-reach, reach + 1, step):
        acc += np.roll(a, k, axis=axis)
    return P.norm(acc)


def _partition(rng, count, lo, hi):
    """Random widths (fractions of 1) for `count` pieces, each within lo..hi of the mean."""
    w = rng.uniform(lo, hi, count)
    return np.concatenate([[0.0], np.cumsum(w / w.sum())])


# ------------------------------------------------------------------ textures

def _cracks(rng, sigma, width, mask_lo):
    """Thin wandering hairline cracks (1 on a crack), only where a broad mask allows."""
    c = 1.0 - P.smooth(np.abs(P.noise(N, sigma, rng) - 0.5), 0.0, width)
    return c * P.smooth(P.noise(N, 50, rng), mask_lo, mask_lo + 0.1)


def plaster(rng):
    """Wattle and daub (Millbrook, Emberleaf, Glimmerwood): hand-trowelled render with sweeping strokes,
    lumpy daub, damp stains, hairline cracks, and chipped patches where the woven wattle shows through."""
    # Trowel strokes: soft lumps smeared in two directions, a patchwork of both
    s1 = _stretch(P.noise(N, 5, rng), 1, 26, 2)
    s2 = _stretch(P.noise(N, 5, rng), 0, 18, 2)
    pick = P.smooth(P.noise(N, 30, rng), 0.4, 0.6)
    strokes = s1 * pick + s2 * (1.0 - pick)
    lumps = P.noise(N, 10, rng)
    h = strokes * 0.45 + lumps * 0.35 + P.noise(N, 2, rng) * 0.08
    tone = 0.62 + (P.noise(N, 70, rng) - 0.5) * 0.22 + (strokes - 0.5) * 0.34 + (lumps - 0.5) * 0.1
    tone -= P.smooth(P.noise(N, 40, rng), 0.66, 0.9) * 0.18          # damp stains
    # Chipped patches: the daub fallen away showing the brick or stone behind, a dark painted edge
    # inside the hole and a lit lip of plaster round it
    hn = P.noise(N, 34, rng) * 0.75 + P.noise(N, 7, rng) * 0.25
    hole = P.smooth(hn, 0.705, 0.715)
    lip = P.smooth(hn, 0.66, 0.70) * (1.0 - hole)
    inner = hole * (1.0 - P.smooth(hn, 0.715, 0.75))
    y, x = np.mgrid[0:N, 0:N].astype(np.float32)
    rows, per = 16, 6
    ry = (y / N * rows) % 1.0
    row = np.floor(y / N * rows)
    rx = (x / N * per + 0.5 * (row % 2)) % 1.0
    joint = np.maximum(P.smooth(np.abs(ry - 0.5) * 2, 0.8, 0.95), P.smooth(np.abs(rx - 0.5) * 2, 0.9, 0.97))
    bid = (np.floor(x / N * per + 0.5 * (row % 2)) % per + row * per).astype(np.int64)
    btone = np.asarray(rng.uniform(0.2, 0.42, rows * per), np.float32)[bid]
    behind = btone * (1.0 - 0.75 * joint)
    h = h * (1.0 - hole) + (0.05 - joint * 0.08) * hole
    tone = tone * (1.0 - hole) + behind * hole
    tone -= inner * 0.12
    tone += lip * 0.1
    cr = _cracks(rng, 14, 0.012, 0.55)
    tone -= cr * 0.3 * (1.0 - hole)
    h -= cr * 0.15
    tone += _lit(h, 4.0) * 0.14
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 4.0


def render(rng):
    """Whitewash over rubble (Hollowmere): the stones' shapes still show as soft bumps under thick lime,
    the joints a little greyer, drips and flaking where the wash has worn off the stone."""
    f1, f2, ids, cell = P.voronoi(N, 30, rng, jitter=1.0)
    edge = (f2 - f1) / cell
    bump = P.blur(P.smooth(edge, 0.0, 0.3) * (1.0 - 0.4 * (f1 / cell) ** 2), 3.0)
    h = P.norm(bump) * 0.7 + P.noise(N, 3, rng) * 0.12 + P.noise(N, 12, rng) * 0.18
    tone = 0.66 + (P.norm(bump) - 0.5) * 0.18 + (P.noise(N, 60, rng) - 0.5) * 0.14
    tone -= (1.0 - P.smooth(edge, 0.0, 0.12)) * 0.12                    # greyer joints
    drip = _stretch(P.noise(N, 3, rng), 0, 40, 2)
    tone -= P.smooth(drip, 0.62, 0.8) * P.smooth(P.noise(N, 35, rng), 0.55, 0.7) * 0.16
    flake = P.smooth(P.noise(N, 18, rng) * 0.75 + P.noise(N, 4, rng) * 0.25, 0.71, 0.74)
    stone_t = 0.22 + 0.2 * P.per_cell(ids, rng) * P.smooth(edge, 0.0, 0.1)
    tone = tone * (1.0 - flake) + stone_t * flake
    h -= flake * 0.12
    tone += _lit(h, 5.0) * 0.12
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 5.0


def timber(rng):
    """Beam wood: long soft grain along U and a few long splits."""
    grain = _stretch(P.noise(N, 2.5, rng), 1, 60, 3)
    broad = P.noise(N, 40, rng)
    tone = 0.32 + grain * 0.32 + broad * 0.18
    h = grain * 0.6
    y = np.arange(N)[:, None]
    x = np.arange(N)[None, :]
    for _ in range(4):
        y0 = rng.uniform(0, N)
        x0 = rng.uniform(0, N)
        ln = rng.uniform(0.25, 0.6) * N
        wob = np.sin((x - x0) / N * np.pi * 2 * rng.uniform(1, 2)) * 3
        dx = (x - x0) % N
        on = (dx < ln) * np.exp(-((y - y0 - wob) ** 2) / 2.0)
        tone -= on * 0.25 * np.sin(np.clip(dx / ln, 0, 1) * np.pi)
        h -= on * 0.3
    tone += _lit(h, 3.0) * 0.12
    return np.clip(tone, 0, 1), h, 3.0


def stone(rng):
    """Chunky ashlar: 4 courses per tile, 2-3 pillowy blocks per course with rounded, uneven edges,
    dark mortar."""
    rows = 4
    rh = N // rows
    h = np.zeros((N, N), np.float32)
    base = np.zeros((N, N), np.float32)
    X = np.arange(N, dtype=np.float32)
    wob = (P.noise(N, 9, rng) - 0.5) * 14.0         # uneven block edges
    r_c = 18.0                                       # corner rounding (px)
    for r in range(rows):
        k = int(rng.integers(2, 4))
        bounds = _partition(rng, k, 0.7, 1.3) * N
        off = rng.uniform(0, N)
        xs = (X - off) % N
        idx = np.clip(np.searchsorted(bounds, xs, side="right") - 1, 0, k - 1)
        dx = np.minimum(xs - bounds[idx], bounds[idx + 1] - xs)
        tones = rng.uniform(0.42, 0.72, k)
        lift = rng.uniform(0.85, 1.0, k)
        yy = np.arange(rh, dtype=np.float32)[:, None]
        dy = np.minimum(yy, rh - 1 - yy)
        DX = np.broadcast_to(dx[None, :], (rh, N))
        DY = np.broadcast_to(dy, (rh, N))
        corner = (DX < r_c) & (DY < r_c)
        d = np.where(corner, r_c - np.sqrt((r_c - DX) ** 2 + (r_c - DY) ** 2), np.minimum(DX, DY))
        d = d + wob[r * rh:(r + 1) * rh]
        h[r * rh:(r + 1) * rh] = P.smooth(d, 3.0, 26.0) * lift[idx][None, :]
        base[r * rh:(r + 1) * rh] = tones[idx][None, :]
    h += (P.noise(N, 14, rng) - 0.5) * 0.1 * (h > 0.05)
    lit = _lit(h, 9.0)
    tone = base * (0.3 + 0.7 * P.smooth(h, 0.0, 0.3)) + lit * 0.28 + (P.noise(N, 40, rng) - 0.5) * 0.1
    tone = np.where(h < 0.04, 0.08 + h, tone)
    return np.clip(tone, 0, 1), h, 9.0


def _shingles(rng, rows, per_row, bulge, varied):
    """Rows of overlapping roof tiles. Image y = down the roof. bulge = how far each tile's rounded
    bottom hangs over the row below (0 = straight-cut slates)."""
    rh = N / rows
    y = np.arange(N, dtype=np.float32)[:, None] * np.ones((1, N), np.float32)
    x = np.ones((N, 1), np.float32) * np.arange(N, dtype=np.float32)[None, :]
    row = np.floor(y / rh).astype(np.int32)
    t = y / rh - row
    tables = []
    for r in range(rows):
        k = per_row if not varied else int(rng.integers(per_row - 1, per_row + 2))
        b = _partition(rng, k, 0.75 if varied else 0.95, 1.25 if varied else 1.05)
        off = (0.5 / k if r % 2 else 0.0) + rng.uniform(-0.04, 0.04)
        tables.append((k, b, off, rng.uniform(0.4, 0.62, k)))

    def locate(rr):
        u = np.zeros_like(x)
        tone = np.zeros_like(x)
        side = np.zeros_like(x)
        for r in range(rows):
            k, b, off, tones = tables[r]
            m = rr == r
            xs = ((x[m] / N - off) % 1.0)
            i = np.clip(np.searchsorted(b, xs, side="right") - 1, 0, k - 1)
            w = b[i + 1] - b[i]
            u[m] = (xs - b[i]) / w
            side[m] = np.minimum(xs - b[i], b[i + 1] - xs) * N
            tone[m] = tones[i]
        return u, tone, side

    u_up, tone_up, _ = locate((row - 1) % rows)
    u_cur, tone_cur, side_cur = locate(row)
    ext = bulge * np.sqrt(np.clip(1.0 - (2.0 * u_up - 1.0) ** 2, 0, 1)) + 0.04
    above = t < ext                                   # the rounded foot of the tile above
    tv = np.where(above, 1.0, t)                      # 0 at a tile's top (under the row above) → 1 at its foot
    h = np.where(above, 0.75 + 0.25 * (1 - t / ext), 0.15 + 0.6 * tv)
    shadow = np.where(above, 0.0, np.exp(-(t - ext) / 0.16))
    gap = np.where(above, 0.0, 1.0 - P.smooth(side_cur, 1.0, 4.0))
    base = np.where(above, tone_up, tone_cur)
    tone = base * (0.55 + 0.45 * tv) + np.where(above, 0.12 * P.smooth(ext - t, 0.0, 0.05) + 0.06, 0.0)
    tone = tone * (1 - 0.65 * shadow) * (1 - 0.7 * gap)
    tone += (P.noise(N, 12, rng) - 0.5) * 0.08
    tone += _lit(h, 4.0) * 0.08
    return np.clip(tone, 0, 1), h.astype(np.float32), 4.0


def shingle(rng):
    """Big clay shingles with rounded feet (Millbrook)."""
    return _shingles(rng, rows=6, per_row=5, bulge=0.32, varied=False)


def slate(rng):
    """Flat, straight-cut slates of uneven widths (highlands, castle)."""
    return _shingles(rng, rows=7, per_row=5, bulge=0.0, varied=True)


def plank(rng):
    """Vertical door boards, dark seams, grain along V."""
    boards = 4
    grain = _stretch(P.noise(N, 2.5, rng), 0, 60, 3)
    x = np.arange(N)[None, :] / N
    seam = P.smooth(np.abs((x * boards) % 1.0 - 0.5) * 2.0, 0.88, 0.97)
    board = np.floor(x * boards).astype(np.int32)
    tones = rng.uniform(0.45, 0.65, boards)[board] * np.ones((N, 1))
    h = grain * 0.5 + (1 - seam) * 0.5
    tone = tones + (grain - 0.5) * 0.25
    tone = tone * (1 - 0.8 * seam) + _lit(h, 3.0) * 0.1
    return np.clip(tone, 0, 1), h, 3.0


def _blocks(rng, rows, kmin, kmax, r_c, wob_px, tone_lo, tone_hi, soft):
    """Courses of pillowy blocks with rounded, uneven edges and dark joints (ashlar, brick, moonstone)."""
    rh = N // rows
    h = np.zeros((N, N), np.float32)
    base = np.zeros((N, N), np.float32)
    X = np.arange(N, dtype=np.float32)
    wob = (P.noise(N, 9, rng) - 0.5) * wob_px
    for r in range(rows):
        k = int(rng.integers(kmin, kmax + 1))
        bounds = _partition(rng, k, 0.8, 1.2) * N
        off = (0.5 / k if r % 2 else 0.0) * N + rng.uniform(-0.05, 0.05) * N
        xs = (X - off) % N
        idx = np.clip(np.searchsorted(bounds, xs, side="right") - 1, 0, k - 1)
        dx = np.minimum(xs - bounds[idx], bounds[idx + 1] - xs)
        tones = rng.uniform(tone_lo, tone_hi, k)
        lift = rng.uniform(0.85, 1.0, k)
        yy = np.arange(rh, dtype=np.float32)[:, None]
        dy = np.minimum(yy, rh - 1 - yy)
        DX = np.broadcast_to(dx[None, :], (rh, N))
        DY = np.broadcast_to(dy, (rh, N))
        corner = (DX < r_c) & (DY < r_c)
        d = np.where(corner, r_c - np.sqrt((r_c - DX) ** 2 + (r_c - DY) ** 2), np.minimum(DX, DY))
        d = d + wob[r * rh:(r + 1) * rh]
        h[r * rh:(r + 1) * rh] = P.smooth(d, 2.0, soft) * lift[idx][None, :]
        base[r * rh:(r + 1) * rh] = tones[idx][None, :]
    return h, base


def brick(rng):
    """Chunky running-bond bricks (Emberleaf): 9 courses and 4 bricks a course per tile, each brick its
    own shade, soft pillowy faces, a few chipped corners, deep dark joints."""
    h, base = _blocks(rng, rows=9, kmin=4, kmax=4, r_c=7.0, wob_px=4.0, tone_lo=0.38, tone_hi=0.78, soft=11.0)
    h += (P.noise(N, 5, rng) - 0.5) * 0.12 * (h > 0.05)
    chips = P.smooth(P.noise(N, 6, rng), 0.84, 0.9)
    h *= 1.0 - chips * 0.6
    lit = _lit(h, 7.0)
    tone = base * (0.35 + 0.65 * P.smooth(h, 0.0, 0.35)) + lit * 0.25 + (P.noise(N, 30, rng) - 0.5) * 0.12
    tone = np.where(h < 0.05, 0.06 + h, tone)
    return np.clip(tone, 0, 1), h, 7.0


def fieldstone(rng):
    """Rubble walling (Hollowmere, Millbrook barns): rounded stones of mixed sizes packed in dark mortar."""
    f1, f2, ids, cell = P.voronoi(N, 30, rng, jitter=1.0)
    edge = (f2 - f1) / cell
    big = P.per_cell(ids, rng)
    dome = P.smooth(edge, 0.03, 0.28) * (1.0 - 0.45 * (f1 / cell) ** 2)
    h = P.norm(dome) * (0.8 + 0.2 * big)
    h += (P.noise(N, 6, rng) - 0.5) * 0.1 * (h > 0.05)
    lit = _lit(h, 8.0)
    tone = (0.38 + 0.36 * P.per_cell(ids, rng)) * (0.35 + 0.65 * P.smooth(h, 0.0, 0.3)) + lit * 0.3
    tone += (P.noise(N, 25, rng) - 0.5) * 0.1
    tone = np.where(h < 0.04, 0.07 + h, tone)
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 8.0


def boards(rng):
    """Weatherboard siding (barns, sheds): 6 overlapping horizontal boards per tile, each lit along its
    lower lip and shadowed under the board above, long grain, a butt joint here and there."""
    rows = 6
    rh = N / rows
    y = np.arange(N, dtype=np.float32)[:, None] * np.ones((1, N), np.float32)
    x = np.ones((N, 1), np.float32) * np.arange(N, dtype=np.float32)[None, :]
    row = np.floor(y / rh).astype(np.int32)
    t = y / rh - row                                     # 0 at a board's top → 1 at its lip
    grain = _stretch(P.noise(N, 2.5, rng), 1, 60, 3)
    tones = rng.uniform(0.45, 0.68, rows)[row]
    joint = np.zeros((N, N), np.float32)
    for r in range(rows):
        for _ in range(int(rng.integers(1, 3))):
            jx = rng.uniform(0, N)
            d = np.abs(((x - jx + N / 2) % N) - N / 2)
            joint = np.maximum(joint, (row == r) * (1.0 - P.smooth(d, 1.0, 3.5)))
    h = 0.2 + 0.7 * t + grain * 0.15
    tone = tones * (0.6 + 0.4 * t) + (grain - 0.5) * 0.22
    tone *= 1.0 - 0.7 * np.exp(-t / 0.09)                 # the shadow under the lap above
    tone += P.smooth(t, 0.85, 0.97) * 0.12                # the lit lip
    tone *= 1.0 - 0.75 * joint
    tone += _lit(h, 3.0) * 0.06
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 3.0


def moonstone(rng):
    """Big smooth dressed blocks (Glimmerwood): 3 tall courses, 2 blocks each, very soft rounded edges,
    pale veins of light in the stone."""
    h, base = _blocks(rng, rows=3, kmin=2, kmax=2, r_c=34.0, wob_px=6.0, tone_lo=0.5, tone_hi=0.72, soft=40.0)
    vein = P.noise(N, 22, rng)
    vein = (1.0 - P.smooth(np.abs(vein - 0.5), 0.0, 0.012)) * P.smooth(P.noise(N, 40, rng), 0.45, 0.65)
    lit = _lit(h, 10.0)
    tone = base * (0.3 + 0.7 * P.smooth(h, 0.0, 0.4)) + lit * 0.25 + vein * 0.18 * (h > 0.2)
    tone += (P.noise(N, 60, rng) - 0.5) * 0.08
    tone = np.where(h < 0.04, 0.05 + h, tone)
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 10.0


def thatch(rng):
    """Deep straw thatch (Millbrook): 4 bundled courses per tile, straw running down the roof, each
    course's cut edge lighter, a soft shadow under it."""
    rows = 4
    rh = N / rows
    y = np.arange(N, dtype=np.float32)[:, None] * np.ones((1, N), np.float32)
    row = np.floor(y / rh).astype(np.int32)
    t = y / rh - row
    straw = _stretch(P.noise(N, 1.2, rng), 0, 30, 2)
    straw = P.norm(straw + 0.6 * _stretch(P.noise(N, 3.0, rng), 0, 50, 3))
    gaps = 1.0 - P.smooth(straw, 0.18, 0.4)
    clumps = P.noise(N, 18, rng)
    edge_wob = (P.noise(N, 10, rng) - 0.5) * 0.18
    tt = np.clip(t + edge_wob, 0.0, 1.0)
    h = 0.25 + 0.6 * tt + straw * 0.25 + clumps * 0.1
    tone = 0.5 + (straw - 0.5) * 0.75 + (clumps - 0.5) * 0.18
    tone *= (0.55 + 0.45 * tt) * (1.0 - 0.55 * gaps)
    tone *= 1.0 - 0.6 * np.exp(-tt / 0.12)
    tone += P.smooth(tt, 0.88, 0.99) * 0.15
    tone += _lit(h, 3.0) * 0.06
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 3.0


def mottle(rng):
    """Soft, nearly flat mottling (cloth, leaves, soil, iron): broad blotches and a few damp patches, no
    pattern of its own, so small props take their look from their shape and the palette."""
    tone = 0.62 + (P.noise(N, 70, rng) - 0.5) * 0.18 + (P.noise(N, 20, rng) - 0.5) * 0.07
    tone -= P.smooth(P.noise(N, 45, rng), 0.7, 0.9) * 0.12
    h = P.noise(N, 14, rng) * 0.4
    tone += _lit(h, 2.0) * 0.05
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 2.0


def scale(rng):
    """Fish-scale shingles (Glimmerwood): small round-footed tiles hanging well over the row below."""
    return _shingles(rng, rows=8, per_row=6, bulge=0.6, varied=False)


def crag(rng):
    """Wild rock (boulders, outcrops): a few big flat facets, each lit as one plane (WoW-style painted rock), a
    lighter rim where facets meet, dark hairline cracks, soft grain."""
    f1, f2, ids, cell = P.voronoi(N, 7, rng, jitter=1.0)
    edge = (f2 - f1) / cell
    face = P.per_cell(ids, rng)
    ridge = 1.0 - P.smooth(edge, 0.0, 0.08)
    h = P.norm(face * 0.6 + P.smooth(edge, 0.0, 0.4) * 0.4)
    grain = P.noise(N, 4, rng)
    g1, g2, _, gc = P.voronoi(N, 26, rng, jitter=1.0)
    cr = (1.0 - P.smooth((g2 - g1) / gc, 0.0, 0.035)) * P.smooth(P.noise(N, 30, rng), 0.5, 0.62)
    tone = 0.3 + 0.45 * face + ridge * 0.18 + (grain - 0.5) * 0.12 + (P.noise(N, 40, rng) - 0.5) * 0.15
    tone = tone * (1.0 - 0.55 * cr)
    h = np.clip(h - cr * 0.3, 0, 1)
    return np.clip(tone, 0, 1).astype(np.float32), h.astype(np.float32), 5.0


TEXTURES = [("plaster", plaster), ("timber", timber), ("stone", stone), ("shingle", shingle),
            ("slate", slate), ("plank", plank), ("brick", brick), ("fieldstone", fieldstone),
            ("boards", boards), ("moonstone", moonstone), ("thatch", thatch), ("scale", scale),
            ("render", render), ("mottle", mottle), ("crag", crag)]
# The preview colours each texture with a village that uses it: texture → (city, ramp)
PREVIEW = {"plaster": ("millbrook", "plaster"), "timber": ("millbrook", "timber"), "stone": ("castle", "stone"),
           "shingle": ("millbrook", "roof"), "slate": ("hollowmere", "roof"), "plank": ("millbrook", "timber"),
           "brick": ("emberleaf", "brick"), "fieldstone": ("hollowmere", "stone"), "boards": ("millbrook", "timber"),
           "moonstone": ("glimmerwood", "moon"), "thatch": ("millbrook", "thatch"), "scale": ("glimmerwood", "roof"),
           "render": ("hollowmere", "plaster"), "mottle": ("emberleaf", "cloth"),
           "crag": ("hollowmere", "stone")}


# ------------------------------------------------------------------ output + preview

def palette(city):
    """Read a settlement palette from the game's palettes.gd (one source of truth)."""
    src = open(os.path.join(P.ROOT, "scripts", "procgen", "palettes.gd")).read()
    block = src[src.index('"%s": {' % city):]
    block = block[:block.index("},")]
    return {k: [P.hexc(c) for c in re.findall(r'"(#[0-9a-fA-F]{6})"', v)]
            for k, v in re.findall(r'"(\w+)":\s*\[([^\]]*)\]', block)}


def to_ramp(tone, ramp):
    x = np.clip(tone, 0, 1) * 3.0
    cs = np.array(ramp, np.float32)
    return np.stack([np.interp(x, [0, 1, 2, 3], cs[:, k]) for k in range(3)], axis=-1)


def build():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    rng = np.random.default_rng(20261129)
    tiles = []
    for name, fn in TEXTURES:
        tone, h, bump = fn(rng)   # (always run, so each texture's random stream stays the same)
        tone = tone.astype(np.float32)
        if not only or name in only:
            P.save_png(os.path.join(OUT, name + "_tone.png"), np.stack([tone] * 3, axis=-1))
            P.save_png(os.path.join(OUT, name + "_nrm.png"), _normals(h, bump) * 0.5 + 0.5)
            print("texture", name, "tone %.2f..%.2f" % (tone.min(), tone.max()))
        city, ramp = PREVIEW[name]
        tiles.append(to_ramp(tone, palette(city)[ramp]))
    tiles += [np.zeros_like(tiles[0])] * (-len(tiles) % 7)
    sheet = np.concatenate([np.concatenate(tiles[k:k + 7], axis=1) for k in range(0, len(tiles), 7)], axis=0)
    P.save_png(os.path.join(P.ROOT, "art", "out", "building_tex_preview.png"), sheet.astype(np.float32))


if __name__ == "__main__":
    build()
