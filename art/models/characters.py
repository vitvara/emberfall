"""Characters made from code (docs/CHARACTERS.md): base bodies per race, armour templates, weapons.

Run:  blender -b --python-exit-code 1 -P art/models/characters.py [-- body|armor|weapons|preview ...]
Writes assets/chars/: body_<race>.glb, armor_<kind>.glb (+ tex/), weapon_<class>.glb (+ tex/).

Everything is built on the Universal Animation Library's skeleton (CC0, assets/models/quaternius/anim/UAL1):
65 bones, T-pose, 1.8 m, facing -Y (Godot +Z after export). Shapes are placed from the bones' rest
positions, so every UAL clip plays on them as it is.

Bodies are metaballs (soft shapes that melt into each other: muscles, joints, face) per limb family,
united and cleaned by a voxel remesh, smoothed, decimated, then weighted to the skeleton (bone heat).
A race is just numbers (RACES): build, muscle, head shape, ears, hair, beard, so NPC races and humanoid
monsters come out of the same generator. Shading is painted into vertex colours (cavities darker,
warm knuckles, knees and face, lighter up top); the skin colour itself is set in the game.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
UAL = os.path.join(ROOT, "assets", "models", "quaternius", "anim", "UAL1_Standard.glb")
OUT = os.path.join(ROOT, "assets", "chars")
PREVIEW = os.path.join(ROOT, "art", "out")
K = 0.57          # a metaball's visible radius per unit of radius (stiffness 2, threshold 0.6)
RES = 0.0045      # metaball resolution (m)
VOXEL = 0.0042    # remesh voxel (m)

# ------------------------------------------------------------------ races

RACES = {
    # Heroic build: broad shoulders, heavy forearms and hands, a thick neck, a narrow waist
    "human": {"muscle": 1.0, "limb": 1.0, "waist": 1.0, "hand": 1.32, "neck": 1.0,
              "jaw": 1.0, "brow": 1.0, "nose": 1.0, "ears": "round", "chin": 1.0,
              "hair": "parted", "beard": "short", "brows": 1.0},
    # Lean and long-limbed: narrower everything, high cheekbones, a pointed chin, long swept-back ears
    "elf": {"muscle": 0.82, "limb": 0.9, "waist": 0.9, "hand": 1.15, "neck": 0.85,
            "jaw": 0.84, "brow": 0.7, "nose": 0.9, "ears": "long", "chin": 1.25,
            "hair": "parted", "beard": None, "brows": 0.8},
}


# ------------------------------------------------------------------ scene, skeleton

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load_armature():
    """The UAL skeleton alone (its mannequin and clips dropped), in rest pose. Returns (armature, bones)
    where bones[name] = (head, tail) in world space."""
    bpy.ops.import_scene.gltf(filepath=UAL)
    arm = None
    for o in list(bpy.data.objects):
        if o.type == "ARMATURE":
            arm = o
        else:
            bpy.data.objects.remove(o, do_unlink=True)
    for a in list(bpy.data.actions):
        bpy.data.actions.remove(a)
    arm.animation_data_clear()
    arm.name = "Armature"
    arm.data.pose_position = "REST"
    mw = arm.matrix_world
    bones = {b.name: (mw @ b.head_local, mw @ b.tail_local) for b in arm.data.bones}
    return arm, bones


def P(bones, name, t=0.0):
    h, tl = bones[name]
    return h.lerp(tl, t)


# ------------------------------------------------------------------ metaball shapes

def ball(c, r, neg=False, st=2.0):
    return {"t": "BALL", "co": Vector(c), "r": r, "neg": neg, "st": st}


def ell(c, rx, ry, rz, rot=None, neg=False, st=2.0):
    """Ellipsoid with visible half extents rx, ry, rz (before rotation)."""
    m = max(rx, ry, rz)
    return {"t": "ELLIPSOID", "co": Vector(c), "r": m, "size": (rx / m, ry / m, rz / m), "rot": rot, "neg": neg, "st": st}


def cap(a, b, r, neg=False, st=2.0):
    """Capsule from a to b, visible radius r."""
    a, b = Vector(a), Vector(b)
    d = b - a
    rot = Vector((1, 0, 0)).rotation_difference(d.normalized()) if d.length > 1e-6 else None
    return {"t": "CAPSULE", "co": (a + b) / 2, "r": r, "len": d.length / 2, "rot": rot, "neg": neg, "st": st}


def taper(a, b, r0, r1, n=5):
    """A limb tapering from r0 at a to r1 at b: short capsules that overlap a little."""
    a, b = Vector(a), Vector(b)
    out = []
    for i in range(n):
        t0, t1 = i / n, (i + 1) / n
        out.append(cap(a.lerp(b, t0), a.lerp(b, t1), (r0 + (r1 - r0) * (t0 + t1) / 2) * 0.9))
    return out


def along(a, b, t, off=(0, 0, 0)):
    return Vector(a).lerp(Vector(b), t) + Vector(off)


def rot_to(axis_from, axis_to):
    return Vector(axis_from).rotation_difference(Vector(axis_to).normalized())


def meta_mesh(name, elems, inflate=0.0, res=RES):
    """Metaball family -> a mesh object. inflate grows every positive shape (armour shells)."""
    mb = bpy.data.metaballs.new(name)
    mb.resolution = res
    mb.render_resolution = res
    mb.threshold = 0.6
    for e in elems:
        el = mb.elements.new()
        el.type = e["t"]
        el.co = e["co"]
        r = e["r"] + (inflate if not e["neg"] else -inflate * 0.5)
        el.radius = max(r, 0.002) / K
        el.stiffness = e["st"]
        el.use_negative = e["neg"]
        if e["t"] == "ELLIPSOID":
            sx, sy, sz = e["size"]
            m = e["r"]
            el.size_x = (sx * m + (inflate if not e["neg"] else 0)) / max(r, 0.002)
            el.size_y = (sy * m + (inflate if not e["neg"] else 0)) / max(r, 0.002)
            el.size_z = (sz * m + (inflate if not e["neg"] else 0)) / max(r, 0.002)
        if e["t"] == "CAPSULE":
            el.size_x = e["len"]
        if e.get("rot") is not None:
            el.rotation = e["rot"]
    ob = bpy.data.objects.new(name, mb)
    bpy.context.scene.collection.objects.link(ob)
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    bpy.data.objects.remove(ob, do_unlink=True)
    bpy.data.metaballs.remove(mb)
    out = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(out)
    return out


def join(objs, name):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    objs[0].name = name
    return objs[0]


def apply_mod(ob, kind, **kw):
    m = ob.modifiers.new(kind.lower(), kind)
    for k, v in kw.items():
        setattr(m, k, v)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=m.name)


def unite(ob, voxel=VOXEL, smooth=6, faces=None):
    """Voxel remesh (one closed skin, the families melted together), soften the seams, decimate."""
    apply_mod(ob, "REMESH", mode="VOXEL", voxel_size=voxel, adaptivity=0.0)
    if smooth:
        apply_mod(ob, "CORRECTIVE_SMOOTH", iterations=smooth, smooth_type="SIMPLE", use_only_smooth=True, factor=0.5)
    if faces:
        n = len(ob.data.polygons)
        if n > faces:
            apply_mod(ob, "DECIMATE", decimate_type="COLLAPSE", ratio=faces / n)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


# ------------------------------------------------------------------ the body

def _bump(ob, bumps):
    """Sculpt soft masses into a mesh: each bump pushes the surface out (or in) along its normal with an
    ellipsoidal gaussian falloff, so muscles swell smoothly with no seams or beads.
    bumps: [(centre, (rx, ry, rz), height)]"""
    me = ob.data
    me.update()
    cs = [(Vector(c), r, h) for c, r, h in bumps]
    for v in me.vertices:
        p = v.co
        off = 0.0
        for c, r, h in cs:
            k = ((p.x - c.x) / r[0]) ** 2 + ((p.y - c.y) / r[1]) ** 2 + ((p.z - c.z) / r[2]) ** 2
            if k < 9.0:
                off += h * math.exp(-k)
        if off:
            v.co = p + v.normal * off


def body_graph(B, race):
    """The body's skeleton of points with a radius at each (Blender's Skin modifier wraps it in one clean,
    smooth skin): spine to neck, arms with their fingers, legs with their feet. Heroic proportions: a big
    ribcage, wide round shoulders, heavy forearms and hands, solid thighs and calves."""
    R = RACES[race]
    li, wa, bu = R["limb"], R["waist"], 0.88 + 0.12 * R["muscle"]
    pts, rad, edges = [], [], []

    def add(p, r, parent=None):
        pts.append(Vector(p))
        rad.append(r if isinstance(r, tuple) else (r, r))
        i = len(pts) - 1
        if parent is not None:
            edges.append((parent, i))
        return i

    pel = add((0, 0.015, 0.93), (0.132 * wa, 0.1))
    s1 = add((0, 0.0, 1.05), (0.122 * wa, 0.094), pel)
    s2 = add((0, 0.0, 1.15), (0.128 * wa, 0.096), s1)
    s3 = add((0, 0.006, 1.26), (0.152 * bu, 0.11 * bu), s2)
    s4 = add((0, 0.012, 1.35), (0.168 * bu, 0.116 * bu), s3)
    s5 = add((0, 0.028, 1.44), (0.15 * bu, 0.092), s4)
    n0 = add((0, 0.022, 1.5), (0.068 * R["neck"], 0.06), s5)
    add((0, 0.02, 1.585), (0.05 * R["neck"], 0.049), n0)
    for side, sx in (("l", 1), ("r", -1)):
        sh = add((0.15 * sx, 0.042, 1.448), 0.072 * bu, s5)
        u0 = add(P(B, "upperarm_" + side) + Vector((0.02 * sx, 0, 0)), 0.064 * li, sh)
        u1 = add(P(B, "upperarm_" + side, 0.5), 0.056 * li, u0)
        el = add(P(B, "upperarm_" + side, 1), 0.044 * li, u1)
        f1 = add(P(B, "lowerarm_" + side, 0.33), 0.05 * li, el)
        wr = add(P(B, "lowerarm_" + side, 1), 0.031 * li, f1)
        palm = add(P(B, "hand_" + side).lerp(P(B, "middle_01_" + side), 0.55), (0.036 * R["hand"], 0.036 * R["hand"]), wr)
        h = R["hand"]
        for f, r in (("index", 0.0118), ("middle", 0.0122), ("ring", 0.0116), ("pinky", 0.0102), ("thumb", 0.0138)):
            j = [P(B, "%s_0%d_%s" % (f, k, side)) for k in (1, 2, 3)] + [P(B, "%s_04_leaf_%s" % (f, side))]
            prev = add(j[0], r * h, palm if f != "thumb" else wr)
            prev = add(j[1], r * h * 0.95, prev)
            prev = add(j[2], r * h * 0.9, prev)
            add(j[3].lerp(j[2], 0.25), r * h * 0.82, prev)
    for side, sx in (("l", 1), ("r", -1)):
        hip = add((0.088 * sx, 0.002, 0.88), 0.088 * li, pel)
        t1 = add((0.091 * sx, -0.004, 0.72), 0.08 * li, hip)
        kn = add((0.089 * sx, -0.006, 0.53), 0.054 * li, t1)
        c1 = add((0.089 * sx, 0.01, 0.4), 0.056 * li, kn)
        an = add((0.089 * sx, 0.03, 0.11), 0.036 * li, c1)
        add((0.089 * sx, 0.048, 0.042), 0.034, an)                                 # heel
        fm = add((0.089 * sx, -0.055, 0.045), (0.046, 0.034), an)
        fb = add((0.09 * sx, -0.14, 0.032), (0.046, 0.026), fm)
        add((0.091 * sx, -0.198, 0.026), (0.036, 0.02), fb)                      # toes
    return pts, rad, edges


def body_bumps(race):
    """Muscle masses and the dents between them, sculpted onto the wrapped skin."""
    R = RACES[race]
    mu = R["muscle"]
    out = []
    for sx in (-1, 1):
        out += [((0.082 * sx, -0.108, 1.345), (0.072, 0.05, 0.052), 0.022 * mu),      # pecs
                ((0.1 * sx, 0.03, 1.5), (0.075, 0.06, 0.042), 0.03 * mu),              # traps: neck to shoulder
                ((0.215 * sx, 0.055, 1.448), (0.07, 0.075, 0.07), 0.024 * mu),         # deltoids
                ((0.33 * sx, 0.03, 1.46), (0.075, 0.04, 0.04), 0.017 * mu),            # biceps
                ((0.32 * sx, 0.11, 1.445), (0.085, 0.04, 0.045), 0.016 * mu),          # triceps
                ((0.555 * sx, 0.06, 1.458), (0.085, 0.05, 0.05), 0.017 * mu),          # forearm
                ((0.145 * sx, 0.06, 1.28), (0.045, 0.06, 0.1), 0.016 * mu),            # lats
                ((0.075 * sx, 0.115, 0.9), (0.07, 0.05, 0.07), 0.02),                  # glutes
                ((0.105 * sx, -0.075, 0.75), (0.055, 0.05, 0.12), 0.018 * mu),         # quads
                ((0.068 * sx, -0.06, 0.6), (0.035, 0.04, 0.045), 0.014 * mu),          # inner quad, above the knee
                ((0.09 * sx, 0.06, 0.39), (0.05, 0.045, 0.08), 0.02 * mu),             # calves
                ((0.089 * sx, -0.06, 0.53), (0.028, 0.03, 0.03), 0.006),               # knee caps
                ((0.08 * sx, 0.115, 1.37), (0.05, 0.04, 0.06), 0.008),                 # shoulder blades
                ((0.14 * sx, -0.08, 1.03), (0.03, 0.04, 0.07), -0.006)]                # the groin line
        for row in range(3):                                                           # abs
            out.append(((0.036 * sx, -0.1, 1.2 - row * 0.055), (0.026, 0.04, 0.02), 0.007 * mu))
    out += [((0, -0.1, 1.29), (0.01, 0.04, 0.06), -0.006 * mu),                        # between the pecs
            ((0, 0.12, 1.25), (0.012, 0.04, 0.16), -0.008),                            # the spine
            ((0, -0.105, 1.08), (0.008, 0.03, 0.012), -0.006)]                         # navel
    return out


def build_body(B, race):
    pts, rad, edges = body_graph(B, race)
    me = bpy.data.meshes.new("skel")
    me.from_pydata([tuple(p) for p in pts], edges, [])
    ob = bpy.data.objects.new("Body_" + race, me)
    bpy.context.scene.collection.objects.link(ob)
    sk = ob.modifiers.new("skin", "SKIN")
    sk.branch_smoothing = 0.6
    for i, r in enumerate(rad):   # (x1.38: subdividing the skin shrinks it by about that much)
        me.skin_vertices[0].data[i].radius = (r[0] * 1.38, r[1] * 1.38)
    me.skin_vertices[0].data[0].use_root = True
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=sk.name)
    apply_mod(ob, "SUBSURF", levels=3, render_levels=3)
    # Hands flatter than round, soles flat on the ground
    for v in ob.data.vertices:
        p = v.co
        if abs(p.x) > 0.75 and p.z > 1.2:
            p.z = 1.44 + (p.z - 1.44) * 0.62
        if p.z < 0.0:
            p.z = 0.0
    _bump(ob, body_bumps(race))
    parts = [ob, head_mesh(race), nose_mesh(race)]
    if RACES[race]["ears"] == "long":
        parts += [pointed_ear(1, 1.25), pointed_ear(-1, 1.25)]
    else:
        parts += [round_ear(1), round_ear(-1)]
    body = join(parts, "Body_" + race)
    unite(body, smooth=3, faces=16000)
    return body


def _sm(x, e0, e1):
    t = min(max((x - e0) / (e1 - e0), 0.0), 1.0)
    return t * t * (3 - 2 * t)


HEAD_C = Vector((0, 0.0, 1.676))
# The head's profile, bottom to top: height, the face's front (y, no nose), the back of the skull, half width,
# squareness (2 = an ellipse, more = boxier: the jaw). Under the chin it runs back into the neck.
HEAD_TABLE = [
    (1.553, -0.03, 0.012, 0.036, 2.2),
    (1.562, -0.078, 0.008, 0.048, 2.6),
    (1.572, -0.091, 0.012, 0.056, 2.9),
    (1.588, -0.092, 0.026, 0.066, 3.1),
    (1.604, -0.093, 0.042, 0.069, 2.8),
    (1.62, -0.09, 0.056, 0.07, 2.4),
    (1.64, -0.088, 0.07, 0.074, 2.2),
    (1.66, -0.088, 0.08, 0.077, 2.1),
    (1.685, -0.092, 0.087, 0.078, 2.1),
    (1.71, -0.087, 0.09, 0.077, 2.1),
    (1.735, -0.075, 0.088, 0.073, 2.1),
    (1.76, -0.054, 0.077, 0.062, 2.0),
    (1.775, -0.032, 0.059, 0.046, 2.0),
    (1.786, -0.008, 0.03, 0.022, 2.0),
]


def _table(z, jw, ch):
    t = HEAD_TABLE
    z = min(max(z, t[0][0]), t[-1][0])
    for i in range(len(t) - 1):
        if t[i][0] <= z <= t[i + 1][0]:
            f = (z - t[i][0]) / (t[i + 1][0] - t[i][0])
            f = f * f * (3 - 2 * f)
            row = [t[i][k] + (t[i + 1][k] - t[i][k]) * f for k in range(1, 5)]
            break
    front, back, w, n = row
    if z < 1.625:                                   # the race's jaw width and chin
        k = _sm(1.625 - z, 0.0, 0.03)
        w *= 1.0 + (jw - 1.0) * k
        front -= 0.008 * (ch - 1.0) * _sm(0.02 - abs(z - 1.57), 0.0, 0.02)
    return front, back, w, n


def head_mesh(race, seg=72, rings=64, sub=1):
    """The head, lofted from HEAD_TABLE (a side profile, a front width and a squareness per height, so the
    jaw and chin are real planes and the neck tucks in behind and under them), then soft bumps and dents
    for the features: brow, eye sockets, cheekbones, nose, nostrils, lips, mouth, chin."""
    R = RACES[race]
    jw, ch, br, ns = R["jaw"], R["chin"], R["brow"], R["nose"]
    z0, z1 = HEAD_TABLE[0][0], HEAD_TABLE[-1][0]
    bm = bmesh.new()
    grid = []
    for i in range(rings):
        z = z0 + (z1 - z0) * i / (rings - 1)
        front, back, w, n = _table(z, jw, ch)
        ring = []
        for k in range(seg):
            th = math.tau * k / seg
            sn, cs = math.sin(th), math.cos(th)
            e = 2.0 / n
            x = w * math.copysign(abs(sn) ** e, sn)
            y = -abs(front) * abs(cs) ** e if cs > 0 else back * abs(cs) ** e
            x *= 1.0 - 0.14 * max(cs, 0.0) ** 2 * _sm(1.7 - z, 0.0, 0.06)   # the face narrower than the skull
            ring.append(bm.verts.new((x, y + HEAD_C.y, z)))
        grid.append(ring)
    for i in range(rings - 1):
        for k in range(seg):
            bm.faces.new((grid[i][k], grid[i][(k + 1) % seg], grid[i + 1][(k + 1) % seg], grid[i + 1][k]))
    top = bm.verts.new((0, 0.01, z1 + 0.004))
    bot = bm.verts.new((0, -0.01, z0 - 0.002))
    for k in range(seg):
        bm.faces.new((grid[-1][k], grid[-1][(k + 1) % seg], top))
        bm.faces.new((grid[0][(k + 1) % seg], grid[0][k], bot))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("head")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("head", me)
    bpy.context.scene.collection.objects.link(ob)
    if sub:
        apply_mod(ob, "SUBSURF", levels=sub, render_levels=sub)
    _bump(ob, [
        ((0, -0.093, 1.69), (0.052, 0.03, 0.009), 0.011 * br),        # a heavy brow ridge
        ((0.031, -0.094, 1.664), (0.019, 0.03, 0.012), -0.014),       # eye sockets, deep set
        ((-0.031, -0.094, 1.664), (0.019, 0.03, 0.012), -0.014),
        ((0.031, -0.09, 1.671), (0.018, 0.03, 0.005), 0.0085),        # upper lids
        ((-0.031, -0.09, 1.671), (0.018, 0.03, 0.005), 0.0085),
        ((0.031, -0.09, 1.6575), (0.016, 0.03, 0.004), 0.0055),       # lower lids
        ((-0.031, -0.09, 1.6575), (0.016, 0.03, 0.004), 0.0055),
        ((0.05, -0.072, 1.648), (0.018, 0.02, 0.011), 0.007),         # high cheekbones
        ((-0.05, -0.072, 1.648), (0.018, 0.02, 0.011), 0.007),
        ((0.052, -0.068, 1.613), (0.015, 0.03, 0.014), -0.006),       # the hollows under them
        ((-0.052, -0.068, 1.613), (0.015, 0.03, 0.014), -0.006),
        ((0.064, -0.03, 1.588), (0.016, 0.014, 0.016), 0.009 * jw),   # hard jaw corners (kept back, toward the ear)
        ((-0.064, -0.03, 1.588), (0.016, 0.014, 0.016), 0.009 * jw),
        ((0.045, -0.066, 1.574), (0.02, 0.03, 0.01), 0.005 * jw),     # the jawline toward the chin
        ((-0.045, -0.066, 1.574), (0.02, 0.03, 0.01), 0.005 * jw),
        ((0.024, -0.094, 1.614), (0.004, 0.03, 0.012), -0.003),       # lines from the nose to the mouth
        ((-0.024, -0.094, 1.614), (0.004, 0.03, 0.012), -0.003),
        ((0.014, -0.096, 1.631), (0.008, 0.03, 0.007), 0.01 * ns),    # nostril wings (the nose itself: nose_mesh)
        ((-0.014, -0.096, 1.631), (0.008, 0.03, 0.007), 0.01 * ns),
        ((0, -0.094, 1.611), (0.021, 0.03, 0.006), 0.006),            # upper lip
        ((0, -0.097, 1.6035), (0.023, 0.03, 0.0022), -0.005),         # the line of the mouth
        ((0, -0.093, 1.597), (0.018, 0.03, 0.006), 0.006),            # lower lip
        ((0, -0.09, 1.589), (0.02, 0.03, 0.004), -0.003),             # the dip under the lip
        ((0, -0.092, 1.576), (0.026 / ch, 0.03, 0.012), 0.008 * ch),  # a broad chin
        ((0, -0.1, 1.578), (0.0035, 0.03, 0.008), -0.002 * (2 - ch)), # its cleft
        ((0.06, -0.05, 1.6), (0.02, 0.03, 0.03), -0.003),             # under the cheekbones
        ((-0.06, -0.05, 1.6), (0.02, 0.03, 0.03), -0.003),
    ])
    return ob


def nose_mesh(race):
    """The nose: a wedge lofted down the face, narrow at the bridge and widening to a rounded tip, then
    tucking back under it (the septum) into the upper lip. Its back half sits inside the face."""
    ns = RACES[race]["nose"]
    line = [  # centre (y, z), half width, how far it stands out
        (-0.084, 1.68, 0.007, 0.004), (-0.092, 1.666, 0.0078, 0.009), (-0.1, 1.653, 0.009, 0.012),
        (-0.107, 1.642, 0.011, 0.0145), (-0.111, 1.634, 0.0138, 0.0155), (-0.108, 1.627, 0.0135, 0.012),
        (-0.1, 1.623, 0.0095, 0.007)]
    rings = []
    for y, z, w, d in line:
        c = Vector((0, y + 0.01, z))                     # (the loft's centre is behind the surface)
        rings.append(_ring(c, Vector((1, 0, 0)), Vector((0, -1, 0)), w * ns, (d + 0.01) * ns, 10, sq=2.2))
    ob = loft("nose", rings)
    return ob


def round_ear(sx):
    """A human ear: a flattened shell with a rolled rim, tilted back a little."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=10, radius=1.0)
    for v in bm.verts:
        x, y, z = v.co
        rim = 1.0 + 0.25 * max(0.0, x)                  # the outer rim rolls out
        v.co = Vector((x * 0.0075 * rim, y * 0.019, z * 0.03 * (1.0 - 0.25 * max(0.0, -z))))
    me = bpy.data.meshes.new("ear")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("ear", me)
    bpy.context.scene.collection.objects.link(ob)
    ob.matrix_world = Matrix.Translation((0.079 * sx, 0.006, 1.652)) @ Matrix.Rotation(-0.25 * sx, 4, "Z") @ Matrix.Rotation(0.18, 4, "X")
    return ob


def pointed_ear(sx, length):
    """An elf's ear: a long blade from the side of the head sweeping out, up and a little back to a sharp
    point, thick and cupped at the root, thin at the tip (tall elves have them longer)."""
    L = 0.12 * length
    root = Vector((0.07 * sx, 0.01, 1.652))
    tip = root + Vector((0.92 * sx, 0.22, 0.34)).normalized() * L
    rings = []
    n = 7
    for i in range(n + 1):
        t = i / n
        c = root.lerp(tip, t) + Vector((0, 0, 0.012 * math.sin(math.pi * t)))      # a gentle upward curve
        d = (tip - root).normalized()
        up = Vector((0, -0.25, 1)).normalized()
        side = d.cross(up).normalized()
        up = side.cross(d).normalized()
        w = 0.024 * (1 - t) ** 0.8 + 0.0015                  # broad at the root, tapering to a point
        th = 0.0075 * (1 - t) + 0.001
        rings.append(_ring(c, up, side, w, th, 8, bulges=((0.0, -0.25, 0.5),)))   # (the front face cupped)
    return loft("ear", rings)


# ------------------------------------------------------------------ the body, approach B: built from triangles

MODE = "low"   # "low" (approach B, chosen: hand-placed rings, ~5k triangles) or "smooth" (approach A: skin + sculpt)
LOW_HEAD = {"seg": 64, "rings": 56, "sub": 0}   # (fine enough that the hairline's cut edge doesn't stair-step)   # (approach B's hair and beard follow a lighter scalp)

# The torso's rings, bottom to top: height, front (y), back (y), half width, squareness. Hips, a narrow
# waist, the ribcage, a broad chest, the armpits, then the trapezius sloping steeply from the shoulders
# into a short neck.
TORSO = [
    (0.84, 0.05, 0.06, 0.06, 2.0),
    (0.89, 0.085, 0.104, 0.12, 2.2),
    (0.94, 0.092, 0.116, 0.138, 2.3),
    (1.02, 0.095, 0.1, 0.14, 2.4),
    (1.1, 0.1, 0.09, 0.138, 2.4),
    (1.18, 0.108, 0.094, 0.145, 2.4),
    (1.25, 0.12, 0.106, 0.168, 2.5),
    (1.32, 0.132, 0.112, 0.188, 2.6),
    (1.38, 0.128, 0.118, 0.19, 2.6),
    (1.42, 0.11, 0.118, 0.17, 2.5),
    (1.455, 0.086, 0.108, 0.148, 2.3),
    (1.485, 0.07, 0.098, 0.13, 2.2),
    (1.515, 0.062, 0.084, 0.1, 2.1),
    (1.55, 0.056, 0.066, 0.07, 2.0),
    (1.6, 0.05, 0.058, 0.058, 2.0),
    (1.62, 0.044, 0.054, 0.052, 2.0),
]
# Masses on the torso rings: (centre x, z, half size x, z, how far out, front (-1) or back (+1))
TORSO_BUMPS = [
    (0.08, 1.335, 0.065, 0.045, 0.022, -1), (-0.08, 1.335, 0.065, 0.045, 0.022, -1),    # pecs
    (0.035, 1.2, 0.03, 0.022, 0.008, -1), (-0.035, 1.2, 0.03, 0.022, 0.008, -1),         # abs
    (0.035, 1.145, 0.03, 0.022, 0.007, -1), (-0.035, 1.145, 0.03, 0.022, 0.007, -1),
    (0.035, 1.09, 0.03, 0.022, 0.006, -1), (-0.035, 1.09, 0.03, 0.022, 0.006, -1),
    (0.085, 1.37, 0.05, 0.06, 0.012, 1), (-0.085, 1.37, 0.05, 0.06, 0.012, 1),           # shoulder blades
    (0.075, 0.9, 0.06, 0.06, 0.016, 1), (-0.075, 0.9, 0.06, 0.06, 0.016, 1),             # glutes
    (0.0, 1.47, 0.09, 0.05, 0.016, 1),                                                    # trapezius at the back
]


def _ring(c, u, v, ru, rv, n, bulges=(), sq=2.0):
    """A cross-section: n points round c in the plane (u, v), radii ru, rv, a superellipse of squareness
    sq, swollen by bulges [(angle, amount, width)] (angle 0 = +u)."""
    out = []
    e = 2.0 / sq
    for k in range(n):
        a = math.tau * k / n
        f = 1.0
        for ang, am, w in bulges:
            d = (a - ang + math.pi) % math.tau - math.pi
            f += am * math.exp(-(d / w) ** 2)
        ca, sa = math.cos(a), math.sin(a)
        out.append(c + u * math.copysign(abs(ca) ** e, ca) * ru * f + v * math.copysign(abs(sa) ** e, sa) * rv * f)
    return out


def loft(name, rings, caps=True):
    """Rings of equal size joined into a closed tube of quads (capped with fans), as an object."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in r] for r in rings]
    n = len(rings[0])
    for i in range(len(vs) - 1):
        for k in range(n):
            bm.faces.new((vs[i][k], vs[i][(k + 1) % n], vs[i + 1][(k + 1) % n], vs[i + 1][k]))
    if caps:
        for r, flip in ((vs[0], True), (vs[-1], False)):
            c = bm.verts.new(sum((v.co for v in r), Vector()) / n)
            for k in range(n):
                f = (r[k], r[(k + 1) % n], c)
                bm.faces.new(f[::-1] if flip else f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def lowpoly_parts(B, race):
    R = RACES[race]
    li, wa, mu = R["limb"], R["waist"], R["muscle"]
    X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
    parts = []
    # Torso: 20-sided rings from the crotch to the neck
    rings = []
    for z, fr, bk, hw, sq in TORSO:
        w = hw * (wa if z < 1.2 else 1.0) * ((0.86 + 0.14 * mu) if z > 1.2 and z < 1.5 else 1.0)
        rr = []
        for k in range(20):
            a = math.tau * k / 20
            ca, sa = math.cos(a), math.sin(a)
            e = 2.0 / sq
            yv = -fr * abs(sa) ** e if sa < 0 else bk * abs(sa) ** e
            xv = w * math.copysign(abs(ca) ** e, ca)
            for bx, bz, sx_, sz_, h, side in TORSO_BUMPS:
                if (yv < 0) == (side < 0):
                    yv += side * h * mu * math.exp(-((xv - bx) / sx_) ** 2 - ((z - bz) / sz_) ** 2)
            rr.append(Vector((xv, yv + 0.008, z)))
        rings.append(rr)
    parts.append(loft("torso", rings))
    # Arms: deltoid, biceps (front), triceps (back), the forearm's mass near the elbow, a slim wrist;
    # 12-sided rings along the bone (u = forward/back, v = up/down)
    for side, sx in (("l", 1), ("r", -1)):
        a0, el, wr = P(B, "upperarm_" + side), P(B, "lowerarm_" + side), P(B, "hand_" + side)
        prof = [(Vector((0.09 * sx, 0.04, 1.385)), 0.07, 0.066, ()),                    # (starts inside the chest)
                (Vector((0.15 * sx, 0.048, 1.415)), 0.084, 0.074, ()),
                (a0 + Vector((0.03 * sx, 0, -0.012)), 0.088, 0.078, ((math.pi / 2, 0.05, 0.9),)),   # deltoid cap
                (a0.lerp(el, 0.3), 0.07, 0.066, ((math.pi, 0.14 * mu, 0.7), (0.0, 0.12 * mu, 0.7))),  # biceps, triceps
                (a0.lerp(el, 0.55), 0.063, 0.06, ((math.pi, 0.16 * mu, 0.7), (0.0, 0.12 * mu, 0.7))),
                (a0.lerp(el, 0.85), 0.05, 0.05, ()),
                (el, 0.05, 0.048, ((0.0, 0.08, 0.6),)),
                (el.lerp(wr, 0.22), 0.072, 0.064, ((math.pi / 2, 0.14 * mu, 0.9),)),          # the forearm's mass
                (el.lerp(wr, 0.5), 0.06, 0.052, ()),
                (el.lerp(wr, 0.8), 0.045, 0.038, ()),
                (wr + Vector((-0.012 * sx, 0, 0)), 0.035, 0.029, ())]
        rings = [_ring(c, -Y, Z, ru * li, rv * li, 12, bl) for c, ru, rv, bl in prof]
        parts.append(loft("arm_" + side, rings))
        # Hand: a flat box to the knuckles, then four-sided fingers and a thumb
        h = R["hand"]
        kn = P(B, "middle_01_" + side)
        hp = [(wr + Vector((-0.01 * sx, 0, 0)), 0.034, 0.026), (wr.lerp(kn, 0.35), 0.048, 0.024), (wr.lerp(kn, 0.8), 0.054, 0.02),
              (kn + Vector((0.01 * sx, 0, 0)), 0.05, 0.017)]
        parts.append(loft("hand_" + side, [_ring(c + Vector((0, 0.005, 0)), Y, Z, ru * h, rv * h, 10, sq=2.6) for c, ru, rv in hp]))
        for f, r in (("index", 0.0115), ("middle", 0.012), ("ring", 0.0114), ("pinky", 0.0098), ("thumb", 0.0135)):
            j = [P(B, "%s_0%d_%s" % (f, k, side)) for k in (1, 2, 3)] + [P(B, "%s_04_leaf_%s" % (f, side))]
            if f == "thumb":
                j[0] = j[0].lerp(wr, 0.4)
            else:
                j[0] = j[0].lerp(wr, 0.25)
            pts = j[:3] + [j[3].lerp(j[2], 0.2)]
            rings = []
            for i, c in enumerate(pts):
                d = (pts[min(i + 1, 3)] - pts[max(i - 1, 0)]).normalized()
                u = d.cross(Z).normalized() if abs(d.dot(Z)) < 0.9 else X
                v = u.cross(d).normalized()
                rr = r * h * (1.0 - 0.08 * i)
                rings.append(_ring(c, u, v, rr, rr * 0.88, 6))
            parts.append(loft("%s_%s" % (f, side), rings))
    # Legs: hip, quads (front), the inner thigh, a knee with its cap, the calf (back), a slim ankle
    for side, sx in (("l", 1), ("r", -1)):
        x = 0.089 * sx
        inner = math.pi if sx > 0 else 0.0
        prof = [(0.97, 0.06, 0.07, ()), (0.9, 0.077, 0.086, ((math.pi / 2, 0.06, 0.8),)),
                (0.8, 0.085, 0.088, ((-math.pi / 2, 0.14 * mu, 0.8), (inner, 0.1, 0.7))),     # quads, inner thigh
                (0.69, 0.075, 0.075, ((-math.pi / 2, 0.14 * mu, 0.8), (inner, 0.14, 0.6))),   # the teardrop above the knee
                (0.59, 0.058, 0.058, ((-math.pi / 2, 0.08, 0.6),)),
                (0.53, 0.05, 0.052, ((-math.pi / 2, 0.12, 0.5),)),                             # knee cap
                (0.46, 0.054, 0.058, ((math.pi / 2, 0.16 * mu, 0.8),)),
                (0.38, 0.062, 0.07, ((math.pi / 2, 0.22 * mu, 0.8), (inner, 0.1, 0.7))),        # calf
                (0.27, 0.045, 0.047, ((math.pi / 2, 0.08, 0.8),)),
                (0.16, 0.034, 0.035, ()),
                (0.09, 0.038, 0.042, ())]
        rings = [_ring(Vector((x * (0.78 if z > 0.93 else 0.95 if z > 0.85 else 1.0), 0.004 if z < 0.6 else -0.004, z)), X, Y,
                       ru * li, rv * li, 12, bl) for z, ru, rv, bl in prof]
        parts.append(loft("leg_" + side, rings))
        # Foot: rings from the heel to the toes (u = across, v = up)
        fp = [(0.06, 0.036, 0.04, 0.048), (0.01, 0.048, 0.05, 0.052), (-0.065, 0.055, 0.04, 0.042),
              (-0.14, 0.058, 0.03, 0.031), (-0.205, 0.048, 0.021, 0.023)]   # (big feet: heroic)
        rings = [_ring(Vector((x + (0.003 * sx if y < -0.1 else 0), y, cz)), X, Z, ru, rv, 10, sq=2.4) for y, ru, rv, cz in fp]
        parts.append(loft("foot_" + side, rings))
    parts += [head_mesh(race, seg=40, rings=34, sub=0), nose_mesh(race)]
    if R["ears"] == "long":
        parts += [pointed_ear(1, 1.25), pointed_ear(-1, 1.25)]
    else:
        parts += [round_ear(1), round_ear(-1)]
    return parts


def build_body_lowpoly(B, race):
    """Approach B: every cross-section placed by hand and joined with an exact boolean union into one mesh
    of triangles (no remesh, no sculpt): the silhouette carries the anatomy, the paint the detail."""
    parts = lowpoly_parts(B, race)
    for o in parts:
        for v in o.data.vertices:
            v.co.z = max(v.co.z, 0.0)
    base = parts[0]
    coll = bpy.data.collections.new("parts")
    bpy.context.scene.collection.children.link(coll)
    for o in parts[1:]:
        for c in o.users_collection:
            c.objects.unlink(o)
        coll.objects.link(o)
    m = base.modifiers.new("union", "BOOLEAN")
    m.operation = "UNION"
    m.operand_type = "COLLECTION"
    m.collection = coll
    m.solver = "EXACT"
    bpy.context.view_layer.objects.active = base
    bpy.ops.object.modifier_apply(modifier=m.name)
    for o in list(coll.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.collections.remove(coll)
    base.name = "Body_" + race
    apply_mod(base, "TRIANGULATE")
    bm = bmesh.new()
    bm.from_mesh(base.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0015)          # (slivers the union leaves at seams
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.0012)     #  shade black: weld them away)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)   # (the union can leave a few faces flipped)
    # Soften the seams where the arms and legs meet the torso (the shoulders, the armpits, the hips)
    seam = [v for v in bm.verts if (abs(v.co.x) > 0.11 and abs(v.co.x) < 0.27 and 1.3 < v.co.z < 1.52)
            or (0.82 < v.co.z < 0.98 and abs(v.co.x) < 0.2)]
    for _ in range(4):
        bmesh.ops.smooth_vert(bm, verts=seam, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
    bm.to_mesh(base.data)
    for p in base.data.polygons:
        p.use_smooth = True
    return base


# ------------------------------------------------------------------ hair, beard, brows, eyes

def _noise3(p, f):
    """Smooth 3-D noise, 0..1."""
    from mathutils import noise
    return noise.noise(p * f) * 0.5 + 0.5


def hair_mesh(race, style):
    """Hair: a copy of the scalp pushed out by a soft mask (forehead line, sideburns, the back; never over an
    elf's ears), sunk under the skin elsewhere so it melts in with a clean hairline; its surface ridged
    into chunky locks swept back (painted-game hair, not strands). "long" lets the back fall to the
    shoulder blades."""
    if not style:
        return None
    head = head_mesh(race, **(LOW_HEAD if MODE == "low" else {}))
    bm = bmesh.new()
    bm.from_mesh(head.data)
    bpy.data.objects.remove(head, do_unlink=True)
    bm.normal_update()
    elf = RACES[race]["ears"] == "long"
    kill = []
    for v in bm.verts:
        p = v.co.copy()
        d = (p - HEAD_C).normalized()
        line = d.z - (0.4 - 0.55 * max(d.y, 0) - 0.12 * abs(d.x) + 0.2 * _sm(abs(d.x), 0.2, 0.45) * max(-d.y, 0)
                      - 0.07 * math.exp(-(d.x / 0.12) ** 2) * max(-d.y, 0)
                      + (0.07 * max(-d.y, 0) if style == "parted" else 0.0))
        m = _sm(line, -0.04, 0.07)                                         # (above the hairline: > 0; temples higher)
        m = max(m, _sm(abs(d.x), 0.74, 0.84) * _sm(d.z, -0.15, 0.0) * _sm(d.y, -0.4, -0.25))   # sideburns
        m = max(m, _sm(d.y, 0.05, 0.25) * _sm(d.z, -0.6, -0.45))                                 # the back
        if elf:
            m *= 1.0 - _sm(abs(d.x), 0.78, 0.88) * _sm(0.3 - abs(d.z + 0.05), 0.0, 0.1) * _sm(0.35 - abs(d.y), 0.0, 0.1)
        thick = -0.003 + m * 0.0045   # (flush with the scalp: painted hair only, no bump; the plates give the volume)
        q = p + v.normal * thick
        if style == "parted":
            q = p + v.normal * thick
        if style == "swept":
            q.y -= 0.012 * m * max(d.z, 0) * max(-d.y, 0)            # a quiff at the front
            q.z += 0.008 * m * max(d.z, 0) * max(-d.y, 0)
        if style == "long" and d.y > -0.3 and d.z < 0.15:
            fall = (0.15 - d.z) * 0.2 * (0.4 + 0.6 * max(d.y + 0.3, 0)) * m
            q.z -= fall
            q.y += fall * 0.3
            q.x *= 1.0 + fall * 1.4
        v.co = q
        if m < 0.02 and line < -0.1:   # (near the hairline the cap stays, sunk under the skin: a smooth edge)
            kill.append(v)
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    me = bpy.data.meshes.new("hair")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("Hair", me)
    bpy.context.scene.collection.objects.link(ob)
    apply_mod(ob, "CORRECTIVE_SMOOTH", iterations=2, smooth_type="SIMPLE", use_only_smooth=True, factor=0.5)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def beard_mesh(race, style):
    """A short, full beard and moustache: a copy of the face pushed out by a soft mask (jaw, chin, upper
    lip; the lips bare), sunk under the skin elsewhere so its edge melts into the face."""
    if not style:
        return None
    head = head_mesh(race, **(LOW_HEAD if MODE == "low" else {}))
    bm = bmesh.new()
    bm.from_mesh(head.data)
    bpy.data.objects.remove(head, do_unlink=True)
    bm.normal_update()
    kill = []   # (the part sunk under the skin: it would poke through where the face dips)
    for v in bm.verts:
        p = v.co.copy()
        front = _sm(-p.y, 0.0, 0.03)
        top = 1.603 - 0.45 * max(abs(p.x) - 0.02, 0.0)          # the beard line drops toward the ears
        jaw = _sm(top - p.z, 0.0, 0.01) * _sm(p.z - 1.545, 0.0, 0.015) * front * _sm(0.078 - abs(p.x), 0.0, 0.012)
        tache = _sm(p.z - 1.606, 0.0, 0.003) * _sm(1.62 - p.z, 0.0, 0.003) * _sm(-p.y - 0.085, 0.0, 0.006) * _sm(0.03 - abs(p.x), 0.0, 0.008)
        lips = _sm(0.007 - abs(p.z - 1.6015), 0.0, 0.003) * _sm(0.022 - abs(p.x), 0.0, 0.005) * _sm(-p.y - 0.07, 0.0, 0.01)
        m = jaw * (1.0 - lips)
        v.co = p + v.normal * (-0.003 + m * 0.0045)   # (a thin sheet on the skin, painted)
        if m < 0.02:
            kill.append(v)
    bmesh.ops.delete(bm, geom=kill, context="VERTS")
    me = bpy.data.meshes.new("beard")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("Beard", me)
    bpy.context.scene.collection.objects.link(ob)
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def strip(name, curve, width, thick=0.0, n_side=0, up=None, lift=0.0015):
    """A thin strip of hair lying on the skin (brows, a moustache): a flat ribbon along a curve, a hair's
    breadth off the face, broad at the root and tapering to a point; UVs along it for the strand texture.
    (thick, n_side, up: unused, kept for old calls.)"""
    lifted = [c + (c - HEAD_C).normalized() * lift for c in curve]
    ob = card(lifted, width * 1.6, name)
    m = len(lifted)
    for v in ob.data.vertices:                 # (to a point: card() keeps half its width at the tip)
        i = round(v.index // 2)
        t = i / (m - 1)
        c = lifted[i]
        v.co = c + (v.co - c) * ((1.0 - t) ** 0.7 / max(1.0 - 0.45 * t ** 1.5, 1e-3) + 0.03)
    return ob


def _curve(pts, n=9):
    """A smooth curve through a few points (Catmull-Rom), n points along it."""
    P_ = [Vector(p) for p in pts]
    out = []
    for i in range(n):
        t = i / (n - 1) * (len(P_) - 1)
        k = min(int(t), len(P_) - 2)
        f = t - k
        p0, p1, p2, p3 = P_[max(k - 1, 0)], P_[k], P_[k + 1], P_[min(k + 2, len(P_) - 1)]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (-p0 + 3 * p1 - 3 * p2 + p3) * f ** 3))
    return out


def conform(ob, body, gap=0.0008, rows=None):
    """Lay a strip onto the face: each vertex moved along the line from the head's centre onto the body's
    surface (the first hit from outside), then a hair's breadth off it, so it hugs the brow ridge or the
    lip instead of floating as a flat chord."""
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(body, dg)
    for v in ob.data.vertices:
        d = (v.co - HEAD_C).normalized()
        hit, nrm, _, _ = bvh.ray_cast(v.co + d * 0.03, -d, 0.08)
        if hit is not None:
            v.co = hit + nrm.normalized() * gap


def tuft(name, curve, width, thick, body, n_side=8):
    """A 3-D tuft of hair on the face (a brow, half a moustache): its centre line laid onto the body's
    surface, then a flattened tube around it (broad side along the skin, its underside touching it),
    broad at the root and tapering to a point; UVs along it for the strand texture."""
    from mathutils.bvhtree import BVHTree
    bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
    on = []
    for c in curve:
        d = (c - HEAD_C).normalized()
        hit, nrm, _, _ = bvh.ray_cast(c + d * 0.03, -d, 0.08)
        on.append((hit, nrm.normalized()) if hit is not None else (c, d))
    rings = []
    m = len(on)
    for i, (p, nrm) in enumerate(on):
        t = i / (m - 1)
        d = (on[min(i + 1, m - 1)][0] - on[max(i - 1, 0)][0]).normalized()
        side = d.cross(nrm).normalized()
        up = side.cross(d).normalized()
        w = width * (1.0 - t) ** 0.7 * (0.8 + 0.2 * math.sin(math.pi * min(t * 1.8, 1.0))) + 0.0005
        th = thick * (1.0 - 0.6 * t) + 0.0004
        rings.append(_ring(p + up * th * 0.7, side, up, w, th, n_side, sq=2.4))
    ob = loft(name, rings)
    me = ob.data
    uv = me.uv_layers.new(name="UV")
    nr = m * n_side
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            uv.data[li].uv = (((vi % n_side) / n_side * 0.3, (vi // n_side) / (m - 1) * 0.9) if vi < nr
                              else (0.15, 0.0 if vi == nr else 0.9))
    for p in me.polygons:
        p.use_smooth = True
    return ob


def brows_mesh(race, body):
    """Brows: a thick tuft over each eye, heaviest over the nose, tapering to a point at the temple (an
    elf's sweeping up and out)."""
    k = RACES[race]["brows"]
    elf = RACES[race]["ears"] == "long"
    parts = []
    for sx in (-1, 1):
        pts = [(0.009 * sx, -0.103, 1.681), (0.027 * sx, -0.102, 1.688), (0.045 * sx, -0.093, 1.69 + (0.008 if elf else 0.0)),
               (0.059 * sx, -0.078, 1.686 + (0.016 if elf else 0.0))]
        parts.append(tuft("brow", _curve(pts, 13), 0.0058 * k, 0.0026 * k, body))
    return join(parts, "Brows")


def moustache_mesh(body):
    """A moustache: from under the nose out along the upper lip, curling down past the corners of the mouth
    to tapered points."""
    parts = []
    for sx in (-1, 1):
        pts = [(0.002 * sx, -0.106, 1.6145), (0.014 * sx, -0.105, 1.6135), (0.025 * sx, -0.099, 1.609),
               (0.032 * sx, -0.092, 1.6)]
        parts.append(tuft("tache", _curve(pts, 13), 0.0056, 0.0032, body))
    return join(parts, "Moustache")


def eyes_mesh(race, iris):
    """Painted-game eyes: a slightly domed almond in each socket, tucked under the lids (not a ball), with
    the iris and pupil, a dark lash line along the top and the lid's shadow painted in vertex colours."""
    bm = bmesh.new()
    col_of = {}
    W, H = 0.0145, 0.0074          # half width, half height of the almond (its edges tuck under the lids)
    for sx in (-1, 1):
        c = Vector((0.031 * sx, -0.0762, 1.6645))
        grid = []
        nu, nv = 14, 8
        for j in range(nv + 1):
            row = []
            for i in range(nu + 1):
                u = i / nu * 2 - 1            # -1 inner corner .. 1 outer corner
                v = j / nv * 2 - 1            # -1 bottom .. 1 top
                h = H * (1 - abs(u) ** 2.2) ** 0.75 + 0.0012
                x = u * W
                z = v * h + 0.0018 * u * sx * 0 + 0.0012 * (u)             # (the outer corner a touch higher)
                y = -0.0028 * (1 - u * u) * (1 - v * v * 0.5)               # domed
                pos = c + Vector((x * sx, y, z))
                vert = bm.verts.new(pos)
                # colour: sclera, iris, pupil; the lash line and the lid's shadow along the top
                rr = math.hypot(x - 0.0005 * sx, z - 0.0004) / 0.0058
                if rr < 0.4:
                    colr = (0.04, 0.03, 0.03)
                elif rr < 1.0:
                    k = (rr - 0.4) / 0.6
                    colr = tuple(iris[q] * (1.15 - 0.55 * k) for q in range(3))
                else:
                    colr = (0.86, 0.83, 0.78)
                shade = 1.0 - 0.45 * max(0.0, v) ** 2
                colr = tuple(c_ * shade for c_ in colr)
                if v > 0.72:
                    colr = (0.08, 0.05, 0.04)
                col_of[vert] = colr
                row.append(vert)
            grid.append(row)
        for j in range(nv):
            for i in range(nu):
                f = (grid[j][i], grid[j][i + 1], grid[j + 1][i + 1], grid[j + 1][i])
                bm.faces.new(f if sx > 0 else f[::-1])
    me = bpy.data.meshes.new("eyes")
    bm.to_mesh(me)
    ob = bpy.data.objects.new("Eyes", me)
    bpy.context.scene.collection.objects.link(ob)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    verts = list(col_of.values())
    for poly in me.polygons:
        for li in poly.loop_indices:
            col.data[li].color = (*verts[me.loops[li].vertex_index], 1.0)
    for p in me.polygons:
        p.use_smooth = True
    return ob


# ------------------------------------------------------------------ paint, regions, rig

REGIONS = {  # body material slot -> the bones whose skin it is (armour hides slots: CharKit)
    "skin_head": ("Head", "neck_01"),
    "skin_torso": ("spine_01", "spine_02", "spine_03", "clavicle"),
    "skin_arms": ("upperarm", "lowerarm"),
    "skin_hands": ("hand", "index", "middle", "ring", "pinky", "thumb"),
    "skin_legs": ("thigh", "calf"),
    "skin_feet": ("foot", "ball"),
    "underwear": (),
}


def _region(bone, z):
    for slot, pre in REGIONS.items():
        if bone.startswith(pre) if pre else False:
            return slot
    return "skin_torso"


def paint_skin(ob):
    """Painted shading in vertex colours: creases and hollows darker, a cool shade toward the feet, warmth
    on the knuckles, elbows, knees, nose, ears and cheeks."""
    me = ob.data
    n = len(me.vertices)
    nb = [[] for _ in range(n)]
    for e in me.edges:
        a, b = e.vertices
        nb[a].append(b)
        nb[b].append(a)
    cav = [0.0] * n
    for i, v in enumerate(me.vertices):
        if nb[i]:
            avg = sum((me.vertices[j].co for j in nb[i]), Vector()) / len(nb[i])
            cav[i] = (v.co - avg).dot(v.normal)
    for _ in range(3):
        cav = [(cav[i] + sum(cav[j] for j in nb[i]) / max(len(nb[i]), 1)) * 0.5 for i in range(n)]
    scale = sorted(abs(c) for c in cav)[int(n * 0.95)] or 1e-6
    warm_pts = [((0.0, -0.11, 1.633), 0.025), ((0.045, -0.075, 1.64), 0.025), ((-0.045, -0.075, 1.64), 0.025),
                ((0.08, 0.0, 1.655), 0.03), ((-0.08, 0.0, 1.655), 0.03), ((0.466, 0.07, 1.441), 0.05),
                ((-0.466, 0.07, 1.441), 0.05), ((0.089, -0.03, 0.53), 0.06), ((-0.089, -0.03, 0.53), 0.06),
                ((0.88, 0.07, 1.44), 0.06), ((-0.88, 0.07, 1.44), 0.06)]
    shade = []
    for i, v in enumerate(me.vertices):
        c = max(-1.0, min(1.0, cav[i] / scale))
        g = 0.84 + 0.16 * min(max((v.co.z - 0.1) / 1.5, 0.0), 1.0)
        g *= 1.0 + 0.18 * c if c < 0 else 1.0 + 0.06 * c
        w = 0.0
        for q, r in warm_pts:
            d = (v.co - Vector(q)).length
            w = max(w, max(0.0, 1.0 - d / r))
        shade.append((min(1.0, g * (1.0 + 0.1 * w)), g * (1.0 - 0.06 * w), g * (1.0 - 0.1 * w)))
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for li, lp in enumerate(me.loops):
        col.data[li].color = (*shade[lp.vertex_index], 1.0)
    me.color_attributes.active_color = col


def solid_paint(ob, rgb=(1.0, 1.0, 1.0)):
    me = ob.data
    if me.color_attributes.get("Col"):
        return
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    for li in range(len(me.loops)):
        col.data[li].color = (*rgb, 1.0)


def set_slots(ob, names):
    ob.data.materials.clear()   # (a boolean union leaves an empty slot behind)
    for nm in names:
        mat = bpy.data.materials.get(nm) or bpy.data.materials.new(nm)
        ob.data.materials.append(mat)


def _rigid_head(ob, z0=1.575, z1=1.605):
    """The head moves as one piece with the Head bone (above z1; blended with the bone-heat weights below,
    down to z0), so the skin can't slide under the brows, eyes and hair, which follow the Head bone."""
    head = ob.vertex_groups.get("Head") or ob.vertex_groups.new(name="Head")
    for v in ob.data.vertices:
        if v.co.z <= z0 or abs(v.co.x) > 0.2:
            continue
        k = min((v.co.z - z0) / (z1 - z0), 1.0)
        for g in v.groups:
            if g.group != head.index:
                ob.vertex_groups[g.group].add([v.index], g.weight * (1.0 - k), "REPLACE")
        cur = next((g.weight for g in v.groups if g.group == head.index), 0.0)
        head.add([v.index], cur * (1.0 - k) + k, "REPLACE")


def rig(arm, ob, auto=True, bone="Head", blend=None):
    """Bind to the skeleton: bone heat (the body) or all to one bone (hair, eyes, a helmet...)."""
    for o in bpy.context.selected_objects:
        o.select_set(False)
    if auto:
        ob.select_set(True)
        arm.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.object.parent_set(type="ARMATURE_AUTO")
        _rigid_head(ob)
        return
    ob.parent = arm
    ob.matrix_parent_inverse = arm.matrix_world.inverted()
    g = ob.vertex_groups.new(name=bone)
    g.add(list(range(len(ob.data.vertices))), 1.0, "REPLACE")
    if blend:   # (long hair: its lower part follows the upper back)
        bn, z0, z1 = blend
        g2 = ob.vertex_groups.new(name=bn)
        for v in ob.data.vertices:
            t = min(max((z1 - v.co.z) / (z1 - z0), 0.0), 1.0)
            if t > 0:
                g2.add([v.index], t, "REPLACE")
                g.add([v.index], 1.0 - t, "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm


def assign_regions(ob):
    """Material slot per body region (by each face's strongest bone); the boxers by height."""
    set_slots(ob, list(REGIONS))
    names = {g.index: g.name for g in ob.vertex_groups}
    me = ob.data
    dom = []
    for v in me.vertices:
        best = max(v.groups, key=lambda g: g.weight) if len(v.groups) else None
        dom.append(names.get(best.group, "spine_01") if best else "spine_01")
    order = list(REGIONS)
    for p in me.polygons:
        cz = sum(me.vertices[i].co.z for i in p.vertices) / len(p.vertices)
        bones = [dom[i] for i in p.vertices]
        b = max(set(bones), key=bones.count)
        slot = _region(b, cz)
        # Boxers: the hips and the top of the thighs (a little lower on the outside of the leg)
        cx = abs(sum(me.vertices[i].co.x for i in p.vertices) / len(p.vertices))
        if 0.76 + 0.03 * min(cx / 0.15, 1) < cz < 1.02 and (b.startswith(("pelvis", "thigh", "spine_01")) or cz < 0.98):
            if not b.startswith(("hand", "index", "middle", "ring", "pinky", "thumb", "lowerarm")):
                slot = "underwear"
        p.material_index = order.index(slot)
    # A darker waistband painted into the vertex colours
    col = me.color_attributes["Col"]
    for p in me.polygons:
        if order[p.material_index] != "underwear":
            continue
        for li in p.loop_indices:
            z = me.vertices[me.loops[li].vertex_index].co.z
            if z > 0.975:
                c = col.data[li].color
                col.data[li].color = (c[0] * 0.55, c[1] * 0.55, c[2] * 0.55, 1.0)


def export(path, objs, arm):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_skins=True,
                              export_animations=False, export_apply=True, export_vertex_color="ACTIVE",
                              export_yup=True)


IRIS = {"human": (0.32, 0.22, 0.12), "elf": (0.1, 0.55, 0.5)}


def build_character(arm, B, race):
    R = RACES[race]
    body = build_body_lowpoly(B, race) if MODE == "low" else build_body(B, race)
    paint_skin(body)
    rig(arm, body)
    assign_regions(body)
    unwrap(body)
    maps = bake_maps(body, SKIN_TEX)
    paint_skin_texture(race, maps, os.path.join(OUT, "tex", "skin_%s.png" % race))
    parts = [body]
    hair = hair_mesh(race, R["hair"])
    beard = beard_mesh(race, R["beard"])
    tache = moustache_mesh(body) if R["beard"] else None
    cards = hair_cards(race, R["hair"])
    if cards is not None:
        solid_paint(cards)
        set_slots(cards, ["hair_card"])
        rig(arm, cards, auto=False, blend=("spine_03", 1.38, 1.56) if R["hair"] == "long" else None)
        parts.append(cards)
    if hair is not None:
        uv_hair(hair, "parted" if R["hair"] == "parted" else "scalp")
    if beard is not None:
        uv_hair(beard, "beard")
    brows = brows_mesh(race, body)
    for ob, nm in ((hair, "Hair"), (beard, "Beard"), (tache, "Moustache"), (brows, "Brows")):
        if ob is None:
            continue
        ob.name = nm
        solid_paint(ob)
        set_slots(ob, ["hair"])
        rig(arm, ob, auto=False, blend=("spine_03", 1.38, 1.56) if nm == "Hair" and R["hair"] == "long" else None)
        parts.append(ob)
    eyes = eyes_mesh(race, IRIS[race])
    set_slots(eyes, ["eye"])
    rig(arm, eyes, auto=False)
    parts.append(eyes)
    return parts


# ------------------------------------------------------------------ painted skin

SKIN_TEX = 1024
# Per race: the skin's light, middle and shadow tones and a cool tone for the lower legs (painted-game
# skin: warm reds in the creases, cooler toward the feet). Elves: pale, with lilac shadows.
SKIN_PAL = {
    "human": {"light": (0.98, 0.8, 0.6), "mid": (0.82, 0.58, 0.4), "shadow": (0.42, 0.22, 0.16), "cool": (0.62, 0.5, 0.52),
              "warm": (0.86, 0.42, 0.36), "lips": (0.7, 0.38, 0.34), "stubble": (0.42, 0.36, 0.36)},
    "elf": {"light": (0.98, 0.92, 0.92), "mid": (0.84, 0.72, 0.78), "shadow": (0.42, 0.32, 0.48), "cool": (0.64, 0.62, 0.76),
            "warm": (0.9, 0.6, 0.66), "lips": (0.66, 0.46, 0.56), "stubble": None},
}
CLOTH = {"base": (0.5, 0.37, 0.2), "belt": (0.3, 0.19, 0.12)}


def _boost_islands(ob, pick, k):
    """Scale up the UV islands whose faces pick() chooses (by face centre), each about its own centre."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uv = bm.loops.layers.uv.active
    bm.faces.ensure_lookup_table()
    seen = set()
    for f in bm.faces:
        if f.index in seen:
            continue
        isl, stack = [], [f]
        seen.add(f.index)
        while stack:                       # faces joined by an edge whose UVs match on both sides
            g = stack.pop()
            isl.append(g)
            for lp in g.loops:
                for o in lp.edge.link_faces:
                    if o.index in seen:
                        continue
                    a = [l[uv].uv.copy() for l in g.loops if l.edge == lp.edge]
                    b = [l for l in o.loops if l.edge == lp.edge]
                    ua = {tuple(round(c, 5) for c in lp[uv].uv), tuple(round(c, 5) for c in lp.link_loop_next[uv].uv)}
                    ub = {tuple(round(c, 5) for c in b[0][uv].uv), tuple(round(c, 5) for c in b[0].link_loop_next[uv].uv)}
                    if ua == ub:
                        seen.add(o.index)
                        stack.append(o)
        if sum(1 for g in isl if pick(g.calc_center_median())) * 2 < len(isl):
            continue
        c = sum((l[uv].uv for g in isl for l in g.loops), Vector((0, 0))) / sum(len(g.loops) for g in isl)
        for g in isl:
            for l in g.loops:
                l[uv].uv = c + (l[uv].uv - c) * k
    bm.to_mesh(ob.data)


def unwrap(ob, margin=0.006, face_boost=2.4):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin)
    bpy.ops.object.mode_set(mode="OBJECT")
    if face_boost != 1.0:
        _boost_islands(ob, lambda c: c.z > 1.54, face_boost)
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.pack_islands(rotate=True, margin=margin)
        bpy.ops.object.mode_set(mode="OBJECT")


def bake_maps(ob, n):
    """Bake the mesh into its UV layout: world position, normal (from emission) and ambient occlusion,
    plus which texels it covers. Returns numpy arrays (rows bottom to top, as Blender stores images)."""
    import numpy as np
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.device = "CPU"
    scn.cycles.samples = 24
    if scn.world is None:
        scn.world = bpy.data.worlds.new("w")
    saved = [sl.material for sl in ob.material_slots]
    mat = bpy.data.materials.new("bake")
    mat.use_nodes = True
    nt = mat.node_tree
    for nd in list(nt.nodes):
        nt.nodes.remove(nd)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    tex = nt.nodes.new("ShaderNodeTexImage")
    nt.links.new(em.outputs[0], out.inputs[0])
    nt.nodes.active = tex
    for sl in ob.material_slots:
        sl.material = mat
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    res = {}
    for key, src in (("pos", "Position"), ("nrm", "Normal"), ("cover", None), ("ao", None)):
        img = bpy.data.images.new("bake_" + key, n, n, alpha=False, float_buffer=True)
        tex.image = img
        for lk in list(nt.links):
            if lk.to_node == em:
                nt.links.remove(lk)
        if src:
            nt.links.new(geo.outputs[src], em.inputs["Color"])
        else:
            em.inputs["Color"].default_value = (1, 1, 1, 1)
        bpy.ops.object.bake(type="AO" if key == "ao" else "EMIT", margin=6, use_clear=True)
        px = np.array(img.pixels[:], dtype=np.float32).reshape(n, n, 4)
        res[key] = px[..., :3] if key in ("pos", "nrm") else px[..., 0]
        bpy.data.images.remove(img)
    for sl, m in zip(ob.material_slots, saved):
        sl.material = m
    bpy.data.materials.remove(mat)
    return res


def _segdist(P, a, b):
    import numpy as np
    a = np.array(a, dtype=np.float32)
    b = np.array(b, dtype=np.float32)
    ab = b - a
    t = np.clip(((P - a) @ ab) / max(float(ab @ ab), 1e-9), 0.0, 1.0)
    return np.linalg.norm(P - (a + t[..., None] * ab), axis=-1)


def _vnoise(P, f, seed=0):
    """Smooth 3-D value noise over world positions (numpy), 0..1."""
    import numpy as np
    q = P * f + seed * 17.13
    i = np.floor(q).astype(np.int64)
    t = q - i
    t = t * t * (3 - 2 * t)

    def h(dx, dy, dz):
        x = (i[..., 0] + dx) * 73856093 ^ (i[..., 1] + dy) * 19349663 ^ (i[..., 2] + dz) * 83492791
        return ((x * 2654435761) % 1000003) / 1000003.0
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                w = (t[..., 0] if dx else 1 - t[..., 0]) * (t[..., 1] if dy else 1 - t[..., 1]) * (t[..., 2] if dz else 1 - t[..., 2])
                out = out + w * h(dx, dy, dz)
    return out


# Painted muscle separations (dark lines laid on the surface): (a, b, width, strength); mirrored for x != 0
MUSCLE_LINES = [
    ((0.015, -0.125, 1.3), (0.08, -0.13, 1.285), 0.009, 0.32),     # under the pecs
    ((0.08, -0.13, 1.285), (0.145, -0.1, 1.31), 0.009, 0.3),
    ((0.145, -0.1, 1.31), (0.17, -0.07, 1.37), 0.008, 0.25),
    ((0.0, -0.135, 1.28), (0.0, -0.13, 1.43), 0.006, 0.25),        # breastbone
    ((0.0, -0.115, 1.03), (0.0, -0.125, 1.27), 0.005, 0.28),       # down the middle of the abs
    ((0.0, -0.118, 1.17), (0.066, -0.108, 1.172), 0.004, 0.25),    # across them
    ((0.0, -0.116, 1.115), (0.062, -0.106, 1.118), 0.004, 0.22),
    ((0.0, -0.121, 1.225), (0.07, -0.112, 1.228), 0.004, 0.2),
    ((0.08, -0.1, 1.26), (0.068, -0.1, 1.03), 0.008, 0.25),        # the edge of the abs
    ((0.068, -0.1, 1.03), (0.02, -0.105, 0.95), 0.008, 0.22),      # the groin line
    ((0.02, -0.075, 1.475), (0.14, -0.045, 1.465), 0.006, 0.18),   # under the collarbone
    ((0.15, -0.075, 1.37), (0.2, -0.065, 1.47), 0.008, 0.25),      # the front of the deltoid
    ((0.0, 0.12, 1.0), (0.0, 0.11, 1.46), 0.007, 0.3),             # the spine
    ((0.06, 0.125, 1.43), (0.1, 0.125, 1.3), 0.006, 0.2),          # shoulder blades
    ((0.1, 0.125, 1.3), (0.15, 0.1, 1.28), 0.006, 0.18),
    ((0.25, 0.06, 1.4), (0.44, 0.07, 1.405), 0.007, 0.22),         # biceps / triceps, under the arm
    ((0.25, 0.0, 1.47), (0.42, 0.02, 1.475), 0.006, 0.15),         # over it
    ((0.5, 0.05, 1.475), (0.68, 0.06, 1.47), 0.006, 0.18),         # forearm
    ((0.06, -0.08, 0.6), (0.1, -0.085, 0.7), 0.008, 0.22),         # above the knee
    ((0.089, 0.07, 0.47), (0.089, 0.065, 0.3), 0.006, 0.2),        # the calf
    ((0.04, 0.12, 0.84), (0.13, 0.11, 0.85), 0.008, 0.3),          # under the glutes
]
# The face: creases, folds and shadows (same form as MUSCLE_LINES)
FACE_LINES = [
    ((0.0, -0.088, 1.712), (0.04, -0.08, 1.714), 0.0022, 0.14),     # forehead creases
    ((0.0, -0.085, 1.727), (0.036, -0.077, 1.728), 0.0022, 0.1),
    ((0.007, -0.097, 1.682), (0.009, -0.095, 1.697), 0.0018, 0.2),   # frown lines between the brows
    ((0.016, -0.1, 1.628), (0.03, -0.094, 1.6), 0.0028, 0.32),       # nose to the mouth corners
    ((0.02, -0.09, 1.654), (0.044, -0.085, 1.653), 0.003, 0.16),     # under the eyes
    ((0.06, -0.03, 1.574), (0.02, -0.084, 1.563), 0.006, 0.3),       # the shadow under the jawline
    ((0.0, -0.093, 1.589), (0.012, -0.092, 1.59), 0.003, 0.2),       # under the lower lip
    ((0.02, -0.092, 1.676), (0.05, -0.084, 1.678), 0.004, 0.2),      # the brow's shadow on the lids
]
FACE_DARK = [((0.052, -0.066, 1.612), 0.016, 0.16), ((0.064, -0.04, 1.63), 0.015, 0.1)]       # cheek hollows, temples
FACE_LIGHT = [((0.0, -0.104, 1.655), 0.008), ((0.0, -0.096, 1.576), 0.012), ((0.05, -0.078, 1.648), 0.012),
              ((0.0, -0.096, 1.7), 0.018)]                                                   # bridge, chin, cheekbones, brow

# Warm patches (knees, elbows, knuckles, nose, ears, cheeks) and soft highlights on the big masses
WARM = [((0.0, -0.112, 1.634), 0.016), ((0.045, -0.08, 1.638), 0.02), ((0.08, 0.0, 1.655), 0.02), ((0.466, 0.07, 1.441), 0.04),
        ((0.089, -0.06, 0.53), 0.045), ((0.87, 0.07, 1.44), 0.05), ((0.09, -0.15, 0.03), 0.05)]
HIGHLIGHT = [((0.08, -0.14, 1.345), 0.05), ((0.215, 0.04, 1.47), 0.05), ((0.035, -0.12, 1.2), 0.03), ((0.035, -0.115, 1.145), 0.03),
             ((0.1, -0.09, 0.76), 0.07), ((0.33, 0.0, 1.47), 0.05), ((0.56, 0.05, 1.48), 0.05), ((0.0, -0.1, 1.69), 0.03)]


def paint_skin_texture(race, maps, path):
    """Paint the skin (and the boxers) from the baked maps, texel by texel in 3-D: tones from the light
    falling from above and the occlusion, warm reds in the hollows, cooler toward the feet, muscle
    separations, warm knees, knuckles, nose and cheeks, lips, the eye sockets, stubble; the boxers in cloth
    with a leather belt, a seam and a dark hem."""
    import numpy as np
    pal = {k: (np.array(v, dtype=np.float32) if v else None) for k, v in SKIN_PAL[race].items()}
    P, N, AO, cov = maps["pos"], maps["nrm"], maps["ao"], maps["cover"]
    x, y, z = P[..., 0], P[..., 1], P[..., 2]
    ax = np.abs(x)
    Pm = np.stack([ax, y, z], axis=-1)               # (mirrored: features are listed for one side)

    def sm(v, a, b):
        t = np.clip((v - a) / (b - a), 0.0, 1.0)
        return t * t * (3 - 2 * t)
    top = np.clip(N[..., 2] * 0.5 + 0.5, 0, 1)
    key = np.clip(N @ np.array([0.25, -0.45, 0.86], dtype=np.float32), 0, 1)   # painted-in light: above, in front
    val = np.clip(-0.05 + 0.45 * AO ** 1.5 + 0.35 * key + 0.25 * top ** 1.5, 0, 1)
    blot = _vnoise(P, 18.0, 1) * 0.6 + _vnoise(P, 45.0, 2) * 0.4          # painterly unevenness
    val = np.clip(val + (blot - 0.5) * 0.12, 0, 1)
    for c, r in HIGHLIGHT:
        val += 0.13 * np.exp(-np.sum((Pm - np.array(c)) ** 2, axis=-1) / (r * r))
    for c, r in FACE_LIGHT:
        val += 0.1 * np.exp(-np.sum((Pm - np.array(c)) ** 2, axis=-1) / (r * r))
    lines = np.zeros_like(val)
    for a, b, w, k in MUSCLE_LINES:
        lines = np.maximum(lines, min(k * 1.15, 0.4) * np.exp(-(_segdist(Pm, a, b) / (w * 2.6)) ** 2))
    for a, b, w, k in FACE_LINES:
        lines = np.maximum(lines, min(k * 1.4, 0.5) * np.exp(-(_segdist(Pm, a, b) / w) ** 2))
    for c, r, k in FACE_DARK:
        lines = np.maximum(lines, k * np.exp(-np.sum((Pm - np.array(c)) ** 2, axis=-1) / (r * r)))
    val = np.clip(val - lines * 0.9, 0, 1)
    t1 = sm(val, 0.15, 0.6)[..., None]
    t2 = sm(val, 0.6, 0.95)[..., None]
    col = pal["shadow"] * (1 - t1) + pal["mid"] * t1
    col = col * (1 - t2) + pal["light"] * t2
    # Warm in the hollows and the soft places, cool toward the feet
    hollow = np.clip(1.0 - AO, 0, 1)[..., None]
    col = col * (1 - 0.2 * hollow) + pal["warm"] * 0.2 * hollow * 0.8
    warm = np.zeros_like(val)
    for c, r in WARM:
        warm = np.maximum(warm, np.exp(-np.sum((Pm - np.array(c)) ** 2, axis=-1) / (r * r)))
    col = col * (1 - 0.3 * warm[..., None]) + pal["warm"] * 0.3 * warm[..., None]
    cool = (sm(0.75 - z, 0.0, 0.6) * 0.3)[..., None]
    col = col * (1 - cool) + col * pal["cool"] / pal["mid"] * cool
    # Face: lips, the shadow round the eyes, stubble (humans)
    lips = np.exp(-((x / 0.022) ** 2 + ((z - 1.601) / 0.007) ** 2 + ((y + 0.094) / 0.02) ** 2))[..., None]
    col = col * (1 - 0.6 * lips) + pal["lips"] * 0.6 * lips
    eye = np.exp(-(((ax - 0.031) / 0.02) ** 2 + ((z - 1.666) / 0.013) ** 2 + ((y + 0.088) / 0.03) ** 2))[..., None]
    col = col * (1 - 0.25 * eye)
    if pal["stubble"] is not None:
        st = (sm(1.618 - z, 0.0, 0.012) * sm(z - 1.55, 0.0, 0.01) * sm(-y, 0.02, 0.05) * (1 - lips[..., 0]))[..., None]
        col = col * (1 - 0.35 * st) + pal["stubble"] * 0.35 * st
    if pal["stubble"] is not None:
        fur = (np.exp(-((x / 0.07) ** 2 + ((z - 1.35) / 0.07) ** 2)) * sm(-y, 0.08, 0.11)
               + np.exp(-((x / 0.015) ** 2 + ((z - 1.15) / 0.12) ** 2)) * sm(-y, 0.08, 0.11) * 0.7)
        fur = (fur * (0.5 + 0.5 * _vnoise(P, 400.0, 9)))[..., None]
        col = col * (1 - 0.22 * fur) + pal["stubble"] * 0.22 * fur
    nip = np.exp(-(((ax - 0.085) / 0.007) ** 2 + ((z - 1.322) / 0.007) ** 2 + ((y + 0.13) / 0.03) ** 2))[..., None]
    col = col * (1 - 0.35 * nip) + pal["shadow"] * 0.35 * nip
    # The boxers: cloth with folds, a leather belt with a stitched edge, a seam down the front, a dark hem
    bottom = 0.745 + 0.05 * np.clip(ax / 0.15, 0, 1)
    box = (sm(z, bottom, bottom + 0.004) * sm(1.022 - z, 0.0, 0.004) * sm(0.24 - ax, 0.0, 0.01))[..., None]
    folds = _vnoise(np.stack([x * 3, y * 3, z * 0.6], -1), 60.0, 4)
    cv = np.clip(0.25 + 0.5 * AO + 0.35 * top + (folds - 0.5) * 0.3, 0, 1)[..., None]
    cloth = np.array(CLOTH["base"]) * (0.55 + 0.6 * cv)
    belt = sm(z, 0.972, 0.976)[..., None]
    beltc = np.array(CLOTH["belt"]) * (0.7 + 0.5 * cv)
    beltc = beltc + 0.12 * np.exp(-((z - 1.012) / 0.0025) ** 2)[..., None]          # its top edge catching light
    stitch = (np.sin(np.arctan2(y, x) * 140) > 0.4) * np.exp(-((z - 0.98) / 0.0015) ** 2)
    beltc = beltc + 0.15 * stitch[..., None]
    cloth = cloth * (1 - belt) + beltc * belt
    hem = np.exp(-((z - bottom - 0.006) / 0.004) ** 2)[..., None]
    seam = (np.exp(-(x / 0.004) ** 2) * sm(-y, 0.05, 0.08) * sm(z, 0.88, 0.9))[..., None]
    cloth = cloth * (1 - 0.45 * np.maximum(hem, seam))
    col = col * (1 - box) + cloth * box
    col = np.where((cov > 0.5)[..., None], col, pal["mid"])
    col = np.clip(col, 0, 1)
    rgba = np.ones(col.shape[:2] + (4,), dtype=np.float32)
    rgba[..., :3] = col
    n = col.shape[0]
    img = bpy.data.images.new("skin_" + race, n, n, alpha=True)
    img.pixels = rgba.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()


# ------------------------------------------------------------------ hair cards

HAIR_CARD_TEX = os.path.join(OUT, "tex", "hair_card.png")


def _scalp(az, el, off):
    """A point on (just off) the scalp: azimuth round the head (0 = front, + toward the left ear), elevation
    (0 = eye level, 90 = the crown), off = metres out from the skin."""
    a, e = math.radians(az), math.radians(el)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    rx, ry, rz = 0.08, 0.092, 0.108
    if d.y > 0:
        ry *= 1.0
    r = 1.0 / math.sqrt((d.x / rx) ** 2 + (d.y / ry) ** 2 + (d.z / rz) ** 2)
    return HEAD_C + Vector((0, -0.002, 0)) + d * (r + off)


def card(path, width, name="lock", twist=0.0):
    """A hair plate: a thin, double-sided ribbon along a path lying close to the head, broad at the root and
    narrowing toward its tip (the texture's clumps and alpha make the ragged ends). Its normals point out
    from the head rather than off the plate, so a lock is lit like part of one head of hair, not like a
    card seen edge-on. u across the plate, v from the root (0) to the tip (1)."""
    bm = bmesh.new()
    rows, outs = [], []
    n = len(path)
    for i, c in enumerate(path):
        t = i / (n - 1)
        d = (path[min(i + 1, n - 1)] - path[max(i - 1, 0)]).normalized()
        rel = c - HEAD_C
        if c.z < HEAD_C.z:                 # (hanging below the skull: out is horizontal, away from the neck)
            rel = Vector((rel.x, rel.y, rel.z * 0.25))
        out = rel.normalized()
        side = d.cross(out).normalized()
        w = width * (1.0 - 0.45 * t ** 1.5)
        rows.append((bm.verts.new(c - side * w), bm.verts.new(c + side * w)))
        outs.append(out)
    uvl = bm.loops.layers.uv.new("UV")
    for i in range(n - 1):
        f = bm.faces.new((rows[i][0], rows[i][1], rows[i + 1][1], rows[i + 1][0]))
        for lp, (u, k) in zip(f.loops, ((0, i), (1, i), (1, i + 1), (0, i + 1))):
            lp[uvl].uv = (u, k / (n - 1))     # (the texture's root is its bottom row: uv v = 0)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = True
    vout = {}
    for i, (a_, b_) in enumerate(rows):
        vout[a_.index] = outs[i]
        vout[b_.index] = outs[i]
    me.normals_split_custom_set([tuple(vout[lp.vertex_index]) for lp in me.loops])
    return ob


def hair_cards(race, style):
    """Locks of hair over the cap (the MMO way: a painted cap and a few cards with ragged, see-through
    ends): they break the cap's hard edge at the fringe, the temples and the nape, and for long hair fall
    down the back and frame the face."""
    if not style:
        return None
    cards = []
    import random
    rr = random.Random(7 if race == "human" else 11)
    elf = RACES[race]["ears"] == "long"
    if style == "parted":
        # A middle parting: the cap carries the top (its strands flow out from the parting, uv_hair). Plates
        # only where the silhouette needs them: two swoops each side lifting off the parting and sweeping
        # back over the temple, curtains falling behind the ears to the jaw, a few hanging at the back.
        def path(pts_ang, off, drop_to=None):
            out = []
            for az, el, o in pts_ang:
                if el >= 0:
                    out.append(_scalp(az, el, o))
                else:
                    top = _scalp(az, 0, o)
                    out.append(top + Vector((0, 0, math.sin(math.radians(el)) * 0.17)))
            return out
        for sx in (-1, 1):
            # Layers interleave: each lock is an "upper" (starts high, lies out, ends shorter) or an "under"
            # lock (starts lower, lies closer, hangs longer), alternating, overlapping its neighbours, each
            # with its own width, curl and length, so the under-layer shows between the upper locks.
            for j in range(3):                                     # swoops off the parting, over the temples
                pts = []
                curl = rr.uniform(4, 10)
                for i in range(10):
                    t = i / 9
                    az = sx * (4 + j * 8 + 138 * t ** 1.1 + curl * math.sin(math.pi * t))
                    el = (62 - j * 5) - (80 + j * 6) * t ** 1.8
                    lift = 0.004 + (0.03 - 0.007 * j) * math.sin(math.pi * min(t * 1.6, 1.0)) * (1 - 0.5 * t)
                    pts.append((az, el, lift))
                cards.append(card(path(pts, 0), 0.036 - 0.005 * j + rr.uniform(-0.003, 0.003)))
            for k in range(7):                                     # the top, from the parting back over the crown
                upper = k % 2 == 0
                phi = 72 + k * 12 + rr.uniform(-3, 3)
                az_s = sx * (3.0 if phi <= 90 else 177.0)
                el_s = phi if phi <= 90 else 180 - phi
                end_az = sx * (128 + k * 6 + rr.uniform(-5, 5))
                end_el = (-16 if upper else -28) + rr.uniform(-5, 5)
                lie = 0.012 if upper else 0.006
                pts = [(az_s + (end_az - az_s) * t ** 0.85, el_s + (end_el - el_s) * t ** 1.6,
                        0.004 + lie * math.sin(math.pi * min(t * 1.3, 1.0))) for t in [i / 9 for i in range(10)]]
                cards.append(card(path(pts, 0), (0.032 if upper else 0.028) + rr.uniform(-0.003, 0.004)))
            for k in range(8):                                     # curtains behind the ears
                upper = k % 2 == 0
                az0 = 96 + k * 8.5 + rr.uniform(-3, 3)
                top_el = (52 if upper else 30) + rr.uniform(-4, 4)
                end_el = (-26 if upper else -40) + rr.uniform(-6, 6)
                lie = 0.009 if upper else 0.004
                drift = rr.uniform(-6, 10)
                pts = [(sx * (az0 + drift * t), top_el - (top_el - end_el) * t ** 1.3, lie + 0.006 * math.sin(math.pi * t))
                       for t in [i / 8 for i in range(9)]]
                cards.append(card(path(pts, 0), (0.03 if upper else 0.026) + rr.uniform(-0.004, 0.005)))
            for j in range(2):                                     # loose strands at the temples
                pts = []
                for i in range(8):
                    t = i / 7
                    if t < 0.45:
                        pts.append(_scalp(sx * (10 + 58 * t / 0.45 + j * 7), 52 - 30 * t / 0.45, 0.014))
                    else:
                        top = _scalp(sx * (68 + j * 7), 22, 0.014)
                        pts.append(top + Vector((0.004 * sx, 0.006 * (t - 0.45), -(t - 0.45) / 0.55 * 0.06)))
                cards.append(card(pts, 0.008))
        for k in range(12):                                        # the back, to the nape
            upper = k % 2 == 0
            az = 147 + k * 6 + rr.uniform(-2, 2)
            top_el = (58 if upper else 34) + rr.uniform(-4, 4)
            end_el = (-24 if upper else -36) + rr.uniform(-5, 5)
            lie = 0.009 if upper else 0.004
            drift = rr.uniform(-8, 8)
            pts = [(az + drift * t, top_el - (top_el - end_el) * t ** 1.3, lie + 0.005 * math.sin(math.pi * t))
                   for t in [i / 8 for i in range(9)]]
            cards.append(card(path(pts, 0), (0.034 if upper else 0.028) + rr.uniform(-0.004, 0.004)))
    if style == "swept":
        # Swept back from the hairline over the crown
        for layer in (0, 1):
            for k in range(12 - layer * 3):
                az = -60 + k * (120 / (11 - layer * 3)) + rr.uniform(-4, 4) + layer * 6
                el0 = 26 + 14 * min(abs(az) / 50.0, 1.0) ** 2 - 4 * math.exp(-(az / 12.0) ** 2)   # (the hairline)
                el0 += layer * 14
                lift = 0.016 + 0.012 * layer
                pts = [_scalp(az * (1 - t * 0.45), el0 + t * (118 - el0), 0.006 + lift * math.sin(math.pi * min(t * 1.15, 1)))
                       for t in [i / 8 for i in range(9)]]
                pts[0] = _scalp(az, el0 - 1, 0.003)   # (rooted on the hairline: covers the under-layer's edge)
                cards.append(card(pts, 0.024 + rr.uniform(0, 0.008) - 0.004 * layer))
        # Short and tidy at the temples and over the ears, flowing back; a ragged nape
        for sx in (-1, 1):
            for k in range(4):
                el = 40 - k * 9
                pts = [_scalp(sx * (72 + t * 72), el - t * 10, 0.007 + 0.004 * math.sin(math.pi * t)) for t in [i / 6 for i in range(7)]]
                cards.append(card(pts, 0.018))
        for k in range(7):
            az = 140 + k * (80 / 6) + rr.uniform(-4, 4)
            pts = [_scalp(az, 32 - t * 44, 0.006 + 0.006 * t) for t in [i / 6 for i in range(7)]]
            cards.append(card(pts, 0.02))
    if style == "long":
        # A centre parting, then long locks down the back to the shoulder blades
        for k in range(16):
            az = 90 + k * (180 / 15) + rr.uniform(-4, 4)
            pts = []
            for i in range(10):
                t = i / 9
                if t < 0.45:
                    pts.append(_scalp(az * (0.7 + 0.3 * t / 0.45) if az < 180 else az, 80 - t / 0.45 * 75, 0.01 + 0.006 * t))
                else:
                    top = _scalp(az, 5, 0.016)
                    pts.append(top + Vector((0, 0.01 * (t - 0.45), -(t - 0.45) / 0.55 * 0.2)))
            cards.append(card(pts, 0.034 + rr.uniform(0, 0.008)))
        # Two locks framing the face, from the parting down in front of the ears to the jaw
        for sx in (-1, 1):
            for j in range(2):
                pts = []
                for i in range(9):
                    t = i / 8
                    if t < 0.5:
                        pts.append(_scalp(sx * (25 + 40 * t / 0.5 + j * 8), 85 - t / 0.5 * 60, 0.012))
                    else:
                        top = _scalp(sx * (65 + j * 8), 25, 0.014)
                        pts.append(top + Vector((0.006 * sx * (t - 0.5), -0.004, -(t - 0.5) / 0.5 * 0.12)))
                cards.append(card(pts, 0.024))
    ob = join(cards, "HairCards")
    return ob


def paint_card_texture(path, n=512, seed=5):
    """A hair plate's texture: four broad clumps side by side, each lit down its middle and darker at its
    edges with soft strands along it, solid from the root and tapering to points of different lengths at
    the tip (alpha), grey (the game tints it). v = 0 root .. 1 tip."""
    import numpy as np
    rng = np.random.default_rng(seed)
    u = ((np.arange(n) + 0.5) / n)[None, :]
    v = ((np.arange(n) + 0.5) / n)[:, None]
    k = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi ** 2) * ((k[None, :] * 5.0) ** 2 + (k[:, None] * 80) ** 2))
    fine = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * g))
    fine = (fine - fine.min()) / (fine.max() - fine.min())
    alpha = np.zeros((n, n))
    val = np.full((n, n), 0.3)
    clumps = 2
    for i in range(clumps):
        cx = (i + 0.5) / clumps + rng.uniform(-0.02, 0.02)
        end = rng.uniform(0.8, 0.98)
        w0 = 0.55 / clumps + rng.uniform(0.0, 0.03)
        taper = np.clip((end - v) / (end - 0.45), 0, 1) ** 0.7      # full width until half way, then to a point
        w = w0 * np.where(v < 0.45, 1.0, taper) + 1e-4
        d = np.abs(u - cx - 0.015 * np.sin(v * 4 + i)) / w
        a = np.clip((1.0 - d) * 3.0, 0, 1) * np.clip((end - v) * 40, 0, 1)   # (soft edges, soft tips)
        alpha = np.maximum(alpha, a)
        shade = 0.68 + 0.24 * np.clip(1 - d, 0, 1) ** 0.8
        val = np.where(a > 0.01, np.maximum(val * (1 - a), shade * a), val)
    alpha = np.where(v < 0.35, 1.0, alpha)                           # (no gaps near the root)
    lines = np.clip((0.32 - fine) * 4.0, 0, 1)
    val = (val - 0.08 * lines) * (0.96 - 0.08 * v)          # (a few soft strand lines; no grain)
    rgba = np.ones((n, n, 4), dtype=np.float32)
    rgba[..., 0] = np.clip(val, 0, 1)
    rgba[..., 1] = np.clip(val * 0.98, 0, 1)
    rgba[..., 2] = np.clip(val * 0.95, 0, 1)
    rgba[..., 3] = np.clip(alpha, 0, 1)
    img = bpy.data.images.new("hair_card", n, n, alpha=True)
    img.pixels = rgba.ravel()                  # (row 0 is the image's bottom: uv v = 0, the root)
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()


BROW_TEX = os.path.join(OUT, "tex", "brow.png")


def paint_brow_texture(path, n=256, seed=8):
    """A brow or moustache strip: one solid clump of short hairs, darker along its lower edge, the hairs
    slanting a little, its edges feathered into separate hair tips (alpha). u across the strip, v along."""
    import numpy as np
    rng = np.random.default_rng(seed)
    u = ((np.arange(n) + 0.5) / n)[None, :]
    v = ((np.arange(n) + 0.5) / n)[:, None]
    k = np.fft.fftfreq(n)
    sl = u + 0.6 * v                                        # (hairs slanting along the strip)
    g = np.exp(-2 * (np.pi ** 2) * ((k[None, :] * 6.0) ** 2 + (k[:, None] * 6.0) ** 2))
    f = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * g))
    f = (f - f.min()) / (f.max() - f.min())
    hairs = 0.5 + 0.5 * np.sin(sl * 2 * np.pi * 22 + f * 6)
    edge = 1.0 - np.abs(u - 0.5) * 2.0                      # 1 in the middle, 0 at the edges
    alpha = np.clip((edge - 0.18 + 0.25 * (hairs - 0.5)) * 5.0, 0, 1)
    val = 0.55 + 0.25 * edge - 0.18 * (1 - u) + 0.12 * (hairs - 0.5)
    rgba = np.ones((n, n, 4), dtype=np.float32)
    rgba[..., 0] = np.clip(val, 0, 1)
    rgba[..., 1] = np.clip(val * 0.97, 0, 1)
    rgba[..., 2] = np.clip(val * 0.93, 0, 1)
    rgba[..., 3] = alpha
    img = bpy.data.images.new("brow", n, n, alpha=True)
    img.pixels = rgba.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()


# ------------------------------------------------------------------ hair texture

HAIR_TEX = os.path.join(OUT, "tex", "hair_strands.png")


def uv_hair(ob, kind):
    """Strand-texture UVs: v runs the way the hair grows (scalp: from the hairline back over the crown and
    down; beard: down the face), u across it."""
    me = ob.data
    uv = me.uv_layers.new(name="UV")
    for poly in me.polygons:
        us = []
        for li in poly.loop_indices:
            d = (me.vertices[me.loops[li].vertex_index].co - HEAD_C)
            if kind == "parted":          # (from the parting out to each side and down: v; front to back: u)
                dn = d.normalized()
                u = math.atan2(dn.y, dn.z) / math.pi * 1.6
                v = abs(math.atan2(dn.x, dn.z)) / math.pi * 1.8
            elif kind == "scalp":
                dn = d.normalized()
                u = math.asin(max(-1.0, min(1.0, dn.x))) / math.pi * 1.6
                v = math.atan2(dn.y, dn.z) / math.pi * 1.4 + 0.5
            else:
                u = math.atan2(d.x, -d.y) / math.pi * 1.6
                v = (1.64 - d.z - HEAD_C.z) / 0.1
            us.append((li, u, v))
        # (keep a face from wrapping across the seam at the back)
        if max(x[1] for x in us) - min(x[1] for x in us) > 1.0:
            us = [(li, u + (1.6 if u < 0 else 0.0), v) for li, u, v in us]
        for li, u, v in us:
            uv.data[li].uv = (u, v)


def paint_hair_texture(path, n=512, seed=3):
    """Painted hair for the cap (grey: the game tints it): broad, smooth clumps running along v, each lit
    through its middle and darker toward its edges, a few soft darker strand lines along them, a gentle
    sheen band. Low noise: painted, not photographic. Tiles in both directions."""
    import numpy as np
    rng = np.random.default_rng(seed)
    x = np.arange(n) / n
    v = (np.arange(n) / n)[:, None]
    U = (x[None, :] + 0.025 * np.sin(2 * np.pi * (v + 0.3)) + 0.012 * np.sin(2 * np.pi * (2 * v + 0.7))) % 1.0
    clumps = 6
    cuts = np.sort((np.arange(clumps) + rng.uniform(-0.2, 0.2, clumps)) / clumps) % 1.0
    cuts = np.sort(cuts)
    pos = np.zeros_like(U)
    tone = np.ones_like(U)
    bright = 0.92 + 0.16 * rng.random(clumps)
    ext = np.concatenate([cuts, [cuts[0] + 1.0]])
    for i in range(clumps):
        a0, a1 = ext[i], ext[i + 1]
        for off in (0.0, -1.0, 1.0):
            m = (U >= a0 + off) & (U < a1 + off)
            pos[m] = (U[m] - a0 - off) / (a1 - a0)
            tone[m] = bright[i]
    shape = np.sin(np.pi * pos) ** 0.8                       # smooth: light in the middle of a clump
    k = np.fft.fftfreq(n)
    g = np.exp(-2 * (np.pi ** 2) * ((k[None, :] * 5.0) ** 2 + (k[:, None] * 80) ** 2))
    f = np.real(np.fft.ifft2(np.fft.fft2(rng.standard_normal((n, n))) * g))
    f = (f - f.min()) / (f.max() - f.min())
    lines = np.clip((0.35 - f) * 4.0, 0, 1)                # a few soft darker strand lines
    sheen = 0.08 * np.exp(-((((v * 2) % 1.0) - 0.4) / 0.12) ** 2) * shape
    val = (0.52 + 0.3 * shape) * tone - 0.1 * lines + sheen
    val = np.clip(val, 0.0, 1.0)
    rgba = np.ones((n, n, 4), dtype=np.float32)
    rgba[..., 0] = val
    rgba[..., 1] = val * 0.98
    rgba[..., 2] = val * 0.95
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img = bpy.data.images.new("hair_strands", n, n, alpha=True)
    img.pixels = rgba.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


# ------------------------------------------------------------------ previews

def preview(objs, path, size=900):
    """Workbench renders from the front and the side, side by side (art/out)."""
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    scn.display.shading.light = "STUDIO"
    scn.display.shading.color_type = "VERTEX" if any(o.type == "MESH" and o.data.color_attributes for o in objs) else "MATERIAL"
    scn.display.shading.show_cavity = True
    scn.render.resolution_x = size
    scn.render.resolution_y = size
    scn.render.film_transparent = False
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.0
    cam = bpy.data.objects.new("cam", cam_data)
    scn.collection.objects.link(cam)
    scn.camera = cam
    shots = []
    for nm, loc, rot in (("front", (0, -4, 0.92), (math.pi / 2, 0, 0)), ("side", (4, 0, 0.92), (math.pi / 2, 0, math.pi / 2)),
                         ("face", (0.0, -4, 1.66), (math.pi / 2, 0, 0)),
                         ("face34", (2.4, -3.2, 1.66), (math.pi / 2, 0, math.radians(36.87)))):
        cam.location = loc
        cam.rotation_euler = rot
        cam_data.ortho_scale = 0.32 if nm.startswith("face") else 2.0
        if nm == "face34":
            cam.location = Vector((0, 0, 1.66)) + Vector((math.sin(math.radians(36.87)), -math.cos(math.radians(36.87)), 0)) * 4
        p = path.replace(".png", "_%s.png" % nm)
        scn.render.filepath = p
        bpy.ops.render.render(write_still=True)
        shots.append(p)
    bpy.data.objects.remove(cam, do_unlink=True)
    return shots


def main():
    global MODE
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "smooth" in args:
        MODE = "smooth"
    tag = "_smooth" if MODE == "smooth" else ""
    os.makedirs(OUT, exist_ok=True)
    paint_hair_texture(HAIR_TEX)
    paint_card_texture(HAIR_CARD_TEX)
    paint_brow_texture(BROW_TEX)
    for race in RACES:
        if args and race not in args and "body" not in args:
            continue
        reset()
        arm, B = load_armature()
        parts = build_character(arm, B, race)
        print("[chars] %s: %s" % (race, ", ".join("%s %d" % (o.name, len(o.data.polygons)) for o in parts)))
        preview(parts, os.path.join(PREVIEW, "char_%s%s.png" % (race, tag)))
        export(os.path.join(OUT, "body_%s%s.glb" % (race, tag)), parts, arm)


if __name__ == "__main__":
    main()
