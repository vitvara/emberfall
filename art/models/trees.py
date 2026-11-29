"""Generated trees (Blender, low poly, smooth and cartoony: big soft leaf clumps and broadly painted bark
from art/tex/cartoon.py, via art/tex/oak.py and art/tex/trees.py). Five species, each with a cheap shadow caster and a distant stand-in:

  oak_1, oak_2      big round oaks (13-16 m, crowns 16-20 m wide)
  oak_3, oak_4      lopsided "edge" oaks whose crown reaches out along +X: beside a road with +X over it,
                    two rows arch into a leafy tunnel
  pine_1..3         tall conifers (13-16 m): whorls of drooping tiered fronds, narrowing to the tip
  dead_1..3         bare, gnarled, bleached dead trees (11-14 m) with broken branches
  jungle_1, _2      jungle giants (18-22 m): twisting trunk on buttress roots, a wide flat umbrella crown
                    of broad leaves, vines hanging from the limbs
  birch_1, _2       slender white birches (11-13 m; birch_2 has twin stems) with small airy crowns

Run:  blender -b --python-exit-code 1 -P art/models/trees.py
Writes assets/env/trees/<name>.glb (origin at the trunk base, +Y up, metres), <name>_shadow.glb (shadow-only:
limbs plus flat opaque scalloped discs, since alpha-tested cards are slow in the shadow pass) and
<name>_far.glb (main limbs and a few big cards), and art/out/trees_preview.png.

Scale: the hero is 1.8 m; trees are oversized (stylised fantasy), lowest leaves well above head height.
Normals: the bark has smooth radial normals; leaf cards' normals point out from the crown (an ellipsoid; for
pines, out from the trunk), so a canopy shades as one soft mass instead of flat cards.
"""
import math
import os
import random
import sys

import bpy
from mathutils import Matrix, Quaternion, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "tex"))
import painter as P  # noqa: E402
import oak as OAK_TEX  # noqa: E402
import trees as TREE_TEX  # noqa: E402

OUT = os.path.join(P.ROOT, "assets", "env", "trees")
TEXDIR = os.path.join(OUT, "tex")
BARK_METRES = 3.0   # one bark tile covers this many metres along a branch (broad painted streaks)
UP = Vector((0, 0, 1))


class Branch:
    def __init__(self, pts, radii, level):
        self.pts = pts
        self.radii = radii
        self.level = level


# ------------------------------------------------------------------ skeleton

def grow(rnd, start, d, length, radius, level, bias, out, clumps, max_level=3, gnarl=1.0):
    """A branch from start along d (bending upward a little as it goes), then 2-3 children at its end
    (and sometimes one part way along). Ends get leaf clumps. gnarl: how much the branches wander."""
    segs = max(3, int(length / 1.1))
    pts, radii = [start.copy()], [radius]
    p, dd = start.copy(), d.normalized()
    end_r = radius * (0.62 if level == 0 else 0.55)
    for i in range(1, segs + 1):
        t = i / segs
        wob = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.4, 0.6))) * (0.18 + 0.06 * level) * gnarl
        dd = (dd + wob + UP * (0.05 + 0.04 * level) + bias * 0.05).normalized()
        p = p + dd * (length / segs)
        pts.append(p.copy())
        radii.append(radius + (end_r - radius) * t)
    out.append(Branch(pts, radii, level))
    if level >= max_level:
        clumps.append((p.copy(), dd.copy(), 1.0))
        return
    if level >= 1:
        clumps.append((p.copy(), dd.copy(), 0.8))
    kids = 2 if level == 0 else rnd.choice([2, 2, 3])
    if level == 0:
        return   # (the trunk's limbs are made by oak())
    side = dd.orthogonal().normalized()
    base_rot = rnd.uniform(0, math.tau)
    for k in range(kids):
        ax = Quaternion(dd, base_rot + k * math.tau / kids) @ side
        spread = math.radians(rnd.uniform(28, 48))
        nd = (Quaternion(ax, spread) @ dd).normalized()
        nd = (nd + bias * 0.25).normalized()
        grow(rnd, p, nd, length * rnd.uniform(0.58, 0.75), end_r * 0.95, level + 1, bias, out, clumps, max_level, gnarl)
    if level == 1 and rnd.random() < 0.7:
        # A side branch from part way along the limb (fills the crown's lower middle)
        j = len(pts) // 2
        ax = Quaternion(dd, rnd.uniform(0, math.tau)) @ side
        nd = (Quaternion(ax, math.radians(rnd.uniform(40, 60))) @ dd).normalized()
        grow(rnd, pts[j], nd, length * 0.5, radii[j] * 0.7, level + 2 if level + 2 <= max_level else max_level,
             bias, out, clumps, max_level, gnarl)


def oak(seed, edge):
    """Returns (branches, clumps). edge: the crown reaches out along +X."""
    rnd = random.Random(seed)
    branches, clumps = [], []
    bias = Vector((1.0, 0, 0)) if edge else Vector((0, 0, 0))
    h0 = rnd.uniform(3.6, 4.4)
    r0 = rnd.uniform(0.85, 0.98)
    lean = Vector((0.22 if edge else rnd.uniform(-0.08, 0.08), rnd.uniform(-0.08, 0.08), 1.0)).normalized()
    # Trunk: from a little below ground up to the fork
    pts, radii = [], []
    segs = 6
    for i in range(segs + 1):
        t = i / segs
        bend = Vector((math.sin(t * 2.2 + seed) * 0.18, math.cos(t * 1.7 + seed) * 0.12, 0))
        pts.append(lean * (h0 * t) + bend * t + Vector((0, 0, -0.35 * (1 - t))))
        radii.append(r0 * (1.0 - 0.3 * t))
    trunk = Branch(pts, radii, 0)
    trunk.flare = 0.9
    branches.append(trunk)
    top = pts[-1]
    # Main limbs: 4-5, spreading out at 40-65 degrees from upright, long and heavy
    n = rnd.choice([4, 5])
    rot = rnd.uniform(0, math.tau)
    for k in range(n):
        az = rot + k * math.tau / n + rnd.uniform(-0.3, 0.3)
        if edge:
            # Lean the limbs' directions toward +X: more of the crown over the road
            az = math.atan2(math.sin(az), math.cos(az) + 0.9)
        tilt = math.radians(rnd.uniform(40, 62))
        d = Vector((math.cos(az) * math.sin(tilt), math.sin(az) * math.sin(tilt), math.cos(tilt)))
        ln = rnd.uniform(4.6, 5.8) * (1.0 + (0.3 * max(d.x, 0.0) if edge else 0.0))
        start = top - lean * rnd.uniform(0.2, 0.9)
        grow(rnd, start, d, ln, r0 * 0.55, 1, bias, branches, clumps)
    # A leader up the middle, to fill the top of the crown
    grow(rnd, top, (lean + Vector((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), 0))).normalized(),
         rnd.uniform(3.5, 4.5), r0 * 0.45, 2, bias, branches, clumps)
    return {"branches": branches, "clumps": clumps}


# ------------------------------------------------------------------ geometry

def tube(b, verts, faces, uvs, normals):
    """Rings along the branch (parallel-transported frames), a seam column duplicated for the UVs."""
    sides = getattr(b, "sides", None) or {0: 16, 1: 9, 2: 6}.get(b.level, 5)
    urep = max(1, round(2 * math.pi * b.radii[0] / BARK_METRES))
    flare = getattr(b, "flare", 0.0)
    lobes = getattr(b, "flare_lobes", 5)
    d0 = (b.pts[1] - b.pts[0]).normalized()
    nrm = d0.orthogonal().normalized()
    vacc = 0.0
    first = len(verts)
    rings = len(b.pts)
    phase = random.Random(len(verts)).uniform(0, math.tau)
    for i, p in enumerate(b.pts):
        if i > 0:
            vacc += (b.pts[i] - b.pts[i - 1]).length
        d = (b.pts[min(i + 1, rings - 1)] - b.pts[max(i - 1, 0)]).normalized()
        nrm = (nrm - d * nrm.dot(d)).normalized()
        bin_ = d.cross(nrm)
        r = b.radii[i]
        for s in range(sides + 1):
            a = s / sides * math.tau
            radial = nrm * math.cos(a) + bin_ * math.sin(a)
            rr = r
            if flare:
                # Root flare: buttresses swelling out at the base
                t = i / (rings - 1)
                rr = r * (1.0 + flare * (1.0 - t) ** 3 * (0.55 + 0.45 * math.cos(lobes * a + phase)))
            verts.append(p + radial * rr)
            uvs.append((s / sides * urep, vacc / BARK_METRES))
            normals.append(radial)
    for i in range(rings - 1):
        for s in range(sides):
            a = first + i * (sides + 1) + s
            b2 = a + sides + 1
            faces.append(((a, a + 1, b2 + 1, b2), 0))
    # Cap the tip
    tip = len(verts)
    verts.append(b.pts[-1] + (b.pts[-1] - b.pts[-2]).normalized() * b.radii[-1] * 0.6)
    uvs.append((0.5, vacc / BARK_METRES + 0.2))
    normals.append((b.pts[-1] - b.pts[-2]).normalized())
    last = first + (rings - 1) * (sides + 1)
    for s in range(sides):
        faces.append(((last + s, last + s + 1, tip), 0))


def leaf_cards(rnd, clumps, verts, faces, uvs, normals, per=(8, 11), scale=1.0, cells=4):
    """Each clump: a handful of square cards around it, facing mostly outward from the crown."""
    pts = [c[0] for c in clumps]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    centre = (lo + hi) * 0.5 - Vector((0, 0, 0.8))
    radii = Vector((max((hi.x - lo.x) * 0.5, 1.0) + 2.0, max((hi.y - lo.y) * 0.5, 1.0) + 2.0,
                    max((hi.z - lo.z) * 0.5, 1.0) + 1.5))
    for (p, d, k) in clumps:
        out = Vector(((p.x - centre.x) / radii.x, (p.y - centre.y) / radii.y, (p.z - centre.z) / radii.z))
        out = (out + d * 0.3).normalized()
        for _ in range(int(rnd.uniform(per[0], per[1]) * k + 0.5)):
            size = rnd.uniform(3.3, 4.3) * (0.8 + 0.2 * k) * scale
            c = p + Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.6, 0.9))) * 1.1 + out * 0.6
            # Card facing: outward with some scatter (calm, layered crowns), never edge-on to everything
            fn = (out + Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.6, 1))) * 0.55).normalized()
            t1 = fn.orthogonal().normalized()
            t1 = Quaternion(fn, rnd.uniform(0, math.tau)) @ t1
            t2 = fn.cross(t1)
            cell = rnd.randrange(cells)
            u0, v0 = (cell % 2) * 0.5, (cell // 2) * 0.5   # (V grows downward in the atlas image)
            base = len(verts)
            for (su, sv) in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                q = c + t1 * (su * size * 0.5) + t2 * (sv * size * 0.5)
                verts.append(q)
                uvs.append((u0 + (su + 1) * 0.25, 1.0 - (v0 + (1 - sv) * 0.25)))
                g = Vector(((q.x - centre.x) / radii.x ** 2, (q.y - centre.y) / radii.y ** 2,
                            (q.z - centre.z) / radii.z ** 2)).normalized()
                normals.append((g * 0.75 + (q - p).normalized() * 0.15 + UP * 0.25).normalized())
            faces.append(((base, base + 1, base + 2, base + 3), 1))




def spray_cards(sprays, verts, faces, uvs, normals, crossed=True):
    """Pine needle sprays: cards lying along each branch (the atlas cell's stem runs left to right along U),
    three in a fan per branch (or one, far away). Normals point out from the trunk and up."""
    for k, (a, b, width, cell) in enumerate(sprays):
        ax = (b - a).normalized()
        flat = ax.cross(UP)
        flat = flat.normalized() if flat.length > 1e-3 else Vector((1, 0, 0))
        u0, v0 = (cell % 2) * 0.5, (cell // 2) * 0.5
        for tilt in ((0.6, 0.0, -0.6) if crossed else (0.0,)):
            w = Quaternion(ax, tilt) @ flat
            base = len(verts)
            for (su, sv) in ((0, -1), (1, -1), (1, 1), (0, 1)):
                q = a + (b - a) * su + w * (sv * width * 0.5)
                verts.append(q)
                uvs.append((u0 + su * 0.5, 1.0 - (v0 + (1 - sv) * 0.25)))
                radial = Vector((q.x, q.y, 0))
                radial = radial.normalized() if radial.length > 1e-3 else ax
                normals.append((radial * 0.8 + UP * 0.55).normalized())
            faces.append(((base, base + 1, base + 2, base + 3), 1))


def vine_cards(vines, verts, faces, uvs, normals):
    """Hanging vines: narrow vertical cards, one of the three strands in the atlas's cell 3."""
    for (top, length, face, strand) in vines:
        w = UP.cross(face).normalized()
        u0 = 0.5 + strand / 3.0 * 0.5
        base = len(verts)
        for (su, sv) in ((0, 0), (1, 0), (1, 1), (0, 1)):
            q = top + w * ((su - 0.5) * 0.9) - UP * (length * sv)
            verts.append(q)
            uvs.append((u0 + su * 0.5 / 3.0, 0.5 - sv * 0.5 * min(length / 6.0, 1.0)))
            radial = Vector((q.x, q.y, 0))
            radial = radial.normalized() if radial.length > 1e-3 else face
            normals.append((radial + UP * 0.3).normalized())
        faces.append(((base, base + 1, base + 2, base + 3), 1))


# ------------------------------------------------------------------ the other species

def trunk(rnd, height, r0, r_top, segs, bend, lean, flare, lobes=5, sides=None, sink=0.35):
    """A trunk Branch from a little below the ground up to `height`; bend(t) -> sideways offset."""
    pts, radii = [], []
    for i in range(segs + 1):
        t = i / segs
        pts.append(lean * (height * t) + bend(t) + Vector((0, 0, -sink * (1 - t))))
        radii.append(r0 + (r_top - r0) * t)
    b = Branch(pts, radii, 0)
    b.flare = flare
    b.flare_lobes = lobes
    if sides:
        b.sides = sides
    return b


def at_height(b, h):
    """The point on a (roughly upright) branch at height h."""
    for i in range(len(b.pts) - 1):
        p, q = b.pts[i], b.pts[i + 1]
        if p.z <= h <= q.z:
            t = (h - p.z) / max(q.z - p.z, 1e-4)
            return p.lerp(q, t), b.radii[i] + (b.radii[i + 1] - b.radii[i]) * t
    return b.pts[-1].copy(), b.radii[-1]


def pine(seed):
    rnd = random.Random(seed)
    H = rnd.uniform(13.0, 16.0)
    r0 = rnd.uniform(0.42, 0.5)
    ph = rnd.uniform(0, 6.28)
    tr = trunk(rnd, H, r0, 0.04, 9, lambda t: Vector((math.sin(t * 3 + ph) * 0.12, math.cos(t * 2.4 + ph) * 0.1, 0)),
               UP, 0.5)
    branches, sprays, whorls = [tr], [], []
    h = rnd.uniform(1.8, 2.4)
    az = rnd.uniform(0, math.tau)
    while h < H - 0.9:
        t = (h - 1.8) / (H - 1.8)
        L = (0.9 + 4.4 * (1.0 - t) ** 1.05) * rnd.uniform(0.9, 1.1)
        n = rnd.choice([5, 6]) if t < 0.7 else 4
        start, rr = at_height(tr, h)
        for j in range(n):
            a = az + j * math.tau / n + rnd.uniform(-0.25, 0.25)
            droop = math.radians(rnd.uniform(6, 14) + 16 * (1 - t))
            d = Vector((math.cos(a) * math.cos(droop), math.sin(a) * math.cos(droop), -math.sin(droop)))
            pts = []
            for k in range(4):
                sk = k / 3
                pts.append(start + d * (L * sk) + Vector((0, 0, -0.2 * L * sk * sk + 0.12 * L * sk ** 3)))
            b = Branch(pts, [0.05 + 0.025 * L, 0.04, 0.03, 0.015], 3)
            b.sides = 4
            branches.append(b)
            sprays.append((start + d * 0.25, pts[-1] + (pts[-1] - pts[-2]).normalized() * 0.35,
                           0.75 * L + 1.1, rnd.randrange(4)))
        whorls.append((start + Vector((0, 0, -0.25 * L)), L * 1.0, n))
        az += 2.4
        h += rnd.uniform(0.75, 1.0)
    # The leader: two crossed vertical sprays on the tip
    top = tr.pts[-1]
    for k in range(2):
        sprays.append((top + Vector((0, 0, -1.6)), top + Vector((0, 0, 0.7)), 1.1, rnd.randrange(4)))
    return {"branches": branches, "clumps": [], "sprays": sprays, "whorls": whorls}


def dead(seed):
    rnd = random.Random(seed)
    h0 = rnd.uniform(5.0, 7.0)
    r0 = rnd.uniform(0.55, 0.68)
    lean = Vector((rnd.uniform(-0.12, 0.12), rnd.uniform(-0.12, 0.12), 1.0)).normalized()
    tr = trunk(rnd, h0, r0, r0 * 0.6, 7,
               lambda t: Vector((math.sin(t * 3.1 + seed) * 0.35, math.cos(t * 2.3 + seed) * 0.3, 0)) * t, lean, 0.7)
    branches, clumps = [tr], []
    top = tr.pts[-1]
    n = rnd.choice([3, 4])
    rot = rnd.uniform(0, math.tau)
    for k in range(n):
        az = rot + k * math.tau / n + rnd.uniform(-0.4, 0.4)
        tilt = math.radians(rnd.uniform(25, 50))
        d = Vector((math.cos(az) * math.sin(tilt), math.sin(az) * math.sin(tilt), math.cos(tilt)))
        grow(rnd, top - lean * rnd.uniform(0.3, 1.8), d, rnd.uniform(4.0, 5.5), r0 * 0.5, 1, Vector(), branches,
             clumps, gnarl=1.8)
    grow(rnd, top, lean, rnd.uniform(3.0, 4.0), r0 * 0.45, 2, Vector(), branches, clumps, gnarl=1.8)
    # Broken limbs: some twigs snapped off short
    for b in branches:
        if b.level >= 2 and rnd.random() < 0.35 and len(b.pts) > 2:
            b.pts, b.radii = b.pts[:2], b.radii[:2]
    return {"branches": branches, "clumps": []}


def jungle(seed):
    rnd = random.Random(seed)
    h0 = rnd.uniform(8.5, 10.5)
    r0 = rnd.uniform(0.95, 1.1)
    lean = Vector((rnd.uniform(-0.1, 0.1), rnd.uniform(-0.1, 0.1), 1.0)).normalized()
    tr = trunk(rnd, h0, r0, r0 * 0.55, 8,
               lambda t: Vector((math.sin(t * 4.0 + seed) * 0.6, math.cos(t * 3.3 + seed) * 0.5, 0)) * t, lean,
               1.7, lobes=6, sides=14, sink=0.5)
    branches, clumps = [tr], []
    top = tr.pts[-1]
    n = rnd.choice([5, 6])
    rot = rnd.uniform(0, math.tau)
    for k in range(n):
        az = rot + k * math.tau / n + rnd.uniform(-0.3, 0.3)
        tilt = math.radians(rnd.uniform(62, 80))
        d = Vector((math.cos(az) * math.sin(tilt), math.sin(az) * math.sin(tilt), math.cos(tilt)))
        grow(rnd, top - lean * rnd.uniform(0.0, 1.5), d, rnd.uniform(6.5, 8.5), r0 * 0.5, 1, Vector(), branches, clumps)
    grow(rnd, top, lean, rnd.uniform(3.0, 4.0), r0 * 0.4, 2, Vector(), branches, clumps)
    vines = []
    for b in branches:
        if b.level in (1, 2):
            for _ in range(rnd.choice([1, 1, 2])):
                p = b.pts[rnd.randrange(1, len(b.pts))]
                length = min(rnd.uniform(3.0, 7.0), p.z - 3.0)
                if length > 1.5:
                    a = rnd.uniform(0, math.tau)
                    vines.append((p - Vector((0, 0, 0.1)), length, Vector((math.cos(a), math.sin(a), 0)), rnd.randrange(3)))
    return {"branches": branches, "clumps": clumps, "vines": vines}


def birch(seed, twin):
    rnd = random.Random(seed)
    branches, clumps = [], []
    stems = [(rnd.uniform(11.0, 13.0), Vector((rnd.uniform(-0.06, 0.06), rnd.uniform(-0.06, 0.06), 1.0)).normalized())]
    if twin:
        a = rnd.uniform(0, math.tau)
        stems.append((stems[0][0] * 0.8, Vector((math.cos(a) * 0.22, math.sin(a) * 0.22, 1.0)).normalized()))
        stems[0] = (stems[0][0], (stems[0][1] - Vector((math.cos(a) * 0.1, math.sin(a) * 0.1, 0))).normalized())
    for H, lean in stems:
        ph = rnd.uniform(0, 6.28)
        tr = trunk(rnd, H, 0.3, 0.04, 8, lambda t: Vector((math.sin(t * 3.4 + ph) * 0.25, math.cos(t * 2.6 + ph) * 0.2, 0)),
                   lean, 0.35, sides=10)
        branches.append(tr)
        h = 3.2
        az = rnd.uniform(0, math.tau)
        while h < tr.pts[-1].z - 0.5:
            t = (h - 3.2) / max(tr.pts[-1].z - 3.2, 1.0)
            L = 1.3 + 2.6 * math.sin(math.pi * (0.2 + 0.8 * t))
            tilt = math.radians(rnd.uniform(30, 50))
            d = Vector((math.cos(az) * math.sin(tilt), math.sin(az) * math.sin(tilt), math.cos(tilt)))
            p, rr = at_height(tr, h)
            grow(rnd, p, d, L, 0.09, 2, Vector(), branches, clumps)
            az += 2.4
            h += rnd.uniform(0.6, 0.9)
        clumps.append((tr.pts[-1].copy(), lean.copy(), 1.0))
    return {"branches": branches, "clumps": clumps}


# Per species: skeleton, leaf cards (per clump, size), shadow disc size, which branch levels the far copy keeps
SPECIES = {
    "oak": {"per": (5, 7), "scale": 1.0, "cells": 4, "disc": 4.2, "far_level": 1},
    "pine": {"disc": 0.0, "far_level": 0},
    "dead": {"far_level": 2},
    "jungle": {"per": (5, 7), "scale": 1.2, "cells": 3, "disc": 4.8, "far_level": 1},
    "birch": {"per": (3, 5), "scale": 0.85, "cells": 4, "disc": 2.8, "far_level": 1},
}

TREES = [("oak_1", "oak", lambda: oak(11, False)), ("oak_2", "oak", lambda: oak(23, False)),
         ("oak_3", "oak", lambda: oak(37, True)), ("oak_4", "oak", lambda: oak(41, True)),
         ("pine_1", "pine", lambda: pine(51)), ("pine_2", "pine", lambda: pine(52)), ("pine_3", "pine", lambda: pine(53)),
         ("dead_1", "dead", lambda: dead(61)), ("dead_2", "dead", lambda: dead(62)), ("dead_3", "dead", lambda: dead(63)),
         ("jungle_1", "jungle", lambda: jungle(71)), ("jungle_2", "jungle", lambda: jungle(72)),
         ("birch_1", "birch", lambda: birch(81, False)), ("birch_2", "birch", lambda: birch(82, True))]

SEEDS = {"oak_1": 11, "oak_2": 23, "oak_3": 37, "oak_4": 41}   # (the oaks' card seeds, as first released)


# ------------------------------------------------------------------ meshes

_mats = {}


def material(name):
    """<species>_bark (albedo + normal map) or <species>_leaves (alpha cutout)."""
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    if name.endswith("_bark"):
        tex.image = bpy.data.images.load(os.path.join(TEXDIR, name + "_alb.png"))
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        nimg = bpy.data.images.load(os.path.join(TEXDIR, name + "_nrm.png"))
        nimg.colorspace_settings.name = "Non-Color"
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = nimg
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        bsdf.inputs["Roughness"].default_value = 0.95
    else:
        tex.image = bpy.data.images.load(os.path.join(TEXDIR, name + ".png"))
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        bsdf.inputs["Roughness"].default_value = 0.85
        if hasattr(m, "surface_render_method"):
            m.surface_render_method = "DITHERED"
        else:
            m.blend_method = "CLIP"
    _mats[name] = m
    return m


def mesh_object(name, species, verts, faces, uvs, normals):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [f for f, _ in faces])
    me.materials.append(material(species + "_bark"))
    if any(mi == 1 for _, mi in faces):
        me.materials.append(material(species + "_leaves"))
    me.polygons.foreach_set("material_index", [mi for _, mi in faces])
    me.polygons.foreach_set("use_smooth", [True] * len(faces))
    uv = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        for li in poly.loop_indices:
            uv.data[li].uv = uvs[me.loops[li].vertex_index]
    me.normals_split_custom_set_from_vertices([tuple(n) for n in normals])
    me.update()
    obj = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(obj)
    print("%s: %d tris" % (name, sum(len(f) - 2 for f, _ in faces)))
    return obj


def build(name, species, make, mode="full"):
    """mode: "full" (the tree), "far" (main limbs, a few big cards) or "shadow" (limbs and opaque discs)."""
    sp = SPECIES[species]
    t = make()
    seed = SEEDS.get(name, sum(map(ord, name)))
    rnd = random.Random(seed * 7 + 1)
    verts, faces, uvs, normals = [], [], [], []
    keep = 99 if mode == "full" else sp["far_level"]
    for b in t["branches"]:
        if b.level <= keep:
            tube(b, verts, faces, uvs, normals)
    if mode == "shadow":
        shadow_discs(t, sp, random.Random(seed * 13 + 5), verts, faces, uvs, normals)
    else:
        if t["clumps"] and "per" in sp:
            if mode == "far":
                leaf_cards(rnd, t["clumps"], verts, faces, uvs, normals, per=(2, 3), scale=sp["scale"] * 1.6,
                           cells=sp["cells"])
            else:
                leaf_cards(rnd, t["clumps"], verts, faces, uvs, normals, per=sp["per"], scale=sp["scale"],
                           cells=sp["cells"])
        if t.get("sprays"):
            spray_cards(t["sprays"], verts, faces, uvs, normals, crossed=mode == "full")
        if t.get("vines") and mode == "full":
            vine_cards(t["vines"], verts, faces, uvs, normals)
    return mesh_object(name + ("" if mode == "full" else "_" + mode), species, verts, faces, uvs, normals)


def disc(c, fn, radius, lobes, ph, rnd, verts, faces, uvs, normals, n=22):
    """A flat, opaque, scalloped disc (shadow casters need no alpha test)."""
    t1 = Quaternion(fn, rnd.uniform(0, math.tau)) @ fn.orthogonal().normalized()
    t2 = fn.cross(t1)
    base = len(verts)
    verts.append(c)
    uvs.append((0, 0))
    normals.append(fn)
    for i in range(n):
        a = i / n * math.tau
        r = radius * (1.0 + 0.16 * math.sin(lobes * a + ph) + 0.07 * math.sin(11 * a + 2 * ph) + rnd.uniform(-0.06, 0.06))
        verts.append(c + (t1 * math.cos(a) + t2 * math.sin(a)) * r)
        uvs.append((0, 0))
        normals.append(fn)
    for i in range(n):
        faces.append(((base, base + 1 + i, base + 1 + (i + 1) % n), 0))


def shadow_discs(t, sp, rnd, verts, faces, uvs, normals):
    """One near-horizontal disc per leaf clump (oak, jungle, birch) or per whorl of branches (pine)."""
    clumps = t["clumps"]
    if clumps and sp.get("disc"):
        pts = [c[0] for c in clumps]
        centre = sum(pts, Vector()) / len(pts)
        for (p, d, k) in clumps:
            out = (p - centre)
            out.z *= 0.5
            out = (out.normalized() + d * 0.3).normalized()
            size = sp["disc"] * (0.8 + 0.2 * k) * rnd.uniform(0.9, 1.1)
            fn = (UP + Vector((rnd.uniform(-0.35, 0.35), rnd.uniform(-0.35, 0.35), 0))).normalized()
            disc(p + out * 0.6, fn, size * 0.42, 5, rnd.uniform(0, math.tau), rnd, verts, faces, uvs, normals)
    for (c, radius, n) in t.get("whorls", []):
        disc(c, UP, radius * 0.85, n, rnd.uniform(0, math.tau), rnd, verts, faces, uvs, normals, n=max(4 * n, 16))


def export(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, obj.name + ".glb"), use_selection=True,
                              export_format="GLB", export_yup=True, export_apply=True,
                              export_image_format="NONE")   # (textures: assets/env/*/tex, set up by the game)


def preview(objs):
    """The trees in a row next to a 1.8 m stand-in hero."""
    x = 0.0
    for o in objs:
        w = max(o.dimensions.x, 6.0)
        o.location = (x + w * 0.5, 0, 0)
        x += w + 1.0
    hero = bpy.data.objects.new("hero", bpy.data.meshes.new("hero"))
    bpy.context.collection.objects.link(hero)
    hero.data.from_pydata([(x, y, z) for z in (0, 1.8) for y in (-0.15, 0.15) for x in (-0.25, 0.25)], [],
                          [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    hero.location = (-2, -3, 0)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    bpy.context.collection.objects.link(cam)
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = x + 6
    cam.location = (x * 0.5 - 2, -150, 11)
    cam.rotation_euler = (math.radians(90), 0, 0)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 4.0
    sun.rotation_euler = (math.radians(45), math.radians(-25), math.radians(35))
    bpy.context.collection.objects.link(sun)
    sc = bpy.context.scene
    sc.camera = cam
    engines = [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items]
    sc.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in engines else "BLENDER_EEVEE"
    sc.render.resolution_x = 2400
    sc.render.resolution_y = int(2400 * 26 / (x + 6))
    sc.render.filepath = os.path.join(P.ROOT, "art", "out", "trees_preview.png")
    bpy.ops.render.render(write_still=True)


def main():
    OAK_TEX.build()
    TREE_TEX.build()
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    only = [a for a in sys.argv[sys.argv.index("--") + 1:]] if "--" in sys.argv else []
    shown = []
    for name, species, make in TREES:
        if only and species not in only:
            continue
        o = build(name, species, make)
        export(o)
        shown.append(o)
        for mode in ("shadow", "far"):
            x = build(name, species, make, mode)
            export(x)
            bpy.data.objects.remove(x)
    preview(shown)


if __name__ == "__main__":   # (art/models/fantasy_trees.py imports the helpers)
    main()
