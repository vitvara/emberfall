"""Roadside props: border stones, fence segment, signpost, lamp post. Low poly; the painted textures
(art/tex/props.py) carry the detail.

Run:  blender -b --python-exit-code 1 -P art/models/props.py
Writes assets/env/props/<name>.glb (origin at the base, +Y up, metres) and art/out/props_preview.png.

Scale: the hero is about 1.8 m tall. Props are chunky (stylised fantasy): fence 1.2 m, signpost 2.6 m,
lamp post 3.4 m.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "tex"))
import painter as P  # noqa: E402
import props as TEX  # noqa: E402

OUT = os.path.join(P.ROOT, "assets", "env", "props")
TEXDIR = os.path.join(OUT, "tex")
TEX_METRES = {"wood": 1.2, "wood_dark": 1.0, "stone": 1.0, "iron": 0.6}   # how many metres one tile covers


def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)


_mats = {}


def mat(name, glow=None):
    if name in _mats:
        return _mats[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    if glow is not None:
        bsdf.inputs["Base Color"].default_value = (*glow, 1.0)
        bsdf.inputs["Emission Color"].default_value = (*glow, 1.0)
        bsdf.inputs["Emission Strength"].default_value = 4.0
    else:
        img = bpy.data.images.load(os.path.join(TEXDIR, name + "_alb.png"))
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        nimg = bpy.data.images.load(os.path.join(TEXDIR, name + "_nrm.png"))
        nimg.colorspace_settings.name = "Non-Color"
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = nimg
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        bsdf.inputs["Roughness"].default_value = 0.9 if name != "iron" else 0.55
        bsdf.inputs["Metallic"].default_value = 0.0 if name != "iron" else 0.5
    _mats[name] = m
    return m


def box_uv(obj, metres):
    """Project each face onto its dominant plane, the object's longest axis along V (the wood grain)."""
    me = obj.data
    dims = [max(v.co[i] for v in me.vertices) - min(v.co[i] for v in me.vertices) for i in range(3)]
    longest = dims.index(max(dims))
    uv = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        n = poly.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        a, b = [i for i in range(3) if i != ax]
        if longest == a:
            a, b = b, a
        for li in poly.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            uv.data[li].uv = (co[a] / metres, co[b] / metres)


def part(bm_fn, material, xf=Matrix(), metres=None):
    """A mesh object made by bm_fn(bmesh), transformed, UV-projected and given a material."""
    me = bpy.data.meshes.new("part")
    bm = bmesh.new()
    bm_fn(bm)
    bm.transform(xf)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new("part", me)
    bpy.context.collection.objects.link(obj)
    me.materials.append(mat(material) if isinstance(material, str) else material)
    if isinstance(material, str):
        box_uv(obj, metres or TEX_METRES[material])
    return obj


def cube(sx, sy, sz):
    return lambda bm: bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Diagonal((sx, sy, sz, 1.0)))


def post(w, h, point=0.0):
    """A square post standing on the ground (z up), optionally with a pointed (pyramid) top."""
    def f(bm):
        bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((0, 0, h / 2)) @ Matrix.Diagonal((w, w, h, 1.0)))
        if point > 0:
            top = [f for f in bm.faces if f.calc_center_median().z > h - 1e-4][0]
            res = bmesh.ops.poke(bm, faces=[top])
            res["verts"][0].co.z = h + point
    return f


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active
    o.name = name
    return o


def export(obj, name):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), use_selection=True,
                              export_format="GLB", export_yup=True, export_apply=True,
                              export_image_format="NONE")   # (textures: assets/env/*/tex, set up by the game)


# ------------------------------------------------------------------ props

def border_stone(seed):
    rnd = random.Random(seed)

    def f(bm):
        bmesh.ops.create_icosphere(bm, subdivisions=2, radius=0.5)
        for v in bm.verts:
            d = 1.0 + 0.16 * math.sin(v.co.x * 7 + seed) * math.cos(v.co.y * 5 - seed) + rnd.uniform(-0.05, 0.05)
            v.co *= d
            if v.co.z < -0.15:
                v.co.z = -0.15   # flat bottom, sunk into the ground
        bmesh.ops.translate(bm, verts=bm.verts, vec=(0, 0, 0.12))
    s = (rnd.uniform(0.6, 0.85), rnd.uniform(0.45, 0.6), rnd.uniform(0.38, 0.55))
    o = part(f, "stone", Matrix.Diagonal((*s, 1.0)))
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def fence():
    """One 3 m segment along +X from x=0: two posts, two sagging rails."""
    objs = []
    for x, tilt in ((0.0, 0.03), (3.0, -0.04)):
        objs.append(part(post(0.17, 1.2, 0.1), "wood_dark", Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(tilt, 4, "Y")))
    for z, sag in ((0.5, 0.02), (0.98, -0.03)):
        objs.append(part(cube(3.25, 0.09, 0.15), "wood",
                         Matrix.Translation((1.5, 0.1, z)) @ Matrix.Rotation(sag, 4, "Y")))
    return join(objs, "fence")


def signpost():
    objs = [part(post(0.16, 2.6, 0.12), "wood_dark")]

    def arrow(bm):
        # a flat board with a pointed end, 1 m long
        pts = [(-0.45, -0.12), (0.35, -0.12), (0.5, 0.0), (0.35, 0.12), (-0.45, 0.12)]
        verts = [bm.verts.new((x, -0.03, y)) for x, y in pts] + [bm.verts.new((x, 0.03, y)) for x, y in pts]
        n = len(pts)
        bm.faces.new(verts[:n][::-1])
        bm.faces.new(verts[n:])
        for i in range(n):
            j = (i + 1) % n
            bm.faces.new([verts[i], verts[j], verts[n + j], verts[n + i]])
    objs.append(part(arrow, "wood", Matrix.Translation((0.35, 0.1, 2.2)) @ Matrix.Rotation(0.06, 4, "Y")))
    objs.append(part(arrow, "wood", Matrix.Translation((-0.3, -0.1, 1.85)) @ Matrix.Rotation(math.pi + 0.5, 4, "Z")
                     @ Matrix.Rotation(-0.05, 4, "Y")))
    return join(objs, "signpost")


def lamp_post():
    objs = [part(post(0.2, 3.4, 0.0), "wood_dark")]
    objs.append(part(cube(0.28, 0.28, 0.12), "wood_dark", Matrix.Translation((0, 0, 3.4))))              # cap
    objs.append(part(cube(0.95, 0.12, 0.12), "wood_dark", Matrix.Translation((0.45, 0, 3.2))))          # arm
    objs.append(part(cube(0.62, 0.09, 0.09), "wood_dark",
                     Matrix.Translation((0.25, 0, 2.95)) @ Matrix.Rotation(0.75, 4, "Y")))             # brace
    lx, lz = 0.82, 2.75
    objs.append(part(cube(0.04, 0.04, 0.22), "iron", Matrix.Translation((lx, 0, lz + 0.33))))            # hook
    objs.append(part(cube(0.34, 0.34, 0.06), "iron", Matrix.Translation((lx, 0, lz + 0.22))))            # roof
    objs.append(part(post(0.3, 0.12, 0.12), "iron", Matrix.Translation((lx, 0, lz + 0.25))))             # pointed top
    objs.append(part(cube(0.3, 0.3, 0.05), "iron", Matrix.Translation((lx, 0, lz - 0.2))))               # base
    for sx in (-1, 1):
        for sy in (-1, 1):
            objs.append(part(cube(0.04, 0.04, 0.42), "iron", Matrix.Translation((lx + sx * 0.13, sy * 0.13, lz))))
    objs.append(part(cube(0.22, 0.22, 0.36), mat("glow", glow=(1.0, 0.62, 0.25)), Matrix.Translation((lx, 0, lz))))
    return join(objs, "lamp_post")


# ------------------------------------------------------------------ preview

def preview(objs):
    """Line the props up next to a 1.8 m stand-in hero and render a quick image to art/out/."""
    for i, o in enumerate(objs):
        o.location = (i * 1.9 - 4, 0, 0)
    hero = part(cube(0.5, 0.3, 1.8), mat("glow", glow=(0.3, 0.4, 0.9)), Matrix.Translation((-5.6, 0, 0.9)))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    bpy.context.collection.objects.link(cam)
    cam.location = (0.5, -15, 2.2)
    cam.rotation_euler = (math.radians(84), 0, 0)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.5
    sun.rotation_euler = (math.radians(50), math.radians(-20), math.radians(30))
    bpy.context.collection.objects.link(sun)
    sc = bpy.context.scene
    sc.camera = cam
    sc.render.engine = "BLENDER_EEVEE_NEXT" if "BLENDER_EEVEE_NEXT" in \
        [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE"
    sc.render.resolution_x, sc.render.resolution_y = 900, 420
    sc.world = bpy.data.worlds.new("w")
    sc.world.color = (0.5, 0.6, 0.7)
    sc.render.filepath = os.path.join(P.ROOT, "art", "out", "props_preview.png")
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(hero)


def main():
    TEX.build()
    os.makedirs(OUT, exist_ok=True)
    clear()
    made = []
    for i in range(3):
        o = border_stone(i + 1)
        o.name = "border_stone_%d" % (i + 1)
        made.append(o)
    made += [fence(), signpost(), lamp_post()]
    for o in made:
        export(o, o.name)
        print("wrote", o.name)
    preview(made)


main()
