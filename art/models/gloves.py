"""Gloves: a glove MESH shared by every body, a texture per glove ITEM (the boots' recipe: art/models/boots.py).

One mesh, "gloves": a gauntlet built from the base body's own hand and forearm (Superhero_Male): the body's
surface from mid-forearm to the fingertips, welded (the glTF body is split along its UV seams), the forearm
smoothed and rounded (no muscles), pushed out and joined to the arm. A flared cuff whose top edge stays on the
skin on one smooth curve, rising to a point over the back of the forearm (part of the character: nothing
floats, no gap), a narrower wrist, a raised plate over the back of the hand with a knuckle ridge, every finger
and the thumb kept in its own shape (they bend with the hand's bones). The left glove is unwrapped once; the
right is its mirror (same UVs: one texture paints both).
The same mesh is fitted onto every other body (female, elves) by their bones, each glove only onto its own arm
and each finger only onto its own finger (fingers lie close together), kept at the same height off their skin:
same vertices, same UVs, so every texture fits every body. In the game the body's own hands and wrists are
hidden under the gloves (a hide mask per body).

    blender -b --python art/models/gloves.py -- [items=a,b] [res=1024] [out=<preview dir>] [bodies=male,...]

Writes assets/chars/gloves/: gloves_<body>.glb (skinned to the 65-bone skeleton), hide_<body>.png (the body
texels under the gloves), <item>_{basecolor,normal,orm}.png.
Review in the game's own renderer: scripts/visuals/dev/piece_sheet.gd --hands=<item> --ty=0.95 --zoom=0.55.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh
import bpy
from mathutils import Vector

import armor_kit as K
import boots as B

MESH = "gloves"
ITEMS = ["warrior", "emberguard", "arcanist", "ranger", "acolyte"]
FINGERS = ("index_", "middle_", "ring_", "pinky_", "thumb_")
ARM = ("lowerarm_", "hand_") + FINGERS
PARTS = ("hand", "index", "middle", "ring", "pinky", "thumb")
# The top edge (to the elbow, user 2026-11-30): DROP metres up the forearm from the wrist on the inside of the
# arm, rising by POINT to a point over the elbow's tip (the back of the arm in the T-pose: ang -pi/2), so the
# inside stays clear of the upper arm when the elbow bends.
DROP, POINT, A_POINT, W_POINT = 0.215, 0.042, -math.pi / 2, 0.8
CUFF_END = -0.014              # (where the cuff ends at the wrist, metres from the wrist joint)


def top_s(a):
    """The top edge (s, metres from the wrist; negative) at angle a round the arm (a float or a numpy array)."""
    import numpy as np
    d = (np.asarray(a) - A_POINT + np.pi) % (2 * np.pi) - np.pi
    out = -(DROP + POINT * np.exp(-(d / W_POINT) ** 2))
    return float(out) if np.ndim(out) == 0 else out


def part_of(bone):
    for f in FINGERS:
        if bone.startswith(f):
            return f[:-1]
    return "hand"


class Frame:
    """One arm in the rest pose (a T-pose, palms down): the wrist, the forearm's axis (toward the hand), the
    back of the hand (up) and the thumb's side; s = metres along the arm from the wrist (+ toward the fingers),
    ang = round the forearm (0 the back of the hand, + toward the thumb, +-pi the palm)."""

    def __init__(self, fit, s):
        self.wr, self.el = fit.bone("hand_" + s), fit.bone("lowerarm_" + s)
        self.ax = (self.wr - self.el).normalized()
        z = Vector((0, 0, 1))
        self.up = (z - self.ax * z.dot(self.ax)).normalized()
        self.fw = self.ax.cross(self.up) * (1 if s == "l" else -1)

    def s(self, p):
        return (p - self.wr).dot(self.ax)

    def ang(self, p):
        d = p - self.wr
        d = d - self.ax * d.dot(self.ax)
        return math.atan2(d.dot(self.fw), d.dot(self.up))

    def top(self, p):
        """The cuff's top edge (s) at p's angle."""
        return top_s(self.ang(p))

    def np_coords(self, P):
        import numpy as np
        d = P - np.array(self.wr, np.float32)
        s = d @ np.array(self.ax, np.float32)
        return s, np.arctan2(d @ np.array(self.fw, np.float32), d @ np.array(self.up, np.float32))


def glove_keep(fit, s):
    F = Frame(fit, s)
    return lambda co, b: b.startswith(ARM) and b.endswith("_" + s) and F.s(co) > F.top(co)


# ------------------------------------------------------------------ the template (on the base male)

def template(fit):
    """The left glove on the template body: one surface over the body's forearm, hand and fingers."""
    s = "l"
    F = Frame(fit, s)
    sk = F.s(fit.bone("middle_01_" + s))                 # (the knuckles)

    def shape(co):
        """How far out (beyond the shell's 3 mm), one smooth profile along the arm: a wide bracer with a rolled
        lip at the top and a big ring flaring out at the wrist, a narrower wrist, a big plate over the back of
        the hand rising to a knuckle ridge, chunky fingers (WoW-sized, after the user's reference)."""
        hit, n, _, _ = fit.bvh.find_nearest(co)
        if n is None:
            return Vector()
        w = fit.weights_at(co)
        part = part_of(max(w, key=w.get)) if w else "hand"
        x = F.s(co)
        up = n.dot(F.up)
        fing = 0.0058 + 0.0035 * max(0.0, up)
        if part != "hand":                               # fingers and thumb: thick, more on the back
            return n * fing
        t = x - F.top(co)
        back = min(1.0, max(0.0, (up + 0.2) / 0.7))
        hand = 0.007 + 0.012 * back + 0.007 * back * math.exp(-((x - (sk - 0.014)) / 0.009) ** 2)
        hand += (fing - hand) * sm(sk - 0.008, sk + 0.012, x)        # (down onto the fingers past the knuckles)
        f2 = sm(0.004, 0.024, x)                                     # (wrist -> hand)
        return n * (bracer_off(x, t) * (1 - f2) + hand * f2)        # (the bracer is laid round by bracer())

    # (pin=1: the top edge on the skin, the next ring already at full size: the bracer's thick rim, not a
    # funnel into the arm)
    def smooth_w(co, b):
        p = part_of(b)
        if p != "hand":
            return 0.0                                   # (fingers keep their shape)
        return 1.0 if b.startswith("lowerarm_") else 0.5

    mat = K.material("darksteel", (0.25, 0.27, 0.32), rough=0.5)
    ob = K.shell(fit, "Glove_l", glove_keep(fit, s), offset=0.003, thick=0.0, smooth=8, mat=mat, bevel=0,
                 shape=shape, pin=1, weld=True, smooth_w=smooth_w)[0]
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.verts.ensure_lookup_table()
    # (the bracer's faces cut once more: the body's rings along the forearm are too far apart for the wrist
    # ring and the top lip to show)
    fs = [f for f in bm.faces if all(F.s(v.co) < 0.006 for v in f.verts)]
    bmesh.ops.subdivide_edges(bm, edges=list({e for f in fs for e in f.edges}), cuts=1, use_grid_fill=True)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    loops = len(K._loops(bm))
    print("[gloves] template: %d verts, %d open edge loop(s)" % (len(bm.verts), loops))
    clean_edge(bm, fit, F)
    bracer(bm, fit, F)
    knuckles = [v for v in bm.verts if not v.is_boundary and CUFF_END + 0.006 < F.s(v.co) < sk + 0.03]
    for _ in range(3):              # (the hand's plate eased down onto the fingers: no cliff at the knuckles)
        bmesh.ops.smooth_vert(bm, verts=knuckles, factor=0.4, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        for v in knuckles:
            B._push_min(fit, v, 0.006)
    bm.to_mesh(ob.data)
    ob.data.update()
    for g in list(ob.vertex_groups):     # (weights are given per body later)
        ob.vertex_groups.remove(g)
    me = ob.data                          # (the body's own UV maps and colours: not the glove's)
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    me.uv_layers.new(name="UVMap")
    for ca in list(me.color_attributes):
        me.color_attributes.remove(ca)
    ob.modifiers.clear()
    ob.parent = None
    return ob


def clean_edge(bm, fit, F):
    """The cuff's top edge on one smooth curve (not zigzagging along the body's mesh edges): each edge vertex
    slides along the arm on the skin to the curve; the rings under it follow."""
    edge = [v for v in bm.verts if v.is_boundary]

    def on_curve(p):
        p = p + F.ax * (F.top(p) - F.s(p))
        hit = fit.bvh.find_nearest(p)[0]
        return hit if hit is not None else p

    for _ in range(3):
        for v in edge:
            v.co = on_curve(v.co)
    for _ in range(4):                    # (even the edge out along itself, then back on the skin and the curve)
        new = {}
        for v in edge:
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                new[v] = (v.co * 2 + nb[0].co + nb[1].co) / 4
        for v, p in new.items():
            v.co = on_curve(p)
    ring = {e.other_vert(v) for v in edge for e in v.link_edges} - set(edge)
    ring2 = {e.other_vert(v) for v in ring for e in v.link_edges} - ring - set(edge)
    for vs, f in ((ring, 0.5), (ring2, 0.35)):
        for v in vs:
            nb = [e.other_vert(v) for e in v.link_edges]
            v.co = v.co.lerp(sum((u.co for u in nb), Vector()) / len(nb), f)
            B._push_min(fit, v, 0.004)


def bracer_off(x, t):
    """How far the bracer stands off a smooth (elliptical) arm, beyond the shell's 3 mm: x along the arm from
    the wrist, t in from its top edge. Long (most of the forearm), wide and widening toward the wrist, a rolled lip under the top
    edge, a big ring round the wrist (a flat-topped band: a peaked one shows points in silhouette), then down
    to the narrower wrist."""
    arm = 0.016 + 0.016 * sm(0.0, 0.16, t)        # (widening down to the wrist: a tube over the tapering arm)
    f1 = sm(CUFF_END - 0.004, CUFF_END + 0.006, x)
    return (arm * (1 - f1) + 0.009 * f1 + 0.019 * math.exp(-abs((x - (CUFF_END - 0.006)) / 0.0115) ** 3)
            + 0.007 * math.exp(-((t - 0.013) / 0.007) ** 2))


def sm(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def bracer(bm, fit, F, n=36):
    """The bracer laid out round the arm, not pushed off it along its normals (the forearm's bumps and the
    body's coarse rings made corners and spikes at this size): at each height an ellipse fitted to the arm's
    skin (sampled by rays), every bracer vertex on it plus bracer_off; blended back into the normal-offset
    shape across the wrist. The top edge (on the skin) stays; t is measured from it as it lies, so this works
    on every fitted body too."""
    import numpy as np
    edge = [v for v in bm.verts if v.is_boundary]
    pts = sorted((F.ang(v.co), F.s(v.co)) for v in edge)
    ea, es = np.array([a for a, _ in pts]), np.array([x for _, x in pts])
    cache = {}

    def ellipse(x):
        k = round(x / 0.002)
        if k not in cache:
            c0 = F.wr + F.ax * (k * 0.002)
            P = []
            for i in range(n):
                th = 2 * math.pi * i / n
                d = F.up * math.cos(th) + F.fw * math.sin(th)
                hit = fit.bvh.ray_cast(c0 + d * 0.12, -d, 0.12)[0]
                if hit is not None:
                    q = hit - c0
                    P.append((q.dot(F.up), q.dot(F.fw)))
            if len(P) < n // 2:
                cache[k] = None
            else:
                P = np.array(P)
                c = P.mean(axis=0)
                d = P - c
                cache[k] = (c, np.sqrt(2 * np.mean(d[:, 0] ** 2)), np.sqrt(2 * np.mean(d[:, 1] ** 2)))
        return cache[k]

    for v in bm.verts:
        x = F.s(v.co)
        if v.is_boundary or x > 0.004:
            continue
        e = ellipse(x)
        if e is None:
            continue
        c, rx, ry = e
        c0 = F.wr + F.ax * x
        q = v.co - c0
        u, f = q.dot(F.up) - c[0], q.dot(F.fw) - c[1]
        th = math.atan2(f, u)
        re = 1.0 / math.sqrt((math.cos(th) / rx) ** 2 + (math.sin(th) / ry) ** 2)
        t = x - float(np.interp(F.ang(v.co), ea, es, period=2 * math.pi))
        R = re + 0.003 + bracer_off(x, t)
        p = c0 + F.up * (c[0] + math.cos(th) * R) + F.fw * (c[1] + math.sin(th) * R)
        v.co = p.lerp(v.co, sm(CUFF_END + 0.008, 0.004, x))
        B._push_min(fit, v, 0.006)


def bracer_on(ob, fit, side):
    """bracer() on a fitted glove object."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bracer(bm, fit, Frame(fit, side))
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()


def template_parts(ob, fit):
    """Each template vertex's part (the hand, or which finger): fitting and weights look only at that part."""
    out = []
    for v in ob.data.vertices:
        w = fit.weights_at(v.co)
        out.append(part_of(max(w, key=w.get)) if w else "hand")
    return out


# ------------------------------------------------------------------ fitting onto every body

class ArmParts:
    """One arm's skin, split into the hand (forearm, palm, back) and each finger: a BVH per part, each face
    knowing its body vertices (a face belongs to a part if any of its corners does)."""

    def __init__(self, fit, side):
        from mathutils.bvhtree import BVHTree
        self.fit = fit
        self.parts = {}
        arm = [d.endswith("_" + side) and d.startswith(("upperarm_",) + ARM) for d in fit.dom]
        pt = [part_of(d) for d in fit.dom]
        for g in PARTS:
            bm = fit.bm.copy()
            lay = bm.verts.layers.int.new("orig")
            for i, v in enumerate(bm.verts):
                v[lay] = i
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if not (all(arm[v[lay]] for v in f.verts) and
                                                                     any(pt[v[lay]] == g for v in f.verts))],
                             context="FACES")
            bm.faces.ensure_lookup_table()
            self.parts[g] = (BVHTree.FromBMesh(bm), bm, lay)

    def nearest(self, g, p):
        return self.parts[g][0].find_nearest(p)

    def weights(self, g, p):
        bvh, bm, lay = self.parts[g]
        hit, _, fi, _ = bvh.find_nearest(p)
        acc = {}
        if hit is not None:
            for bv in bm.faces[fi].verts:
                k = 1.0 / max((bv.co - hit).length, 1e-4)
                for b, w in self.fit.w[bv[lay]].items():
                    acc[b] = acc.get(b, 0.0) + w * k
        t = sum(acc.values()) or 1.0
        return {b: x / t for b, x in acc.items()}


def offsets(objs, parts_lr, grps):
    """How far each glove vertex stands off its own part's skin (signed, along the skin's normal)."""
    out = []
    for ob, parts in zip(objs, parts_lr):
        o = []
        for v, g in zip(ob.data.vertices, grps):
            hit, n, _, _ = parts.nearest(g, v.co)
            o.append((v.co - hit).dot(n) if hit is not None else 0.0)
        out.append(o)
    return out


def bracer_verts(ob, fit):
    """Which template vertices bracer() lays out (the bracer and the wrist, not its top edge)."""
    F = Frame(fit, "l")
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    out = [not v.is_boundary and F.s(v.co) < 0.004 for v in bm.verts]
    bm.free()
    return out


def fit_onto(objs, offs, grps, brc, src_arm, src_parts, tgt_arm, tgt_parts):
    """The template gloves moved onto another body: each vertex follows the bones under it (template rest pose
    to the target's), then sits as far off its own part of the target's skin as it sat off the template's. The
    bracer's vertices (brc) only follow the bones: 3-4 cm out, re-placing them along another arm's normals
    scrambles their order round it; bracer_on() then lays them round this arm."""
    X = B.bone_maps(src_arm, tgt_arm)
    out = []
    for ob, off, sp, tp in zip(objs, offs, src_parts, tgt_parts):
        me = ob.data.copy()
        for v, o, g, b in zip(me.vertices, off, grps, brc):
            p = B.follow_bones(X, sp.weights(g, v.co), v.co)
            if b:
                v.co = p
                continue
            hit, n, _, _ = tp.nearest(g, p)
            v.co = hit + n * o if hit is not None else p
        nb = bpy.data.objects.new(ob.name + "_fit", me)
        bpy.context.scene.collection.objects.link(nb)
        out.append(nb)
    return out


def rigid_bracer(w, x):
    """The bracer and its wrist ring ride the forearm alone (plate: a wrist bend would shear the ring into
    spikes); the weights blend back to the body's own across the wrist, which takes the bend."""
    f = min(1.0, max(0.0, (x - (CUFF_END + 0.002)) / 0.012))
    if f >= 1.0:
        return w
    arm = {b: v for b, v in w.items() if b.startswith(("lowerarm_", "upperarm_"))}
    t = sum(arm.values())
    arm = {b: v / t for b, v in arm.items()} if t > 1e-4 else {max(w, key=w.get).replace("hand_", "lowerarm_"): 1.0}
    out = {b: v * f for b, v in w.items()}
    for b, v in arm.items():
        out[b] = out.get(b, 0.0) + v * (1 - f)
    return out


def finish(objs, parts_lr, grps, fit, arm, name):
    """Skinned with the body's weights (each vertex from its own part of its own arm; the bracer on the forearm
    alone), joined into one mesh."""
    for k, (ob, parts) in enumerate(zip(objs, parts_lr)):
        F = Frame(fit, "l" if k == 0 else "r")
        for ca in list(ob.data.color_attributes):
            ob.data.color_attributes.remove(ca)
        ob.vertex_groups.clear()
        B.assign_weights(ob, [rigid_bracer(parts.weights(g, v.co), F.s(v.co))
                              for v, g in zip(ob.data.vertices, grps)], arm)
    with bpy.context.temp_override(active_object=objs[0], object=objs[0], selected_objects=objs,
                                   selected_editable_objects=objs):
        bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]


def hide_mask(fit, body, gloves, res=1024):
    """The body texels under the gloves: the hands and the forearms below each fitted glove's own top edge
    (read off its open edge, per angle round the arm: exact on every body). The game hides them."""
    import numpy as np
    edges = []
    for k, ob in enumerate(gloves):
        F = Frame(fit, "l" if k == 0 else "r")
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        pts = sorted((F.ang(v.co), F.s(v.co)) for v in bm.verts if v.is_boundary)
        bm.free()
        edges.append((F, np.array([a for a, _ in pts]), np.array([s for _, s in pts])))
    me = body.data
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "POINT")
    for i, a in enumerate(att.data):
        a.color = (1.0 if fit.dom[i].startswith(ARM) else 0.0, 0, 0, 1)
    me.uv_layers.active = next((u for u in me.uv_layers if u.active_render), me.uv_layers[0])
    bpy.context.view_layer.update()
    maps = K.bake_maps(body, res, skip=("nrm", "pt", "id", "lz", "bev", "ao"))
    for nm in ("rg", "matid"):
        if me.color_attributes.get(nm):
            me.color_attributes.remove(me.color_attributes[nm])
    P = maps["pos"][..., :3]
    m = np.zeros(P.shape[:2], bool)
    for k, (F, ea, es) in enumerate(edges):
        s, a = F.np_coords(P)
        top = np.interp(a, ea, es, period=2 * np.pi)
        side = (P[..., 0] > 0) if k == 0 else (P[..., 0] <= 0)
        m |= side & (s > top + 0.003)
    m &= (maps["rg"][..., 0] > 0.5) & (maps["pos"][..., 3] > 0.5)
    return m.astype(np.float32)


# ------------------------------------------------------------------ painting (one texture per item)

def bake_ctx(ob, fit, res):
    """The template glove unwrapped and baked once; per texel: position, normal, light (painted as if the arm
    hung down), AO, convex edges, and the glove's own coordinates: s along the arm, t in from the cuff's top
    edge, ang round the arm, the hand's width (hy), which finger and how far along it (fu, its joints)."""
    import numpy as np
    s = "l"
    F = Frame(fit, s)
    me = ob.data
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "POINT")
    fins = ("index_", "middle_", "ring_", "pinky_")
    for i, v in enumerate(me.vertices):
        w = fit.weights_at(v.co)
        att.data[i].color = (sum(x for b, x in w.items() if b.startswith(fins)),
                             sum(x for b, x in w.items() if b.startswith("thumb_")), 0, 1)
    K.unwrap(ob)
    bpy.context.view_layer.update()
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev"))
    for nm in ("rg", "matid"):
        if me.color_attributes.get(nm):
            me.color_attributes.remove(me.color_attributes[nm])
    P = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    sa, ang = F.np_coords(P)
    top = top_s(ang)
    up = N @ np.array(F.up, np.float32)
    rg = maps["rg"]
    fin = filled & (rg[..., 0] + rg[..., 1] > 0.5)
    # which finger and how far along it (from its first joint), its two joints: the nearest bone chain
    chains = []
    for f in FINGERS:
        pts = [fit.bone(f + "0%d_%s" % (j, s)) for j in (1, 2, 3)] + [fit.bone(f + "03_" + s, tail=True)]
        chains.append([np.array(p, np.float32) for p in pts])
    fid = np.full(sa.shape, -1, np.int64)
    fu = np.zeros(sa.shape, np.float32)
    j1 = np.zeros(sa.shape, np.float32)
    j2 = np.zeros(sa.shape, np.float32)
    idx = np.nonzero(fin)
    Q = P[idx]
    best = np.full(len(Q), 9.0, np.float32)
    for ci, ch in enumerate(chains):
        L = 0.0
        lens = [float(np.linalg.norm(ch[j + 1] - ch[j])) for j in range(3)]
        for j in range(3):
            a, b = ch[j], ch[j + 1]
            ab = b - a
            t = np.clip(((Q - a) @ ab) / max(ab @ ab, 1e-9), 0, 1)
            d = np.linalg.norm(Q - (a + t[:, None] * ab), axis=1)
            take = d < best
            best = np.where(take, d, best)
            fid[idx] = np.where(take, ci, fid[idx])
            fu[idx] = np.where(take, L + t * lens[j], fu[idx])
            j1[idx] = np.where(take, lens[0], j1[idx])
            j2[idx] = np.where(take, lens[0] + lens[1], j2[idx])
            L += lens[j]
    # lateral across the back of the hand (+ toward the thumb), 0 between the index and the pinky
    fwv = np.array(F.fw, np.float32)
    mid = 0.5 * (float((fit.bone("index_01_" + s) - F.wr).dot(F.fw)) + float((fit.bone("pinky_01_" + s) - F.wr).dot(F.fw)))
    hy = (P - np.array(F.wr, np.float32)) @ fwv - mid
    # the painted light, as if the arm hung down at the side (T-pose +x down to -z): light from above and in
    # front, none from the side (the right glove is the left one mirrored: one texture for both)
    Nh = np.stack([N[..., 2], N[..., 1], -N[..., 0]], -1)
    Lt = np.array([0.0, -0.6, 0.8], np.float32)
    Lt /= np.linalg.norm(Lt)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    hand = filled & ~fin & (sa > 0.004)
    return {"P": P, "N": N, "Z": P[..., 2], "filled": filled, "res": res, "s": sa, "ang": ang, "t": sa - top,
            "sx": ang * 0.04, "up_n": up, "fin": fin, "thumb": fin & (fid == 4), "fid": fid, "fu": fu, "j1": j1,
            "j2": j2, "hy": hy, "sk": float(F.s(fit.bone("middle_01_" + s))),
            "cuff": filled & ~fin & (sa < CUFF_END), "wrist": filled & ~fin & (sa >= CUFF_END) & (sa <= 0.004),
            "hand": hand, "back": hand & (up > 0.25), "palm": filled & ~(sa < CUFF_END) & (up < -0.3),
            "light": np.clip((Nh @ Lt + 0.35) / 1.35, 0, 1), "up": np.clip(Nh[..., 2] * 0.5 + 0.5, 0, 1),
            "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1), "edge": np.clip(c, 0, 1) ** 0.8}


def _finger_joints(p, c, soft=False):
    """Lames round the fingers (plate: a groove at each joint and one between) or soft creases (leather)."""
    np = p.np
    m = c["fin"]
    for j in ("j1", "j2"):
        d = np.where(m, c["fu"] - c[j], 9.0)
        if soft:
            p.groove(d, w=0.0018, lit_off=0.0025, k=0.35)
        else:
            p.groove(d, w=0.0022, lit_off=0.003, k=0.6)
    if not soft:
        p.groove(np.where(m, c["fu"] - c["j1"] * 0.5, 9.0), w=0.002, lit_off=0.0028, k=0.5)


def _plate_common(p, c, leather):
    """The gauntlet's structure: a dark leather palm (tinted like the plate: brown would read as bare skin),
    plate all round the fingers (darker underneath), a groove under the cuff and round the wrist, the plate over
    the back of the hand edged at the knuckles, lames round the fingers."""
    np = p.np
    palm = c["palm"] & ~c["fin"] & (c["s"] > 0.012)      # (the wrist stays plate all round)
    p.fill(palm, leather, np.array(leather) * 2.2, np.array(leather) * 0.35)
    under = c["fin"] & (c["up_n"] < -0.3)
    p.col = np.where(under[..., None], p.col * 0.78, p.col)
    plate = c["filled"] & ~palm
    p.groove(np.where(plate & ~c["fin"], c["s"] - CUFF_END, 9.0))
    p.groove(np.where(plate & ~c["fin"], c["s"] - 0.006, 9.0), w=0.003)
    p.groove(np.where(c["back"], c["s"] - (c["sk"] - 0.024), 9.0), w=0.003)
    _finger_joints(p, c)
    return plate


def paint_warrior(c):
    """Tidesteel Gauntlets (the Tidesteel Warboots' set): dark teal plate, pale-blue flame tongues round the
    flared cuff, a swirl down its back, a chevron on the back of the hand, a stripe down each finger's first
    lame, a dark leather palm."""
    np = __import__("numpy")
    p = B.Paint(c, (0.1, 0.19, 0.24), (0.3, 0.5, 0.6), (0.02, 0.045, 0.06), grad=False)
    paint, outline = (0.5, 0.8, 0.95), (0.02, 0.04, 0.05)
    plate = _plate_common(p, c, leather=(0.1, 0.16, 0.19))
    rim = c["cuff"] & (c["t"] < 0.01)
    p.col = np.where(rim[..., None], p.col + (p.light_c * 1.3 - p.col) * 0.35, p.col)
    tong = np.abs(((c["ang"] * 7 / (2 * np.pi)) % 1.0) - 0.5)
    depth = np.clip((c["t"] - 0.012) / 0.03, 0, 1)
    p.shape(np.where(c["cuff"] & (c["t"] > 0.01) & (c["t"] < 0.044), 0.36 * (1 - depth) - tong, -9.0) * 0.05,
            paint, outline)
    sw = 0.012 * np.sin((c["s"] - CUFF_END) * 70.0)          # (a swirl down the back of the cuff)
    p.shape(np.where(c["cuff"] & (c["t"] > 0.05) & (c["s"] < CUFF_END - 0.008), 0.006 - np.abs(c["sx"] - sw), -9.0),
            paint, outline)
    s0 = 0.03                                                # (a chevron on the back of the hand, to the knuckles)
    p.shape(np.where(c["back"] & (c["s"] < c["sk"] - 0.03), 0.0065 - np.abs((c["s"] - s0) - np.abs(c["hy"]) * 0.9),
                     -9.0), paint, outline)
    p.shape(np.where(c["fin"] & (c["fu"] > 0.006) & (c["fu"] < c["j1"] - 0.004), (c["up_n"] - 0.92) * 0.02, -9.0),
            paint, outline, w=0.001)                         # (a stripe down each finger's first lame)
    p.wear(plate, n=24)
    palm = c["palm"] & ~c["fin"] & (c["s"] > 0.012)
    return p, np.where(palm, 0.85, 0.42), np.where(palm, 0.0, 0.55)


def paint_emberguard(c):
    """Emberguard Gauntlets (the Emberguard set's): pale painted silver, riveted gold bands round the bracer's
    rim, its wrist ring and over the knuckles, a blue enamel panel on the back of the cuff bearing the gold
    ember, a dark leather palm."""
    np = __import__("numpy")
    gold, gold_hi, gold_dk = (0.95, 0.72, 0.28), (1.0, 0.93, 0.62), (0.4, 0.24, 0.07)
    blue, blue_hi, blue_dk = (0.16, 0.26, 0.6), (0.35, 0.48, 0.85), (0.04, 0.06, 0.18)
    p = B.Paint(c, (0.4, 0.44, 0.52), (0.74, 0.78, 0.86), (0.14, 0.15, 0.2), edge_k=0.5, grad=False)
    plate = _plate_common(p, c, leather=(0.17, 0.18, 0.26))
    pw = 0.022                                               # (the enamel panel and its ember)
    panel = c["cuff"] & (c["t"] > 0.022) & (c["s"] < CUFF_END - 0.012) & (np.abs(c["sx"]) < pw)
    p.fill(panel, blue, blue_hi, blue_dk)
    p.band(np.where(c["cuff"] & (c["t"] > 0.018) & (c["s"] < CUFF_END - 0.008), np.abs(c["sx"]) - pw, 9.0), 0.004,
           gold, gold_hi, gold_dk)
    ez0 = 0.5 * ((CUFF_END - 0.012) + top_s(0.0) + 0.022)  # (the ember in the middle of the panel)
    ex = c["sx"] / 0.022
    ez = (c["s"] - ez0) / 0.022
    emb = K._in_poly(ex, -ez, K.FLAME) & panel
    p.shape(np.where(emb, 1.0, np.where(K._in_poly(ex / 1.2, (-ez + 0.05) / 1.2, K.FLAME) & panel, -0.001, -9.0)),
            gold, gold_dk)
    m = p.band(np.where(c["cuff"], c["t"] - 0.008, 9.0), 0.007, gold, gold_hi, gold_dk)       # (the rim)
    p.dots(m, c["t"] - 0.008, c["sx"], 0.022, 0.0026, gold_hi, (1, 1, 0.9))
    m = p.band(np.where(plate & ~c["fin"], c["s"] - (CUFF_END - 0.006), 9.0), 0.0085, gold, gold_hi, gold_dk)  # (the ring)
    p.dots(m, c["s"] - (CUFF_END - 0.006), c["sx"], 0.024, 0.0026, gold_hi, (1, 1, 0.9))
    m = p.band(np.where(c["back"], c["s"] - (c["sk"] - 0.018), 9.0), 0.0055, gold, gold_hi, gold_dk)
    p.dots(m, c["s"] - (c["sk"] - 0.018), c["hy"], 0.02, 0.0022, gold_hi, (1, 1, 0.9))
    p.wear(plate, n=20, k=0.8)
    g = np.abs(p.col - np.array(gold, np.float32)).sum(-1) < 0.5
    palm = c["palm"] & ~c["fin"] & (c["s"] > 0.012)
    return p, np.where(palm, 0.85, np.where(g, 0.38, 0.45)), np.where(palm, 0.0, 0.5)


def _soft_common(p, c, cuff_rgb, cuff_hi, cuff_dk, palm_k=0.75):
    """A cloth or leather glove's structure: the flared cuff in another colour, its shadow on the wrist, soft
    creases at the finger joints and the knuckles, a darker palm, stitched seams down the back of the hand."""
    np = p.np
    cuff = c["cuff"]
    p.fill(cuff, cuff_rgb, cuff_hi, cuff_dk)
    sh = c["filled"] & ~c["fin"] & (c["s"] >= CUFF_END) & (c["s"] < CUFF_END + 0.01)     # (the fold's shadow)
    p.col = p.col * (1 - 0.35 * np.where(sh, 1 - (c["s"] - CUFF_END) / 0.01, 0))[..., None]
    p.groove(np.where(c["filled"] & ~c["fin"], c["s"] - CUFF_END, 9.0), w=0.0025, lit_off=-0.004, k=0.5)
    p.col = np.where(c["palm"][..., None], p.col * palm_k, p.col)
    _finger_joints(p, c, soft=True)
    p.groove(np.where(c["back"], c["s"] - (c["sk"] - 0.006), 9.0), w=0.002, lit_off=0.003, k=0.3)
    return cuff


def paint_arcanist(c):
    """Arcanist's Gloves (the Arcanist set's): soft indigo leather, the flared cuff plum with gold-thread runes
    and a gold edge, a stitched gold star on the back of the hand."""
    np = __import__("numpy")
    gold, gold_hi, gold_dk = (0.86, 0.64, 0.28), (1.0, 0.9, 0.62), (0.3, 0.18, 0.06)
    p = B.Paint(c, (0.14, 0.12, 0.34), (0.3, 0.27, 0.6), (0.04, 0.03, 0.1), edge_k=0.35, grad=False)
    cuff = _soft_common(p, c, (0.32, 0.1, 0.26), (0.56, 0.22, 0.46), (0.08, 0.02, 0.07))
    p.band(np.where(c["filled"] & ~c["fin"], c["s"] - (CUFF_END - 0.002), 9.0), 0.004, gold, gold_hi, gold_dk)
    p.band(np.where(cuff, c["t"] - 0.003, 9.0), 0.003, gold, gold_hi, gold_dk)
    tt = ((c["sx"] / 0.018) % 1.0) - 0.5                     # (runes in gold thread round the cuff)
    kk = np.floor(c["sx"] / 0.018).astype(np.int64) % 5
    dz = (c["t"] - 0.032) / 0.013
    bar = np.abs(tt) < 0.07
    cross = (np.abs(dz - (kk - 2) * 0.25) < 0.16) & (np.abs(tt) < 0.3)
    rune = cuff & (np.abs(dz) < 1) & (bar | cross) & (c["t"] > 0.012)
    p.col = np.where(rune[..., None], np.array(gold, np.float32) * (0.8 + 0.4 * c["light"])[..., None], p.col)
    p.h = p.h + 0.25 * rune
    x, y = c["s"] - 0.05, c["hy"]                            # (a stitched star on the back of the hand)
    a = np.arctan2(y, x)
    rr = np.hypot(x, y)
    p.shape(np.where(c["back"], 0.016 * (0.45 + 0.55 * np.abs(np.cos(a * 2.5)) ** 3) - rr, -9.0), gold,
            (0.1, 0.06, 0.03))
    return p, np.where(c["palm"], 0.9, 0.7), np.zeros(c["s"].shape, np.float32)


def paint_ranger(c):
    """Woodsman's Gloves (the Woodsman set's): worn brown leather, a forest-green suede cuff (the tunic's
    colour; a light suede cuff would read as a bare forearm) with a stitched edge,
    laced shut on the inside of the wrist, three stitched seams down the back of the hand, scuffs, a darker
    reinforced palm."""
    np = __import__("numpy")
    thread = (0.85, 0.78, 0.6)
    p = B.Paint(c, (0.25, 0.145, 0.07), (0.47, 0.31, 0.18), (0.06, 0.035, 0.015), edge_k=0.4, grad=False)
    cuff = _soft_common(p, c, (0.13, 0.23, 0.09), (0.28, 0.42, 0.2), (0.03, 0.06, 0.02), palm_k=0.65)
    p.stitches(cuff, c["t"] - 0.006, c["sx"], thread)
    p.stitches(cuff, c["s"] - (CUFF_END - 0.005), c["sx"], thread)
    nz = np.zeros(c["s"].shape, np.float32)                  # (scuffs: soft worn blotches)
    rng = np.random.default_rng(5)
    for _ in range(6):
        d = rng.normal(size=3)
        d /= np.linalg.norm(d)
        nz += np.sin(c["P"] @ d * 60 * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.3)).astype(np.float32)
    sc = np.clip((nz / 6 - 0.25) * 3, 0, 1)
    p.col = p.col + (p.light_c - p.col) * (0.25 * sc * ~cuff)[..., None]
    for y in (-0.014, 0.0, 0.014):                           # (seams down the back of the hand)
        p.stitches(c["back"] & (c["s"] > 0.016) & (c["s"] < c["sk"] - 0.012), c["hy"] - y, c["s"], thread,
                   gap=0.006)
    inside = cuff & (np.abs(np.abs(c["ang"]) - np.pi) < 0.75)  # (the lacing on the inside of the cuff)
    sxi = (np.abs(c["ang"]) - np.pi) * 0.04 * np.sign(c["ang"])
    p.col = np.where((inside & (np.abs(sxi) < 0.007))[..., None], p.col * 0.6, p.col)
    for side in (-1, 1):
        p.dots(inside & (c["t"] > 0.006), sxi - side * 0.009, c["s"], 0.016, 0.0022, (0.06, 0.04, 0.03),
               (0.4, 0.3, 0.2))
    lace = np.zeros(c["s"].shape, bool)
    for sgn in (-1, 1):
        u = ((c["s"] + sgn * sxi * 0.9) / 0.016) % 1.0
        lace |= inside & (np.abs(sxi) < 0.009) & (np.abs(u - 0.5) < 0.09) & (c["t"] > 0.006)
    p.col = np.where(lace[..., None], np.array((0.72, 0.62, 0.44), np.float32) * (0.8 + 0.35 * c["light"])[..., None],
                     p.col)
    p.h = p.h + 0.35 * lace
    return p, np.where(c["palm"], 0.92, 0.62), np.zeros(c["s"].shape, np.float32)


def paint_acolyte(c):
    """Acolyte's Gloves (the Acolyte set's, its colours turned round from the boots: tan leather would read as a
    bare hand): crimson leather, a cream wool cuff dotted in gold, a tan strap round the wrist knotted on the
    thumb's side."""
    np = __import__("numpy")
    red, red_hi, red_dk = (0.36, 0.05, 0.07), (0.62, 0.14, 0.15), (0.1, 0.015, 0.025)
    cream, cream_hi, cream_dk = (0.8, 0.75, 0.62), (0.98, 0.95, 0.85), (0.35, 0.3, 0.22)
    tan, tan_hi, tan_dk = (0.52, 0.41, 0.28), (0.78, 0.67, 0.5), (0.22, 0.15, 0.09)
    gold = (0.9, 0.7, 0.32)
    p = B.Paint(c, red, red_hi, red_dk, edge_k=0.35, grad=False)
    cuff = _soft_common(p, c, cream, cream_hi, cream_dk)
    p.dots(cuff, c["t"] - 0.032, c["sx"], 0.018, 0.0026, gold, (1, 0.95, 0.7))
    p.band(np.where(cuff, c["t"] - 0.004, 9.0), 0.0035, red, red_hi, red_dk)
    strap = c["filled"] & ~c["fin"] & (np.abs(c["s"] - 0.0) < 0.006)
    p.fill(strap, tan, tan_hi, tan_dk)
    p.h = p.h + 0.3 * strap
    p.groove(np.where(c["filled"] & ~c["fin"], np.abs(c["s"]) - 0.006, 9.0), w=0.0018, lit_off=-0.003, k=0.5)
    kx = (c["ang"] - 1.4) * 0.04
    knot = c["filled"] & ~c["fin"] & (np.hypot(kx, c["s"] - 0.0) < 0.0085)
    p.fill(knot, tan, tan_hi, tan_dk)
    p.h = p.h + 0.4 * knot
    return p, np.where(c["palm"], 0.9, 0.66), np.zeros(c["s"].shape, np.float32)


PAINTERS = {"warrior": paint_warrior, "emberguard": paint_emberguard, "arcanist": paint_arcanist,
            "ranger": paint_ranger, "acolyte": paint_acolyte}


# ------------------------------------------------------------------ main

def look(out, tag, body, arm):
    """Quick Blender close-ups of the left hand (review properly in the game with piece_sheet.gd)."""
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = scn.render.resolution_y = 600
    w = bpy.data.worlds.new("w")
    scn.world = w
    w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.43, 0.46, 1)
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.0
    sun.rotation_euler = (math.radians(40), 0, math.radians(30))
    scn.collection.objects.link(sun)
    cd = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    wr = arm.matrix_world @ arm.data.bones["hand_l"].head_local
    c = wr + Vector((0.01, 0.03, -0.02))
    for nm, d in (("top", Vector((0.05, -0.12, 0.55))), ("bot", Vector((0.05, -0.15, -0.55))),
                  ("front", Vector((0.08, -0.55, 0.05))), ("end", Vector((0.55, -0.15, 0.1)))):
        cam.location = c + d
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        cd.lens = 45
        scn.render.filepath = os.path.join(out, "%s_%s.png" % (tag, nm))
        bpy.ops.render.render(write_still=True)
    for o in (sun, cam):
        bpy.data.objects.remove(o)


def build(items, res, out, only):
    """The glove mesh: the template on the base male, its items painted on it, fitted onto every body."""
    import numpy as np
    K.reset()
    s_arm, s_body, s_extra = B.load_body("base", "Male")
    s_fit = K.Fit(s_arm, s_body)
    left = template(s_fit)
    ctx = bake_ctx(left, s_fit, res)
    imgs = None
    for item in items:
        p, rough, metal = PAINTERS[item](ctx)
        im = p.save(MESH, item, rough, metal)
        imgs = imgs or im
    right = B.mirrored(left, "Glove_r")
    tmpl = [left, right]
    grps = template_parts(left, s_fit)
    brc = bracer_verts(left, s_fit)
    s_parts = [ArmParts(s_fit, "l"), ArmParts(s_fit, "r")]
    offs = offsets(tmpl, s_parts, grps)
    for key, kind, name in [b for b in B.BODIES if not only or b[0] in only]:
        if key == "male":
            arm, body, extra, fit, parts = s_arm, s_body, s_extra, s_fit, s_parts
            objs = []
            for ob in tmpl:
                nb = bpy.data.objects.new(ob.name + "_m", ob.data.copy())
                bpy.context.scene.collection.objects.link(nb)
                objs.append(nb)
        else:
            arm, body, extra = B.load_body(kind, name)
            fit = K.Fit(arm, body)
            parts = [ArmParts(fit, "l"), ArmParts(fit, "r")]
            objs = fit_onto(tmpl, offs, grps, brc, s_arm, s_parts, arm, parts)
            for k, ob in enumerate(objs):
                bracer_on(ob, fit, "l" if k == 0 else "r")
        mask = hide_mask(fit, body, objs)
        gloves = finish(objs, parts, grps, fit, arm, "Gloves")
        K._save(np.stack([mask, mask, mask], -1), "hide_" + key, os.path.join(B.odir(MESH), "hide_%s.png" % key))
        B.export(os.path.join(B.odir(MESH), "%s_%s.glb" % (MESH, key)), arm, [gloves])
        if out:
            K.painted_material(gloves, *imgs)
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [gloves, body, arm]
            look(out, "%s_%s_%s" % (MESH, items[0], key), body, arm)
        for o in [gloves] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 896))        # (TEX_DENSITY: ~1.4 px/mm on the visible faces, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    items = [i for i in a.get("items", "").split(",") if i] or ITEMS
    build(items, res, a.get("out", ""), only)
    print("[gloves] done")


if __name__ == "__main__":
    main()
