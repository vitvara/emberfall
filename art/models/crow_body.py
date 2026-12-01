"""Crow body (A2), built from code on the bird skeleton (bird.py calls build(kind, cfg, B)); no pack mesh.

Chunky low poly, no spheres: an octagon loft for the body, neck and flat-topped head; a heavy faceted wedge beak
(hooked upper, separate lower beak on the jaw bone); pointed feather slabs for everything that should look ragged:
fingered primaries (gaps between the tips), sawtooth secondaries, notched tail fan, throat hackles, shaggy thigh
"trousers", a back ruffle. Hex-tube legs, scaly tarsi, three front toes + a hind toe on the ground. Pale sick eye
gems with a dark pupil.

Every vertex gets its bone weights while it is made (bmesh deform layer), so no auto weights: body rings blend
along the hips -> chest -> neck -> head chain, wing pieces ride their arm bone rigidly, flight feathers ride their
feather-group bone (sec_in / sec_out / pri_in / pri_out: that is what lets a folded wing stack its feathers along
the flank instead of sticking out), tail feathers blend tail_2 -> tail_fan.L/R so the fan opens.

Frame: metres, Z up, faces -Y, feet on z = 0, left = +X. Material slots by index: Feather 0, Quill 1 (flight
feathers), Beak 2, Leg 3, Eye 4. Shape numbers live in the cfg rig dict (bird.py BIRDS) and in the tables below.
"""
import math
import random

import bmesh
import bpy
from mathutils import Vector

F, Q, BK, LG, E = 0, 1, 2, 3, 4

# body loft, rump to beak base: (y, centre z, half width, half height, ridge raise)
STATIONS = [
    (0.105, 0.150, 0.020, 0.017, 0.000),
    (0.078, 0.152, 0.042, 0.038, 0.004),
    (0.040, 0.158, 0.057, 0.052, 0.006),
    (0.000, 0.168, 0.063, 0.058, 0.008),
    (-0.036, 0.180, 0.062, 0.060, 0.008),
    (-0.064, 0.194, 0.052, 0.054, 0.006),
    (-0.086, 0.210, 0.039, 0.043, 0.004),
    (-0.101, 0.227, 0.036, 0.038, 0.004),
    (-0.117, 0.241, 0.040, 0.037, 0.003),
    (-0.135, 0.245, 0.036, 0.032, 0.002),
    (-0.149, 0.240, 0.026, 0.024, 0.000),
]
SIDES = 8


# ------------------------------------------------------------------ feather layout (pure maths: bird.py uses it
# to place the feather-group bones before any mesh exists)

def _arm_pts(R):
    W = R["wing"]
    return [Vector(W[k]) for k in ("shoulder", "elbow", "wrist", "hand", "tip")]


def on_arm(R, x):
    """Point on the left arm polyline at world x (rest pose)."""
    pts = _arm_pts(R)
    for a, b in zip(pts, pts[1:]):
        if x <= b.x or b is pts[-1]:
            t = (x - a.x) / (b.x - a.x)
            return a.lerp(b, max(0.0, min(1.0, t)))
    return pts[-1]


def _dir(angle, dz=0.0):
    """Unit vector in the wing plane: angle degrees from +X (out) toward +Y (back)."""
    a = math.radians(angle)
    return Vector((math.cos(a), math.sin(a), dz)).normalized()


def wing_layout(R):
    """Left wing feathers: [{group, root, dir, length, width, thick, notch, mat, lift}], rest pose."""
    L = R["feathers"]
    out = []
    for group, rows in L.items():
        for x, ang, ln, w, kind in rows:
            r = on_arm(R, x)
            if kind == "covert":
                root = r + Vector((0, 0.004, 0.006))
                out.append({"group": group, "root": root, "dir": _dir(ang, -0.05), "length": ln, "width": w,
                            "thick": 0.011, "notch": False, "mat": F})
            else:
                root = r + Vector((0, 0.008, -0.003))
                out.append({"group": group, "root": root, "dir": _dir(ang, -0.03), "length": ln, "width": w,
                            "thick": 0.006, "notch": kind == "sec", "mat": Q})
    return out


def group_bones(R):
    """{group: (head, tail)} for the left feather-group bones: head at the mean root, along the mean feather."""
    groups = {}
    for f in wing_layout(R):
        if f["mat"] != Q:
            continue
        groups.setdefault(f["group"], []).append(f)
    out = {}
    for g, fs in groups.items():
        h = sum((f["root"] for f in fs), Vector()) / len(fs)
        d = sum((f["dir"] * f["length"] for f in fs), Vector()) / len(fs)
        out[g] = (h, h + d * 0.85)
    return out


def tail_layout(R):
    """Tail fan feathers, centre first: [(i, root, dir, length)] (i = -3..3, + = left)."""
    T = R["tail"]
    rng = random.Random(11)
    base = Vector((0.0, T["mid"][0] - 0.01, T["mid"][1] + 0.003))
    out = []
    for i in range(-T["n"], T["n"] + 1):
        a = math.radians(i * T["spread"])
        d = Vector((math.sin(a), math.cos(a), -0.14)).normalized()
        ln = T["length"] - 0.009 * abs(i) + rng.uniform(-0.01, 0.01)
        root = base + Vector((0.007 * i, 0, -0.002 * abs(i)))
        out.append((i, root, d, ln))
    return out


# ------------------------------------------------------------------ bmesh helpers (weights set as verts are made)

class Builder:
    def __init__(self, groups):
        self.bm = bmesh.new()
        self.dl = self.bm.verts.layers.deform.verify()
        self.gi = {g: i for i, g in enumerate(groups)}

    def v(self, co, w):
        """New vertex with weights w ({bone: weight} or callable(co) -> dict)."""
        vv = self.bm.verts.new(co)
        ww = w(Vector(co)) if callable(w) else w
        s = sum(ww.values())
        for k, x in ww.items():
            if x > 1e-4:
                vv[self.dl][self.gi[k]] = x / s
        return vv

    def f(self, vs, mat):
        fc = self.bm.faces.new(vs)
        fc.material_index = mat
        return fc

    def quads(self, r0, r1, mat, close=True):
        n = len(r0)
        for k in range(n if close else n - 1):
            k2 = (k + 1) % n
            self.f((r0[k], r0[k2], r1[k2], r1[k]), mat)

    def fan(self, ring, c, mat, flip=False):
        n = len(ring)
        for k in range(n):
            vs = (ring[k], ring[(k + 1) % n], c)
            self.f(vs[::-1] if flip else vs, mat)


def _ring(c, a, b, tilt, n=SIDES, top=0.0):
    """n-gon around c, a vertex at the top, plane tilted by `tilt` deg (+ = top leans forward)."""
    t = math.radians(tilt)
    up = Vector((0.0, -math.sin(t), math.cos(t)))
    out = []
    for k in range(n):
        th = 2 * math.pi * k / n
        r = Vector((a * math.sin(th), 0.0, 0.0)) + up * (b * math.cos(th))
        if k == 0:
            r += up * top
        out.append(c + r)
    return out


def _tube(B, pts, radii, w, mat, sides=5, up=Vector((0, 0, 1)), squash=1.0, caps=True):
    """Faceted tube through pts; w = weights (one dict/callable for all, or a list per point)."""
    rings = []
    for i, p in enumerate(pts):
        if i == 0:
            d = pts[1] - pts[0]
        elif i == len(pts) - 1:
            d = pts[-1] - pts[-2]
        else:
            d = (pts[i + 1] - pts[i]).normalized() + (pts[i] - pts[i - 1]).normalized()
        d = d.normalized()
        ref = up if abs(d.dot(up)) < 0.9 else Vector((1, 0, 0))
        v = d.cross(ref).normalized()
        u = v.cross(d).normalized()
        wi = w[i] if isinstance(w, list) else w
        rings.append([B.v(p + (u * math.cos(2 * math.pi * k / sides) * squash + v * math.sin(2 * math.pi * k / sides))
                          * radii[i], wi) for k in range(sides)])
    for i in range(len(rings) - 1):
        B.quads(rings[i], rings[i + 1], mat)
    if caps:
        wl = w[-1] if isinstance(w, list) else w
        w0 = w[0] if isinstance(w, list) else w
        B.fan(rings[-1], B.v(pts[-1] + (pts[-1] - pts[-2]).normalized() * radii[-1] * 0.6, wl), mat, flip=True)
        B.fan(rings[0], B.v(pts[0] - (pts[1] - pts[0]).normalized() * radii[0] * 0.6, w0), mat)
    return rings


def blade(B, root, d, length, width, w, mat, normal=Vector((0, 0, 1)), thick=0.006, notch=False, rng=None,
          root_w=0.6):
    """A pointed feather slab: narrow root, widest at ~45 %, a point (or a V notch) at the tip."""
    rng = rng or random.Random(0)
    d = d.normalized()
    n = (normal - d * normal.dot(d)).normalized()
    s = d.cross(n).normalized()                       # across the vane
    j = lambda k: 1.0 + rng.uniform(-k, k)            # noqa: E731  (ragged: every slab a bit different)
    L, W = length, width / 2
    tipx = rng.uniform(-0.25, 0.25) * W
    if notch:
        o2 = [(0, -W * root_w), (0.45 * L, -W * j(0.1)), (0.86 * L, -W * 0.8 * j(0.12)), (L * j(0.03), -W * 0.35),
              (0.9 * L, tipx * 0.3), (L * j(0.03), W * 0.35), (0.86 * L, W * 0.8 * j(0.12)), (0.45 * L, W * j(0.1)),
              (0, W * root_w)]
    else:
        o2 = [(0, -W * root_w), (0.45 * L, -W * j(0.1)), (0.8 * L, -W * 0.6 * j(0.15)), (L * j(0.04), tipx),
              (0.8 * L, W * 0.6 * j(0.15)), (0.45 * L, W * j(0.1)), (0, W * root_w)]
    h = thick / 2
    top = [B.v(root + d * u + s * v + n * h, w) for u, v in o2]
    bot = [B.v(root + d * u + s * v - n * h, w) for u, v in o2]
    B.f(top, mat)
    B.f(bot[::-1], mat)
    k = len(o2)
    for i in range(k):
        B.f((top[i], bot[i], bot[(i + 1) % k], top[(i + 1) % k]), mat)


def _octa(B, c, axes, w, mat):
    """Faceted gem: 6 points (+-each axis vector), 8 triangles."""
    a, b, cc = axes
    p = [B.v(c + a, w), B.v(c + b, w), B.v(c - a, w), B.v(c - b, w)]
    t, bo = B.v(c + cc, w), B.v(c - cc, w)
    for i in range(4):
        B.f((p[i], p[(i + 1) % 4], t), mat)
        B.f((p[(i + 1) % 4], p[i], bo), mat)


def _beak(B, rings, tip, w, mat):
    """Loft of open rings (bottom edge closed) ending in a point; ring 0 capped."""
    vr = [[B.v(p, w) for p in r] for r in rings]
    n = len(rings[0])
    for r0, r1 in zip(vr, vr[1:]):
        B.quads(r0, r1, mat)
    tv = B.v(tip, w)
    B.fan(vr[-1], tv, mat, flip=True)
    c = sum(rings[0], Vector()) / n
    B.fan(vr[0], B.v(c + Vector((0, 0.01, 0)), w), mat)


# ------------------------------------------------------------------ weights

def _seg_t(p, a, b):
    ab = b - a
    return max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))


def chain_w(Bn, chain, blend=0.3):
    """Weights along a bone chain: the nearest bone, blended with its neighbour near the joints."""
    def fn(co):
        best, bt, bd = 0, 0.0, 1e9
        for i, n in enumerate(chain):
            a, b = Bn[n][0], Bn[n][1]
            t = _seg_t(co, a, b)
            dd = (a.lerp(b, t) - co).length
            if dd < bd:
                best, bt, bd = i, t, dd
        n = chain[best]
        if bt > 1 - blend and best + 1 < len(chain):
            k = (bt - (1 - blend)) / (2 * blend)
            return {n: 1 - k, chain[best + 1]: k}
        if bt < blend and best > 0:
            k = (blend - bt) / (2 * blend)
            return {n: 1 - k, chain[best - 1]: k}
        return {n: 1.0}
    return fn


# ------------------------------------------------------------------ build

def build(kind, cfg, Bn, groups):
    """The crow mesh object (vertex groups = `groups`, in order). Bn = {bone: (head, tail, parent, ...)}."""
    R = cfg["rig"]
    B = Builder(groups)
    rng = random.Random(5)
    body_w = chain_w(Bn, ["hips", "chest", "neck", "head"], 0.35)

    def bw(co):
        w = body_w(co)
        if co.y > 0.085:                           # rump: half on the tail root
            k = min(1.0, (co.y - 0.085) / 0.03) * 0.5
            w = {kk: x * (1 - k) for kk, x in w.items()}
            w["tail_1"] = w.get("tail_1", 0) + k
        return w

    # ---- body loft (tilt follows the axis so the neck rings stand square to it)
    rings = []
    for i, (y, z, a, b, top) in enumerate(STATIONS):
        p0 = STATIONS[max(0, i - 1)]
        p1 = STATIONS[min(len(STATIONS) - 1, i + 1)]
        tilt = -math.degrees(math.atan2(p1[1] - p0[1], -(p1[0] - p0[0])))
        rings.append([B.v(p, bw) for p in _ring(Vector((0, y, z)), a, b, tilt, top=top)])
    for r0, r1 in zip(rings, rings[1:]):
        B.quads(r0, r1, F)
    y, z = STATIONS[0][:2]
    B.fan(rings[0], B.v(Vector((0, y + 0.012, z)), bw), F)
    y, z = STATIONS[-1][:2]
    B.fan(rings[-1], B.v(Vector((0, y - 0.006, z)), bw), F, flip=True)

    # ---- beak: heavy faceted wedge, upper hooked over the lower
    hw = {"head": 1.0}
    up_r = []
    for y, s in ((-0.141, 1.0), (-0.178, 0.62), (-0.205, 0.32)):
        zt = 0.254 - (0.254 - 0.236) * (1 - s) * 1.2
        zm = 0.229 - 0.008 * (1 - s)
        up_r.append([Vector((-0.019 * s, y, zm)), Vector((-0.016 * s, y, zm + (zt - zm) * 0.55)),
                     Vector((0, y, zt)), Vector((0.016 * s, y, zm + (zt - zm) * 0.55)),
                     Vector((0.019 * s, y, zm))])
    _beak(B, up_r, Vector((0, -0.229, 0.214)), hw, BK)
    jw = {"jaw": 1.0}
    lo_r = []
    for y, s in ((-0.139, 1.0), (-0.178, 0.6), (-0.202, 0.3)):
        zm = 0.228 - 0.007 * (1 - s)
        lo_r.append([Vector((0.017 * s, y, zm)), Vector((0.012 * s, y, zm - 0.011 * s - 0.002)),
                     Vector((0, y, zm - 0.016 * s - 0.002)), Vector((-0.012 * s, y, zm - 0.011 * s - 0.002)),
                     Vector((-0.017 * s, y, zm))])
    _beak(B, lo_r, Vector((0, -0.214, 0.219)), jw, BK)
    # nasal bristles: two little blades lying forward over the beak base
    for sx in (1, -1):
        blade(B, Vector((sx * 0.010, -0.136, 0.251)), Vector((sx * 0.25, -1, -0.32)), 0.034, 0.016, hw, F,
              thick=0.005, rng=rng)

    # ---- eyes: pale gems, dark pupil gem in front
    for sx in (1, -1):
        c = Vector((sx * 0.031, -0.126, 0.252))
        out = Vector((sx, -0.25, 0.12)).normalized()
        t = Vector((0, -1, 0.05)).normalized()
        u = out.cross(t).normalized()
        _octa(B, c, (t * 0.0105, u * 0.0095, out * 0.007), hw, E)
        _octa(B, c + out * 0.0055 + t * 0.002, (t * 0.0042, u * 0.0042, out * 0.003), hw, BK)

    # ---- ragged feathers on the body: throat hackles, back ruffle, rump
    for i, (x, y, z, ln) in enumerate(((0.0, -0.096, 0.188, 0.055), (0.018, -0.090, 0.190, 0.05),
                                       (-0.018, -0.090, 0.190, 0.05), (0.03, -0.08, 0.19, 0.045),
                                       (-0.03, -0.08, 0.19, 0.045))):
        d = Vector((x * 4, 0.55, -1)).normalized()
        blade(B, Vector((x, y, z)), d, ln, 0.028, bw, F, normal=Vector((0, -1, -0.2)), thick=0.007, rng=rng)
    for x, y, z, ln in ((0.0, -0.05, 0.235, 0.07), (0.022, -0.035, 0.228, 0.06), (-0.022, -0.035, 0.228, 0.06),
                        (0.0, 0.0, 0.222, 0.065), (0.0, 0.05, 0.205, 0.06)):
        blade(B, Vector((x, y, z)), Vector((x * 3, 1, -0.12)), ln, 0.034, bw, F, thick=0.008, rng=rng)

    # ---- legs (root-parented: the body bobs over planted feet)
    for side, sx in (("L", 1), ("R", -1)):
        n = lambda s: "%s.%s" % (s, side)    # noqa: E731
        hip, knee = Bn[n("thigh")][0], Bn[n("thigh")][1]
        ankle, foot = Bn[n("shin")][1], Bn[n("tarsus")][1]
        # thigh "trousers": a thick feathered cone + shaggy blades hanging over the knee
        _tube(B, [hip + Vector((0, 0, 0.012)), knee], [0.024, 0.017], [{"hips": 0.5, n("thigh"): 0.5},
                                                                      {n("thigh"): 1.0}], F, sides=6)
        for k, (dx, dy) in enumerate(((0.012, -0.006), (0.004, 0.012), (0.016, 0.006))):
            blade(B, knee + Vector((sx * dx, dy, 0.022)), Vector((sx * 0.25, 0.25 * (k - 1), -1)), 0.045, 0.024,
                  {n("thigh"): 1.0}, F, normal=Vector((sx, 0, 0)), thick=0.006, rng=rng)
        # shin (feathered top, scaly below), tarsus
        mid = knee.lerp(ankle, 0.55)
        _tube(B, [knee, mid], [0.014, 0.011], {n("shin"): 1.0}, F, sides=6)
        _tube(B, [mid, ankle], [0.0085, 0.007], [{n("shin"): 1.0}, {n("shin"): 0.5, n("tarsus"): 0.5}], LG, sides=5)
        _tube(B, [ankle, foot + Vector((0, 0, 0.002))], [0.0068, 0.006],
              [{n("shin"): 0.5, n("tarsus"): 0.5}, {n("tarsus"): 0.6, n("toe"): 0.4}], LG, sides=5)
        # toes: tapered 4-sided prisms on the ground (bottom at z = 0), claws = the points
        tw = {n("toe"): 1.0}
        fz = foot.z
        for ang, ln in ((-22, 0.050), (0, 0.058), (22, 0.048), (180, 0.036)):
            a = math.radians(ang * sx)
            d = Vector((math.sin(a), -math.cos(a), 0))
            r0 = 0.0062
            pts = [Vector((foot.x, foot.y, fz)), Vector((foot.x, foot.y, r0)) + d * 0.012,
                   Vector((foot.x, foot.y, 0.0045)) + d * ln * 0.7, Vector((foot.x, foot.y, 0.002)) + d * ln]
            rr = [0.0062, 0.0058, 0.0044, 0.0018]
            for i in range(1, 4):
                pts[i].z = max(pts[i].z, rr[i] * 0.72)
            _tube(B, pts, rr, tw, LG, sides=4, up=Vector((0, 0, 1)))

    # ---- wings: leading-edge tubes ride the arm bones; feathers / coverts ride their group bones
    radii = {"wing_upper": (0.022, 0.017), "wing_fore": (0.016, 0.012), "wing_hand": (0.012, 0.009),
             "wing_tip": (0.009, 0.004)}
    for side, sx in (("L", 1), ("R", -1)):
        mir = lambda p: Vector((p.x * sx, p.y, p.z))   # noqa: E731
        for bn, (r0, r1) in radii.items():
            h, t = Bn["%s.%s" % (bn, side)][0], Bn["%s.%s" % (bn, side)][1]
            d = (t - h).normalized()
            _tube(B, [h - d * 0.008, t + d * 0.006], [r0, r1], {"%s.%s" % (bn, side): 1.0}, F, sides=5,
                  squash=0.6)
        frng = random.Random(21)                       # same raggedness on both sides
        for fth in wing_layout(R):
            w = {"%s.%s" % (fth["group"], side): 1.0}
            blade(B, mir(fth["root"]), mir(fth["dir"]), fth["length"], fth["width"], w, fth["mat"],
                  normal=Vector((0, 0, 1)), thick=fth["thick"], notch=fth["notch"], rng=frng)

    # ---- tail: notched fan (blends tail_2 -> tail_fan.L/R so it opens), coverts on tail_1
    trng = random.Random(31)
    nt = R["tail"]["n"]
    for i, root, d, ln in sorted(tail_layout(R), key=lambda e: -abs(e[0])):   # outer first: centre on top
        k = abs(i) / nt
        w = {"tail_2": 1 - k}
        if i:
            w["tail_fan.%s" % ("L" if i > 0 else "R")] = k
        blade(B, root, d, ln, 0.04, w, Q, normal=Vector((0, 0.14, 1)), thick=0.006, notch=True, rng=trng)
    for x, ln in ((0.0, 0.085), (0.016, 0.075), (-0.016, 0.075)):
        blade(B, Vector((x, 0.088, 0.158)), Vector((x * 4, 1, -0.2)), ln, 0.034, {"tail_1": 1.0}, F, thick=0.009,
              rng=trng)

    bm = B.bm
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(kind)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(kind, me)
    for g in groups:
        ob.vertex_groups.new(name=g)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    return ob
