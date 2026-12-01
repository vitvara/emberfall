"""Belt (waist slot): the character's own skin RAISED into a plate girdle (the user, 2026-11-30: "don't do
another model, just modify the character to raise the surface to make a belt"; solid armour "a bump from the
model"). The boots' recipe (art/models/boots.py): a surface cut from the base body, welded, subdivided,
inflated off the skin, its edges ON the skin, skinned with the body's own weights (it moves exactly as the
skin under it: nothing pokes through, nothing floats), fitted onto every body by bones (same vertices, same
UVs: one texture per item fits every body).

Four things on it (WoW references, 2026-11-30: a plate girdle with a round lion buckle, a chevron plate down
the front, framed tassets over the hips):
  - the BAND round the waist (a raised frame along its top and foot) and the BUCKLE (a domed disc);
  - a FRONT and a BACK plate under it, pointed (chevrons);
  - two SIDE plates (tassets) over the hips, flaring out toward their foot.
Each is a region of the body's surface, outlined analytically (regions()); its thickness, frames and dome are
offsets off the skin. The painter reads the same regions back off the baked positions.

    blender -b --python art/models/belt.py -- [items=a,b] [res=1024] [out=<preview dir>] [bodies=male,...]

Writes assets/chars/belt/: belt_<body>.glb, <item>_{basecolor,normal,orm}.png. No hide mask (the belt stands
off the skin, its edges on it).
Review in the game: scripts/visuals/dev/piece_sheet.gd --waist=<item> --view=waist.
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
import pauldrons as P

MESH = "belt"
ITEMS = ["warrior", "emberguard", "ranger", "arcanist", "acolyte"]
NAMES = ["band", "side_l", "side_r", "buckle"]     # (the skin's raised regions; the front and back are modelled)
SCALE = {"male": 1.0, "female": 0.9, "elf_male": 0.93, "elf_female": 0.86}

# the shapes on the base male (metres)
BAND = (0.038, 0.138)            # (the band's foot and top above the pelvis joint: worn high on the waist,
                                 # the user, 2026-11-30: "make the character wear it more top")
# the front and back plates: MODELLED (the user, 2026-11-30: "for front and back plate you can model and
# attach to belt"), thick framed plates (pauldrons.Plate) hanging from under the band between the legs, each
# on a hinge bone (flap_f, flap_b) the game swings out of the thighs' way (FlapHinge). W width at the top,
# nar (narrower at the foot), Lc / Ls length at the middle / sides (pointed: a chevron), keel (a crease down
# the middle), curve (wrapping back round the legs), lean (the foot out), thick.
FRONT = {"W": 0.27, "nar": 0.32, "Lc": 0.44, "Ls": 0.26, "keel": 0.013, "curve": 2.4, "lean": 0.05,
         "thick": 0.022, "sg": -1.0}
BACK = {"W": 0.29, "nar": 0.25, "Lc": 0.48, "Ls": 0.32, "keel": 0.01, "curve": 2.2, "lean": 0.08,
        "thick": 0.022, "sg": 1.0}
# (wider: the user, 2026-11-30, "slightly wider"; lengths doubled: the user, 2026-11-30, "front plate, back plate and side plate much longer, times two")
TUCK = 0.022                     # (a plate's top up under the band)
GAP = 0.009
SIDE = {"phic": math.radians(30), "phi": math.radians(42), "L": 0.4, "round": 0.12, "R": 0.11}
DIAMOND = (0.05, 0.072)          # (the buckle: a diamond's half-width and half-height; the user, 2026-11-30:
                                 # "I hate that circle, make it a diamond shape")
# heights off the skin: band, tassets (+ flare toward the foot); the frames' ridge; the buckle's peak
H_BAND, H_SIDE, H_FLARE = 0.024, 0.03, 0.035     # (the user, 2026-11-30, of the tassets: "much more thicker")
RIM_H, RIM_IN, RIM_W = 0.009, 0.009, 0.0055
DOME, BUCKLE_RIM = 0.026, 0.006
RAMP = 0.006                     # (an edge rises from the skin to full height over this)
FW = 0.016                       # (a painted frame's width: over the raised rim)


def sm(a, b, x):
    import numpy as np
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ one body's frame and regions

class Frame:
    def __init__(self, fit, key="male"):
        pel = fit.bone("pelvis")
        th = fit.bone("thigh_l")
        self.s = SCALE[key]
        self.yc = pel.y
        self.z0, self.z1 = pel.z + BAND[0], pel.z + BAND[1]
        self.zc = 0.5 * (self.z0 + self.z1)
        self.ztop = self.z0 + TUCK * self.s           # (the plates' tops)
        self.tx, self.ty = abs(th.x), th.y
        self.fy = self.yc - 0.08                     # (the plates' offsets: place() pushes them clear)
        self.by = self.yc + 0.08


def _chev(fr, F, X, Z):
    """A chevron plate's outline in (X, Z): signed distance (metres, > 0 inside), metres down from its top."""
    import numpy as np
    s = fr.s
    W, Lc, Ls = F["W"] * s, F["Lc"] * s, F["Ls"] * s
    hw = 0.5 * W * (1 - F["nar"] * np.clip((fr.ztop - Z) / Lc, 0, 1))
    zb = fr.ztop - (Ls + (Lc - Ls) * np.clip(1 - np.abs(X) / (0.5 * W), 0, 1) ** 1.15)
    return np.minimum(np.minimum(hw - np.abs(X), (Z - zb) * 0.9), fr.ztop - Z), fr.ztop - Z


def regions(fr, X, Y, Z):
    """Per point: each region's signed distance to its outline (metres, > 0 inside), and (for the painter)
    its own 2D coordinates: u down (or round the band), v across (or up the band)."""
    import numpy as np
    X, Y, Z = (np.asarray(a, np.float64) for a in (X, Y, Z))
    z0, z1 = fr.z0, fr.z1
    out = {}
    out["band"] = (np.minimum(Z - z0, z1 - Z), np.arctan2(X, -(Y - fr.yc)) * 0.16, Z - z0)
    # the buckle: a diamond on the band's front (q < 1 inside)
    q = np.abs(X) / DIAMOND[0] + np.abs(Z - fr.zc) / DIAMOND[1]
    out["buckle"] = (np.where(Y < fr.yc, (1 - q) * 0.6 * DIAMOND[0], -1.0), q, X)
    # the modelled front and back plates (for the painter)
    for nm, F in (("front", FRONT), ("back", BACK)):
        d, u = _chev(fr, F, X, Z)
        out[nm] = (np.where(F["sg"] * (Y - fr.yc) > 0, d, -1.0), u, X)
    # the tassets over the hips: round each thigh joint's vertical axis, centred toward the front
    for nm, sx in (("side_l", 1.0), ("side_r", -1.0)):
        ph = np.arctan2(-(Y - fr.ty), sx * X - fr.tx)
        t = (ph - SIDE["phic"]) / SIDE["phi"]
        L = SIDE["L"] * (1 + SIDE["round"] * (1 - np.clip(t * t, 0, 1)))
        d = np.minimum(np.minimum((1 - np.abs(t)) * SIDE["phi"] * SIDE["R"], Z - (z0 - L)), z0 + 0.02 - Z)
        d = np.where(sx * X > fr.tx - 0.035, d, -1.0)
        out[nm] = (d, z0 - Z, t * SIDE["phi"] * SIDE["R"])
    return out, out["buckle"][1]


def union(R):
    import numpy as np
    return np.max(np.stack([R[nm][0] for nm in NAMES]), axis=0)


def height(fr, R, q):
    """How far off the skin the belt stands at each point (before its frames and buckle): thick, the
    tassets flaring toward their foot, rising from the skin at its outline."""
    import numpy as np
    du = union(R)
    fl = np.clip(R["side_l"][1] / SIDE["L"], 0, 1)             # (down the tasset)
    h = np.where((R["band"][0] > 0) | (R["buckle"][0] > 0), H_BAND, H_SIDE + H_FLARE * fl)
    return h * sm(0.0, RAMP, du)


def ridges(fr, R, q):
    """The raised frames along each piece's edges, and the buckle: a four-faceted diamond (a pyramid), a
    raised rim round it."""
    import numpy as np
    g = lambda x: np.exp(-(x / RIM_W) ** 2)
    db = R["band"][0]
    r = np.where(db > -0.004, RIM_H * g(db - RIM_IN), 0.0)
    for nm in ("side_l", "side_r"):
        d = R[nm][0]
        r = np.maximum(r, np.where((d > 0) & (db < 0), RIM_H * 0.85 * g(d - RIM_IN), 0.0))
    inb = (q < 1.0) & (R["buckle"][0] > -1.0)
    peak = np.where(inb, DOME * np.clip((1 - q) / 0.82, 0, 1) ** 0.9 * (q < 0.82) +
                    BUCKLE_RIM * np.exp(-((q - 0.9) / 0.06) ** 2), 0.0)
    return np.where(inb, np.maximum(peak, 0.4 * r), r) + np.where(inb, 0.004, 0.0)


# ------------------------------------------------------------------ the template (on the base male)

def _nearest(fit, p):
    hit, n, _, _ = fit.bvh.find_nearest(p)
    return hit, n


def _ud(fr, P_):
    return union(regions(fr, P_[:, 0], P_[:, 1], P_[:, 2])[0])


def _snap_edge(bm, fit, fr, its=6):
    """The open edge onto the outline (union = 0), on the skin, evened out along itself."""
    import numpy as np
    edge = [v for v in bm.verts if v.is_boundary]
    for _ in range(its):
        P_ = np.array([v.co for v in edge])
        d = _ud(fr, P_)
        h = 0.002
        gr = []
        for ax in range(3):
            Q = P_.copy()
            Q[:, ax] += h
            gr.append((_ud(fr, Q) - d) / h)
        gr = np.stack(gr, -1)
        step = np.clip(-(d / np.maximum((gr ** 2).sum(-1), 1e-6))[:, None] * gr, -0.02, 0.02)
        for v, s_ in zip(edge, step):
            hit, _ = _nearest(fit, v.co + Vector(s_))
            if hit is not None:
                v.co = hit
        new = {}
        for v in edge:
            nb = [e.other_vert(v) for e in v.link_edges if e.is_boundary]
            if len(nb) == 2:
                new[v] = (v.co * 2 + nb[0].co + nb[1].co) / 4
        for v, p in new.items():
            hit, _ = _nearest(fit, p)
            v.co = hit if hit is not None else p


def _largest_piece(bm):
    bm.verts.ensure_lookup_table()
    seen, comps = set(), []
    for v in bm.verts:
        if v in seen:
            continue
        st, comp = [v], []
        seen.add(v)
        while st:
            u = st.pop()
            comp.append(u)
            for e in u.link_edges:
                o = e.other_vert(u)
                if o not in seen:
                    seen.add(o)
                    st.append(o)
        comps.append(comp)
    comps.sort(key=len)
    for comp in comps[:-1]:
        bmesh.ops.delete(bm, geom=comp, context="VERTS")


def template(fit, fr):
    """The belt on the template body: its regions of the skin, welded, subdivided, the edge on the outline,
    inflated (smoothed over hollows, pushed off the skin to height()), then its frames and buckle raised."""
    import numpy as np
    bm = bmesh.new()
    bm.from_mesh(fit.body.data)
    bm.transform(fit.body.matrix_world)
    for lay in list(bm.verts.layers.deform.values()):
        bm.verts.layers.deform.remove(lay)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bm.verts.ensure_lookup_table()
    d = _ud(fr, np.array([v.co for v in bm.verts]))
    ok = {v: d[i] > -0.03 for i, v in enumerate(bm.verts)}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if not all(ok[v] for v in f.verts)], context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    for _ in range(2):
        bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1, use_grid_fill=True)
        for v in bm.verts:
            hit, _ = _nearest(fit, v.co)
            if hit is not None:
                v.co = hit
    bm.verts.ensure_lookup_table()
    d = _ud(fr, np.array([v.co for v in bm.verts]))
    keep = {v: d[i] > -0.003 for i, v in enumerate(bm.verts)}
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if sum(keep[v] for v in f.verts) < len(f.verts) - 1],
                     context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    _largest_piece(bm)
    _snap_edge(bm, fit, fr)
    # inflate: smoothed (bridging the hollows), every inner point pushed to its height off the skin
    inner = [v for v in bm.verts if not v.is_boundary]
    for _ in range(40):
        bmesh.ops.smooth_vert(bm, verts=inner, factor=0.5, use_axis_x=True, use_axis_y=True, use_axis_z=True)
        P_ = np.array([v.co for v in inner])
        R, rr = regions(fr, P_[:, 0], P_[:, 1], P_[:, 2])
        H = height(fr, R, rr)
        for v, h in zip(inner, H):
            hit, n = _nearest(fit, v.co)
            if hit is None:
                continue
            cur = (v.co - hit).dot(n)
            if cur < h or cur > h + 0.006:
                v.co += n * ((h if cur < h else h + 0.006) - cur)
    bm.normal_update()
    P_ = np.array([v.co for v in bm.verts])
    R, rr = regions(fr, P_[:, 0], P_[:, 1], P_[:, 2])
    for v, r in zip(bm.verts, ridges(fr, R, rr)):
        if not v.is_boundary and r > 1e-5:
            v.co += v.normal * r
    # the modelled front and back plates, after the skin's vertices (same order on every body; the skin
    # written out and read back first: a bmesh refills its deleted slots, so new vertices wouldn't come last)
    tmp = bpy.data.meshes.new("tmp")
    bm.to_mesh(tmp)
    bm.free()
    bm = bmesh.new()
    bm.from_mesh(tmp)
    bpy.data.meshes.remove(tmp)
    fr.n_skin = len(bm.verts)
    for pc in PLATES:
        pc.define(fr)
    place_plates(fr, fit)
    pts = plate_points(fr)
    vs = [bm.verts.new(p) for p in pts]
    off = 0
    pf = []
    for pc in PLATES:
        dummy = {nm: (0.0, 0.0, 1.0) for nm, *_ in pc.islands()}
        for fv, _ in pc.faces(off, dummy):
            f = bm.faces.new([vs[i] for i in fv])
            f.material_index = 1
            pf.append(f)
        off += pc.n
    bmesh.ops.recalc_face_normals(bm, faces=pf)      # (closed shells: every face turned outward; the game culls)
    me = bpy.data.meshes.new("Belt_t")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Belt_t", me)
    bpy.context.scene.collection.objects.link(ob)
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(40))
    while me.uv_layers:                  # (the body's own UV maps and colours came along: not the belt's)
        me.uv_layers.remove(me.uv_layers[0])
    for ca in list(me.color_attributes):
        me.color_attributes.remove(ca)
    me.uv_layers.new(name="UVMap")
    me.materials.append(K.material("darksteel", (0.25, 0.27, 0.32), rough=0.5))
    me.materials.append(K.material("gold", (0.8, 0.6, 0.2), rough=0.5))
    _plate_attr(ob, fr)
    print("[belt] template: %d skin verts, %d in all, %d faces" % (fr.n_skin, len(me.vertices), len(me.polygons)))
    return ob


# ------------------------------------------------------------------ the modelled front and back plates

def plate_S(F):
    """A plate hanging from under the band. a: 0 its top (up under the band) .. 1 its foot; b: 0 right .. 1
    left. Narrowing down, pointed at the middle (a chevron), a keel down its middle, curving back round the
    legs at its sides, its foot leaning out."""
    sg = F["sg"]

    def S(fr, a, b):
        s = fr.s
        t = 2 * b - 1
        W = F["W"] * s * (1 - F["nar"] * a)
        L = (F["Ls"] + (F["Lc"] - F["Ls"]) * (1 - abs(t)) ** 1.15) * s
        z = fr.ztop - a * L
        x = t * W / 2
        y0 = fr.fy if sg < 0 else fr.by
        y = y0 - sg * F["curve"] * x * x / s + sg * F["lean"] * (fr.ztop - z)
        y += sg * F["keel"] * s * math.exp(-abs(x) / (0.03 * s)) * float(sm(0.0, 0.5, a))
        return Vector((x, y, z))
    return S


def plate_in(F):
    return lambda fr, p: Vector((0.0, p.y - F["sg"] * 0.3, p.z))


PLATES = [P.Plate("front", plate_S(FRONT), plate_in(FRONT), bone="flap_f", thick=FRONT["thick"]),
          P.Plate("back", plate_S(BACK), plate_in(BACK), bone="flap_b", thick=BACK["thick"])]


def place_plates(fr, fit):
    """Each plate pushed forward (back) as one rigid piece until its lining clears the skin by GAP."""
    for pc, attr, sg in ((PLATES[0], "fy", -1.0), (PLATES[1], "by", 1.0)):
        setattr(fr, attr, fr.yc)
        for _ in range(300):
            d = min(P._clear(fit.bvh, p) for p in P._coarse(pc, fr, n=16))
            if d >= GAP - 1e-4:
                break
            setattr(fr, attr, getattr(fr, attr) + sg * max(GAP - d, 0.001))
    print("[belt]   plates: front y %.3f, back y %.3f (pelvis y %.3f)" % (fr.fy, fr.by, fr.yc))


def plate_points(fr):
    return [p for pc in PLATES for p in pc.points(fr)]


def _plate_attr(ob, fr):
    """Per face corner "rg": metres down the plate (R), across it (G), and what it is (B: 0 the skin, 0.2 a
    plate's face, 0.4 its lining, 0.6 its wall, + 0.05 on the back plate), baked for the painter."""
    me = ob.data
    att = me.color_attributes.new("rg", "FLOAT_COLOR", "CORNER")
    info = [None] * fr.n_skin
    for k, pc in enumerate(PLATES):
        nA, nB = len(pc.A), len(pc.B)
        grid = [(pc.ma[i], pc.mb[j]) for i in range(nA) for j in range(nB)]
        info += [(x, y, 0.2 + 0.05 * k) for x, y in grid] + [(x, y, 0.4 + 0.05 * k) for x, y in grid] + \
                [(pc.ma[i], pc.mb[j], 0.6 + 0.05 * k) for i, j in pc.loop]
    for poly in me.polygons:
        vi = list(poly.vertices)
        if poly.material_index == 0 or any(info[i] is None for i in vi):
            cls = 0.0
        else:
            cls = max(info[i][2] for i in vi)              # (a wall face: its middle row marks it)
        for li, i in zip(poly.loop_indices, vi):
            x, y = (info[i][0], info[i][1]) if cls > 0 else (0.0, 0.0)
            att.data[li].color = (x, y, cls, 1.0)


# ------------------------------------------------------------------ fitting onto every body

def offsets(ob, fit):
    out = []
    for v in ob.data.vertices:
        hit, n = _nearest(fit, v.co)
        out.append((v.co - hit).dot(n) if hit is not None else 0.0)
    return out


def fit_onto(ob, off, fr0, src_arm, src_fit, tgt_arm, tgt_fit, key):
    """The template belt on another body: the skin part carried by the bones under each vertex, then set as
    far off the target's skin as it stood off the template's; the plates built again on the target's frame
    (same vertices: the template's samples)."""
    X = B.bone_maps(src_arm, tgt_arm)
    me = ob.data.copy()
    n = fr0.n_skin
    for v, o in zip(me.vertices[:n], off):
        p = B.follow_bones(X, src_fit.weights_at(v.co), v.co)
        hit, nr = _nearest(tgt_fit, p)
        v.co = hit + nr * o if hit is not None else p
    fr = Frame(tgt_fit, key)
    fr.n_skin = n
    place_plates(fr, tgt_fit)
    for v, p in zip(me.vertices[n:], plate_points(fr)):
        v.co = p
    nb = bpy.data.objects.new("Belt_fit", me)
    bpy.context.scene.collection.objects.link(nb)
    return nb, fr


NSEG = 3                         # (bones down each plate: it bends a little as FlapSim swings it)


def plate_chain(fr, pc):
    """A plate's chain: its hinge (the top's middle, inside the shell), then points down its middle."""
    out = []
    for k in range(NSEG + 1):
        p = pc.S(fr, k / NSEG, 0.5)
        if k == 0:
            p = p - pc.frame(fr, p, 0.0, 0.5)[2] * (0.5 * pc.thick * fr.s)
        out.append(p)
    return out


def add_plate_bones(arm, fr):
    """<bone>_0 .. <bone>_{NSEG-1} down each plate (the first a child of the pelvis, its head the hinge), and
    <bone>_end at its foot (no weights: the game reads the chain's length off it)."""
    for o in bpy.context.scene.objects:
        o.select_set(o is arm)
    bpy.context.view_layer.objects.active = arm
    inv = arm.matrix_world.inverted()
    with bpy.context.temp_override(active_object=arm, object=arm, edit_object=arm):
        bpy.ops.object.mode_set(mode="EDIT")
        eb = arm.data.edit_bones
        for pc in PLATES:
            pts = plate_chain(fr, pc)
            par = eb["pelvis"]
            for k in range(NSEG + 1):
                nm = "%s_%s" % (pc.bone, k if k < NSEG else "end")
                b = eb.get(nm) or eb.new(nm)
                b.head = inv @ pts[k]
                b.tail = inv @ (pts[k + 1] if k < NSEG else pts[k] + (pts[k] - pts[k - 1]).normalized() * 0.03)
                b.roll = 0.0
                b.parent = par
                b.use_connect = False
                b.use_deform = True
                par = b
        bpy.ops.object.mode_set(mode="OBJECT")


def chain_w(bone, a):
    """Weights down a chain at a (0 .. 1): each bone full at its middle, blended between."""
    f = a * NSEG - 0.5
    if f <= 0:
        return {bone + "_0": 1.0}
    k = int(f)
    if k >= NSEG - 1:
        return {"%s_%d" % (bone, NSEG - 1): 1.0}
    t = f - k
    t = t * t * (3 - 2 * t)
    return {"%s_%d" % (bone, k): 1 - t, "%s_%d" % (bone, k + 1): t}


def plate_a(pc):
    """Each plate vertex's a, in points() order: the face, the lining, the wall's middles."""
    nB = len(pc.B)
    g = [pc.A[i] for i in range(len(pc.A)) for _ in range(nB)]
    return g + g + [pc.A[i] for i, _ in pc.loop]


def finish(ob, fit, arm, fr):
    """The skin part skinned with the body's own weights under each vertex (it moves as the skin does); each
    plate down its bone chain."""
    add_plate_bones(arm, fr)
    ob.vertex_groups.clear()
    W = [fit.weights_at(v.co) for v in ob.data.vertices[:fr.n_skin]]
    for pc in PLATES:
        W += [chain_w(pc.bone, a) for a in plate_a(pc)]
    B.assign_weights(ob, W, arm, its=1)
    ob.name = ob.data.name = "Belt"
    return ob


# ------------------------------------------------------------------ painting

def bake_ctx(ob, fr, res):
    """The template unwrapped and baked once; per texel: position, normal, light, AO, edges, and which piece
    it is on (reg: 0 band, 1 front plate, 2 back plate, 3 tasset, 4 buckle; kind: 0 face, 1 a plate's
    lining, 2 its wall) with its coordinates (u down, v across) and metres in from its edge (e), its frame's
    width (fw). The skin part from its regions; the plates from their baked "rg" (metres along and across)."""
    import numpy as np
    K.unwrap(ob)
    bpy.context.view_layer.update()
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev"))
    for nm in ("matid", "rg"):
        if ob.data.color_attributes.get(nm):
            ob.data.color_attributes.remove(ob.data.color_attributes[nm])
    Pm = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    X, Y, Z = Pm[..., 0], Pm[..., 1], Pm[..., 2]
    R, q = regions(fr, X, Y, Z)
    rg = maps["rg"][..., :3]
    cls = rg[..., 2]
    plate = cls > 0.1
    pk = np.where(np.round(cls / 0.05).astype(np.int64) % 4 == 1, 1, 0)        # (0 front, 1 back)
    kind = np.clip(np.round((cls - 0.05 * pk) / 0.2).astype(np.int64) - 1, 0, 2)
    sd = np.maximum(R["side_l"][0], R["side_r"][0])
    side_v = np.where(R["side_l"][0] >= R["side_r"][0], R["side_l"][2], R["side_r"][2])
    buck = (R["buckle"][0] > 0) & ~plate
    reg = np.where(plate, 1 + pk, np.where(buck, 4, np.where(Z >= fr.z0, 0, 3)))
    lA = np.where(pk == 0, PLATES[0].lenA, PLATES[1].lenA)
    lB = np.where(pk == 0, PLATES[0].lenB, PLATES[1].lenB)
    pu, pv = rg[..., 0], rg[..., 1]
    u = np.where(plate, pu, np.where(reg == 0, R["band"][1], R["side_l"][1]))
    v = np.where(plate, pv - lB / 2, np.where(reg == 0, R["band"][2], side_v))
    e = np.where(plate, np.minimum(np.minimum(pu, lA - pu), np.minimum(pv, lB - pv)),
                 np.where(reg == 0, R["band"][0], np.where(reg == 4, R["buckle"][0], sd)))
    fw = np.where(plate, PLATES[0].fe[-1], FW)
    L = np.array([0.0, -0.55, 0.83], np.float32)
    L /= np.linalg.norm(L)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    return {"P": Pm, "N": N, "Z": Z, "X": X, "res": res, "filled": filled, "reg": reg, "kind": np.where(plate, kind, 0),
            "u": u, "v": v, "e": e, "fw": fw, "lenA": lA, "q": q, "light": np.clip((N @ L + 0.35) / 1.35, 0, 1),
            "up": np.clip(N[..., 2] * 0.5 + 0.5, 0, 1), "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1),
            "edge": np.clip(c, 0, 1) ** 0.8, "fr": fr}


def _scrolls(p, c, S, m, u, v, size):
    """A pair of mirrored gold scrolls (an S rolling into a spiral either side of v = 0), u down."""
    np = p.np
    av = np.abs(v)
    d = P._poly_d(u, av, P._bez((-0.2 * size, 0.004), (0.0, 0.3 * size), (0.25 * size, 0.6 * size), (0.0, size)))
    d = np.minimum(d, P._spiral(u, av - size, 0.009, 0.45 * size, -1.0))
    P._gild(p, c, S, m, d, 0.0034)


def paint(c, S):
    """One belt in a set's style S (the pauldrons' SETS): a framed band studded between gold diamonds, the
    buckle bearing the set's emblem in a gold ring, chevron plates (a top plate with gold scrolls and the
    set's gem over a coloured chevron over a fluted foot), tassets (a top plate, two lames)."""
    np = __import__("numpy")
    p = B.Paint(c, *S["panel"], edge_k=S.get("edge_k", 0.6), grad=False)
    c["gold"] = np.zeros(c["Z"].shape, bool)
    f, reg, u, v, e, fw, kind = c["filled"], c["reg"], c["u"], c["v"], c["e"], c["fw"], c["kind"]
    bk = f & (reg == 4)
    face_k = kind == 0
    frame = f & (e < fw) & ~bk & face_k
    panel = f & ~frame & ~bk & face_k
    P._wow_light(p, c, S, panel)
    # the band: a gold inner border, studs between gold diamonds (leather: stitched)
    bp = panel & (reg == 0)
    din = e - fw
    hb = 0.5 * (c["fr"].z1 - c["fr"].z0)
    P._gild(p, c, S, bp, np.abs(din - 0.005), 0.0024)
    mid = bp & (din > 0.01)
    if S.get("thread"):
        p.stitches(mid, v - hb, u, S["thread"], gap=0.008)
    else:
        p.dots(mid, v - hb, u - 0.0375, 0.075, 0.0058, *S["rivet"])
        q = ((u / 0.075) % 1.0 - 0.5) * 0.075
        P._gild(p, c, S, mid & (np.abs(u) > 0.075), np.abs(np.abs(q) + np.abs(v - hb) - 0.011), 0.0021)
    # the front and back plates: chevrons (layers painted: framed, each in the shadow of the plate above)
    W = 0.008
    for r_, nm in ((1, "front"), (2, "back")):
        m = panel & (reg == r_)
        Lc = PLATES[r_ - 1].lenA
        x1 = 0.36 * Lc - 0.25 * np.abs(v)
        x2 = 0.64 * Lc - 0.25 * np.abs(v)
        z0_, z1_, z2_ = m & (u < x1), m & (u >= x1) & (u < x2), m & (u >= x2)
        p.fill(z1_, *S["face"])
        p.groove(np.where(z2_, ((v + 0.0135) % 0.027) - 0.0135, 9.0), w=0.003, lit_off=0.004, k=0.55)
        for zm, d in ((z1_, u - x1), (z2_, u - x2)):
            P._shade(p, zm, d, 0.012)
        for zm, d in ((z0_, x1 - u), (z1_, x2 - u)):
            P._frame_paint(p, c, S, zm & (d < W), d, W, v)
        P._gild(p, c, S, z0_, np.abs(np.minimum(e - fw, x1 - u) - 0.006), 0.0022)
        _scrolls(p, c, S, z0_ & (x1 - u > 0.012) & (e - fw > 0.01), u - 0.3 * x1 - 0.01, v, 0.028)
        P._gem(p, c, S, z0_, u - 0.55 * x1 - 0.008, v, 0.016, 0.012)
        P._shade(p, m, u - TUCK, 0.016, k=0.5)        # (in the band's shadow)
    # the tassets: a top plate (scrolls, the gem), two lames below (the set's lame motif on each)
    m = panel & (reg == 3)
    La = SIDE["L"]
    xs = [0.5 * La, 0.75 * La]
    zs = [m & (u < xs[0]), m & (u >= xs[0]) & (u < xs[1]), m & (u >= xs[1])]
    for k, x0 in enumerate(xs):
        P._shade(p, zs[k + 1], u - x0, 0.012)
        P._frame_paint(p, c, S, zs[k] & (x0 - u < W), x0 - u, W, v)
        S["motif"](p, c, zs[k + 1] & (u - x0 > 0.006), "lame", u - x0, v + 0.5,
                   (xs[1] - xs[0]) if k == 0 else La - xs[1], 1.0)
    P._gild(p, c, S, zs[0], np.abs(np.minimum(e - fw, xs[0] - u) - 0.006), 0.0022)
    _scrolls(p, c, S, zs[0] & (e - fw > 0.01), u - 0.1 * La, v, 0.03)
    P._gem(p, c, S, zs[0], u - 0.3 * La, v, 0.018, 0.013)
    P._shade(p, m, u, 0.014, k=0.45)
    if not S.get("scuff"):
        p.wear(panel, n=30)
    # the raised frames round every piece
    P._frame_paint(p, c, S, frame, e, fw, np.where(reg == 0, u, v))
    # the plates' walls (the frame's colour, darker toward the lining) and linings
    wall = f & (kind == 2)
    p.fill(wall, *S["frame"])
    p.col = np.where(wall[..., None], p.col * 0.75, p.col)
    lin = f & (kind == 1)
    p.fill(lin, *S["lining"])
    # the buckle: a faceted diamond in the set's face colour (a gem), a gold diamond line, the emblem; its
    # rim in the frame's colour
    q = c["q"]
    bu, bv = -(c["Z"] - c["fr"].zc), c["X"]
    face = bk & (q < 0.8)
    p.fill(face, *S["face"])
    P._gild(p, c, S, face, np.abs(q - 0.62) * DIAMOND[0], 0.0024)
    S["emblem"](p, c, face & (q < 0.55), bu / 0.9, bv / 0.9, np.hypot(bu, bv) / 0.9)
    rim = bk & (q >= 0.8)
    p.fill(rim, *S["frame"])
    p.band(np.where(rim, (q - 0.9) * DIAMOND[0], 9.0), 0.0045, *S["frame"])
    P._wow_light(p, c, S, bk)
    p.wear(frame | rim | wall, n=24, k=0.7 * S.get("shine", 1.0))
    cop = frame | rim | wall | c["gold"]
    r_p, r_f, r_l = S["rough"]
    m_p, m_f = S["metal"]
    return p, np.where(lin, r_l, np.where(cop, r_f, r_p)), np.where(lin, 0.0, np.where(cop, m_f, m_p))


# ------------------------------------------------------------------ main

def look(out, tag, arm):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = scn.render.resolution_y = 640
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
    P.pose_idle(arm)
    c = arm.matrix_world @ arm.data.bones["pelvis"].head_local + Vector((0, 0, -0.06))
    for nm, d in (("front", Vector((0.0, -1.8, 0.2))), ("34", Vector((1.1, -1.4, 0.25))),
                  ("side", Vector((1.8, 0.0, 0.1))), ("back", Vector((0.5, 1.7, 0.3)))):
        cam.location = c + d
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        cd.lens = 55
        scn.render.filepath = os.path.join(out, "%s_%s.png" % (tag, nm))
        bpy.ops.render.render(write_still=True)
    P.pose_idle(arm, False)
    for o in (sun, cam):
        bpy.data.objects.remove(o)


def export(path, arm, objs):
    """boots.export, selecting through the scene (load_body's removed gizmos leave the view layer stale)."""
    for o in bpy.context.scene.objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_skins=True,
                              export_animations=False, export_apply=False, export_materials="NONE")
    print("[belt] exported", path)


def build(items, res, out, only):
    K.reset()
    s_arm, s_body, s_extra = B.load_body("base", "Male")
    s_fit = K.Fit(s_arm, s_body)
    fr = Frame(s_fit)
    tmpl = template(s_fit, fr)
    ctx = bake_ctx(tmpl, fr, res)
    imgs = {}
    for item in items:
        p, rough, metal = paint(ctx, P.SETS[item])
        imgs[item] = p.save(MESH, item, rough, metal)
    off = offsets(tmpl, s_fit)[:fr.n_skin]
    tmpl.hide_render = True
    for key, kind, name in [b for b in B.BODIES if not only or b[0] in only]:
        print("[belt] body", key)
        if key == "male":
            arm, body, extra, fit, fb = s_arm, s_body, s_extra, s_fit, fr
            ob = bpy.data.objects.new("Belt_m", tmpl.data.copy())
            bpy.context.scene.collection.objects.link(ob)
        else:
            arm, body, extra = B.load_body(kind, name)
            fit = K.Fit(arm, body)
            ob, fb = fit_onto(tmpl, off, fr, s_arm, s_fit, arm, fit, key)
        belt = finish(ob, fit, arm, fb)
        export(os.path.join(B.odir(MESH), "%s_%s.glb" % (MESH, key)), arm, [belt])
        if out:
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [belt, body, arm] + extra
            for item in items:
                belt.data.materials.clear()
                K.painted_material(belt, *imgs[item])
                look(out, "%s_%s_%s" % (MESH, item, key), arm)
        for o in [belt] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 1792))        # (TEX_DENSITY: ~1.4 px/mm on the visible faces, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    items = [i for i in a.get("items", "").split(",") if i] or ITEMS
    build(items, res, a.get("out", ""), only)
    print("[belt] done")


if __name__ == "__main__":
    main()
