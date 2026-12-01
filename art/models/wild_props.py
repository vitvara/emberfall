"""The wild and the roads between the villages (docs/BIOME_ART.md): biome props scattered over the island, and the
roadside pieces (waystones, fingerposts, fences, carts, shrines) placed along the roads.

Run:  blender -b --python-exit-code 1 -P art/models/wild_props.py [-- name ...]   (names: only those)
Writes assets/env/wild/<piece>.glb (the wild) and assets/env/way/<piece>.glb (the roads).

Same conventions as village_decor.py (whose helpers this uses): metres, the hero is 1.8 m, Z up, origin on the
ground at the piece's foot, front toward -Y (Godot +Z), material slots named after BuildingGen.MATERIALS so the
game puts a palette material in each. Wild pieces use the biome ramps ("rock", "bark", "moss", "leaf", "bloom",
"fruit"), so one boulder is grey-green in the hills and violet-grey in Glimmerwood. Roadside pieces use the
nearest village's ramps (timber, stone, cloth...) and their shrine is that village's own design.
Chunky, few parts, never a plain ball; vertex colour 0.5 = neutral tone (lower = darker tone of the ramp).
"""
import math
import os
import random
import sys

import bmesh
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import village_decor as vd  # noqa: E402
from village_decor import box, cyl, from_bm, gem, join, lathe, leaf, lump, tube, wheel, xf  # noqa: E402

WILD = os.path.join(vd.ROOT, "assets", "env", "wild")
WAY = os.path.join(vd.ROOT, "assets", "env", "way")
vd.TILE.update({"rock": 2.2, "bark": 1.4, "moss": 0.8})
R = random.Random(11)


# ------------------------------------------------------------------ helpers

def rock(r, at, scale=(1, 1, 1), seed=0, sub=1, cut=0.35, shade=0.5, material="rock"):
    """A faceted boulder: a coarse icosphere pushed about by a few random planes (big flat facets, no blob),
    its bottom cut flat `cut` of the way up (sunk in the ground)."""
    rr = random.Random(seed)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    planes = [(Vector((rr.uniform(-1, 1), rr.uniform(-1, 1), rr.uniform(-0.3, 1))).normalized(), rr.uniform(0.72, 0.9))
              for _ in range(7)]
    for v in bm.verts:
        c = v.co.copy()
        for n, d in planes:   # flatten against each plane it pokes through (facets)
            k = c.dot(n) - d * r
            if k > 0:
                c -= n * k
        c *= 1.0 + rr.uniform(-0.05, 0.05)
        v.co = c
    zmin = min(v.co.z for v in bm.verts)
    zmax = max(v.co.z for v in bm.verts)
    zc = zmin + (zmax - zmin) * cut
    for v in bm.verts:
        v.co.z = max(v.co.z, zc) - zc
    bm.transform(xf(at, (0, 0, rr.uniform(0, 6.28)), scale))
    return from_bm(bm, material, shade, False)


def moss_cap(r, at, scale, seed, shade=0.5):
    """A thin, soft cushion of moss on a rock's shoulder (only a patch: the rock still reads as rock)."""
    return lump("moss", r * 0.72, at, (scale[0], scale[1], scale[2] * 0.8), shade=shade, seed=seed, sub=2, rough=0.22)


def frond(material, length, at, yaw, lift=0.9, shade=0.5, width=0.24):
    """A fern frond: a tapered blade arching out and down, its leaflets as a zig-zag edge."""
    bm = bmesh.new()
    segs = 8
    left, right, mid = [], [], []
    for i in range(segs + 1):
        t = i / segs
        y = t * length
        z = math.sin(t * math.pi * 0.7) * length * 0.75 * lift - t * t * length * 0.18
        w = width * math.sin(math.pi * min(t * 1.05, 1.0)) * (1.15 if i % 2 else 0.8) + 0.01
        left.append(bm.verts.new((-w, y, z + w * 0.15)))
        right.append(bm.verts.new((w, y, z + w * 0.15)))
        mid.append(bm.verts.new((0, y, z + w * 0.35)))
    for i in range(segs):
        bm.faces.new((left[i], mid[i], mid[i + 1], left[i + 1]))
        bm.faces.new((mid[i], right[i], right[i + 1], mid[i + 1]))
    bm.transform(xf(at, (0, 0, yaw)))
    return from_bm(bm, material, shade, True)


def leaf_ball(at, r, seed, shade=0.5, scale=(1, 1, 0.8)):
    """A bush lobe: a lumpy mound of leaves (never a clean ball: dented, squashed)."""
    return lump("leaf", r, at, scale, shade=shade, seed=seed, sub=2, rough=0.24)


def mushroom(at, h, r, cap="fruit", stalk="rock", shade=0.5, tilt=(0, 0), spots=True, seed=0):
    rr = random.Random(seed)
    parts = [lathe(stalk, [(r * 0.3, 0), (r * 0.22, h * 0.5), (r * 0.26, h * 0.9), (0, h)], (0, 0, 0), 8, shade=0.75)]
    parts.append(lathe(cap, [(0, h * 0.8), (r, h * 0.84), (r * 1.03, h * 0.92), (r * 0.72, h * 1.15), (0, h * 1.24)],
                       (0, 0, 0), 12, shade=shade))
    if spots:
        for k in range(6):
            a = k * 1.05 + rr.uniform(0, 0.4)
            rad = r * rr.uniform(0.4, 0.75)
            parts.append(lathe(stalk, [(0, 0), (r * 0.11, 0.0), (r * 0.08, 0.02), (0, 0.025)],
                               (math.cos(a) * rad, math.sin(a) * rad, h * 1.2 - (rad / r) ** 2 * h * 0.3), 6, shade=0.9,
                               rot=(0.6 * math.sin(a) * rad / r, -0.6 * math.cos(a) * rad / r, 0)))
    o = join(parts, "mushroom")
    o.matrix_world = xf(at, (tilt[0], tilt[1], rr.uniform(0, 6.28)))
    return o


def ring(material, r, thick, at, rot=(0, 0, 0), segs=18, sides=6, shade=0.5, flat=1.0):
    """A torus (an open ring: carved hoops, arches), in the XY plane before `rot`; flat < 1 squashes its section."""
    bm = bmesh.new()
    rings = []
    for i in range(segs):
        a = 2 * math.pi * i / segs
        c, s_ = math.cos(a), math.sin(a)
        rings.append([bm.verts.new(((r + thick * math.cos(b)) * c, (r + thick * math.cos(b)) * s_, thick * flat * math.sin(b)))
                      for b in [2 * math.pi * j / sides for j in range(sides)]])
    for i in range(segs):
        a, b = rings[i], rings[(i + 1) % segs]
        for j in range(sides):
            bm.faces.new((a[j], b[j], b[(j + 1) % sides], a[(j + 1) % sides]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.transform(xf(at, rot))
    return from_bm(bm, material, shade, True)


def board_arm(at, yaw, length, text_shade=0.45):
    """A fingerpost arm: a plank with a pointed end, pointing along +X from the post."""
    bm = bmesh.new()
    h, t = 0.26, 0.06
    pts = [(0, -h / 2), (length - 0.18, -h / 2), (length, 0), (length - 0.18, h / 2), (0, h / 2)]
    vs = [bm.verts.new((x, -t / 2, z)) for x, z in pts] + [bm.verts.new((x, t / 2, z)) for x, z in pts]
    n = len(pts)
    bm.faces.new(vs[:n][::-1])
    bm.faces.new(vs[n:])
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((vs[i], vs[j], vs[n + j], vs[n + i]))
    bm.transform(xf(at, (0, 0, yaw)))
    return from_bm(bm, "plank", text_shade)


# ------------------------------------------------------------------ the wild (biome palette)

def boulder_1():
    """A big rounded boulder, moss on its shoulders."""
    return join([rock(1.0, (0, 0, 0), (1.25, 1.0, 0.95), seed=1),
                 moss_cap(0.7, (-0.15, 0.1, 0.78), (1.3, 1.1, 0.32), seed=2, shade=0.5)], "boulder_1")


def boulder_2():
    """A tall standing rock, leaning, a smaller one at its foot."""
    return join([rock(0.75, (0, 0, 0), (0.9, 0.8, 2.3), seed=3, cut=0.25),
                 rock(0.45, (0.85, -0.35, 0), (1.1, 1.0, 0.8), seed=4, shade=0.45),
                 moss_cap(0.35, (0.82, -0.3, 0.3), (1.1, 1.0, 0.35), seed=5)], "boulder_2")


def boulder_3():
    """Three rocks tumbled together."""
    return join([rock(0.62, (0, 0, 0), (1.2, 1.0, 1.0), seed=6), rock(0.45, (0.9, 0.3, 0), (1, 1.1, 0.9), seed=7, shade=0.45),
                 rock(0.35, (-0.6, 0.65, 0), (1.2, 1, 0.8), seed=8, shade=0.55),
                 moss_cap(0.4, (0.1, 0.1, 0.5), (1.2, 1.0, 0.3), seed=9)], "boulder_3")


def rock_slab():
    """A low, wide outcrop of tilted slabs (hills and moor)."""
    return join([rock(1.1, (0, 0, 0), (1.6, 1.1, 0.45), seed=10, cut=0.4),
                 rock(0.8, (0.9, 0.6, 0.0), (1.4, 1.0, 0.5), seed=11, cut=0.45, shade=0.45),
                 moss_cap(0.5, (-0.6, -0.2, 0.32), (1.4, 1.0, 0.25), seed=12, shade=0.45)], "rock_slab")


def log_fallen():
    """A fallen trunk, 4 m: tapered, broken branch stubs, a pale cut end, a mossy back and a few mushrooms."""
    parts = [lathe("bark", [(0, 0), (0.42, 0), (0.4, 1.4), (0.36, 2.8), (0.3, 4.0), (0, 4.0)], (0, 0, 0), 10,
                   rot=(-math.pi / 2, 0, 0), shade=0.5)]
    parts.append(lathe("plank", [(0, -0.01), (0.39, -0.01), (0.39, 0.005), (0, 0.005)], (0, 0, 0), 10,
                       rot=(-math.pi / 2, 0, 0), shade=0.7))
    for y, a, ln in ((1.3, 0.7, 0.6), (2.6, -0.9, 0.5), (3.3, 0.3, 0.35)):
        parts.append(cyl("bark", 0.1, ln, (math.sin(a) * 0.32, y, 0.0), 6, r2=0.06, rot=(0, a + 0.6, 0), shade=0.45))
    parts.append(lump("moss", 0.5, (0, 1.6, 0.3), (0.7, 2.6, 0.22), seed=13, sub=2, rough=0.2, shade=0.5))
    for k in range(3):
        parts.append(mushroom((0.33, 0.8 + k * 0.35, 0.0), 0.14, 0.09, cap="fruit", tilt=(0, 1.2), spots=False, seed=k))
    o = join(parts, "log_fallen")
    for v in o.data.vertices:   # (lying on the ground: its axis at the trunk's radius)
        v.co.z += 0.36
    o.data.update()
    return o


def stump():
    """An old stump with flaring roots, a pale cut top with rings, moss and a mushroom shelf."""
    parts = [lathe("bark", [(0.55, 0), (0.48, 0.2), (0.42, 0.55), (0.43, 0.7), (0, 0.7)], (0, 0, 0), 10, shade=0.5)]
    parts.append(lathe("plank", [(0, 0.7), (0.41, 0.7), (0.38, 0.72), (0, 0.73)], (0, 0, 0), 10, shade=0.72))
    parts.append(lathe("bark", [(0.3, 0.725), (0.31, 0.735), (0.29, 0.74)], (0, 0, 0), 10, shade=0.35))   # a ring
    for k in range(5):
        a = k * 2 * math.pi / 5 + 0.3
        c, s = math.cos(a), math.sin(a)
        parts.append(tube("bark", [(c * 0.35, s * 0.35, 0.35), (c * 0.62, s * 0.62, 0.12), (c * 0.9, s * 0.9, 0.0)], 0.12,
                          shade=0.45, taper=lambda t: 1.0 - 0.6 * t))
    parts.append(lump("moss", 0.35, (-0.25, 0.2, 0.45), (1.0, 0.8, 0.5), seed=14, rough=0.2))
    for k in range(3):
        parts.append(lathe("fruit", [(0, 0), (0.16 - k * 0.03, 0.0), (0.12 - k * 0.03, 0.04), (0, 0.05)],
                           (0.4, -0.1 + k * 0.12, 0.25 + k * 0.12), 8, scale=(1, 0.7, 1), shade=0.55))
    return join(parts, "stump")


def bush_round():
    """A round leafy bush of five lobes, darker below."""
    parts = [leaf_ball((0, 0, 0.45), 0.6, 15, 0.45), leaf_ball((0.45, 0.2, 0.4), 0.48, 16, 0.5),
             leaf_ball((-0.4, 0.25, 0.35), 0.45, 17, 0.42), leaf_ball((0.1, -0.35, 0.35), 0.45, 18, 0.55),
             leaf_ball((0.05, 0.1, 0.85), 0.45, 19, 0.6)]
    return join(parts, "bush_round")


def bush_bloom():
    """A flowering bush: leafy lobes speckled with clusters of blossom (the biome's flower colour)."""
    parts = [leaf_ball((0, 0, 0.4), 0.55, 20, 0.45), leaf_ball((0.42, 0.1, 0.38), 0.42, 21, 0.5),
             leaf_ball((-0.35, 0.2, 0.32), 0.4, 22, 0.45), leaf_ball((0, 0.05, 0.75), 0.4, 23, 0.58)]
    rr = random.Random(24)
    for _ in range(26):
        a = rr.uniform(0, 6.28)
        e = rr.uniform(0.1, 1.3)
        p = Vector((math.cos(a) * math.cos(e) * 0.62, math.sin(a) * math.cos(e) * 0.55, 0.42 + math.sin(e) * 0.55))
        parts.append(lump("bloom", 0.075, tuple(p), (1, 1, 0.6), seed=rr.randint(0, 99), sub=1, rough=0.25, shade=0.5))
    return join(parts, "bush_bloom")


def fern():
    """A fern: a shuttlecock of nine fronds arching out of a dark crown."""
    parts = [lump("leaf", 0.15, (0, 0, 0.05), (1, 1, 0.6), seed=25, shade=0.3)]
    rr = random.Random(26)
    for k in range(9):
        a = k * 2 * math.pi / 9 + rr.uniform(-0.2, 0.2)
        parts.append(frond("leaf", rr.uniform(0.85, 1.2), (0, 0, 0.05), a, lift=rr.uniform(0.85, 1.15),
                           shade=rr.uniform(0.42, 0.6)))
    return join(parts, "fern")


def heather():
    """A mound of heather (gorse in the meadow palette): a dome of stiff dark sprigs, each tipped with a spike of
    tiny blossoms in the biome's flower colour."""
    parts = [lump("leaf", 0.42, (0, 0, 0.02), (1.3, 1.1, 0.35), seed=28, rough=0.3, shade=0.3)]
    rr = random.Random(27)
    for k in range(34):
        a = rr.uniform(0, 6.28)
        d = math.sqrt(rr.random()) * 0.55
        x, y = math.cos(a) * d, math.sin(a) * d
        h = 0.42 * (1.0 - d * 0.9) + rr.uniform(0.0, 0.15)
        tilt = (math.sin(a) * -d * 0.9, math.cos(a) * d * 0.9, 0)
        parts.append(cyl("leaf", 0.028, h, (x, y, 0.0), 4, r2=0.012, rot=tilt, shade=rr.uniform(0.3, 0.5), smooth=False))
        top = Vector((x, y, 0)) + Vector((math.sin(tilt[1]), -math.sin(tilt[0]), 1.0)).normalized() * h * 0.92
        parts.append(cyl("bloom", 0.045, h * 0.45, tuple(top - Vector((0, 0, h * 0.15))), 5, r2=0.008, rot=tilt,
                         shade=rr.uniform(0.4, 0.6), smooth=False))
    return join(parts, "heather")


def toadstools():
    """A ring of toadstools: spotted caps in the biome's red, one big, the rest small, a little moss."""
    parts = [mushroom((0, 0, 0), 0.42, 0.24, seed=1), mushroom((0.35, 0.15, 0), 0.26, 0.15, seed=2, tilt=(0.15, 0.1)),
             mushroom((-0.28, 0.22, 0), 0.22, 0.13, seed=3, tilt=(-0.1, 0.2)),
             mushroom((0.1, -0.32, 0), 0.18, 0.11, seed=4, tilt=(0.2, -0.1)),
             lump("moss", 0.3, (0, 0, 0), (1.4, 1.2, 0.15), seed=29, rough=0.2)]
    return join(parts, "toadstools")


def reeds():
    """A clump of reeds by the water: tall blades and a few cattail heads."""
    parts = []
    rr = random.Random(30)
    for k in range(14):
        a = rr.uniform(0, 6.28)
        r0 = rr.uniform(0, 0.22)
        x, y = math.cos(a) * r0, math.sin(a) * r0
        h = rr.uniform(1.0, 1.7)
        lean = rr.uniform(0.05, 0.3)
        tip = (x + math.cos(a) * lean, y + math.sin(a) * lean, h)
        parts.append(tube("leaf", [(x, y, 0), (x + math.cos(a) * lean * 0.3, y + math.sin(a) * lean * 0.3, h * 0.6), tip],
                          0.025, shade=rr.uniform(0.4, 0.6), taper=lambda t: 1.0 - 0.8 * t))
        if k % 4 == 0:
            parts.append(cyl("bark", 0.05, 0.22, (tip[0], tip[1], h - 0.3), 6, shade=0.45))
    return join(parts, "reeds")


# ------------------------------------------------------------------ the roads (the nearest village's palette)

def fingerpost():
    """A crossroads fingerpost: an oak post on a stone footing, three pointed arm boards at different heights and
    angles, a little shingle cap."""
    parts = [lathe("stone", [(0.38, 0), (0.36, 0.2), (0.24, 0.32), (0, 0.32)], (0, 0, 0), 7, smooth=False, shade=0.42)]
    parts.append(box("timber", (0.18, 0.18, 2.9), (0, 0, 1.75), bevel=0.02, rot=(0.0, 0.03, 0), shade=0.48))
    for z, yaw, ln, sh in ((2.75, 0.2, 1.15, 0.55), (2.4, 2.6, 1.0, 0.5), (2.05, -1.9, 0.9, 0.58)):
        parts.append(board_arm((math.cos(yaw) * 0.09, math.sin(yaw) * 0.09, z), yaw, ln, sh))
        for t in (0.35, 0.55, 0.75):   # carved letters: dark nicks along the board
            parts.append(box("iron", (0.1, 0.075, 0.035), (math.cos(yaw) * (0.09 + ln * t), math.sin(yaw) * (0.09 + ln * t), z),
                             rot=(0, 0, yaw), shade=0.2))
    parts.append(lathe("roof_wood", [(0.32, 0), (0.3, 0.04), (0.04, 0.26), (0, 0.28)], (0, 0, 3.2), 4, rot=(0, 0, math.pi / 4),
                       smooth=False, shade=0.5))
    return join(parts, "fingerpost")


def milestone():
    """A roadside milestone: a squat, round-topped stone with a carved band and a number, half sunk, small stones round
    its foot."""
    bm_parts = [lathe("stone", [(0.42, 0), (0.42, 0.7), (0.38, 0.92), (0.26, 1.08), (0.0, 1.14)], (0, 0, 0), 10,
                      scale=(1, 0.55, 1), rot=(0.04, 0.05, 0), shade=0.5, smooth=True)]
    bm_parts.append(lathe("stone", [(0.44, 0.6), (0.45, 0.66), (0.44, 0.72)], (0, 0, 0), 10, scale=(1, 0.57, 1), shade=0.4))
    for k, (dx, dz, w) in enumerate(((0, 0.42, 0.24), (-0.07, 0.3, 0.06), (0.07, 0.3, 0.06), (0, 0.18, 0.24))):
        bm_parts.append(box("iron", (w, 0.04, 0.045), (dx, -0.235, dz + 0.1), shade=0.15))
    for k in range(5):
        a = k * 1.3
        bm_parts.append(rock(0.14, (math.cos(a) * 0.5, math.sin(a) * 0.35, 0), seed=50 + k, material="stone", shade=0.45))
    return join(bm_parts, "milestone")


def rail_fence():
    """A 3 m split-rail fence (along X from x = 0): two crooked posts, two split rails, a rail end resting low."""
    parts = []
    for x in (0.05, 2.95):
        parts.append(box("timber", (0.16, 0.16, 1.35), (x, 0, 0.62), bevel=0.02, rot=(R.uniform(-0.05, 0.05), R.uniform(-0.05, 0.05), 0.1),
                         shade=0.45))
    for z, sh in ((0.55, 0.5), (1.05, 0.56)):
        parts.append(box("plank", (3.2, 0.1, 0.15), (1.5, 0.06, z), bevel=0.02, rot=(0.0, R.uniform(-0.04, 0.04), 0.0), shade=sh))
    return join(parts, "rail_fence")


def wagon():
    """A trader's covered wagon, stopped by the road: a plank bed on four spoked wheels, canvas over five hoops, crates and
    a barrel at the tail, the shafts down on the ground."""
    parts = []
    for sx in (-1.15, 1.15):
        for sy in (-1, 1):
            parts.append(wheel("timber", 0.55 if sx < 0 else 0.62, (sx, sy * 0.92, 0.55 if sx < 0 else 0.62), (math.pi / 2, 0, 0)))
    parts.append(box("plank", (3.3, 1.6, 0.14), (0, 0, 0.95), bevel=0.02, shade=0.5))
    for sy in (-1, 1):
        parts.append(box("plank", (3.3, 0.08, 0.5), (0, sy * 0.8, 1.25), bevel=0.02, shade=0.55))
    for sx in (-1, 1):
        parts.append(box("plank", (0.08, 1.6, 0.5), (sx * 1.65, 0, 1.25), bevel=0.02, shade=0.52))
    # Canvas: a ribbed half-tube over the bed (lathe round X), hoops showing at the ends
    canvas = lathe("cloth", [(0, -1.5), (0.82, -1.5), (0.86, -0.75), (0.84, 0.0), (0.86, 0.75), (0.82, 1.5), (0, 1.5)],
                   (0, 0, 1.45), 16, rot=(0, math.pi / 2, 0), scale=(1.0, 1.0, 1.0), shade=0.6)
    bm = bmesh.new()
    bm.from_mesh(canvas.data)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < 1.4], context="VERTS")   # (only the top half)
    bm.to_mesh(canvas.data)
    bm.free()
    parts.append(canvas)
    for x in (-1.45, -0.72, 0.0, 0.72, 1.45):
        parts.append(lathe("timber", [(0.87, -0.04), (0.9, -0.04), (0.9, 0.04), (0.87, 0.04)], (x, 0, 1.45), 16,
                           rot=(0, math.pi / 2, 0), shade=0.4))
    for sy in (-1, 1):
        parts.append(box("timber", (2.4, 0.1, 0.1), (2.65, sy * 0.45, 0.5), rot=(0, 0.38, 0), shade=0.45))
    parts.append(vd.crate((-2.1, -0.3, 0), 0.3, 0.5, apples=False, size=0.65))
    parts.append(vd.crate((-2.0, 0.45, 0), -0.2, 0.55, apples=True, size=0.6))
    parts.append(vd.barrel("plank", 0.33, 0.85, (-2.15, 0.1, 0.62), shade=0.5))
    parts.append(vd.sack((0.4, -1.35, 0), 0.7, 0.5, 0.5))
    return join(parts, "wagon")


def cart_broken():
    """A broken handcart left in the verge: tipped on its nose, one wheel off and lying flat, sacks spilled."""
    parts = [wheel("timber", 0.55, (0.1, 0.78, 0.55), (math.pi / 2, 0, 0)),
             wheel("timber", 0.55, (1.2, -1.2, 0.07), (0, 0, 0.4))]
    body = [box("plank", (2.0, 1.4, 0.1), (0, 0, 0.0), bevel=0.02, shade=0.5)]
    for sy in (-1, 1):
        body.append(box("plank", (2.0, 0.08, 0.4), (0, sy * 0.7, 0.22), bevel=0.02, shade=0.55))
        body.append(box("timber", (1.8, 0.09, 0.09), (1.8, sy * 0.4, -0.05), shade=0.45))
    body.append(box("plank", (0.08, 1.4, 0.4), (-1.0, 0, 0.22), bevel=0.02, shade=0.52))
    b = join(body, "cart_body")
    b.matrix_world = xf((0.0, 0.0, 0.6), (0.38, -0.12, 0))
    parts.append(b)
    parts.append(vd.sack((-0.9, -0.95, 0), 0.75, 0.6, 0.5))
    s2 = vd.sack((-1.6, -0.3, 0.28), 0.7, 1.0, 0.55)
    s2.matrix_world = xf((-1.6, -0.3, 0.32), (1.4, 0, 0.6))
    parts.append(s2)
    return join(parts, "cart_broken")


def way_bench():
    """A plain roadside bench: a thick split-log seat on two low trestles."""
    parts = [box("plank", (2.0, 0.42, 0.12), (0, 0, 0.5), bevel=0.03, shade=0.55)]
    for x in (-0.75, 0.75):
        parts.append(box("timber", (0.12, 0.4, 0.44), (x, 0, 0.22), bevel=0.02, shade=0.42))
        parts.append(box("timber", (0.14, 0.55, 0.1), (x, 0, 0.05), bevel=0.02, shade=0.38))
    return join(parts, "way_bench")


def candle(at, h=0.16, r=0.035):
    return [lathe("plaster", [(r, 0), (r, h), (0, h)], at, 6, shade=0.8),
            lathe("glow", [(0, 0), (r * 0.6, 0.02), (0, 0.08)], (at[0], at[1], at[2] + h), 5)]


def shrine_meadow():
    """Millbrook's wayside shrine: a stone footing, an oak post, a little gabled box with a thatch hood, a carved stone
    figure inside, and bunches of flowers and candles left at its foot."""
    parts = [lathe("fieldstone", [(0.55, 0), (0.52, 0.3), (0.42, 0.38), (0, 0.38)], (0, 0, 0), 8, smooth=False, shade=0.45)]
    parts.append(box("timber", (0.2, 0.2, 1.35), (0, 0, 1.0), bevel=0.02, shade=0.45))
    parts.append(box("plank", (0.75, 0.55, 0.08), (0, 0, 1.7), bevel=0.02, shade=0.5))     # floor
    parts.append(box("plank", (0.75, 0.06, 0.75), (0, 0.25, 2.1), bevel=0.02, shade=0.45))   # back
    for sx in (-1, 1):
        parts.append(box("plank", (0.06, 0.55, 0.75), (sx * 0.36, 0, 2.1), bevel=0.02, shade=0.5))
        parts.append(box("thatch", (0.6, 0.85, 0.12), (sx * 0.27, 0, 2.62), rot=(0, sx * 0.75, 0), bevel=0.04, shade=0.55))
    parts.append(lathe("stone", [(0.12, 0), (0.13, 0.15), (0.09, 0.32), (0.11, 0.4), (0.08, 0.48), (0, 0.52)], (0, 0.08, 1.74), 8,
                       shade=0.62))   # the figure
    for k, (x, y) in enumerate(((-0.35, -0.5), (0.3, -0.55), (0.05, -0.6))):
        parts.append(lump("leaf", 0.12, (x, y, 0.38 if k == 2 else 0.05), (1, 1, 0.8), seed=60 + k, rough=0.3))
        for j in range(4):
            parts.append(lump("bloom", 0.05, (x + 0.06 * math.cos(j * 1.6), y + 0.06 * math.sin(j * 1.6), (0.38 if k == 2 else 0.05) + 0.1),
                              (1, 1, 0.7), seed=70 + j, sub=1, rough=0.2))
    parts += candle((-0.18, -0.3, 0.38)) + candle((0.2, -0.28, 0.38), 0.12)
    return join(parts, "shrine_meadow")


def shrine_hills():
    """Hollowmere's hill shrine: a tall standing stone carved with a ring, on a stepped stone base, ribbons tied round
    it, an offering bowl and a cairn beside it."""
    parts = [box("stone", (1.6, 1.3, 0.25), (0, 0, 0.12), bevel=0.05, shade=0.42),
             box("stone", (1.1, 0.9, 0.22), (0, 0.05, 0.36), bevel=0.05, shade=0.5)]
    parts.append(lathe("stone", [(0.34, 0), (0.36, 0.9), (0.3, 1.8), (0.16, 2.35), (0, 2.45)], (0, 0.1, 0.46), 6,
                       smooth=False, scale=(1, 0.6, 1), rot=(0.03, 0.02, 0), shade=0.55))
    parts.append(ring("iron", 0.2, 0.03, (0, -0.12, 1.95), rot=(math.pi / 2, 0, 0), shade=0.2, flat=0.5))   # the carved ring
    parts.append(lathe("cloth", [(0.355, 1.2), (0.365, 1.25), (0.355, 1.3)], (0, 0.1, 0.46), 10, scale=(1, 0.62, 1), shade=0.55))
    for k, a in enumerate((-0.3, 0.25, 0.6)):
        parts.append(box("cloth", (0.06, 0.02, 0.55), (0.3 * math.sin(a), -0.13, 1.4 - k * 0.04), rot=(0.1, a, 0), shade=0.5 + k * 0.05))
    parts.append(lathe("stone", [(0, 0), (0.18, 0.02), (0.22, 0.1), (0.18, 0.12), (0, 0.06)], (0.0, -0.4, 0.47), 10, shade=0.6))
    for k in range(4):
        parts.append(rock(0.22 - k * 0.04, (-1.0 + k * 0.02, -0.6, k * 0.14), seed=80 + k, material="stone", cut=0.25, shade=0.45 + k * 0.05))
    return join(parts, "shrine_hills")


def shrine_autumn():
    """Emberleaf's harvest shrine: a brick pillar with an arched niche holding a copper lantern, a leaf wreath above it,
    pumpkins and apples heaped at its foot."""
    parts = [box("brick", (0.9, 0.7, 2.1), (0, 0, 1.05), bevel=0.04, shade=0.5),
             box("stone", (1.05, 0.85, 0.15), (0, 0, 2.15), bevel=0.04, shade=0.55),
             lathe("roof", [(0.62, 0), (0.55, 0.06), (0.05, 0.5), (0, 0.52)], (0, 0, 2.22), 4, rot=(0, 0, math.pi / 4),
                   smooth=False, shade=0.5)]
    parts.append(box("iron", (0.55, 0.06, 0.8), (0, -0.33, 1.15), shade=0.15))   # the niche, dark
    parts.append(ring("brick", 0.3, 0.05, (0, -0.34, 1.55), rot=(math.pi / 2, 0, 0), segs=14, shade=0.6))
    parts += vd.lantern_box((0, -0.32, 0.85), 0.3, frame="copper", hood="copper", w=0.28)
    for k in range(10):   # the wreath
        a = k * 2 * math.pi / 10
        parts.append(lump("leaf", 0.09, (math.cos(a) * 0.22, -0.37, 1.9 + math.sin(a) * 0.15), (1, 0.6, 1), seed=90 + k, sub=1))
    parts.append(vd.pumpkin((-0.55, -0.6, 0), 0.26, 0.5, 1))
    parts.append(vd.pumpkin((0.5, -0.55, 0), 0.2, 0.55, 2))
    for k in range(6):
        parts.append(lathe("fruit", [(0, 0), (0.06, 0.02), (0.07, 0.07), (0.05, 0.11), (0, 0.1)],
                           (0.15 + 0.1 * math.cos(k * 1.2), -0.62 + 0.08 * math.sin(k * 1.2), 0.0 if k < 4 else 0.08), 8, shade=0.5))
    return join(parts, "shrine_autumn")


def shrine_mystic():
    """Glimmerwood's moon shrine: a ring of moonstone on two curved pillars, a glowing crystal hanging in its middle,
    rune stones round the dais."""
    parts = [lathe("moonstone", [(1.1, 0), (1.08, 0.2), (0.95, 0.26), (0, 0.26)], (0, 0, 0), 12, smooth=False, shade=0.45)]
    for sx in (-1, 1):
        parts.append(tube("moonstone", [(sx * 0.85, 0, 0.2), (sx * 0.95, 0, 1.1), (sx * 0.85, 0, 1.9), (sx * 0.5, 0, 2.5)], 0.13,
                          shade=0.5, taper=lambda t: 1.0 - 0.35 * t))
    parts.append(ring("moonstone", 0.68, 0.09, (0, 0, 2.05), rot=(math.pi / 2, 0, 0), segs=24, shade=0.6))   # the ring
    parts.append(gem("crystal", 0.16, 0.6, (0, 0, 1.75), sides=6))
    parts.append(gem("glow", 0.07, 0.42, (0, 0, 1.82), sides=6))
    parts.append(tube("iron", [(0, 0, 2.35), (0, 0, 2.6), (0, 0, 2.7)], 0.012))
    for k in range(5):
        a = k * 2 * math.pi / 5 + 0.3
        parts.append(lathe("moonstone", [(0.14, 0), (0.15, 0.2), (0.1, 0.38), (0, 0.42)], (math.cos(a) * 1.0, math.sin(a) * 1.0, 0.2), 6,
                           smooth=False, shade=0.5))
        parts.append(box("glow", (0.05, 0.02, 0.16), (math.cos(a) * 1.0 - math.cos(a) * 0.13, math.sin(a) * 1.0 - math.sin(a) * 0.13, 0.42),
                         rot=(0, 0, a + math.pi / 2)))
    return join(parts, "shrine_mystic")


WILD_PIECES = [boulder_1, boulder_2, boulder_3, rock_slab, log_fallen, stump, bush_round, bush_bloom, fern, heather, toadstools,
               reeds]
WAY_PIECES = [fingerpost, milestone, rail_fence, wagon, cart_broken, way_bench, shrine_meadow, shrine_hills, shrine_autumn,
              shrine_mystic]


def main():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for out, pieces in ((WILD, WILD_PIECES), (WAY, WAY_PIECES)):
        vd.OUT = out
        for fn in pieces:
            if only and fn.__name__ not in only:
                continue
            vd.clear()
            R.seed(11)
            vd.export(fn(), fn.__name__)


if __name__ == "__main__":
    main()
