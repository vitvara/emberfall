"""Characters from MPFB (MakeHuman for Blender, CC0 output; assets from the CC0 system + hair01 packs).

A proof: a heroic young male built from sliders (macro phenotype + a few body/face targets), with MakeHuman
hair, brows, lashes and eyes, the game_engine rig; preview renders to art/out/mpfb_*.png.

    blender -b --python art/models/mpfb_chars.py -- [hair=short02] [out=art/out]

Needs the MPFB extension (blender --online-mode -c extension install --enable -s mpfb) and the asset packs
unzipped into its user data folder (see docs/CHARACTERS.md).
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

HERO = {
    "phenotype": {"gender": 1.0, "age": 0.6, "muscle": 1.0, "weight": 0.62, "proportions": 1.0, "height": 0.75,
                  "cupsize": 0.5, "firmness": 0.5, "race": {"caucasian": 0.8, "african": 0.1, "asian": 0.1}},
    "targets": [
        # heroic MMO build: broad shoulders, big traps and forearms, square jaw, strong chin
        ("torso/measure-shoulder-dist-incr", 1.0), ("torso/torso-scale-horiz-incr", 0.45),
        ("torso/torso-muscle-dorsi-incr", 0.6), ("torso/torso-muscle-pectoral-incr", 0.5),
        ("torso/measure-waist-circ-decr", 0.3),
        ("arms/l-lowerarm-muscle-incr", 1.0), ("arms/r-lowerarm-muscle-incr", 1.0),
        ("arms/l-lowerarm-scale-horiz-incr", 0.5), ("arms/r-lowerarm-scale-horiz-incr", 0.5),
        ("arms/l-upperarm-muscle-incr", 0.8), ("arms/r-upperarm-muscle-incr", 0.8),
        ("arms/l-upperarm-shoulder-muscle-incr", 1.0), ("arms/r-upperarm-shoulder-muscle-incr", 1.0),
        ("neck/neck-scale-horiz-incr", 0.8), ("neck/neck-scale-depth-incr", 0.4),
        ("chin/chin-width-incr", 0.8), ("chin/chin-prominent-incr", 0.6), ("chin/chin-height-incr", 0.4),
        ("head/head-square", 0.8), ("head/head-age-incr", 0.15), ("head/head-scale-vert-incr", 0.25),
        ("head/head-rectangular", 0.4),
        ("eyebrows/eyebrows-trans-down", 0.3),
        # a seasoned face (~40): lean cheeks, high cheekbones, heavy brow ridge, deep-set narrower eyes,
        # a bigger, humped nose, a firm mouth with laugh lines
        ("head/head-fat-decr", 0.5), ("forehead/forehead-nubian-incr", 0.25), ("forehead/forehead-temple-decr", 0.4),
        ("eyebrows/eyebrows-trans-forward", 0.45), ("eyebrows/eyebrows-angle-down", 0.3),
        ("cheek/l-cheek-bones-incr", 0.7), ("cheek/r-cheek-bones-incr", 0.7),
        ("cheek/l-cheek-volume-decr", 0.45), ("cheek/r-cheek-volume-decr", 0.45),
        ("cheek/l-cheek-inner-decr", 0.5), ("cheek/r-cheek-inner-decr", 0.5),
        ("eyes/l-eye-scale-incr", 0.3), ("eyes/r-eye-scale-incr", 0.3),
        ("eyes/l-eye-push1-in", 0.4), ("eyes/r-eye-push1-in", 0.4),
        ("eyes/l-eye-bag-incr", 0.15), ("eyes/r-eye-bag-incr", 0.15),
        ("nose/nose-scale-vert-incr", 0.5), ("nose/nose-hump-incr", 0.4), ("nose/nose-width2-incr", 0.5),
        ("nose/nose-volume-incr", 0.6), ("nose/nose-point-width-incr", 0.6), ("nose/nose-flaring-incr", 0.4),
        ("nose/nose-point-down", 0.2),
        ("mouth/mouth-laugh-lines-in", 0.3), ("mouth/mouth-angles-down", 0.15),
        ("mouth/mouth-upperlip-volume-decr", 1.0), ("mouth/mouth-lowerlip-volume-decr", 1.0),   # thin, hard lips
        ("mouth/mouth-upperlip-height-decr", 0.6), ("mouth/mouth-lowerlip-height-decr", 0.5),
        ("mouth/mouth-scale-depth-decr", 0.4), ("mouth/mouth-cupidsbow-decr", 0.6), ("mouth/mouth-scale-horiz-decr", 0.15),
        ("chin/chin-bones-incr", 0.5),
    ],
}


def args():
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    return dict(x.split("=", 1) for x in a if "=" in x)


def build(spec, hair, skin="young_caucasian_male"):
    from bl_ext.blender_org.mpfb.services.humanservice import HumanService
    info = HumanService._create_default_human_info_dict()
    info["phenotype"] = spec["phenotype"]
    info["targets"] = [{"target": os.path.basename(t), "value": v} for t, v in spec["targets"]]
    info.update({"rig": "game_engine", "eyes": "low-poly.mhclo", "eyebrows": "eyebrow001.mhclo", "eyelashes": "",   # (no lashes: painted-game eyes)
                 "hair": hair + ".mhclo", "proxy": "",
                 "skin_mhmat": skin + ".mhmat", "skin_material_type": "ENHANCED", "eyes_material_type": "MAKESKIN"})
    st = HumanService.get_default_deserialization_settings()
    st["subdiv_levels"] = 0
    return HumanService.deserialize_from_dict(info, st)


# ------------------------------------------------------------------ painted MMO look (genre traits, own style)
# Skin: one flat, warm colour with only a little of the photo texture left (lips, sockets), crevices
# painted in a warm dark (ambient occlusion), planes facing up lit a touch (a painted key light), matte.
# Hair: a flat colour, dark at the roots and in the crevices, lighter on top, no strands. Brows: thick 3-D
# tufts. Eyes: saturated.

SKIN_RGB = (0.62, 0.38, 0.26)    # (linear, as the RGB node takes them)
HAIR_RGB = (0.085, 0.045, 0.02)
BROW_RGB = (0.035, 0.02, 0.012)
EYE_IMG = "green_eye.png"
MPFB_USER = os.path.expanduser("~/Library/Application Support/Blender/5.3/extensions/.user/blender_org/mpfb/data")


def _image_of(mat):
    """The material's diffuse image (MPFB keeps the skin's inside a node group)."""
    trees = [mat.node_tree]
    while trees:
        t = trees.pop()
        for n in t.nodes:
            if n.type == "TEX_IMAGE" and n.image and ("diffuse" in n.name.lower() or "diffuse" in n.image.name.lower()
                                                      or n.name == "diffuseTexture"):
                return n.image
            if n.type == "GROUP" and n.node_tree:
                trees.append(n.node_tree)
    return None


def painted(mat, rgb, img=None, tex_mix=0.0, ao_dist=0.03, ao_rgb=(0.4, 0.2, 0.15), top=0.1, alpha=False,
            rough=0.8, spec=0.15, sat=1.0, emit=0.0):
    """Rebuild a material as a painted one: base (a colour, partly the old texture) x AO tint x a light from
    above, matte; the texture's alpha cuts it out (brows, lashes)."""
    nt = mat.node_tree
    nt.nodes.clear()
    N, L = nt.nodes.new, nt.links.new
    out = N("ShaderNodeOutputMaterial")
    bsdf = N("ShaderNodeBsdfPrincipled")
    L(bsdf.outputs["BSDF"], out.inputs["Surface"])
    col = N("ShaderNodeRGB")
    col.outputs[0].default_value = (*rgb, 1.0)
    base = col.outputs[0]
    tex = None
    if img is not None:
        tex = N("ShaderNodeTexImage")
        tex.image = img
        if tex_mix > 0:
            mx = N("ShaderNodeMix")
            mx.data_type = "RGBA"
            mx.blend_type = "MIX"
            mx.inputs["Factor"].default_value = tex_mix
            L(base, mx.inputs[6])   # (A, B: the RGBA sockets)
            L(tex.outputs["Color"], mx.inputs[7])
            base = mx.outputs[2]
        if alpha:
            L(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
    if sat != 1.0:
        hs = N("ShaderNodeHueSaturation")
        hs.inputs["Saturation"].default_value = sat
        L(base, hs.inputs["Color"])
        base = hs.outputs["Color"]
    ao = N("ShaderNodeAmbientOcclusion")
    ao.inputs["Distance"].default_value = ao_dist
    ramp = N("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = (*ao_rgb, 1.0)
    ramp.color_ramp.elements[0].position = 0.15
    ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
    L(ao.outputs["AO"], ramp.inputs["Fac"])
    m1 = N("ShaderNodeMix")
    m1.data_type = "RGBA"
    m1.blend_type = "MULTIPLY"
    m1.inputs["Factor"].default_value = 1.0
    L(base, m1.inputs[6])
    L(ramp.outputs["Color"], m1.inputs[7])
    geo = N("ShaderNodeNewGeometry")
    sep = N("ShaderNodeSeparateXYZ")
    L(geo.outputs["Normal"], sep.inputs[0])
    mr = N("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -1.0
    mr.inputs["To Min"].default_value = 1.0 - top
    mr.inputs["To Max"].default_value = 1.0 + top
    L(sep.outputs["Z"], mr.inputs["Value"])
    m2 = N("ShaderNodeMix")
    m2.data_type = "RGBA"
    m2.blend_type = "MULTIPLY"
    m2.inputs["Factor"].default_value = 1.0
    L(m1.outputs[2], m2.inputs[6])
    L(mr.outputs["Result"], m2.inputs[7])
    L(m2.outputs[2], bsdf.inputs["Base Color"])
    if emit > 0:
        L(m2.outputs[2], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = emit
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Specular IOR Level"].default_value = spec


def _catmull(P_, n):
    """n points on a smooth curve through P_ (Catmull-Rom)."""
    out = []
    for i in range(n):
        t = i / (n - 1) * (len(P_) - 1)
        k = min(int(t), len(P_) - 2)
        f = t - k
        p0, p1, p2, p3 = P_[max(k - 1, 0)], P_[k], P_[k + 1], P_[min(k + 2, len(P_) - 1)]
        out.append(0.5 * ((2 * p1) + (-p0 + p2) * f + (2 * p0 - 5 * p1 + 4 * p2 - p3) * f * f + (-p0 + 3 * p1 - 3 * p2 + p3) * f ** 3))
    return out


def brow_tufts(brows, body, width=0.0075, thick=0.0042):
    """Thick painted-game brows: a tapered, flattened tube along the centre line of each of MPFB's thin
    brow strips, lying on the skin; heaviest over the nose, to a point at the temple."""
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(body, dg)
    me = brows.evaluated_get(dg).to_mesh()
    pts = [brows.matrix_world @ v.co for v in me.vertices]
    parts = []
    for sx in (-1, 1):
        side = sorted((p for p in pts if p.x * sx > 0.004), key=lambda p: abs(p.x))
        if len(side) < 8:
            continue
        x0, x1 = abs(side[0].x), abs(side[-1].x)
        k = 6                                          # (a few bins, smoothed, then a smooth curve through them)
        raw = []
        for i in range(k):
            a, b = x0 + (x1 - x0) * i / k, x0 + (x1 - x0) * (i + 1) / k
            sel = [p for p in side if a <= abs(p.x) <= b] or [min(side, key=lambda p: abs(abs(p.x) - (a + b) / 2))]
            raw.append(sum(sel, Vector()) / len(sel))
        raw = [raw[0]] + [(raw[i - 1] + 2 * raw[i] + raw[i + 1]) / 4 for i in range(1, k - 1)] + [raw[-1]]
        n = 16
        line = _catmull(raw, n)
        bm = bmesh.new()
        rings = []
        ns = 8
        hits = []
        for c in line:
            hit, nrm, _, _ = bvh.find_nearest(c)
            hits.append((hit, nrm.normalized()) if hit else (c, Vector((0, -1, 0))))
        nrms = [sum((hits[j][1] for j in range(max(i - 2, 0), min(i + 3, n))), Vector()).normalized() for i in range(n)]
        for i, c in enumerate(line):
            t = i / (n - 1)
            p, nrm = hits[i][0], nrms[i]
            d = (line[min(i + 1, n - 1)] - line[max(i - 1, 0)]).normalized()
            s = d.cross(nrm).normalized()
            up = s.cross(d).normalized()
            w = width * (0.85 + 0.35 * math.sin(math.pi * min(t * 1.6, 1.0))) * (1.0 - t) ** 0.55 + 0.0006
            th = thick * (1.0 - 0.6 * t) + 0.0004
            ctr = p + up * th * 0.35
            rings.append([bm.verts.new(ctr + s * w * math.cos(2 * math.pi * k / ns) + up * th * math.sin(2 * math.pi * k / ns))
                          for k in range(ns)])
        for i in range(n - 1):
            for k in range(ns):
                bm.faces.new((rings[i][k], rings[i][(k + 1) % ns], rings[i + 1][(k + 1) % ns], rings[i + 1][k]))
        for r in (rings[0], rings[-1]):
            bm.faces.new(r)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        m = bpy.data.meshes.new("brow_tuft")
        bm.to_mesh(m)
        ob = bpy.data.objects.new("BrowTuft", m)
        bpy.context.scene.collection.objects.link(ob)
        for f in m.polygons:
            f.use_smooth = True
        parts.append(ob)
    mat = bpy.data.materials.new("brow_tuft")
    mat.use_nodes = True
    painted(mat, BROW_RGB, ao_dist=0.006, ao_rgb=(0.35, 0.3, 0.28), top=0.35, rough=0.9, spec=0.05)
    for ob in parts:
        ob.data.materials.append(mat)
        ob.parent = brows.parent
        ob.matrix_parent_inverse = brows.parent.matrix_world.inverted() if brows.parent else ob.matrix_parent_inverse
    return parts


# ------------------------------------------------------------------ painted skin texture (baked + painted)

SKIN_TEX_RES = 4096   # (MakeHuman's UVs give the face a small corner: 4k keeps the painted lines crisp)
SKIN_BASE = (0.96, 0.77, 0.62)          # (sRGB: the texture is painted in display colours)


def _landmarks(body):
    """Face landmarks from MakeHuman's joint helpers (cubes of vertices, hidden by the mask modifier):
    their centres on the shaped mesh."""
    mask = [m for m in body.modifiers if m.type == "MASK"]
    for m in mask:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    me = body.evaluated_get(dg).to_mesh()
    idx = {g.name: g.index for g in body.vertex_groups}
    want = ["joint-l-eye", "joint-r-eye", "lips", "joint-head", "joint-head-2", "joint-jaw", "joint-neck"]
    # (not joint-mouth: that is the jaw's hinge, inside the head; the lips group's centre is the mouth)
    acc = {w: [Vector(), 0] for w in want}
    inv = {idx[w]: w for w in want if w in idx}
    for v in body.data.vertices:
        for g in v.groups:
            if g.group in inv and g.weight > 0.5:
                a = acc[inv[g.group]]
                a[0] += body.matrix_world @ me.vertices[v.index].co
                a[1] += 1
    body.evaluated_get(dg).to_mesh_clear()
    for m in mask:
        m.show_viewport = True
    out = {k.replace("joint-", ""): (s / n if n else None) for k, (s, n) in acc.items()}
    out["mouth"] = out.pop("lips")
    eyes = next((o for o in bpy.data.objects if o.name.endswith("low-poly") or o.name.endswith("high-poly")), None)
    if eyes is not None and out.get("l-eye") is not None:
        xs = [(eyes.matrix_world @ v.co).x for v in eyes.data.vertices]
        out["eye_r"] = max(xs) - abs(out["l-eye"].x)
    return out


def _region_attr(body):
    """A colour attribute with the vertex groups the painter needs: R lips, G ears, B scalp."""
    vg = {g.name: g.index for g in body.vertex_groups}
    att = body.data.color_attributes.new("pmask", "FLOAT_COLOR", "POINT")
    chans = [vg.get("lips"), vg.get("ears"), vg.get("scalp")]
    for v in body.data.vertices:
        w = [0.0, 0.0, 0.0]
        for g in v.groups:
            for c, gi in enumerate(chans):
                if gi is not None and g.group == gi:
                    w[c] = g.weight
        att.data[v.index].color = (w[0], w[1], w[2], 1.0)


def bake_maps(body, res=SKIN_TEX_RES):
    """Cycles bakes onto the body's UVs: world position, normal, curvature (pointiness), region masks,
    ambient occlusion (the hair and brows shadow the forehead). Returns numpy arrays (res, res, 3/1)."""
    import numpy as np
    _region_attr(body)
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.samples = 24
    scn.cycles.device = "CPU"
    scn.render.bake.margin = 16
    for o in bpy.context.view_layer.objects:
        o.select_set(False)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    orig = [s.material for s in body.material_slots]
    mat = bpy.data.materials.new("bake")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], out.inputs["Surface"])
    geo = nt.nodes.new("ShaderNodeNewGeometry")
    att = nt.nodes.new("ShaderNodeAttribute")
    att.attribute_name = "pmask"
    tex = nt.nodes.new("ShaderNodeTexImage")
    nt.nodes.active = tex
    for s in body.material_slots:
        s.material = mat
    maps = {}
    for name, sock, kind in (("pos", geo.outputs["Position"], "EMIT"), ("nrm", geo.outputs["Normal"], "EMIT"),
                             ("pt", geo.outputs["Pointiness"], "EMIT"), ("mask", att.outputs["Color"], "EMIT"),
                             ("ao", None, "AO")):
        img = bpy.data.images.new("bake_" + name, res, res, alpha=True, float_buffer=True)
        img.generated_color = (0, 0, 0, 0)
        tex.image = img
        if sock is not None:
            nt.links.new(sock, em.inputs["Color"])
        bpy.ops.object.bake(type=kind, margin=16, use_clear=True)
        a = np.empty(res * res * 4, dtype=np.float32)
        img.pixels.foreach_get(a)
        maps[name] = a.reshape(res, res, 4)
        print("[mpfb] baked", name)
    for s, m in zip(body.material_slots, orig):
        s.material = m
    return maps


def _blur(a, r):
    """Box blur x3 (~gaussian) over the first two axes."""
    import numpy as np
    for _ in range(3):
        for ax in (0, 1):
            pad = [(0, 0)] * a.ndim
            pad[ax] = (r + 1, r)
            c = np.cumsum(np.pad(a, pad, mode="edge"), axis=ax)
            a = (np.take(c, range(2 * r + 1, c.shape[ax]), axis=ax) - np.take(c, range(0, c.shape[ax] - 2 * r - 1), axis=ax)) / (2 * r + 1)
    return a


def paint_skin(body, maps, lm, path):
    """Hand-painted-game skin from the baked maps: a pale warm base; a soft key light from the upper front
    and AO painted in (warm dark in the folds); curvature drawn as warm creases and pale ridges; then the
    face: a red nose, ears and cheeks, lips, darker sockets and under-eyes, a pale brow ridge, forehead
    lines, nose-to-mouth folds, a cool jaw (stubble), the scalp tinted under the hair."""
    import numpy as np
    P = maps["pos"][..., :3]
    Nn = maps["nrm"][..., :3]
    Nn = Nn / np.maximum(np.linalg.norm(Nn, axis=-1, keepdims=True), 1e-6)
    ao = maps["ao"][..., 0]
    msk = maps["mask"][..., :3]
    pt = maps["pt"][..., 0]
    col = np.empty(P.shape, dtype=np.float32)
    col[:] = SKIN_BASE

    def tint(m, rgb, k=1.0):
        m = np.clip(m * k, 0, 1)[..., None]
        col[:] = col * (1 - m) + np.array(rgb, dtype=np.float32) * m

    def mul(m, rgb):
        m = np.clip(m, 0, 1)[..., None]
        col[:] = col * (1 - m + m * np.array(rgb, dtype=np.float32))

    def g(c, r, sx=1.0, sy=1.0, sz=1.0):
        d = (P - np.array(c)) / np.array([sx, sy, sz])
        return np.exp(-np.sum(d * d, axis=-1) / (r * r))

    # light and shade (painted in; the game's light only adds a little)
    L = np.array([-0.35, -0.75, 0.6])
    L /= np.linalg.norm(L)
    w = np.clip((Nn @ L + 0.45) / 1.45, 0, 1)
    col *= (0.55 + 0.5 * w)[..., None]
    mul(np.abs(Nn[..., 0]) ** 2 * 0.3, (0.8, 0.55, 0.48))        # the sides of things turn away: a warm shade
    col *= (1.0 + 0.06 * np.clip(Nn[..., 2], 0, 1))[..., None]
    occ = np.clip((ao - 0.25) / 0.75, 0, 1) ** 0.9
    # (warm in the face's folds; up the forehead and under the hair a cool grey, or the hair's shadow
    # paints an orange band along the hairline)
    up = np.clip((P[..., 2] - (lm["l-eye"][2] + 0.02)) / 0.03, 0, 1)[..., None] if lm.get("l-eye") is not None else 0.0
    mul((1 - occ) * 1.2, (0.58, 0.32, 0.27))
    if lm.get("l-eye") is not None:
        cool = np.clip((1 - occ) * 1.2, 0, 1)[..., None] * up
        col[:] = col / np.maximum(1 - cool + cool * np.array([0.58, 0.32, 0.27]), 1e-3) * (1 - cool + cool * np.array([0.6, 0.55, 0.56]))
    # curvature: creases warm and dark, ridges pale
    c = _blur(pt, 3) - _blur(pt, 18)
    c = c / max(np.percentile(np.abs(c), 98), 1e-6)
    mul(np.clip(-c, 0, 1) * 0.75, (0.66, 0.38, 0.32))
    tint(np.clip(c, 0, 1) * 0.35, (1.0, 0.93, 0.86))

    eL, eR, mo = lm.get("l-eye"), lm.get("r-eye"), lm.get("mouth")
    if eL is not None and eR is not None and mo is not None:
        eL, eR, mo = np.array(eL), np.array(eR), np.array(mo)
        ec = (eL + eR) / 2
        es = abs(eL[0] - eR[0])            # eye spacing: the face's scale
        head = np.clip((P[..., 2] - (mo[2] - es * 1.6)) / (es * 0.4), 0, 1)   # (from the jaw up)
        # the nose tip: the front-most skin between the eyes and the mouth, near the middle
        sel = (np.abs(P[..., 0]) < es * 0.15) & (P[..., 2] < ec[2] - es * 0.3) & (P[..., 2] > mo[2] + es * 0.1) & (maps["pos"][..., 3] > 0.5)
        nose = P[sel][np.argmin(P[sel][:, 1])] if sel.any() else ec + np.array([0, -es * 0.6, -es * 0.6])
        r = es
        for sx in (-1, 1):
            eye = eL if (eL[0] - ec[0]) * sx > 0 else eR
            tint(g(eye + np.array([sx * r * 0.45, -r * 0.05, -r * 0.62]), r * 0.38, 1, 1.4, 0.8), (0.93, 0.6, 0.52), 0.45)  # cheeks
            mul(g(eye + np.array([0, -r * 0.08, -r * 0.28]), r * 0.22, 1.3, 1, 0.6), (0.74, 0.58, 0.6))   # under the eye
            mul(g(eye + np.array([0, -r * 0.05, r * 0.12]), r * 0.24, 1.2, 1, 0.5), (0.78, 0.6, 0.55))    # upper lid, socket
            tint(g(eye + np.array([sx * r * 0.05, -r * 0.1, r * 0.42]), r * 0.26, 1.3, 1, 0.45), (1.0, 0.92, 0.84), 0.55)  # brow ridge
            # nose to mouth fold: a dark line with a pale edge above it
            a = nose + np.array([sx * r * 0.32, r * 0.12, r * 0.02])
            b = mo + np.array([sx * r * 0.55, r * 0.1, -r * 0.08])
            ab = b - a
            t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
            dd = np.linalg.norm(P - (a + t[..., None] * ab), axis=-1)
            mul(np.exp(-(dd / (r * 0.05)) ** 2) * 0.45, (0.7, 0.48, 0.44))
            tint(np.exp(-((dd - r * 0.1) / (r * 0.07)) ** 2) * (P[..., 0] * sx > abs(a[0]) * 0.9) * np.clip((P[..., 2] - mo[2]) / (r * 0.3), 0, 1) * 0.15, (1.0, 0.93, 0.86))
        R = lm.get("eye_r", r * 0.26)
        for eye in (eL, eR):
            d = np.linalg.norm(P - eye, axis=-1)
            above = np.clip((P[..., 2] - eye[2]) / (R * 0.25) + 0.3, 0, 1) * (P[..., 1] < eye[1])
            mul(np.exp(-((d - R * 1.04) / (R * 0.12)) ** 2) * above, (0.25, 0.14, 0.1))         # the lash line
            mul(np.exp(-((d - R * 1.45) / (R * 0.12)) ** 2) * above * 0.6, (0.62, 0.42, 0.38))  # the lid's crease
        tint(g(nose, r * 0.32, 1.2, 1, 1), (0.93, 0.55, 0.46), 0.55)                            # nose
        tint(g(nose + np.array([0, 0, r * 0.25]), r * 0.12, 0.6, 1, 1.6), (1.0, 0.92, 0.85), 0.5)   # its bridge, lit
        tint(msk[..., 1], (0.92, 0.58, 0.5), 0.55)                                                # ears
        tint(np.clip(_blur(msk[..., 0], 4) - 0.62, 0, 1) * 3.0, (0.86, 0.62, 0.54), 0.3)            # lips: barely redder than the skin
        mul(g(mo + np.array([0, -r * 0.05, 0]), r * 0.1, 2.6, 1, 0.22), (0.42, 0.24, 0.22))      # the mouth line: dark and thin
        # forehead: three wavy lines, dark with a pale band under each
        fz = (P[..., 2] - (ec[2] + r * 0.42)) / (r * 0.42)
        fh = np.clip(1 - np.abs(fz * 2 - 1) ** 2, 0, 1) * np.exp(-(P[..., 0] / (r * 0.9)) ** 2) * np.clip(-Nn[..., 1] * 2 - 0.6, 0, 1)
        wave = np.sin((fz * 3.0 + 0.15 * np.sin(P[..., 0] / r * 5.0)) * 2 * np.pi)
        mul(fh * np.clip(wave - 0.7, 0, 1) * 1.4, (0.8, 0.66, 0.62))
        tint(fh * np.clip(-wave - 0.6, 0, 1) * 1.0, (1.0, 0.94, 0.88), 0.4)
        # a cool shadow of stubble over the jaw and chin, under the mouth line
        jaw = np.clip((mo[2] + r * 0.05 - P[..., 2]) / (r * 0.3), 0, 1) * head * (P[..., 1] < mo[1] + r * 1.1)
        mul(jaw * 0.35, (0.82, 0.8, 0.84))
        # under the hair: the scalp in a dark hair colour, fading out at the hairline
        tint(np.clip(msk[..., 2] * 1.4, 0, 1), (0.6, 0.52, 0.5), 0.9)      # (a cool pale grey-brown: no warm band at the hairline)
    col = np.clip(col, 0, 1)
    rgba = np.ones((P.shape[0], P.shape[1], 4), dtype=np.float32)
    rgba[..., :3] = col
    img = bpy.data.images.new("skin_painted", P.shape[1], P.shape[0], alpha=False)
    img.pixels.foreach_set(rgba.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save()
    return img


def skin_material(body, img):
    """The body shows its painted texture: mostly as painted (a share as emission), a little real light."""
    for s in body.material_slots:
        mat = s.material
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Emission Color"])
        bsdf.inputs["Emission Strength"].default_value = 0.2
        bsdf.inputs["Roughness"].default_value = 0.85
        bsdf.inputs["Specular IOR Level"].default_value = 0.12
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])


def brow_spikes(brows, body, rgb_root=(0.045, 0.022, 0.009), rgb_tip=(0.36, 0.18, 0.065)):   # (linear)
    """Painted-game brows: a row of chunky pointed clumps along each of MPFB's brow strips, fanning up and
    out toward the temple, overlapping, dark at the root and lighter at the tip (vertex colours)."""
    import random
    from mathutils.bvhtree import BVHTree
    rr = random.Random(4)
    dg = bpy.context.evaluated_depsgraph_get()
    bvh = BVHTree.FromObject(body, dg)
    me = brows.evaluated_get(dg).to_mesh()
    pts = [brows.matrix_world @ v.co for v in me.vertices]
    bm = bmesh.new()
    cl = bm.loops.layers.color.new("col")
    for sx in (-1, 1):
        side = sorted((p for p in pts if p.x * sx > 0.004), key=lambda p: abs(p.x))
        if len(side) < 8:
            continue
        x0, x1 = abs(side[0].x), abs(side[-1].x)
        k = 6
        raw = []
        for i in range(k):
            a, b = x0 + (x1 - x0) * i / k, x0 + (x1 - x0) * (i + 1) / k
            sel = [p for p in side if a <= abs(p.x) <= b] or [min(side, key=lambda p: abs(abs(p.x) - (a + b) / 2))]
            raw.append(sum(sel, Vector()) / len(sel))
        raw = [raw[0]] + [(raw[i - 1] + 2 * raw[i] + raw[i + 1]) / 4 for i in range(1, k - 1)] + [raw[-1]]
        line = _catmull(raw, 40)
        n_sp = 19
        for j in range(n_sp):
            t = (j + rr.uniform(-0.3, 0.3)) / (n_sp - 1)
            t = min(max(t, 0.0), 1.0)
            i = int(t * (len(line) - 1))
            root = line[i] + Vector((0, 0, rr.uniform(-0.002, 0.002) - 0.0015))
            hit, nrm, _, _ = bvh.find_nearest(root)
            if hit is None:
                continue
            nrm = nrm.normalized()
            along = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
            if along.x * sx < 0:
                along = -along
            up = Vector((0, 0, 1))
            tilt = 0.2 + 0.4 * t + rr.uniform(-0.1, 0.1)          # inner clumps lie along, outer ones flick up
            d = (along * (1 - tilt) + up * tilt).normalized()
            d = (d - nrm * d.dot(nrm)).normalized()
            length = (0.012 + 0.007 * math.sin(math.pi * t)) * rr.uniform(0.85, 1.15)
            width = (0.0068 - 0.0024 * t) * rr.uniform(0.9, 1.1)
            th = 0.0032 - 0.0012 * t
            s = d.cross(nrm).normalized()
            ns, nl = 6, 6
            rings = []
            for li in range(nl):
                u = li / (nl - 1)
                q = hit + d * length * u                 # (laid back onto the skin as it curves round the temple)
                h2, n2, _, _ = bvh.find_nearest(q)
                if h2 is not None:
                    q = h2 + n2.normalized() * 0.0004
                c = q + nrm * (th * 0.5 + 0.0008 * math.sin(math.pi * u))
                hw = width * (1 - u) ** 0.8 + 0.0002
                ht = th * (1 - u) + 0.0002
                ring = [bm.verts.new(c + s * hw * math.cos(2 * math.pi * q / ns) + nrm * ht * math.sin(2 * math.pi * q / ns))
                        for q in range(ns)]
                rings.append((ring, u))
            for li in range(nl - 1):
                for q in range(ns):
                    f = bm.faces.new((rings[li][0][q], rings[li][0][(q + 1) % ns], rings[li + 1][0][(q + 1) % ns], rings[li + 1][0][q]))
                    for lp in f.loops:
                        u = rings[li + (1 if lp.vert in rings[li + 1][0] else 0)][1]
                        lp[cl] = tuple(rgb_root[k_] + (rgb_tip[k_] - rgb_root[k_]) * u ** 0.8 for k_ in range(3)) + (1.0,)
            f = bm.faces.new(rings[0][0])
            for lp in f.loops:
                lp[cl] = rgb_root + (1.0,)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    m = bpy.data.meshes.new("brows")
    bm.to_mesh(m)
    ob = bpy.data.objects.new("Brows", m)
    bpy.context.scene.collection.objects.link(ob)
    for f in m.polygons:
        f.use_smooth = True
    mat = bpy.data.materials.new("brows")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    a = nt.nodes.new("ShaderNodeVertexColor")
    a.layer_name = "col"
    nt.links.new(a.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(a.outputs["Color"], bsdf.inputs["Emission Color"])
    bsdf.inputs["Emission Strength"].default_value = 0.45
    bsdf.inputs["Roughness"].default_value = 0.8
    m.materials.append(mat)
    brows.hide_render = True
    brows.hide_set(True)
    return ob


def stylize(body):
    """The painted MMO look over MPFB's photographic materials."""
    for o in [x for x in bpy.data.objects if x.type == "MESH"]:
        for slot in o.material_slots:
            mat = slot.material
            if mat is None:
                continue
            img = _image_of(mat)
            n = o.name.lower()
            if o is body:
                painted(mat, SKIN_RGB, img, tex_mix=0.35, ao_dist=0.06, ao_rgb=(0.3, 0.12, 0.09), top=0.15, sat=1.2)
            elif "eyebrow" in n:
                painted(mat, BROW_RGB, img, alpha=True, top=0.0, rough=0.9, spec=0.05)
            elif "eyelash" in n:
                painted(mat, (0.05, 0.03, 0.02), img, alpha=True, top=0.0)
            elif n.endswith("low-poly") or n.endswith("high-poly"):   # the eyes
                eye = bpy.data.images.load(os.path.join(MPFB_USER, "eyes", "materials", EYE_IMG), check_existing=True)
                painted(mat, (1, 1, 1), eye, tex_mix=1.0, ao_dist=0.01, ao_rgb=(0.5, 0.45, 0.45), top=0.0, rough=0.25,
                        spec=0.5, sat=1.6, emit=0.15)
            else:   # hair
                painted(mat, HAIR_RGB, img, tex_mix=0.3, alpha=True, ao_dist=0.04, ao_rgb=(0.3, 0.27, 0.26), top=0.5,
                        rough=0.65, spec=0.3, sat=1.0)
    lm = _landmarks(body)
    maps = bake_maps(body)
    img = paint_skin(body, maps, lm, os.path.join(ROOT, "art", "out", "tex", "mpfb_skin_painted.png"))
    skin_material(body, img)
    brows = next((o for o in bpy.data.objects if "eyebrow" in o.name.lower()), None)
    if brows is not None:
        brow_spikes(brows, body)


def preview(path):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE"
    scn.render.film_transparent = False
    scn.render.resolution_x = scn.render.resolution_y = 900
    scn.world = scn.world or bpy.data.worlds.new("w")
    scn.world.use_nodes = True
    bg = scn.world.node_tree.nodes["Background"]
    bg.inputs[0].default_value = (0.42, 0.43, 0.46, 1)   # (a soft, bright ambient: a painted look wants gentle light)
    bg.inputs[1].default_value = 0.6
    sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
    sun.data.energy = 3.2
    sun.data.angle = math.radians(12)
    sun.rotation_euler = (math.radians(50), 0, math.radians(30))
    scn.collection.objects.link(sun)
    cd = bpy.data.cameras.new("cam")
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    dg = bpy.context.evaluated_depsgraph_get()   # (not bound_box: MPFB leaves the hair's stale, metres up)
    body = next(o for o in scn.objects if o.type == "MESH" and o.name == "Human")
    top = max((body.matrix_world @ v.co).z for v in body.evaluated_get(dg).to_mesh().vertices)
    eye = top - 0.14
    for nm, tgt, dist, lens, az in (("full", top * 0.5, 6.0, 50, 0), ("face", eye, 1.0, 85, 0), ("face34", eye, 1.0, 85, 35)):
        a = math.radians(az)
        cam.location = (dist * math.sin(a), -dist * math.cos(a), tgt)
        cam.rotation_euler = (math.pi / 2, 0, a)
        cd.lens = lens
        scn.render.filepath = path % nm
        bpy.ops.render.render(write_still=True)


def main():
    a = args()
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    hair, skin = a.get("hair", "short02"), a.get("skin", "young_caucasian_male")
    body = build(HERO, hair, skin)
    if a.get("look", "painted") == "painted":
        stylize(body)
    out = a.get("out", os.path.join(ROOT, "art", "out"))
    preview(os.path.join(out, "mpfb_%s_%s_%s_" % (a.get("look", "painted"), hair, skin) + "%s.png"))


if __name__ == "__main__":
    main()
