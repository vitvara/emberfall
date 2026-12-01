"""Hood (head slot, the cloth sets: Arcanist (mage), Woodsman (rogue)): the Quaternius ranger hood (CC0, from
"Modular Character Outfits - Fantasy", meshes in art/src/hood/), repainted in each set's hand-painted style.

The mesh is the pack's own: six islands (the outer shell's two halves, the lining's two halves, the two thin
strips round the face opening). It was made for this base body, so on the base male it is used as is; on the
base female it is the pack's female hood (same vertices in another order: matched by the pack's UVs, so both
bodies share our UVs and textures); on the elves it is the male hood carried by the bones. The source's own
weights (head, neck, upper spine, clavicles) and normals are kept.

Our UVs: the pack's islands (they sat in a shared atlas) packed onto a sheet of their own, the outer halves
taking most of it. Painted from per-texel coordinates baked off the template: the distance to the face
opening and along it, the distance to the hem and along it, the middle seam, the height.

    blender -b --python art/models/hood.py -- [items=a,b] [res=832] [out=<preview dir>] [bodies=male,...]

Writes assets/chars/hood/: hood_<body>.glb, <item>_{basecolor,normal,orm}.png.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bmesh
import bpy
from mathutils import Matrix, Vector

import armor_kit as K
import boots as B
import pauldrons as P

MESH = "hood"
ITEMS = ["arcanist", "ranger"]
SRC = os.path.join(K.ROOT, "art", "src", "hood")
# the sheet: (u0, v0, u1, v1) per island kind and side (+x is the hero's left); rotated to fit when better
RECTS = {("out", "l"): (0.004, 0.152, 0.496, 0.996), ("out", "r"): (0.504, 0.152, 0.996, 0.996),
         ("in", "l"): (0.004, 0.004, 0.33, 0.146), ("in", "r"): (0.336, 0.004, 0.662, 0.146),
         ("rim", "l"): (0.67, 0.004, 0.996, 0.07), ("rim", "r"): (0.67, 0.08, 0.996, 0.146)}


def sm(a, b, x):
    import numpy as np
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ the mesh

def load_src(sex):
    """The pack's hood for this body ("Male" | "Female"), in world space: (mesh, per-vertex weights, per-vertex
    normals, per-loop pack UVs)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "%s_Ranger_Head_Hood.gltf" % sex))
    new = [o for o in bpy.data.objects if o not in before]
    src = next(o for o in new if o.type == "MESH" and not o.name.startswith("Icosphere"))
    names = {g.index: g.name for g in src.vertex_groups}
    me = src.data.copy()
    me.transform(src.matrix_world)
    W = [{names[g.group]: g.weight for g in v.groups if g.weight > 0.001} for v in me.vertices]
    N = [None] * len(me.vertices)
    for lp, n in zip(me.loops, me.corner_normals):
        if N[lp.vertex_index] is None:
            N[lp.vertex_index] = Vector(n.vector).normalized()
    uv = [tuple(l.uv) for l in me.uv_layers[0].data]
    for o in new:
        bpy.data.objects.remove(o)
    for ca in list(me.color_attributes):
        me.color_attributes.remove(ca)
    while len(me.uv_layers) > 1:
        me.uv_layers.remove(me.uv_layers[-1])
    me.materials.clear()
    return me, W, N, uv


def _key(t):
    return (round(t[0], 4), round(t[1], 4))


def islands(me):
    """Per face its island; per island (kind "out" | "in" | "rim", side "l" | "r")."""
    import numpy as np
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    lab = [-1] * len(bm.faces)
    k = 0
    for f in bm.faces:
        if lab[f.index] >= 0:
            continue
        lab[f.index] = k
        st = [f]
        while st:
            x = st.pop()
            for e in x.edges:
                for g in e.link_faces:
                    if lab[g.index] < 0:
                        lab[g.index] = k
                        st.append(g)
        k += 1
    cen = Vector(np.mean([v.co[:] for v in bm.verts], 0))
    info = []
    for i in range(k):
        fs = [f for f in bm.faces if lab[f.index] == i]
        area = sum(f.calc_area() for f in fs)
        c = sum((f.calc_center_median() for f in fs), Vector()) / len(fs)
        r = sum(((f.calc_center_median() - cen).length for f in fs)) / len(fs)
        info.append({"area": area, "side": "l" if c.x > 0 else "r", "r": r})
    for side in "lr":                     # (of the two big islands on a side, the farther out is the shell)
        big = sorted([d for d in info if d["side"] == side and d["area"] > 0.01], key=lambda d: d["r"])
        big[0]["kind"], big[1]["kind"] = "in", "out"
    for d in info:
        d.setdefault("kind", "rim")
    bm.free()
    return lab, info


def layout(me, lab, info):
    """The islands' pack UVs placed into RECTS: uniform scale (rotated if it fits larger), the thin rim strips
    stretched to fill theirs."""
    import numpy as np
    uv = me.uv_layers[0].data
    for i, d in enumerate(info):
        lps = [li for p in me.polygons if lab[p.index] == i for li in p.loop_indices]
        U = np.array([uv[li].uv[:] for li in lps])
        lo, hi = U.min(0), U.max(0)
        w, h = hi - lo
        u0, v0, u1, v1 = RECTS[(d["kind"], d["side"])]
        rw, rh = u1 - u0, v1 - v0
        Q = (U - lo)
        if d["kind"] == "rim":
            rot = h > w
            if rot:
                Q, w, h = Q[:, ::-1].copy(), h, w
            Q = Q / np.array([max(w, 1e-6), max(h, 1e-6)]) * np.array([rw, rh])
        else:
            s0, s1 = min(rw / w, rh / h), min(rw / h, rh / w)
            rot = s1 > s0
            if rot:
                Q, w, h = Q[:, ::-1].copy(), h, w
            s = max(s0, s1)
            Q = Q * s + (np.array([rw, rh]) - np.array([w, h]) * s) / 2
        Q = Q + np.array([u0, v0])
        for li, q in zip(lps, Q):
            uv[li].uv = tuple(q)


def density(ob, lab, info, res):
    """px/mm on the outer shell (texture density, matched across the armour: ~1.4)."""
    me = ob.data
    uv = me.uv_layers[0].data
    wa = ua = 0.0
    for p in me.polygons:
        if info[lab[p.index]]["kind"] != "out":
            continue
        wa += p.area
        t = [uv[li].uv for li in p.loop_indices]
        ua += abs(sum(t[k].x * t[(k + 1) % len(t)].y - t[(k + 1) % len(t)].x * t[k].y for k in range(len(t)))) / 2
    return res * math.sqrt(ua / max(wa * 1e6, 1e-9))


def new_object(name, me, cos, nrms):
    me = me.copy()
    for v, p in zip(me.vertices, cos):
        v.co = p
    me.normals_split_custom_set_from_vertices([tuple(n) for n in nrms])
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


EAR_X = 0.083        # (wider than this off the middle: an ear, left out of the head's size)


def head_box(arm, fit):
    """The head's extent in its bone's own space (ears left out): (bone matrix, lo, hi)."""
    import numpy as np
    Hm = arm.matrix_world @ arm.data.bones["Head"].matrix_local
    inv = Hm.inverted()
    pts = [inv @ v.co for v, d in zip(fit.bm.verts, fit.dom) if d == "Head" and abs(v.co.x) < EAR_X]
    A = np.array([p[:] for p in pts])
    return Hm, A.min(0), A.max(0)


def onto_body(tmpl_me, W, N, s_arm, s_fit, arm, fit):
    """The template carried onto another body: the head's part sized to the head (in the head bone's space:
    its depth and height matched, the width as their mean; the bones' lengths differ between the race kits,
    so no stretching along them), the neck's and shoulders' parts rigid on their bones."""
    import numpy as np
    Hs, lo_s, hi_s = head_box(s_arm, s_fit)
    Ht, lo_t, hi_t = head_box(arm, fit)
    k = (hi_t - lo_t) / (hi_s - lo_s)
    side = max(range(3), key=lambda i: abs((Hs.to_3x3() @ Vector([1.0 if j == i else 0.0 for j in range(3)])).x))
    others = [i for i in range(3) if i != side]
    k[side] = float(np.mean(k[others]))           # (the bone's sideways axis: the ears skew it; the mean)
    cs, ct = (lo_s + hi_s) / 2, (lo_t + hi_t) / 2
    S = Matrix.Diagonal((*k, 1.0))
    X = {}
    for b in s_arm.data.bones:
        t = arm.data.bones.get(b.name)
        if t is not None:
            X[b.name] = (arm.matrix_world @ t.matrix_local) @ (s_arm.matrix_world @ b.matrix_local).inverted()
    X["Head"] = Ht @ Matrix.Translation(Vector(ct)) @ S @ Matrix.Translation(-Vector(cs)) @ Hs.inverted()
    print("[hood]   head scale", tuple(round(float(x), 3) for x in k))
    cos = [B.follow_bones(X, w, v.co) for v, w in zip(tmpl_me.vertices, W)]
    # the part on the neck and shoulders: as far off (or into) the skin as on the template, so the hem meets
    # the body the same way (the race kits' necks differ: rigid bones alone left a gap at the nape)
    for i, (v, w) in enumerate(zip(tmpl_me.vertices, W)):
        wn = 1.0 - w.get("Head", 0.0)
        if wn < 0.01:
            continue
        h0, n0, _, _ = s_fit.bvh.find_nearest(v.co)
        h1, n1, _, _ = fit.bvh.find_nearest(cos[i])
        if h0 is None or h1 is None:
            continue
        cos[i] = cos[i].lerp(h1 + n1 * (v.co - h0).dot(n0), wn)
    rot = X["Head"].to_3x3().inverted().transposed()
    nrms = [(rot @ n).normalized() for n in N]
    return cos, nrms


def hide_mask(fit, body, hood, lab, info, res=1024):
    """The ear texels outside the hood's outer shell (the elves' long ears would poke through the cloth):
    hidden in the game, so the ears read as tucked under the hood. Nothing on the human bodies."""
    import numpy as np
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    bm.from_mesh(hood.data)
    bm.transform(hood.matrix_world)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if info[lab[f.index]]["kind"] != "out"], context="FACES")
    bm.normal_update()
    cen = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    out_sign = 1.0 if sum((f.calc_center_median() - cen).dot(f.normal) for f in bm.faces) > 0 else -1.0
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    me = body.data
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "POINT")
    for i, a in enumerate(att.data):
        ear = fit.dom[i] == "Head" and abs(fit.bm.verts[i].co.x) > EAR_X
        a.color = (1.0 if ear else 0.0, 0, 0, 1)
    me.uv_layers.active = next((u for u in me.uv_layers if u.active_render), me.uv_layers[0])
    bpy.context.view_layer.update()
    maps = K.bake_maps(body, res, skip=("nrm", "pt", "id", "lz", "bev", "ao"))
    for nm in ("rg", "matid"):
        if me.color_attributes.get(nm):
            me.color_attributes.remove(me.color_attributes[nm])
    P = maps["pos"][..., :3]
    ear = (maps["rg"][..., 0] > 0.5) & (maps["pos"][..., 3] > 0.5)
    m = np.zeros(ear.shape, bool)
    Pf = np.ascontiguousarray(P).reshape(-1, 3)
    for i in np.flatnonzero(ear.ravel()):
        q = Vector(Pf[i].tolist())
        hit, n, _, _ = bvh.find_nearest(q)
        m.flat[i] = hit is not None and (q - hit).dot(n) * out_sign > -0.003   # (outside, or within 3 mm)
    print("[hood]   ears hidden: %d texels" % int(m.sum()))
    return m.astype(np.float32)


GAME_HAIR = {"Male": ["Hair_SimpleParted", "Hair_Beard"], "Female": ["Hair_Long"]}   # (CharModel.HAIR)


def game_hair(arm, sex):
    """The hair the game gives a dressed human (CharModel.HAIR), on this armature: [(game name, object)]."""
    out = []
    for nm in GAME_HAIR[sex]:
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(K.BASE, "hair", nm + ".gltf"))
        new = [o for o in bpy.data.objects if o not in before]
        for o in new:
            if o.type == "MESH" and not o.name.startswith("Icosphere"):
                mw = o.matrix_world.copy()
                o.parent = arm
                o.matrix_world = mw
                for m in o.modifiers:
                    if m.type == "ARMATURE":
                        m.object = arm
                out.append((nm, o))
        for o in new:
            if o.type == "ARMATURE" or o.name.startswith("Icosphere"):
                bpy.data.objects.remove(o)
    return out


def hooded_hair(hood, hairs, arm, fit, margin=0.004, soft=0.02):
    """Each hair mesh pressed in under the hood (the game swaps these in while a hood is worn): every point
    the cloth covers (a ray from the head's middle through it meets the hood: the face opening lets the fringe
    be) is drawn in toward the middle until it sits inside the lining, softly (strands keep their order, the
    outermost just under the cloth); hair below the hood's hem is left as it hangs."""
    import numpy as np
    from mathutils.bvhtree import BVHTree
    bm = bmesh.new()
    bm.from_mesh(hood.data)
    bm.transform(hood.matrix_world)
    z_hem = min(v.co.z for v in bm.verts) + 0.02
    bvh = BVHTree.FromBMesh(bm)
    bm.free()
    Hm, lo, hi = head_box(arm, fit)
    C = Hm @ Vector(((lo + hi) / 2).tolist())
    for _, ob in hairs:
        mw = ob.matrix_world
        inv = mw.inverted()
        moved = 0
        for v in ob.data.vertices:
            p = mw @ v.co
            d = p - C
            r = d.length
            if r < 1e-5:
                continue
            hit = bvh.ray_cast(C, d / r, 0.6)
            if hit[0] is None:
                continue
            t1 = hit[3] - margin
            t0 = t1 - soft
            if r <= t0:
                continue
            r2 = t0 + (t1 - t0) * (1 - math.exp(-(r - t0) / (t1 - t0))) if t1 > t0 else t1
            w = float(sm(z_hem, z_hem + 0.05, p.z))
            q = C + d / r * (r + (r2 - r) * w)
            v.co = inv @ q
            moved += 1
        print("[hood]   hair %s: %d of %d points pressed in" % (ob.name, moved, len(ob.data.vertices)))


def finish(ob, W, arm):
    ob.vertex_groups.clear()
    B.assign_weights(ob, W, arm, its=0)
    ob.name = ob.data.name = "Hood"
    return ob


# ------------------------------------------------------------------ painting

def _chains(bm, edges):
    """Boundary edges chained into polylines (lists of points), each from its highest end."""
    adj = {}
    for e in edges:
        a, b = e.verts
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    seen, out = set(), []
    while True:
        ends = [v for v in adj if v not in seen and len(adj[v]) == 1]
        rest = [v for v in adj if v not in seen]
        if not rest:
            break
        start = max(ends or rest, key=lambda v: v.co.z)
        line, v = [], start
        while v is not None and v not in seen:
            seen.add(v)
            line.append(v.co.copy())
            v = next((w for w in adj[v] if w not in seen), None)
        if len(line) > 1:
            out.append(line)
    return out


def _samples(lines, step=0.0015):
    """Points along the polylines every `step` metres, with their arc length from the line's start."""
    import numpy as np
    pts, arc = [], []
    for line in lines:
        s = 0.0
        for a, b in zip(line[:-1], line[1:]):
            L = (b - a).length
            n = max(1, int(L / step))
            for k in range(n):
                pts.append(a.lerp(b, k / n)[:])
                arc.append(s + L * k / n)
            s += L
        pts.append(line[-1][:])
        arc.append(s)
    return np.array(pts, np.float32), np.array(arc, np.float32)


def _nearest(Pq, S, A, chunk=16000):
    """Per query point: the distance to the nearest sample and that sample's arc length."""
    import numpy as np
    d = np.empty(len(Pq), np.float32)
    a = np.empty(len(Pq), np.float32)
    S = S.astype(np.float64)
    s2 = (S * S).sum(1)
    for i in range(0, len(Pq), chunk):
        q = Pq[i:i + chunk].astype(np.float64)
        D = s2[None, :] - 2.0 * (q @ S.T)                  # (|q - s|^2 less |q|^2: the same argmin)
        j = D.argmin(1)
        d[i:i + chunk] = np.sqrt(np.maximum(D[np.arange(len(q)), j] + (q * q).sum(1), 0.0))
        a[i:i + chunk] = A[j]
    return d, a


def edge_lines(ob, lab, info):
    """The outer shell's edges: the face opening (beside the rim strips) and the middle seam (x = 0; it runs
    on under the head: the pack's hood is a closed sack, the neck passing through its floor)."""
    import numpy as np
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    rimv = np.array([v.co[:] for f in bm.faces if info[lab[f.index]]["kind"] == "rim" for v in f.verts])
    face, seam = [], []
    for e in bm.edges:
        if not e.is_boundary or info[lab[e.link_faces[0].index]]["kind"] != "out":
            continue
        m = (e.verts[0].co + e.verts[1].co) / 2
        if abs(e.verts[0].co.x) < 0.003 and abs(e.verts[1].co.x) < 0.003:
            seam.append(e)
        elif np.min(np.linalg.norm(rimv - np.array(m[:]), axis=1)) < 0.03:   # (the rim strips: ~1 cm in)
            face.append(e)
    out = {"face": _chains(bm, face), "seam": _chains(bm, seam)}
    bm.free()
    return out


def hem_line(fit, Pm, outer):
    """Where the hood goes into the body (its visible bottom edge): per outer texel inside the body or not,
    and points along the line between (texels inside with a visible neighbour). Only low on the shell (the
    neck and shoulders): the ears touch it higher up."""
    import numpy as np
    inside = np.zeros(outer.shape, bool)
    Pf = np.ascontiguousarray(Pm).reshape(-1, 3)
    zs = Pm[..., 2][outer]
    zlo = float(np.percentile(zs, 1) + 0.3 * (np.percentile(zs, 99.5) - np.percentile(zs, 1)))
    for i in np.flatnonzero((outer & (Pm[..., 2] < zlo)).ravel()):
        q = Vector(Pf[i].tolist())
        hit, n, _, _ = fit.bvh.find_nearest(q)
        inside.flat[i] = hit is not None and (q - hit).dot(n) < 0.0
    vis = outer & ~inside
    nb = np.zeros(outer.shape, bool)
    for ax in (0, 1):
        for s in (1, -1):
            nb |= np.roll(vis, s, ax)
    line = inside & nb
    S = Pm[line]
    if len(S) > 4000:
        S = S[np.random.default_rng(1).choice(len(S), 4000, replace=False)]
    print("[hood] hem: %.0f%% of the shell inside the body, %d line points" % (100 * inside.sum() / max(outer.sum(), 1), len(S)))
    return inside, S.astype(np.float32)


def bake_ctx(ob, lab, info, arm, fit, res):
    """The template baked once; per texel: position, normal, light, AO, edges; the island kind (from the sheet);
    distance to and along the face opening and the hem; the head's centre and azimuth."""
    import numpy as np
    lines = edge_lines(ob, lab, info)
    bpy.context.view_layer.update()
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev", "rg"))
    if ob.data.color_attributes.get("matid"):
        ob.data.color_attributes.remove(ob.data.color_attributes["matid"])
    Pm = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    X, Y, Z = Pm[..., 0], Pm[..., 1], Pm[..., 2]
    Uu = (np.arange(res)[None, :] + 0.5) / res * np.ones((res, 1))
    Vv = (np.arange(res)[:, None] + 0.5) / res * np.ones((1, res))
    outer = filled & (Vv > 0.149)
    rim = filled & (Vv < 0.149) & (Uu > 0.666)
    lining = filled & ~outer & ~rim
    q = Pm[filled]
    S, A = _samples(lines["face"])
    d, a = _nearest(q, S, A)
    df = np.full(X.shape, 9.0, np.float32)
    sf = np.zeros(X.shape, np.float32)
    df[filled], sf[filled] = d, a
    S2, A2 = _samples(lines["seam"][:1])               # (the middle line, from the peak over the crown)
    ss = np.full(X.shape, 9.0, np.float32)
    ss[filled] = _nearest(q, S2, A2)[1]
    hidden, HS = hem_line(fit, Pm, outer)
    dh = np.full(X.shape, 9.0, np.float32)
    dh[outer] = _nearest(Pm[outer], HS, np.zeros(len(HS), np.float32))[0]
    dh = np.where(hidden, -dh, dh)                       # (metres above the hood's visible bottom edge)
    head = arm.matrix_world @ arm.data.bones["Head"].head_local
    zs = Z[outer]
    z0, z1 = float(np.percentile(zs, 1)), float(np.percentile(zs, 99.5))
    yc = float(head.y)
    L = np.array([0.0, -0.55, 0.83], np.float32)
    L /= np.linalg.norm(L)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    return {"P": Pm, "N": N, "X": X, "Y": Y, "Z": Z, "res": res, "filled": filled, "outer": outer,
            "lining": lining, "rim": rim, "df": df, "sf": sf, "ss": ss, "dh": dh, "hidden": hidden,
            "sh": np.arctan2(X, -(Y - float(head.y))) * 0.1, "zt": np.clip((Z - z0) / (z1 - z0), 0, 1),
            "az": np.arctan2(X, -(Y - yc)), "yc": yc, "z0": z0, "z1": z1, "zmin": z0,
            "up": np.clip(N[..., 2] * 0.5 + 0.5, 0, 1), "light": np.clip((N @ L + 0.35) / 1.35, 0, 1),
            "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1), "edge": np.clip(c, 0, 1) ** 0.8}


def folds(p, c, m, k=0.5, n=7.0, seed=4):
    """Hand-painted cloth folds: broad soft troughs running down from the crown to the hem, deeper and
    tighter low at the back where the hood gathers on the shoulders, a lit ridge beside each."""
    np = p.np
    rng = np.random.default_rng(seed)
    az, zt = c["az"], c["zt"]
    wob = 0.35 * np.sin(zt * 5.0 + rng.uniform(0, 6)) + 0.18 * np.sin(zt * 11.0 + az * 2 + rng.uniform(0, 6))
    ph = az * n + wob
    w = np.sin(ph)
    env = m * sm(0.92, 0.5, zt) * (0.55 + 0.45 * sm(0.6, 2.4, np.abs(az)))   # (not on the crown; more behind)
    trough = np.clip((-w - 0.35) / 0.65, 0, 1) ** 1.5 * env
    ridge = np.clip((w - 0.55) / 0.45, 0, 1) ** 2 * env
    p.col = p.col * (1 - k * 0.6 * trough)[..., None] + p.dark * (k * 0.6 * trough)[..., None]
    p.col = p.col + (p.light_c * 1.1 - p.col) * (k * 0.35 * ridge * c["light"])[..., None]
    p.h = p.h - 0.6 * trough + 0.3 * ridge
    # a sag under the chin at the sides of the opening: two curved folds following the face edge
    sag = m & (c["df"] > 0.03) & (c["df"] < 0.075) & (c["zt"] < 0.45)
    wv = np.sin((c["df"] - 0.03) / 0.045 * 2 * np.pi)
    cr = np.clip((-wv - 0.4) / 0.6, 0, 1) * sag * sm(0.45, 0.2, c["zt"])
    p.col = p.col * (1 - 0.35 * k * cr)[..., None] + p.dark * (0.35 * k * cr)[..., None]
    p.h = p.h - 0.4 * cr


def _base(c, S):
    """The cloth: WoW's painted light (bright crown, dark low), folds, a contact shadow over the hem."""
    np = __import__("numpy")
    o = c["outer"]
    p = B.Paint(c, *S["cloth"], edge_k=0.25, grad=False)
    P._wow_light(p, c, {"gloss": S.get("gloss", 0.15)}, o)
    folds(p, c, o, k=S.get("fold_k", 0.85))
    crown = o * sm(0.6, 0.95, c["zt"]) * np.clip(c["light"] * 1.3 - 0.3, 0, 1)
    p.col = p.col + (p.light_c * 1.15 - p.col) * (0.3 * crown)[..., None]
    hem = o * np.clip(1 - np.maximum(c["dh"], 0) / 0.05, 0, 1) ** 1.5
    p.col = p.col * (1 - 0.45 * hem)[..., None] + p.dark * (0.45 * hem)[..., None]
    return p


def band_shadow(p, c, TW, w=0.012, k=0.4):
    """The trim band's shadow on the cloth beside it."""
    np = p.np
    d = c["df"] - TW
    sh = c["outer"] * (d > 0) * np.clip(1 - d / w, 0, 1) ** 1.5
    p.col = p.col * (1 - k * sh)[..., None] + p.dark * (k * sh)[..., None]


def _scuffs(p, c, m, k=0.22, seed=5):
    np = p.np
    nz = np.zeros(c["Z"].shape, np.float32)
    rng = np.random.default_rng(seed)
    for _ in range(6):
        d = rng.normal(size=3)
        d /= np.linalg.norm(d)
        nz += np.sin(c["P"] @ d * 55 * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.3)).astype(np.float32)
    sc = np.clip((nz / 6 - 0.25) * 3, 0, 1)
    p.col = p.col + (p.light_c - p.col) * (k * sc * m)[..., None]


def paint_arcanist(c):
    """Arcanist's Cowl: indigo wool, a broad plum band round the face worked with gold-thread runes between
    gold piping, a gold star over the brow, a gold-thread seam down the back to a star at the nape, a plum
    hem dotted in gold, a plum lining."""
    np = __import__("numpy")
    S = {"cloth": P.INDIGO, "gloss": 0.2}
    p = _base(c, S)
    o, ln, df, sf = c["outer"], c["lining"], c["df"], c["sf"]
    TW = 0.032
    band_shadow(p, c, TW)
    band = o & (df < TW)
    p.fill(band, *P.PLUM)
    p.fill(ln, P.PLUM[0], P.PLUM[1], P.PLUM[2], k=1.0)
    p.col = np.where(ln[..., None], p.col * 0.55, p.col)            # (the lining in the hood's shadow)
    p.fill(ln & (df < 0.014), *P.PLUM)                               # (the band turned over the edge)
    p.band(np.where(o, df - TW, 9.0), 0.0028, *P.AGOLD)
    p.band(np.where(o | ln, df - 0.003, 9.0), 0.0026, *P.AGOLD)
    P._runes(p, c, band & (df > 0.008) & (df < TW - 0.007), sf, df - TW / 2, P.AGOLD[0])
    # the star over the brow: on the dome just behind the band's top (the band itself is the hood's peak there,
    # edge-on from the front)
    u = c["X"]
    v = c["ss"] - (TW + 0.034)                         # (ss: metres along the middle line from the peak)
    sm_ = o & (np.abs(u) < 0.05) & (df > TW + 0.003)
    P._star(p, sm_, u, v, 0.026, P.AGOLD[0], (0.12, 0.06, 0.03), n=2.0)
    gem = sm_ & (np.hypot(u, v) < 0.0065)
    p.col = np.where(gem[..., None], np.array((0.55, 0.18, 0.85), np.float32) * (0.7 + 0.6 * c["light"])[..., None], p.col)
    p.col = np.where((gem & (np.hypot(u + 0.002, v - 0.002) < 0.002))[..., None],
                     np.array((0.95, 0.85, 1.0), np.float32), p.col)
    p.h = p.h + 0.3 * gem
    # the seam down the back: gold thread, a star at the nape
    back = o & (c["Y"] > c["yc"] - 0.02) & (df > TW + 0.004)
    p.band(np.where(back, np.abs(c["X"]), 9.0), 0.0016, *P.AGOLD)
    zn = c["z0"] + 0.42 * (c["z1"] - c["z0"])
    P._star(p, back, c["X"], c["Z"] - zn, 0.028, P.AGOLD[0], (0.12, 0.06, 0.03), n=2.0)
    # the hem: a plum band, gold piping, gold dots
    hb = o & (c["dh"] > 0) & (c["dh"] < 0.022) & (df > TW)
    p.fill(hb, *P.PLUM)
    p.band(np.where(o & (df > TW) & (c["dh"] > 0), c["dh"] - 0.022, 9.0), 0.0024, *P.AGOLD)
    p.dots(hb, c["dh"] - 0.011, c["sh"], 0.022, 0.0026, P.AGOLD[0], P.AGOLD[1])
    p.fill(c["rim"], *P.AGOLD)
    gold = (p.col[..., 0] > p.col[..., 2] * 1.4) & o
    rough = np.where(gold, 0.45, 0.88)
    metal = np.where(gold, 0.5, 0.0)
    return p, rough, metal


def paint_ranger(c):
    """Woodsman's Hood: forest-green wool (the tunic's), a brown leather band round the face stitched in pale
    thread, a stitched seam down the middle, a leather hem, a darker stitched patch on the right, worn."""
    np = __import__("numpy")
    S = {"cloth": ((0.13, 0.22, 0.09), (0.3, 0.44, 0.2), (0.03, 0.055, 0.02)), "gloss": 0.1, "fold_k": 0.65}
    p = _base(c, S)
    o, ln, df, sf = c["outer"], c["lining"], c["df"], c["sf"]
    TW = 0.024
    band_shadow(p, c, TW)
    band = o & (df < TW)
    p.fill(band, *P.LEATHER)
    p.fill(ln, (0.07, 0.1, 0.045), (0.16, 0.2, 0.1), (0.02, 0.03, 0.01))
    p.col = np.where(ln[..., None], p.col * 0.6, p.col)
    p.fill(ln & (df < 0.012), *P.LEATHER)
    p.groove(np.where(o, df - TW, 9.0), w=0.0022, lit_off=0.003, k=0.6)
    p.stitches(band, df - 0.0045, sf, P.THREAD)
    p.stitches(band, df - (TW - 0.0045), sf, P.THREAD)
    # the middle seam: a groove, stitches either side
    seam = o & (df > TW)
    p.groove(np.where(seam, np.abs(c["X"]), 9.0), w=0.0018, lit_off=0.0028, k=0.5)
    for s in (-1, 1):
        p.stitches(seam, c["X"] - s * 0.0042, c["Z"] + 0.6 * c["Y"], P.THREAD, gap=0.0065)
    # the hem: leather, stitched
    hb = o & (c["dh"] > 0) & (c["dh"] < 0.018) & (df > TW)
    p.fill(hb, *P.LEATHER)
    p.groove(np.where(o & (df > TW) & (c["dh"] > 0), c["dh"] - 0.018, 9.0), w=0.002, lit_off=-0.0028, k=0.55)
    p.stitches(hb, c["dh"] - 0.012, c["sh"], P.THREAD)
    # a patch on the right side, behind the face (darker wool, stitched round)
    zc = c["z0"] + 0.55 * (c["z1"] - c["z0"])
    u, v = -c["az"] - 1.9, (c["Z"] - zc)
    dpatch = 0.03 - np.maximum(np.abs(u * 0.09), np.abs(v) * 1.15)
    pm = o & (c["X"] < 0) & (dpatch > 0) & (df > TW + 0.01)
    p.col = np.where(pm[..., None], p.col * np.array((0.72, 0.8, 0.62), np.float32), p.col)
    p.groove(np.where(o & (c["X"] < 0) & (df > TW + 0.01), np.abs(dpatch), 9.0), w=0.0016, lit_off=0.0025, k=0.45)
    p.stitches(pm, dpatch - 0.004, u * 0.09 + v, P.THREAD, gap=0.006)
    _scuffs(p, c, o & ~band & ~hb)
    p.wear(band | hb, n=18, k=0.6)
    p.fill(c["rim"], *P.LEATHER)
    leather = band | hb | c["rim"]
    return p, np.where(leather, 0.7, 0.92), np.zeros(c["Z"].shape, np.float32)


PAINTERS = {"arcanist": paint_arcanist, "ranger": paint_ranger}


# ------------------------------------------------------------------ main

def export(path, arm, objs):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_skins=True,
                              export_animations=False, export_apply=False, export_materials="NONE")
    print("[hood] exported", path)


def build(items, res, out, only):
    import numpy as np
    import helmet as Hm
    K.reset()
    s_arm, s_body, s_extra = B.load_body("base", "Male")
    me, W, N, src_uv = load_src("Male")
    lab, info = islands(me)
    print("[hood] islands", [(d["kind"], d["side"], round(d["area"], 4)) for d in info])
    tmpl = new_object("Hood_t", me, [v.co for v in me.vertices], N)
    layout(tmpl.data, lab, info)
    print("[hood] outer density %.2f px/mm at %d" % (density(tmpl, lab, info, res), res))
    tmpl.data.materials.append(K.material("cloth", (0.3, 0.3, 0.35), rough=0.8))
    s_fit = K.Fit(s_arm, s_body)
    ctx = bake_ctx(tmpl, lab, info, s_arm, s_fit, res)
    imgs = {}
    for item in items:
        p, rough, metal = PAINTERS[item](ctx)
        imgs[item] = p.save(MESH, item, rough, metal)
    tmpl.hide_render = True
    for key, kind, name in [b for b in B.BODIES if not only or b[0] in only]:
        print("[hood] body", key)
        if key == "male":
            arm, body, extra = s_arm, s_body, s_extra
            cos, nrms = [v.co.copy() for v in me.vertices], N
        else:
            arm, body, extra = B.load_body(kind, name)
            if key == "female":             # (the pack's own female hood, matched to ours by its UVs)
                fme, _, fN, fuv = load_src("Female")
                at = {}
                for lp, t in zip(fme.loops, fuv):
                    at[_key(t)] = lp.vertex_index
                idx = [None] * len(me.vertices)
                for lp, t in zip(me.loops, src_uv):
                    idx[lp.vertex_index] = at[_key(t)]
                cos = [fme.vertices[j].co.copy() for j in idx]
                nrms = [fN[j] for j in idx]
            else:
                cos, nrms = onto_body(me, W, N, s_arm, s_fit, arm, K.Fit(arm, body))
        ob = new_object("Hood_" + key, tmpl.data, cos, nrms)
        mask = hide_mask(K.Fit(arm, body) if key != "male" else s_fit, body, ob, lab, info)
        K._save(np.stack([mask, mask, mask], -1), "hide_" + key, os.path.join(B.odir(MESH), "hide_%s.png" % key))
        fit = s_fit if key == "male" else K.Fit(arm, body)
        if kind == "base":
            hairs = game_hair(arm, name)
        else:
            hairs = [(e.name.split(".")[0], e) for e in extra if "Hair" in e.name]
        hooded_hair(ob, hairs, arm, fit)
        for hn, ho in hairs:
            export(os.path.join(B.odir(MESH), "hair_%s_%s.glb" % (key, hn)), arm, [ho])
        hood = finish(ob, W, arm)
        export(os.path.join(B.odir(MESH), "%s_%s.glb" % (MESH, key)), arm, [hood])
        if out:
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [hood, body, arm] + [h for _, h in hairs] + [e for e in extra if "Hair" not in e.name and "Horns" not in e.name]
            for item in items:
                hood.data.materials.clear()
                K.painted_material(hood, *imgs[item])
                Hm.look(out, "%s_%s_%s" % (MESH, item, key), arm)
        for o in [hood] + [h for _, h in hairs] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 896))        # (TEX_DENSITY: ~1.4 px/mm on the outer shell, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    items = [i for i in a.get("items", "").split(",") if i] or ITEMS
    build(items, res, a.get("out", ""), only)
    print("[hood] done")


if __name__ == "__main__":
    main()
