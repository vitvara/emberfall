"""Helmet (head slot): ONE mesh, layered by relief, detail painted (the user, 2026-12-01: one mesh, painted;
"don't make it a flat surface": real raised layers; "shape pointed at the middle of the face, round at the
back of the head"; refs: a teal orc greathelm with a silver T, a yellow hand-painted helm with a dark iron
frame, a gold-and-violet prow helm). The design:
  - a PROW: the section is a teardrop, the face two plates meeting in a sharp keel down the middle, the back
    round; the keel softens into a round dome over the top; the bottom drops to a point under the chin;
  - an EYE SLIT across the face, its brow dipping to the keel (a scowl), pressed deep;
  - raised frames in the set's trim metal: a BROW BAND over the slit and a thin band under it, the BAR down
    the keel from the slit to the chin's point (notched, an arrow foot), the FACE PLATE's outline on either
    side, the RIM BAND round the foot (a V at the chin), round STUDS at the brow band's ends;
  - painted: the WoW light, the keel's lit and shaded faces, dents and scratches, the frames' bevels.
The relief (the slit pressed in, the frames stepped up) is in the shell itself: one closed mesh, no extra
pieces. The painter draws the same shapes from the same masks (masks()), read back off baked positions.

The shell: rows of the section up from the rim (the head's own width and depth plus room), the dome closing
it to the crown; pushed out smoothly wherever the head would come too close; the same rows on every body
(same vertices, same UVs: unwrapped once on the base male). Solidified. Rigid on the head bone; the game
hides the hair under it.

    blender -b --python art/models/helmet.py -- [items=a,b] [res=1024] [out=<preview dir>] [bodies=male,...]

Writes assets/chars/helmet/: helmet_<body>.glb, <item>_{basecolor,normal,orm}.png.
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

MESH = "helmet"
ITEMS = ["emberguard", "warrior", "templar"]
LAVENDER = ((0.5, 0.46, 0.72), (0.84, 0.8, 0.98), (0.16, 0.13, 0.26))
WGOLD = ((0.9, 0.62, 0.24), (1.0, 0.88, 0.55), (0.34, 0.18, 0.05))
SETS = dict(P.SETS)
SETS["templar"] = dict(P.SETS["emberguard"], panel=LAVENDER, frame=WGOLD, rivet=((1.0, 0.85, 0.5), (1, 1, 0.9)),
                       fil=WGOLD, edge_k=0.45, gloss=0.35)

NA, NB, ND = 220, 96, 30        # (round the section; rows up the walls; rows over the dome)
EAR_X = 0.083                   # (wider than this off the middle: an ear, left out of the head's size)
ROOM = (0.014, 0.012, 0.012)     # (room round the head: sideways, in front (to the keel), behind)
N_FRONT, N_BACK = 2.0, 2.15  
PROW, PROW_A = 0.03, 1.25        # (the keel: how far out in front of the round face, how far round it reaches)   # (the section's superellipse exponents: a prow in front, round behind)
TOP_ROOM = 0.016                # (the dome above the head's top)
DOME = 0.88                     # (the dome's share of the height above the eyes)
RIM_DROP, RIM_NAPE = 0.008, 0.03   # (the rim below the chin at the sides; raised at the nape)
CHIN_V, CHIN_W = 0.035, 1.0      # (the rim drawn down to a point under the chin: how far, how wide (radians))
FLARE = 0.005
TAPER = 0.07                    # (the walls narrowing toward the jaw)
THICK = 0.009
CLEAR = 0.004                   # (the least room between the head and the lining)
# the face (metres: across from the keel (ax), up from the eyes' level (Zr))
SLIT_W, SL_HI, SL_DIP, SL_LO = 0.074, 0.024, 0.02, -0.013   # (the slit: half-width, top, its brow's dip, bottom)
SLIT_D = 0.01                   # (pressed in)
BROW_T, UNDER_T = 0.022, 0.008  # (the bands over and under it)
BAR_W = 0.0115                  # (the bar down the keel: half-width)
FACE_A, FRAME_W = 1.08, 0.013   # (the face plate's outline: its azimuth, the frame's half-width)
RIMB = 0.02                     # (the rim band's height)
STUD_R, STUD_H = 0.0085, 0.005
ENG_IN = 0.012                  # (the engraved line: this far in from the face plate's edge)
DIA = 0.036                     # (the strap's diamonds: spacing)
HOOK_L, HOOK_UP = 0.075, 0.042    # (the brow's hooks: how far back, how far they curl up)
STRAP_W = 0.011                 # (the strap along the keel over the top: half-width)
H = {"strap": 0.004, "brow": 0.0065, "under": 0.0045, "bar": 0.006, "frame": 0.0045, "rim": 0.005}


def sm(a, b, x):
    import numpy as np
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


# ------------------------------------------------------------------ the head and the shell

class Head:
    """One body's head: its centre line, size (the ears left out), eye level, chin, top."""

    def __init__(self, fit):
        import numpy as np
        self.fit = fit
        pts = [v.co for v, d in zip(fit.bm.verts, fit.dom) if d == "Head"]
        P_ = np.array([(p.x, p.y, p.z) for p in pts])
        core = P_[np.abs(P_[:, 0]) < EAR_X]
        z0, z1 = core[:, 2].min(), core[:, 2].max()
        y0, y1 = core[:, 1].min(), core[:, 1].max()
        self.z_chin, self.z_top = float(z0), float(z1)
        self.z_eye = float(z0 + 0.5 * (z1 - z0))
        self.yc = float(0.5 * (y0 + y1))
        self.W = float(np.abs(core[:, 0]).max()) + ROOM[0]
        self.Df = float(self.yc - y0) + ROOM[1]
        self.Db = float(y1 - self.yc) + ROOM[2]
        self.z_rim = self.z_chin - RIM_DROP
        self.z_dome = self.z_eye + (1 - DOME) * (self.z_top + TOP_ROOM - self.z_eye)
        self.z_crown = self.z_top + TOP_ROOM
        self.C = Vector((0.0, self.yc, self.z_eye))

    def ray(self, d):
        """How far the head's surface is from C along d (ears not counted)."""
        hit = self.fit.bvh.ray_cast(self.C + d * 0.4, -d, 0.4)
        if hit[0] is None or abs(hit[0].x) > EAR_X:
            return 0.0
        return 0.4 - hit[3]


def _az(th):
    return abs(((th + math.pi) % (2 * math.pi)) - math.pi)


def section(head, th, s=1.0, keel=1.0):
    """The teardrop section at azimuth th (0 the keel, + toward the left), scaled by s; keel 1 a full prow
    .. 0 round (over the dome)."""
    c, n = math.cos(th), math.sin(th)
    e = N_FRONT if c > 0 else N_BACK
    x = head.W * math.copysign(abs(n) ** (2 / e), n)
    D = head.Df if c > 0 else head.Db
    y = -D * math.copysign(abs(c) ** (2 / e), c)
    a = _az(th)                                   # (the prow: the front drawn out to a keel; its two faces
    y -= PROW * keel * max(0.0, 1.0 - a / PROW_A) ** 1.15   # stay convex, they meet in a crease)
    return x * s, head.yc + y * s


def rim_z(head, th):
    a = _az(th)
    return head.z_rim + RIM_NAPE * float(sm(1.4, 2.6, a)) - CHIN_V * max(0.0, 1 - a / CHIN_W) ** 1.25


def _theta(i):
    """Azimuth of column i: crowded at the front (the keel, the face's detail), sparse round the back."""
    u = 2.0 * i / NA - 1.0                      # (i = 0 at the back: the UV seam there, the face in the middle)
    return math.copysign(math.pi * (1.0 - (1.0 - abs(u)) ** 0.6), u)


def grid(head):
    rows = []
    for j in range(NB):
        t = j / NB
        row = []
        for i in range(NA):
            th = _theta(i)
            z0 = rim_z(head, th)
            z = z0 + (head.z_dome - z0) * t
            s = 1.0 + FLARE / head.W * max(0.0, 1 - t / 0.12) ** 2 - TAPER * (1 - t) ** 1.5
            x, y = section(head, th, s)
            row.append(Vector((x, y, z)))
        rows.append(row)
    for j in range(ND):
        a = (j / ND) * (math.pi / 2)
        s = math.cos(a) ** 0.65
        z = head.z_dome + (head.z_crown - head.z_dome) * math.sin(a)
        k = 1.0 - (j / ND) ** 1.3                   # (the keel running on over the dome, fading at the crown)
        rows.append([Vector((*section(head, _theta(i), s, k), z)) for i in range(NA)])
    return rows, Vector((0.0, head.yc - 0.004, head.z_crown))


def clear_head(head, rows):
    """Pushed out (smoothly) wherever the head would come within THICK + CLEAR of the outer surface."""
    import numpy as np
    R = np.array([[(p - head.C).length for p in row] for row in rows])
    need = np.array([[head.ray((p - head.C).normalized()) for p in row] for row in rows]) + THICK + CLEAR
    raw = np.maximum(need - R, 0.0)
    push = raw.copy()
    for _ in range(30):
        pn = 0.25 * (np.roll(push, 1, 1) + np.roll(push, -1, 1)) + 0.5 * push
        pn[1:-1] = 0.25 * (pn[2:] + pn[:-2]) + 0.5 * pn[1:-1]
        push = np.maximum(pn, raw)
    print("[helmet]   pushed off the head: max %.3f m" % float(push.max()))
    for j, row in enumerate(rows):
        for i, p in enumerate(row):
            if push[j, i] > 1e-5:
                d = p - head.C
                d.z *= 0.3                          # (mostly sideways and forward: keep the rim's height)
                row[i] = p + d.normalized() * float(push[j, i])
    return rows


# ------------------------------------------------------------------ the face's shapes (relief and paint)

def face_a(Zr, head):
    """The face plate's outline (its azimuth) by height: swept back at the temples, bowing out over the
    cheek, curving forward again to the chin (a sickle, not a straight seam)."""
    import numpy as np
    zt = SL_HI + BROW_T
    zb = -0.11
    t = np.clip((zt - Zr) / (zt - zb), 0, 1)
    return FACE_A + 0.22 * (1 - t) ** 2 + 0.16 * np.clip(np.sin(np.pi * t), 0, 1) ** 1.5 - 0.3 * t ** 3


def masks(head, X, Y, Z):
    """Per point (numpy arrays): signed distances (metres, > 0 inside) of the slit, the brow and under bands,
    the bar, the face plate's outline frames, the rim band, the studs; th (azimuth), Zr (up from the eyes)."""
    import numpy as np
    Zr = Z - head.z_eye
    ax = np.abs(X)
    th = np.abs(np.arctan2(X, -(Y - head.yc)))
    front = th < 1.5
    q = np.clip(ax / SLIT_W, 0, 1)
    top = SL_HI - SL_DIP * (1 - q) ** 1.3                       # (the slit's top: dipping to the keel)
    bot = SL_LO + 0.004 * q
    d_slit = np.minimum(np.minimum(top - Zr, Zr - bot), SLIT_W - ax)
    fa = face_a(Zr, head)
    lat = np.minimum((fa - th) * head.W, SLIT_W + 0.03 - ax)  # (the bands run out to the face's outline)
    d_brow = np.minimum(np.minimum(Zr - top, top + BROW_T - Zr), lat + 0.006)
    d_under = np.minimum(np.minimum(bot - Zr, Zr - (bot - UNDER_T)), np.minimum(SLIT_W + 0.006 - ax, lat))
    zrim = (head.z_rim + RIM_NAPE * sm(1.4, 2.6, th) - CHIN_V * np.clip(1 - th / CHIN_W, 0, 1) ** 1.25) - head.z_eye
    # the bar: down the keel from the under band to the rim, a notch half way, widening to an arrow foot
    w = BAR_W + 0.012 * sm(bot - UNDER_T - 0.03, bot - UNDER_T, Zr) ** 2 + 0.004 * sm(-0.064, -0.058, Zr) * (1 - sm(-0.09, -0.084, Zr)) + 0.009 * sm(zrim + 0.05, zrim + 0.02, Zr)
    d_bar = np.minimum(w - ax, (bot - UNDER_T + 0.002) - Zr)
    # the face plate's outline: down each side from the brow band to the rim
    d_frame = np.minimum(FRAME_W - np.abs(th - fa) * head.W, (top + BROW_T) - Zr)
    # the face plate's inside (for the engraving): between the bar and the frame, under the bands
    d_panel = np.minimum(np.minimum((fa - th) * head.W - FRAME_W, ax - w), (bot - UNDER_T) - Zr)
    d_panel = np.minimum(d_panel, Zr - (zrim + RIMB))
    d_rim = (zrim + RIMB) - Zr
    d_stud = STUD_R - np.hypot((th - fa) * head.W, Zr - (top + 0.5 * BROW_T))   # (where brow meets frame)
    # the strap: on along the keel from the brow band over the top and down the back to the rim band
    over = (Zr > top + BROW_T - 0.004) | (Y > head.yc)
    d_strap = np.where(over, STRAP_W - ax, -1.0)
    d_strap = np.minimum(d_strap, np.where(Y > head.yc, Zr - zrim - 0.002, 9.0))
    f = lambda d: np.where(front, d, -1.0)
    # the brow band's hooks: past each face frame it runs on back along the temple, narrowing to a point
    # and curling up (the references' swept brow ends)
    sb = (th - fa) * head.W                                   # (metres past the face's outline)
    tt = np.clip(sb / HOOK_L, 0, 1)
    zc = top + 0.5 * BROW_T + HOOK_UP * tt ** 2
    hw = 0.5 * BROW_T * (1 - tt) ** 0.8 + 0.0008
    d_hook = np.minimum(np.minimum(hw - np.abs(Zr - zc), sb + 0.004), HOOK_L - sb)
    d_hook = np.where((th < 2.3) & (Y < head.yc + 0.6 * head.Db), d_hook, -1.0)
    d_brow = np.maximum(d_brow, d_hook)
    return {"hook": d_hook, "panel": f(d_panel), "fa": fa, "strap": d_strap, "slit": f(d_slit), "brow": d_brow, "under": f(d_under), "bar": f(d_bar), "frame": f(d_frame),
            "rim": d_rim, "stud": f(d_stud), "th": th, "Zr": Zr, "front": front, "zrim": zrim, "top": top}


def relief(head, X, Y, Z):
    """Metres out (+) or in (-) along the surface's normal: the slit pressed in, the frames stepped up (each
    its own height; where they meet, the higher), the studs domed."""
    import numpy as np
    m = masks(head, X, Y, Z)
    step = lambda d: sm(-0.0012, 0.0022, d)
    up = np.zeros_like(X)
    for k in ("brow", "under", "bar", "frame", "rim"):
        up = np.maximum(up, H[k] * step(m[k]))
    up += 0.0025 * np.exp(-(np.maximum(m["brow"], m["bar"]) - 0.004) ** 2 / 0.003 ** 2) * \
        (np.maximum(m["brow"], m["bar"]) > 0)                     # (a rounded bead along their middles)
    st = np.clip(m["stud"] / STUD_R, 0, 1)
    up = np.where(m["stud"] > 0, np.maximum(up, H["brow"] + STUD_H * np.sqrt(st)), up)
    up = np.maximum(up, H["strap"] * sm(-0.0012, 0.0022, m["strap"]))
    # the engraving: a pressed line parallel to the plate's edge
    r_eng = -0.0018 * np.exp(-((m["panel"] - ENG_IN) / 0.0016) ** 2) * (m["panel"] > 0.002)
    # the strap's diamonds: a raised lozenge every DIA metres along it
    sz = np.mod(m["Zr"] - 0.0, DIA) - DIA / 2
    dd = 0.9 * STRAP_W - (np.abs(X) + np.abs(sz) * (STRAP_W / (DIA / 2)))
    r_dia = 0.003 * sm(-0.001, 0.002, dd) * (m["strap"] > 0) * (Y < head.yc + 0.5 * head.Db)
    r = up + r_eng + r_dia - SLIT_D * sm(-0.0015, 0.004, m["slit"])
    return r


def make_shell(name, head):
    """The outer surface (rows, a fan to the crown), cleared off the head, its relief, made thick inward:
    one closed mesh."""
    import numpy as np
    rows, crown = grid(head)
    rows = clear_head(head, rows)
    bm = bmesh.new()
    vs = [[bm.verts.new(p) for p in row] for row in rows]
    cv = bm.verts.new(crown)
    # the UVs laid out on the grid itself (smart projection shattered the relief into slivers): u round the
    # helm (columns crowded at the front: more texels on the face), v up the rows; the outer shell gets the
    # top of the sheet, the lining and the rim's edge strips below it (uv_layout())
    nr = len(rows)
    uvs = []
    for j in range(nr - 1):
        for i in range(NA):
            i1 = (i + 1) % NA
            bm.faces.new((vs[j][i], vs[j][i1], vs[j + 1][i1], vs[j + 1][i]))
            uvs.append([(i / NA, j / nr), ((i + 1) / NA, j / nr), ((i + 1) / NA, (j + 1) / nr), (i / NA, (j + 1) / nr)])
    for i in range(NA):
        bm.faces.new((vs[-1][i], vs[-1][(i + 1) % NA], cv))
        uvs.append([(i / NA, (nr - 1) / nr), ((i + 1) / NA, (nr - 1) / nr), ((i + 0.5) / NA, 1.0)])
    lay = bm.loops.layers.uv.new("UVMap")
    flip = False
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    f0 = bm.faces[len(bm.faces) // 3]
    if f0.normal.dot(f0.calc_center_median() - head.C) < 0:
        flip = True
    for f, uv in zip(bm.faces, uvs):
        for lp, t in zip(f.loops, uv):
            lp[lay].uv = t
    if flip:
        bmesh.ops.reverse_faces(bm, faces=bm.faces[:])
    bm.normal_update()
    P_ = np.array([v.co for v in bm.verts])
    R = relief(head, P_[:, 0], P_[:, 1], P_[:, 2])
    nrm = [v.normal.copy() for v in bm.verts]
    for v, n, r in zip(bm.verts, nrm, R):
        if abs(r) > 1e-6:
            v.co += n * float(r)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = THICK
    m.offset = -1.0
    m.use_rim = True
    m.use_even_offset = False           # (even offset spikes out at the keel's sharp creases)
    m.use_quality_normals = True
    nf = len(me.polygons)
    with bpy.context.temp_override(object=ob, active_object=ob):
        bpy.ops.object.modifier_apply(modifier="solid")
    uv_layout(me, nf)
    me.shade_smooth()
    me.set_sharp_from_angle(angle=math.radians(38))
    return ob


UV_OUT, UV_IN = 0.8, 0.15          # (the sheet's share: the outer shell, the lining; the rest the rim's edge)


def uv_layout(me, nf):
    """After solidify: the first nf faces are the outer shell, the next nf its lining, the rest the rim's
    edge. Outer: the grid's u, v squeezed into the top UV_OUT; lining: the same, squeezed into a strip below;
    rim edge: a thin strip at the bottom."""
    uv = me.uv_layers.active.data
    for k, poly in enumerate(me.polygons):
        for li in poly.loop_indices:
            u, v = uv[li].uv
            if k < nf:
                uv[li].uv = (u, 1.0 - UV_OUT + v * UV_OUT)
            elif k < 2 * nf:
                uv[li].uv = (u, 0.03 + v * UV_IN)
            else:
                uv[li].uv = (u, min(v, 1.0) * 0.02 + 0.003)


def finish(ob, arm):
    ob.vertex_groups.clear()
    B.assign_weights(ob, [{"Head": 1.0}] * len(ob.data.vertices), arm, its=0)
    ob.name = ob.data.name = "Helmet"
    return ob


# ------------------------------------------------------------------ painting

def bake_ctx(ob, head, res):
    """The template unwrapped and baked once; per texel: position, normal, light, AO, edges; the face's
    masks; the lining (facing in)."""
    import numpy as np
    bpy.context.view_layer.update()
    maps = K.bake_maps(ob, res, skip=("id", "lz", "bev", "rg"))
    if ob.data.color_attributes.get("matid"):
        ob.data.color_attributes.remove(ob.data.color_attributes["matid"])
    Pm = maps["pos"][..., :3]
    N = maps["nrm"][..., :3]
    N = N / np.maximum(np.linalg.norm(N, axis=-1, keepdims=True), 1e-6)
    filled = np.linalg.norm(maps["nrm"][..., :3], axis=-1) > 0.5
    X, Y, Z = Pm[..., 0], Pm[..., 1], Pm[..., 2]
    D = np.stack([X, Y - head.yc, Z - head.z_eye], -1)
    D /= np.maximum(np.linalg.norm(D, axis=-1, keepdims=True), 1e-6)
    Vv = (np.arange(res)[:, None] + 0.5) / res * np.ones((1, res))
    rimedge = filled & (Vv < 0.026)
    lining = filled & (Vv < 1.0 - UV_OUT - 0.005) & ~rimedge   # (the lining's UV strip)
    L = np.array([0.0, -0.55, 0.83], np.float32)
    L /= np.linalg.norm(L)
    pt = maps["pt"][..., 0]
    c = K._blur(pt, 2) - K._blur(pt, 8)
    c = c / max(np.percentile(np.abs(c), 97), 1e-6)
    return {"P": Pm, "N": N, "X": X, "Y": Y, "Z": Z, "res": res, "filled": filled, "lining": lining, "rimedge": rimedge, "head": head,
            "m": masks(head, X, Y, Z), "up": np.clip(N[..., 2] * 0.5 + 0.5, 0, 1),
            "light": np.clip((N @ L + 0.35) / 1.35, 0, 1), "occ": np.clip((maps["ao"][..., 0] - 0.2) / 0.8, 0, 1),
            "edge": np.clip(c, 0, 1) ** 0.8}


def _dents(p, c, m, n=7, seed=3):
    """Hand-painted dents: a dark dip with a lit crescent on its lower side."""
    np = p.np
    rng = np.random.default_rng(seed)
    P_ = c["P"]
    pts = P_[m]
    if pts.size == 0:
        return
    for _ in range(n):
        q = pts[rng.integers(len(pts))]
        r = rng.uniform(0.006, 0.012)
        d = np.linalg.norm(P_ - q, axis=-1) / r
        dk = m & (d < 1)
        p.col = np.where(dk[..., None], p.col * (0.78 + 0.22 * d)[..., None], p.col)
        lit = m & (d > 0.75) & (d < 1.15) & (P_[..., 2] < q[2])
        p.col = p.col + (p.light_c * 1.2 - p.col) * (0.35 * lit)[..., None]


def _filigree(p, c, S, pn, inner, X, Zr):
    """Each cheek panel's ornament (after the gold helm), mirrored about the panel's middle: a diamond with a
    cut gem inside, C-curls rising from its sides, a stem below splitting into two S-scrolls that sweep out
    and roll into spirals, a leaf at the stem's foot; a line of small dots inside the engraved border."""
    np = p.np
    uc, zc, k = 0.052, -0.06, 1.25              # (the panel's middle: across from the keel, up from the eyes;
    u = (np.abs(X) - uc) / k                    #  the ornament's scale)
    au = np.abs(u)
    v = (Zr - zc) / k
    d = np.abs(0.011 - (au + np.abs(v) * 0.72))                               # (the diamond)
    # C-curls from its side corners, rolling up and out
    d = np.minimum(d, P._poly_d(au, v, P._bez((0.011, 0.0), (0.02, 0.004), (0.024, 0.014), (0.017, 0.019))))
    d = np.minimum(d, P._spiral(au - 0.0185, v - 0.0145, 0.0035, 0.0055, 1.0))
    # the stem, splitting into two S-scrolls
    d = np.minimum(d, P._poly_d(au, v, [(0.0, -0.015), (0.0, -0.026)]))
    d = np.minimum(d, P._poly_d(au, v, P._bez((0.0, -0.026), (0.004, -0.034), (0.02, -0.032), (0.021, -0.044))))
    d = np.minimum(d, P._poly_d(au, v, P._bez((0.021, -0.044), (0.022, -0.054), (0.01, -0.058), (0.008, -0.05))))
    d = np.minimum(d, P._spiral(au - 0.0115, v + 0.0505, 0.0032, 0.005, -1.0))
    # a leaf at the stem's foot
    lv = v + 0.034
    leaf = (au < 0.0045 * np.clip(1 - (lv / 0.009) ** 2, 0, 1) ** 0.6) & (np.abs(lv) < 0.009)
    P._gild(p, c, S, inner, d, 0.0013)
    P._gild(p, c, S, inner & leaf, np.zeros_like(d), 0.002)
    # the gem in the diamond
    gem = inner & (au + np.abs(v) * 0.72 < 0.0068)
    g = S.get("gem") or ((0.25, 0.45, 0.95), (0.7, 0.85, 1.0))
    facet = np.where(u * np.sign(X) < 0, np.where(v > 0, 1.2, 0.85), np.where(v > 0, 0.95, 0.6))
    p.col = np.where(gem[..., None], np.array(g[0], np.float32)[None, None] * facet[..., None], p.col)
    p.col = np.where((gem & (np.hypot(u * np.sign(X) + 0.002, v - 0.0025) < 0.0012))[..., None],
                     np.array((1, 1, 1), np.float32), p.col)
    # dots along the inside of the engraved border
    m = c["m"]
    pd = pn & (np.abs(m["panel"] - ENG_IN - 0.0045) < 0.0015)
    p.dots(pd, m["panel"] - ENG_IN - 0.0045, Zr + 0.3 * np.abs(X), 0.009, 0.0013, *S["rivet"])


def paint(c, S):
    """The prow helm painted: the set's plate (bright at the crown, darker down), the keel's two faces lit
    and shaded, dents and scratches, the frames in the trim metal (bevelled, rivets on the rim band), the
    studs, the slit dark."""
    np = __import__("numpy")
    p = B.Paint(c, *S["panel"], edge_k=S.get("edge_k", 0.6), grad=False)
    c["gold"] = np.zeros(c["Z"].shape, bool)
    f, m, X, head = c["filled"], c["m"], c["X"], c["head"]
    outer = f & ~c["lining"]
    slit = outer & (m["slit"] > 0)
    P._wow_light(p, c, S, outer)
    # the keel: the left face a touch brighter, a lit line down the edge (hand-painted)
    face = outer & m["front"] & (m["th"] < 1.0)
    k_ = np.clip(X / 0.006, -1, 1)                    # (the two faces of the prow: one lit, one shaded)
    p.col = np.where((outer & (m["th"] < 1.3))[..., None], p.col * (0.97 + 0.13 * k_)[..., None], p.col)
    kl = outer & (np.abs(X - 0.0015) < 0.0022) & (m["Zr"] > m["top"] + BROW_T) & (c["Y"] < head.yc)
    p.col = p.col + (p.light_c * 1.25 - p.col) * (0.45 * kl)[..., None]
    frames = {k: outer & (m[k] > 0) for k in ("strap", "brow", "under", "bar", "frame", "rim")}
    fall = np.zeros(f.shape, bool)
    for v in frames.values():
        fall |= v
    plate = outer & ~fall & ~slit & (m["stud"] <= 0)
    # each frame's shadow on the plate beside it
    near = np.full(f.shape, 9.0, np.float32)
    for k in frames:
        near = np.minimum(near, np.where(m[k] <= 0, -m[k], 9.0))
    p.col = np.where(plate[..., None], p.col * (0.66 + 0.34 * np.clip(near / 0.009, 0, 1))[..., None], p.col)
    # the engraving: an inset line round each face plate, a painted motif inside (a diamond on a stem with
    # scrolls either side, after the gold helm)
    pn = plate & (m["panel"] > 0)
    p.groove(np.where(pn, np.abs(m["panel"] - ENG_IN), 9.0), w=0.0017, lit_off=0.0024, k=0.55)
    inner = pn & (m["panel"] > ENG_IN + 0.004)
    _filigree(p, c, S, pn, inner, X, m["Zr"])
    _dents(p, c, plate)
    if not S.get("scuff"):
        p.wear(plate, n=34)
    # the frames: the trim metal, bevelled, rivets along the rim band
    for k, mk in frames.items():
        W = {"strap": STRAP_W, "brow": 0.0095, "under": 0.004, "bar": BAR_W, "frame": FRAME_W, "rim": RIMB / 2}[k]
        along = X if k in ("brow", "under", "rim") else m["Zr"]
        P._frame_paint(p, c, S, mk, np.clip(m[k], 0, W), W, along)
    # the studs (and a row of them along the strap)
    sz = np.mod(m["Zr"], DIA) - DIA / 2
    dd = 0.9 * STRAP_W - (np.abs(X) + np.abs(sz) * (STRAP_W / (DIA / 2)))
    dz = frames["strap"] & (dd > 0) & (c["Y"] < head.yc + 0.5 * head.Db)
    p.col = np.where(dz[..., None], p.col * 0.82, p.col)                       # (each diamond an inset panel)
    edge = frames["strap"] & (np.abs(dd) < 0.0013)
    p.col = np.where(edge[..., None], np.array(S["frame"][1], np.float32), p.col)
    sst = dz & (np.hypot(X, sz) < 0.0035)
    p.fill(sst, *S["frame"])
    p.col = np.where((sst & (np.hypot(X + 0.001, sz - 0.001) < 0.0014))[..., None], np.array((1, 0.96, 0.82), np.float32), p.col)
    st = outer & (m["stud"] > 0)
    p.fill(st, *S["frame"])
    hi = st & (m["stud"] > 0.55 * STUD_R)
    p.col = np.where(hi[..., None], p.col + (np.array(S["frame"][1], np.float32) - p.col) * 0.6, p.col)
    # the slit: dark, its rim catching a little light
    p.col = np.where(slit[..., None], np.array((0.02, 0.018, 0.025), np.float32)[None, None] *
                     (1 + 2.0 * np.clip(1 - m["slit"] / 0.004, 0, 1))[..., None], p.col)
    p.h = p.h - 0.6 * slit
    p.fill(f & c["lining"], (0.09, 0.07, 0.06), (0.2, 0.15, 0.12), (0.03, 0.02, 0.02))
    redge = f & c["rimedge"]                       # (the rim's bottom edge: the rim band's metal)
    p.fill(redge, *S["frame"])
    p.col = np.where(redge[..., None], p.col * 0.8, p.col)
    cop = fall | st | redge
    r_p, r_f, r_l = S["rough"]
    m_p, m_f = S["metal"]
    dark = c["lining"] | slit
    rough = np.where(dark, r_l, np.where(cop, r_f, r_p))
    metal = np.where(dark, 0.0, np.where(cop, m_f, m_p))
    return p, rough, metal


# ------------------------------------------------------------------ main

def look(out, tag, arm):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.resolution_x = scn.render.resolution_y = 560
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
    c = arm.matrix_world @ arm.data.bones["Head"].head_local + Vector((0, 0, 0.08))
    for nm, d in (("front", Vector((0.0, -1.1, 0.05))), ("34", Vector((0.7, -0.85, 0.12))),
                  ("side", Vector((1.1, 0.0, 0.05))), ("back", Vector((0.4, 1.0, 0.15)))):
        cam.location = c + d
        cam.rotation_euler = (c - cam.location).to_track_quat("-Z", "Y").to_euler()
        cd.lens = 70
        scn.render.filepath = os.path.join(out, "%s_%s.png" % (tag, nm))
        bpy.ops.render.render(write_still=True)
    for o in (sun, cam):
        bpy.data.objects.remove(o)


def export(path, arm, objs):
    for o in bpy.context.scene.objects:
        o.select_set(False)
    arm.select_set(True)
    for o in objs:
        o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, use_selection=True, export_format="GLB", export_skins=True,
                              export_animations=False, export_apply=False, export_materials="NONE")
    print("[helmet] exported", path)


def build(items, res, out, only):
    K.reset()
    s_arm, s_body, s_extra = B.load_body("base", "Male")
    s_fit = K.Fit(s_arm, s_body)
    head0 = Head(s_fit)
    tmpl = make_shell("Helmet_t", head0)
    tmpl.data.materials.append(K.material("darksteel", (0.25, 0.27, 0.32), rough=0.5))
    ctx = bake_ctx(tmpl, head0, res)
    imgs = {}
    for item in items:
        p, rough, metal = paint(ctx, SETS[item])
        imgs[item] = p.save(MESH, item, rough, metal)
    uv = [tuple(l.uv) for l in tmpl.data.uv_layers.active.data]
    tmpl.hide_render = True
    for key, kind, name in [b for b in B.BODIES if not only or b[0] in only]:
        print("[helmet] body", key)
        if key == "male":
            arm, body, extra, fit = s_arm, s_body, s_extra, s_fit
        else:
            arm, body, extra = B.load_body(kind, name)
            fit = K.Fit(arm, body)
        ob = make_shell("Helmet_" + key, Head(fit))
        if len(ob.data.loops) != len(uv):
            raise RuntimeError("helmet topology differs on %s" % key)
        lay = ob.data.uv_layers.active or ob.data.uv_layers.new(name="UVMap")
        for l, t in zip(lay.data, uv):
            l.uv = t
        helm = finish(ob, arm)
        export(os.path.join(B.odir(MESH), "%s_%s.glb" % (MESH, key)), arm, [helm])
        if out:
            for o in [o for o in bpy.context.scene.objects if o.type in ("MESH", "ARMATURE")]:
                o.hide_render = o not in [helm, body, arm] + extra
            for item in items:
                helm.data.materials.clear()
                K.painted_material(helm, *imgs[item])
                look(out, "%s_%s_%s" % (MESH, item, key), arm)
        for o in [helm] + ([] if key == "male" else [body, arm] + extra):
            o.hide_render = True
        if key == "male":
            for o in [s_body] + s_extra:
                o.hide_render = True


def main():
    a = K.args()
    res = int(a.get("res", 768))        # (TEX_DENSITY: ~1.4 px/mm on the visible faces, matched across pieces)
    only = [b for b in a.get("bodies", "").split(",") if b]
    items = [i for i in a.get("items", "").split(",") if i] or ITEMS
    build(items, res, a.get("out", ""), only)
    print("[helmet] done")


if __name__ == "__main__":
    main()
