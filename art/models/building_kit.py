"""Building detail kit: the hand-made-looking parts that code snaps onto generated buildings
(scripts/procgen/building_gen.gd). WoW style: chunky, oversized, few parts, no fine detail; the tone
textures (art/tex/building.py) carry the surface.

Run:  blender -b --python-exit-code 1 -P art/models/building_kit.py
Writes assets/env/building/<piece>.glb.

Conventions: metres; the hero is 1.8 m; doors are 1.7 × 2.8 m. Blender Z is up and the wall surface
is the plane y = 0, with the part standing out toward -Y (which becomes +Z, "outward", in Godot).
Material slots are named after the game's material keys (plaster, timber, stone, roof, plank, iron,
glow): the game swaps in the settlement's palette material for each, so no textures ship in the glb.
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "env", "building")
TILE = {"plaster": 3.0, "timber": 2.0, "stone": 2.4, "roof": 2.0, "plank": 1.2, "iron": 1.0, "glow": 1.0}
DOOR_W = 1.7
DOOR_H = 2.8


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    return m


def box_uv(obj, metres, grain_axis=None):
    """Project each face onto its dominant plane; U runs along the part's longest axis (wood grain)."""
    me = obj.data
    dims = [max(v.co[i] for v in me.vertices) - min(v.co[i] for v in me.vertices) for i in range(3)]
    longest = grain_axis if grain_axis is not None else dims.index(max(dims))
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


def obj_from(bm, material, grain_axis=None):
    me = bpy.data.meshes.new(material)
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(material, me)
    bpy.context.collection.objects.link(o)
    me.materials.append(mat(material))
    box_uv(o, TILE[material], grain_axis)
    return o


def box(material, size, at, rot_z=0.0, rot_x=0.0, bevel=0.0, grain_axis=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((*size, 1.0)))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES")
    bm.transform(Matrix.Translation(at) @ Matrix.Rotation(rot_z, 4, "Z") @ Matrix.Rotation(rot_x, 4, "X"))
    return obj_from(bm, material, grain_axis)


def prism(material, pts_xz, y0, y1, grain_axis=None):
    """Extrude a polygon drawn in the wall plane (x, z) from y0 to y1."""
    bm = bmesh.new()
    vs = [bm.verts.new((x, y0, z)) for x, z in pts_xz]
    f = bm.faces.new(vs)
    ext = bmesh.ops.extrude_face_region(bm, geom=[f])
    moved = [e for e in ext["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, verts=moved, vec=(0, y1 - y0, 0))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return obj_from(bm, material, grain_axis)


def arch(w, h_straight, segs=10, grow=0.0):
    """Outline of an opening with a round top: (x, z) points, counter-clockwise from bottom right."""
    r = w * 0.5 + grow
    pts = [(r, -grow), (r, h_straight)]
    for k in range(1, segs):
        a = math.pi * k / segs
        pts.append((math.cos(a) * r, h_straight + math.sin(a) * r))
    pts += [(-r, h_straight), (-r, -grow)]
    return pts


def ring(material, inner, outer, y0, y1):
    """A frame between two matching open polylines (e.g. an arch and the same arch grown)."""
    parts = []
    for i in range(len(inner) - 1):
        quad = [inner[i], inner[i + 1], outer[i + 1], outer[i]]
        parts.append(prism(material, quad, y0, y1))
    return parts


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.001)
    bpy.ops.object.mode_set(mode="OBJECT")
    return o


def export(obj, name):
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), use_selection=True,
                              export_format="GLB", export_yup=True, export_apply=True,
                              export_image_format="NONE", export_materials="EXPORT")
    print("exported", name, len(obj.data.polygons), "faces")


# ------------------------------------------------------------------ pieces

def door_arch():
    """Plank door with a round top in a chunky timber frame, two iron straps, a ring pull, stone sill."""
    hs = DOOR_H - DOOR_W * 0.5
    parts = [prism("plank", arch(DOOR_W, hs), -0.02, -0.1, grain_axis=2)]
    inner = arch(DOOR_W, hs, grow=0.0)
    outer = arch(DOOR_W, hs, grow=0.26)
    parts += ring("timber", inner, outer, 0.02, -0.22)
    for z in (0.55, 1.85):
        parts.append(box("iron", (DOOR_W - 0.1, 0.05, 0.13), (0, -0.12, z), bevel=0.015))
        for x in (-0.55, 0.0, 0.55):
            parts.append(box("iron", (0.07, 0.04, 0.07), (x, -0.15, z)))   # chunky rivets
    bpy.ops.mesh.primitive_torus_add(major_radius=0.11, minor_radius=0.028, major_segments=10, minor_segments=5,
                                     location=(0.52, -0.16, 1.15), rotation=(math.pi / 2, 0, 0))
    t = bpy.context.active_object
    t.data.materials.append(mat("iron"))
    box_uv(t, TILE["iron"])
    parts.append(t)
    parts.append(box("stone", (DOOR_W + 0.7, 0.55, 0.16), (0, -0.2, -0.04), bevel=0.04))
    return join(parts, "door_arch")


def window_shutter():
    """Square window: chunky frame, glowing panes with a cross, a fat sill and lintel, open shutters."""
    w, h = 1.1, 1.3
    parts = [box("glow", (w, 0.04, h), (0, -0.03, 0))]
    t = 0.17
    for sx in (-1, 1):
        parts.append(box("timber", (t, 0.2, h + t), (sx * (w + t) * 0.5, -0.08, 0), bevel=0.02, grain_axis=2))
    parts.append(box("timber", (w + 0.62, 0.3, 0.24), (0, -0.12, h * 0.5 + 0.12), bevel=0.03))   # lintel
    parts.append(box("timber", (w + 0.5, 0.38, 0.13), (0, -0.17, -h * 0.5 - 0.08), bevel=0.03))  # sill
    parts.append(box("timber", (0.08, 0.1, h), (0, -0.07, 0), grain_axis=2))
    parts.append(box("timber", (w, 0.1, 0.08), (0, -0.07, 0.08)))
    for sx in (-1, 1):   # shutters folded back against the wall, a little open
        hinge = Vector((sx * (w * 0.5 + t), -0.05, 0))
        ang = math.radians(18)
        d = Vector((sx * math.cos(ang), -math.sin(ang), 0))
        c = hinge + d * 0.3
        parts.append(box("plank", (0.58, 0.06, h + 0.06), tuple(c), rot_z=sx * ang, grain_axis=2))
    return join(parts, "window_shutter")


def window_arch():
    """Tall stone window with a round head and a keystone, glowing panes with a lead bar."""
    w, hs = 1.0, 0.95
    parts = [prism("glow", arch(w, hs), -0.0, -0.04)]
    parts += ring("stone", arch(w, hs), arch(w, hs, grow=0.24), 0.02, -0.18)
    parts.append(box("stone", (0.3, 0.24, 0.38), (0, -0.12, hs + w * 0.5 + 0.12), bevel=0.04))   # keystone
    parts.append(box("stone", (w + 0.7, 0.36, 0.16), (0, -0.16, -0.1), bevel=0.04))              # sill
    parts.append(box("iron", (0.06, 0.06, hs + w * 0.5), (0, -0.05, (hs + w * 0.5) * 0.5)))
    parts.append(box("iron", (w, 0.06, 0.06), (0, -0.05, hs * 0.6)))
    return join(parts, "window_arch")


def chimney_cap():
    """Top of a chimney stack (origin = top centre of a 1.1 m stack): a fat corbel, a flared crown,
    a sooty opening and one clay pot."""
    parts = [box("stone", (1.36, 1.36, 0.24), (0, 0, 0.12), bevel=0.05),
             box("stone", (1.12, 1.12, 0.42), (0, 0, 0.45), bevel=0.03),
             box("stone", (1.32, 1.32, 0.16), (0, 0, 0.74), bevel=0.05),
             box("iron", (0.8, 0.8, 0.04), (0, 0, 0.83))]
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.2, depth=0.42, location=(0.2, 0.15, 1.0))
    pot = bpy.context.active_object
    pot.data.materials.append(mat("roof"))
    box_uv(pot, TILE["roof"])
    parts.append(pot)
    bpy.ops.mesh.primitive_cylinder_add(vertices=8, radius=0.25, depth=0.1, location=(0.2, 0.15, 1.2))
    lip = bpy.context.active_object
    lip.data.materials.append(mat("roof"))
    box_uv(lip, TILE["roof"])
    parts.append(lip)
    return join(parts, "chimney_cap")


def sign():
    """Inn sign on a wall bracket (origin = where the bracket meets the wall); the board hangs
    edge-on to the wall so it reads from up and down the street."""
    parts = [box("iron", (0.09, 1.25, 0.09), (0, -0.62, 0)),
             box("iron", (0.07, 0.07, 0.95), (0, -0.4, -0.38), rot_x=math.radians(-50)),
             box("iron", (0.18, 0.06, 0.3), (0, -0.02, -0.25))]
    for y in (-0.38, -1.05):
        parts.append(box("iron", (0.04, 0.04, 0.22), (0, y, -0.14)))
    parts.append(box("plank", (0.08, 0.95, 0.68), (0, -0.72, -0.62), bevel=0.02, grain_axis=1))
    parts.append(box("timber", (0.11, 1.05, 0.1), (0, -0.72, -0.25)))
    parts.append(box("timber", (0.11, 1.05, 0.1), (0, -0.72, -0.98)))
    return join(parts, "sign")


PIECES = [door_arch, window_shutter, window_arch, chimney_cap, sign]


def main():
    for fn in PIECES:
        clear()
        export(fn(), fn.__name__)


main()
