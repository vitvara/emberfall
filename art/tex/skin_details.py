"""Skin details for hero bodies: freckles, weathering, scars, woad war paint, tattoos.

Each is an overlay on a body's own UVs, painted where things are ON THE BODY (every texel's 3D point, game
space: metres, y up, the face toward +z), so marks are round, lines run straight over UV seams and the same
recipe fits every body (human man/woman, elf man/woman). Writes assets/chars/skin/<detail>_<body>.png:
rgb = a colour multiplier / 2 (0.5 = no change), a = how much (the layering shader: skin *= mix(1, rgb*2, a)).

    blender -b --python art/tex/skin_details.py -- [details=freckles,weathered,...] [bodies=male,...] [res=1024]
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector, kdtree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
Q = os.path.join(ROOT, "assets", "models", "quaternius")
BODIES = {
    "male": os.path.join(Q, "base", "Superhero_Male_FullBody.gltf"),
    "female": os.path.join(Q, "base", "Superhero_Female_FullBody.gltf"),
    "elf_male": os.path.join(Q, "Elf_Male.glb"),
    "elf_female": os.path.join(Q, "Elf_Female.glb"),
}
DETAILS = ["freckles", "weathered", "scars", "woad", "tattoo"]
OUT = os.path.join(ROOT, "assets", "chars", "skin")


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return dict(x.split("=", 1) for x in a if "=" in x)


def g(v):
    """Blender (z up) -> game (y up, front +z)."""
    return np.array([v[0], v[2], -v[1]])


# ------------------------------------------------------------------ the body, rasterised

def load(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if path.endswith(".gltf") or path.endswith(".glb"):
        bpy.ops.import_scene.gltf(filepath=path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and not o.name.startswith("Icosphere")]
    body = next(o for o in meshes if o.name.lower().startswith("superhero") or o.name.endswith("_Body"))
    eyes = next((o for o in meshes if o.name.endswith("Eyes")), None)
    bones = {b.name: g(arm.matrix_world @ b.head_local) for b in arm.data.bones}
    return body, eyes, bones


def raster(body, res):
    """Per texel: game-space point P (res, res, 3), normal N, and a mask of texels on the body."""
    me = body.data
    me.calc_loop_triangles()
    uv = me.uv_layers[0].data
    mw = body.matrix_world
    nw = mw.to_3x3().inverted().transposed()
    vp = np.array([g(mw @ v.co) for v in me.vertices])
    vn = np.array([g((nw @ v.normal).normalized()) for v in me.vertices])
    P = np.zeros((res, res, 3), np.float32)
    N = np.zeros((res, res, 3), np.float32)
    M = np.zeros((res, res), bool)
    for t in me.loop_triangles:
        uvs = np.array([uv[l].uv[:] for l in t.loops])
        px = uvs[:, 0] * res - 0.5
        py = (1.0 - uvs[:, 1]) * res - 0.5          # (rows from the top, as the game samples it)
        x0, x1 = int(max(math.floor(px.min()), 0)), int(min(math.ceil(px.max()), res - 1))
        y0, y1 = int(max(math.floor(py.min()), 0)), int(min(math.ceil(py.max()), res - 1))
        if x1 < x0 or y1 < y0:
            continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        d = (py[1] - py[2]) * (px[0] - px[2]) + (px[2] - px[1]) * (py[0] - py[2])
        if abs(d) < 1e-12:
            continue
        a = ((py[1] - py[2]) * (xs - px[2]) + (px[2] - px[1]) * (ys - py[2])) / d
        b = ((py[2] - py[0]) * (xs - px[2]) + (px[0] - px[2]) * (ys - py[2])) / d
        c = 1.0 - a - b
        inside = (a >= -0.02) & (b >= -0.02) & (c >= -0.02)
        if not inside.any():
            continue
        vi = t.vertices
        w = np.stack([a, b, c], -1)[inside]
        P[ys[inside], xs[inside]] = w @ vp[list(vi)]
        nn = w @ vn[list(vi)]
        N[ys[inside], xs[inside]] = nn / np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-6)
        M[ys[inside], xs[inside]] = True
    return P, N, M


def landmarks(P, M, eyes, bones):
    L = {"bones": bones}
    hd = bones["Head"]
    ev = np.array([g(eyes.matrix_world @ v.co) for v in eyes.data.vertices]) if eyes else None
    if ev is not None and len(ev):
        L["eye_l"] = ev[ev[:, 0] > 0].mean(0)
        L["eye_r"] = ev[ev[:, 0] < 0].mean(0)
    else:
        L["eye_l"] = hd + np.array([0.032, 0.095, 0.07])
        L["eye_r"] = hd + np.array([-0.032, 0.095, 0.07])
    L["eye_y"] = float((L["eye_l"][1] + L["eye_r"][1]) * 0.5)
    pts = P[M]
    ctr = pts[(np.abs(pts[:, 0]) < 0.01) & (pts[:, 1] > hd[1] - 0.1) & (pts[:, 1] < L["eye_y"] + 0.12)]
    face = ctr[ctr[:, 2] > hd[2]]
    L["nose"] = face[np.argmax(face[:, 2])]                                  # the nose's tip
    low = face[(face[:, 1] < L["nose"][1] - 0.01)]
    chin_z = low[:, 2].max()
    neck = ctr[ctr[:, 1] < hd[1] - 0.065]
    neck_z = neck[:, 2].max() if len(neck) else hd[2]
    under = low[low[:, 2] > (chin_z + neck_z) * 0.5]
    L["chin_y"] = float(under[:, 1].min())
    L["face"] = (L["eye_y"] - L["chin_y"]) / 0.118                           # (this face's size, the man's = 1)
    L["mouth_y"] = L["eye_y"] - 0.063 * L["face"]
    L["front_z"] = float(face[:, 2].max())
    return L


# ------------------------------------------------------------------ painting helpers

def noise3(P, f, seed=0):
    """Smooth-ish value noise over 3D points (sum of a few random plane waves), 0..1."""
    rng = np.random.default_rng(seed)
    acc = np.zeros(P.shape[:-1], np.float32)
    for _ in range(6):
        k = rng.normal(size=3)
        k = k / np.linalg.norm(k) * f * rng.uniform(0.6, 1.4)
        acc += np.sin(P @ k + rng.uniform(0, 6.28))
    return 0.5 + 0.5 * acc / 6.0 * 2.2


def seg_dist(P, a, b):
    a, b = np.asarray(a, np.float32), np.asarray(b, np.float32)
    ab = b - a
    t = np.clip(((P - a) @ ab) / max(float(ab @ ab), 1e-9), 0, 1)
    return np.linalg.norm(P - (a + t[..., None] * ab), axis=-1), t


def poly_dist(P, pts):
    d = np.full(P.shape[:-1], 9.0, np.float32)
    for i in range(len(pts) - 1):
        d = np.minimum(d, seg_dist(P, pts[i], pts[i + 1])[0])
    return d


def smooth(x, e0, e1):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def onto(P, M, xy, front=True):
    """The body point nearest the front (or back) at (x, y): a line drawn on the face from 2D points."""
    x, y = xy
    pts = P[M]
    sel = pts[(np.abs(pts[:, 0] - x) < 0.004) & (np.abs(pts[:, 1] - y) < 0.004)]
    if not len(sel):
        return np.array([x, y, 0.0])
    return sel[np.argmax(sel[:, 2])] if front else sel[np.argmin(sel[:, 2])]


class Layer:
    def __init__(self, res):
        self.rgb = np.full((res, res, 3), 0.5, np.float32)
        self.a = np.zeros((res, res), np.float32)

    def put(self, cover, mult):
        """Lay a colour multiplier where cover (0..1) is: over what is there."""
        cover = np.clip(cover, 0, 1).astype(np.float32)
        m = np.asarray(mult, np.float32) * 0.5
        na = cover + self.a * (1 - cover)
        w = np.where(na > 1e-6, cover / np.maximum(na, 1e-6), 0)[..., None]
        self.rgb = self.rgb * (1 - w) + m * w
        self.a = na

    def save(self, path, M):
        res = self.a.shape[0]
        img = np.concatenate([self.rgb, (self.a * M)[..., None]], -1)
        # (grow the paint a few texels past the body's UV islands: no dark seams in mipmaps)
        for _ in range(4):
            empty = img[..., 3] <= 0
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                sh = np.roll(img, (dy, dx), (0, 1))
                fill = empty & (sh[..., 3] > 0) & ~M
                img[fill] = sh[fill]
        im = bpy.data.images.new("o", res, res, alpha=True)
        im.pixels = img[::-1].ravel()
        im.filepath_raw = path
        im.file_format = "PNG"
        im.save()


# ------------------------------------------------------------------ the details

def freckles(P, N, M, L, lay, seed):
    rng = np.random.default_rng(seed)
    hd = L["bones"]["Head"]
    s = L["face"]
    ey = L["eye_y"]
    # where: the cheeks and the bridge of the nose, thick; the shoulders, upper back and arms, thinner
    face = (smooth(N[..., 2], 0.1, 0.5) * np.exp(-((P[..., 1] - (ey - 0.03 * s)) / (0.026 * s)) ** 2)
            * np.exp(-(P[..., 0] / (0.05 * s)) ** 2) * (P[..., 2] > hd[2]))
    sh = L["bones"]["spine_03"]
    body = (smooth(P[..., 1], sh[1] - 0.06, sh[1] + 0.1) * (P[..., 1] < L["bones"]["neck_01"][1] + 0.01)) * 0.25
    dens = (face + body) * M
    idx = np.flatnonzero(dens.ravel() > 0.01)
    w = dens.ravel()[idx]
    n = 900
    pick = rng.choice(idx, size=n, replace=True, p=w / w.sum())
    pts = P.reshape(-1, 3)[pick]
    kd = kdtree.KDTree(n)
    for i, p in enumerate(pts):
        kd.insert(Vector(p), i)
    kd.balance()
    rad = rng.uniform(0.0007, 0.0019, n)
    stren = rng.uniform(0.35, 0.8, n)
    cover = np.zeros(M.shape, np.float32)
    flat = np.flatnonzero((M & (dens > 0.005)).ravel())
    Pf = P.reshape(-1, 3)
    cf = cover.ravel()
    for i in flat:
        co, j, d = kd.find(Vector(Pf[i]))
        if d < rad[j] * 1.4:
            cf[i] = stren[j] * (1 - smooth(d, rad[j] * 0.6, rad[j] * 1.4))
    lay.put(cf.reshape(M.shape), (0.52, 0.33, 0.22))


def weathered(P, N, M, L, lay, seed):
    s = L["face"]
    ey = L["eye_y"]
    hd = L["bones"]["Head"]
    front = smooth(N[..., 2], 0.2, 0.6) * (P[..., 2] > hd[2])
    # a ruddy, sun-worn face: cheeks and the nose redder
    red = (np.exp(-((P[..., 1] - (ey - 0.035 * s)) / (0.025 * s)) ** 2) * smooth(np.abs(P[..., 0]), 0.012, 0.03)
           * np.exp(-((np.abs(P[..., 0]) - 0.035 * s) / (0.02 * s)) ** 2))
    nose = np.exp(-(np.linalg.norm(P - L["nose"], axis=-1) / (0.014 * s)) ** 2)
    lay.put((red + nose * 0.8) * front * 0.6, (1.15, 0.78, 0.74))
    lines = np.zeros(M.shape, np.float32)
    # forehead lines: three, gently wavy, fading at their ends
    for k, dy in enumerate((0.034, 0.044, 0.054)):
        yy = ey + dy * s + 0.0015 * np.sin(P[..., 0] * 70 + k)
        d = np.abs(P[..., 1] - yy)
        lines += (1 - smooth(d, 0.0004, 0.0011)) * (1 - smooth(np.abs(P[..., 0]), 0.022 * s, 0.042 * s)) * front * 0.8
    # crow's feet: three short rays out from each eye's outer corner
    for e, sg in ((L["eye_l"], 1), (L["eye_r"], -1)):
        c = e + np.array([sg * 0.022 * s, 0.0, -0.012 * s])
        for ang in (-0.45, 0.0, 0.45):
            dv = np.array([sg * math.cos(ang), math.sin(ang), -0.35]) * 0.014 * s
            d, t = seg_dist(P, c, c + dv)
            lines += (1 - smooth(d, 0.0004, 0.001)) * (1 - t) * 0.8
    # the folds from the nose's wings down past the mouth's corners, and lines under the eyes
    for sg in (1, -1):
        pts = [onto(P, M, (sg * x * s, ey + y * s)) for x, y in
               ((0.016, -0.045), (0.024, -0.058), (0.028, -0.07), (0.029, -0.08))]
        lines += (1 - smooth(poly_dist(P, pts), 0.0005, 0.0014)) * 0.75 * front
        e = L["eye_l"] if sg > 0 else L["eye_r"]
        pts = [onto(P, M, (e[0] + sg * x * s, e[1] + y * s)) for x, y in ((-0.012, -0.012), (0.0, -0.016), (0.014, -0.012))]
        lines += (1 - smooth(poly_dist(P, pts), 0.0004, 0.0011)) * 0.55
    lay.put(np.clip(lines, 0, 1) * 0.85, (0.45, 0.32, 0.28))
    # weathered hands and forearms: a little darker, blotchy
    b = L["bones"]
    arm = np.zeros(M.shape, np.float32)
    for sd in ("l", "r"):
        d, t = seg_dist(P, b["lowerarm_" + sd], b["hand_" + sd] + (b["hand_" + sd] - b["lowerarm_" + sd]) * 0.4)
        arm += (d < 0.07) * smooth(t, 0.2, 0.6)
    lay.put(arm * (0.25 + 0.35 * noise3(P, 120, seed)) * 0.6, (0.82, 0.7, 0.6))


def scars(P, N, M, L, lay, seed):
    s = L["face"]
    ey = L["eye_y"]
    b = L["bones"]

    def scar(pts, w, stitches=0):
        d = poly_dist(P, pts)
        core = 1 - smooth(d, w * 0.35, w)
        rim = (1 - smooth(d, w, w * 2.2)) - core
        lay.put(rim * 0.75, (0.72, 0.42, 0.42))       # (the pink, puckered edge)
        lay.put(core * 0.95, (1.45, 1.22, 1.15))      # (the pale, healed line)
        for i in range(stitches):
            k = (i + 0.5) / stitches
            seg = int(k * (len(pts) - 1))
            u = k * (len(pts) - 1) - seg
            c = pts[seg] * (1 - u) + pts[seg + 1] * u
            tang = pts[seg + 1] - pts[seg]
            tang = tang / max(np.linalg.norm(tang), 1e-6)
            nrm = np.cross(tang, np.array([0, 0, 1.0]))
            nrm = nrm / max(np.linalg.norm(nrm), 1e-6)
            dd, _ = seg_dist(P, c - nrm * w * 2.2, c + nrm * w * 2.2)
            lay.put((1 - smooth(dd, w * 0.2, w * 0.55)) * 0.8, (0.6, 0.4, 0.4))

    # over the left brow, down the cheek (the eye spared)
    e = L["eye_l"]
    scar([onto(P, M, (e[0] + x * s, e[1] + y * s)) for x, y in
          ((-0.006, 0.034), (0.002, 0.018), (0.008, -0.014), (0.013, -0.03), (0.016, -0.044))], 0.0013 * s, 4)
    # across the chest, from the left collarbone down to the right ribs
    c3 = b["spine_03"]
    scar([onto(P, M, (x, c3[1] + y)) for x, y in ((0.11, 0.13), (0.05, 0.08), (-0.01, 0.03), (-0.07, -0.03), (-0.11, -0.07))],
         0.0022, 7)
    # three claw marks across the right forearm's outside
    la, hd = b["lowerarm_r"], b["hand_r"]
    for k in range(3):
        t0 = 0.25 + k * 0.12
        a = la + (hd - la) * t0
        c = la + (hd - la) * (t0 + 0.16)
        top = np.array([0, 1.0, 0])
        scar([a + top * 0.045 + np.array([0, 0, 0.02]), c + top * 0.05 + np.array([0, 0, -0.02])], 0.0016)


def woad(P, N, M, L, lay, seed):
    s = L["face"]
    ey = L["eye_y"]
    hd = L["bones"]["Head"]
    b = L["bones"]
    blue = (0.16, 0.3, 0.95)
    rag = noise3(P, 900, seed)
    # a band across the eyes, temple to temple, ragged edges
    face = smooth(P[..., 2], hd[2] - 0.02, hd[2] + 0.01) * (np.abs(P[..., 1] - hd[1]) < 0.2)
    band = 1 - smooth(np.abs(P[..., 1] - (ey + 0.002)) + (rag - 0.5) * 0.006, 0.009 * s, 0.013 * s)
    lay.put(band * face * 0.9, blue)
    # three stripes down the chin from the lower lip
    for x in (-0.011, 0.0, 0.011):
        stripe = (1 - smooth(np.abs(P[..., 0] - x * s) + (rag - 0.5) * 0.002, 0.0022 * s, 0.0035 * s))
        span = smooth(P[..., 1], L["chin_y"] - 0.006, L["chin_y"] + 0.002) * (1 - smooth(P[..., 1], L["mouth_y"] - 0.012 * s, L["mouth_y"] - 0.008 * s))
        lay.put(stripe * span * (P[..., 2] > hd[2] + 0.03) * 0.9, blue)
    # two bands round each upper arm, and spirals of dots on the shoulders
    for sd in ("l", "r"):
        ua, la = b["upperarm_" + sd], b["lowerarm_" + sd]
        d, t = seg_dist(P, ua, la)
        near = d < 0.08
        for tc in (0.45, 0.6):
            lay.put((1 - smooth(np.abs(t - tc) + (rag - 0.5) * 0.02, 0.025, 0.045)) * near * 0.85, blue)
        for k in range(9):
            ang = k * 0.9
            rr = 0.012 + k * 0.004
            c = ua + (la - ua) * 0.12 + np.array([0, math.cos(ang) * rr + 0.05, math.sin(ang) * rr])
            dd = np.linalg.norm(P - c, axis=-1)
            lay.put((1 - smooth(dd, 0.003, 0.0045)) * 0.8, blue)


def tattoo(P, N, M, L, lay, seed):
    b = L["bones"]
    ink = (0.16, 0.2, 0.32)
    # a tribal band round the left upper arm: two rims and a zigzag of thorns between them
    ua, la = b["upperarm_l"], b["lowerarm_l"]
    d, t = seg_dist(P, ua, la)
    near = d < 0.08
    axis = (la - ua) / np.linalg.norm(la - ua)
    rel = P - ua
    ang = np.arctan2(rel[..., 2], rel[..., 1])                 # (around the arm)
    u = (t - 0.3) / 0.25                                       # 0..1 across the band
    rim = (1 - smooth(np.abs(u - 0.0), 0.04, 0.09)) + (1 - smooth(np.abs(u - 1.0), 0.04, 0.09))
    zig = np.abs(((ang / (2 * np.pi)) * 12) % 1.0 - 0.5) * 2        # 0..1 triangle wave
    thorn = (1 - smooth(np.abs(u - (0.15 + 0.7 * zig)), 0.05, 0.11)) * (u > 0) * (u < 1)
    lay.put(np.clip(rim + thorn, 0, 1) * near * 0.9, ink)
    # a sun-sigil on the right shoulder: a ring and eight flame rays
    c = b["upperarm_r"] + np.array([0.0, 0.06, 0.03])
    v = P - c
    r = np.linalg.norm(v, axis=-1)
    ring = (1 - smooth(np.abs(r - 0.022), 0.0018, 0.0035))
    a = np.arctan2(v[..., 2], v[..., 0])
    ray = (1 - smooth(np.abs(((a / (2 * np.pi)) * 8) % 1.0 - 0.5), 0.08, 0.16)) * smooth(r, 0.026, 0.03) * (1 - smooth(r, 0.036, 0.046))
    dot = 1 - smooth(r, 0.006, 0.009)
    near_s = np.linalg.norm(P - b["upperarm_r"], axis=-1) < 0.12
    lay.put(np.clip(ring + ray + dot, 0, 1) * near_s * (v[..., 1] > -0.06) * 0.9, ink)
    # runes down the left forearm's inside: a column of small marks
    la2, hd2 = b["lowerarm_l"], b["hand_l"]
    for k in range(5):
        cc = la2 + (hd2 - la2) * (0.25 + k * 0.13) + np.array([0, -0.005, 0.045])
        bar, _ = seg_dist(P, cc + np.array([-0.008, 0, 0]), cc + np.array([0.008, 0, 0]))
        tick, _ = seg_dist(P, cc + np.array([0.0, 0, 0]), cc + np.array([(k % 2 - 0.5) * 0.012, 0.0, 0.006]))
        lay.put((1 - smooth(np.minimum(bar, tick), 0.0011, 0.002)) * 0.85, ink)


PAINT = {"freckles": freckles, "weathered": weathered, "scars": scars, "woad": woad, "tattoo": tattoo}


def main():
    a = args()
    res = int(a.get("res", "1024"))
    details = a.get("details", ",".join(DETAILS)).split(",")
    bodies = a.get("bodies", ",".join(BODIES)).split(",")
    os.makedirs(OUT, exist_ok=True)
    for key in bodies:
        body, eyes, bones = load(BODIES[key])
        P, N, M = raster(body, res)
        L = landmarks(P, M, eyes, bones)
        print("[skin] %s: eyes y %.3f, chin y %.3f, face %.2f" % (key, L["eye_y"], L["chin_y"], L["face"]))
        for i, dt in enumerate(details):
            lay = Layer(res)
            PAINT[dt](P, N, M, L, lay, 7 + i)
            lay.save(os.path.join(OUT, "%s_%s.png" % (dt, key)), M)
            print("[skin]   %s_%s.png" % (dt, key))


main()
