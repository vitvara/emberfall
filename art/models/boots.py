"""Boots: a boot MESH shared by every body, a texture per boot ITEM.

Two meshes (PROFILES): "boots", chunky plate (a flared cuff rising to a point over the knee, two raised bands
up the shin, a toe cap, a sole), and "softboots", snug cloth or leather to mid-calf with a folded cuff. Each is
built from the base body's own lower leg and foot (Superhero_Male): the body's surface below the knee, welded
(the glTF body is split along its UV seams), smoothed (no toes, no calf muscle), pushed out and joined to the
leg: its top edge stays on the skin on one smooth curve, so the boot is part of the character (nothing
floats, no gap). The left boot is unwrapped once; the right is its mirror (same UVs: one texture paints both).
The same mesh is fitted onto every other body (female, elves) by their bones, each boot only onto its own leg,
kept at the same height off their skin: same vertices, same UVs, so every texture of a mesh fits every body.
In the game the body's own shins and feet are hidden under the boots (a hide mask per body).

    blender -b --python art/models/boots.py -- [mesh=boots|softboots] [items=a,b] [res=1024] [out=<preview dir>]
    [bodies=male,female,...]

Writes assets/chars/<mesh>/: <mesh>_<body>.glb (the mesh per body, skinned to the 65-bone skeleton),
hide_<body>.png (the body texels under the boots), <item>_{basecolor,normal,orm}.png.
Review in the game's own renderer: scripts/visuals/dev/piece_sheet.gd.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh
import bpy
from mathutils import Vector

import armor_kit as K

BODIES = [("male", "base", "Male"), ("female", "base", "Female"), ("elf_male", "quat", "Elf_Male"),
          ("elf_female", "quat", "Elf_Female")]
LEG = ("calf_", "foot_", "ball_")
SHIN_BANDS = (0.17, 0.27)      # (heights of the plate boots' shin bands above the ankle joint)
# drop: how far below the knee joint the top edge sits; point: how high it rises over the kneecap
PROFILES = {
    "boots": {"drop": 0.075, "point": 0.035, "kind": "plate"},
    "softboots": {"drop": 0.13, "point": 0.012, "kind": "soft"},
}
MESH_ITEMS = {"boots": ["warrior", "emberguard", "arcanist", "ranger", "acolyte"], "softboots": []}
# (every boot item uses the plate mesh; "softboots" is kept as a profile for later pieces)


def odir(mesh):
    return os.path.join(K.ROOT, "assets", "chars", mesh)


def load_body(kind, name):
    if kind == "base":
        arm, body, extra = K.load_base(sex=name, hair=None, beard=False)
        b = next(o for o in body if o.name.lower().startswith("superhero"))
    else:
        arm, body, extra = K.load_quat(name)
        b = body[0]
    return arm, b, [o for o in body + extra if o is not b]


def boot_top(fit, s, prof="boots"):
    """The height of the boot's top edge at a point: below the knee, rising to a point over the kneecap."""
    kn = fit.bone("calf_" + s)
    P = PROFILES[prof]

    def top(co):
        a = math.atan2(abs(co.x) - abs(kn.x), -(co.y - kn.y))
        return kn.z - P["drop"] + P["point"] * math.exp(-(a / 0.55) ** 2)
    return top


def boot_keep(fit, s, prof="boots"):
    top = boot_top(fit, s, prof)
    return lambda co, b: b.startswith(LEG) and b.endswith("_" + s) and co.z < top(co)


# ------------------------------------------------------------------ the template (on the base male)

def template(fit, prof="boots"):
    """The left boot on the template body: one surface over the body's lower leg and foot."""
    s = "l"
    top = boot_top(fit, s, prof)
    an = fit.bone("foot_" + s)
    plate = PROFILES[prof]["kind"] == "plate"

    def shape(co):
        hit, n, _, _ = fit.bvh.find_nearest(co)
        if n is None:
            return Vector()
        h = (co.z - an.z) / 0.06
        toe = min(1.0, max(0.0, -(co.y - an.y) - 0.07) / 0.05)
        if plate and co.z > an.z + 0.03:      # chunky plate, flaring to a wide cuff, two raised bands
            t = top(co)
            off = 0.014 + 0.012 * min(1.0, max(0.0, h - 0.5) / 3.0)
            off += 0.03 * math.exp(-((co.z - (t - 0.045)) / 0.03) ** 2)
            for zb in SHIN_BANDS:
                off += 0.006 * math.exp(-((co.z - (an.z + zb)) / 0.01) ** 2)
        elif co.z > an.z + 0.03:              # snug cloth or leather, a cuff folded over at the top
            t = top(co)
            off = 0.006 + 0.002 * min(1.0, max(0.0, h - 0.5) / 3.0)
            off += 0.011 * math.exp(-((co.z - (t - 0.022)) / 0.016) ** 2)
        else:                                 # the foot: a toe cap (plate) or a rounded toe, a sole
            off = (0.014 + 0.012 * toe) if plate else (0.008 + 0.004 * toe)
            if n.z < -0.5:
                off += 0.012 if plate else 0.006
        return n * off

    mat = K.material("darksteel", (0.25, 0.27, 0.32), rough=0.5)
    ob = K.shell(fit, "Boot_l", boot_keep(fit, s, prof), offset=0.004, thick=0.0, smooth=10, mat=mat, bevel=0,
                 shape=shape, pin=2, weld=True)[0]
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    clean_top(bm, fit, top)
    round_shaft(bm, fit, an, top, k=0.75 if plate else 0.45, d_min=0.009 if plate else 0.005)
    smooth_foot(bm, fit, an, d_top=0.014 if plate else 0.012, d_sole=0.01 if plate else 0.007)
    bm.to_mesh(ob.data)
    ob.data.update()
    for g in list(ob.vertex_groups):     # (weights are given per body later)
        ob.vertex_groups.remove(g)
    me = ob.data                          # (the body's own UV maps and colours: not the boot's)
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name="UVMap")
    for ca in list(me.color_attributes):
        me.color_attributes.remove(ca)
    ob.modifiers.clear()
    ob.parent = None
    return ob


def _push_min(fit, v, d):
    hit, n, _, _ = fit.bvh.find_nearest(v.co)
    if hit is not None and (v.co - hit).dot(n) < d:
        v.co += n * (d - (v.co - hit).dot(n))


def clean_top(bm, fit, top):
    """The top edge on one smooth curve (not zigzagging along the body's mesh edges): each edge vertex slides
    up the skin to the curve's height; the ring under it follows halfway."""
    edge = [v for v in bm.verts if v.is_boundary]
    for _ in range(3):
        for v in edge:
            p = v.co.copy()
            p.z = top(p)
            hit = fit.bvh.find_nearest(p)[0]
            if hit is not None:
                v.co = hit
    for _ in range(4):                    # (even the edge out along itself, then back on the skin and the curve)
        new = {}
        for v in edge:
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                new[v] = (v.co * 2 + nb[0].co + nb[1].co) / 4
        for v, p in new.items():
            p.z = top(p)
            hit = fit.bvh.find_nearest(p)[0]
            v.co = hit if hit is not None else p
    ring = {e.other_vert(v) for v in edge for e in v.link_edges} - set(edge)
    ring2 = {e.other_vert(v) for v in ring for e in v.link_edges} - ring - set(edge)
    for vs, f in ((ring, 0.5), (ring2, 0.35)):
        for v in vs:
            nb = [e.other_vert(v) for e in v.link_edges]
            v.co = v.co.lerp(sum((u.co for u in nb), Vector()) / len(nb), f)
            _push_min(fit, v, 0.004)


def round_shaft(bm, fit, an, top, step=0.01, k=0.75, d_min=0.009):
    """The shaft rounded into a plate's clean section (no shin bone or calf muscle showing through): at each
    height, every vertex moves toward the ellipse that fits that height's ring of vertices. Rings keep their
    own radius, so the cuff's flare and the bands stay; the edge and the ring under it stay put."""
    import numpy as np
    edge = {v for v in bm.verts if v.is_boundary}
    near = edge | {e.other_vert(v) for v in edge for e in v.link_edges}
    shaft = [v for v in bm.verts if v not in near and v.co.z > an.z + 0.05]
    bins = {}
    for v in shaft:
        bins.setdefault(int(v.co.z / step), []).append(v)
    for b, vs in bins.items():
        if len(vs) < 6:
            continue
        P = np.array([(v.co.x, v.co.y) for v in vs])
        c = P.mean(axis=0)
        d = P - c
        rx, ry = np.sqrt(2 * np.mean(d[:, 0] ** 2)), np.sqrt(2 * np.mean(d[:, 1] ** 2))
        for v, dv in zip(vs, d):
            r = np.hypot(*dv)
            if r < 1e-5:
                continue
            th = math.atan2(dv[1], dv[0])
            re = 1.0 / math.sqrt((math.cos(th) / rx) ** 2 + (math.sin(th) / ry) ** 2)
            f = k * min(1.0, max(0.0, (top(v.co) - v.co.z) / 0.05))       # (eased in below the cuff)
            rn = r + (re - r) * f
            v.co.x, v.co.y = c[0] + dv[0] / r * rn, c[1] + dv[1] / r * rn
        for v in vs:
            _push_min(fit, v, d_min)


def smooth_foot(bm, fit, an, d_top=0.014, d_sole=0.01):
    """The foot as one rounded shape over the toes, the sole flat on the ground."""
    foot = [v for v in bm.verts if not v.is_boundary and v.co.z < an.z + 0.06]
    floor = min(v.co.z for v in foot)
    for _ in range(70):
        bmesh.ops.smooth_vert(bm, verts=foot, factor=0.7, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        for v in foot:
            _push_min(fit, v, d_top if v.co.z > floor + 0.02 else d_sole)
            if v.co.z < floor + 0.006:
                v.co.z = floor       # (a flat sole)


def mirrored(ob, name):
    """The right boot: the left mirrored across x (same vertices and UVs, faces turned the right way)."""
    me = ob.data.copy()
    bm = bmesh.new()
    bm.from_mesh(me)
    for v in bm.verts:
        v.co.x = -v.co.x
    bmesh.ops.reverse_faces(bm, faces=bm.faces[:], flip_multires=False)
    bm.to_mesh(me)
    r = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(r)
    return r


def offsets(objs, fit):
    """How far each boot vertex stands off the skin (signed, along the skin's normal)."""
    out = []
    for ob in objs:
        o = []
        for v in ob.data.vertices:
            hit, n, _, _ = fit.bvh.find_nearest(v.co)
            o.append((v.co - hit).dot(n) if hit is not None else 0.0)
        out.append(o)
    return out


# ------------------------------------------------------------------ fitting onto every body

def bone_maps(src_arm, tgt_arm):
    """Per bone: the template's rest pose to the target's (stretched along the bone by their length ratio)."""
    from mathutils import Matrix
    X = {}
    for b in src_arm.data.bones:
        t = tgt_arm.data.bones.get(b.name)
        if t is not None:
            r = min(max(t.length / max(b.length, 1e-5), 0.6), 1.8)
            X[b.name] = (tgt_arm.matrix_world @ t.matrix_local) @ Matrix.Diagonal((1.0, r, 1.0, 1.0)) @ \
                (src_arm.matrix_world @ b.matrix_local).inverted()
    return X


def follow_bones(X, w, co):
    """A template point carried onto the target by the bones under it (w: their weights there)."""
    p = Vector()
    tot = 0.0
    for g, x in w.items():
        if g in X:
            p += (X[g] @ co) * x
            tot += x
    return p / tot if tot > 0 else co.copy()


def fit_onto(objs, offs, src_arm, src_fit, tgt_arm, tgt_fit):
    """The template boots moved onto another body: each vertex follows the bones under it (template rest
    pose to the target's), then sits as far off the target's skin as it sat off the template's."""
    X = bone_maps(src_arm, tgt_arm)
    # each boot sits on its own leg only (legs close together: never snap onto the other one)
    bvhs = [own_leg(tgt_fit, side)[0] for side in ("l", "r")]
    out = []
    for k, (ob, off) in enumerate(zip(objs, offs)):
        leg = bvhs[0 if k == 0 else 1]
        me = ob.data.copy()
        for v, o in zip(me.vertices, off):
            p = follow_bones(X, src_fit.weights_at(v.co), v.co)
            hit, n, _, _ = leg.find_nearest(p)
            v.co = hit + n * o if hit is not None else p
        nb = bpy.data.objects.new(ob.name + "_fit", me)
        bpy.context.scene.collection.objects.link(nb)
        out.append(nb)
    return out


def own_leg(fit, side):
    """A BVH of one leg's skin (thigh down), each face knowing its body vertices: fitting and weights for a
    boot look only at its own leg (legs close together: never the other one)."""
    from mathutils.bvhtree import BVHTree
    bm = fit.bm.copy()
    lay = bm.verts.layers.int.new("orig")
    for i, v in enumerate(bm.verts):
        v[lay] = i
    own = [d.endswith("_" + side) and d.startswith(("thigh_",) + LEG) for d in fit.dom]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(own[v[lay]] for v in f.verts)], context="FACES")
    bm.faces.ensure_lookup_table()
    return BVHTree.FromBMesh(bm), bm, lay


def skin_own_leg(ob, fit, arm, side):
    """Weights for a boot from its own leg's skin under each vertex (as Fit.weights_at, one leg only)."""
    bvh, bm, lay = own_leg(fit, side)
    W = []
    for v in ob.data.vertices:
        hit, _, fi, _ = bvh.find_nearest(v.co)
        acc, tot = {}, 0.0
        if hit is not None:
            for bv in bm.faces[fi].verts:
                k = 1.0 / max((bv.co - hit).length, 1e-4)
                tot += k
                for g, w in fit.w[bv[lay]].items():
                    acc[g] = acc.get(g, 0.0) + w * k
        t_ = sum(acc.values()) or 1.0
        W.append({g: x / t_ for g, x in acc.items()})
    assign_weights(ob, W, arm)


def assign_weights(ob, W, arm, its=3):
    """Per-vertex bone weights (dicts) smoothed over the piece's surface (a thick piece bends evenly, no
    pinching at a joint), the 4 strongest kept, bound to the armature."""
    groups = {}
    nbrs = [[] for _ in W]
    for e in ob.data.edges:
        a_, b_ = e.vertices
        nbrs[a_].append(b_)
        nbrs[b_].append(a_)
    for _ in range(its):
        new = []
        for i, w in enumerate(W):
            acc = {g: x * 0.5 for g, x in w.items()}
            for j in nbrs[i]:
                for g, x in W[j].items():
                    acc[g] = acc.get(g, 0.0) + x * 0.5 / max(len(nbrs[i]), 1)
            new.append(acc)
        W = new
    for v, acc in zip(ob.data.vertices, W):
        top = sorted(acc.items(), key=lambda kv: -kv[1])[:4]
        s_ = sum(x for _, x in top) or 1.0
        for g, x in top:
            if g not in groups:
                groups[g] = ob.vertex_groups.new(name=g)
            groups[g].add([v.index], x / s_, "REPLACE")
    ob.parent = arm
    ob.modifiers.new("Armature", "ARMATURE").object = arm


def finish(objs, fit, arm, name):
    """Skinned with the body's weights (each boot from its own leg), joined into one mesh (one UV map, no
    colour layers)."""
    for k, ob in enumerate(objs):
        for ca in list(ob.data.color_attributes):
            ob.data.color_attributes.remove(ca)
        ob.vertex_groups.clear()
        skin_own_leg(ob, fit, arm, "l" if k == 0 else "r")
    with bpy.context.temp_override(active_object=objs[0], object=objs[0], selected_objects=objs,
                                   selected_editable_objects=objs):
        bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]


def hide_mask(fit, body, prof, res=1024):
    """The body texels under the boots: on the lower legs, below the boot's top curve (per texel, so the body
    ends exactly where the boot's edge sits on the skin: no triangles poking through). The game hides them."""
    import numpy as np
    me = body.data
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "POINT")
    for i, a in enumerate(att.data):
        a.color = (1.0 if fit.dom[i].startswith(LEG) else 0.0, 0, 0, 1)
    me.uv_layers.active = next((u for u in me.uv_layers if u.active_render), me.uv_layers[0])
    bpy.context.view_layer.update()
    maps = K.bake_maps(body, res, skip=("nrm", "pt", "id", "lz", "bev", "ao"))
    for nm in ("rg", "matid"):
        if me.color_attributes.get(nm):
            me.color_attributes.remove(me.color_attributes[nm])
    P = maps["pos"][..., :3]
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    pr = PROFILES[prof]
    top = np.full(Z.shape, -9.0, np.float32)
    for s_, side in (("l", X > 0), ("r", X <= 0)):
        kn = fit.bone("calf_" + s_)
        a = np.arctan2(np.abs(X) - abs(kn.x), -(Y - kn.y))
        top = np.where(side, kn.z - pr["drop"] + pr["point"] * np.exp(-(a / 0.55) ** 2), top)
    m = (maps["rg"][..., 0] > 0.5) & (maps["pos"][..., 3] > 0.5) & (Z < top - 0.003)
    return m.astype(np.float32)


# ------------------------------------------------------------------ painting (one texture per item)

def bake_ctx(ob, fit, prof, res):
    """The template boot unwrapped and baked once; per texel: position, normal, light, AO, convex edges, and
    the boot's own coordinates (metres below the top edge, round the shin, toward the toes, foot, sole)."""
    import numpy as np
    K.unwrap(ob)
    bpy.context.view_layer.update()
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev", "rg"))
    if ob.data.color_attributes.get("matid"):
        ob.data.color_attributes.remove(ob.data.color_attributes["matid"])
    P = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    X, Y, Z = P[..., 0], P[..., 1], P[..., 2]
    an, kn = fit.bone("foot_l"), fit.bone("calf_l")
    pr = PROFILES[prof]
    a_top = np.arctan2(np.abs(X) - abs(kn.x), -(Y - kn.y))
    t_edge = (kn.z - pr["drop"] + pr["point"] * np.exp(-(a_top / 0.55) ** 2)) - Z     # (metres below the top)
    f = np.clip((kn.z - Z) / max(kn.z - an.z, 1e-3), 0, 1)
    ang = np.arctan2(X - (kn.x + (an.x - kn.x) * f), -(Y - (kn.y + (an.y - kn.y) * f)))  # (0 front, + outside)
    L = np.array([-0.3, -0.6, 0.75], np.float32)
    L /= np.linalg.norm(L)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    zmin = float(np.min(np.where(filled, Z, 9.0)))
    return {"P": P, "N": N, "filled": filled, "X": X, "Y": Y, "Z": Z, "an": an, "kn": kn, "res": res,
            "t": t_edge, "ang": ang, "sx": ang * 0.055, "fy": -(Y - an.y), "foot": Z < an.z + 0.03,
            "light": np.clip((N @ L + 0.35) / 1.35, 0, 1), "up": np.clip(N[..., 2] * 0.5 + 0.5, 0, 1),
            "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1), "edge": np.clip(c, 0, 1) ** 0.8,
            "zmin": zmin, "sole": filled & ((Z < zmin + 0.012) | ((N[..., 2] < -0.55) & (Z < zmin + 0.03))),
            "plate": pr["kind"] == "plate"}


class Paint:
    """A boot texture being painted: colour and relief, with the hand-painted strokes the boots share."""

    def __init__(self, ctx, base, light_c, dark, edge_k=0.7, grad=True):
        import numpy as np
        self.np, self.c = np, ctx
        self.base, self.light_c, self.dark = [np.array(x, np.float32) for x in (base, light_c, dark)]
        t = np.clip(0.15 + 0.5 * ctx["light"] + 0.35 * ctx["up"], 0, 1)[..., None]
        col = self.base * (1 - t) * 0.9 + self.light_c * t
        if grad:                       # (darker toward the ground)
            col = col * (0.78 + 0.3 * np.clip((ctx["Z"] - ctx["zmin"]) / 0.4, 0, 1))[..., None]
        sh = np.clip((1 - ctx["occ"]) * 0.8, 0, 0.6)[..., None]
        col = col * (1 - sh) + self.dark * sh
        col = col + (self.light_c * 1.25 - col) * np.clip(ctx["edge"] * edge_k, 0, 0.7)[..., None]
        self.col = col
        self.h = np.zeros(ctx["Z"].shape, np.float32)

    def fill(self, m, rgb, light_c=None, dark=None, k=1.0):
        """Recolour a region in another material (same painted light)."""
        np = self.np
        b = np.array(rgb, np.float32)
        lc = np.array(light_c, np.float32) if light_c is not None else b * 1.8
        dk = np.array(dark, np.float32) if dark is not None else b * 0.3
        t = np.clip(0.15 + 0.5 * self.c["light"] + 0.35 * self.c["up"], 0, 1)[..., None]
        cc = b * (1 - t) * 0.9 + lc * t
        sh = np.clip((1 - self.c["occ"]) * 0.8, 0, 0.6)[..., None]
        cc = cc * (1 - sh) + dk * sh
        self.col = np.where(m[..., None], self.col * (1 - k) + cc * k, self.col)

    def groove(self, m, w=0.004, lit_off=0.005, k=0.7):
        """A dark groove with a lit line beside it (one plate's edge over the next, a seam)."""
        np = self.np
        gr = np.clip(1 - np.abs(m) / w, 0, 1)
        li = np.clip(1 - np.abs(m - lit_off) / (w * 0.8), 0, 1)
        self.col = self.col * (1 - k * gr)[..., None] + self.dark * (k * gr)[..., None]
        self.col = self.col + (self.light_c * 1.2 - self.col) * (0.45 * li)[..., None]
        self.h = self.h - 0.5 * gr + 0.25 * li

    def shape(self, m, rgb, outline=(0.03, 0.03, 0.04), w=0.0035, lift=0.2):
        """A painted shape (m > 0 inside, m in metres), outlined dark, lit by the painted light."""
        np = self.np
        inside = m > 0
        ol = (m > -w) & ~inside
        pc = np.array(rgb, np.float32) * (0.75 + 0.4 * self.c["light"])[..., None]
        self.col = np.where(ol[..., None], np.array(outline, np.float32), self.col)
        self.col = np.where(inside[..., None], pc, self.col)
        self.h = self.h + lift * inside

    def band(self, d, w, rgb, hi=None, dk=None):
        """A raised band (a trim) centred on d = 0: rounded, dark edges, a lit line along it."""
        np = self.np
        q = np.abs(d) / w
        inb = q < 1
        b = np.array(rgb, np.float32)
        hi_ = np.array(hi, np.float32) if hi is not None else np.minimum(b * 1.6, 1)
        dk_ = np.array(dk, np.float32) if dk is not None else b * 0.3
        bc = b * (0.7 + 0.45 * (1 - q ** 2) * (0.6 + 0.6 * self.c["light"]))[..., None]
        bc = bc + (hi_ - bc) * (0.4 * np.clip(1 - np.abs(q - 0.55) / 0.12, 0, 1))[..., None]
        bc = bc * (1 - 0.6 * np.clip((q - 0.8) / 0.2, 0, 1))[..., None] + dk_ * (0.6 * np.clip((q - 0.8) / 0.2, 0, 1))[..., None]
        self.col = np.where(inb[..., None], bc, self.col)
        self.h = np.where(inb, 0.45 - 0.3 * q, self.h)
        return inb

    def dots(self, m, d, t, gap, r, rgb, hi=(1, 1, 1)):
        """Painted rivets or studs every `gap` metres along t on the line d = 0 (inside m)."""
        np = self.np
        dt = ((t / gap) % 1.0 - 0.5) * gap
        rr = np.hypot(dt, d)
        body = m & (rr < r)
        lit = m & (np.hypot(dt + r * 0.3, d - r * 0.3) < r * 0.4)
        rim = m & (rr >= r) & (rr < r * 1.35)
        self.col = np.where(rim[..., None], self.dark, self.col)
        self.col = np.where(body[..., None], np.array(rgb, np.float32), self.col)
        self.col = np.where(lit[..., None], np.array(hi, np.float32), self.col)
        self.h = self.h + 0.6 * body

    def stitches(self, m, d, t, rgb, gap=0.007, w=0.0011):
        np = self.np
        s = m & (np.abs(d) < w) & (((t / gap) % 1.0) < 0.55)
        self.col = np.where(s[..., None], np.array(rgb, np.float32), self.col)
        self.h = self.h - 0.15 * s

    def creases(self, m, z0, z1, k=0.35, period=0.014):
        """Soft horizontal creases where cloth or leather bunches (the ankle)."""
        np = self.np
        c = self.c
        env = m * np.clip((c["Z"] - z0) / 0.01, 0, 1) * np.clip((z1 - c["Z"]) / 0.01, 0, 1)
        wv = np.sin((c["Z"] + 0.004 * np.sin(c["ang"] * 3)) / period * 2 * np.pi)
        cr = np.clip((wv - 0.6) / 0.4, 0, 1) * env
        self.col = self.col * (1 - k * cr)[..., None] + self.dark * (k * cr)[..., None]
        self.h = self.h - 0.3 * cr

    def wear(self, m, n=40, k=1.0):
        np = self.np
        sdk, slt = K._scratches(self.c["P"], self.c["N"], m, n=n)
        self.col = self.col * (1 - 0.3 * k * sdk[..., None]) + self.dark * (0.3 * k) * sdk[..., None]
        self.col = self.col + (self.light_c * 1.2 - self.col) * (0.4 * k * slt)[..., None]
        self.h = self.h - 0.2 * sdk

    def sole(self, rgb=(0.13, 0.085, 0.06)):
        np = self.np
        self.col = np.where(self.c["sole"][..., None], np.array(rgb, np.float32) * (0.8 + 0.3 * self.c["light"])[..., None],
                            self.col)

    def save(self, mesh, item, rough, metal):
        np = self.np
        res = self.c["res"]
        d = odir(mesh)
        os.makedirs(d, exist_ok=True)
        rgba = np.ones((res, res, 4), np.float32)
        rgba[..., :3] = np.clip(self.col, 0, 1)
        img = bpy.data.images.new(item + "_basecolor", res, res, alpha=False)
        img.pixels.foreach_set(rgba.ravel())
        img.filepath_raw = os.path.join(d, "%s_basecolor.png" % item)
        img.file_format = "PNG"
        img.save()
        nimg = K._save(K._height_normal(self.h, 4.0), item + "_normal", os.path.join(d, "%s_normal.png" % item))
        oimg = K._save(np.stack([np.clip(0.35 + 0.65 * self.c["occ"], 0, 1), np.broadcast_to(rough, self.h.shape),
                                 np.broadcast_to(metal, self.h.shape)], -1).astype(np.float32), item + "_orm",
                       os.path.join(d, "%s_orm.png" % item))
        print("[boots] painted", mesh, item)
        return img, nimg, oimg


def _plate_common(p, c):
    """The plate boot's structure: grooves under the cuff and round the ankle, lames over the foot."""
    np = p.np
    shaft = ~c["foot"]
    p.groove(np.where(shaft, c["t"] - 0.062, 9.0))
    p.groove(np.where(shaft | c["foot"], c["Z"] - (c["an"].z + 0.035), 9.0))
    for k in range(3):
        p.groove(np.where(c["foot"] & (c["N"][..., 2] > -0.3), c["fy"] - (0.035 + k * 0.03) - 0.01 * np.abs(c["X"] - c["an"].x) / 0.05, 9.0))
    return shaft


def paint_warrior(c):
    """Tidesteel: dark teal plate, pale-blue flame tongues round the cuff, a swirl and a chevron up the shin,
    a stripe down the foot (after the user's reference)."""
    np = __import__("numpy")
    p = Paint(c, (0.1, 0.19, 0.24), (0.3, 0.5, 0.6), (0.02, 0.045, 0.06))
    paint, outline = (0.5, 0.8, 0.95), (0.02, 0.04, 0.05)
    shaft = _plate_common(p, c)
    rim = shaft & (c["t"] < 0.012)
    p.col = np.where(rim[..., None], p.col + (p.light_c * 1.3 - p.col) * 0.35, p.col)
    tong = np.abs(((c["ang"] * 6 / (2 * np.pi)) % 1.0) - 0.5)
    depth = np.clip((c["t"] - 0.018) / 0.036, 0, 1)
    p.shape(np.where(shaft & (c["t"] > 0.016) & (c["t"] < 0.058), 0.36 * (1 - depth) - tong, -9.0) * 0.06, paint, outline)
    for zb in SHIN_BANDS:
        zr = c["Z"] - (c["an"].z + zb)
        p.groove(np.where(shaft, zr + 0.011, 9.0))
        p.groove(np.where(shaft, zr - 0.011, 9.0))
    zlo = c["an"].z + SHIN_BANDS[1] + 0.016
    sw = 0.026 * np.sin((c["Z"] - zlo) * 42.0) * np.sign(c["X"])
    p.shape(np.where(shaft & (c["Z"] > zlo) & (c["t"] > 0.07), 0.011 - np.abs(c["sx"] - sw), -9.0), paint, outline)
    zc = c["an"].z + 0.09
    p.shape(np.where(shaft & (c["Z"] > c["an"].z + 0.05) & (c["Z"] < c["an"].z + SHIN_BANDS[0] - 0.016),
                     0.011 - np.abs((c["Z"] - zc) - np.abs(c["sx"]) * 0.9), -9.0), paint, outline)
    p.shape(np.where(c["foot"] & (c["fy"] > 0.03) & (c["fy"] < 0.125) & (c["N"][..., 2] > 0.3),
                     0.01 - np.abs(c["X"] - c["an"].x), -9.0), paint, outline)
    p.col = np.where((c["foot"] & (c["fy"] > 0.13))[..., None], p.col * 1.1, p.col)
    p.sole()
    p.wear(c["filled"] & ~c["sole"])
    return p, np.where(c["sole"], 0.85, 0.42), np.where(c["sole"], 0.0, 0.55)


def paint_emberguard(c):
    """Emberguard Sabatons (the Emberguard set's): pale painted silver, gold bands at the cuff, round the
    shin and the ankle with rivets along them, a blue enamel panel down the front with the gold ember on it,
    gold-edged toe cap."""
    np = __import__("numpy")
    gold, gold_hi, gold_dk = (0.95, 0.72, 0.28), (1.0, 0.93, 0.62), (0.4, 0.24, 0.07)
    blue, blue_hi, blue_dk = (0.16, 0.26, 0.6), (0.35, 0.48, 0.85), (0.04, 0.06, 0.18)
    p = Paint(c, (0.4, 0.44, 0.52), (0.74, 0.78, 0.86), (0.14, 0.15, 0.2), edge_k=0.5)
    shaft = _plate_common(p, c)
    # the blue panel down the shin's front, gold-edged; the ember on it
    zlo, zhi = c["an"].z + 0.06, c["an"].z + SHIN_BANDS[1] - 0.012
    pw = 0.034
    panel = shaft & (c["Z"] > zlo) & (c["Z"] < zhi) & (np.abs(c["sx"]) < pw)
    p.fill(panel, blue, blue_hi, blue_dk)
    p.band(np.where(shaft & (c["Z"] > zlo) & (c["Z"] < zhi), np.abs(c["sx"]) - pw, 9.0), 0.005, gold, gold_hi, gold_dk)
    ex, ez = c["sx"] / 0.024, (c["Z"] - (c["an"].z + 0.2)) / 0.024
    emb = K._in_poly(ex, ez, K.FLAME) & panel
    p.shape(np.where(emb, 1.0, np.where(K._in_poly(ex / 1.2, (ez + 0.05) / 1.2, K.FLAME) & panel, -0.001, -9.0)), gold, gold_dk)
    # gold bands: the cuff's rim and its foot, the shin bands, the ankle; rivets along the shin bands
    p.band(np.where(shaft, c["t"] - 0.008, 9.0), 0.008, gold, gold_hi, gold_dk)
    p.band(np.where(shaft, c["t"] - 0.062, 9.0), 0.006, gold, gold_hi, gold_dk)
    for zb in SHIN_BANDS:
        zr = c["Z"] - (c["an"].z + zb)
        m = p.band(np.where(shaft, zr, 9.0), 0.009, gold, gold_hi, gold_dk)
        p.dots(m, zr, c["sx"], 0.03, 0.0032, gold_hi, (1, 1, 0.9))
    p.band(np.where(shaft | c["foot"], c["Z"] - (c["an"].z + 0.035), 9.0), 0.006, gold, gold_hi, gold_dk)
    # the toe cap edged in gold
    p.band(np.where(c["foot"] & (c["N"][..., 2] > -0.3), c["fy"] - 0.128, 9.0), 0.005, gold, gold_hi, gold_dk)
    p.sole((0.16, 0.1, 0.06))
    p.wear(c["filled"] & ~c["sole"], n=30, k=0.8)
    g = np.abs(p.col - np.array(gold, np.float32)).sum(-1) < 0.5
    return p, np.where(c["sole"], 0.85, np.where(g, 0.38, 0.45)), np.where(c["sole"], 0.0, 0.5)


def _soft_common(p, c, cuff_rgb, cuff_hi, cuff_dk, depth=0.042, band_rgb=None):
    """A cloth or leather boot's structure: the cuff (another colour), its shadow on the shaft, ankle
    creases, a stitched seam up the back, a stitched welt over the sole. On the plate mesh the cuff covers
    its flare and the two raised shin bands are painted as bands of band_rgb (straps, trims)."""
    np = p.np
    shaft = ~c["foot"]
    if c["plate"]:
        depth = 0.062
        if band_rgb is not None:
            for zb in SHIN_BANDS:
                zr = c["Z"] - (c["an"].z + zb)
                p.band(np.where(shaft, zr, 9.0), 0.009, band_rgb)
    cuff = shaft & (c["t"] < depth)
    p.fill(cuff, cuff_rgb, cuff_hi, cuff_dk)
    sh = shaft & (c["t"] >= depth) & (c["t"] < depth + 0.012)                 # (the fold's shadow)
    p.col = p.col * (1 - 0.35 * np.where(sh, 1 - (c["t"] - depth) / 0.012, 0))[..., None]
    p.groove(np.where(shaft, c["t"] - depth, 9.0), w=0.0025, lit_off=-0.004, k=0.5)
    p.creases(~c["sole"], c["an"].z + 0.0, c["an"].z + 0.09)
    back = np.abs(np.abs(c["ang"]) - np.pi)
    p.groove(np.where(shaft & (c["t"] > depth), back * 0.05, 9.0), w=0.0018, lit_off=0.003, k=0.5)
    p.stitches(shaft & (c["t"] > depth), back * 0.05 - 0.004, c["Z"], (0.9, 0.85, 0.7))
    weld = c["Z"] - (c["zmin"] + 0.016)
    p.groove(np.where(c["filled"] & ~c["sole"], weld, 9.0), w=0.002, lit_off=0.003, k=0.6)
    return shaft, cuff


def paint_arcanist(c):
    """Arcanist's Boots (the Arcanist set's): soft indigo leather, a plum folded cuff with gold-thread runes
    and a gold edge, a gold welt, a stitched star on the outside."""
    np = __import__("numpy")
    gold, gold_hi, gold_dk = (0.86, 0.64, 0.28), (1.0, 0.9, 0.62), (0.3, 0.18, 0.06)
    p = Paint(c, (0.14, 0.12, 0.34), (0.3, 0.27, 0.6), (0.04, 0.03, 0.1), edge_k=0.35)
    shaft, cuff = _soft_common(p, c, (0.32, 0.1, 0.26), (0.56, 0.22, 0.46), (0.08, 0.02, 0.07), band_rgb=(0.32, 0.1, 0.26))
    depth = 0.062 if c["plate"] else 0.042
    p.band(np.where(shaft, c["t"] - (depth - 0.002), 9.0), 0.0045, gold, gold_hi, gold_dk)
    if c["plate"]:          # (gold thread along the bands)
        for zb in SHIN_BANDS:
            zr = c["Z"] - (c["an"].z + zb)
            for o in (-0.0065, 0.0065):
                p.band(np.where(shaft, zr - o, 9.0), 0.0018, gold, gold_hi, gold_dk)
    # runes in gold thread round the cuff
    tt = ((c["sx"] / 0.022) % 1.0) - 0.5
    kk = np.floor(c["sx"] / 0.022).astype(np.int64) % 5
    dz = (c["t"] - (0.031 if c["plate"] else 0.021)) / (0.016 if c["plate"] else 0.011)
    bar = np.abs(tt) < 0.07
    cross = (np.abs(dz - (kk - 2) * 0.25) < 0.16) & (np.abs(tt) < 0.3)
    rune = cuff & (np.abs(dz) < 1) & (bar | cross) & (c["t"] > 0.008)
    p.col = np.where(rune[..., None], np.array(gold, np.float32) * (0.8 + 0.4 * c["light"])[..., None], p.col)
    p.h = p.h + 0.25 * rune
    # a stitched star on the outside of the shaft
    sx_out = (c["ang"] - 1.45) * 0.055
    zr = c["Z"] - (c["an"].z + (0.22 if c["plate"] else 0.12))
    a = np.arctan2(zr, sx_out)
    rr = np.hypot(sx_out, zr)
    edge = 0.022 * (0.45 + 0.55 * np.abs(np.cos(a * 3)) ** 3)
    p.shape(np.where(shaft & ~cuff, edge - rr, -9.0), gold, (0.1, 0.06, 0.03))
    p.band(np.where(c["filled"] & ~c["sole"], c["Z"] - (c["zmin"] + 0.016), 9.0), 0.0035, gold, gold_hi, gold_dk)
    p.sole((0.1, 0.07, 0.09))
    return p, np.where(c["sole"], 0.9, 0.7), np.zeros(c["Z"].shape, np.float32)


def paint_ranger(c):
    """Woodsman's Boots (the Woodsman set's): worn brown leather laced up the front through eyelets, a
    lighter suede folded cuff with a stitched edge, scuffs, a dark sole."""
    np = __import__("numpy")
    p = Paint(c, (0.25, 0.145, 0.07), (0.47, 0.31, 0.18), (0.06, 0.035, 0.015), edge_k=0.4)
    shaft, cuff = _soft_common(p, c, (0.5, 0.36, 0.22), (0.72, 0.56, 0.38), (0.16, 0.1, 0.05), band_rgb=(0.16, 0.09, 0.04))
    p.stitches(cuff, c["t"] - (0.056 if c["plate"] else 0.036), c["sx"], (0.85, 0.78, 0.6))
    if c["plate"]:          # (stitches along the straps)
        for zb in SHIN_BANDS:
            p.stitches(shaft, c["Z"] - (c["an"].z + zb) - 0.005, c["sx"], (0.85, 0.78, 0.6))
    # scuffs: lighter worn patches on the leather
    nz = np.zeros(c["Z"].shape, np.float32)                     # (soft worn blotches, not streaks)
    rng = np.random.default_rng(4)
    for _ in range(6):
        d = rng.normal(size=3)
        d /= np.linalg.norm(d)
        nz += np.sin(c["P"] @ d * 45 * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.3)).astype(np.float32)
    sc = np.clip((nz / 6 - 0.25) * 3, 0, 1)
    p.col = p.col + (p.light_c - p.col) * (0.25 * sc * ~cuff)[..., None]
    # the lacing up the front: a dark tongue, eyelets either side, laces criss-cross
    front = shaft & ~cuff & (c["Z"] > c["an"].z + 0.03)
    tongue = front & (np.abs(c["sx"]) < 0.011)
    p.col = np.where(tongue[..., None], p.col * 0.7, p.col)
    for side in (-1, 1):
        d = np.abs(c["sx"] - side * 0.013)
        p.dots(front, d * 0 + (c["sx"] - side * 0.013), c["Z"], 0.02, 0.0024, (0.06, 0.04, 0.03), (0.4, 0.3, 0.2))
    lace = np.zeros(c["Z"].shape, bool)
    for sgn in (-1, 1):
        u = ((c["Z"] + sgn * c["sx"] * 0.75) / 0.02) % 1.0
        lace |= front & (np.abs(c["sx"]) < 0.013) & (np.abs(u - 0.5) < 0.09)
    p.col = np.where(lace[..., None], np.array((0.72, 0.62, 0.44), np.float32) * (0.8 + 0.35 * c["light"])[..., None], p.col)
    p.h = p.h + 0.35 * lace
    p.stitches(c["filled"] & ~c["sole"], c["Z"] - (c["zmin"] + 0.02), c["sx"] + c["fy"], (0.85, 0.78, 0.6))
    p.sole((0.12, 0.08, 0.05))
    return p, np.where(c["sole"], 0.9, 0.62), np.zeros(c["Z"].shape, np.float32)


def paint_acolyte(c):
    """Acolyte's Boots (the Acolyte set's): pale tan leather, a crimson folded cuff with gold dots, a crimson
    strap across the instep tied in a knot, a brown sole."""
    np = __import__("numpy")
    red, red_hi, red_dk = (0.52, 0.08, 0.1), (0.8, 0.2, 0.2), (0.15, 0.02, 0.03)
    gold = (0.9, 0.7, 0.32)
    p = Paint(c, (0.52, 0.41, 0.28), (0.78, 0.67, 0.5), (0.22, 0.15, 0.09), edge_k=0.35)
    shaft, cuff = _soft_common(p, c, red, red_hi, red_dk, depth=0.034, band_rgb=red)
    p.dots(cuff, c["t"] - (0.031 if c["plate"] else 0.017), c["sx"], 0.02, 0.0028, gold, (1, 0.95, 0.7))
    # the strap across the instep and its knot on the outside
    top_ = c["foot"] & (c["N"][..., 2] > -0.2)
    strap = top_ & (np.abs(c["fy"] - 0.06) < 0.009)
    p.fill(strap, red, red_hi, red_dk)
    p.h = p.h + 0.3 * strap
    p.groove(np.where(top_, np.abs(c["fy"] - 0.06) - 0.009, 9.0), w=0.002, lit_off=-0.003, k=0.5)
    kx = (c["ang"] - 1.3) * 0.055
    knot = c["filled"] & (np.hypot(kx, c["Z"] - (c["an"].z + 0.01)) < 0.011)
    p.fill(knot, red, red_hi, red_dk)
    p.h = p.h + 0.4 * knot
    p.sole((0.22, 0.14, 0.08))
    return p, np.where(c["sole"], 0.9, 0.66), np.zeros(c["Z"].shape, np.float32)


PAINTERS = {"warrior": paint_warrior, "emberguard": paint_emberguard, "arcanist": paint_arcanist,
            "ranger": paint_ranger, "acolyte": paint_acolyte}


# ------------------------------------------------------------------ main

def export(path, arm, objs):
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_skins=True,
                              export_animations=False, export_apply=False, export_materials="NONE")
    print("[boots] exported", path)


def build(mesh, items, res, out, only):
    """One boot mesh: the template on the base male, its items painted on it, fitted onto every body."""
    import numpy as np
    K.reset()
    s_arm, s_body, s_extra = load_body("base", "Male")
    s_fit = K.Fit(s_arm, s_body)
    left = template(s_fit, mesh)
    ctx = bake_ctx(left, s_fit, mesh, res)
    imgs = None
    for item in items:
        p, rough, metal = PAINTERS[item](ctx)
        im = p.save(mesh, item, rough, metal)
        imgs = imgs or im
    right = mirrored(left, "Boot_r")
    tmpl = [left, right]
    offs = offsets(tmpl, s_fit)
    for key, kind, name in [b for b in BODIES if not only or b[0] in only]:
        if key == "male":
            arm, body, extra, fit = s_arm, s_body, s_extra, s_fit
            objs = []
            for ob in tmpl:
                nb = bpy.data.objects.new(ob.name + "_m", ob.data.copy())
                bpy.context.scene.collection.objects.link(nb)
                objs.append(nb)
        else:
            arm, body, extra = load_body(kind, name)
            fit = K.Fit(arm, body)
            objs = fit_onto(tmpl, offs, s_arm, s_fit, arm, fit)
        boots = finish(objs, fit, arm, "Boots")
        mask = hide_mask(fit, body, mesh)
        K._save(np.stack([mask, mask, mask], -1), "hide_" + key, os.path.join(odir(mesh), "hide_%s.png" % key))
        export(os.path.join(odir(mesh), "%s_%s.glb" % (mesh, key)), arm, [boots])
        if out and key == "male":      # (a quick Blender look; review properly with piece_sheet.gd in the game)
            K.painted_material(boots, *imgs)
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [boots, body, arm] + extra
            K.cut_body(body, [lambda co, bn: any(k(co, bn) for k in (boot_keep(fit, "l", mesh), boot_keep(fit, "r", mesh)))])
            K.preview(os.path.join(out, "%s_%s_%s_" % (mesh, items[0], key) + "%s.png"))
            for o in list(bpy.context.scene.objects):
                if o.type in ("LIGHT", "CAMERA"):
                    bpy.data.objects.remove(o)
        for o in [boots] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 1088))        # (TEX_DENSITY: ~1.4 px/mm on the visible faces, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    meshes = [a["mesh"]] if "mesh" in a else list(PROFILES)
    for mesh in meshes:
        items = [i for i in a.get("items", "").split(",") if i] or MESH_ITEMS[mesh]
        build(mesh, items, res, a.get("out", ""), only)
    print("[boots] done")


if __name__ == "__main__":
    main()
