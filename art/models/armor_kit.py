"""Heroes on the Quaternius Universal Base Characters (CC0) with armour generated here, fitted to the body.

The base body (Superhero_Male/Female_FullBody) is on the UE-style skeleton the Universal Animation Library
uses, so every CharModel clip plays on it. Armour pieces are built from the body itself: a region of its
surface is copied, pushed out into a shell, given a thickness, rims and rivets, and skinned with the body's
own weights (so it bends with the limb it covers); hard pieces (pauldrons, a helm) follow one bone.

    blender -b --python art/models/armor_kit.py -- [set=plate] [hair=SimpleParted] [beard=1] [out=<dir>]

Base pack: assets/models/quaternius/base/ (unzipped "Universal Base Characters[Standard]").
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASE = os.path.join(ROOT, "assets", "models", "quaternius", "base")


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return dict(x.split("=", 1) for x in a if "=" in x)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load_base(sex="Male", hair="SimpleParted", beard=True, brows=True):
    """Import the base body and its hair pieces; returns (armature, body mesh, [hair meshes])."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(BASE, "Superhero_%s_FullBody.gltf" % sex))
    objs = [o for o in bpy.data.objects if o not in before]
    arm = next(o for o in objs if o.type == "ARMATURE")
    meshes = [o for o in objs if o.type == "MESH"]
    extra = []
    for nm in ([("Hair_" + hair)] if hair else []) + (["Hair_Beard"] if beard else []):   # (the body has its own brows)
        b2 = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=os.path.join(BASE, "hair", nm + ".gltf"))
        new = [o for o in bpy.data.objects if o not in b2]
        for o in new:
            if o.type == "ARMATURE":   # (rigged to a head bone of its own skeleton: re-parent onto ours)
                for c in [c for c in new if c.type == "MESH"]:
                    mw = c.matrix_world.copy()
                    c.parent = arm
                    c.matrix_world = mw
                    for m in c.modifiers:
                        if m.type == "ARMATURE":
                            m.object = arm
        extra += [o for o in new if o.type == "MESH"]
        for o in new:
            if o.type == "ARMATURE":
                bpy.data.objects.remove(o)
    giz = [o for o in bpy.data.objects if o.type == "MESH" and o.name.startswith("Icosphere")]   # (bone-shape gizmos)
    meshes = [o for o in meshes if o not in giz]
    extra = [o for o in extra if o not in giz]
    for o in giz:
        bpy.data.objects.remove(o)
    return arm, meshes, extra


# ------------------------------------------------------------------ fitting helpers

def load_race(race):
    """One of our generated races (art/models/characters.py -> assets/chars/body_<race>.glb, same skeleton as
    the base characters), its painted skin from assets/chars/tex/skin_<race>.png; returns as load_base."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "chars", "body_%s.glb" % race))
    objs = [o for o in bpy.data.objects if o not in before]
    arm = next(o for o in objs if o.type == "ARMATURE")
    for o in [o for o in objs if o.type == "MESH" and o.name.startswith("Icosphere")]:
        objs.remove(o)
        bpy.data.objects.remove(o)
    body = next(o for o in objs if o.type == "MESH" and o.name.startswith("Body"))
    skin = bpy.data.images.load(os.path.join(ROOT, "assets", "chars", "tex", "skin_%s.png" % race))
    for m in body.data.materials:          # (the skin texture is applied in the game: give it to the body here)
        if m and m.use_nodes and m.name.startswith("skin"):
            t = m.node_tree.nodes.new("ShaderNodeTexImage")
            t.image = skin
            m.node_tree.links.new(t.outputs["Color"], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    others = [o for o in objs if o.type == "MESH" and o is not body]
    return arm, [body], others


class Fit:
    """The body in world space (rest pose): a BVH to fit against, its vertex weights, each vertex's main bone."""

    def __init__(self, arm, body):
        from mathutils.bvhtree import BVHTree
        self.arm, self.body = arm, body
        self.bm = bmesh.new()
        self.bm.from_mesh(body.data)
        self.bm.transform(body.matrix_world)
        self.bm.normal_update()
        self.bm.verts.ensure_lookup_table()
        self.bm.faces.ensure_lookup_table()
        self.bvh = BVHTree.FromBMesh(self.bm)
        names = {g.index: g.name for g in body.vertex_groups}
        self.w = [{names[g.group]: g.weight for g in v.groups if g.weight > 0.001} for v in body.data.vertices]
        self.dom = [max(w, key=w.get) if w else "" for w in self.w]

    def bone(self, name, tail=False):
        b = self.arm.data.bones[name]
        return self.arm.matrix_world @ (b.tail_local if tail else b.head_local)

    def push_out(self, verts, offset):
        """Every vertex at least `offset` off the skin, along the skin's normal."""
        for v in verts:
            hit, n, _, _ = self.bvh.find_nearest(v.co)
            if hit is None:
                continue
            d = (v.co - hit).dot(n)
            if d < offset:
                v.co += n * (offset - d)

    def weights_at(self, p):
        """The body's bone weights at a point: its nearest face's vertices, by inverse distance."""
        hit, _, fi, _ = self.bvh.find_nearest(p)
        if hit is None:
            return {}
        acc, tot = {}, 0.0
        for v in self.bm.faces[fi].verts:
            k = 1.0 / max((v.co - hit).length, 1e-4)
            tot += k
            for g, w in self.w[v.index].items():
                acc[g] = acc.get(g, 0.0) + w * k
        return {g: w / tot for g, w in acc.items()}


def _new_object(name, bm, mat=None):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    for p in me.polygons:
        p.use_smooth = True
    if mat is not None:
        me.materials.append(mat)
    return ob


def _apply_mods(ob):
    """Bake the modifier stack into the mesh (no operators: works headless)."""
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    old = ob.data
    ob.modifiers.clear()
    ob.data = me
    bpy.data.meshes.remove(old)


def _loops(bm):
    """The boundary edges of a mesh, chained into loops (lists of verts)."""
    edges = [e for e in bm.edges if e.is_boundary]
    nb = {}
    for e in edges:
        a, b = e.verts
        nb.setdefault(a, []).append(b)
        nb.setdefault(b, []).append(a)
    seen, out = set(), []
    for start in nb:
        if start in seen:
            continue
        loop, prev, cur = [start], None, start
        seen.add(start)
        while True:
            nxt = [x for x in nb[cur] if x is not prev and x not in seen]
            if not nxt:
                break
            prev, cur = cur, nxt[0]
            seen.add(cur)
            loop.append(cur)
        if len(loop) > 4:
            out.append(loop)
    return out


RIVETS_PAINTED = None
TORSO_REF = {}   # (the torso's axis and heights: where the painted breastplate and backplate sit)


def plate_sd(x, y, z):
    """Signed distance (metres, > 0 inside) to the painted breastplate and backplate on the torso, from
    height and the angle round the torso's axis. Works on numbers and numpy arrays. Returns a dict per plate:
    d, which edge is nearest (0 bottom, 1 side, 2 neckline) and the coordinate along that edge."""
    import numpy as np
    R = TORSO_REF
    rx = np.hypot(x, y - R["cy"])
    phi = np.arctan2(x, -(y - R["cy"]))                # (0 at the front, +-pi at the back)
    rn = np.hypot(x, y - R["ny"])
    out = []
    for back in (False, True):
        a = (np.pi - np.abs(phi)) if back else np.abs(phi)
        zb = R["zb"] - (0.02 if back else 0.06) * np.clip(1 - a / 0.9, 0, 1)     # (the front comes to a point)
        side = ((1.2 if back else 1.25) - a) * rx
        dip = (0.02 if back else 0.065) * np.clip(1 - a / 0.55, 0, 1)             # (a V at the front of the neck)
        top = np.where(rn < 0.13, (R["neck_z"] - 0.03 - dip) - z, 1.0)
        comps = np.stack(np.broadcast_arrays(z - zb, side, top), axis=0)
        kind = np.argmin(comps, axis=0)
        t = np.where(kind == 1, z, a * rx)
        out.append({"d": np.min(comps, axis=0), "kind": kind, "t": t, "a": a, "rx": rx, "x": x, "zrel": z - zb})
    return out[0], out[1]


def _in_poly(x, y, poly):
    """Point-in-polygon for arrays (even-odd rule)."""
    import numpy as np
    inside = np.zeros(np.shape(x), dtype=bool)
    m = len(poly)
    for i in range(m):
        x0, y0 = poly[i]
        x1, y1 = poly[(i + 1) % m]
        cond = ((y0 > y) != (y1 > y)) & (x < (x1 - x0) * (y - y0) / ((y1 - y0) + 1e-12) + x0)
        inside ^= cond
    return inside


def _paint_cuirass(P, light, occ, col, height, mask, N=None):
    """The breastplate and backplate painted on the torso: steel lit from above with a crease down the
    middle (lit on one side, shaded on the other), a gold border with its own highlight, a bright bevel line
    inside it and a cast shadow outside, rivets along the border, leather straps with buckles across the
    sides. Writes col and height where mask."""
    import numpy as np
    if not TORSO_REF or not mask.any():
        return
    idx = np.nonzero(mask)
    X, Y, Zp = P[..., 0][idx], P[..., 1][idx], P[..., 2][idx]
    df, db = plate_sd(X, Y, Zp)
    fr = df["d"] >= db["d"]
    D = np.where(fr, df["d"], db["d"])
    A = np.where(fr, df["a"], db["a"])
    K = np.where(fr, df["kind"], db["kind"])
    T = np.where(fr, df["t"], db["t"])
    rx = df["rx"]
    ZR = np.where(fr, df["zrel"], db["zrel"])
    c = col[idx]
    h = height[idx]
    lt, oc = light[idx], occ[idx]
    sb, sh_, sd = [np.array(v, dtype=np.float32) for v in METAL["silver"]]
    gb, gh, gd = [np.array(v, dtype=np.float32) for v in METAL["gold"]]
    TR = 0.016
    zb, zt_ = TORSO_REF["zb"] - 0.06, TORSO_REF["neck_z"]
    g = np.clip((Zp - zb) / (zt_ - zb), 0, 1) ** 0.85
    ftone = 0.92 + 0.14 * lt
    shade = np.clip((1 - oc) * 0.6, 0, 0.5)[:, None]
    # steel
    steel = sb * ((0.5 + 0.6 * g) * ftone)[:, None]
    steel = steel + (sh_ - steel) * (0.18 * np.clip(g - 0.7, 0, 1) / 0.3)[:, None]
    ridge = np.clip(1 - (A * rx) / 0.02, 0, 1)                            # (the crease down the middle)
    lit_side = (X < 0)
    steel = np.where(lit_side[:, None], steel + (sh_ - steel) * (0.4 * ridge)[:, None],
                     steel * (1 - 0.3 * ridge)[:, None])
    bev = np.clip(1 - np.abs(D - (TR + 0.004)) / 0.003, 0, 1)             # (a lit bevel inside the border)
    steel = steel + (sh_ - steel) * (0.45 * bev)[:, None]
    zc = (TORSO_REF["zb"] + TORSO_REF["neck_z"]) / 2
    sheen = np.exp(-((Zp - (zc + 0.07)) / 0.035) ** 2) * np.clip(1 - A / 1.1, 0, 1)     # (a soft light across the chest)
    steel = steel + (sh_ - steel) * (0.22 * sheen * ftone)[:, None]
    # lames: the plate's lower part painted as overlapping bands (a dark seam, a lit edge above it)
    lame = np.zeros_like(D)
    for zl in (0.05, 0.1):
        seam = np.clip(1 - np.abs(ZR - zl) / 0.003, 0, 1)
        lit = np.clip(1 - np.abs(ZR - zl - 0.005) / 0.003, 0, 1)
        steel = steel * (1 - 0.6 * seam)[:, None] + sd * (0.6 * seam)[:, None]
        steel = steel + (sh_ - steel) * (0.5 * lit)[:, None]
        lame += lit * 0.3 - seam * 0.3
    # an engraved line running inside the gold border
    eng = np.clip(1 - np.abs(D - (TR + 0.024)) / 0.0016, 0, 1)
    eng_l = np.clip(1 - np.abs(D - (TR + 0.0265)) / 0.0014, 0, 1)
    steel = steel * (1 - 0.55 * eng)[:, None] + sd * (0.55 * eng)[:, None]
    steel = steel + (sh_ - steel) * (0.35 * eng_l)[:, None]
    # the ember emblem on the breastplate: gold, outlined dark, lit along its upper edge
    ex, ez = X / 0.062, (Zp - (zc + 0.005)) / 0.062
    emb = _in_poly(ex, ez, FLAME) & fr & (A < 0.7)
    emb_o = _in_poly(ex / 1.18, (ez + 0.03) / 1.18, FLAME) & fr & (A < 0.7) & ~emb
    emb_hl = emb & ~_in_poly(ex, ez + 0.09, FLAME)
    egold = gb * ((0.65 + 0.45 * np.clip(ez * 0.5 + 0.5, 0, 1)) * ftone)[:, None]
    steel = np.where(emb_o[:, None], sd * 1.1, steel)
    steel = np.where(emb[:, None], egold, steel)
    steel = np.where(emb_hl[:, None], gh, steel)
    steel = steel * (1 - shade) + sd * shade
    # gold border
    gp = np.clip(D / TR, 0, 1)
    gold = gb * ((0.6 + 0.5 * g) * ftone)[:, None]
    gold = gold + (gh - gold) * (0.7 * np.clip(1 - np.abs(gp - 0.7) / 0.2, 0, 1))[:, None]
    gold = gold * (1 - (0.6 * np.clip(1 - gp / 0.25, 0, 1))[:, None]) + gd * (0.6 * np.clip(1 - gp / 0.25, 0, 1))[:, None]
    gold = gold * (1 - shade) + gd * shade
    inside = D > TR
    border = (D > 0) & ~inside
    c = np.where(inside[:, None], steel, c)
    c = np.where(border[:, None], gold, c)
    h = np.where(D > 0, 0.0, h)                                            # (no quilt relief under the plate)
    cast = np.clip(1 + D / 0.008, 0, 1) * (D <= 0)                           # (the plate's shadow on the quilt)
    c = c * (1 - 0.45 * cast)[:, None]
    h = h + 0.35 * np.clip(D / 0.004, 0, 1) + 0.45 * border + 0.5 * ridge * inside
    h = h + inside * (lame - 0.35 * eng) + 0.6 * emb + 0.3 * emb_o * 0
    # rivets along the inside of the border
    gap = 0.045
    dt = ((T / gap) % 1.0 - 0.5) * gap
    dd = D - (TR + 0.013)
    rr = np.hypot(dt, dd)
    rb = np.clip(1 - rr / 0.0055, 0, 1) * inside
    hl = np.clip(1 - np.hypot(dt + 0.0018, dd - 0.0018) / 0.0026, 0, 1) * inside
    rim = np.clip(1 - np.abs(rr - 0.0055) / 0.0015, 0, 1) * inside
    rivet_col = sb * 0.95
    c = c * (1 - (rb > 0)[:, None] * 0.9) + rivet_col * ((rb > 0) * 0.9)[:, None]
    c = c * (1 - rim[:, None]) + sd * rim[:, None]
    c = c * (1 - hl[:, None]) + sh_ * hl[:, None]
    h = h + 0.8 * rb
    # leather straps across the sides, each with a buckle
    lb, lt_, ld, lh = [np.array(v, dtype=np.float32) for v in PAINT["leather"][:4]]
    side_a = np.abs(np.arctan2(X, -(Y - TORSO_REF["cy"])))
    for zc in TORSO_REF["straps"]:
        band = (np.abs(Zp - zc) < 0.016) & (side_a > 1.0) & (side_a < 2.15)
        v = np.clip((Zp - (zc - 0.016)) / 0.032, 0, 1)
        leather = lb * (0.7 + 0.55 * v)[:, None]
        edge = np.clip(1 - np.minimum(v, 1 - v) / 0.12, 0, 1)
        leather = leather * (1 - 0.5 * edge)[:, None] + ld * (0.5 * edge)[:, None]
        c = np.where(band[:, None], leather, c)
        h = h + 0.4 * band
        bx = np.abs(side_a - 1.6) * rx                                     # (the buckle: a square frame)
        bz = np.abs(Zp - zc)
        outer = (bx < 0.014) & (bz < 0.016)
        inner = (bx < 0.008) & (bz < 0.009)
        frame = outer & ~inner
        c = np.where(frame[:, None], sb * (0.8 + 0.4 * v)[:, None], c)
        h = h + 0.7 * frame
    if N is not None:                       # (painted scratches on the steel)
        full = np.zeros(mask.shape, dtype=bool)
        full[idx] = inside
        sdk, slt = _scratches(P, N, full, n=45)
        k_d, k_l = sdk[idx], slt[idx]
        c = c * (1 - 0.3 * k_d)[:, None] + sd * (0.3 * k_d)[:, None]
        c = c * (1 - 0.5 * k_l)[:, None] + sh_ * (0.5 * k_l)[:, None]
        h = h - 0.2 * k_d
    col[idx] = c
    height[idx] = h
def _paint_cowl(P, light, occ, col, height, mask, rim_w=None):
    """The blue cowl painted round the neck (on the skin itself: nothing to float): cloth lit from above,
    folds radiating down from the neck, a crease where the snug collar meets the drape, a rolled hem with a
    lit edge, and its shadow on the plate below. rim_w: where its top edge is (default: the collar height).
    Returns the mask of the cowl's pixels."""
    import numpy as np
    full = np.zeros(mask.shape, dtype=bool)
    if "ncy" not in TORSO_REF or not mask.any():
        return full
    idx = np.nonzero(mask)
    X, Y, Zp = P[..., 0][idx], P[..., 1][idx], P[..., 2][idx]
    R = TORSO_REF
    d = cowl_sd(X, Y, Zp)
    dy = Y - R["ncy"]
    rn = np.hypot(X, dy)
    th = np.arctan2(X, -dy)
    s_ = np.hypot(np.maximum(rn - R["nr"], 0.0), np.maximum(R["neck_z"] - Zp, 0.0))
    base, top, dark, hi = [np.array(v, dtype=np.float32) for v in PAINT["bluecloth"][:4]]
    lt, oc = light[idx], occ[idx]
    g = np.clip((Zp - (R["neck_z"] - 0.1)) / 0.15, 0, 1)
    t = np.clip(0.15 + 0.55 * lt + 0.3 * g, 0, 1)[:, None]
    cc = base * (1 - t) * 0.9 + top * t
    fs = np.clip((s_ - 0.004) / 0.035, 0, 1)                   # (folds: few in the snug collar, deep at the hem)
    fold = np.sin(th * 11 + 1.7 * np.sin(th * 3) + s_ * 22)
    fold2 = np.sin(th * 23 + 2.3 * np.sin(th * 5 + 1.0))
    neckf = np.clip(1 - (R["neck_z"] - Zp) / 0.02, 0, 1) * np.clip(1 - (rn - R["nr"]) / 0.03, 0, 1)
    fo = fold * (0.3 + 0.7 * fs) + 0.45 * fold2 * neckf        # (and small rumples round the neck)
    cc = cc * (1 + 0.26 * fo)[:, None]
    cc = cc * (1 - 0.18 * fs)[:, None]                         # (deeper blue toward the hem)
    crease = np.exp(-((Zp - (R["neck_z"] + 0.004)) / 0.004) ** 2) * (rn < R["nr"] + 0.03)
    lit_c = np.exp(-((Zp - (R["neck_z"] + 0.011)) / 0.004) ** 2) * (rn < R["nr"] + 0.03)
    cc = cc * (1 - 0.45 * crease)[:, None] + dark * (0.45 * crease)[:, None]
    cc = cc + (hi - cc) * (0.25 * lit_c)[:, None]
    rim = (rim_w[idx] if rim_w is not None else
           np.clip(1 - np.abs((R["collar"] - Zp) - 0.004) / 0.004, 0, 1))   # (the collar's rolled top edge)
    cc = cc + (hi - cc) * (0.35 * rim)[:, None]
    hem_l = np.clip(1 - np.abs(d - 0.0045) / 0.003, 0, 1)                   # (the hem: a lit roll, dark under it)
    hem_d = np.clip(1 - np.abs(d - 0.0008) / 0.0012, 0, 1)
    cc = cc + (hi - cc) * (0.4 * hem_l)[:, None]
    cc = cc * (1 - 0.6 * hem_d)[:, None] + dark * (0.6 * hem_d)[:, None]
    sh = np.clip((1 - oc) * 0.6, 0, 0.45)[:, None]
    cc = cc * (1 - sh) + dark * sh
    inside = d > 0
    c = col[idx]
    cast = np.clip(1 + d / 0.012, 0, 1) * (d <= 0)              # (the cowl's shadow on what is under its hem)
    c = c * (1 - 0.45 * cast)[:, None]
    c = np.where(inside[:, None], cc, c)
    col[idx] = c
    height[idx] = np.where(inside, 0.3 + 0.3 * fo + 0.45 * hem_l + 0.3 * rim - 0.3 * hem_d - 0.3 * crease, height[idx])
    full[idx] = inside
    return full


ARM_AXIS = [1.456, 0.07]   # (the upper arm's height and depth in the T-pose: the scale-mail pattern runs round it)   # (a list: rivets are collected here and painted into the texture instead of modelled)


def _rivets(bm, pts, outs, gap, r, lift=0.0, closed=True):
    """Round rivet heads every `gap` metres along a line (on a trim band); painted instead when
    RIVETS_PAINTED is a list."""
    n = len(pts)
    run, nxt = 0.0, gap * 0.5
    for i in range(n if closed else n - 1):
        a, b = pts[i], pts[(i + 1) % n]
        seg = (b - a).length
        while run + seg >= nxt:
            t = (nxt - run) / max(seg, 1e-6)
            p = a.lerp(b, t)
            o = outs[i].lerp(outs[(i + 1) % n], t).normalized()
            if RIVETS_PAINTED is not None:
                RIVETS_PAINTED.append((p.copy(), o.copy(), r))
                nxt += gap
                continue
            geo = bmesh.ops.create_icosphere(bm, subdivisions=1, radius=r)
            for v in geo["verts"]:
                v.co = p + o * (lift + r * 0.35) + Vector((v.co.x, v.co.y, v.co.z * 1.0)) - o * (Vector(v.co).dot(o) * 0.45)
            nxt += gap
        run += seg


def _tube(bm, pts, outs, rw, rh, closed=True, ns=8):
    """A flattened tube along pts (a trim band): rw across the surface, rh out of it (outs: surface normals)."""
    n = len(pts)
    rings = []
    for i in range(n):
        t = (pts[(i + 1) % n if closed else min(i + 1, n - 1)] - pts[(i - 1) % n if closed else max(i - 1, 0)])
        if t.length < 1e-6:
            t = Vector((1, 0, 0))
        t.normalize()
        up = (outs[i] - t * outs[i].dot(t)).normalized()
        side = t.cross(up)
        rings.append([bm.verts.new(pts[i] + side * rw * math.cos(2 * math.pi * k / ns) + up * rh * math.sin(2 * math.pi * k / ns))
                      for k in range(ns)])
    for i in range(n if closed else n - 1):
        a, b = rings[i], rings[(i + 1) % n]
        for k in range(ns):
            bm.faces.new((a[k], a[(k + 1) % ns], b[(k + 1) % ns], b[k]))
    if not closed:
        bm.faces.new(rings[0][::-1])
        bm.faces.new(rings[-1])


def skin(ob, fit, rigid=None):
    """Weights for an armour piece: the body's under each vertex, or fixed ones for a hard piece; then bound
    to the armature."""
    groups = {}
    for v in ob.data.vertices:
        w = dict(rigid) if rigid else fit.weights_at(ob.matrix_world @ v.co)
        top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
        s = sum(x for _, x in top) or 1.0
        for g, x in top:
            if g not in groups:
                groups[g] = ob.vertex_groups.new(name=g)
            groups[g].add([v.index], x / s, "REPLACE")
    ob.parent = fit.arm
    m = ob.modifiers.new("Armature", "ARMATURE")
    m.object = fit.arm
    return ob


def shell(fit, name, keep, offset=0.012, thick=0.007, smooth=12, mat=None, trim=None, trim_w=0.006, trim_h=0.003,
          shape=None, bevel=0.0025, rivets=0.0, rigid=None, pin=0, smooth_w=None, weld=False):
    """An armour plate cut from the body: the faces whose vertices all pass keep(co, main_bone), smoothed
    (no muscles under plate), pushed `offset` off the skin, `thick` thick, a trim band round its edges.
    shape(co) -> Vector: an extra nudge (a keel, a flare).
    pin > 0: the edge stays exactly on the skin where the body continues from it (no slit to see into the
    hollow body), the offset and the nudge rising to full over `pin` rings of faces.
    smooth_w(co, main_bone) -> 0..1: how much a vertex is smoothed (0 keeps fingers' shape).
    weld: join the body's vertices split along its UV seams (a glTF body is cut open there), so the only open
    edge is the piece's real edge (pinning and edge work then follow it, not the seams)."""
    bm = bmesh.new()
    bm.from_mesh(fit.body.data)
    bm.transform(fit.body.matrix_world)
    bm.verts.ensure_lookup_table()
    COVERS.append(keep)                                 # (the body under it is cut away at export)
    for lay in list(bm.verts.layers.deform.values()):   # (drop the body's own weights: their group slots would be
        bm.verts.layers.deform.remove(lay)              # read back under this piece's new groups, wrong bones)
    ok = [keep(v.co, fit.dom[v.index]) for v in bm.verts]
    sw = {v: round(4 * max(0.0, min(1.0, smooth_w(v.co, fit.dom[v.index])))) / 4 if smooth_w else 1.0
          for v in bm.verts}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(ok[v.index] for v in f.verts)], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    if weld:
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    ramp = {}
    if pin:                                             # (rings of faces from the edge: 0 on it)
        front = [v for v in bm.verts if v.is_boundary]
        ring = {v: 0 for v in front}
        for d in range(1, pin):
            nxt = []
            for v in front:
                for e in v.link_edges:
                    o = e.other_vert(v)
                    if o not in ring:
                        ring[o] = d
                        nxt.append(o)
            front = nxt
        ramp = {v: (lambda t: t * t * (3 - 2 * t))(d / pin) for v, d in ring.items()}

    def push():
        for v in bm.verts:
            off = offset * ramp.get(v, 1.0)
            if off <= 0.0:
                continue
            hit, n, _, _ = fit.bvh.find_nearest(v.co)
            if hit is not None and (v.co - hit).dot(n) < off:
                v.co += n * (off - (v.co - hit).dot(n))

    levels = sorted(set(sw.get(v, 1.0) for v in bm.verts) - {0.0})
    for _ in range(smooth):
        inner = [v for v in bm.verts if not v.is_boundary]
        for q in levels:
            bmesh.ops.smooth_vert(bm, verts=[v for v in inner if sw.get(v, 1.0) == q], factor=0.6 * q,
                                  use_axis_x=True, use_axis_y=True, use_axis_z=True)
        if not pin:
            bmesh.ops.smooth_vert(bm, verts=[v for v in bm.verts if v.is_boundary], factor=0.3,
                                  use_axis_x=True, use_axis_y=True, use_axis_z=True)
        push()
    if shape is not None:
        for v in bm.verts:
            v.co += shape(v.co) * ramp.get(v, 1.0)
    push()
    bm.normal_update()
    tb = None
    if trim is not None:
        tb = bmesh.new()
        for loop in _loops(bm):
            pts = [v.co + v.normal * thick * 0.6 for v in loop]
            # (light smoothing of the rim line)
            pts = [(pts[i - 1] + pts[i] * 2 + pts[(i + 1) % len(pts)]) / 4 for i in range(len(pts))]
            closed = (loop[0].co - loop[-1].co).length < 0.05
            _tube(tb, pts, [v.normal for v in loop], trim_w, trim_h + thick * 0.5, closed=closed)
            if rivets:
                _rivets(tb, pts, [v.normal for v in loop], rivets, 0.0042, lift=trim_h + thick * 0.5, closed=closed)
    ob = _new_object(name, bm, mat)
    if thick > 0:             # (thick 0: a single surface, e.g. one closed over the body like a boot)
        m = ob.modifiers.new("solid", "SOLIDIFY")
        m.thickness = thick
        m.offset = 1.0
        m.use_rim = True
        m.thickness_clamp = 1.0   # (no even offset: it throws pinched vertices a metre out)
    if bevel:
        b = ob.modifiers.new("bevel", "BEVEL")
        b.width = bevel
        b.segments = 2
        b.limit_method = "ANGLE"
    if ob.modifiers:
        _apply_mods(ob)
    out = [skin(ob, fit, rigid)]
    if tb is not None:
        t = _new_object(name + "_trim", tb, trim)
        out.append(skin(t, fit, rigid))
    return out


def dome(fit, name, c, axis, rx, ry, rz, cut=0.15, mat=None, trim=None, rigid=None, thick=0.008, seg=28, rings=14,
         offset=0.012):
    """A hard dome (a pauldron's cap, a knee cop): the part of an ellipsoid above `cut` (along axis),
    oriented by axis, kept off the skin, with a trim band on its rim; rigid weights."""
    axis = Vector(axis).normalized()
    q = Vector((0, 0, 1)).rotation_difference(axis)
    bm = bmesh.new()
    rows = []
    for j in range(rings + 1):
        th = (j / rings) * (math.pi / 2 + math.asin(cut))       # (from the top down past the equator by `cut`)
        row = []
        for i in range(seg):
            ph = 2 * math.pi * i / seg
            p = Vector((rx * math.sin(th) * math.cos(ph), ry * math.sin(th) * math.sin(ph), rz * math.cos(th)))
            row.append(bm.verts.new(c + q @ p))
            if j == 0:
                break
        rows.append(row)
    for j in range(1, rings + 1):
        for i in range(seg):
            a, b = rows[j][i], rows[j][(i + 1) % seg]
            if j == 1:
                bm.faces.new((rows[0][0], a, b))
            else:
                bm.faces.new((rows[j - 1][i], rows[j - 1][(i + 1) % seg], b, a))
    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    fit.push_out(bm.verts, offset)
    bm.normal_update()
    tb = None
    if trim is not None:
        tb = bmesh.new()
        loop = rows[-1]
        _tube(tb, [v.co + v.normal * thick * 0.6 for v in loop], [v.normal for v in loop], 0.007, 0.0045, closed=True)
    ob = _new_object(name, bm, mat)
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = thick
    m.offset = 1.0
    m.use_rim = True
    _apply_mods(ob)
    out = [skin(ob, fit, rigid)]
    if tb is not None:
        out.append(skin(_new_object(name + "_trim", tb, trim), fit, rigid))
    return out


def ring_band(fit, name, z0, z1, offset, thick, mat, n=48, flare=0.0, trim=None, bones=None, c=(0.0, 0.01),
              inside=False, rivets=0.0, rmax=1.0, flat=False, smooth=4):
    """A band round the body between heights z0 and z1 (a belt, a skirt lame): its cross-sections found by
    casting rays out from the body's axis, `offset` off the skin, flaring out `flare` toward the bottom."""
    rows = []
    bm = bmesh.new()
    zs = [z1, (z0 + z1) / 2, z0]
    for k, z in enumerate(zs):
        row = []
        for i in range(n):
            a = 2 * math.pi * i / n
            d = Vector((math.sin(a), -math.cos(a), 0))
            o = Vector((c[0], c[1], z))
            hit = None
            if inside:      # (from the axis out: the first skin it meets, not a shoulder further out)
                hit = fit.bvh.ray_cast(o, d, 0.4)[0]
            else:
                for r in (0.6, 0.4):
                    h, nn, _, _ = fit.bvh.ray_cast(o + d * r, -d, r)
                    if h is not None:
                        hit = h
                        break
            if hit is None:
                hit = o + d * 0.15
            r = min((hit - o).length, rmax) + offset + flare * (k / 2)
            row.append(bm.verts.new(o + d * r))
        rows.append(row)
    for k in range(2):
        for i in range(n):
            bm.faces.new((rows[k][i], rows[k][(i + 1) % n], rows[k + 1][(i + 1) % n], rows[k + 1][i]))
    bm.normal_update()
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    # (smooth the band round: the hips' shape stays, the muscles' doesn't)
    for _ in range(smooth):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=0.5, use_axis_x=True, use_axis_y=True)
        fit.push_out(bm.verts, offset)
    bm.normal_update()
    tb = None
    if trim is not None:
        tb = bmesh.new()
        for row in (rows[0], rows[-1]):
            pts = [v.co + v.normal * thick * 0.6 for v in row]
            _tube(tb, pts, [v.normal for v in row], 0.01 if flat else 0.005, 0.006 if flat else 0.003, closed=True,
                  ns=4 if flat else 8)
            if rivets:
                _rivets(tb, pts, [v.normal for v in row], rivets, 0.0045, lift=0.003, closed=True)
    ob = _new_object(name, bm, mat)
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = thick
    m.offset = 1.0
    m.use_rim = True
    _apply_mods(ob)
    if flat:
        _soft_facets(ob)
    out = [skin(ob, fit, bones)]
    if tb is not None:
        t = _new_object(name + "_trim", tb, trim)
        if flat:
            for p in t.data.polygons:
                p.use_smooth = False
        out.append(skin(t, fit, bones))
    return out


CURVE_RES = 2.2   # (plates' grid density over the old blocky one: >1 follows the body's curves)


def _soft_facets(ob, angle=55):
    """Facets that read soft: smooth shading across gentle folds, a hard edge only at real corners."""
    for p in ob.data.polygons:
        p.use_smooth = True
    ob.data.set_sharp_from_angle(angle=math.radians(angle))


def _grid_piece(fit, name, rows, mat, trim, rigid, thick=0.008, rivet_rows=(), closed_u=False, trim_w=0.0065,
                trim_h=0.004, flat=False, bevel=0.002, bevel_seg=2, rivet_r=0.0048, rivet_gap=0.035, rivet_at=0.45):
    """A plate from a grid of points (rows of columns), thickened, a trim band round its outline, rivets
    along the chosen rows."""
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    nr, nc = len(vs), len(vs[0])
    for j in range(nr - 1):
        for i in range(nc if closed_u else nc - 1):
            i2 = (i + 1) % nc
            bm.faces.new((vs[j][i], vs[j][i2], vs[j + 1][i2], vs[j + 1][i]))
    bm.normal_update()
    # (normals out, away from the body)
    c = sum((v.co for v in bm.verts), Vector()) / len(bm.verts)
    hit = fit.bvh.find_nearest(c)
    if hit[0] is not None and sum((f.normal.dot(f.calc_center_median() - hit[0]) for f in bm.faces)) < 0:
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.normal_update()
    tb = bmesh.new()
    for loop in (_loops(bm) if trim is not None else []):
        pts = [v.co + v.normal * thick * 0.6 for v in loop]
        _tube(tb, pts, [v.normal for v in loop], trim_w, trim_h + thick * 0.5, closed=True, ns=4 if flat else 8)
    for j in (rivet_rows if trim is not None else ()):
        row = vs[j]
        inward = 1 if j == 0 else -1
        pts = [(row[i].co.lerp(vs[j + inward][i].co, rivet_at)) + row[i].normal * thick for i in range(nc)]
        _rivets(tb, pts, [v.normal for v in row], rivet_gap, rivet_r, lift=0.002, closed=closed_u)
    ob = _new_object(name, bm, mat)
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = thick
    m.offset = 1.0
    m.use_rim = True
    if bevel:
        b = ob.modifiers.new("bevel", "BEVEL")
        b.width = bevel
        b.segments = bevel_seg
        b.limit_method = "ANGLE"
        b.angle_limit = math.radians(20)
    _apply_mods(ob)
    if flat:
        _soft_facets(ob)
    out = [skin(ob, fit, rigid)]
    if trim is not None:
        t = _new_object(name + "_trim", tb, trim)
        if flat:
            for p in t.data.polygons:
                p.use_smooth = False
        out.append(skin(t, fit, rigid))
    return out


def _spike(bm, base, d, r, length, n=8):
    """A cone (a spike), slightly curved up."""
    d = d.normalized()
    a = d.orthogonal().normalized()
    b = d.cross(a)
    ring = [bm.verts.new(base + (a * math.cos(2 * math.pi * k / n) + b * math.sin(2 * math.pi * k / n)) * r) for k in range(n)]
    mid = [bm.verts.new(base + d * length * 0.5 + Vector((0, 0, length * 0.06)) + (a * math.cos(2 * math.pi * k / n) +
                                                                                    b * math.sin(2 * math.pi * k / n)) * r * 0.55) for k in range(n)]
    tip = bm.verts.new(base + d * length + Vector((0, 0, length * 0.18)))
    for k in range(n):
        k2 = (k + 1) % n
        bm.faces.new((ring[k], ring[k2], mid[k2], mid[k]))
        bm.faces.new((mid[k], mid[k2], tip))
    bm.faces.new(ring[::-1])


def pauldron(fit, s, steel, gold, size=1.0, spikes=2):
    """A heavy layered pauldron (own design, genre-typical): a crested cap with a pointed rim over the
    shoulder, three chevron-edged lames wrapping the upper arm below it, each tucked under the one above,
    gold-trimmed and riveted, spikes along the crest."""
    sx = 1 if s == "l" else -1
    H = fit.bone("upperarm_" + s)
    u = (fit.bone("upperarm_" + s, tail=True) - H).normalized()     # down the arm
    w = Vector((0, 0, 1))
    v = u.cross(w).normalized()                                      # front/back
    rig_cap = {"upperarm_" + s: 0.55, "clavicle_" + s: 0.45}
    rig_arm = {"upperarm_" + s: 0.85, "clavicle_" + s: 0.15}
    out = []

    def skin_r(o, d):
        """Distance from o to the skin along d (from outside)."""
        h = fit.bvh.ray_cast(o + d * 0.4, -d, 0.4)[0]
        return (h - o).length if h is not None else 0.06

    # lames down the arm (from the elbow end up, so each upper one overlaps the lower)
    th_max = math.radians(105)
    for k in range(3):
        s0 = (0.05 + 0.045 * k) * size
        s1 = s0 + 0.06 * size
        off = (0.03 + 0.008 * (2 - k)) * size
        rows = []
        nu, nv = 21, 6
        for j in range(nv):
            fj = j / (nv - 1)
            row = []
            for i in range(nu):
                th = -th_max + 2 * th_max * i / (nu - 1)
                # (the lower edge comes to a point at the top: a chevron)
                ss = s0 + (s1 + 0.025 * size * (1 - abs(th) / th_max) - s0) * fj
                o = H + u * ss
                d = (w * math.cos(th) + v * math.sin(th)).normalized()
                r = skin_r(o, d) + off + 0.006 * math.sin(math.pi * fj)          # (a slight bulge across)
                row.append(o + d * r)
            rows.append(row)
        out += _grid_piece(fit, "PauldronLame%d_%s" % (k, s), rows, steel, gold, rig_arm, thick=0.007, rivet_rows=(0,))
    # the cap: over the shoulder, crested, its rim pointed front and back, cut high on the neck side
    a = (w + u * 0.45).normalized()
    e1 = (u - a * u.dot(a)).normalized()
    e2 = a.cross(e1)
    c = H + u * 0.035 * size + w * 0.02
    rx, ry, rz = 0.17 * size, 0.165 * size, 0.13 * size
    rows = []
    nphi, nth = 40, 12
    rim = []
    for j in range(1, nth + 1):
        row = []
        for i in range(nphi):
            ph = 2 * math.pi * i / nphi
            tmax = 1.62 + 0.35 * abs(math.sin(ph)) ** 6 - 0.42 * max(0.0, -math.cos(ph)) ** 1.5   # (points front/back)
            th = tmax * j / nth
            crest = 1.0 + 0.11 * math.exp(-(math.sin(ph) / 0.18) ** 2) * math.sin(min(th, 1.4))      # (a crest along the top)
            p = c + (a * math.cos(th) * rz + (e1 * math.cos(ph) * rx + e2 * math.sin(ph) * ry) * math.sin(th)) * crest
            row.append(p)
        rows.append(row)
    # (keep it off the skin and off the top lame)
    bm_rows = rows
    tmp = bmesh.new()
    flat = [tmp.verts.new(p) for row in bm_rows for p in row]
    fit.push_out(flat, 0.035 * size)
    rows = [[flat[j * nphi + i].co.copy() for i in range(nphi)] for j in range(nth)]
    top = c + a * rz * 1.11
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    tv = bm.verts.new(top)
    for i in range(nphi):
        bm.faces.new((tv, vs[0][i], vs[0][(i + 1) % nphi]))
    for j in range(nth - 1):
        for i in range(nphi):
            i2 = (i + 1) % nphi
            bm.faces.new((vs[j][i], vs[j + 1][i], vs[j + 1][i2], vs[j][i2]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.normal_update()
    tb = bmesh.new()
    loop = vs[-1]
    pts = [x.co + x.normal * 0.005 for x in loop]
    _tube(tb, pts, [x.normal for x in loop], 0.008, 0.006, closed=True)
    _rivets(tb, [x.co.lerp(vs[-3][i].co, 0.5) + x.normal * 0.01 for i, x in enumerate(loop)], [x.normal for x in loop],
            0.04, 0.0055, closed=True)
    # (a gold band along the crest)
    crest_pts = [vs[j][0].co for j in range(nth - 1, -1, -1)] + [top] + [vs[j][nphi // 2].co for j in range(nth)]
    crest_n = [(p - c).normalized() for p in crest_pts]
    _tube(tb, [p + n * 0.006 for p, n in zip(crest_pts, crest_n)], crest_n, 0.006, 0.005, closed=False)
    for k in range(spikes):                                           # spikes up the crest, the outer one biggest
        j = int(nth * (0.25 + 0.3 * k))
        base = vs[j][0].co if k % 2 == 0 else vs[max(j - 2, 0)][0].co
        d = (base - c).normalized()
        _spike(tb, base - d * 0.004, (d + w * 0.6).normalized(), 0.02 * size * (1.2 - 0.2 * k), 0.09 * size * (1.2 - 0.25 * k))
    ob = _new_object("Pauldron_" + s, bm, steel)
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = 0.01
    m.offset = 1.0
    m.use_rim = True
    _apply_mods(ob)
    out.append(skin(ob, fit, rig_cap))
    out.append(skin(_new_object("Pauldron_%s_trim" % s, tb, gold), fit, rig_cap))
    return out


def wrap(fit, name, a, b, ref, s0, s1, half, off, mat, trim, rigid, point=0.0, flare=None, nu=24, nv=7,
         rivet_rows=(0,), thick=0.007, bulge=0.004, smooth_r=0, taper=None, cap=False, sole=None, flat=False,
         bevel=0.002, point0=0.0, ridge=0.0, flare0=0.0, rmax=0.3, rivet_r=0.0048, rivet_gap=0.035, rivet_at=0.45,
         trim_w=None, trim_h=None, radius=None):
    """A plate wrapped round a limb: along the axis a->b from s0 to s1 (metres), round it +-half radians
    from the direction ref (pi: all the way round), `off` off the skin (found by rays from the axis out),
    its lower edge drawn to a point by `point`, flare(f) adding radius along it (a cuff)."""
    u = (b - a).normalized()
    ref = (ref - u * ref.dot(u)).normalized()
    side = u.cross(ref)
    closed = half >= math.pi - 1e-3
    if flat:
        thick = max(thick, 0.014)        # (chunky painted-game plate)
        nu, nv = int(nu * CURVE_RES), max(nv, int(nv * CURVE_RES))    # (enough of a grid to follow the body's curves)
    cols = nu if closed else nu + 1
    O, D, R = [], [], []
    for j in range(nv):
        f = j / (nv - 1)
        oo, dd, rr = [], [], []
        for i in range(cols):
            th = (-math.pi + 2 * math.pi * i / nu) if closed else (-half + 2 * half * i / nu)
            pk = max(0.0, 1 - abs(th) / max(half, 1e-3))
            a0 = s0 - point0 * pk
            ss = a0 + (s1 + point * pk - a0) * f
            o = a + u * ss
            d = ref * math.cos(th) + side * math.sin(th)
            oo.append(o)
            dd.append(d)
            if radius is not None:      # (an independent piece: its own shape, not the body's)
                rr.append(radius(f, th) if callable(radius) else radius)
                continue
            h = fit.bvh.ray_cast(o, d, 0.3)[0]
            rr.append(min((h - o).length, rmax) if h is not None else min(0.05, rmax))
        O.append(oo)
        D.append(dd)
        R.append(rr)
    R0 = R
    for _ in range(smooth_r):        # (smooth the skin's radii: a boot, not toes; never inside the skin)
        R = [[(R[j][i] * 2 + R[j][(i - 1) % cols] + R[j][(i + 1) % cols] + R[max(j - 1, 0)][i] + R[min(j + 1, nv - 1)][i]) / 6
              for i in range(cols)] for j in range(nv)]
    R = [[max(R[j][i], R0[j][i]) for i in range(cols)] for j in range(nv)]
    rows = []
    for j in range(nv):
        f = j / (nv - 1)
        row = []
        for i in range(cols):
            th = (-math.pi + 2 * math.pi * i / nu) if closed else (-half + 2 * half * i / nu)
            r = R[j][i] + off + bulge * math.sin(math.pi * f) + ridge * max(0.0, 1 - abs(th) / 0.45)
            r += flare0 * max(0.0, 1 - f * 3) ** 2
            if flare:
                r += flare(f)
            if taper:
                r *= taper(f)
            p = O[j][i] + D[j][i] * r
            if sole is not None and p.z < sole + 0.012:     # (a flat sole)
                p.z = sole
            row.append(p)
        rows.append(row)
    if cap:          # (close the far end: a toe cap)
        c = sum(rows[-1], Vector()) / cols
        rows.append([c + (p - c) * 0.35 + u * 0.012 for p in rows[-1]])
        rows.append([c + u * 0.018 for _ in rows[-1]])
    return _grid_piece(fit, name, rows, mat, trim, rigid, thick=thick, rivet_rows=rivet_rows, closed_u=closed, flat=flat,
                       bevel=bevel, bevel_seg=1 if flat else 2,
                       trim_w=trim_w or (0.011 if flat else 0.0065), trim_h=trim_h or (0.007 if flat else 0.004),
                       rivet_r=rivet_r, rivet_gap=rivet_gap, rivet_at=rivet_at)


def hull_piece(fit, name, keep, offset, mat, rigid=None, sole=None, smooth=6, facet=0.0):
    """A closed, rounded shell round a part of the body (a sabaton): the convex hull of its vertices (so it
    holds every toe), subdivided and rounded, kept `offset` off the skin, its sole flattened."""
    bm = bmesh.new()
    for v in fit.bm.verts:
        if keep(v.co, fit.dom[v.index]):
            bm.verts.new(v.co.copy())
    res = bmesh.ops.convex_hull(bm, input=bm.verts[:])
    bmesh.ops.delete(bm, geom=list({g for g in res["geom_interior"] + res["geom_unused"] if isinstance(g, bmesh.types.BMVert)}),
                     context="VERTS")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=2, use_grid_fill=True)
    for _ in range(smooth):
        bmesh.ops.smooth_vert(bm, verts=bm.verts, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        fit.push_out(bm.verts, offset)
        if sole is not None:
            for v in bm.verts:
                if v.co.z < sole + 0.01:
                    v.co.z = sole
    if facet:          # (big flat facets: merge the near-coplanar ones)
        bmesh.ops.dissolve_limit(bm, angle_limit=math.radians(facet), verts=bm.verts[:], edges=bm.edges[:])
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        fit.push_out(bm.verts, offset * 0.7)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = _new_object(name, bm, mat)
    if facet:
        _soft_facets(ob, 35)
    return skin(ob, fit, rigid)


def limbs(fit, s, steel, gold, leather):
    """Arms and legs of the plate set: vambraces with a flared cuff and an elbow cop, gauntlets over the
    hand and fingers, full trousers, cuisses on the front of the thighs, pointed knee cops, greaves into
    flat-soled sabatons (no toes)."""
    out = []
    Z = Vector((0, 0, 1))
    F = Vector((0, -1, 0))
    el, wr = fit.bone("lowerarm_" + s), fit.bone("hand_" + s)
    L = (wr - el).length
    out += wrap(fit, "Vambrace_" + s, el, wr, Z, 0.045, L - 0.004, math.pi, 0.013, steel, gold, {"lowerarm_" + s: 1.0},
                flare=lambda f: 0.022 * max(0.0, (f - 0.6) / 0.4) ** 2, rivet_rows=(0,), nv=8)
    out += wrap(fit, "Couter_" + s, el - (wr - el).normalized() * 0.03, wr, Vector((0, 1, 0)), 0.0, 0.07,
                math.radians(80), 0.022, steel, gold, {"lowerarm_" + s: 0.6, "upperarm_" + s: 0.4}, point=0.03, nv=5,
                rivet_rows=())
    fingers = ("hand_", "index_", "middle_", "ring_", "pinky_", "thumb_")
    out += shell(fit, "Gauntlet_" + s, lambda co, b, s=s: b.endswith("_" + s) and b.startswith(fingers) and
                 abs(co.x) > abs(wr.x) - 0.012, offset=0.005, thick=0.004, smooth=2, mat=steel, trim=gold,
                 trim_w=0.005, trim_h=0.003, bevel=0)
    th, kn, an = fit.bone("thigh_" + s), fit.bone("calf_" + s), fit.bone("foot_" + s)
    out += shell(fit, "Trouser_" + s, lambda co, b, s=s: (b in ("thigh_" + s, "calf_" + s) and co.z > 0.2) or
                 (b == "pelvis" and co.z < 1.06 and co.x * (1 if s == "l" else -1) >= 0.0),
                 offset=0.006, thick=0.004, smooth=3, mat=leather, bevel=0)
    TL = (kn - th).length
    out += wrap(fit, "Cuisse_" + s, th, kn, F, 0.13, TL - 0.05, math.radians(80), 0.02, steel, gold,
                {"thigh_" + s: 1.0}, point=0.03, rivet_rows=(0,), nv=8)
    out += wrap(fit, "Poleyn_" + s, kn - (an - kn).normalized() * 0.06, an, F, 0.0, 0.11, math.radians(75), 0.03, steel,
                gold, {"calf_" + s: 0.55, "thigh_" + s: 0.45}, point=0.035, nv=6, bulge=0.012, rivet_rows=())
    CL = (an - kn).length
    out += wrap(fit, "Greave_" + s, kn, an, F, 0.1, CL + 0.015, math.pi, 0.015, steel, gold, {"calf_" + s: 1.0},
                flare=lambda f: 0.012 * f ** 2, nv=9, smooth_r=2, rivet_rows=(0,))
    out.append(hull_piece(fit, "Sabaton_" + s, lambda co, b, s=s: b in ("foot_" + s, "ball_" + s, "ball_leaf_" + s) or
                          (b == "calf_" + s and co.z < 0.1), 0.011, steel, {"foot_" + s: 0.75, "ball_" + s: 0.25},
                          sole=-0.01))
    return out


# ------------------------------------------------------------------ materials

def material(name, rgb, metallic=0.0, rough=0.6, ao=0.6, edge=0.0):
    """A painted-game material: a colour, darkened in the crevices (AO), a little lighter on top."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    col = nt.nodes.new("ShaderNodeRGB")
    col.outputs[0].default_value = (*rgb, 1)
    aon = nt.nodes.new("ShaderNodeAmbientOcclusion")
    aon.inputs["Distance"].default_value = 0.05
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (1 - ao, 1 - ao * 1.05, 1 - ao * 1.1, 1)
    ramp.color_ramp.elements[0].position = 0.2
    nt.links.new(aon.outputs["AO"], ramp.inputs["Fac"])
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    nt.links.new(col.outputs[0], mix.inputs[6])
    nt.links.new(ramp.outputs["Color"], mix.inputs[7])
    nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    return m


def tint_hair(objs, rgb):
    """The packs' hair textures are grey, made to be tinted: multiply in a colour."""
    for o in objs:
        for s in o.material_slots:
            nt = s.material.node_tree
            bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf is None or not bsdf.inputs["Base Color"].links:
                continue
            src = bsdf.inputs["Base Color"].links[0].from_socket
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs[7].default_value = (*rgb, 1)
            nt.links.new(src, mix.inputs[6])
            nt.links.new(mix.outputs[2], bsdf.inputs["Base Color"])


# ------------------------------------------------------------------ the plate set

def plate_set(fit):
    """A WoW-genre warrior plate set (own design): a smooth cuirass with a keel and gold-trimmed rims, a
    leather belt with a buckle, two flared skirt lames, huge layered pauldrons, vambraces, greaves with
    sabatons, knee cops, leather trousers and a red tabard."""
    steel = material("steel", (0.36, 0.39, 0.45), metallic=0.8, rough=0.35, ao=0.65)
    gold = material("gold", (0.85, 0.55, 0.16), metallic=0.95, rough=0.3, ao=0.5)
    leather = material("leather", (0.14, 0.07, 0.03), rough=0.7, ao=0.5)
    cloth = material("cloth", (0.33, 0.03, 0.025), rough=0.9, ao=0.5)
    out = []
    neck = fit.bone("neck_01")

    TORSO = ("pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r")

    def torso(z0, z1):
        """Torso skin between two heights: everything but the neck and the arm (the deltoid out past the
        armpit), so the sides are covered too."""
        def keep(co, b):
            if b not in TORSO or not (z0 <= co.z <= z1):
                return False
            if b.startswith("upperarm") and abs(co.x) > 0.165:
                return False
            if abs(co.x) > 0.195:                                   # (the shoulder joint: the pauldron's)
                return False
            if co.z > 1.46 and math.hypot(co.x, co.y - neck.y * 0.4) < 0.072:   # (the neck opening, under the gorget)
                return False
            return True
        return keep

    def chest_shape(co):
        """A keel down the front and a broad, heroic chest (no muscles: plate)."""
        front = max(0.0, -co.y) / 0.12
        keel = -0.012 * math.exp(-(co.x / 0.025) ** 2) * front
        pecs = -0.01 * sum(math.exp(-((co.x - sx * 0.075) ** 2 + (co.z - 1.38) ** 2) / 0.055 ** 2) for sx in (-1, 1)) * front
        return Vector((0, keel + pecs, 0))

    # the breastplate down to the ribs; three lames from there to the belt, each tucked under the one above
    out += shell(fit, "Cuirass", torso(1.25, 1.6), offset=0.026, thick=0.009, smooth=16, mat=steel, trim=gold,
                 shape=chest_shape, rivets=0.045)
    for k, (z0, z1) in enumerate(((1.2, 1.3), (1.15, 1.225), (1.1, 1.175))):   # (overlapping, each under the one above)
        out += ring_band(fit, "Fauld%d" % k, z0, z1, 0.022 - 0.003 * k, 0.007, steel, trim=gold, rivets=0.05,
                         flare=0.004)
    # the gorget: a collar standing round the neck, flaring out onto the breastplate
    out += ring_band(fit, "Gorget", 1.47, 1.575, 0.018, 0.008, steel, flare=0.045, trim=gold, c=(0.0, neck.y * 0.6),
                     inside=True, bones={"spine_03": 0.7, "neck_01": 0.3}, rivets=0.04, rmax=0.085)
    # an emblem on the chest: a gold shield plaque with a raised rim
    em = bmesh.new()
    prof = [(0, 0.05), (0.035, 0.042), (0.04, 0.0), (0.028, -0.032), (0, -0.05), (-0.028, -0.032), (-0.04, 0.0),
            (-0.035, 0.042)]
    front_y = fit.bvh.ray_cast(Vector((0, -0.6, 1.39)), Vector((0, 1, 0)), 1.0)[0].y - 0.032
    vs = [em.verts.new(Vector((x, front_y, 1.39 + z))) for x, z in prof]
    f = em.faces.new(vs)
    ex = bmesh.ops.extrude_face_region(em, geom=[f])
    for v in [g for g in ex["geom"] if isinstance(g, bmesh.types.BMVert)]:
        v.co.y -= 0.006
    bmesh.ops.recalc_face_normals(em, faces=em.faces)
    inner = [em.verts.new(Vector((x * 0.6, front_y - 0.009, 1.39 + z * 0.6))) for x, z in prof]   # (a raised boss)
    em.faces.new(inner[::-1])
    out.append(skin(_new_object("Emblem", em, gold), fit, {"spine_03": 1.0}))
    out += ring_band(fit, "Belt", 1.045, 1.11, 0.032, 0.01, leather, bones={"pelvis": 0.5, "spine_01": 0.5}, rivets=0.05)
    # buckle
    bk = bmesh.new()
    bmesh.ops.create_cube(bk, size=1.0)
    for v in bk.verts:
        v.co = Vector((v.co.x * 0.075, v.co.y * 0.014, v.co.z * 0.065))
    hit, _, _, _ = fit.bvh.ray_cast(Vector((0, -0.5, 1.075)), Vector((0, 1, 0)), 1.0)
    for v in bk.verts:
        v.co += Vector((0, (hit.y if hit else -0.12) - 0.045, 1.075))
    out.append(skin(_new_object("Buckle", bk, gold), fit, {"pelvis": 0.5, "spine_01": 0.5}))
    out += ring_band(fit, "Lame1", 0.985, 1.05, 0.045, 0.007, steel, flare=0.012, trim=gold)
    out += ring_band(fit, "Lame2", 0.925, 0.99, 0.06, 0.007, steel, flare=0.018, trim=gold)
    for sx, s in ((1, "l"), (-1, "r")):
        out += pauldron(fit, s, steel, gold, size=1.15)
        out += limbs(fit, s, steel, gold, leather)
    # tabard: a cloth panel down the front and the back from the belt to the knees
    for side, yy in (("Front", -1), ("Back", 1)):
        tb = bmesh.new()
        rows = []
        for j in range(9):
            t = j / 8
            z = 1.05 - t * 0.5
            row = []
            for i in range(5):
                x = (i / 4 - 0.5) * (0.2 - 0.04 * t)
                o = Vector((x, 0.0, z))
                h, _, _, _ = fit.bvh.ray_cast(o + Vector((0, yy * 0.5, 0)), Vector((0, -yy, 0)), 0.6)
                y = (h.y if h is not None else yy * 0.12) + yy * (0.055 + 0.03 * t)
                if j > 0:
                    y = yy * max(abs(y), abs(rows[-1][i].co.y) + 0.004)     # (hangs: never back toward the legs)
                row.append(tb.verts.new(Vector((x, y, z))))
            rows.append(row)
        for j in range(8):
            for i in range(4):
                tb.faces.new((rows[j][i], rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]))
        bmesh.ops.recalc_face_normals(tb, faces=tb.faces)
        ob = _new_object("Tabard" + side, tb, cloth)
        m = ob.modifiers.new("solid", "SOLIDIFY")
        m.thickness = 0.004
        _apply_mods(ob)
        out.append(skin(ob, fit, {"pelvis": 1.0}))
    return out


def faceted_legs(fit, trim=False):
    """Style test (faceted, hand-painted plate): legs only. Dark cloth trousers; on each leg a cuisse, a
    pointed knee cop, a greave with a crease down the shin and a flared, pointed top, a faceted sabaton
    with a lame over the instep. Few, big flat facets with chamfered edges; no trim (the paint does it)."""
    silver = material("silver", (0.7, 0.72, 0.76), rough=0.6)
    dark = material("darkcloth", (0.1, 0.085, 0.085), rough=0.9)
    gold = material("gold", (0.85, 0.55, 0.16), rough=0.4) if trim else None
    blue = material("bluecloth", (0.1, 0.22, 0.3), rough=0.9) if trim else None
    if trim:
        dark = material("quilt", (0.12, 0.1, 0.12), rough=0.9)      # (padded, quilted trousers: painted)
    out = []
    F = Vector((0, -1, 0))
    Z = Vector((0, 0, 1))
    for s in ("l", "r"):
        th, kn, an = fit.bone("thigh_" + s), fit.bone("calf_" + s), fit.bone("foot_" + s)
        sp1 = fit.bone("spine_01").z
        out += shell(fit, "Trouser_" + s, lambda co, b, s=s, an=an, sp1=sp1: (b in ("thigh_" + s, "calf_" + s) and
                     co.z > an.z + 0.07) or (b == "pelvis" and co.z < sp1 - 0.01 and co.x * (1 if s == "l" else -1) >= 0.0),
                     offset=0.005, thick=0.004, smooth=3, mat=dark, bevel=0)
        TL, CL = (kn - th).length, (an - kn).length
        if not trim:     # (the leg test: plated thighs and knees)
            out += wrap(fit, "Cuisse_" + s, th, kn, F, 0.12, TL - 0.04, math.radians(95), 0.014, silver, gold,
                        {"thigh_" + s: 1.0}, point=0.04, nu=8, nv=4, flat=True, bevel=0.005, bulge=0.008, ridge=0.008)
            out += wrap(fit, "Poleyn_" + s, kn - (an - kn).normalized() * 0.07, an, F, 0.0, 0.14, math.radians(85), 0.026,
                        silver, gold, {"calf_" + s: 0.55, "thigh_" + s: 0.45}, point=0.05, point0=0.035, nu=6, nv=4,
                        flat=True, bevel=0.005, bulge=0.016, ridge=0.01)
            out += wrap(fit, "Greave_" + s, kn, an, F, 0.09, CL + 0.01, math.pi, 0.014, silver, gold, {"calf_" + s: 1.0},
                        point0=0.045, flare0=0.016, flare=lambda f: 0.015 * f ** 2, nu=10, nv=5, flat=True, bevel=0.005,
                        smooth_r=2, ridge=0.014, bulge=0.008)
        else:            # (the knight: thin quilted legs, side plates at the hips, big boots)
            sx = 1 if s == "l" else -1
            out += wrap(fit, "HipPlate_" + s, th, kn, Vector((sx, -0.2, 0)), -0.1, 0.16, math.radians(60), 0.02,
                        silver, gold, {"pelvis": 0.55, "thigh_" + s: 0.45}, point=0.05, nu=6, nv=5, flat=True,
                        bevel=0.005, bulge=0.01, ridge=0.01, flare=lambda f: 0.006 * f)
            go = 0.026                                     # (the boot shaft: from over the knee down to the ankle)
            out += wrap(fit, "Greave_" + s, kn, an, F, -0.035, CL + 0.012, math.pi, go, silver, gold, {"calf_" + s: 1.0},
                        point0=0.075, flare0=0.03, flare=lambda f: 0.012 * f ** 2, nu=10, nv=6, flat=True, bevel=0.005,
                        smooth_r=2, ridge=0.012, bulge=0.006, thick=0.016, trim_w=0.013, trim_h=0.008)
            out += wrap(fit, "GreavePanel_" + s, kn, an, F, 0.06, CL - 0.03, math.radians(26), go + 0.02, blue, gold,
                        {"calf_" + s: 1.0}, point=0.025, point0=0.02, nu=4, nv=4, flat=True, bevel=0.003, smooth_r=2,
                        bulge=0.006, thick=0.006, trim_w=0.009, trim_h=0.006, rivet_rows=())
            for k, f0 in enumerate((0.3, 0.72)):         # gold bands round the shaft
                out += wrap(fit, "GreaveBand%d_%s" % (k, s), kn, an, F, CL * f0, CL * f0 + 0.024, math.pi, go + 0.022,
                            gold, None, {"calf_" + s: 1.0}, nu=10, nv=2, flat=True, bevel=0.003, smooth_r=2, bulge=0.0,
                            thick=0.01, rivet_rows=())
        out.append(hull_piece(fit, "Sabaton_" + s, lambda co, b, s=s: b in ("foot_" + s, "ball_" + s, "ball_leaf_" + s) or
                              (b == "calf_" + s and co.z < an.z + 0.014), 0.024 if trim else 0.013, silver, {"foot_" + s: 0.75, "ball_" + s: 0.25},
                              sole=-0.01, smooth=5, facet=5))
    return out


def _box(fit, name, c, size, mat, rigid, rot_z=0.0):
    """A small box (a buckle), rotated about z, flat-shaded."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    from mathutils import Matrix
    R = Matrix.Rotation(rot_z, 3, "Z")
    for v in bm.verts:
        v.co = c + R @ Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    ob = _new_object(name, bm, mat)
    for p in ob.data.polygons:
        p.use_smooth = False
    return skin(ob, fit, rigid)


FLAME = [(0, 1.0), (0.22, 0.5), (0.42, 0.66), (0.38, 0.18), (0.56, -0.08), (0.42, -0.58), (0, -0.82), (-0.42, -0.58),
         (-0.56, -0.08), (-0.38, 0.18), (-0.42, 0.66), (-0.22, 0.5)]      # (an ember: Emberfall's mark)


def medallion(fit, c, gold, rigid, r=0.075):
    """A round gold medallion facing front: a disc with a raised rim and an ember flame in relief."""
    bm = bmesh.new()
    n = 16
    def ring(rad, y):
        return [bm.verts.new(c + Vector((rad * math.sin(2 * math.pi * i / n), y, rad * math.cos(2 * math.pi * i / n))))
                for i in range(n)]
    back, front, rim_o, rim_i, inner = ring(r, 0.006), ring(r, -0.006), ring(r, -0.012), ring(r * 0.8, -0.012), ring(r * 0.8, -0.006)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((back[i], back[j], front[j], front[i]))
        bm.faces.new((front[i], front[j], rim_o[j], rim_o[i]))
        bm.faces.new((rim_o[i], rim_o[j], rim_i[j], rim_i[i]))
        bm.faces.new((rim_i[i], rim_i[j], inner[j], inner[i]))
    bm.faces.new(back[::-1])
    bm.faces.new(inner)
    fl_b = [bm.verts.new(c + Vector((x * r * 0.62, -0.007, z * r * 0.62))) for x, z in FLAME]
    fl_f = [bm.verts.new(c + Vector((x * r * 0.62, -0.015, z * r * 0.62))) for x, z in FLAME]
    m = len(FLAME)
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((fl_b[i], fl_b[j], fl_f[j], fl_f[i]))
    bm.faces.new(fl_f)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    ob = _new_object("Medallion", bm, gold)
    for p in ob.data.polygons:
        p.use_smooth = False
    return [skin(ob, fit, rigid)]


def tabard(fit, cloth, gold, top=1.07, length=0.52):
    """Cloth panels hanging from the belt front and back to the knees, pointed at the bottom, gold-edged."""
    out = []
    for side, yy in (("Front", -1), ("Back", 1)):
        rows = []
        nv, nu = 8, 4
        for j in range(nv):
            t = j / (nv - 1)
            z = top - t * length
            row = []
            for i in range(nu + 1):
                u = i / nu - 0.5
                x = u * (0.19 - 0.03 * t)
                zz = z - (0.07 * (1 - abs(u) * 2) if j == nv - 1 else 0.0)        # (the point at the bottom)
                h = fit.bvh.ray_cast(Vector((x, yy * 0.6, zz)), Vector((0, -yy, 0)), 0.6)[0]
                y = (h.y if h is not None else yy * 0.12) + yy * (0.03 + 0.03 * t)
                if j > 0:
                    y = yy * max(abs(y), abs(rows[-1][i].y) + 0.003)             # (hangs: never back toward the legs)
                row.append(Vector((x, y, zz)))
            rows.append(row)
        out += _grid_piece(fit, "Tabard" + side, rows, cloth, gold, {"pelvis": 1.0}, thick=0.005, flat=False, bevel=0,
                           trim_w=0.007, trim_h=0.002)
    return out


def flange(fit, s, steel, gold):
    """A raised flange on the pauldron's neck side: a plate standing up beside the head, curving out, pointed
    at the top, gold-edged."""
    H = fit.bone("upperarm_" + s)
    sx = 1 if s == "l" else -1
    rows = []
    for j in range(3):
        t = j / 2
        row = []
        for i in range(5):
            u = i / 4 - 0.5
            base = H + Vector((-sx * 0.05, u * 0.19, 0.06))
            hit = fit.bvh.ray_cast(base + Vector((0, 0, 0.3)), Vector((0, 0, -1)), 0.4)[0]
            bz = (hit.z if hit is not None else base.z) + 0.05
            p = Vector((base.x - sx * 0.02 * t, base.y * (1 - 0.25 * t), bz + t * (0.1 * (1 - abs(u) * 1.6) + 0.02)))
            row.append(p)
        rows.append(row)
    return _grid_piece(fit, "Flange_" + s, rows, steel, gold, {"clavicle_" + s: 0.6, "upperarm_" + s: 0.4}, thick=0.014,
                       flat=True, bevel=0.004, trim_w=0.011, trim_h=0.007)


def _loft_blade(bm, pts, ups, w0, h0, ns=8):
    """A tapering, flattened blade along pts (a pauldron's beak): wide across, thin through, to a point."""
    n = len(pts)
    rings = []
    for i, c in enumerate(pts):
        f = i / (n - 1)
        t = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        up = (ups[i] - t * ups[i].dot(t)).normalized()
        w = t.cross(up)
        rw, rh = w0 * (1 - f) ** 0.75 + 0.0008, h0 * (1 - f) ** 0.6 + 0.0005
        rings.append([bm.verts.new(c + w * rw * math.cos(2 * math.pi * k / ns) + up * rh * math.sin(2 * math.pi * k / ns))
                      for k in range(ns)])
    for i in range(n - 1):
        for k in range(ns):
            k2 = (k + 1) % ns
            bm.faces.new((rings[i][k], rings[i][k2], rings[i + 1][k2], rings[i + 1][k]))
    bm.faces.new(rings[0][::-1])
    bm.faces.new(rings[-1])


def war_pauldron(fit, s, steel, gold, darksteel):
    """A heavy war pauldron (own design, genre traits), an independent piece like an accessory: its own
    shape round the shoulder joint (not fitted to the body), scaled by the character's shoulder width, held
    by the shoulder bones. A crested top plate whose front sweeps into a pointed beak, big bronze studs, three
    lames below flaring out with thick gold rims (the top one dark steel, engraved), a gold-rimmed diamond
    plaque with the ember at the front."""
    sx = 1 if s == "l" else -1
    H, E = fit.bone("upperarm_" + s), fit.bone("lowerarm_" + s)
    Z, F = Vector((0, 0, 1)), Vector((0, -1, 0))
    u = (E - H).normalized()
    k = abs(fit.bone("upperarm_l").x - fit.bone("upperarm_r").x) / 0.424       # (1.0 on the male base)
    R0 = 0.07 * k                                                                # (the ideal arm under it)
    rig_cap = {"upperarm_" + s: 0.55, "clavicle_" + s: 0.45}
    rig = {"upperarm_" + s: 0.75, "clavicle_" + s: 0.25}
    out = []
    for j, mat in ((2, steel), (1, steel), (0, darksteel)):      # lames, bottom first, flaring out
        s0 = (0.1 + 0.048 * j) * k
        out += wrap(fit, "PauldronLame%d_%s" % (j, s), H, E, Z, s0, s0 + 0.075 * k, math.radians(118),
                    (0.05 + 0.012 * (2 - j)) * k, mat, gold, rig, point=0.02 * k, nu=6, nv=3, flat=True, bevel=0.005,
                    bulge=0.008 * k, ridge=0.006 * k, flare=lambda f: 0.03 * k * f, thick=0.016, trim_w=0.014,
                    trim_h=0.009, rivet_rows=(), radius=R0)
    out += wrap(fit, "PauldronCap_" + s, H, E, Z, -0.08 * k, 0.11 * k, math.radians(128), 0.075 * k, steel, gold,
                rig_cap, point=0.04 * k, point0=0.03 * k, nu=7, nv=4, flat=True, bevel=0.006, bulge=0.03 * k,
                ridge=0.028 * k, thick=0.02, trim_w=0.015, trim_h=0.01, rivet_rows=(0,), rivet_r=0.0095,
                rivet_gap=0.055, rivet_at=0.6, radius=R0)
    # the beak: from the cap's front-top, sweeping out along the arm, forward and up to a point
    d45 = (Z + F).normalized()
    base = H + u * 0.05 * k + d45 * (R0 + 0.075 * k + 0.02 * k)
    pts = [base + u * (0.15 * k * t) + F * (0.075 * k * t) + Z * (0.06 * k * t ** 1.5) for t in [i / 8 for i in range(9)]]
    bm = bmesh.new()
    _loft_blade(bm, pts, [d45] * len(pts), 0.075 * k, 0.022 * k)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    beak = _new_object("PauldronBeak_" + s, bm, steel)
    _soft_facets(beak, 45)
    out.append(skin(beak, fit, rig_cap))
    # the plaque: a gold-rimmed diamond on the front of the pauldron, dark steel inside, the ember in gold
    c = H + u * 0.03 * k + F * (R0 + 0.075 * k + 0.035 * k) - Z * 0.035 * k
    side = Vector((sx, 0, 0))
    dia = [(0, 1), (0.62, 0), (0, -1), (-0.62, 0)]
    pb = bmesh.new()
    def poly(scale, y):
        return [pb.verts.new(c + side * (x * scale * k) + Z * (z * scale * k) + F * y * k) for x, z in dia]
    back, front, rim_o, rim_i, inner = poly(0.085, -0.008), poly(0.085, 0.008), poly(0.085, 0.017), poly(0.063, 0.017), poly(0.063, 0.006)
    for i in range(4):
        j = (i + 1) % 4
        for a_, b_ in ((back, front), (front, rim_o), (rim_o, rim_i), (rim_i, inner)):
            pb.faces.new((a_[i], a_[j], b_[j], b_[i]))
    pb.faces.new(back[::-1])
    pb.faces.new(inner)
    bmesh.ops.recalc_face_normals(pb, faces=pb.faces)
    rimob = _new_object("PauldronPlaque_" + s, pb, gold)
    _soft_facets(rimob, 30)
    out.append(skin(rimob, fit, rig_cap))
    eb = bmesh.new()
    ins = [eb.verts.new(c + side * (x * 0.062 * k) + Z * (z * 0.062 * k) + F * 0.007 * k) for x, z in dia]
    eb.faces.new(ins)
    out.append(skin(_new_object("PauldronPlaqueIn_" + s, eb, darksteel), fit, rig_cap))
    fb = bmesh.new()
    fl_b = [fb.verts.new(c + side * (x * 0.036 * k) + Z * (z * 0.036 * k) + F * 0.008 * k) for x, z in FLAME]
    fl_f = [fb.verts.new(c + side * (x * 0.036 * k) + Z * (z * 0.036 * k) + F * 0.016 * k) for x, z in FLAME]
    for i in range(len(FLAME)):
        j = (i + 1) % len(FLAME)
        fb.faces.new((fl_b[i], fl_b[j], fl_f[j], fl_f[i]))
    fb.faces.new(fl_f)
    bmesh.ops.recalc_face_normals(fb, faces=fb.faces)
    o_fl = _new_object("PauldronEmber_" + s, fb, gold)
    _soft_facets(o_fl, 30)
    out.append(skin(o_fl, fit, rig_cap))
    return out


def _prism(bm, outline, c, a, b, n, z0, z1, curv=0.0, w=1.0):
    """An outline (points in the a/b plane, metres) extruded along n from z0 to z1, bent back by curv at its
    sides (a gently curved plate). Returns (front ring, back ring)."""
    def P(x, y, z):
        return c + a * x + b * y + n * (z - curv * (x / w) ** 2)
    fr = [bm.verts.new(P(x, y, z1)) for x, y in outline]
    bk = [bm.verts.new(P(x, y, z0)) for x, y in outline]
    m = len(outline)
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((bk[i], bk[j], fr[j], fr[i]))
    bm.faces.new(fr)
    bm.faces.new(bk[::-1])
    return fr, bk


def _frame(bm, outer, inner, c, a, b, n, z0, z1, curv=0.0, w=1.0):
    """A raised frame between two outlines (outer, inner: same point count), from z0 up to z1."""
    def P(x, y, z):
        return c + a * x + b * y + n * (z - curv * (x / w) ** 2)
    m = len(outer)
    of = [bm.verts.new(P(x, y, z1)) for x, y in outer]
    inf = [bm.verts.new(P(x, y, z1)) for x, y in inner]
    ob = [bm.verts.new(P(x, y, z0)) for x, y in outer]
    ib = [bm.verts.new(P(x, y, z0)) for x, y in inner]
    for i in range(m):
        j = (i + 1) % m
        bm.faces.new((of[i], of[j], inf[j], inf[i]))      # (the frame's face)
        bm.faces.new((ob[i], ob[j], of[j], of[i]))         # (its outer wall)
        bm.faces.new((ib[j], ib[i], inf[i], inf[j]))       # (its inner wall)


def _inset(outline, d):
    """The outline moved inward by d (toward its centroid, per point, by the local bisector)."""
    m = len(outline)
    out = []
    for i in range(m):
        p0, p1, p2 = Vector((*outline[i - 1], 0)), Vector((*outline[i], 0)), Vector((*outline[(i + 1) % m], 0))
        e1 = (p1 - p0).normalized()
        e2 = (p2 - p1).normalized()
        n1 = Vector((-e1.y, e1.x, 0))
        n2 = Vector((-e2.y, e2.x, 0))
        bis = (n1 + n2).normalized()
        cs = max(bis.dot(n1), 0.3)
        q = p1 + bis * (d / cs)
        out.append((q.x, q.y))
    c = sum((Vector((*p, 0)) for p in outline), Vector()) / m
    if (Vector((*out[0], 0)) - c).length > (Vector((*outline[0], 0)) - c).length:   # (winding: inward)
        out = [((2 * Vector((*outline[i], 0)) - Vector((*out[i], 0))).x, (2 * Vector((*outline[i], 0)) - Vector((*out[i], 0))).y)
               for i in range(m)]
    return out


def tower_pauldron(fit, s, steel, gold, darksteel, cloth):
    """A tall framed pauldron (own design, genre traits of the user's reference), independent of the body:
    its own shape on the shoulder joint, scaled by the shoulder width, held by the shoulder bones. A tall
    upright outer plate (gently curved, chamfered corners) framed in thick gold round a silver panel with the
    ember in relief; a framed top plate over the shoulder; a gold ring-cross at the front with two blue
    tassels hanging from it."""
    sx = 1 if s == "l" else -1
    H, E = fit.bone("upperarm_" + s), fit.bone("lowerarm_" + s)
    Z, F = Vector((0, 0, 1)), Vector((0, -1, 0))
    u = (E - H).normalized()
    k = abs(fit.bone("upperarm_l").x - fit.bone("upperarm_r").x) / 0.424
    R0 = 0.07 * k
    rig = {"upperarm_" + s: 0.8, "clavicle_" + s: 0.2}
    rig_top = {"clavicle_" + s: 0.8, "upperarm_" + s: 0.2}
    sl, fr, fl = bmesh.new(), bmesh.new(), bmesh.new()       # (steel, gold, and the ember relief)
    st, ft = bmesh.new(), bmesh.new()                         # (the top plate: follows the collarbone)
    # the outer plate: in the T-pose it lies along the top of the upper arm (its top edge toward the neck),
    # so with the arm hanging it stands upright on the outside of the shoulder
    n = (Z - u * 0.12).normalized()
    a = (F * sx - n * (F * sx).dot(n)).normalized()          # (across: front to back, mirrored per side)
    b = n.cross(a)
    if b.dot(u) > 0:
        b = -b                                                # (b: toward the neck)
    W, Hh = 0.12 * k, 0.15 * k
    outline = [(-W, -Hh), (W, -Hh), (W, Hh * 0.55), (W * 0.55, Hh), (-W * 0.8, Hh * 1.12), (-W, Hh * 0.8)]
    c = H + u * 0.08 * k + Z * (R0 + 0.035 * k)
    T = 0.022 * k
    _prism(sl, outline, c, a, b, n, 0.0, T, curv=0.03 * k, w=W)
    fw = 0.026 * k
    _frame(fr, outline, _inset(outline, fw), c, a, b, n, T - 0.004 * k, T + 0.012 * k, curv=0.03 * k, w=W)
    fl_out = [(x * 0.085 * k, z * 0.085 * k + 0.005 * k) for x, z in FLAME]
    _prism(fl, fl_out, c, a, b, n, T - 0.002 * k, T + 0.014 * k, curv=0.03 * k, w=W)
    # the top plate over the shoulder, from the outer plate's top edge in toward the neck
    n2 = (Z - u * 0.35).normalized()
    a2 = F
    b2 = n2.cross(a2).normalized()
    if b2.dot(u) > 0:
        b2 = -b2
    W2, H2 = 0.115 * k, 0.07 * k
    out2 = [(-W2, -H2), (W2, -H2), (W2 * 0.8, H2), (-W2 * 0.8, H2)]
    c2 = H - u * 0.065 * k + Z * (R0 * 0.75 + 0.05 * k)
    _prism(st, out2, c2, a2, b2, n2, 0.0, 0.02 * k, curv=0.025 * k, w=W2)
    _frame(ft, out2, _inset(out2, 0.018 * k), c2, a2, b2, n2, 0.016 * k, 0.03 * k, curv=0.025 * k, w=W2)
    # the ring-cross at the front of the shoulder
    rc = H - u * 0.07 * k + F * (R0 + 0.055 * k) - Z * 0.03 * k
    side = Vector((sx, 0, 0))
    ring_o = [(0.045 * k * math.cos(2 * math.pi * i / 16), 0.045 * k * math.sin(2 * math.pi * i / 16)) for i in range(16)]
    ring_i = [(x * 0.68, y * 0.68) for x, y in ring_o]
    _frame(ft, ring_o, ring_i, rc, side, Z, F, -0.008 * k, 0.012 * k)
    for bar in ([(-0.06 * k, -0.009 * k), (0.06 * k, -0.009 * k), (0.06 * k, 0.009 * k), (-0.06 * k, 0.009 * k)],
                [(-0.009 * k, -0.06 * k), (0.009 * k, -0.06 * k), (0.009 * k, 0.06 * k), (-0.009 * k, 0.06 * k)]):
        _prism(ft, bar, rc, side, Z, F, -0.006 * k, 0.01 * k)
    out = []
    for bm_, nm, mat, rg in ((sl, "PauldronPlate_", steel, rig), (fr, "PauldronFrame_", gold, rig),
                             (fl, "PauldronEmber_", steel, rig), (st, "PauldronTop_", steel, rig_top),
                             (ft, "PauldronTopFrame_", gold, rig_top)):
        bmesh.ops.recalc_face_normals(bm_, faces=bm_.faces)
        ob = _new_object(nm + s, bm_, mat)
        _soft_facets(ob, 30)
        out.append(skin(ob, fit, rg))
    # two blue tassels hanging from the ring
    tb = bmesh.new()
    for dx in (-0.018 * k, 0.018 * k):
        top = rc + side * dx + F * 0.006 * k - Z * 0.04 * k
        strip = [(-0.012 * k, 0), (0.012 * k, 0), (0.016 * k, -0.13 * k), (0, -0.15 * k), (-0.016 * k, -0.13 * k)]
        _prism(tb, strip, top, side, Z, F, 0.0, 0.005 * k)
    bmesh.ops.recalc_face_normals(tb, faces=tb.faces)
    to = _new_object("PauldronTassel_" + s, tb, cloth)
    _soft_facets(to, 30)
    out.append(skin(to, fit, {"clavicle_" + s: 0.7, "spine_03": 0.3}))
    return out


def cowl_sd(x, y, z):
    """Signed distance (metres, > 0 inside) to the painted blue cowl: everything round the neck from under the
    jaw down to a hem over the shoulders and the top of the plates, dipping to a point at the front and the
    back (how far out from the neck's base, round the surface). Numbers or numpy arrays."""
    import numpy as np
    R = TORSO_REF
    dy = y - R["ncy"]
    rn = np.hypot(x, dy)
    th = np.arctan2(x, -dy)                               # (0 at the front, +-pi at the back)
    s = np.hypot(np.maximum(rn - R["nr"], 0.0), np.maximum(R["neck_z"] - z, 0.0))
    L = (0.074 + 0.032 * np.exp(-(th / 0.33) ** 2) + 0.016 * np.exp(-((np.pi - np.abs(th)) / 0.4) ** 2)
         + 0.004 * np.sin(th * 9))                        # (the V at the front, a shallower one at the back)
    return L - s


def _torso_ref(fit):
    """Where the painted pieces sit on this body (from its bones and skin, so it fits any body)."""
    neck = fit.bone("neck_01")
    s1, s2, s3 = fit.bone("spine_01").z, fit.bone("spine_02").z, fit.bone("spine_03").z
    zt = lambda t: s1 + (s2 - s1) * t
    zn = lambda t: s3 + (neck.z - s3) * t
    zq = neck.z + 0.03                                    # (the neck's axis: halfway between its front and back skin)
    f = fit.bvh.ray_cast(Vector((0, -0.6, zq)), Vector((0, 1, 0)), 1.2)[0]
    b = fit.bvh.ray_cast(Vector((0, 0.6, zq)), Vector((0, -1, 0)), 1.2)[0]
    ncy, nr = ((f.y + b.y) / 2, (b.y - f.y) / 2) if f is not None and b is not None else (neck.y, 0.065)
    TORSO_REF.update({"cy": (fit.bone("spine_02").y + fit.bone("spine_03").y) / 2 + 0.02, "ny": neck.y * 0.4,
                      "zb": zt(1.2), "neck_z": neck.z, "straps": [zn(0.0), zn(0.38)], "ncy": ncy, "nr": nr,
                      "collar": neck.z + 0.045, "belt": zt(0.15), "hem": fit.bone("foot_l").z + 0.02})


def _torso_shape(fit):
    """The nudges that give the painted pieces a little real volume on the one surface: the torso stands out
    where the plate is, the cowl stands out more (cloth over the plate's top), snug under the jaw."""
    def shape(co):
        df, db = plate_sd(co.x, co.y, co.z)
        d = max(float(df["d"]), float(db["d"]))
        h = Vector((co.x, co.y - TORSO_REF["cy"], 0))
        plate = h.normalized() * 0.008 * min(max(d / 0.03, 0.0), 1.0) if h.length > 1e-4 else Vector()
        c = float(cowl_sd(co.x, co.y, co.z))
        k = min(max((c + 0.003) / 0.012, 0.0), 1.0)               # (a soft step at the hem: the cloth's thickness)
        if k <= 0.0:
            return plate
        top = min(max((TORSO_REF["collar"] - co.z) / 0.035, 0.0), 1.0)
        n = fit.bvh.find_nearest(co)[1]
        return plate * (1 - k) + (n * 0.012 * k * top if n is not None else Vector())
    return shape


def torso_pieces(fit):
    """The top-body armour: the torso as one continuous surface replacing the body's own (the character
    itself, as in the reference models) up the neck to under the jaw, with the breastplate and backplate,
    gold borders, crease, rivets, emblem, lames and side straps painted on it, quilted padding below the
    plate, and the blue cowl painted round the neck. Returns (pieces, cover): cover(co, bone) is true where
    the body is hidden under it."""
    s1 = fit.bone("spine_01").z
    TORSO = ("pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r", "neck_01")
    quilt = material("quilt", (0.12, 0.1, 0.12), rough=0.9)
    _torso_ref(fit)

    def cover(co, b):
        return b in TORSO and s1 - 0.03 < co.z < TORSO_REF["collar"]

    out = shell(fit, "Shirt", cover, offset=0.005, thick=0.004, smooth=8, mat=quilt, bevel=0, shape=_torso_shape(fit),
                pin=3, smooth_w=lambda co, b: 0.5 if b == "neck_01" else 1.0)
    return out, cover


def top_set(fit):
    """Only the top-body armour (the painted torso and the cowl) on the base character."""
    ARM_AXIS[:] = [fit.bone("upperarm_l").z, fit.bone("upperarm_l").y]
    out, cover = torso_pieces(fit)
    COVER[:] = [cover]
    return out


COVER = []   # (the last set's cover test: which body faces it hides)
COVERS = []  # (every shell's keep test: the body faces under body-hugging pieces)


FINGERS = ("hand_", "index_", "middle_", "ring_", "pinky_", "thumb_")


def faceted_set(fit):
    """The faceted hand-painted knight (own design after the user's reference look): dark cloth under
    (shirt, sleeves, gloves, trousers), a faceted breastplate and backplate with a crease, two faulds,
    leather straps and buckles at the sides, a belt, a blue cowl, stepped angular pauldrons, vambraces
    flaring at the wrist, and the approved legs."""
    silver = material("silver", (0.7, 0.72, 0.76), rough=0.6)
    dark = material("darkcloth", (0.1, 0.085, 0.085), rough=0.9)
    leather = material("leather", (0.14, 0.07, 0.03), rough=0.7)
    blue = material("bluecloth", (0.1, 0.22, 0.3), rough=0.9)
    gold = material("gold", (0.85, 0.55, 0.16), rough=0.4)
    mail = material("mail", (0.3, 0.32, 0.36), rough=0.7)
    darksteel = material("darksteel", (0.25, 0.27, 0.32), rough=0.5)
    out = faceted_legs(fit, trim=True)
    ARMS = ("upperarm_", "lowerarm_")
    TORSO = ("pelvis", "spine_01", "spine_02", "spine_03", "clavicle_l", "clavicle_r")
    neck = fit.bone("neck_01")
    s1, s2, s3 = fit.bone("spine_01").z, fit.bone("spine_02").z, fit.bone("spine_03").z
    zt = lambda t: s1 + (s2 - s1) * t                  # (heights on the torso, in spine_01 -> spine_02 units)
    zn = lambda t: s3 + (neck.z - s3) * t              # (from spine_03 up to the neck)
    ARM_AXIS[:] = [fit.bone("upperarm_l").z, fit.bone("upperarm_l").y]
    tp, _cover = torso_pieces(fit)
    out += tp
    out += shell(fit, "Sleeves", lambda co, b: b.startswith(ARMS), offset=0.006, thick=0.004, smooth=3, mat=mail,
                 bevel=0)                                         # (scale mail: painted)
    fingers = ("hand_", "index_", "middle_", "ring_", "pinky_", "thumb_")
    for s in ("l", "r"):
        out += shell(fit, "Glove_" + s, lambda co, b, s=s: b.endswith("_" + s) and b.startswith(fingers), offset=0.004,
                     thick=0.003, smooth=1, mat=leather, bevel=0)
    # (no fauld plates: the quilted gambeson shows between the breastplate and the belt)
    out += ring_band(fit, "Belt", zt(-0.11), zt(0.5), 0.014, 0.012, leather, n=32, flat=True, smooth=3,
                     bones={"pelvis": 0.5, "spine_01": 0.5})
    hit = fit.bvh.ray_cast(Vector((0, -0.6, zt(0.19))), Vector((0, 1, 0)), 1.0)[0]
    out += medallion(fit, Vector((0, hit.y - 0.032, zt(0.19))), gold, {"pelvis": 0.5, "spine_01": 0.5})
    out += tabard(fit, blue, gold, zt(-0.02), (fit.bone("calf_l") - fit.bone("thigh_l")).length * 1.2)
    for s in ("l", "r"):
        H, E, W = fit.bone("upperarm_" + s), fit.bone("lowerarm_" + s), fit.bone("hand_" + s)
        Z = Vector((0, 0, 1))
        rig = {"upperarm_" + s: 0.7, "clavicle_" + s: 0.3}
        out += tower_pauldron(fit, s, silver, gold, darksteel, blue)
        L = (W - E).length
        out += wrap(fit, "Vambrace_" + s, E, W, Z, 0.07, L - 0.005, math.pi, 0.013, silver, gold,
                    {"lowerarm_" + s: 1.0}, point0=0.045, flare=lambda f: 0.035 * max(0.0, (f - 0.5) / 0.5) ** 2,
                    nu=8, nv=5, flat=True, bevel=0.005, ridge=0.012, smooth_r=2, bulge=0.008)
    return out


# ------------------------------------------------------------------ painted texture (baked + painted)

ARMOR_TEX_RES = 4096
MAT_IDS = ["steel", "gold", "leather", "cloth", "silver", "darkcloth", "bluecloth", "mail", "darksteel", "quilt"]


SLOTS = ["Body", "Arms", "Legs", "Feet"]
SLOT_OF = [   # (a piece's name prefix -> its slot, as in the Quaternius outfits: swap a slot, keep the rest)
    ("Body", ("Shirt", "Breastplate", "Backplate", "Fauld", "Belt", "Medallion", "Strap", "Cowl", "Tabard", "Cuirass",
              "Gorget", "Emblem", "Buckle", "Lame")),
    ("Arms", ("Sleeves", "Glove", "Pauldron", "Flange", "Vambrace", "Couter", "Gauntlet")),
    ("Legs", ("Trouser", "Cuisse", "HipPlate", "Poleyn", "Knee")),
    ("Feet", ("Greave", "Sabaton")),   # (GreavePanel, GreaveBand: the boot)
]


def slot_of(name):
    for slot, prefixes in SLOT_OF:
        if name.startswith(prefixes):
            return slot
    return "Body"


def join_pieces(pieces, name="Armor"):
    """All armour pieces as one skinned mesh (one painted texture), each face tagged with its slot."""
    pieces = [p for p in pieces if p.type == "MESH" and len(p.data.polygons)]
    for p in pieces:
        att = p.data.attributes.new("slot", "INT", "FACE")
        k = SLOTS.index(slot_of(p.name))
        for d in att.data:
            d.value = k
    for p in pieces:        # (each plate's own height, 0 at its bottom to 1 at its top: the painted gradient)
        zs = [(p.matrix_world @ v.co).z for v in p.data.vertices]
        z0, z1 = min(zs), max(zs)
        att = p.data.color_attributes.new("lz", "FLOAT_COLOR", "POINT")
        for v, z in zip(att.data, zs):
            f = (z - z0) / max(z1 - z0, 1e-4)
            v.color = (f, f, f, 1)
    ob = pieces[0]
    with bpy.context.temp_override(active_object=ob, object=ob, selected_objects=pieces, selected_editable_objects=pieces):
        bpy.ops.object.join()
    ob.name = name
    return ob


def split_slots(ob, prefix="Knight"):
    """The joined, painted armour cut back into its slots (one skinned mesh each, sharing the texture)."""
    out = []
    for k, slot in enumerate(SLOTS):
        me = ob.data.copy()
        bm = bmesh.new()
        bm.from_mesh(me)
        lay = bm.faces.layers.int.get("slot")
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f[lay] != k], context="FACES")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
        if not bm.faces:
            continue
        bm.to_mesh(me)
        o = ob.copy()
        o.data = me
        o.name = "%s_%s" % (prefix, slot)
        bpy.context.scene.collection.objects.link(o)
        out.append(o)
    bpy.data.objects.remove(ob)
    return out


def head_only(body, keep=("Head", "neck_01")):
    """The base body cut down to its head and neck: under an outfit only the head is shown (the outfit
    replaces the rest, so nothing can clip through it)."""
    names = {g.index: g.name for g in body.vertex_groups}
    dom = []
    for v in body.data.vertices:
        w = {names[g.group]: g.weight for g in v.groups}
        dom.append(max(w, key=w.get) if w else "")
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not any(dom[v.index] in keep for v in f.verts)], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(body.data)
    body.name = body.name + "_Head"
    return body


def cut_body(body, covers):
    """The base body minus the faces an outfit piece fully covers (they would only clip through it). A face
    goes only when ONE piece covers all its corners (that piece has the same face): a face across the border
    of two pieces is in neither, and stays, so no hole opens between them."""
    names = {g.index: g.name for g in body.vertex_groups}
    dom = []
    for v in body.data.vertices:
        w = {names[g.group]: g.weight for g in v.groups}
        dom.append(max(w, key=w.get) if w else "")
    bm = bmesh.new()
    bm.from_mesh(body.data)
    bm.verts.ensure_lookup_table()
    mw = body.matrix_world
    cos = [mw @ v.co for v in bm.verts]
    hids = [[c(co, dom[i]) for i, co in enumerate(cos)] for c in covers]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if any(all(h[v.index] for v in f.verts) for h in hids)],
                     context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(body.data)
    return body


def unwrap(ob, margin=0.002):
    bpy.context.view_layer.objects.active = ob
    for o in bpy.context.view_layer.objects:
        o.select_set(o is ob)
    with bpy.context.temp_override(active_object=ob, object=ob, edit_object=ob):
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=margin)
        bpy.ops.object.mode_set(mode="OBJECT")


def _upscale(a, res):
    """Bilinear resize of a baked map (r x r x C) up to res x res (texel centres aligned)."""
    import numpy as np
    r = a.shape[0]
    if r == res:
        return a
    x = np.clip((np.arange(res) + 0.5) * r / res - 0.5, 0, r - 1)
    i0 = np.floor(x).astype(np.int64)
    i1 = np.minimum(i0 + 1, r - 1)
    f = (x - i0).astype(np.float32)
    a = a[i0] * (1 - f)[:, None, None] + a[i1] * f[:, None, None]          # (rows)
    return a[:, i0] * (1 - f)[None, :, None] + a[:, i1] * f[None, :, None]  # (columns)


# per map: render samples and bake size (a fraction of the texture size). Emission bakes of plain geometry
# data are exact with one sample; only AO (rays) and the bevel edge mask need more. Soft maps are baked small
# and scaled up (painting stays full size, so lines and rivets stay sharp); ids, curvature and the bevel mask
# stay full size (hard edges).
BAKE_PLAN = {"pos": (1, 2), "nrm": (1, 2), "rg": (1, 2), "pt": (1, 1), "id": (1, 1), "lz": (1, 1),
             "bev": (8, 1), "ao": (16, 4)}


def bake_maps(ob, res=ARMOR_TEX_RES, skip=()):
    """Cycles bakes onto the armour's UVs: position, normal, curvature (pointiness), material id, AO.
    skip: maps not needed (the skin painter has no material ids, height gradient or bevelled metal)."""
    import numpy as np
    me = ob.data
    ids = me.color_attributes.new("matid", "FLOAT_COLOR", "CORNER")
    for poly in me.polygons:
        nm = me.materials[poly.material_index].name.split(".")[0] if me.materials else "steel"
        k = MAT_IDS.index(nm) if nm in MAT_IDS else 0
        val = (k + 0.5) / 16
        for li in poly.loop_indices:
            ids.data[li].color = (val, val, val, 1)
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.samples = 16
    scn.cycles.device = "CPU"
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    orig = [s.material for s in ob.material_slots]
    mat = bpy.data.materials.new("bake")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    att = nt.nodes.new("ShaderNodeAttribute")
    att.attribute_name = "matid"
    lz = nt.nodes.new("ShaderNodeAttribute")
    lz.attribute_name = "lz"
    rg = nt.nodes.new("ShaderNodeAttribute")
    rg.attribute_name = "rg"
    bev = nt.nodes.new("ShaderNodeBevel")      # (a crisp, constant-width edge mask: how far the rounded normal leans)
    bev.samples = 8
    bev.inputs["Radius"].default_value = 0.0035
    dot = nt.nodes.new("ShaderNodeVectorMath")
    dot.operation = "DOT_PRODUCT"
    nt.links.new(bev.outputs["Normal"], dot.inputs[0])
    nt.links.new(geo.outputs["Normal"], dot.inputs[1])
    tex = nt.nodes.new("ShaderNodeTexImage")
    nt.nodes.active = tex
    for s in ob.material_slots:
        s.material = mat
    maps = {}
    import time
    for name, sock, kind in (("pos", geo.outputs["Position"], "EMIT"), ("nrm", geo.outputs["Normal"], "EMIT"),
                             ("pt", geo.outputs["Pointiness"], "EMIT"), ("id", att.outputs["Color"], "EMIT"),
                             ("lz", lz.outputs["Color"], "EMIT"), ("bev", dot.outputs["Value"], "EMIT"),
                             ("ao", None, "AO")) + ((("rg", rg.outputs["Color"], "EMIT"),) if me.color_attributes.get("rg") else ()):
        if name in skip:
            continue
        t0 = time.time()
        smp, div = BAKE_PLAN.get(name, (16, 1))
        scn.cycles.samples = smp
        r = max(256, res // div)
        img = bpy.data.images.new("abake_" + name, r, r, alpha=True, float_buffer=True)
        img.generated_color = (0, 0, 0, 0)
        tex.image = img
        if sock is not None:
            nt.links.new(sock, em.inputs["Color"])
        bpy.ops.object.bake(type=kind, margin=16, use_clear=True)   # (a wide margin: no bleed when scaled up)
        a = np.empty(r * r * 4, dtype=np.float32)
        img.pixels.foreach_get(a)
        maps[name] = _upscale(a.reshape(r, r, 4), res)
        bpy.data.images.remove(img)
        print("[armor] baked %s at %d, %d samples, %.1fs" % (name, r, smp, time.time() - t0))
    for s, m in zip(ob.material_slots, orig):
        s.material = m
    return maps


def _blur(a, r):
    import numpy as np
    for _ in range(3):
        for ax in (0, 1):
            pad = [(0, 0)] * a.ndim
            pad[ax] = (r + 1, r)
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=ax)
            a = (np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)
    return a


# per material: base, top light, cavity, edge highlight (sRGB), edge strength, noise amount
PAINT = {
    "steel": ((0.44, 0.49, 0.57), (0.72, 0.77, 0.84), (0.13, 0.14, 0.2), (0.95, 0.96, 0.98), 1.0, 0.07),
    "gold": ((0.82, 0.56, 0.17), (1.0, 0.82, 0.42), (0.3, 0.16, 0.04), (1.0, 0.95, 0.7), 0.9, 0.05),
    "leather": ((0.2, 0.12, 0.075), (0.33, 0.22, 0.14), (0.07, 0.04, 0.025), (0.48, 0.35, 0.25), 0.55, 0.1),
    "cloth": ((0.55, 0.08, 0.06), (0.75, 0.16, 0.1), (0.2, 0.02, 0.02), (0.8, 0.25, 0.18), 0.3, 0.06),
    "silver": ((0.46, 0.49, 0.55), (0.84, 0.86, 0.9), (0.16, 0.17, 0.23), (1.0, 1.0, 1.0), 1.0, 0.06),
    "bluecloth": ((0.16, 0.2, 0.44), (0.3, 0.36, 0.66), (0.05, 0.06, 0.16), (0.48, 0.55, 0.85), 0.35, 0.05),
    "quilt": ((0.24, 0.18, 0.22), (0.36, 0.28, 0.33), (0.07, 0.05, 0.07), (0.45, 0.36, 0.42), 0.15, 0.03),
    "darksteel": ((0.26, 0.28, 0.33), (0.5, 0.53, 0.6), (0.07, 0.07, 0.1), (0.75, 0.78, 0.85), 0.8, 0.03),
    "mail": ((0.36, 0.38, 0.44), (0.66, 0.69, 0.76), (0.1, 0.1, 0.14), (0.8, 0.83, 0.9), 0.2, 0.0),
    "darkcloth": ((0.13, 0.11, 0.11), (0.22, 0.19, 0.19), (0.05, 0.04, 0.045), (0.3, 0.27, 0.27), 0.25, 0.08),
}


def _paint_rivets(P, mask, rivets):
    """Painted rivet heads: a small dome (darker body, a lit top with a highlight dot, a dark rim heaviest
    below) on the surface under each rivet point. Returns (body, light, dark) masks."""
    import numpy as np
    shp = mask.shape
    body = np.zeros(shp[0] * shp[1], dtype=np.float32)
    light = np.zeros_like(body)
    dark = np.zeros_like(body)
    idx = np.flatnonzero(mask.ravel())
    if idx.size == 0 or not rivets:
        return body.reshape(shp), light.reshape(shp), dark.reshape(shp)
    Pf = P.reshape(-1, 3)
    cell = 0.03
    keys = np.floor(Pf[idx] / cell).astype(np.int64)
    kid = (keys[:, 0] * 73856093) ^ (keys[:, 1] * 19349663) ^ (keys[:, 2] * 83492791)
    order = np.argsort(kid)
    ks = kid[order]
    for c, n, r in rivets:
        c, n = np.array(c), np.array(n)
        r = r * 1.15
        cc = np.floor(c / cell).astype(np.int64)
        cand = []
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    k = ((cc[0] + dx) * 73856093) ^ ((cc[1] + dy) * 19349663) ^ ((cc[2] + dz) * 83492791)
                    lo, hi = np.searchsorted(ks, k), np.searchsorted(ks, k, side="right")
                    if hi > lo:
                        cand.append(idx[order[lo:hi]])
        if not cand:
            continue
        ci = np.concatenate(cand)
        q = Pf[ci] - c
        hgt = q @ n
        t = q - np.outer(hgt, n)
        ok = np.abs(hgt) < 0.025
        dt = np.linalg.norm(t, axis=1)
        up = np.array([0.0, 0.0, 1.0]) - n * n[2]
        up = up / max(np.linalg.norm(up), 1e-6) if np.linalg.norm(up) > 1e-3 else np.array([0.0, -1.0, 0.0])
        below = np.clip(-(t @ up) / r, 0, 1)
        b = np.clip((1 - dt / r) * 6, 0, 1) * ok
        lt = np.clip(1 - np.linalg.norm(t - up * r * 0.38, axis=1) / (r * 0.42), 0, 1) * ok
        dk = np.clip(1 - np.abs(dt - r) / (r * 0.3), 0, 1) * (0.45 + 0.55 * below) * ok
        body[ci] = np.maximum(body[ci], b)
        light[ci] = np.maximum(light[ci], lt)
        dark[ci] = np.maximum(dark[ci], dk)
    return body.reshape(shp), light.reshape(shp), dark.reshape(shp)


def _scratches(P, N, mask, n=140, seed=9):
    """Painted scratches and dents on metal: short lines on the surface, a dark core with a bright edge
    beside it (as a painter draws them). Returns (dark, light) masks."""
    import numpy as np
    rng = np.random.default_rng(seed)
    idx = np.flatnonzero(mask.ravel())
    if idx.size == 0:
        return np.zeros(mask.shape), np.zeros(mask.shape)
    Pf, Nf = P.reshape(-1, 3), N.reshape(-1, 3)
    cell = 0.05
    keys = np.floor(Pf[idx] / cell).astype(np.int64)
    kid = (keys[:, 0] * 73856093) ^ (keys[:, 1] * 19349663) ^ (keys[:, 2] * 83492791)
    order = np.argsort(kid)
    ks = kid[order]
    dark = np.zeros(Pf.shape[0], dtype=np.float32)
    light = np.zeros(Pf.shape[0], dtype=np.float32)
    for _ in range(n):
        c = idx[rng.integers(idx.size)]
        p0, nn = Pf[c], Nf[c]
        d = rng.normal(size=3)
        d -= nn * (d @ nn)
        d[2] *= 3.0                                   # (mostly along the limb: strokes run with the plate)
        d /= max(np.linalg.norm(d), 1e-6)
        L = rng.uniform(0.03, 0.075)
        a = p0 - d * L / 2
        cand = []
        cc = np.floor(p0 / cell).astype(np.int64)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for dz in (-1, 0, 1):
                    k = ((cc[0] + dx) * 73856093) ^ ((cc[1] + dy) * 19349663) ^ ((cc[2] + dz) * 83492791)
                    lo, hi = np.searchsorted(ks, k), np.searchsorted(ks, k, side="right")
                    if hi > lo:
                        cand.append(idx[order[lo:hi]])
        if not cand:
            continue
        ci = np.concatenate(cand)
        q = Pf[ci] - a
        t = np.clip(q @ d / L, 0, 1)
        perp = q - np.outer(t * L, d)
        side = np.cross(nn, d)
        sd = perp @ side
        dist = np.linalg.norm(perp, axis=1)
        w = 0.0016 * (1 - np.abs(2 * t - 1) ** 2)       # (tapered ends)
        dark[ci] = np.maximum(dark[ci], np.clip(1 - dist / np.maximum(w, 1e-5), 0, 1))
        light[ci] = np.maximum(light[ci], np.clip(1 - np.abs(sd - 0.0022) / np.maximum(w * 1.2, 1e-5), 0, 1) * (t > 0) * (t < 1))
    return dark.reshape(mask.shape), light.reshape(mask.shape)


METAL = {   # painted metal: base, highlight, shadow (sRGB)
    "silver": ((0.56, 0.6, 0.68), (0.93, 0.95, 0.98), (0.2, 0.21, 0.28)),
    "darksteel": ((0.3, 0.32, 0.38), (0.72, 0.76, 0.83), (0.08, 0.08, 0.11)),
    "gold": ((0.98, 0.78, 0.32), (1.0, 0.95, 0.68), (0.55, 0.33, 0.1)),
}


LAST_PAINT = {}
ROUGH_METAL = {"steel": (0.45, 0.3), "gold": (0.35, 0.4), "leather": (0.75, 0.0), "cloth": (0.9, 0.0),
               "silver": (0.45, 0.3), "darkcloth": (0.95, 0.0), "bluecloth": (0.9, 0.0), "mail": (0.5, 0.35),
               "darksteel": (0.4, 0.35), "quilt": (0.9, 0.0)}


def _save(arr, name, path, alpha=False):
    import numpy as np
    res = arr.shape[0]
    rgba = np.ones((res, res, 4), dtype=np.float32)
    rgba[..., :arr.shape[2]] = arr
    img = bpy.data.images.new(name, res, res, alpha=alpha)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()
    return img


def _png16(path, arr):
    """A 16-bit RGB PNG (Blender's row order: the bottom row first) for data the paint is made from (relief)."""
    import zlib, struct
    import numpy as np
    a = (np.clip(arr[::-1, :, :3], 0, 1) * 65535 + 0.5).astype(">u2")
    h, w = a.shape[:2]
    raw = b"".join(b"\x00" + a[y].tobytes() for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 16, 2, 0, 0, 0)) +
                chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def _save_mask(path, chest, legs):
    """The outfit's slot mask for the game's layering shader: R the chest garment, G the legs garment (the
    hero wears the Legs item's texture where its G is, then the Chest item's where its R is, skin elsewhere)."""
    import numpy as np
    z = np.zeros(chest.shape, np.float32)
    _save(np.stack([chest.astype(np.float32), legs.astype(np.float32), z], axis=-1), "mask", path)


def _height_normal(h, strength=6.0):
    """A tangent-space normal map (0..1) from painted relief."""
    import numpy as np
    h = _blur(h, 1)
    dv, du = np.gradient(h)                  # (rows are v, the image's bottom row first; columns are u)
    s = strength * h.shape[0] / 2048
    n = np.stack([-du * s, -dv * s, np.ones_like(h)], axis=-1)
    return n / np.linalg.norm(n, axis=-1, keepdims=True) * 0.5 + 0.5


def _skin_images(me):
    """A body's own texture images by kind (base colour, normal, roughness)."""
    imgs = {}
    for m in me.materials:
        for n in (m.node_tree.nodes if m and m.use_nodes else []):
            if n.type == "TEX_IMAGE" and n.image:
                nm = n.image.name.lower()
                imgs["normal" if "normal" in nm else "rough" if "rough" in nm else "base"] = n.image
    return imgs


def _px(img, res):
    """An image's pixels at res x res (a scaled copy)."""
    import numpy as np
    im = img.copy()
    im.scale(res, res)
    a = np.empty(res * res * 4, dtype=np.float32)
    im.pixels.foreach_get(a)
    bpy.data.images.remove(im)
    return a.reshape(res, res, 4)


def detail_maps(path_normal, path_orm, strength=6.0, under_n=None, under_r=None, cover=None):
    """The Quaternius-style companions of the colour sheet: a tangent-space normal map from the painted
    relief (rivet domes, scale mail, scratch dents: relief without polygons) and an ORM map (R occlusion,
    G roughness, B metalness per material)."""
    import numpy as np
    h = LAST_PAINT["height"]
    n = _height_normal(h, strength)
    if under_n is not None:
        n = np.where(cover[..., None], n, under_n)
    nimg = _save(n, "armor_normal", path_normal)
    mid = LAST_PAINT["mid"]
    rough = np.zeros_like(h)
    metal = np.zeros_like(h)
    for i, nm in enumerate(MAT_IDS):
        r_, m_ = ROUGH_METAL.get(nm, (0.8, 0.0))
        rough[mid == i] = r_
        metal[mid == i] = m_
    occl = np.clip(0.35 + 0.65 * LAST_PAINT["ao"], 0, 1)
    if under_r is not None:
        rough, metal, occl = np.where(cover, rough, under_r), np.where(cover, metal, 0.0), np.where(cover, occl, 1.0)
    orm = np.stack([occl, rough, metal], axis=-1)
    oimg = _save(orm, "armor_orm", path_orm)
    return nimg, oimg


def paint_armor(maps, path, knight=False, under=None, cover=None, post=None, soften=0, cowl_rim=None):
    """Hand-painted-game metal from the baked maps: a base colour lit from above (the normal's z) and from
    the upper front, AO and cavities in a dark cool tone, convex edges in a bright highlight line, broad
    tonal variation and chips along the edges (metal), grain (leather).
    under/cover: paint onto another texture (the body's own skin): only the cover pixels get armour.
    soften: blur the normals the paint is lit by (no muscles showing through cloth and plate)."""
    import numpy as np
    P = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    if soften:
        N = _blur(N, soften)
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    ao = maps["ao"][..., 0]
    pt = maps["pt"][..., 0]
    mid = np.clip((maps["id"][..., 0] * 16).astype(np.int32), 0, len(MAT_IDS) - 1)
    res = P.shape[0]
    k = res / 4096

    def noise(f, seed):
        rng = np.random.default_rng(seed)
        acc = np.zeros(P.shape[:2], dtype=np.float32)
        for _ in range(6):
            d = rng.normal(size=3)
            d /= np.linalg.norm(d)
            acc += np.sin((P @ d) * f * rng.uniform(0.7, 1.4) + rng.uniform(0, 6.28))
        return acc / 6

    def noise_aniso(P_, f3, seed):
        rng = np.random.default_rng(seed)
        acc = np.zeros(P_.shape[:2], dtype=np.float32)
        Q = P_ * np.array(f3)
        for _ in range(8):
            d = rng.normal(size=3)
            d /= np.linalg.norm(d)
            acc += np.sin(Q @ d * rng.uniform(0.6, 1.5) + rng.uniform(0, 6.28))
        return acc / 8

    L = np.array([-0.3, -0.6, 0.75])
    L /= np.linalg.norm(L)
    light = np.clip((N @ L + 0.35) / 1.35, 0, 1)
    up = np.clip(N[..., 2] * 0.5 + 0.5, 0, 1)
    c = _blur(pt, max(1, int(2 * k))) - _blur(pt, max(2, int(10 * k)))
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    edge = np.clip(c, 0, 1) ** 0.8
    cav = np.clip(-c, 0, 1)
    occ = np.clip((ao - 0.2) / 0.8, 0, 1)
    broad = noise(9.0, 1)            # (big soft value shifts across a plate)
    fine = noise(60.0, 2) * 0.6 + noise(140.0, 3) * 0.4
    chips = np.clip((noise(90.0, 4) - 0.35) * 5, 0, 1) * np.clip(edge * 1.6 - 0.2, 0, 1)
    # painted metal: a faked reflection (the sky above the horizon light and cool, a bright band at the
    # horizon, the ground below dark and warm), one tone per facet, edges lit with a dark line inside them
    V = np.array([0.0, -1.0, 0.25])
    V /= np.linalg.norm(V)
    R = 2 * (N @ V)[..., None] * N - V
    e = R[..., 2]
    refl = np.interp(e, [-1, -0.3, -0.05, 0.06, 0.2, 0.45, 1.0], [0.42, 0.5, 0.62, 1.22, 1.04, 0.86, 0.95])
    band = np.exp(-((e - 0.08) / 0.1) ** 2)
    lzm = maps["lz"][..., 0] if "lz" in maps else np.full(P.shape[:2], 0.5, dtype=np.float32)
    bevm = np.clip((1 - maps["bev"][..., 0]) * 9, 0, 1) if "bev" in maps else np.zeros(P.shape[:2], dtype=np.float32)
    bevm = np.clip(_blur(bevm, max(2, int(6 * k))) * 1.5, 0, 1)        # (soft painted edges, not crisp lines)
    convex = np.clip((_blur(pt, max(1, int(3 * k))) - 0.5) * 30 + 0.5, 0, 1)
    col = np.zeros(P.shape, dtype=np.float32)
    height = np.zeros(P.shape[:2], dtype=np.float32)      # (for the normal map: painted relief)
    height += np.clip(bevm * convex, 0, 1) * -0.25 * 0     # (edges stay in the paint)
    for i, nm in enumerate(MAT_IDS):
        base, top, dark, hi, es, nz = [np.array(x, dtype=np.float32) if isinstance(x, tuple) else x for x in PAINT[nm]]
        m = mid == i
        if not m.any():
            continue
        t = (0.35 * up + 0.65 * light)[..., None]
        cc = base * (1 - t) * 0.8 + top * t                               # (painted light: dark below, light above)
        cc = cc * (1 + nz * broad[..., None] + nz * 0.5 * fine[..., None])
        sh = np.clip((1 - occ) * 1.1 + cav * 0.9, 0, 1)[..., None]
        cc = cc * (1 - sh) + dark * sh                                     # (crevices, shadowed areas)
        e = np.clip(edge * es, 0, 1)[..., None]
        cc = cc * (1 - e) + hi * e                                         # (the bright edge line)
        if nm in ("steel", "gold"):
            ch = chips[..., None]
            cc = cc * (1 - ch * 0.6) + dark * ch * 0.6                     # (chips and nicks on the edges)
        if nm in ("silver", "gold", "darksteel") and knight:
            # one clean painted sheet per plate: dark at its bottom to light at its top, a gentle flat tone per
            # facet from its angle to the light, a crisp bright line on the convex edges and a dark one in the
            # creases (the bevel mask), soft contact shadow, painted rivets
            mb = METAL[nm]
            base_, hi_, dark_ = [np.array(x, dtype=np.float32) for x in mb]
            g = np.clip(lzm, 0, 1) ** 0.85
            ftone = 0.92 + 0.14 * light
            cc = base_ * ((0.5 + 0.6 * g) * ftone * (1 + 0.025 * broad))[..., None]
            cc = cc + (hi_ - cc) * (0.18 * np.clip(g - 0.7, 0, 1) / 0.3)[..., None]        # (the lit top)
            sh = np.clip((1 - occ) * (0.7 if nm == "silver" else 0.4), 0, 0.6)[..., None]
            cc = cc * (1 - sh) + dark_ * sh
            ce = np.clip(bevm * convex * 1.1, 0, 0.7)[..., None]
            cc = cc * (1 - ce) + hi_ * ce
            cr = np.clip(bevm * (1 - convex) * (0.9 if nm == "silver" else 0.4), 0, 0.6)[..., None]
            cc = cc * (1 - cr) + dark_ * cr
            if nm == "darksteel":
                # engraved scrollwork: thin silver lines curling along the band, cut into the dark steel
                ax = np.abs(P[..., 0]) / 0.03
                az = np.arctan2(P[..., 2] - ARM_AXIS[0], P[..., 1] - ARM_AXIS[1]) * 2.2
                scroll = np.sin(az * 3.0 + 1.6 * np.sin(ax * 2.4 + az * 1.3)) + 0.55 * np.sin(ax * 5.0 - az * 2.0)
                line = np.clip(1 - np.abs(scroll) / 0.16, 0, 1)
                cc = cc * (1 - 0.8 * line[..., None]) + hi_ * 0.8 * line[..., None]
                height[m] -= (line * 0.35)[m]
            if RIVETS_PAINTED:
                small = [r_ for r_ in RIVETS_PAINTED if r_[2] < 0.007]
                big = [r_ for r_ in RIVETS_PAINTED if r_[2] >= 0.007]
                for lst, (b0, h0, d0) in ((small, (base_ * 0.85, hi_, dark_)),
                                          (big, (np.array((0.7, 0.42, 0.18)), np.array((1.0, 0.82, 0.5)),
                                                 np.array((0.25, 0.12, 0.04))))):
                    if not lst:
                        continue
                    rb, rl, rd = _paint_rivets(P, m, lst)
                    height[m] += (rb * 0.8 + rl * 0.4)[m]
                    cc = cc * (1 - 0.85 * rb[..., None]) + b0 * 0.85 * rb[..., None]
                    cc = cc * (1 - rd[..., None]) + d0 * rd[..., None]
                    cc = cc * (1 - rl[..., None]) + h0 * rl[..., None]
            if nm == "silver":
                sdk, slt = _scratches(P, N, m, n=35)
                height[m] -= (sdk * 0.25)[m]
                cc = cc * (1 - 0.25 * sdk[..., None]) + dark_ * 0.25 * sdk[..., None]
                cc = cc * (1 - 0.45 * slt[..., None]) + hi_ * 0.45 * slt[..., None]
        elif nm == "silver":
            # brush-like streaks along the limb (stretched noise), painted scratches with a lit edge
            streak = noise_aniso(P, (70.0, 70.0, 6.0), 5)
            cc = cc * (1 + 0.1 * streak[..., None])
            sdk, slt = _scratches(P, N, m)
            cc = cc * (1 - 0.5 * sdk[..., None]) + dark * 0.5 * sdk[..., None]
            cc = cc * (1 - 0.9 * slt[..., None]) + hi * 0.9 * slt[..., None]
        if nm == "bluecloth":
            # painted folds: soft vertical valleys, lit ridges
            fold = noise_aniso(P, (40.0, 40.0, 3.0), 7)
            cc = cc * (1 + 0.1 * fold[..., None])
        if nm == "quilt":
            # quilted padding: a diamond lattice of stitched seams, each diamond puffed up (lit in its middle)
            q = 1.0 / 0.04
            uu = (P[..., 0] * 0.7 + P[..., 1] * 0.7) * q
            vv = P[..., 2] * q * 0.8
            d1, d2 = uu + vv, uu - vv
            f1, f2 = d1 - np.floor(d1), d2 - np.floor(d2)
            puff = np.sin(np.pi * f1) * np.sin(np.pi * f2)
            seam = np.clip(1 - np.minimum(np.minimum(f1, 1 - f1), np.minimum(f2, 1 - f2)) / 0.05, 0, 1)
            cc = cc * (0.65 + 0.55 * puff)[..., None]
            cc = cc * (1 - 0.6 * seam[..., None]) + dark * 0.6 * seam[..., None]
            height[m] += (puff * 0.6 - seam * 0.3)[m]
        if nm == "mail":
            # scale mail on the arms (T-pose: the arm runs along x): rows of overlapping scales, each lit at
            # its top and dark at its lower rim
            ax = np.abs(P[..., 0])
            ang = np.arctan2(P[..., 2] - ARM_AXIS[0], P[..., 1] - ARM_AXIS[1])
            uu = ax / 0.011
            row = np.floor(uu)
            vv = ang * 0.055 / 0.011 + 0.5 * (row % 2)
            fu = uu - row
            fv = vv - np.floor(vv) - 0.5
            dd = np.sqrt((fv * 1.0) ** 2 + ((1 - fu) * 0.75) ** 2)
            scale = np.clip(1 - dd * 1.6, 0, 1)
            rim = np.clip((dd - 0.5) * 8, 0, 1)
            v_ = (0.45 + 0.6 * scale)[..., None]
            cc = cc * v_
            cc = cc * (1 - 0.7 * rim[..., None]) + dark * 0.7 * rim[..., None]
            height[m] += (scale * 0.7 - rim * 0.3)[m]
        col[m] = cc[m]
    if knight and "quilt" in MAT_IDS:       # (the painted cuirass on the torso's quilt)
        _paint_cuirass(P, light, occ, col, height, (mid == MAT_IDS.index("quilt")) & (P[..., 2] > TORSO_REF.get("zb", 9) - 0.2), N)
        cw = _paint_cowl(P, light, occ, col, height, (mid == MAT_IDS.index("quilt")) &
                         (P[..., 2] > TORSO_REF.get("neck_z", 9) - 0.2), cowl_rim)
        mid = np.where(cw, MAT_IDS.index("bluecloth"), mid)
    if post is not None:
        post(col, height)
    if under is not None:
        col = np.where(cover[..., None], col, under)
        height = np.where(cover, height, 0.0)
    col = np.clip(col, 0, 1)
    LAST_PAINT.update({"height": height, "mid": mid, "ao": occ})
    rgba = np.ones((res, res, 4), dtype=np.float32)
    rgba[..., :3] = col
    img = bpy.data.images.new("armor_painted", res, res, alpha=False)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()
    return img


def painted_material(ob, img, nimg=None, oimg=None):
    """One material for the whole set: the painted colour sheet (+ its normal and ORM maps), a little
    real light on it."""
    m = bpy.data.materials.new("armor_painted")
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 0.15
    bsdf.inputs["Roughness"].default_value = 0.6
    bsdf.inputs["Specular IOR Level"].default_value = 0.3
    if nimg is not None:
        nt_ = nt.nodes.new("ShaderNodeTexImage")
        nt_.image = nimg
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nt_.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    if oimg is not None:
        ot = nt.nodes.new("ShaderNodeTexImage")
        ot.image = oimg
        sep = nt.nodes.new("ShaderNodeSeparateColor")
        nt.links.new(ot.outputs["Color"], sep.inputs["Color"])
        nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
        nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    ob.data.materials.clear()
    ob.data.materials.append(m)


def paint_on_skin(fit, res, odir, st="painted", outfit=None):
    """The top armour and the leggings painted straight onto the downloaded body's own texture, on its own
    UVs: no armour mesh and no cut, so nothing can float or open. Painted: the breastplate and backplate,
    the blue cowl round the neck, the quilted gambeson under the plate, scale-mail sleeves to the wrists,
    quilted leggings to the ankles. The head, hands and feet keep their skin (gloves, boots, pauldrons and
    the belt are 3D pieces on top). Where each goes comes from the body's own bone weights and its bones'
    heights, so it fits any body on this skeleton."""
    import numpy as np
    b = fit.body
    me = b.data
    ARM_AXIS[:] = [fit.bone("upperarm_l").z, fit.bone("upperarm_l").y]
    _torso_ref(fit)
    imgs = _skin_images(me)
    me.uv_layers.active = next((u for u in me.uv_layers if u.active_render), me.uv_layers[0])
    print("[armor] skin textures", {k: v.name for k, v in imgs.items()}, "uv", me.uv_layers.active.name)
    under = _px(imgs["base"], res)[..., :3]
    under_n = _px(imgs["normal"], res)[..., :3] if "normal" in imgs else np.broadcast_to(
        np.array([0.5, 0.5, 1.0], dtype=np.float32), (res, res, 3))           # (no normal map: flat)
    under_r = _px(imgs["rough"], res)[..., 0] if "rough" in imgs else np.full((res, res), 0.6, dtype=np.float32)
    # which piece each vertex is on, from its own bone weights: R sleeve, G hand, B head (the cowl rises to
    # the jaw line, where the head's weight takes over from the neck's)
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "POINT")
    for w, a in zip(fit.w, att.data):
        a.color = (sum(x for g, x in w.items() if g.startswith(("upperarm_", "lowerarm_"))),
                   sum(x for g, x in w.items() if g.startswith(FINGERS)), w.get("Head", 0.0), 1.0)
    bpy.context.view_layer.update()
    maps = bake_maps(b, res, skip=("id", "lz", "bev"))
    for nm in ("rg", "matid"):                     # (bake-only data: not exported as vertex colours)
        if me.color_attributes.get(nm):
            me.color_attributes.remove(me.color_attributes[nm])
    P = maps["pos"][..., :3]
    Z = P[..., 2]
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    R, G, H = maps["rg"][..., 0], maps["rg"][..., 1], maps["rg"][..., 2]
    armw = R + G
    hand = (armw >= 0.5) & (G > R)
    sleeve = (armw >= 0.5) & (R >= G)
    hem, nz = TORSO_REF["hem"], TORSO_REF["neck_z"]
    cover = filled & (H < 0.5) & (Z < nz + 0.12) & (Z > hem) & ~hand
    if outfit:                                   # (a cloth outfit: art/models/cloth_paint.py)
        return _paint_cloth(fit, b, maps, res, odir, st, outfit, P, Z, R, G, H, filled, under, under_n, under_r)
    mid = np.where(sleeve, MAT_IDS.index("mail"), MAT_IDS.index("quilt"))
    maps["id"] = np.repeat(((mid + 0.5) / 16).astype(np.float32)[..., None], 4, axis=-1)
    # the skin next to the painted edges in their shadow (under the collar's top, the hems, the cuffs)
    near = np.maximum(np.clip(1 - (H - 0.5) / 0.15, 0, 1) * (H >= 0.5) * (Z < nz + 0.12),
                      np.clip(1 - (hem - Z) / 0.012, 0, 1) * (Z <= hem))
    near = np.maximum(near, hand * np.clip(1 - (G - R) / 0.35, 0, 1))
    under = under * (1 - 0.3 * near)[..., None]

    def hems(col, height):
        """The painted cloth's edges: a rolled hem at the ankles, the mail's rim at the shoulders and wrists."""
        pd = np.array(PAINT["quilt"][2], dtype=np.float32)
        ph = np.array(PAINT["quilt"][3], dtype=np.float32)
        leg = cover & ~sleeve
        band = leg & (Z < hem + 0.022)
        lit = np.clip(1 - np.abs(Z - (hem + 0.024)) / 0.003, 0, 1) * leg
        f = np.clip((Z - hem) / 0.022, 0, 1)
        col[band] = (col * (0.55 + 0.25 * f)[..., None] + pd * 0.2)[band]
        col[:] = col + (ph - col) * (0.35 * lit)[..., None]
        height[band] += 0.3
        md = np.array(PAINT["mail"][2], dtype=np.float32)
        rim = sleeve & cover & ((armw < 0.62) | (G > 0.32))          # (the shoulder seam, the cuff)
        k = (np.maximum(np.clip(1 - (armw - 0.5) / 0.12, 0, 1), np.clip((G - 0.32) / 0.12, 0, 1)) * rim)
        col[:] = col * (1 - 0.55 * k)[..., None] + md * (0.55 * k)[..., None]
    os.makedirs(odir, exist_ok=True)
    img = paint_armor(maps, os.path.join(odir, "%s_basecolor.png" % st), knight=True, under=under, cover=cover,
                      post=hems, soften=max(2, res // 512),
                      cowl_rim=np.clip(1 - np.abs(H - 0.43) / 0.05, 0, 1) * (Z > nz))
    nimg, oimg = detail_maps(os.path.join(odir, "%s_normal.png" % st), os.path.join(odir, "%s_orm.png" % st),
                             under_n=under_n, under_r=under_r, cover=cover)
    # the suit map, for projecting this suit onto other bodies: R painted relief, G where the suit is
    chest = cover & (sleeve | (Z > fit.bone("spine_01").z + 0.01))       # (the top: plates, cowl, shirt, sleeves)
    _save_mask(os.path.join(odir, "%s_mask.png" % st), chest, cover & ~chest)
    _png16(os.path.join(odir, "%s_suit.png" % st), np.stack([np.clip((LAST_PAINT["height"] + 1) / 4, 0, 1),
                                                           cover.astype(np.float32), np.zeros_like(Z)], axis=-1))
    painted_material(b, img, nimg, oimg)
    return b


def _paint_cloth(fit, b, maps, res, odir, st, outfit, P, Z, R, G, H, filled, under, under_n, under_r):
    """A cloth outfit (cloth_paint.OUTFITS) painted on the body's own texture; saved like the painted suit
    (with its suit map, so it projects onto other bodies too)."""
    import numpy as np
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import cloth_paint
    ref = {k: np.array(tuple(fit.bone(bn)), dtype=np.float32) for k, bn in
           (("sh", "upperarm_l"), ("el", "lowerarm_l"), ("wr", "hand_l"), ("hip", "thigh_l"), ("kn", "calf_l"),
            ("an", "foot_l"))}
    ref.update({"s1": fit.bone("spine_01").z, "s3": fit.bone("spine_03").z, "cy": TORSO_REF["cy"],
                "ncy": TORSO_REF["ncy"], "nr": TORSO_REF["nr"], "neck_z": TORSO_REF["neck_z"]})
    N = _blur(maps["nrm"][..., :3], max(2, res // 512))          # (soft light: no muscles through the cloth)
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    ao = maps["ao"][..., 0]
    col, height, cover, rough, chest, lcol, lhei, legs = cloth_paint.paint(outfit, P, N, ao, R, G, H, filled, ref)
    occ = np.clip((ao - 0.2) / 0.8, 0, 1)
    os.makedirs(odir, exist_ok=True)

    def piece(name, c, h, m, mask_r, mask_g):
        """One item's texture set (the game layers it on the body where its mask says)."""
        near = _blur(m.astype(np.float32), max(2, res // 1024)) * ~m           # (the skin's shadow at the edges)
        c = np.where(m[..., None], c, under * (1 - 0.35 * near)[..., None])
        rgba = np.ones((res, res, 4), dtype=np.float32)
        rgba[..., :3] = np.clip(c, 0, 1)
        im = bpy.data.images.new(name + "_basecolor", res, res, alpha=False)
        im.pixels.foreach_set(rgba.ravel())
        im.filepath_raw = os.path.join(odir, "%s_basecolor.png" % name)
        im.file_format = "PNG"
        im.save()
        nrm = np.where(m[..., None], _height_normal(h, 5.0), under_n)
        orm = np.where(m[..., None], np.stack([np.clip(0.35 + 0.65 * occ, 0, 1), rough, np.zeros_like(rough)], -1),
                       np.stack([np.ones_like(under_r), under_r, np.zeros_like(under_r)], axis=-1))
        ni = _save(nrm, name + "_normal", os.path.join(odir, "%s_normal.png" % name))
        oi = _save(orm, name + "_orm", os.path.join(odir, "%s_orm.png" % name))
        _save_mask(os.path.join(odir, "%s_mask.png" % name), mask_r, mask_g)
        return im, ni, oi
    img, nimg, oimg = piece(st + "_top", col, height, cover, chest, np.zeros_like(chest))     # (the top: worn over)
    piece(st + "_legs", lcol, lhei, legs, np.zeros_like(legs), legs)                         # (the leggings alone)
    _png16(os.path.join(odir, "%s_suit.png" % st), np.stack([np.clip((height + 1) / 4, 0, 1), cover.astype(np.float32),
                                                           np.zeros_like(Z)], axis=-1))
    # (the Blender preview shows the whole outfit: the top over the leggings)
    both = np.where(cover[..., None], col, np.where(legs[..., None], lcol, under))
    rgba = np.ones((res, res, 4), dtype=np.float32)
    rgba[..., :3] = np.clip(both, 0, 1)
    img = bpy.data.images.new(st + "_preview", res, res, alpha=False)
    img.pixels.foreach_set(rgba.ravel())
    painted_material(b, img, nimg, oimg)
    return b


def load_quat(name):
    """A downloaded Quaternius race model (assets/models/quaternius/<name>.glb, e.g. Elf_Male): the same
    skeleton as the base characters; returns as load_base (its body first)."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets", "models", "quaternius", name + ".glb"))
    objs = [o for o in bpy.data.objects if o not in before]
    for o in [o for o in objs if o.type == "MESH" and o.name.startswith("Icosphere")]:
        objs.remove(o)
        bpy.data.objects.remove(o)
    arm = next(o for o in objs if o.type == "ARMATURE")
    meshes = [o for o in objs if o.type == "MESH"]
    body = next(o for o in meshes if o.name.endswith("_Body"))
    return arm, [body], [o for o in meshes if o is not body]


def fit_to_skeleton(src_arm, src_body, tgt_arm):
    """A static copy of src_body moved onto tgt_arm's skeleton (same bone names): each vertex follows its bones
    from the source's rest pose to the target's, each bone stretched to the target bone's length; so the
    source body takes the target's proportions (its girth stays the source's)."""
    import numpy as np
    from mathutils import Matrix
    me = src_body.data
    names = {g.index: g.name for g in src_body.vertex_groups}
    X = {}
    for b in src_arm.data.bones:
        t = tgt_arm.data.bones.get(b.name)
        if t is None:
            continue
        r = min(max(t.length / max(b.length, 1e-5), 0.6), 1.8)
        X[b.name] = np.array((tgt_arm.matrix_world @ t.matrix_local) @ Matrix.Diagonal((1.0, r, 1.0, 1.0)) @
                             (src_arm.matrix_world @ b.matrix_local).inverted())
    co = np.array([tuple(src_body.matrix_world @ v.co) for v in me.vertices])
    co4 = np.c_[co, np.ones(len(co))]
    per = {}
    for v in me.vertices:
        for g in v.groups:
            nm = names.get(g.group)
            if nm in X and g.weight > 0:
                per.setdefault(nm, []).append((v.index, g.weight))
    out, tot = np.zeros_like(co), np.zeros(len(co))
    for nm, lst in per.items():
        idx = np.array([i for i, _ in lst])
        w = np.array([x for _, x in lst])
        out[idx] += (co4[idx] @ X[nm].T)[:, :3] * w[:, None]
        tot[idx] += w
    ok = tot > 1e-6
    out[ok] /= tot[ok, None]
    out[~ok] = co[~ok]
    m2 = me.copy()
    m2.vertices.foreach_set("co", out.astype(np.float32).ravel())
    m2.update()
    ob = bpy.data.objects.new("SuitSource", m2)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def transfer_pieces(src_arm, src_body, tgt_arm, tgt_body, res, odir, pieces, suit_path):
    """The same painted outfit pieces on another body (an elf from the race kit): the master body they were
    painted on is fitted onto the target's skeleton (fit_to_skeleton), then each piece's colour, ORM and slot
    mask, and the outfit's relief (its suit map), are baked onto the target's own UVs: each texel takes the
    nearest master surface along its normal (stretched to fit); texels the rays miss take the nearest point.
    pieces: [(master path prefix, output name)]; writes <odir>/<name>_{basecolor,normal,orm,mask}.png, the
    target's own skin wherever a piece is not."""
    import numpy as np
    src = fit_to_skeleton(src_arm, src_body, tgt_arm)
    fit = Fit(tgt_arm, tgt_body)
    ds = sorted((fit.bvh.find_nearest(v.co)[0] - v.co).length for v in src.data.vertices)
    print("[armor] fit: master to target surface, median %.3f m, 95%% %.3f m" % (ds[len(ds) // 2], ds[int(len(ds) * 0.95)]))
    jobs = {"suit": suit_path}
    for i, (prefix, _) in enumerate(pieces):
        for k in ("basecolor", "orm", "mask"):
            jobs["%d_%s" % (i, k)] = prefix + "_%s.png" % k
    maps = {}
    for k, path in jobs.items():
        im = bpy.data.images.load(path)
        im.colorspace_settings.name = "Non-Color"          # (raw values through the bake)
        maps[k] = im
    sm = bpy.data.materials.new("suit_src")
    sm.use_nodes = True
    nt = sm.node_tree
    nt.nodes.clear()
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], nt.nodes.new("ShaderNodeOutputMaterial").inputs["Surface"])
    tx = nt.nodes.new("ShaderNodeTexImage")
    uvn = nt.nodes.new("ShaderNodeUVMap")
    uvn.uv_map = next((u for u in src.data.uv_layers if u.active_render), src.data.uv_layers[0]).name
    nt.links.new(uvn.outputs["UV"], tx.inputs["Vector"])
    nt.links.new(tx.outputs["Color"], em.inputs["Color"])
    src.data.materials.clear()
    src.data.materials.append(sm)
    me = tgt_body.data
    me.uv_layers.active = next((u for u in me.uv_layers if u.active_render), me.uv_layers[0])
    imgs = _skin_images(me)
    under = _px(imgs["base"], res)[..., :3]
    under_n = _px(imgs["normal"], res)[..., :3] if "normal" in imgs else np.broadcast_to(
        np.array([0.5, 0.5, 1.0], dtype=np.float32), (res, res, 3))
    under_r = _px(imgs["rough"], res)[..., 0] if "rough" in imgs else np.full((res, res), 0.6, dtype=np.float32)
    dm = bpy.data.materials.new("suit_dst")
    dm.use_nodes = True
    dn = dm.node_tree.nodes.new("ShaderNodeTexImage")
    dm.node_tree.nodes.active = dn
    orig = [s_.material for s_ in tgt_body.material_slots]
    for s_ in tgt_body.material_slots:
        s_.material = dm
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.samples = 1
    scn.cycles.device = "CPU"
    bpy.context.view_layer.update()
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    src.select_set(True)
    tgt_body.select_set(True)
    bpy.context.view_layer.objects.active = tgt_body
    got = {}
    for k, im in maps.items():
        tx.image = im
        dst = bpy.data.images.new("xfer_" + k, res, res, alpha=True, float_buffer=True)
        dst.generated_color = (0, 0, 0, 0)
        dn.image = dst
        bpy.ops.object.bake(type="EMIT", use_selected_to_active=True, cage_extrusion=0.05, max_ray_distance=0.12,
                            margin=8, use_clear=True)
        a = np.empty(res * res * 4, dtype=np.float32)
        dst.pixels.foreach_get(a)
        got[k] = a.reshape(res, res, 4)
        bpy.data.images.remove(dst)
    print("[armor] transferred %d maps" % len(got))
    for s_, m in zip(tgt_body.material_slots, orig):
        s_.material = m
    # texels the rays missed (where the target's legs sit closer together than the master's...): the nearest
    # point on the fitted master instead (one lookup per texel, then every map sampled there)
    hit = got["suit"][..., 3] > 0.5
    tpos = bake_maps(tgt_body, res, skip=("nrm", "pt", "id", "lz", "bev", "ao", "rg"))["pos"]
    if me.color_attributes.get("matid"):
        me.color_attributes.remove(me.color_attributes["matid"])
    miss = np.nonzero((tpos[..., 3] > 0.5) & ~hit)
    if miss[0].size:
        from mathutils.bvhtree import BVHTree
        from mathutils.geometry import barycentric_transform
        sbm = bmesh.new()
        sbm.from_mesh(src.data)
        bmesh.ops.triangulate(sbm, faces=sbm.faces[:])
        sbm.faces.ensure_lookup_table()
        uvl = sbm.loops.layers.uv[uvn.uv_map]
        bvh = BVHTree.FromBMesh(sbm)
        U = np.zeros(miss[0].size, np.float32)
        V = np.zeros(miss[0].size, np.float32)
        for n, (y, x) in enumerate(zip(*miss)):
            loc, _, fi, _ = bvh.find_nearest(Vector(tpos[y, x, :3].tolist()))
            if loc is None:
                continue
            ls = sbm.faces[fi].loops
            uv = barycentric_transform(loc, ls[0].vert.co, ls[1].vert.co, ls[2].vert.co,
                                       ls[0][uvl].uv.to_3d(), ls[1][uvl].uv.to_3d(), ls[2][uvl].uv.to_3d())
            U[n], V[n] = uv.x, uv.y
        for k, im in maps.items():
            w_, h_ = im.size
            a = np.empty(w_ * h_ * 4, dtype=np.float32)
            im.pixels.foreach_get(a)
            a = a.reshape(h_, w_, 4)
            got[k][miss] = a[np.clip((V * h_).astype(np.int64), 0, h_ - 1), np.clip((U * w_).astype(np.int64), 0, w_ - 1)]
        got["suit"][miss[0], miss[1], 3] = 1.0
        print("[armor] filled %d missed texels from the nearest master surface" % miss[0].size)
    bpy.data.objects.remove(src)
    occl_skin = np.stack([np.ones_like(under_r), under_r, np.zeros_like(under_r)], axis=-1)
    os.makedirs(odir, exist_ok=True)
    out = None
    for i, (_, name) in enumerate(pieces):
        mask = got["%d_mask" % i][..., :3]
        cover = (mask[..., 0] > 0.5) | (mask[..., 1] > 0.5)
        near = _blur(cover.astype(np.float32), max(2, res // 1024)) * ~cover
        col = np.where(cover[..., None], got["%d_basecolor" % i][..., :3], under * (1 - 0.35 * near)[..., None])
        height = np.where(cover, got["suit"][..., 0] * 4 - 1, 0.0)
        nrm = np.where(cover[..., None], _height_normal(height, 5.0), under_n)
        orm = np.where(cover[..., None], got["%d_orm" % i][..., :3], occl_skin)
        rgba = np.ones((res, res, 4), dtype=np.float32)
        rgba[..., :3] = np.clip(col, 0, 1)
        img = bpy.data.images.new(name + "_basecolor", res, res, alpha=False)
        img.pixels.foreach_set(rgba.ravel())
        img.filepath_raw = os.path.join(odir, "%s_basecolor.png" % name)
        img.file_format = "PNG"
        img.save()
        nimg = _save(nrm, name + "_normal", os.path.join(odir, "%s_normal.png" % name))
        oimg = _save(orm, name + "_orm", os.path.join(odir, "%s_orm.png" % name))
        _save(np.clip(mask, 0, 1) * np.array([1, 1, 0], np.float32), name + "_mask", os.path.join(odir, "%s_mask.png" % name))
        print("[armor] %s: covers %.1f%% of the texture" % (name, 100 * cover.mean()))
        out = (img, nimg, oimg)
    if out is not None:
        painted_material(tgt_body, *out)
    return tgt_body


def export_outfit(path, arm, objs):
    """The character as Godot loads it: the skeleton, the head, hair and eyes, and the outfit's slot meshes."""
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        if o.name in bpy.data.objects:
            o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_skins=True,
                              export_animations=False, export_apply=False)
    print("[armor] exported", path)


def lower_arms(deg=65):
    """Pose the arms hanging (about a game idle) for previews: pauldrons are made to be seen that way."""
    from mathutils import Quaternion
    arm = next((o for o in bpy.context.scene.objects if o.type == "ARMATURE"), None)
    if arm is None:
        return
    from mathutils import Matrix
    for s, sgn in (("l", 1), ("r", -1)):          # (about the front-back axis through the shoulder joint)
        pb = arm.pose.bones.get("upperarm_" + s)
        if pb is None:
            continue
        h = pb.bone.head_local
        R = Matrix.Translation(h) @ Matrix.Rotation(math.radians(deg) * sgn, 4, "Y") @ Matrix.Translation(-h)
        pb.matrix = R @ pb.bone.matrix_local
        bpy.context.view_layer.update()
    bpy.context.view_layer.update()


def preview(path, focus_z=None):
    scn = bpy.context.scene
    lower_arms()
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = scn.render.resolution_y = 900
    w = bpy.data.worlds.new("w")
    scn.world = w
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.42, 0.43, 0.46, 1)
    bg.inputs[1].default_value = 0.7
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.0
    sun.data.angle = math.radians(10)
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scn.collection.objects.link(sun)
    cd = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    zs = [(o.matrix_world @ v.co).z for o in scn.objects if o.type == "MESH" for v in o.data.vertices]
    top = max(zs)
    for nm, tgt, dist, lens, az in (("full", top * 0.52, 4.2, 50, 0), ("full34", top * 0.52, 4.2, 50, 35),
                                    ("back", top * 0.52, 4.2, 50, 180),
                                    ("face", top - 0.14, 1.1, 85, 0), ("face34", top - 0.14, 1.1, 85, 35),
                                    ("shoulder", top - 0.36, 1.5, 70, 55), ("legs", 0.45, 2.2, 60, 30)):
        a = math.radians(az)
        cam.location = (dist * math.sin(a), -dist * math.cos(a), tgt)
        if nm == "shoulder":
            cam.location = Vector((0.22, 0, tgt)) + Vector((math.sin(a), -math.cos(a), 0.25)) * dist
        aim = Vector((0.22 if nm == "shoulder" else 0.0, 0, tgt))
        cam.rotation_euler = (aim - Vector(cam.location)).to_track_quat("-Z", "Y").to_euler()
        cd.lens = lens
        scn.render.filepath = path % nm
        bpy.ops.render.render(write_still=True)


def main():
    a = args()
    reset()
    sex = a.get("sex", "Male")
    race = a.get("race", "human")
    qbase = a.get("base")        # (a downloaded race model: assets/models/quaternius/<base>.glb, e.g. Elf_Male)
    if qbase:
        arm, body, extra = load_quat(qbase)
    elif race == "human":        # (the downloaded base characters)
        arm, body, extra = load_base(sex=sex, hair=a.get("hair", "SimpleParted" if sex == "Male" else "Long"),
                                     beard=a.get("beard", "1" if sex == "Male" else "0") == "1")
        tint_hair(extra + [o for o in body if o.name.startswith("Eyebrows")], (0.2, 0.11, 0.05))
    else:                        # (one of our generated races)
        arm, body, extra = load_race(race)
    tag = qbase.lower() if qbase else sex.lower() if race == "human" else race
    outfit = a.get("outfit") if a.get("set") == "cloth" else None      # (set=cloth outfit=arcanist|ranger|acolyte)
    if outfit:
        tag = outfit + "_" + tag
    global RIVETS_PAINTED
    sets = {"plate": plate_set, "test_legs": faceted_legs, "knight": faceted_set, "top": top_set}
    if a.get("set", "knight") != "plate":
        RIVETS_PAINTED = []      # (the faceted, painted sets: rivets go in the texture)
    if a.get("set", "knight") in ("painted", "cloth") and qbase:     # (a master projected onto another body)
        src_sex = a.get("from", "Female" if "female" in qbase.lower() else "Male")
        sarm, sbody, sextra = load_base(sex=src_sex, hair=None, beard=False)
        sb = next(o for o in sbody if o.name.lower().startswith("superhero"))
        odir = os.path.join(ROOT, "assets", "chars", "cloth" if outfit else "painted")
        src = os.path.join(odir, "%s_%s" % (outfit or "painted", src_sex.lower()))
        if outfit:     # (the top and the leggings, each its own set)
            pieces = [(src + "_top", "%s_%s_top" % (outfit, qbase.lower())), (src + "_legs", "%s_%s_legs" % (outfit, qbase.lower()))]
        else:          # (the Emberguard set: one set, split by its mask)
            pieces = [(src, "painted_" + qbase.lower())]
        transfer_pieces(sarm, sb, arm, body[0], int(a.get("res", ARMOR_TEX_RES)), odir, pieces, src + "_suit.png")
        for o in sbody + sextra + [sarm]:
            bpy.data.objects.remove(o)
        if a.get("export", "1") == "1":
            export_outfit(os.path.join(odir, "painted_%s.glb" % tag), arm, body + extra)
    elif a.get("set", "knight") in ("painted", "cloth"):      # (painted on the body itself: no armour mesh)
        b = next(o for o in body if o.name.lower().startswith(("superhero", "body")))
        odir = os.path.join(ROOT, "assets", "chars", "cloth" if outfit else "painted")
        print("[armor] upperarm_l", tuple(round(c, 3) for c in arm.data.bones["upperarm_l"].head_local),
              tuple(round(c, 3) for c in arm.data.bones["upperarm_l"].tail_local))
        st = tag if outfit else "painted_" + tag
        paint_on_skin(Fit(arm, b), int(a.get("res", ARMOR_TEX_RES)), odir, st, outfit)
        if a.get("export", "1") == "1":
            export_outfit(os.path.join(odir, "%s.glb" % st), arm, body + extra)
    elif a.get("set", "knight") in sets:
        b = next(o for o in body if o.name.lower().startswith("superhero"))
        pieces = sets[a.get("set", "knight")](Fit(arm, b))
        print("[armor] pieces", len(pieces), sum(len(p.data.polygons) for p in pieces), "faces")
        if a.get("paint", "1") == "1":
            armor = join_pieces(pieces)
            unwrap(armor)
            maps = bake_maps(armor, int(a.get("res", ARMOR_TEX_RES)))
            st = a.get("set", "knight")
            odir = os.path.join(ROOT, "assets", "chars", st)
            img = paint_armor(maps, os.path.join(odir, "%s_basecolor.png" % st), knight=st != "plate")
            nimg, oimg = detail_maps(os.path.join(odir, "%s_normal.png" % st), os.path.join(odir, "%s_orm.png" % st))
            painted_material(armor, img, nimg, oimg)
            parts = split_slots(armor, st.capitalize())
            if st != "plate" and COVERS:
                # (the body stays wherever no body-hugging piece covers it: no see-through seams)
                cut_body(b, COVERS)
            else:
                head_only(b)
            for o in [o for o in body if o.name.startswith(("Eyes", "Eyebrows"))] + extra + parts + [b]:
                pass
            if a.get("export", "1") == "1":
                export_outfit(os.path.join(odir, "%s_%s.glb" % (st, sex.lower())), arm, [b] + parts + extra +
                              [o for o in body if o is not b])
    out = a.get("out", os.path.join(ROOT, "art", "out"))
    preview(os.path.join(out, "armor_%s_%s_" % (a.get("set", "knight"), tag) + "%s.png"))


if __name__ == "__main__":
    main()
