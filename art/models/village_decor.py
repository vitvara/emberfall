"""Village decorations and garden crops (scripts/procgen/village_themes.gd): each village's own lantern,
6 more town pieces, 3 path pieces, and the crops for its gardens. WoW style: chunky, oversized, few parts,
painted light from the tone textures; nothing is a plain ball.

Run:  blender -b --python-exit-code 1 -P art/models/village_decor.py [-- name ...]   (names: only those)
Writes assets/env/decor/<piece>.glb.

Conventions (as building_kit.py): metres, the hero is 1.8 m; Blender Z up, origin on the ground at the
piece's foot, the front toward -Y (Godot +Z). Material slots are named after the game's material keys
(BuildingGen.MATERIALS): the game puts the village's palette material in each, so no textures ship. Each
part carries a vertex colour (0.5 = neutral) that the palette shader reads as a tone shift: darker feet,
lighter tops, one plank a shade off the next.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "env", "decor")
TILE = {"plaster": 2.0, "timber": 1.6, "stone": 1.6, "roof": 1.6, "plank": 1.0, "iron": 1.0, "glow": 1.0,
        "brick": 1.6, "fieldstone": 1.8, "boards": 1.6, "moonstone": 2.0, "thatch": 1.4, "cloth": 1.2,
        "copper": 1.0, "crystal": 0.8, "leaf": 0.6, "bloom": 1.0, "fruit": 1.0, "soil": 1.0, "water": 1.0,
        "rope": 0.4, "lamp": 1.0}
R = random.Random(7)


# ------------------------------------------------------------------ helpers

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    R.seed(7)


def mat(name):
    m = bpy.data.materials.get(name)
    return m if m is not None else bpy.data.materials.new(name)


def box_uv(obj, metres):
    me = obj.data
    if not me.vertices:
        return
    dims = [max(v.co[i] for v in me.vertices) - min(v.co[i] for v in me.vertices) for i in range(3)]
    longest = dims.index(max(dims))
    uv = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        n = poly.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        a, b = [i for i in range(3) if i != ax]
        if longest == b:
            a, b = b, a
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            uv.data[li].uv = (co[a] / metres, co[b] / metres)


def finish(o, material, shade, smooth):
    me = o.data
    me.materials.clear()
    me.materials.append(mat(material))
    for p in me.polygons:
        p.use_smooth = smooth
        p.material_index = 0
    box_uv(o, TILE.get(material, 1.0))
    col = me.color_attributes.new("Color", "FLOAT_COLOR", "CORNER")
    for d in col.data:
        d.color = (shade, shade, shade, 1.0)
    me.color_attributes.active_color = col
    return o


def from_bm(bm, material, shade=0.5, smooth=False):
    me = bpy.data.meshes.new(material)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(material, me)
    bpy.context.collection.objects.link(o)
    return finish(o, material, shade, smooth)


def xf(at=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    return (Matrix.Translation(at) @ Matrix.Rotation(rot[2], 4, "Z") @ Matrix.Rotation(rot[1], 4, "Y")
            @ Matrix.Rotation(rot[0], 4, "X") @ Matrix.Diagonal((*scale, 1.0)))


def box(material, size, at, rot=(0, 0, 0), bevel=0.0, shade=0.5):
    """A box of `size`, its centre at `at`."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((*size, 1.0)))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES")
    bm.transform(xf(at, rot))
    return from_bm(bm, material, shade)


def cyl(material, r, h, at, verts=10, r2=None, rot=(0, 0, 0), shade=0.5, smooth=True):
    """A cylinder (or cone/frustum with r2) standing on `at` (its base), along local Z."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=verts, radius1=r,
                          radius2=r if r2 is None else r2, depth=h, matrix=Matrix.Translation((0, 0, h * 0.5)))
    bm.transform(xf(at, rot))
    return from_bm(bm, material, shade, smooth)


def lathe(material, prof, at, verts=12, rot=(0, 0, 0), shade=0.5, smooth=True, scale=(1, 1, 1)):
    """A surface of revolution: prof = [(radius, z), ...] from bottom to top (radius 0 closes it)."""
    bm = bmesh.new()
    rings = []
    for r, z in prof:
        if r < 1e-4:
            rings.append([bm.verts.new((0, 0, z))])
            continue
        rings.append([bm.verts.new((math.cos(2 * math.pi * i / verts) * r, math.sin(2 * math.pi * i / verts) * r, z))
                      for i in range(verts)])
    for a, b in zip(rings, rings[1:]):
        for i in range(verts):
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                bm.faces.new((a[0], b[i], b[(i + 1) % verts]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[(i + 1) % verts], b[0]))
            else:
                bm.faces.new((a[i], a[(i + 1) % verts], b[(i + 1) % verts], b[i]))
    if len(rings[0]) > 1:
        bm.faces.new(list(reversed(rings[0])))
    if len(rings[-1]) > 1:
        bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.transform(xf(at, rot, scale))
    return from_bm(bm, material, shade, smooth)


def tube(material, pts, radius, shade=0.5, res=6, taper=None):
    """A round bar along a smooth curve through pts (a crook, an iron scroll, a root, a rope)."""
    cu = bpy.data.curves.new("tube", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = radius
    cu.bevel_resolution = 1
    cu.resolution_u = res
    cu.use_fill_caps = True
    sp = cu.splines.new("NURBS")
    sp.points.add(len(pts) - 1)
    for p, q in zip(sp.points, pts):
        p.co = (q[0], q[1], q[2], 1.0)
        if taper is not None:
            p.radius = taper(pts.index(q) / max(len(pts) - 1, 1))
    sp.use_endpoint_u = True
    sp.order_u = min(3, len(pts))
    o = bpy.data.objects.new("tube", cu)
    bpy.context.collection.objects.link(o)
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.convert(target="MESH")
    o = bpy.context.view_layer.objects.active
    return finish(o, material, shade, True)


def gem(material, r, h, at, rot=(0, 0, 0), sides=6, shade=0.5):
    """A faceted crystal: a hexagonal prism with a pointed top and a short point below."""
    return lathe(material, [(0, -h * 0.12), (r, 0.0), (r * 0.92, h * 0.68), (0, h)], at, sides, rot, shade, False)


def lump(material, r, at, scale=(1, 1, 1), shade=0.5, seed=0, sub=2, rough=0.18):
    """A soft irregular lump (hay heap, leaf mound, cabbage heart), never a clean sphere."""
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    rr = random.Random(seed)
    k = [rr.uniform(0, 6.28) for _ in range(6)]
    for v in bm.verts:
        c = v.co
        n = 1.0 + rough * (math.sin(c.x * 5 + k[0]) * math.sin(c.y * 4 + k[1]) + 0.6 * math.sin(c.z * 6 + k[2]))
        v.co = c * n
    bm.transform(xf(at, (0, 0, 0), scale))
    return from_bm(bm, material, shade, True)


def ribbed(material, r, h, at, lobes=8, depth=0.12, shade=0.5, rot=(0, 0, 0)):
    """A ribbed, squashed gourd (pumpkins): a lathe whose radius dips between lobes."""
    bm = bmesh.new()
    rings = []
    n = lobes * 3
    prof = [(0.0, 0.0), (0.55, 0.06), (0.92, 0.25), (1.0, 0.5), (0.9, 0.78), (0.5, 0.96), (0.0, 0.9)]
    for pr, pz in prof:
        if pr < 1e-4:
            rings.append([bm.verts.new((0, 0, pz * h))])
            continue
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n
            rad = r * pr * (1.0 - depth * (0.5 - 0.5 * math.cos(a * lobes)))
            ring.append(bm.verts.new((math.cos(a) * rad, math.sin(a) * rad, pz * h)))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            if len(a) == 1:
                bm.faces.new((a[0], b[i], b[(i + 1) % n]))
            elif len(b) == 1:
                bm.faces.new((a[i], a[(i + 1) % n], b[0]))
            else:
                bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.transform(xf(at, rot))
    return from_bm(bm, material, shade, True)


def leaf(material, length, width, at, yaw, pitch, shade=0.5, curl=0.25):
    """A broad curved leaf blade (crops, wreaths): a bent quad strip, both sides drawn."""
    bm = bmesh.new()
    segs = 4
    left, right = [], []
    for i in range(segs + 1):
        t = i / segs
        w = width * math.sin(math.pi * min(t * 1.15, 1.0)) * 0.5 + 0.01
        z = -curl * length * t * t
        left.append(bm.verts.new((-w, t * length, z + w * 0.3)))
        right.append(bm.verts.new((w, t * length, z + w * 0.3)))
    for i in range(segs):
        bm.faces.new((left[i], right[i], right[i + 1], left[i + 1]))
    bm.transform(xf(at, (pitch, 0, yaw)))
    o = from_bm(bm, material, shade, True)
    return o


def barrel(material, r, h, at, rot=(0, 0, 0), shade=0.5, bands="iron"):
    """A bellied barrel of staves with two or three iron hoops."""
    parts = [lathe(material, [(0, 0), (r * 0.86, 0), (r, h * 0.5), (r * 0.86, h), (0, h)], (0, 0, 0), 14,
                   shade=shade)]
    for z in (0.12, 0.5, 0.88) if h > 0.7 else (0.18, 0.82):
        rr = r * (0.86 + 0.14 * math.sin(math.pi * z)) + 0.012
        parts.append(lathe(bands, [(rr, h * z - 0.035), (rr, h * z + 0.035)], (0, 0, 0), 14, shade=0.45))
    o = join(parts, "barrel")
    o.matrix_world = xf(at, rot)
    return o


def join(objs, name):
    objs = [o for o in objs if o is not None]
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    o.name = name
    return o


def export(obj, name):
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), use_selection=True, export_format="GLB",
                              export_yup=True, export_apply=True, export_image_format="NONE",
                              export_materials="EXPORT", export_vertex_color="ACTIVE")
    print("exported", name, len(obj.data.polygons), "faces")


def posts_rail(material, length, h, posts=2):
    return [box(material, (0.16, 0.16, h), (x, 0, h * 0.5), bevel=0.02, shade=0.45)
            for x in [length * (i / (posts - 1) - 0.5) for i in range(posts)]]


def lantern_box(at, glow_h=0.32, frame="iron", hood="iron", w=0.34):
    """A square lantern: a glowing core, four corner bars, a base and a pointed hood with a ring."""
    x, y, z = at
    parts = [box("glow", (w * 0.7, w * 0.7, glow_h), (x, y, z + glow_h * 0.5 + 0.05)),
             box(frame, (w + 0.06, w + 0.06, 0.06), (x, y, z + 0.03), bevel=0.01, shade=0.4)]
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box(frame, (0.04, 0.04, glow_h + 0.06), (x + sx * w * 0.45, y + sy * w * 0.45,
                                                                   z + glow_h * 0.5 + 0.06)))
    parts.append(lathe(hood, [(w * 0.75, 0), (w * 0.62, 0.05), (0.04, 0.26), (0, 0.3)], (x, y, z + glow_h + 0.08), 4,
                       rot=(0, 0, math.pi / 4), shade=0.55, smooth=False))
    parts.append(lathe(frame, [(0.07, 0), (0.07, 0.03), (0.04, 0.03), (0.04, 0)], (x, y, z + glow_h + 0.4), 8))
    return parts


# ------------------------------------------------------------------ Millbrook: Harvest Hamlet

def crook_lantern():
    """A tall oak pole whose top curls over like a shepherd's crook, a tin lantern hanging from the hook."""
    parts = [lathe("fieldstone", [(0.36, 0), (0.34, 0.22), (0.24, 0.3), (0, 0.3)], (0, 0, 0), 7, smooth=False, shade=0.42)]
    parts.append(cyl("timber", 0.1, 2.75, (0, 0, 0.25), 8, r2=0.085, shade=0.48))
    hook = [(0, 0, 2.9), (0, 0, 3.15), (0.12, 0, 3.38), (0.38, 0, 3.46), (0.62, 0, 3.36), (0.7, 0, 3.15),
            (0.62, 0, 3.02)]
    parts.append(tube("timber", hook, 0.08, shade=0.5))
    parts.append(tube("iron", [(0.62, 0, 3.02), (0.62, 0, 2.86), (0.62, 0, 2.72)], 0.018))
    parts += lantern_box((0.62, 0, 2.2), 0.36)
    for z in (0.9, 1.7):   # twine wraps on the pole
        parts.append(lathe("rope", [(0.112, z), (0.118, z + 0.04), (0.112, z + 0.08)], (0, 0, 0), 8))
    return join(parts, "crook_lantern")


def wheel(material, r, at, rot, spokes=8, shade=0.45):
    parts = [lathe(material, [(r - 0.09, -0.07), (r, -0.07), (r, 0.07), (r - 0.09, 0.07)], (0, 0, 0), 18, shade=shade)]
    parts.append(lathe("iron", [(r + 0.012, -0.05), (r + 0.012, 0.05)], (0, 0, 0), 18, shade=0.35))
    parts.append(cyl(material, 0.12, 0.26, (0, 0, -0.13), 8, shade=0.4))
    for i in range(spokes):
        a = 2 * math.pi * i / spokes
        parts.append(box(material, (0.06, r - 0.1, 0.06), (math.cos(a) * r * 0.5, math.sin(a) * r * 0.5, 0),
                         rot=(0, 0, a - math.pi / 2)))
    o = join(parts, "wheel")
    o.matrix_world = xf(at, rot)
    return o


def hay_cart():
    """A two-wheeled farm cart heaped with hay, shafts resting on the ground."""
    parts = [wheel("timber", 0.62, (0, sy * 0.95, 0.62), (math.pi / 2, 0, 0)) for sy in (-1, 1)]
    parts.append(cyl("iron", 0.04, 2.1, (0, -1.05, 0.62), 6, rot=(-math.pi / 2, 0, 0)))
    parts.append(box("plank", (2.3, 1.55, 0.12), (0.0, 0, 0.82), bevel=0.02, shade=0.5))
    for sy in (-1, 1):
        parts.append(box("plank", (2.3, 0.08, 0.42), (0, sy * 0.78, 1.06), bevel=0.02, shade=0.55))
        parts.append(box("timber", (0.1, 0.1, 0.62), (0.95, sy * 0.78, 1.0), shade=0.4))
        parts.append(box("timber", (0.1, 0.1, 0.62), (-0.95, sy * 0.78, 1.0), shade=0.4))
        parts.append(box("timber", (2.2, 0.1, 0.1), (2.1, sy * 0.45, 0.48), rot=(0, 0.36, 0), shade=0.45))
    for sx in (-1, 1):
        parts.append(box("plank", (0.08, 1.55, 0.42), (sx * 1.13, 0, 1.06), bevel=0.02, shade=0.52))
    parts.append(lump("thatch", 0.95, (0, 0, 1.35), (1.3, 0.85, 0.55), seed=1, shade=0.55))
    parts.append(lump("thatch", 0.55, (0.5, 0.2, 1.75), (1.0, 1.0, 0.6), seed=2, shade=0.62))
    parts.append(box("timber", (0.1, 0.9, 0.1), (3.15, 0, 0.12), shade=0.4))
    return join(parts, "hay_cart")


def scarecrow():
    """A scarecrow on a cross pole: sack head with a straw hat, a patched coat, straw at the cuffs."""
    parts = [cyl("timber", 0.07, 2.6, (0, 0, 0), 6, shade=0.45),
             box("timber", (1.9, 0.1, 0.1), (0, 0, 1.95), shade=0.45)]
    parts.append(lathe("cloth", [(0.34, 1.05), (0.38, 1.4), (0.36, 1.85), (0.5, 2.0), (0.0, 2.08)], (0, 0, 0), 8,
                       shade=0.5, smooth=False, scale=(1, 0.7, 1)))
    for sx in (-1, 1):
        parts.append(cyl("cloth", 0.14, 0.75, (sx * 0.2, 0, 1.96), 6, r2=0.17, rot=(0, sx * math.pi / 2, 0), shade=0.46))
        for k in range(4):
            parts.append(cyl("thatch", 0.03, 0.32, (sx * 0.95, 0, 1.96), 4, r2=0.005,
                             rot=(R.uniform(-0.6, 0.6), sx * (math.pi / 2 + R.uniform(-0.4, 0.4)), 0), shade=0.6))
    for k in range(6):
        parts.append(cyl("thatch", 0.03, 0.35, (R.uniform(-0.25, 0.25), 0, 1.08), 4, r2=0.005,
                         rot=(math.pi + R.uniform(-0.4, 0.4), R.uniform(-0.4, 0.4), 0), shade=0.6))
    parts.append(lump("plaster", 0.27, (0, 0, 2.38), (0.95, 0.85, 1.05), seed=3, shade=0.5, rough=0.1))
    parts.append(lathe("rope", [(0.13, 2.13), (0.15, 2.16), (0.13, 2.19)], (0, 0, 0), 8))
    parts.append(lathe("thatch", [(0.55, 2.52), (0.5, 2.58), (0.22, 2.6), (0.2, 2.85), (0.0, 2.95)], (0, 0, 0), 10,
                       rot=(0.12, 0.05, 0), shade=0.58))
    parts.append(box("cloth", (0.22, 0.04, 0.2), (0.12, -0.25, 1.6), rot=(0, 0, 0.3), shade=0.3))   # patch
    return join(parts, "scarecrow")


def trough_wood():
    """A plank water trough on two trestles."""
    parts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box("timber", (0.1, 0.1, 0.62), (sx * 0.85, sy * 0.22, 0.3), rot=(sy * 0.18, 0, 0), shade=0.42))
    parts.append(box("plank", (2.2, 0.7, 0.08), (0, 0, 0.6), bevel=0.01))
    for sy in (-1, 1):
        parts.append(box("plank", (2.2, 0.08, 0.42), (0, sy * 0.33, 0.8), bevel=0.015, shade=0.55))
    for sx in (-1, 1):
        parts.append(box("plank", (0.08, 0.7, 0.42), (sx * 1.08, 0, 0.8), bevel=0.015, shade=0.52))
        parts.append(box("iron", (0.03, 0.74, 0.07), (sx * 0.7, 0, 0.92), shade=0.4))
    parts.append(box("water", (2.05, 0.56, 0.02), (0, 0, 0.92)))
    return join(parts, "trough_wood")


def sack(at, h, yaw, shade):
    parts = [lathe("plaster", [(0, 0), (0.3, 0.02), (0.34, h * 0.45), (0.27, h * 0.85), (0.08, h * 0.95),
                               (0.12, h * 1.08), (0, h * 1.1)], (0, 0, 0), 9, shade=shade, scale=(1, 0.78, 1))]
    parts.append(lathe("rope", [(0.09, h * 0.9), (0.1, h * 0.93), (0.09, h * 0.96)], (0, 0, 0), 8))
    o = join(parts, "sack")
    o.matrix_world = xf(at, (0, 0, yaw))
    return o


def grain_sacks():
    """Three grain sacks slumped together, one lying on top."""
    parts = [sack((0, 0, 0), 0.85, 0.2, 0.5), sack((0.55, 0.15, 0), 0.75, -0.4, 0.45),
             sack((-0.3, 0.45, 0), 0.8, 1.2, 0.55)]
    top = sack((0, 0, 0), 0.8, 0, 0.58)
    top.matrix_world = xf((0.3, 0.2, 1.05), (0, math.pi / 2 - 0.15, 0.4)) @ Matrix.Translation((0, 0, -0.4))
    parts.append(top)
    return join(parts, "grain_sacks")


def bale(at, yaw=0.0, shade=0.55, size=(1.1, 0.55, 0.5)):
    parts = [box("thatch", size, (0, 0, size[2] * 0.5), bevel=0.06, shade=shade)]
    for x in (-size[0] * 0.25, size[0] * 0.25):
        parts.append(box("rope", (0.04, size[1] + 0.02, size[2] + 0.02), (x, 0, size[2] * 0.5)))
    o = join(parts, "bale")
    o.matrix_world = xf(at, (0, 0, yaw))
    return o


def hay_stack():
    """A stack of square hay bales, three below, two on top, one on the peak."""
    parts = [bale((x, 0, 0), R.uniform(-0.06, 0.06), 0.5 + R.uniform(-0.05, 0.05)) for x in (-1.1, 0.0, 1.1)]
    parts += [bale((x, 0.05, 0.5), R.uniform(-0.1, 0.1), 0.58) for x in (-0.55, 0.55)]
    parts.append(bale((0.05, 0, 1.0), 0.15, 0.64))
    return join(parts, "hay_stack")


def flower_tub():
    """Half a barrel full of soil, a mound of leaves and bright flowers."""
    parts = [lathe("plank", [(0, 0), (0.52, 0), (0.6, 0.5), (0.54, 0.5), (0.47, 0.08), (0, 0.08)], (0, 0, 0), 14)]
    for z in (0.12, 0.4):
        parts.append(lathe("iron", [(0.54 + z * 0.15 + 0.012, z - 0.03), (0.54 + z * 0.15 + 0.012, z + 0.03)], (0, 0, 0), 14,
                           shade=0.4))
    parts.append(lathe("soil", [(0.56, 0.42), (0.4, 0.48), (0, 0.5)], (0, 0, 0), 12))
    for k in range(9):
        a = k * 2.4
        parts.append(leaf("leaf", 0.42, 0.22, (math.cos(a) * 0.12, math.sin(a) * 0.12, 0.48), a - math.pi / 2,
                          0.7 + R.uniform(-0.2, 0.2), shade=0.45 + R.uniform(0, 0.15)))
    for k in range(7):
        a = k * 0.9 + 0.3
        rr = 0.18 + (k % 3) * 0.08
        c = (math.cos(a) * rr, math.sin(a) * rr, 0.68 + (k % 2) * 0.1)
        parts.append(cyl("leaf", 0.015, c[2] - 0.45, (c[0], c[1], 0.45), 4, shade=0.4))
        parts.append(lathe("bloom", [(0, -0.02), (0.1, 0.03), (0.06, 0.05), (0, 0.03)], c, 6, shade=0.5, smooth=False))
    return join(parts, "flower_tub")


def wattle_fence():
    """A 3 m wattle hurdle: stakes with hazel rods woven in and out between them (along X, from x = 0)."""
    parts = []
    xs = [0.0, 0.75, 1.5, 2.25, 3.0]
    for i, x in enumerate(xs):
        parts.append(cyl("timber", 0.055, 1.15 + (0.12 if i % 2 else 0.0), (x, 0, -0.1), 6, r2=0.045, shade=0.42))
    for row in range(6):
        z = 0.22 + row * 0.15
        pts = [(x, (0.07 if (i + row) % 2 else -0.07), z + R.uniform(-0.02, 0.02)) for i, x in enumerate(xs)]
        parts.append(tube("plank", pts, 0.035, shade=0.45 + 0.03 * (row % 3)))
    return join(parts, "wattle_fence")


def straw_bale():
    """A single bale by the road, with a pitchfork leaning on it."""
    parts = [bale((0, 0, 0), 0.0, 0.56)]
    parts.append(cyl("timber", 0.025, 1.7, (0.62, -0.1, 0.0), 6, rot=(0, -0.35, 0), shade=0.45))
    for k in (-1, 0, 1):
        parts.append(cyl("iron", 0.012, 0.3, (0.04 + k * 0.0, -0.1 + k * 0.06, 1.55), 4, r2=0.004, rot=(0, -0.35, 0), shade=0.4))
    return join(parts, "straw_bale")


def milepost():
    """A crooked oak post with two arrow boards and a little shingle cap."""
    parts = [cyl("timber", 0.1, 2.1, (0, 0, 0), 7, r2=0.09, rot=(0.04, -0.03, 0), shade=0.45)]
    for z, yaw, ln in ((1.7, 0.25, 0.95), (1.35, math.pi - 0.3, 0.8)):
        d = Vector((math.cos(yaw), math.sin(yaw), 0))
        c = d * (ln * 0.5 + 0.08)
        parts.append(box("plank", (ln, 0.06, 0.24), (c.x, c.y, z), rot=(0, 0, yaw), bevel=0.015, shade=0.55))
        tip = d * (ln + 0.08)
        parts.append(lathe("plank", [(0.17, 0), (0, 0.18)], (tip.x, tip.y, z), 3, rot=(0, math.pi / 2, yaw),
                           shade=0.55, smooth=False, scale=(1, 0.35, 1)))
    parts.append(lathe("roof_wood", [(0.22, 0), (0.0, 0.18)], (0, 0, 2.08), 4, rot=(0, 0, math.pi / 4), smooth=False))
    return join(parts, "milepost")


def cabbage():
    """A garden cabbage: a tight heart in a rosette of broad curled leaves."""
    parts = [lump("leaf", 0.17, (0, 0, 0.16), (1, 1, 0.9), seed=5, shade=0.62, rough=0.08)]
    for k in range(7):
        a = k * 2 * math.pi / 7 + R.uniform(-0.2, 0.2)
        parts.append(leaf("leaf", 0.36, 0.3, (math.cos(a) * 0.05, math.sin(a) * 0.05, 0.08), a - math.pi / 2,
                          0.55 + R.uniform(-0.15, 0.15), shade=0.42 + R.uniform(0, 0.1), curl=0.35))
    return join(parts, "cabbage")


def sunflower():
    """A tall sunflower: a ribbed stalk, big leaves, a heavy nodding head."""
    parts = [cyl("leaf", 0.03, 1.85, (0, 0, 0), 6, r2=0.022, shade=0.45)]
    for z, a in ((0.5, 0.3), (0.85, 2.6), (1.2, 4.6)):
        parts.append(leaf("leaf", 0.36, 0.26, (0, 0, z), a, 1.0, shade=0.48))
    head = (0.12, -0.05, 1.85)
    parts.append(lathe("soil", [(0, 0), (0.17, 0.02), (0.15, 0.06), (0, 0.07)], head, 12, rot=(1.1, 0, 0.2), shade=0.35))
    for k in range(14):
        a = 2 * math.pi * k / 14
        petal = leaf("bloom", 0.17, 0.09, (0, 0, 0), a - math.pi / 2, 0.0, curl=0.1, shade=0.5)
        petal.matrix_world = xf(head, (1.1, 0, 0.2)) @ xf((math.cos(a) * 0.13, math.sin(a) * 0.13, 0.03), (0.15, 0, a - math.pi / 2))
        parts.append(petal)
    return join(parts, "sunflower")


# ------------------------------------------------------------------ Hollowmere: Shepherd's Hold

def pillar_lantern():
    """A squat fieldstone pillar, a capstone, an iron-caged lamp and a slate cap."""
    parts = [box("fieldstone", (0.62, 0.62, 1.35), (0, 0, 0.67), bevel=0.05, shade=0.45),
             box("stone", (0.82, 0.82, 0.16), (0, 0, 1.42), bevel=0.04, shade=0.55),
             box("stone", (0.76, 0.76, 0.12), (0, 0, 0.06), bevel=0.03, shade=0.4)]
    parts += lantern_box((0, 0, 1.5), 0.42, w=0.4)
    parts[-2].data.materials[0] = mat("roof")   # (the hood in slate)
    return join(parts, "pillar_lantern")


def pump_trough():
    """A long stone trough with an iron pump: fluted column, curved handle, spout."""
    parts = [box("stone", (2.0, 0.8, 0.7), (0, 0, 0.35), bevel=0.06, shade=0.45),
             box("water", (1.75, 0.55, 0.04), (0, 0, 0.62))]
    for sy in (-1, 1):
        parts.append(box("stone", (2.0, 0.12, 0.08), (0, sy * 0.34, 0.72), bevel=0.02, shade=0.55))
    parts.append(lathe("iron", [(0.17, 0), (0.15, 0.15), (0.11, 0.2), (0.11, 1.25), (0.15, 1.32), (0.1, 1.42), (0, 1.5)],
                       (1.2, 0, 0), 8, shade=0.4))
    parts.append(tube("iron", [(1.2, -0.08, 1.15), (1.18, -0.35, 1.0), (1.2, -0.25, 0.85)], 0.035, shade=0.4))   # spout
    parts.append(tube("iron", [(1.2, 0.08, 1.35), (1.35, 0.3, 1.55), (1.6, 0.45, 1.45), (1.75, 0.5, 1.25)], 0.03, shade=0.45))
    parts.append(lathe("iron", [(0.05, 0), (0.07, 0.05), (0, 0.12)], (1.75, 0.5, 1.15), 6))
    return join(parts, "pump_trough")


def wool_bales():
    """Fleece bundles tied with rope, piled two and one."""
    parts = []
    for i, (x, z, yaw) in enumerate(((-0.45, 0, 0.1), (0.45, 0, -0.15), (0.0, 0.55, 0.3))):
        parts.append(lump("plaster", 0.5, (x, 0, z + 0.34), (1.0, 0.8, 0.65), seed=10 + i, shade=0.6, rough=0.12))
        parts.append(lathe("rope", [(0.36, -0.02), (0.38, 0.0), (0.36, 0.02)], (x, 0, z + 0.34), 10, rot=(0, math.pi / 2, yaw),
                           scale=(1, 1.15, 1)))
    return join(parts, "wool_bales")


def millstone():
    """An old millstone leaning on a block: grooved face, square eye."""
    parts = [box("fieldstone", (0.7, 0.6, 0.5), (0.4, 0.4, 0.25), bevel=0.05, shade=0.4)]
    st = lathe("stone", [(0, -0.14), (0.85, -0.14), (0.88, 0), (0.85, 0.14), (0, 0.14)], (0, 0, 0), 20, shade=0.5)
    st.matrix_world = xf((0, 0, 0.84), (1.35, 0, 0))
    parts.append(st)
    for k in range(6):
        a = k * math.pi / 3
        g = box("iron", (0.6, 0.05, 0.03), (0, 0, 0), shade=0.25)
        g.matrix_world = xf((0, 0, 0.84), (1.35, 0, 0)) @ xf((math.cos(a) * 0.45, math.sin(a) * 0.45, -0.145), (0, 0, a + 0.4))
        parts.append(g)
    eye = box("timber", (0.22, 0.22, 0.32), (0, 0, 0), shade=0.3)
    eye.matrix_world = xf((0, 0, 0.84), (1.35, 0, 0))
    parts.append(eye)
    return join(parts, "millstone")


def stone_bench():
    parts = [box("fieldstone", (0.4, 0.5, 0.42), (sx * 0.7, 0, 0.21), bevel=0.04, shade=0.42) for sx in (-1, 1)]
    parts.append(box("stone", (2.0, 0.62, 0.16), (0, 0, 0.5), bevel=0.05, shade=0.55))
    return join(parts, "stone_bench")


def log_pile():
    """Split logs stacked in a pyramid, pale cut ends."""
    parts = []
    rows = [(-0.6, 0.0, 0.6), (-0.3, 0.3), (0.0,)]
    for j, row in enumerate(rows):
        for x in row:
            z = 0.2 + j * 0.34
            ln = 1.5 + R.uniform(-0.15, 0.15)
            parts.append(cyl("timber", 0.19, ln, (x, -ln * 0.5, z), 9, rot=(-math.pi / 2, 0, 0), shade=0.42 + R.uniform(0, 0.08)))
            for sy in (-1, 1):
                parts.append(cyl("plank", 0.16, 0.02, (x, sy * ln * 0.5, z), 9, rot=(-math.pi / 2 * sy, 0, 0), shade=0.62))
    return join(parts, "log_pile")


def slate_stack():
    """A pallet of roofing slates, a few leaning beside it."""
    parts = [box("timber", (1.2, 0.12, 0.1), (0, sy * 0.4, 0.05), shade=0.4) for sy in (-1, 0, 1)]
    for k in range(9):
        parts.append(box("roof", (1.1, 0.9, 0.05), (R.uniform(-0.04, 0.04), R.uniform(-0.04, 0.04), 0.13 + k * 0.055),
                         rot=(0, 0, R.uniform(-0.05, 0.05)), shade=0.45 + R.uniform(0, 0.1)))
    for k in range(3):
        parts.append(box("roof", (0.5, 0.04, 0.75), (0.75 + k * 0.05, -0.2 + k * 0.2, 0.36), rot=(0, -0.25, 0.1), shade=0.5))
    return join(parts, "slate_stack")


def drystone_wall():
    """A 3 m dry-stone wall (along X from x = 0): rough stones in courses, a row of upright coping stones."""
    parts = []
    for row in range(4):
        x = R.uniform(-0.1, 0.1)
        while x < 3.0:
            w = R.uniform(0.32, 0.55)
            h = R.uniform(0.2, 0.26)
            parts.append(box("fieldstone", (w, 0.62 - row * 0.06, h), (x + w * 0.5, R.uniform(-0.03, 0.03), 0.12 + row * 0.23),
                             rot=(R.uniform(-0.05, 0.05), R.uniform(-0.06, 0.06), R.uniform(-0.04, 0.04)), bevel=0.04,
                             shade=0.4 + R.uniform(0, 0.15)))
            x += w + 0.01
    x = 0.0
    while x < 3.0:
        parts.append(box("stone", (0.14, 0.5, 0.3), (x + 0.07, 0, 1.08), rot=(0, R.uniform(-0.25, 0.25), 0), bevel=0.03,
                         shade=0.5 + R.uniform(0, 0.1)))
        x += 0.15
    return join(parts, "drystone_wall")


def waystone():
    """A leaning standing stone with notched marks and a lichen collar."""
    parts = [lathe("stone", [(0.4, 0), (0.42, 0.6), (0.32, 1.4), (0.18, 1.75), (0, 1.8)], (0, 0, 0), 6,
                   rot=(0.05, -0.06, 0.3), shade=0.48, smooth=False, scale=(1, 0.6, 1))]
    for k in range(4):
        parts.append(box("iron", (0.2, 0.04, 0.04), (0.0, -0.2, 0.7 + k * 0.18), shade=0.2))
    parts.append(lump("leaf", 0.4, (0, 0, 0.05), (1.2, 0.9, 0.3), seed=21, shade=0.4))
    return join(parts, "waystone")


def hurdle_gate():
    """A wooden sheep hurdle: a frame, three rails, a diagonal brace, between two posts."""
    parts = [cyl("timber", 0.08, 1.3, (sx * 1.0, 0, 0), 7, shade=0.42) for sx in (-1, 1)]
    for z in (0.3, 0.65, 1.0):
        parts.append(box("plank", (1.84, 0.06, 0.13), (0, 0, z), bevel=0.015, shade=0.52))
    for sx in (-1, 0, 1):
        parts.append(box("plank", (0.11, 0.07, 0.95), (sx * 0.85, 0, 0.65), shade=0.48))
    parts.append(box("plank", (1.95, 0.07, 0.11), (0, 0.02, 0.65), rot=(0, 0.36, 0), shade=0.5))
    return join(parts, "hurdle_gate")


def herb_tuft():
    """A clump of herbs: narrow spiky leaves, a few flower spikes."""
    parts = []
    for k in range(10):
        a = k * 2.4
        parts.append(leaf("leaf", 0.35 + R.uniform(0, 0.12), 0.07, (math.cos(a) * 0.04, math.sin(a) * 0.04, 0.0), a, 1.1,
                          shade=0.45 + R.uniform(0, 0.15), curl=0.15))
    for k in range(3):
        a = k * 2.1
        parts.append(cyl("leaf", 0.012, 0.45, (math.cos(a) * 0.06, math.sin(a) * 0.06, 0), 4, rot=(0.2, 0, a)))
        parts.append(cyl("bloom", 0.04, 0.12, (math.cos(a) * 0.15, math.sin(a) * 0.08, 0.42), 5, r2=0.01, rot=(0.2, 0, a)))
    return join(parts, "herb_tuft")


def kale():
    """Curly kale: a short stem and tall frilled leaves."""
    parts = [cyl("leaf", 0.04, 0.25, (0, 0, 0), 6, shade=0.4)]
    for k in range(8):
        a = k * 2 * math.pi / 8 + R.uniform(-0.2, 0.2)
        parts.append(leaf("leaf", 0.5, 0.24, (math.cos(a) * 0.03, math.sin(a) * 0.03, 0.18), a - math.pi / 2,
                          1.0 + R.uniform(-0.2, 0.2), shade=0.38 + R.uniform(0, 0.12), curl=0.45))
    return join(parts, "kale")


# ------------------------------------------------------------------ Emberleaf: Cider Town

def scroll_lantern():
    """A wrought-iron post on a stepped base, a scrolled arm, a copper-hooded lantern hanging from it."""
    parts = [lathe("iron", [(0.3, 0), (0.28, 0.1), (0.16, 0.16), (0.14, 0.36), (0.08, 0.42), (0.07, 3.1), (0.1, 3.16),
                            (0.0, 3.3)], (0, 0, 0), 8, shade=0.4)]
    scroll = [(0, 0, 2.95), (0.3, 0, 3.0), (0.65, 0, 3.0), (0.85, 0, 2.88), (0.82, 0, 2.72), (0.68, 0, 2.7),
              (0.66, 0, 2.82)]
    parts.append(tube("iron", scroll, 0.035, shade=0.42))
    parts.append(tube("iron", [(0.05, 0, 2.6), (0.25, 0, 2.62), (0.42, 0, 2.78), (0.5, 0, 2.98)], 0.025, shade=0.42))
    parts.append(tube("iron", [(0.85, 0, 2.95), (0.85, 0, 2.7), (0.85, 0, 2.55)], 0.018))
    parts += lantern_box((0.85, 0, 2.05), 0.38, hood="copper")
    return join(parts, "scroll_lantern")


def cider_barrels():
    """Three cider barrels on a cradle, two below and one on top, a brass tap in the front one."""
    parts = [box("timber", (0.12, 1.5, 0.14), (sx * 0.45, 0, 0.07), shade=0.4) for sx in (-1, 1)]
    for x, z in ((-0.5, 0.52), (0.5, 0.52), (0.0, 1.35)):
        b = barrel("plank", 0.48, 1.2, (0, 0, 0), shade=0.5 + R.uniform(-0.05, 0.05))
        b.matrix_world = xf((x, -0.6, z), (-math.pi / 2, 0, 0))
        parts.append(b)
    parts.append(cyl("copper", 0.04, 0.2, (-0.5, -0.62, 0.42), 6, rot=(math.pi / 2, 0, 0)))
    parts.append(cyl("copper", 0.025, 0.12, (-0.5, -0.8, 0.42), 6, rot=(math.pi, 0, 0)))
    return join(parts, "cider_barrels")


def crate(at, yaw, shade, apples=True, size=0.7):
    s = size
    parts = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            parts.append(box("timber", (0.07, 0.07, s * 0.7), (sx * (s * 0.5 - 0.035), sy * (s * 0.5 - 0.035), s * 0.35), shade=0.4))
    for z in (0.1, 0.3, 0.5):
        for sy in (-1, 1):
            parts.append(box("plank", (s, 0.04, 0.12), (0, sy * s * 0.5, s * z + 0.04), shade=shade))
            parts.append(box("plank", (0.04, s, 0.12), (sy * s * 0.5, 0, s * z + 0.04), shade=shade + 0.03))
    parts.append(box("plank", (s - 0.06, s - 0.06, 0.04), (0, 0, 0.04), shade=shade - 0.1))
    if apples:
        for k in range(7):
            parts.append(lathe("fruit", [(0, -0.01), (0.075, 0.02), (0.085, 0.07), (0.05, 0.12), (0.0, 0.1)],
                               (R.uniform(-0.2, 0.2) * s / 0.7, R.uniform(-0.2, 0.2) * s / 0.7, s * 0.55 + R.uniform(0, 0.06)), 7,
                               shade=0.45 + R.uniform(0, 0.15)))
    o = join(parts, "crate")
    o.matrix_world = xf(at, (0, 0, yaw))
    return o


def apple_crates():
    """Crates of apples stacked by a door, one tipped with apples spilling."""
    parts = [crate((0, 0, 0), 0.05, 0.5), crate((0.75, 0.05, 0), -0.08, 0.55), crate((0.35, 0.0, 0.5), 0.2, 0.52)]
    for k in range(4):
        parts.append(lathe("fruit", [(0, -0.01), (0.075, 0.02), (0.085, 0.07), (0.05, 0.12), (0.0, 0.1)],
                           (-0.55 + R.uniform(-0.2, 0.2), -0.45 + R.uniform(-0.15, 0.15), 0.0), 7, shade=0.5))
    return join(parts, "apple_crates")


def pumpkin(at, r, shade=0.5, seed=0):
    rr = random.Random(seed)
    parts = [ribbed("cloth", r, r * 1.25, (0, 0, 0), lobes=8, depth=0.16, shade=shade)]
    parts.append(tube("timber", [(0, 0, r * 1.1), (0.02, 0, r * 1.3), (0.08, 0.02, r * 1.42)], r * 0.09, shade=0.4))
    o = join(parts, "pumpkin")
    o.matrix_world = xf(at, (rr.uniform(-0.15, 0.15), rr.uniform(-0.15, 0.15), rr.uniform(0, 6.28)))
    return o


def pumpkin_pile():
    parts = [pumpkin((0, 0, 0), 0.42, 0.5, 1), pumpkin((0.7, 0.2, 0), 0.32, 0.55, 2), pumpkin((-0.55, 0.3, 0), 0.28, 0.45, 3),
             pumpkin((0.25, 0.05, 0.42), 0.26, 0.6, 4), pumpkin((0.35, -0.45, 0), 0.22, 0.5, 5)]
    for k in range(5):
        a = k * 1.3
        parts.append(leaf("leaf", 0.45, 0.35, (math.cos(a) * 0.4, math.sin(a) * 0.4, 0.02), a, 1.45, shade=0.4, curl=0.1))
    return join(parts, "pumpkin_pile")


def brazier():
    """A copper fire bowl on a twisted iron tripod, glowing coals heaped in it."""
    parts = []
    for k in range(3):
        a = k * 2 * math.pi / 3
        parts.append(tube("iron", [(math.cos(a) * 0.55, math.sin(a) * 0.55, 0), (math.cos(a) * 0.42, math.sin(a) * 0.42, 0.4),
                                   (math.cos(a) * 0.36, math.sin(a) * 0.36, 0.8), (math.cos(a) * 0.45, math.sin(a) * 0.45, 0.98)],
                          0.035, shade=0.4))
    parts.append(lathe("copper", [(0.12, 0.72), (0.4, 0.82), (0.55, 1.0), (0.6, 1.08), (0.52, 1.06), (0.36, 0.88), (0, 0.84)],
                       (0, 0, 0), 14, shade=0.5))
    parts.append(lump("glow", 0.38, (0, 0, 0.98), (1.15, 1.15, 0.38), seed=31, shade=0.5, rough=0.25))
    for k in range(6):
        a = k * 1.05
        parts.append(box("timber", (0.4, 0.09, 0.09), (math.cos(a) * 0.12, math.sin(a) * 0.12, 1.12), rot=(0, 0.4, a), shade=0.15))
    return join(parts, "brazier")


def cider_press():
    """A cider press: an oak frame, a big wooden screw, a slatted basket on a stone bed."""
    parts = [box("stone", (1.6, 1.3, 0.3), (0, 0, 0.15), bevel=0.05, shade=0.45)]
    for sx in (-1, 1):
        parts.append(box("timber", (0.22, 0.25, 2.1), (sx * 0.68, 0, 1.2), bevel=0.02, shade=0.45))
    parts.append(box("timber", (1.7, 0.3, 0.3), (0, 0, 2.25), bevel=0.03, shade=0.5))
    parts.append(cyl("plank", 0.1, 1.2, (0, 0, 1.05), 10, shade=0.5))
    for k in range(9):
        parts.append(lathe("plank", [(0.1, 1.15 + k * 0.1), (0.15, 1.19 + k * 0.1), (0.1, 1.23 + k * 0.1)], (0, 0, 0), 10, shade=0.42))
    parts.append(box("timber", (0.9, 0.1, 0.1), (0, 0, 1.1), shade=0.4))
    parts.append(cyl("plank", 0.42, 0.15, (0, 0, 0.92), 14, shade=0.5))
    for k in range(14):
        a = 2 * math.pi * k / 14
        parts.append(box("plank", (0.07, 0.04, 0.6), (math.cos(a) * 0.45, math.sin(a) * 0.45, 0.6), rot=(0, 0, a + math.pi / 2), shade=0.5))
    for z in (0.4, 0.8):
        parts.append(lathe("iron", [(0.48, z - 0.03), (0.48, z + 0.03)], (0, 0, 0), 14, shade=0.38))
    parts.append(lump("fruit", 0.38, (0, 0, 0.82), (1, 1, 0.35), seed=33, shade=0.45))
    return join(parts, "cider_press")


def harvest_banner():
    """A tall pole with a crossbar, a long notched banner and a wreath of leaves at the top."""
    parts = [cyl("timber", 0.08, 4.2, (0, 0, 0), 8, shade=0.45), box("timber", (1.3, 0.1, 0.1), (0, 0, 3.8), shade=0.45)]
    bm = bmesh.new()
    pts = [(-0.55, 3.75), (0.55, 3.75), (0.55, 1.75), (0.0, 2.05), (-0.55, 1.75)]
    vs = [bm.verts.new((x, -0.07 + 0.04 * math.sin(z * 3.0), z)) for x, z in pts]
    bm.faces.new(vs)
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.03)
    parts.append(from_bm(bm, "cloth", 0.55))
    parts.append(box("copper", (0.7, 0.06, 0.45), (0, -0.1, 3.05), bevel=0.02, shade=0.5))
    for k in range(10):
        a = 2 * math.pi * k / 10
        parts.append(leaf("leaf", 0.22, 0.13, (math.cos(a) * 0.25, 0.0, 4.25 + math.sin(a) * 0.25), 0.0, a, shade=0.5, curl=0.1))
    parts.append(lathe("copper", [(0.06, 0), (0.1, 0.1), (0, 0.3)], (0, 0, 4.2), 6, smooth=False))
    return join(parts, "harvest_banner")


def iron_railing():
    """A 3 m low brick wall with a wrought-iron railing and spear finials (along X from x = 0)."""
    parts = [box("brick", (3.0, 0.4, 0.5), (1.5, 0, 0.25), bevel=0.02, shade=0.48),
             box("stone", (3.08, 0.46, 0.08), (1.5, 0, 0.54), bevel=0.02, shade=0.55)]
    for sx in (0.0, 3.0):
        parts.append(box("brick", (0.45, 0.45, 1.25), (sx, 0, 0.62), bevel=0.03, shade=0.5))
        parts.append(lathe("stone", [(0.3, 0), (0.3, 0.08), (0.18, 0.18), (0, 0.24)], (sx, 0, 1.25), 4, rot=(0, 0, math.pi / 4),
                           smooth=False, shade=0.55))
    for z in (0.7, 1.12):
        parts.append(box("iron", (2.6, 0.04, 0.05), (1.5, 0, z), shade=0.38))
    x = 0.4
    while x < 2.65:
        parts.append(box("iron", (0.035, 0.035, 0.7), (x, 0, 0.92), shade=0.38))
        parts.append(lathe("iron", [(0.05, 0), (0, 0.12)], (x, 0, 1.27), 4, smooth=False, shade=0.42))
        x += 0.22
    return join(parts, "iron_railing")


def cider_barrel():
    parts = [barrel("plank", 0.42, 1.05, (0, 0, 0), shade=0.5)]
    parts.append(cyl("plank", 0.36, 0.03, (0, 0, 1.05), 12, shade=0.6))
    parts.append(cyl("copper", 0.07, 0.12, (0.1, 0.05, 1.07), 8))
    return join(parts, "cider_barrel")


def brick_bollard():
    parts = [box("brick", (0.45, 0.45, 0.9), (0, 0, 0.45), bevel=0.03, shade=0.48),
             lathe("stone", [(0.34, 0), (0.34, 0.08), (0.22, 0.2), (0.0, 0.26)], (0, 0, 0.9), 4, rot=(0, 0, math.pi / 4),
                   smooth=False, shade=0.55),
             lathe("iron", [(0.045, 0), (0.045, 0.1), (0.09, 0.12), (0.0, 0.18)], (0, 0, 1.12), 6, shade=0.4)]
    return join(parts, "brick_bollard")


def pumpkin_vine():
    """A pumpkin on its vine with big leaves (garden crop)."""
    parts = [pumpkin((0.1, 0.0, 0), 0.3, 0.5, 9)]
    parts.append(tube("leaf", [(-0.4, -0.2, 0.03), (-0.15, -0.05, 0.06), (0.05, 0.0, 0.32)], 0.025))
    for k in range(4):
        a = k * 1.6 + 0.4
        parts.append(leaf("leaf", 0.42, 0.38, (-0.2 + math.cos(a) * 0.15, -0.1 + math.sin(a) * 0.15, 0.08), a, 1.3, shade=0.42, curl=0.1))
    return join(parts, "pumpkin_vine")


def apple_tree():
    """A small orchard apple tree: a short crooked trunk, a lumpy crown, apples on it."""
    parts = [tube("timber", [(0, 0, 0), (0.08, 0.02, 0.6), (-0.05, 0.05, 1.2), (0.05, 0, 1.6)], 0.13, shade=0.45,
                  taper=lambda t: 1.3 - 0.6 * t)]
    for a in (0.5, 2.6, 4.4):
        parts.append(tube("timber", [(0, 0, 1.3), (math.cos(a) * 0.45, math.sin(a) * 0.45, 1.75), (math.cos(a) * 0.7, math.sin(a) * 0.7, 2.0)],
                          0.06, shade=0.45))
    for k in range(5):
        a = k * 1.3
        parts.append(lump("leaf", 0.75, (math.cos(a) * 0.5, math.sin(a) * 0.5, 2.15 + (k % 2) * 0.35), (1, 1, 0.75), seed=40 + k,
                          shade=0.42 + 0.05 * (k % 3), rough=0.22))
    parts.append(lump("leaf", 0.8, (0, 0, 2.7), (1, 1, 0.8), seed=46, shade=0.58, rough=0.22))
    for k in range(12):
        a = k * 2.4
        rr = 0.95 + R.uniform(-0.1, 0.15)
        parts.append(lathe("fruit", [(0, -0.01), (0.07, 0.02), (0.08, 0.07), (0.05, 0.11), (0.0, 0.1)],
                           (math.cos(a) * rr, math.sin(a) * rr, 1.95 + R.uniform(0, 0.9)), 7, shade=0.5))
    return join(parts, "apple_tree")


# ------------------------------------------------------------------ Glimmerwood: Moonstone Grove

def crystal_lantern():
    """A twisting carved post, its top splitting into three curled prongs that cradle a glowing crystal."""
    parts = [lathe("moonstone", [(0.38, 0), (0.33, 0.18), (0.2, 0.26), (0, 0.28)], (0, 0, 0), 6, smooth=False, shade=0.45)]
    parts.append(tube("timber", [(0, 0, 0.2), (0.06, 0.04, 1.0), (-0.05, 0.02, 1.8), (0.03, -0.03, 2.5), (0, 0, 2.75)], 0.09,
                      shade=0.45, taper=lambda t: 1.2 - 0.4 * t))
    for k in range(3):
        a = k * 2 * math.pi / 3
        d = (math.cos(a), math.sin(a))
        parts.append(tube("timber", [(0, 0, 2.7), (d[0] * 0.22, d[1] * 0.22, 2.85), (d[0] * 0.3, d[1] * 0.3, 3.25),
                                     (d[0] * 0.18, d[1] * 0.18, 3.5), (d[0] * 0.08, d[1] * 0.08, 3.45)], 0.04, shade=0.5,
                          taper=lambda t: 1.1 - 0.6 * t))
    parts.append(gem("lamp", 0.15, 0.62, (0, 0, 2.85), sides=6))   # (lamp: warm in the moonlit night)
    for k in range(3):
        a = k * 2.1 + 0.5
        parts.append(gem("crystal", 0.05, 0.22, (math.cos(a) * 0.3, math.sin(a) * 0.3, 0.22), rot=(0.4 * math.cos(a), 0.4 * math.sin(a), 0)))
    return join(parts, "crystal_lantern")


def glowcap(at, h, r, shade=0.5, tilt=(0, 0)):
    parts = [lathe("moonstone", [(r * 0.28, 0), (r * 0.22, h * 0.5), (r * 0.25, h * 0.92), (0, h)], (0, 0, 0), 8, shade=0.55)]
    parts.append(lathe("roof", [(0, h * 0.82), (r, h * 0.86), (r * 1.02, h * 0.92), (r * 0.7, h * 1.12), (0, h * 1.2)], (0, 0, 0), 12,
                       shade=shade))
    for k in range(5):
        a = k * 1.25
        parts.append(lathe("glow", [(0, 0), (r * 0.12, 0.0), (0, 0.02)], (math.cos(a) * r * 0.55, math.sin(a) * r * 0.55, h * 1.06), 6,
                           rot=(0.5 * math.sin(a), -0.5 * math.cos(a), 0)))
    o = join(parts, "cap")
    o.matrix_world = xf(at, (tilt[0], tilt[1], 0))
    return o


def glowcaps():
    """A cluster of tall glowing mushrooms, teal caps freckled with light."""
    return join([glowcap((0, 0, 0), 1.3, 0.55, 0.5, (0.05, -0.08)), glowcap((0.6, 0.25, 0), 0.85, 0.38, 0.55, (0.15, 0.2)),
                 glowcap((-0.45, 0.35, 0), 0.6, 0.3, 0.45, (-0.2, -0.1)), glowcap((0.2, -0.5, 0), 0.45, 0.22, 0.6, (0.2, 0.0))],
                "glowcaps")


def rune_monolith():
    """A tall moonstone monolith, tapered and bevelled, with glowing runes cut down its face."""
    parts = [lathe("moonstone", [(0.6, 0), (0.62, 0.4), (0.5, 2.6), (0.32, 3.2), (0, 3.4)], (0, 0, 0), 4, rot=(0, 0, math.pi / 4),
                   smooth=False, shade=0.5, scale=(1.0, 0.5, 1.0))]
    for k in range(6):
        z = 0.7 + k * 0.38
        w = 0.32 - k * 0.025
        parts.append(box("glow", (w, 0.04, 0.05), (0, -0.25 + k * 0.01, z)))
        parts.append(box("glow", (0.05, 0.04, 0.22), (R.choice((-1, 1)) * w * 0.4, -0.25 + k * 0.01, z + 0.1)))
    parts.append(lump("leaf", 0.5, (0, 0, 0.02), (1.4, 1.0, 0.25), seed=51, shade=0.45))
    return join(parts, "rune_monolith")


def crystal_cluster():
    """Violet crystals breaking out of a rock."""
    parts = [lump("stone", 0.6, (0, 0, 0.1), (1.2, 1.0, 0.55), seed=52, shade=0.4, sub=1, rough=0.25)]
    for k in range(7):
        a = k * 0.9
        rr = 0.15 + (k % 3) * 0.12
        parts.append(gem("crystal", 0.12 + (k % 2) * 0.06, 0.9 + (k % 3) * 0.45, (math.cos(a) * rr, math.sin(a) * rr, 0.2),
                         rot=(0.45 * math.sin(a) * (k > 0), -0.45 * math.cos(a) * (k > 0), a), shade=0.45 + (k % 3) * 0.05))
    return join(parts, "crystal_cluster")


def chime_arch():
    """Two bent wooden posts meeting in an arch, crystal chimes hanging on threads."""
    parts = []
    for sx in (-1, 1):
        parts.append(tube("timber", [(sx * 1.1, 0, 0), (sx * 1.15, 0, 1.3), (sx * 1.0, 0, 2.3), (sx * 0.5, 0, 2.85), (0, 0, 2.95)], 0.1,
                          shade=0.45, taper=lambda t: 1.2 - 0.3 * t))
        parts.append(lathe("moonstone", [(0.25, 0), (0.22, 0.15), (0, 0.2)], (sx * 1.1, 0, 0), 6, smooth=False))
    for k in range(5):
        x = -0.6 + k * 0.3
        top = 2.82 - abs(x) * 0.25
        ln = 0.35 + (k % 3) * 0.15
        parts.append(cyl("rope", 0.008, ln, (x, 0, top - ln), 3))
        parts.append(gem("crystal", 0.05, 0.3, (x, 0, top - ln - 0.25), rot=(math.pi, 0, 0)))
    return join(parts, "chime_arch")


def root_bench():
    """A bench of a split log on arching root legs."""
    parts = []
    for sx in (-1, 1):
        parts.append(tube("timber", [(sx * 0.75, -0.3, 0), (sx * 0.65, -0.1, 0.3), (sx * 0.7, 0.0, 0.42), (sx * 0.65, 0.1, 0.3),
                                     (sx * 0.75, 0.3, 0)], 0.08, shade=0.42))
    log = lathe("timber", [(0, 0), (0.25, 0), (0.25, 1.9), (0, 1.9)], (0, 0, 0), 10, shade=0.5)
    log.matrix_world = xf((-0.95, 0, 0.5), (0, math.pi / 2, 0), (1, 1, 1)) @ Matrix.Diagonal((1, 0.75, 1, 1))
    parts.append(log)
    parts.append(box("plank", (1.9, 0.46, 0.04), (0, 0, 0.66), shade=0.6))
    return join(parts, "root_bench")


def star_planter():
    """A moonstone bowl on a short foot, full of glowing star-shaped flowers."""
    parts = [lathe("moonstone", [(0.25, 0), (0.18, 0.2), (0.25, 0.32), (0.6, 0.5), (0.7, 0.68), (0.62, 0.68), (0.5, 0.56), (0, 0.56)],
                   (0, 0, 0), 12, shade=0.5)]
    parts.append(lathe("soil", [(0.6, 0.62), (0.3, 0.66), (0, 0.68)], (0, 0, 0), 10))
    for k in range(8):
        a = k * 2.4
        parts.append(leaf("leaf", 0.3, 0.12, (math.cos(a) * 0.15, math.sin(a) * 0.15, 0.64), a, 1.0, shade=0.45))
    for k in range(6):
        a = k * 1.05 + 0.2
        c = (math.cos(a) * 0.3, math.sin(a) * 0.3, 0.95 + (k % 2) * 0.12)
        parts.append(cyl("leaf", 0.012, c[2] - 0.62, (c[0] * 0.6, c[1] * 0.6, 0.62), 4))
        parts.append(lathe("glow", [(0, -0.03), (0.12, 0.0), (0, 0.03)], c, 5, smooth=False))
    return join(parts, "star_planter")


def root_fence():
    """A 3 m fence of twisted roots looping between carved posts (along X from x = 0)."""
    parts = [tube("timber", [(x, 0, -0.1), (x + 0.03, 0.02, 0.6), (x, 0, 1.2)], 0.08, shade=0.42, taper=lambda t: 1.2 - 0.4 * t)
             for x in (0.0, 1.5, 3.0)]
    for x in (0.0, 1.5, 3.0):
        parts.append(gem("crystal", 0.05, 0.18, (x, 0, 1.18)))
    for row, (z0, amp) in enumerate(((0.45, 0.18), (0.85, 0.14))):
        pts = [(i * 0.25, 0.05 * math.sin(i * 1.7 + row), z0 + amp * math.sin(i * 0.9 + row * 1.5)) for i in range(13)]
        parts.append(tube("timber", pts, 0.045, shade=0.48 + 0.04 * row))
    return join(parts, "root_fence")


def path_crystal():
    """A small path light: a glowing crystal set in a moonstone cup."""
    parts = [lathe("moonstone", [(0.22, 0), (0.25, 0.1), (0.18, 0.28), (0.1, 0.3), (0, 0.3)], (0, 0, 0), 6, smooth=False, shade=0.48),
             gem("glow", 0.08, 0.45, (0, 0, 0.26)), gem("crystal", 0.04, 0.2, (0.08, 0.04, 0.26), rot=(0.4, 0.3, 0))]
    return join(parts, "path_crystal")


def rune_marker():
    """A low rounded marker stone with one glowing rune."""
    parts = [lathe("moonstone", [(0.32, 0), (0.34, 0.3), (0.26, 0.62), (0.0, 0.72)], (0, 0, 0), 8, smooth=False, shade=0.48,
                   scale=(1, 0.65, 1)),
             box("glow", (0.06, 0.04, 0.3), (0, -0.21, 0.36)), box("glow", (0.22, 0.04, 0.05), (0, -0.21, 0.42))]
    return join(parts, "rune_marker")


def moonflower():
    """A moonflower: a slender stalk, a few leaves, a pale glowing bell bloom nodding down."""
    parts = [tube("leaf", [(0, 0, 0), (0.05, 0, 0.5), (0.1, 0.0, 0.8), (0.2, 0, 0.88)], 0.018)]
    for k in range(3):
        parts.append(leaf("leaf", 0.3, 0.14, (0, 0, 0.1 + k * 0.12), k * 2.1, 1.1, shade=0.45))
    parts.append(lathe("glow", [(0, 0), (0.05, -0.03), (0.11, -0.15), (0.14, -0.24), (0.1, -0.22), (0.04, -0.1), (0, -0.08)],
                       (0.2, 0, 0.88), 6, shade=0.6, smooth=False))
    return join(parts, "moonflower")


def glowcap_small():
    """A garden glowcap: two small mushrooms."""
    return join([glowcap((0, 0, 0), 0.35, 0.18, 0.5, (0.1, 0)), glowcap((0.18, 0.1, 0), 0.22, 0.12, 0.6, (-0.15, 0.1))],
                "glowcap_small")


PIECES = [
    crook_lantern, hay_cart, scarecrow, trough_wood, grain_sacks, hay_stack, flower_tub, wattle_fence, straw_bale, milepost,
    cabbage, sunflower,
    pillar_lantern, pump_trough, wool_bales, millstone, stone_bench, log_pile, slate_stack, drystone_wall, waystone, hurdle_gate,
    herb_tuft, kale,
    scroll_lantern, cider_barrels, apple_crates, pumpkin_pile, brazier, cider_press, harvest_banner, iron_railing, cider_barrel,
    brick_bollard, pumpkin_vine, apple_tree,
    crystal_lantern, glowcaps, rune_monolith, crystal_cluster, chime_arch, root_bench, star_planter, root_fence, path_crystal,
    rune_marker, moonflower, glowcap_small,
]


def main():
    only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for fn in PIECES:
        if only and fn.__name__ not in only:
            continue
        clear()
        export(fn(), fn.__name__)


if __name__ == "__main__":
    main()
