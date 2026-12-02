"""Grey wolf body (A1.8): the Wolf.gltf mesh of the glTF animal pack, MESH ONLY (its own armature and clips are dropped),
reshaped and decimated, then skinned by quadruped.py on our own rig. quadruped.py calls build(kind, cfg).

Source: Wolf.gltf inside ~/Downloads/glTF-*.zip (see reports/a0_pack_search.md), read straight from the zip into a temp
dir, never copied into the repo. Licence of the pack is UNCONFIRMED (the glb that is built is git-ignored for that reason).

Raw glTF frame: head -Y, up Z (same as ours), x symmetric, nose y -2.56, ears z 2.67, tail tip y +2.99, feet z 0.
Reshape (raw units): legs stretched longer (lean, leggy), torso slimmed a little. Then: the pack's tiny eye polygons
become the Grey fur slot and two flat amber eye gems are added (octahedra, not balls), plus two upper fangs; the body
is decimated (X-symmetric) to cfg["src"]["tris"], scaled to metres, feet on z = 0, slit at the mouth, smart-UV'd.
Material slots: Grey (all coat, merged Main + Main_Light), Pink (nose), Teeth (fangs), Eye, Mouth (lining).
"""
import glob
import math
import os
import tempfile
import zipfile

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

LEG_STRETCH = 1.2          # legs longer by this factor (raw z < Z_BELLY, blended in over BLEND)
Z_BELLY, BLEND = 1.45, 0.5
NOSE_Y = -2.35             # raw y: faces of the pack's Nose material in front of this are the nose pad
SLIM = 0.9                 # torso width factor (x), blended off towards the head and the tail


def _smooth(x, e0, e1):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def _load(args):
    src = args[args.index("--src") + 1] if "--src" in args else None
    if src is None:
        zips = sorted(glob.glob(os.path.expanduser("~/Downloads/glTF-*.zip")))
        if not zips:
            raise SystemExit("no source: pass --src <Wolf.gltf or glTF zip>")
        src = zips[-1]
    if src.endswith(".zip"):
        tmp = tempfile.mkdtemp(prefix="wolf_")
        with zipfile.ZipFile(src) as z:
            z.extract("glTF/Wolf.gltf", tmp)
        src = os.path.join(tmp, "glTF", "Wolf.gltf")
    bpy.ops.import_scene.gltf(filepath=src)
    ob = bpy.data.objects["Wolf"]
    for o in list(bpy.data.objects):                          # armature + the bone-shape icosphere
        if o is not ob:
            bpy.data.objects.remove(o, do_unlink=True)
    ob.modifiers.clear()
    ob.parent = None
    ob.vertex_groups.clear()
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def _tri(parts, mat, *vs):
    parts.setdefault(mat, []).append(vs)


def _gem(parts, cen, nrm, t, k):
    """Flat octahedron eye gem set into the face, `t` = forward direction along the surface."""
    u = nrm.cross(t).normalized()
    e = [cen + nrm * 0.012 * k, cen + t * 0.03 * k, cen + u * 0.014 * k, cen - t * 0.024 * k, cen - u * 0.014 * k,
         cen - nrm * 0.008 * k]
    ring = [e[1], e[2], e[3], e[4]]
    for i in range(4):
        a, b = ring[i], ring[(i + 1) % 4]
        _tri(parts, "Eye", e[0], a, b)
        _tri(parts, "Eye", e[5], b, a)


def build(kind, cfg, args):
    S = cfg["src"]
    ob = _load(args)
    ob.name = kind
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-4)       # the glTF splits every flat face's vertices
    old = [m.name for m in me.materials]
    # leggy + lean (raw units)
    for v in bm.verts:
        w = 1.0 - _smooth(v.co.z, Z_BELLY - BLEND, Z_BELLY)
        v.co.z = Z_BELLY - (Z_BELLY - v.co.z) * (1 + (LEG_STRETCH - 1) * w)
        torso = _smooth(v.co.y, -1.7, -1.0) * (1 - _smooth(v.co.y, 0.9, 1.5))
        v.co.x *= 1 - (1 - SLIM) * torso * _smooth(v.co.z, 0.9, 1.6)
    # eyes: remember where the pack's black eye polygons sit, then fold them into the coat
    eyes = {}
    for f in bm.faces:
        if old[f.material_index] == "Eyes_Black":
            c = f.calc_center_median()
            eyes.setdefault(1 if c.x > 0 else -1, []).append((c, f.normal.copy()))
    slot = {"Main": 0, "Main_Light": 0, "Nose": 0, "Eyes_Black": 0}
    for f in bm.faces:              # the pack's dark "Nose" colour also covers back, ears and paws: only the tip is the nose pad
        nm = old[f.material_index]
        f.material_index = 1 if nm == "Nose" and f.calc_center_median().y < NOSE_Y else slot[nm]
    bm.to_mesh(me)
    bm.free()
    me.materials.clear()
    for nm in ("Grey", "Pink", "Teeth", "Eye"):
        mat = bpy.data.materials.new("%s_%s" % (kind, nm.lower()))
        mat.diffuse_color = (*cfg["colors"][nm], 1)
        mat.roughness = 0.9
        me.materials.append(mat)
    # decimate the body (symmetric) so body + parts land on the budget
    tris_now = sum(len(p.vertices) - 2 for p in me.polygons)
    mod = ob.modifiers.new("dec", "DECIMATE")
    mod.ratio = min(1.0, (S["tris"] - 120) / tris_now)
    mod.use_symmetry = True
    mod.symmetry_axis = "X"
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    # metres, feet on z = 0 (eye samples ride the same transform)
    zmin = min(v.co.z for v in me.vertices)
    M = Matrix.Scale(S["scale"], 4) @ Matrix.Translation((0, 0, -zmin))
    me.transform(M)
    parts = {}
    bm = bmesh.new()
    bm.from_mesh(me)
    bvh = BVHTree.FromBMesh(bm)
    for sx, lst in eyes.items():
        c = sum((M @ p for p, _n in lst), Vector()) / len(lst)
        hit = bvh.ray_cast(Vector((sx * 2.0, c.y, c.z)), Vector((-sx, 0, 0)))
        if hit[0] is None:
            continue
        t = Vector((0, -1, -0.25)).normalized()
        _gem(parts, hit[0] - hit[1] * 0.004, hit[1], (t - hit[1] * t.dot(hit[1])).normalized(), S.get("eye", 1.0))
    # fangs: two upper canines at the lip line, tapered square prisms
    tip = min(me.vertices, key=lambda v: v.co.y).co.copy()
    J = cfg["rig"]["jaw"]
    zl = J["mouth"][1] + (J["mouth"][0] - J["mouth"][1]) * 0.0
    for sx in (1, -1):
        s = Vector((sx * 0.032, tip.y + 0.115, zl + 0.012))
        top = [s + Vector((dx * 0.008, dy * 0.007, 0)) for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        bot = [s + Vector((dx * 0.003, dy * 0.003 - 0.006, -0.036)) for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        parts.setdefault("Teeth", []).append(tuple(bot))
        for i in range(4):
            parts["Teeth"].append((top[i], top[(i + 1) % 4], bot[(i + 1) % 4], bot[i]))
    bm.free()
    if parts:
        idx = {"Grey": 0, "Pink": 1, "Teeth": 2, "Eye": 3}
        xm = bmesh.new()
        xm.from_mesh(me)
        for nm, faces in parts.items():
            for poly in faces:
                f = xm.faces.new([xm.verts.new(p) for p in poly])
                f.material_index = idx[nm]
        xm.to_mesh(me)
        xm.free()
    # mouth lining + slit (same as the rat)
    import quadruped
    names_mouth = bpy.data.materials.new("%s_mouth" % kind)
    names_mouth.diffuse_color = (*cfg["colors"]["Mouth"], 1)
    me.materials.append(names_mouth)
    quadruped.cut_mouth(ob, J, len(me.materials) - 1)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob
