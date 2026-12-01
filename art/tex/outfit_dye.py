"""Dye maps for the downloaded prebuilt outfits (Quaternius "Modular Character Outfits - Fantasy", CC0):
Ranger and Peasant, man and woman. NPCs wear them recoloured and patterned (shaders/outfit_dye.gdshader).

For each outfit's texture atlas:
  regions: every texel's material region (main cloth, second cloth, leather, metal, trim, skin...), found by
    clustering each texel's colour in BOTH the pack's colourings (base + its variant) and its metalness: parts
    the artist painted alike in one colouring but not in the other come apart. Soft weights in two RGBA
    images (8 regions), so mipmaps blend them.
  pos: for each body (man, woman), the rest-pose point on the body every texel is painted on (game space,
    metres), so stripes and checks run across UV seams and move with the cloth.
Writes assets/chars/outfit/<outfit>_regions_{a,b}.png, <outfit>_<sex>_pos.exr, <outfit>.json (region names,
their mean colours, the position maps' bounds) and art/out/<outfit>_regions.png (a preview, regions coloured).

    blender -b --python art/tex/outfit_dye.py -- [outfits=Ranger,Peasant] [res=1024] [k=8]
"""
import json
import math
import os
import sys

import bpy
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "assets", "models", "quaternius", "outfits")
OUT = os.path.join(ROOT, "assets", "chars", "outfit")
PREVIEW = os.path.join(ROOT, "art", "out")
## Per outfit clustering: Peasant's browns are close (fewer regions, colour over light, more smoothing).
TUNE = {"Peasant": {"k": 6, "absw": 0.25, "its": 4, "rad": 2}}
VARIANT = {"Ranger": "T_Ranger_3_BaseColor.png", "Peasant": "T_Peasant_2_BaseColor.png"}


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return dict(x.split("=", 1) for x in a if "=" in x)


def load_img(path, res):
    im = bpy.data.images.load(path)
    im.scale(res, res)
    a = np.array(im.pixels[:], np.float32).reshape(res, res, 4)[::-1]   # (rows from the top)
    bpy.data.images.remove(im)
    return a


def save_png(path, arr):
    h, w = arr.shape[:2]
    im = bpy.data.images.new("o", w, h, alpha=True)
    im.pixels = arr[::-1].astype(np.float32).ravel()
    im.filepath_raw = path
    im.file_format = "PNG"
    im.save()
    bpy.data.images.remove(im)


def save_exr(path, arr):
    h, w = arr.shape[:2]
    im = bpy.data.images.new("o", w, h, alpha=True, float_buffer=True)
    im.pixels = arr[::-1].astype(np.float32).ravel()
    im.filepath_raw = path
    im.file_format = "OPEN_EXR"
    im.use_half_precision = True
    im.save()
    bpy.data.images.remove(im)


def kmeans(X, k, iters=30, seed=3):
    rng = np.random.default_rng(seed)
    C = X[rng.choice(len(X), k, replace=False)]
    for _ in range(iters):     # (k-means++ would be nicer; a few restarts below instead)
        d = ((X[:, None, :] - C[None]) ** 2).sum(-1)
        lab = d.argmin(1)
        for j in range(k):
            if (lab == j).any():
                C[j] = X[lab == j].mean(0)
    return C, lab, float(((X - C[lab]) ** 2).sum())


def regions(name, res, k, absw=0.6, smooth_its=2, rad=1):
    base = load_img(os.path.join(SRC, "T_%s_BaseColor.png" % name), res)[..., :3]
    var = load_img(os.path.join(SRC, VARIANT[name]), res)[..., :3]
    orm = load_img(os.path.join(SRC, "T_%s_ORM.png" % name), res)[..., :3]
    # features: both colourings (sRGB), metalness; the light taken out a little (painted shading is not a part)
    lb = base.mean(-1, keepdims=True) + 0.05
    lv = var.mean(-1, keepdims=True) + 0.05
    F = np.concatenate([base / lb * 0.35, var / lv * 0.35, base * absw, var * absw, orm[..., 2:3] * 1.2], -1)
    X = F.reshape(-1, F.shape[-1])
    sub = X[np.random.default_rng(0).choice(len(X), 60000, replace=False)]
    best = None
    for seed in range(4):
        C, _, err = kmeans(sub, k, seed=seed)
        if best is None or err < best[1]:
            best = (C, err)
    C = best[0]
    lab = np.zeros(len(X), np.int32)
    for i in range(0, len(X), 200000):
        lab[i:i + 200000] = ((X[i:i + 200000, None, :] - C[None]) ** 2).sum(-1).argmin(1)
    lab = lab.reshape(res, res)
    # a mode filter (twice): painted speckle doesn't make islands of its own
    for _ in range(smooth_its):
        votes = np.zeros((k, res, res), np.float32)
        for j in range(k):
            m = (lab == j).astype(np.float32)
            acc = np.zeros_like(m)
            for dy in range(-rad, rad + 1):
                for dx in range(-rad, rad + 1):
                    acc += np.roll(m, (dy, dx), (0, 1))
            votes[j] = acc
        lab = votes.argmax(0)
    # soft weights (a 3x3 blur of each region's mask), regions ordered by area
    area = np.array([(lab == j).sum() for j in range(k)])
    order = np.argsort(-area)
    W = np.zeros((res, res, 8), np.float32)
    info = []
    for slot, j in enumerate(order[:8]):
        m = (lab == j).astype(np.float32)
        acc = np.zeros_like(m)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                acc += np.roll(m, (dy, dx), (0, 1))
        W[..., slot] = acc / 9.0
        sel = lab == j
        info.append({"slot": slot, "area": round(float(sel.mean()), 4),
                     "base": [round(float(x), 3) for x in np.median(base[sel], 0)],
                     "variant": [round(float(x), 3) for x in np.median(var[sel], 0)],
                     "metal": round(float(orm[sel][:, 2].mean()), 3)})
    save_png(os.path.join(OUT, "%s_regions_a.png" % name.lower()), W[..., 0:4])
    save_png(os.path.join(OUT, "%s_regions_b.png" % name.lower()), W[..., 4:8])
    # preview: the base texture | regions in false colours | the variant
    pal = np.array([[0.9, 0.2, 0.2], [0.2, 0.8, 0.2], [0.2, 0.4, 0.95], [0.95, 0.85, 0.2], [0.8, 0.3, 0.9],
                    [0.2, 0.9, 0.9], [1, 1, 1], [0.1, 0.1, 0.1]])
    rc = (W[..., :, None] * pal[None, None]).sum(2) / np.maximum(W.sum(-1, keepdims=True), 1e-6)
    prev = np.concatenate([base, rc, var], 1)
    save_png(os.path.join(PREVIEW, "%s_regions.png" % name.lower()), np.concatenate([prev, np.ones(prev.shape[:2] + (1,))], -1))
    return info


def g(v):
    return np.array([v[0], v[2], -v[1]])


def pos_map(name, sex, res):
    """The rest-pose body point of every texel of this outfit's atlas, for one body."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "%s_%s.gltf" % (sex, name)))
    P = np.zeros((res, res, 3), np.float32)
    M = np.zeros((res, res), bool)
    for ob in [o for o in bpy.data.objects if o.type == "MESH" and o.data.uv_layers and not o.name.startswith("Icosphere")]:
        me = ob.data
        me.calc_loop_triangles()
        uv = me.uv_layers[0].data
        mw = ob.matrix_world
        vp = np.array([g(mw @ v.co) for v in me.vertices])
        mats = [m.name if m else "" for m in me.materials]
        for t in me.loop_triangles:
            if t.material_index < len(mats) and "Regular" in mats[t.material_index]:
                continue                       # (the bare skin: another texture)
            uvs = np.array([uv[l].uv[:] for l in t.loops])
            px = uvs[:, 0] * res - 0.5
            py = (1.0 - uvs[:, 1]) * res - 0.5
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
            ins = (a >= -0.03) & (b >= -0.03) & (c >= -0.03)
            if ins.any():
                w = np.stack([a, b, c], -1)[ins]
                P[ys[ins], xs[ins]] = w @ vp[list(t.vertices)]
                M[ys[ins], xs[ins]] = True
    # grow past the islands (no seams in the mipmaps)
    for _ in range(6):
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            sh = np.roll(P, (dy, dx), (0, 1))
            shm = np.roll(M, (dy, dx), (0, 1))
            fill = ~M & shm
            P[fill] = sh[fill]
            M = M | fill
    img = np.concatenate([P, M[..., None].astype(np.float32)], -1)
    save_exr(os.path.join(OUT, "%s_%s_pos.exr" % (name.lower(), sex.lower())), img)


def main():
    a = args()
    res = int(a.get("res", "1024"))
    k = int(a.get("k", "8"))
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(PREVIEW, exist_ok=True)
    for name in a.get("outfits", "Ranger,Peasant").split(","):
        opt = TUNE.get(name, {})
        info = regions(name, res, int(opt.get("k", k)), opt.get("absw", 0.6), opt.get("its", 2), opt.get("rad", 1))
        for r in info:
            print("[dye] %s region %d: area %.3f base %s variant %s metal %.2f" % (
                name, r["slot"], r["area"], r["base"], r["variant"], r["metal"]))
        for sex in ("Male", "Female"):
            pos_map(name, sex, res)
        path = os.path.join(OUT, "%s.json" % name.lower())
        old = json.load(open(path)) if os.path.exists(path) else {}
        names = old.get("names", {})
        json.dump({"regions": info, "names": names}, open(path, "w"), indent=1)
        print("[dye] wrote", path)


main()
