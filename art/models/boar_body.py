"""Boar body (A1.5), built from code on the quadruped skeleton (no pack mesh): quadruped.py calls build(kind, cfg).

Heavy octagonal barrel lofted along the spine (high shoulder hump, bristle mane on the ridge), a long faceted wedge
snout ending in a flat octagonal nose disc, hex-tube legs that follow the rig's bones (thick hams, dark hooves), small
leaf ears, curved square-section tusks, a short tail with a bristle tuft, small red eye gems. Chunky low poly, no
spheres. Metres, Z up, faces -Y, feet on z = 0. Material slots Grey (fur), Pink (nose, hooves, ear insides),
Teeth (tusks), Eye; the painter (rat_paint.py) turns them into one atlas.

Shape numbers live in BOAR below (data, so a bigger or leaner boar is another dict).
"""
import math

import bmesh
import bpy
from mathutils import Vector

# body stations along the spine, rump to snout: (y, centre z, half width, half height, mane height, head tilt deg)
STATIONS = [
    (0.56, 0.62, 0.15, 0.17, 0.00, 0),
    (0.46, 0.63, 0.26, 0.26, 0.02, 0),
    (0.30, 0.64, 0.32, 0.30, 0.05, 0),
    (0.10, 0.65, 0.34, 0.32, 0.04, 0),
    (-0.10, 0.67, 0.35, 0.34, 0.08, 0),
    (-0.28, 0.69, 0.35, 0.35, 0.11, 0),
    (-0.45, 0.68, 0.30, 0.32, 0.08, 0),
    (-0.60, 0.66, 0.255, 0.28, 0.08, 4),
    (-0.76, 0.615, 0.22, 0.245, 0.05, 12),
    (-0.92, 0.56, 0.165, 0.195, 0.0, 20),
    (-1.08, 0.51, 0.13, 0.15, 0.0, 22),
    (-1.20, 0.478, 0.115, 0.122, 0.0, 22),
    (-1.27, 0.46, 0.11, 0.105, 0.0, 22),
]
SIDES = 8
NOSE = {"y": (-1.30, -1.355), "grow": 1.28}        # the pad rings: just past the snout, bigger, flat cap

LEG_R = {"front": (0.105, 0.088, 0.062, 0.056, 0.060), "hind": (0.145, 0.11, 0.07, 0.058, 0.062)}
TAIL_R = (0.036, 0.034, 0.028, 0.02, 0.014)


def _ring(c, a, b, tilt, n=SIDES, top_raise=0.0):
    """Points of an n-gon around centre c, vertex at the top, plane tilted forward-top by `tilt` degrees."""
    t = math.radians(tilt)
    up = Vector((0.0, -math.sin(t), math.cos(t)))
    out = []
    for k in range(n):
        th = 2 * math.pi * k / n
        r = Vector((a * math.sin(th), 0.0, 0.0)) + up * (b * math.cos(th))
        # the bristle ridge: the top vertex and a little of its neighbours stand up
        if k == 0:
            r += up * top_raise
        elif k in (1, n - 1):
            r += up * top_raise * 0.35
        out.append(c + r)
    return out


def _quads(bm, r0, r1, mat, close=True):
    n = len(r0)
    for k in range(n):
        k2 = (k + 1) % n if close else k + 1
        f = bm.faces.new((r0[k], r0[k2], r1[k2], r1[k]))
        f.material_index = mat


def _fan(bm, ring, centre, mat, flip=False):
    n = len(ring)
    for k in range(n):
        vs = (ring[k], ring[(k + 1) % n], centre)
        f = bm.faces.new(vs[::-1] if flip else vs)
        f.material_index = mat


def _verts(bm, pts):
    return [bm.verts.new(p) for p in pts]


def _tube(bm, pts, radii, mats, sides=6, squash=1.0, cap_start=False, cap_end=True):
    """Hex tube through pts (radius per point); mats[i] = material of the segment pts[i] -> pts[i+1]."""
    rings = []
    for i, p in enumerate(pts):
        if i == 0:
            d = pts[1] - pts[0]
        elif i == len(pts) - 1:
            d = pts[-1] - pts[-2]
        else:
            d = (pts[i + 1] - pts[i]).normalized() + (pts[i] - pts[i - 1]).normalized()
        d = d.normalized()
        u = Vector((1, 0, 0))
        v = d.cross(u).normalized()
        u = v.cross(d).normalized()
        rr = radii[i]
        rings.append(_verts(bm, [p + (u * math.cos(2 * math.pi * k / sides) * squash
                                       + v * math.sin(2 * math.pi * k / sides)) * rr for k in range(sides)]))
    for i in range(len(rings) - 1):
        _quads(bm, rings[i], rings[i + 1], mats[i])
    if cap_end:
        _fan(bm, rings[-1], bm.verts.new(pts[-1]), mats[-1], flip=True)
    if cap_start:
        _fan(bm, rings[0], bm.verts.new(pts[0]), mats[0])
    return rings


def _prism_curve(bm, pts, widths, mat):
    """A square-section tapering horn through pts, ending in a point."""
    rings = []
    for i, p in enumerate(pts[:-1]):
        d = (pts[i + 1] - p).normalized()
        u = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized()
        v = d.cross(u).normalized()
        w = widths[i]
        rings.append(_verts(bm, [p + (u + v) * w, p + (-u + v) * w, p + (-u - v) * w, p + (u - v) * w]))
    for i in range(len(rings) - 1):
        _quads(bm, rings[i], rings[i + 1], mat)
    tip = bm.verts.new(pts[-1])
    for k in range(4):
        f = bm.faces.new((rings[-1][k], rings[-1][(k + 1) % 4], tip))
        f.material_index = mat
    f = bm.faces.new(rings[0][::-1])
    f.material_index = mat


def build(kind, cfg, skeleton_points):
    """The boar body object (one mesh, flat placeholder materials Grey / Pink / Teeth / Eye by index 0..3)."""
    R = cfg["rig"]
    B = skeleton_points(R)
    bm = bmesh.new()
    G, P, T, E = 0, 1, 2, 3

    # ---- barrel + head, ring by ring
    rings = []
    for i, (y, z, a, b, mane, tilt) in enumerate(STATIONS):
        raise_ = mane * (1.7 if i % 2 == 0 else 0.7)
        rings.append(_verts(bm, _ring(Vector((0, y, z)), a, b, tilt, top_raise=raise_)))
    for i in range(len(rings) - 1):
        _quads(bm, rings[i], rings[i + 1], G)
    y, z, a, b, _m, tilt = STATIONS[0]
    _fan(bm, rings[0], bm.verts.new(Vector((0, y + 0.02, z))), G)          # rump cap (closed behind the tail)
    # ---- nose disc: a bigger, flat, faceted pad
    y, z, a, b, _m, tilt = STATIONS[-1]
    t = math.radians(tilt)
    fwd = Vector((0.0, -math.cos(t), -math.sin(t)))
    c0 = Vector((0, y, z))
    pad = []
    for k, dist in enumerate((0.03, 0.085)):
        pad.append(_verts(bm, _ring(c0 + fwd * dist, a * NOSE["grow"], b * NOSE["grow"] * 1.05, tilt)))
    _quads(bm, rings[-1], pad[0], P)
    _quads(bm, pad[0], pad[1], P)
    _fan(bm, pad[1], bm.verts.new(c0 + fwd * 0.09), P, flip=True)
    # nostrils: two dark notches on the face of the disc (small flat quads sunk in)
    # (left to the painter: the disc is Pink, its AO and noise give the holes)

    # ---- legs
    for leg in ("front", "hind"):
        for s in ("L", "R"):
            ns = ["%s_%s.%s" % (leg, n, s) for n in ("upper", "lower", "cannon", "foot")]
            pts = [B[ns[0]][0], B[ns[1]][0], B[ns[2]][0], B[ns[3]][0], B[ns[3]][1]]
            pts[0] = pts[0] + Vector((0, 0, 0.04))                               # start inside the body
            toe = pts[-1].copy()
            toe.z = 0.0
            pts.append(toe)
            radii = list(LEG_R[leg]) + [LEG_R[leg][-1] * 0.92]
            # the foot bones' two segments are the hoof: Pink; the last ring drops to the ground
            _tube(bm, pts, radii, [G, G, G, P, P], sides=6, squash=0.9)

    # ---- tail
    tl = [B["tail_%d" % (i + 1)] for i in range(len([n for n in B if n.startswith("tail_")]))]
    pts = [tl[0][0] - (tl[0][1] - tl[0][0]).normalized() * 0.08] + [x[0] for x in tl] + [tl[-1][1]]
    radii = TAIL_R[: len(pts)]
    _tube(bm, pts, radii, [G] * (len(pts) - 1), sides=5)
    end = pts[-1]
    d = (end - pts[-2]).normalized()
    for k in range(5):                                     # tuft: five bristle blades fanning off the tip
        th = 2 * math.pi * k / 5
        side = Vector((math.cos(th), 0, math.sin(th)))
        tip = end + d * 0.11 + side * 0.07 + Vector((0, 0, -0.03))
        w = side.cross(d).normalized() * 0.02
        base = end - d * 0.01
        bv = _verts(bm, [base + w, base - w, base + side * 0.02])
        tv = bm.verts.new(tip)
        for j in range(3):
            f = bm.faces.new((bv[j], bv[(j + 1) % 3], tv))
            f.material_index = G
        bm.faces.new(bv[::-1]).material_index = G

    # ---- ears: small flat leaves, grey back, pink front
    if "ears" in R:
        e = R["ears"]
        for sx in (1, -1):
            r = Vector((e["root"][0] * sx, e["root"][1], e["root"][2]))
            tp = Vector((e["tip"][0] * sx, e["tip"][1], e["tip"][2]))
            d = (tp - r)
            wv = Vector((0.0, 0.62, -0.18)).cross(d).normalized() * 0.062
            nv = d.cross(wv).normalized() * 0.022 * sx * -1
            a_, b_ = r - wv, r + wv
            mid = r + d * 0.45
            m1, m2 = mid - wv * 1.25, mid + wv * 1.25
            fa = _verts(bm, [a_, m1, tp, m2, b_])
            ba = _verts(bm, [p - nv * 2 for p in (a_, m1, tp, m2, b_)])
            front = bm.faces.new(fa if sx > 0 else fa[::-1])
            front.material_index = P
            back = bm.faces.new(ba[::-1] if sx > 0 else ba)
            back.material_index = G
            for k in range(4):
                f = bm.faces.new((fa[k], ba[k], ba[k + 1], fa[k + 1]) if sx > 0 else (fa[k + 1], ba[k + 1], ba[k], fa[k]))
                f.material_index = G
            f = bm.faces.new((fa[4], ba[4], ba[0], fa[0]) if sx > 0 else (fa[0], ba[0], ba[4], fa[4]))
            f.material_index = G

    # ---- tusks: two curved square horns rising out of the lower jaw, pointing up and forward
    for sx in (1, -1):
        pts = [Vector((sx * x, y_, z_)) for x, y_, z_ in
               ((0.095, -1.10, 0.425), (0.145, -1.16, 0.44), (0.19, -1.20, 0.50), (0.205, -1.205, 0.60),
                (0.185, -1.19, 0.70))]
        _prism_curve(bm, pts, (0.036, 0.031, 0.025, 0.017), T)

    # ---- eyes: small sunken octahedra, sick red
    for sx in (1, -1):
        c = Vector((sx * 0.138, -0.93, 0.645))
        out = Vector((sx, -0.25, 0.1)).normalized()
        t_ = Vector((0, -1, 0.1)).normalized()
        u_ = out.cross(t_).normalized()
        ev = _verts(bm, [c + out * 0.026, c + t_ * 0.05, c + u_ * 0.032, c - t_ * 0.04, c - u_ * 0.032, c - out * 0.03])
        ring = [ev[1], ev[2], ev[3], ev[4]]
        for k in range(4):
            a_, b_ = ring[k], ring[(k + 1) % 4]
            for tri in ((ev[0], a_, b_), (ev[5], b_, a_)):
                f = bm.faces.new(tri if sx < 0 else tri[::-1])
                f.material_index = E

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(kind)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(kind, me)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    ob.select_set(True)
    return ob
