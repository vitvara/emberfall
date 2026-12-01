"""Re-theme the Quaternius 'Monster Pack Animated' (Bat, Dragon, Skeleton, Slime) to the Emberfall look.

Run:  blender -b -P art/models/monsters_retex.py
In : assets/models/quaternius/monsters/_src/Blend/*.blend  (unzip of the pack, git-ignored)
Out: assets/models/quaternius/monsters/<Name>.glb  (meshes, rig and all actions kept)

The pack uses flat material colours (Skeleton/Slime have no UVs at all), so instead of a texture we
paint per-corner vertex colours from a >=20-colour dull palette per monster: a ramp per material
(back lighter, belly darker, edges/crevices dark, noise patches, dirt near the bottom), and replace
the materials with matte, no-specular ones reading the colour attribute. Geometry/weights untouched.
"""
import bpy, bmesh, math, os, sys
from mathutils import Vector, noise

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = f"{ROOT}/assets/models/quaternius/monsters/_src/Blend"
OUT = f"{ROOT}/assets/models/quaternius/monsters"

def H(h):
    h = h.lstrip("#"); return tuple(int(h[i:i+2], 16) / 255 for i in (0, 2, 4))
def lin(c): return tuple((x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4) for x in c)

# material -> ramp of dull colours, dark -> light (sRGB hex). >=20 distinct hues total per monster.
RAMPS = {
 "Bat": {
  "Main":  ["#16131a","#1c1820","#221d26","#292330","#312a37","#3a323f","#453b45"],
  "Belly": ["#4a3a2e","#56443a","#62503f","#6d5a47","#786450"],
  "Black": ["#0e0d10","#141216","#1a181d"],
  "Nose":  ["#3a2630","#47303a","#543a42"],
  "Eyes":  ["#2a2018","#3a2a16"],
 },
 "Dragon": {
  "Main":  ["#2a1a17","#33201b","#3d261f","#482e24","#54382a","#5f4230","#6a4c36","#4a2a22"],
  "Belly": ["#4a3a22","#56462a","#625232","#6e5e3b","#7a6a46","#85764f"],
  "Wings": ["#1d1517","#251a1c","#2e2022","#382729","#432f2e"],
  "Claws": ["#1a1816","#26231f","#34302a","#423d34"],
  "Eyes":  ["#4a3010","#6a4614"],
 },
 "Skeleton": {
  "Skeleton": ["#3a352c","#463f33","#524a3c","#5f5645","#6c6350","#7a705b","#887d66","#968a72","#4a3f2e","#3d3a2f"],
 },
 "Slime": {
  "Body": ["#1f2f1c","#263a20","#2d4425","#354e2a","#3d582f","#466234","#506c3b","#5b7643"],
  "Eyes": ["#1a1a14","#25251a"],
 },
}

def ramp_at(r, t):
    t = min(max(t, 0), .9999) * (len(r) - 1); i = int(t); f = t - i
    a, b = H(r[i]), H(r[i + 1]); return tuple(a[k] + (b[k] - a[k]) * f for k in range(3))

def paint(obj, name):
    me = obj.data
    bm = bmesh.new(); bm.from_mesh(me); bm.normal_update()
    zs = [v.co.z for v in bm.verts]; z0, z1 = min(zs), max(zs); zr = (z1 - z0) or 1
    # edge darkness: vertex normal vs face-normal spread (cheap curvature / crevice proxy)
    curv = {}
    for v in bm.verts:
        fs = [f.normal for f in v.link_faces]
        curv[v.index] = (1 - sum((n.dot(v.normal) for n in fs), 0) / len(fs)) if fs else 0
    ramps = RAMPS[name]; slots = [s.material.name for s in obj.material_slots]
    layer = me.color_attributes.get("Col") or me.color_attributes.new("Col", 'FLOAT_COLOR', 'CORNER')
    cl = bm.loops.layers.float_color.get("Col") or bm.loops.layers.float_color.new("Col")
    seed = sum(map(ord, name)) * 0.37
    for f in bm.faces:
        mname = slots[f.material_index] if f.material_index < len(slots) else list(ramps)[0]
        r = ramps.get(mname) or list(ramps.values())[0]
        for l in f.loops:
            v = l.vert; p = v.co; n = v.normal
            w = obj.matrix_world @ p
            big = noise.noise(Vector((w.x, w.y, w.z)) * 2.2 + Vector((seed,) * 3))
            mid = noise.noise(Vector((w.x, w.y, w.z)) * 7.0 + Vector((seed + 9,) * 3))
            fine = noise.noise(Vector((w.x, w.y, w.z)) * 22.0 + Vector((seed + 21,) * 3))
            t = .5 + .22 * big + .13 * mid + .07 * fine
            t += .16 * (n.z if name != "Slime" else n.z * .6)      # back lighter, belly darker
            t -= .22 * curv[v.index] * 3                            # creases/edges darker
            hz = (p.z - z0) / zr
            t -= .18 * max(0, .25 - hz) / .25                       # ground dirt on the lowest quarter
            c = ramp_at(r, t)
            g = .06 * mid                                          # tiny hue drift keeps patches non-flat
            c = (c[0] + g * .6, c[1] + g * .3, c[2] - g * .2)
            c = tuple(min(1, max(0, x * .92)) for x in c)          # ~-8% extra; ramps already dull
            l[cl] = (*lin(c), 1)
    bm.to_mesh(me); bm.free()
    # matte material reading the colour attribute
    for i, s in enumerate(obj.material_slots):
        m = bpy.data.materials.new(f"{name}_{s.material.name}_themed"); m.use_nodes = True
        nt = m.node_tree; nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial"); bs = nt.nodes.new("ShaderNodeBsdfPrincipled")
        ca = nt.nodes.new("ShaderNodeVertexColor"); ca.layer_name = "Col"
        nt.links.new(ca.outputs["Color"], bs.inputs["Base Color"]); nt.links.new(bs.outputs[0], out.inputs[0])
        bs.inputs["Roughness"].default_value = 1.0
        bs.inputs["Metallic"].default_value = 0.0
        bs.inputs["Specular IOR Level"].default_value = 0.0
        if s.material.name == "Eyes":   # dim ember glow so eyes read in the gloom
            bs.inputs["Emission Color"].default_value = (.9, .45, .08, 1); bs.inputs["Emission Strength"].default_value = .35
        s.material = m

def run(name):
    bpy.ops.wm.open_mainfile(filepath=f"{SRC}/{name}.blend")
    for o in list(bpy.data.objects):
        if o.type == 'MESH':
            nm = "Eyes" if o.name == "Eyes" else name
            if nm == "Eyes":  # eye mesh shares the monster palette
                nm = name
            paint(o, nm if nm in RAMPS else name)
    # export every action: park each on its own NLA track of the armature (else only the active one is written)
    for arm in [o for o in bpy.data.objects if o.type == 'ARMATURE' and 'Eye' not in o.name]:
        ad = arm.animation_data or arm.animation_data_create()
        for tr in list(ad.nla_tracks): ad.nla_tracks.remove(tr)
        for a in bpy.data.actions:
            if a.name.startswith(name):
                tr = ad.nla_tracks.new(); tr.name = a.name; tr.strips.new(a.name, 0, a)
        ad.action = None
    for im in list(bpy.data.images): 
        if im.name != "Render Result": bpy.data.images.remove(im)
    bpy.ops.export_scene.gltf(filepath=f"{OUT}/{name}.glb", export_format='GLB', export_animations=True,
        export_animation_mode='NLA_TRACKS', export_skins=True, export_yup=True, export_apply=False,
        export_vertex_color='ACTIVE', export_active_vertex_color_when_no_material=True)
    print("EXPORTED", name)

for n in ("Bat", "Dragon", "Skeleton", "Slime"): run(n)
