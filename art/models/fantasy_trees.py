"""Fantasy trees: original, stylised, oversized (WoW-like in spirit, not copies of anything): twisting
trunks with grooves that spiral up them, flared bases on snaking surface roots, and crowns with
character. Five species, two variants each, every one with a _shadow caster and a _far stand-in:

  willow_1, _2   S-curved trunk, an umbrella crown with long hanging leaf curtains (12-14 m)
  elder_1, _2    ancient giant: massive flared trunk, big surface roots, a heavy cloud crown (14-17 m)
  parasol_1, _2  tall leaning trunk carrying flat, layered feathery pads (13-16 m)
  savanna_1, _2  short trunk forking low into wide, smooth limbs with spiky tufts (8-10 m, 13 m wide)
  crook_1, _2    a trunk that bends far over and rises again, a dome crown at its end (9-10 m)

Colour comes from the biome palette, not from the model: material slots are named after the tone
textures (art/tex/fantasy_trees.py): "<atlas>_rleaf" (willow, elder, parasol, savanna) and
"<bark>_rbark" (twisted, smooth). The game colours them with the biome's "foliage" and "bark" ramps
(scripts/procgen/settlement_ground.gd, shaders/leaves_ramp.gdshader, shaders/palette_ramp.gdshader).

Run:  blender -b --python-exit-code 1 -P art/models/fantasy_trees.py [-- willow elder ...]
Writes assets/env/trees/<name>.glb, <name>_shadow.glb, <name>_far.glb (origin at the trunk base, metres).
"""
import math
import os
import random
import sys

import bpy
from mathutils import Quaternion, Vector

import importlib.util

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "tex"))
import fantasy_trees as TEX  # noqa: E402  (art/tex/fantasy_trees.py)

# The shared tree helpers (Branch, grow, leaf_cards, disc, export) from art/models/trees.py, loaded by
# path: art/tex has a trees.py too
_spec = importlib.util.spec_from_file_location("tree_models", os.path.join(HERE, "trees.py"))
T = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(T)

UP = Vector((0, 0, 1))
BARK_METRES = 3.0


# ------------------------------------------------------------------ parts

def trunk(pts_fn, segs, r0, r1, flare, lobes, twist, groove=0.1):
    """A trunk Branch along pts_fn(t) (t 0..1, starting a little under the ground), tapering r0 → r1.
    twist: turns of the bark grooves from base to top (the lobes spiral up the trunk)."""
    pts, radii = [], []
    for i in range(segs + 1):
        t = i / segs
        pts.append(pts_fn(t))
        radii.append(r0 + (r1 - r0) * t ** 0.8)
    b = T.Branch(pts, radii, 0)
    b.flare, b.flare_lobes, b.twist, b.groove = flare, lobes, twist, groove
    b.sides = 16
    return b


def tube(b, verts, faces, uvs, normals):
    """Like trees.tube, plus grooves that spiral up a twisting trunk (and its bark UVs turning with them)."""
    sides = getattr(b, "sides", None) or {0: 16, 1: 9, 2: 6}.get(b.level, 5)
    urep = max(1, round(2 * math.pi * b.radii[0] / BARK_METRES))
    flare = getattr(b, "flare", 0.0)
    lobes = getattr(b, "flare_lobes", 5)
    twist = getattr(b, "twist", 0.0)
    groove = getattr(b, "groove", 0.0)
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
        t = i / (rings - 1)
        spin = twist * t * math.tau
        for s in range(sides + 1):
            a = s / sides * math.tau
            radial = nrm * math.cos(a) + bin_ * math.sin(a)
            lob = math.cos(lobes * a + phase + spin)
            rr = r * (1.0 + groove * lob)
            if flare:
                rr *= 1.0 + flare * (1.0 - t) ** 3 * (0.55 + 0.45 * lob)
            verts.append(p + radial * rr)
            uvs.append((s / sides * urep + twist * t * urep * 0.5, vacc / BARK_METRES))
            normals.append(radial)
    for i in range(rings - 1):
        for s in range(sides):
            a = first + i * (sides + 1) + s
            b2 = a + sides + 1
            faces.append(((a, a + 1, b2 + 1, b2), 0))
    tip = len(verts)
    verts.append(b.pts[-1] + (b.pts[-1] - b.pts[-2]).normalized() * b.radii[-1] * 0.6)
    uvs.append((0.5, vacc / BARK_METRES + 0.2))
    normals.append((b.pts[-1] - b.pts[-2]).normalized())
    last = first + (rings - 1) * (sides + 1)
    for s in range(sides):
        faces.append(((last + s, last + s + 1, tip), 0))


def roots(rnd, base_r, n, reach, out, side_bias=None):
    """Snaking surface roots: from the trunk's flare, arching a little above the ground, then sinking."""
    rot = rnd.uniform(0, math.tau)
    for k in range(n):
        a = rot + k * math.tau / n + rnd.uniform(-0.35, 0.35)
        if side_bias is not None:
            a = math.atan2(math.sin(a) + side_bias.y, math.cos(a) + side_bias.x)
        d = Vector((math.cos(a), math.sin(a), 0))
        L = reach * rnd.uniform(0.6, 1.1)
        segs = 7
        pts, radii = [], []
        wob = rnd.uniform(0, 6.28)
        r0 = base_r * rnd.uniform(0.32, 0.45)
        for i in range(segs + 1):
            t = i / segs
            side = d.cross(UP) * math.sin(t * 5.0 + wob) * 0.35 * t
            h = 0.75 * (1 - t) ** 2 + 0.25 * math.sin(t * math.pi) - 0.35 * t ** 3
            pts.append(d * (base_r * 0.6 + L * t) + side + UP * h)
            radii.append(r0 * (1.0 - 0.85 * t) + 0.04)
        b = T.Branch(pts, radii, 2)
        b.sides = 7
        out.append(b)


def curtain_cards(hangs, verts, faces, uvs, normals, crossed=True):
    """Hanging willow curtains: pairs of crossed vertical cards (atlas cells 2-3, the stems at the top)."""
    for (top, length, width, cell) in hangs:
        u0, v0 = (cell % 2) * 0.5, 0.5
        face = Vector((top.x, top.y, 0))
        face = face.normalized() if face.length > 1e-3 else Vector((1, 0, 0))
        for turn in ((0.0, math.pi / 2) if crossed else (0.0,)):
            w = Quaternion(UP, turn) @ face.cross(UP).normalized()
            base = len(verts)
            for (su, sv) in ((0, 0), (1, 0), (1, 1), (0, 1)):
                q = top + w * ((su - 0.5) * width) - UP * (length * sv)
                verts.append(q)
                uvs.append((u0 + su * 0.5, 1.0 - (v0 + sv * 0.5)))
                normals.append((face * 0.6 + UP * (0.75 - 0.35 * sv)).normalized())   # (lit like the crown)
            faces.append(((base, base + 1, base + 2, base + 3), 1))


def pad_cards(rnd, pads, verts, faces, uvs, normals, full=True):
    """Flat foliage pads: 2-3 stacked, near-flat cards from above (cells 0-1) and a drooping fringe
    round the rim (cells 2-3)."""
    for (c, R) in pads:
        for k in range(3 if full else 1):
            fn = (UP + Vector((rnd.uniform(-0.15, 0.15), rnd.uniform(-0.15, 0.15), 0))).normalized()
            t1 = Quaternion(fn, rnd.uniform(0, math.tau)) @ fn.orthogonal().normalized()
            t2 = fn.cross(t1)
            cell = rnd.randrange(2)
            u0 = cell * 0.5
            size = R * (1.15 - 0.22 * k)
            cc = c + UP * (0.18 * k)
            base = len(verts)
            for (su, sv) in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                verts.append(cc + t1 * su * size + t2 * sv * size)
                uvs.append((u0 + (su + 1) * 0.25, 1.0 - (sv + 1) * 0.25))
                normals.append((UP + (t1 * su + t2 * sv) * 0.35).normalized())
            faces.append(((base, base + 1, base + 2, base + 3), 1))
        if not full:
            continue
        n = max(5, int(R * 2.2))
        for i in range(n):
            a = i / n * math.tau + rnd.uniform(-0.2, 0.2)
            out = Vector((math.cos(a), math.sin(a), 0))
            tang = out.cross(UP)
            top = c + out * R * 0.82 + UP * 0.3
            w = R * 1.0
            h = R * 0.75
            u0 = 0.5 * rnd.randrange(2)
            base = len(verts)
            for (su, sv) in ((0, 0), (1, 0), (1, 1), (0, 1)):
                verts.append(top + tang * ((su - 0.5) * w) + out * (0.35 * h * sv) - UP * (h * sv))
                uvs.append((u0 + su * 0.5, 1.0 - (0.5 + sv * 0.5)))
                normals.append((out * 0.7 + UP * (0.6 - 0.5 * sv)).normalized())
            faces.append(((base, base + 1, base + 2, base + 3), 1))


def limbs(rnd, top, n, tilt, length, r, out, clumps, max_level=2, gnarl=1.0, rot=None, back=0.0):
    rot = rnd.uniform(0, math.tau) if rot is None else rot
    for k in range(n):
        az = rot + k * math.tau / n + rnd.uniform(-0.3, 0.3)
        tl = math.radians(rnd.uniform(*tilt))
        d = Vector((math.cos(az) * math.sin(tl), math.sin(az) * math.sin(tl), math.cos(tl)))
        T.grow(rnd, top - UP * rnd.uniform(0, back), d, rnd.uniform(*length), r, 1, Vector(), out, clumps,
               max_level=max_level, gnarl=gnarl)


# ------------------------------------------------------------------ species

def willow(seed):
    rnd = random.Random(seed)
    H = rnd.uniform(6.5, 7.8)
    ph = rnd.uniform(0, 6.28)
    tr = trunk(lambda t: Vector((math.sin(t * 3.4 + ph) * 0.9 * t, math.cos(t * 2.6 + ph) * 0.5 * t, H * t - 0.4 * (1 - t))),
               9, 1.0, 0.5, 0.8, 4, rnd.uniform(0.4, 0.7), 0.1)
    branches, clumps, rts = [tr], [], []
    roots(rnd, 1.0, 5, 2.8, rts)
    limbs(rnd, tr.pts[-1], rnd.choice([5, 6]), (58, 78), (4.5, 6.0), 0.48, branches, clumps, max_level=2, gnarl=0.8)
    # Curtains: hanging from round the crown and under it, longest on the outside
    hangs = []
    pts = [c[0] for c in clumps]
    centre = sum(pts, Vector()) / len(pts)
    for (p, d, k) in clumps:
        for _ in range(4):
            off = Vector((rnd.uniform(-1.6, 1.6), rnd.uniform(-1.6, 1.6), 0))
            q = p + off + UP * rnd.uniform(0.3, 0.9)        # (from inside the crown: no hard top edge)
            outward = Vector((q.x - centre.x, q.y - centre.y, 0)).length
            L = min(rnd.uniform(3.5, 5.0) + outward * 0.35, q.z - 1.0)
            if L > 1.5:
                hangs.append((q, L, rnd.uniform(1.5, 2.1), rnd.randrange(2)))
    return {"branches": branches + rts, "clumps": clumps, "hangs": hangs, "leaf": "willow", "bark": "twisted"}


def elder(seed):
    rnd = random.Random(seed)
    H = rnd.uniform(4.8, 5.8)
    ph = rnd.uniform(0, 6.28)
    tr = trunk(lambda t: Vector((math.sin(t * 2.2 + ph) * 0.45 * t, math.cos(t * 1.8 + ph) * 0.35 * t, H * t - 0.5 * (1 - t))),
               8, 1.65, 1.05, 1.3, 7, rnd.uniform(0.5, 0.9), 0.12)
    branches, clumps, rts = [tr], [], []
    roots(rnd, 1.65, rnd.choice([8, 9]), 5.2, rts)
    limbs(rnd, tr.pts[-1], rnd.choice([4, 5]), (38, 60), (5.2, 7.0), 0.85, branches, clumps, max_level=3, gnarl=1.2,
          back=1.2)
    T.grow(rnd, tr.pts[-1], (UP + Vector((rnd.uniform(-0.2, 0.2), rnd.uniform(-0.2, 0.2), 0))).normalized(),
           rnd.uniform(3.5, 4.5), 0.7, 2, Vector(), branches, clumps)
    return {"branches": branches + rts, "clumps": clumps, "leaf": "elder", "bark": "twisted"}


def parasol(seed):
    rnd = random.Random(seed)
    H = rnd.uniform(10.5, 12.5)
    ph = rnd.uniform(0, 6.28)
    lean = Vector((rnd.uniform(0.18, 0.3), rnd.uniform(-0.1, 0.1), 1.0)).normalized()
    tr = trunk(lambda t: lean * (H * t) + Vector((math.sin(t * 3.0 + ph) * 0.7, math.cos(t * 2.2 + ph) * 0.4, 0)) * t
               - UP * 0.4 * (1 - t), 10, 0.8, 0.22, 1.0, 5, rnd.uniform(0.6, 1.0), 0.09)
    branches, rts, pads = [tr], [], []
    roots(rnd, 0.8, 6, 3.6, rts)
    az = rnd.uniform(0, math.tau)
    tiers = rnd.choice([4, 5])
    for k in range(tiers):
        t = 0.52 + 0.42 * k / (tiers - 1)
        p, r = T.at_height(tr, tr.pts[0].z + (tr.pts[-1].z - tr.pts[0].z) * t)
        L = (5.2 - 3.2 * k / (tiers - 1)) * rnd.uniform(0.85, 1.1)
        tl = math.radians(rnd.uniform(68, 82))
        d = Vector((math.cos(az) * math.sin(tl), math.sin(az) * math.sin(tl), math.cos(tl)))
        pts, radii = [p], [max(r * 0.55, 0.12)]
        for s in range(1, 5):
            q = p + d * (L * s / 4) + UP * (0.35 * math.sin(s / 4 * math.pi))
            pts.append(q)
            radii.append(max(r * 0.55, 0.12) * (1 - 0.6 * s / 4))
        branches.append(T.Branch(pts, radii, 1))
        pads.append((pts[-1] + UP * 0.25, rnd.uniform(2.3, 3.1) * (1.1 - 0.25 * k / (tiers - 1))))
        az += rnd.uniform(1.9, 2.6)
    pads.append((tr.pts[-1] + UP * 0.3, rnd.uniform(3.2, 3.8)))
    return {"branches": branches + rts, "clumps": [], "pads": pads, "leaf": "parasol", "bark": "smooth"}


def savanna(seed):
    rnd = random.Random(seed)
    H = rnd.uniform(1.6, 2.3)
    tr = trunk(lambda t: Vector((0.15 * t, 0.05 * t, H * t - 0.3 * (1 - t))), 4, 0.48, 0.36, 0.6, 5, 0.25, 0.06)
    branches, clumps, rts = [tr], [], []
    roots(rnd, 0.48, 4, 1.8, rts)
    limbs(rnd, tr.pts[-1], rnd.choice([3, 4]), (38, 58), (4.0, 5.5), 0.3, branches, clumps, max_level=3, gnarl=0.7)
    return {"branches": branches + rts, "clumps": clumps, "leaf": "savanna", "bark": "smooth", "tuft": True}


def crook(seed):
    rnd = random.Random(seed)
    s = rnd.uniform(0.9, 1.1)
    P0, P1, P2, P3 = Vector((0, 0, -0.4)), Vector((0.4, 0, 2.6)) * s, Vector((3.6, 0.3, 3.2)) * s, Vector((4.8, 0.2, 6.0)) * s
    bez = lambda t: P0 * (1 - t) ** 3 + P1 * 3 * (1 - t) ** 2 * t + P2 * 3 * (1 - t) * t * t + P3 * t ** 3
    tr = trunk(bez, 10, 0.72, 0.36, 0.8, 5, rnd.uniform(0.5, 0.8), 0.1)
    branches, clumps, rts = [tr], [], []
    roots(rnd, 0.72, 5, 2.6, rts, side_bias=Vector((-0.8, 0, 0)))
    limbs(rnd, tr.pts[-1], 4, (40, 62), (3.2, 4.2), 0.32, branches, clumps, max_level=2, gnarl=1.0)
    return {"branches": branches + rts, "clumps": clumps, "leaf": "elder", "bark": "twisted"}


SPECIES = {   # leaf cards per clump, card scale, shadow disc size, branch levels the far copy keeps
    "willow": {"per": (4, 6), "scale": 1.05, "disc": 3.6, "far_level": 1},
    "elder": {"per": (6, 8), "scale": 1.2, "disc": 4.6, "far_level": 1},
    "parasol": {"disc": 0.0, "far_level": 1},
    "savanna": {"per": (5, 7), "scale": 0.95, "disc": 3.0, "far_level": 1},
    "crook": {"per": (5, 7), "scale": 1.0, "disc": 3.8, "far_level": 1},
}
TREES = [("willow_1", willow, 101), ("willow_2", willow, 102), ("elder_1", elder, 111), ("elder_2", elder, 112),
         ("parasol_1", parasol, 121), ("parasol_2", parasol, 122), ("savanna_1", savanna, 131),
         ("savanna_2", savanna, 132), ("crook_1", crook, 141), ("crook_2", crook, 142)]


# ------------------------------------------------------------------ meshes

def mat(name):
    m = bpy.data.materials.get(name)
    return m if m is not None else bpy.data.materials.new(name)


def mesh_object(name, t, verts, faces, uvs, normals):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], [f for f, _ in faces])
    me.materials.append(mat(t["bark"] + "_rbark"))
    if any(mi == 1 for _, mi in faces):
        me.materials.append(mat(t["leaf"] + "_rleaf"))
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


def build(name, make, seed, mode="full"):
    species = name.rsplit("_", 1)[0]
    sp = SPECIES[species]
    t = make(seed)
    rnd = random.Random(seed * 7 + 1)
    verts, faces, uvs, normals = [], [], [], []
    keep = 99 if mode == "full" else sp["far_level"]
    for b in t["branches"]:
        if b.level <= keep or (mode == "far" and b.level == 2 and getattr(b, "sides", 0) == 7):   # (roots stay)
            tube(b, verts, faces, uvs, normals)
    if mode == "shadow":
        T.shadow_discs(t, sp, random.Random(seed * 13 + 5), verts, faces, uvs, normals)
        for (c, R) in t.get("pads", []):
            T.disc(c, UP, R * 1.05, 7, rnd.uniform(0, 6.28), rnd, verts, faces, uvs, normals)
        for (top, L, w, _) in t.get("hangs", [])[::3]:
            T.disc(top - UP * L * 0.5, Vector((top.x, top.y, 0)).normalized() if top.length > 0.1 else UP,
                   w * 0.6, 5, 0.0, rnd, verts, faces, uvs, normals, n=10)
    else:
        far = mode == "far"
        if t["clumps"] and "per" in sp:
            T.leaf_cards(rnd, t["clumps"], verts, faces, uvs, normals,
                         per=(2, 3) if far else sp["per"], scale=sp["scale"] * (1.6 if far else 1.0), cells=4)
        if t.get("hangs"):
            curtain_cards(t["hangs"][::2] if far else t["hangs"], verts, faces, uvs, normals, crossed=not far)
        if t.get("pads"):
            pad_cards(rnd, t["pads"], verts, faces, uvs, normals, full=not far)
    return mesh_object(name + ("" if mode == "full" else "_" + mode), t, verts, faces, uvs, normals)


def main():
    TEX.build()
    os.makedirs(T.OUT, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for name, make, seed in TREES:
        if only and name.rsplit("_", 1)[0] not in only:
            continue
        for mode in ("full", "shadow", "far"):
            o = build(name, make, seed, mode)
            T.export(o)
            bpy.data.objects.remove(o)


if __name__ == "__main__":
    main()
