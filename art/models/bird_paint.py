"""Paint a bird (A2 crow): black-grey feathers with an oily blue-violet sheen, dusty worn flight feathers, a dark horn
beak, scaly legs, a pale sick eye. Same method as rat_paint (bake position / normal / AO / slot per texel with Cycles,
paint in numpy, quantise to hand-picked ramps: hard-stepped painted look, >= 20 colours), different recipe.

Called by bird.py after binding:  bird_paint.paint(ob, PALETTES["crow"])
Slots (material names end with): _feather (body), _quill (wing + tail flight feathers), _beak, _leg, _eye.
"""
import bpy

from rat_paint import _Noise, _pick, _ramp, _smooth, _srgb_to_lin, bake_maps

PALETTES = {
    "crow": {
        "res": 1024,
        # body feathers: blue-black to slate, nine steps
        "feather": ["#0b0b0f", "#101016", "#15151c", "#1b1b23", "#22222b", "#2a2a34", "#33333d", "#3d3c47",
                    "#47454f"],
        # the oily sheen: deep blue -> violet -> a hint of green at the edge
        "sheen": ["#161a33", "#1e2142", "#282752", "#332b60", "#3f316c", "#2a3a4a"],
        # flight feathers: darker, with dusty worn tips
        "quill": ["#09090c", "#0e0e13", "#14141a", "#1a1a22", "#22212a", "#2b2a33"],
        "dust": ["#34312f", "#403c38", "#4c4741"],
        "beak": ["#0d0d0e", "#151516", "#1e1e20", "#29292b", "#36363a", "#4a4846"],
        "leg": ["#121213", "#1a1a1c", "#242426", "#303032"],
        "eye": (0.72, 0.70, 0.48), "eye_glow": 1.1,
        "lift": 2.1,   # (like rat_paint: the atlas is stored linear, the lift brings the mids back up)
    },
}


def paint_texels(maps, names, P, seed=13):
    import numpy as np
    pos, nrm, ids, ao = maps["pos"], maps["nrm"], maps["ids"], np.clip(maps["ao"], 0, 1)
    x, y, z = pos[..., 0], pos[..., 1], pos[..., 2]
    nz = np.clip(nrm[..., 2], -1, 1)
    nx = np.abs(nrm[..., 0])
    N1, N2, N3, N4 = _Noise(seed), _Noise(seed + 1), _Noise(seed + 2), _Noise(seed + 3)
    k = 4.0                                         # the crow is small: noise scales x4 vs the rat
    streak = N1(x * 260 * k / 4, y * 60, z * 260 * k / 4) * 0.6 + N2(x * 500, y * 120, z * 500) * 0.4
    clump = N3(x * 60, y * 40, z * 60)
    rows = np.sin((y * 1.0 - z * 0.4) * 260 + 4 * N4(x * 40, y * 40, z * 40))     # scalloped feather rows
    # ---- body feathers
    v = 0.2 + 0.4 * clump + 0.25 * streak + 0.18 * (nz - 0.1) - 0.18 * (rows > 0.75)
    v = v * (0.55 + 0.45 * ao)
    feather = _pick(_ramp(P["feather"]), v)
    sh = N2(x * 30 + 3, y * 22, z * 30) * 0.65 + N4(x * 70, y * 50, z * 70) * 0.35 + 0.25 * (nz + 0.5 * nx) - 0.2
    sheen_m = (sh > 0.52) & (ao > 0.45)
    sheen = _pick(_ramp(P["sheen"]), 0.15 + 1.3 * (sh - 0.52) + 0.3 * (streak - 0.5))
    feather = np.where(sheen_m[..., None], sheen, feather)
    # ---- flight feathers: dark vanes, sheen bands, dusty worn patches toward the tips
    qv = 0.15 + 0.35 * streak + 0.25 * clump + 0.15 * (nz + 0.3) - 0.1 * (rows > 0.8)
    qv = qv * (0.6 + 0.4 * ao)
    quill = _pick(_ramp(P["quill"]), qv)
    qsh = (sh > 0.55) & (nz > 0.2)
    quill = np.where(qsh[..., None], _pick(_ramp(P["sheen"]), 0.1 + 1.2 * (sh - 0.55)), quill)
    reach = np.sqrt(x * x + np.maximum(y - 0.05, 0) ** 2)            # far from the body = feather tips
    dusty = (N3(x * 45 + 9, y * 45, z * 45) + 0.6 * _smooth(reach, 0.25, 0.45) > 0.95)
    quill = np.where(dusty[..., None], _pick(_ramp(P["dust"]), N1(x * 200, y * 200, z * 200)), quill)
    # ---- beak: dark horn, paler worn edge toward the tip and along the ridge
    bv = 0.15 + 0.35 * N2(x * 400, y * 300, z * 400) + 0.45 * _smooth(-y, 0.17, 0.23) + 0.2 * (nz > 0.6)
    beak = _pick(_ramp(P["beak"]), bv * (0.6 + 0.4 * ao))
    # ---- legs: scaly bands
    lv = 0.3 + 0.35 * (np.sin(z * 900 + 2 * N1(x * 300, y * 300, z * 300)) > 0.3) + 0.25 * (ao - 0.5)
    leg = _pick(_ramp(P["leg"]), lv)
    out = feather
    for key, col in (("quill", quill), ("beak", beak), ("leg", leg)):
        for i, nm in enumerate(names):
            if nm.endswith("_" + key):
                out = np.where((ids == i)[..., None], col, out)
    return np.clip(out * P.get("lift", 1.0), 0, 1)


def paint(ob, P, seed=13, outdir=None):
    """Bake + paint `ob` (UV'd, slots *_feather/quill/beak/leg/eye); one atlas material + the emissive eye."""
    import os

    import numpy as np
    n = P["res"]
    names = [sl.material.name.lower() for sl in ob.material_slots]
    maps = bake_maps(ob, n)
    rgb = paint_texels(maps, names, P, seed)
    img = bpy.data.images.new("%s_paint" % ob.name, n, n, alpha=False)
    img.colorspace_settings.name = "sRGB"
    px = np.ones((n, n, 4), dtype=np.float32)
    px[..., :3] = _srgb_to_lin(rgb)
    img.pixels = px.ravel().tolist()
    if outdir:
        os.makedirs(outdir, exist_ok=True)
        img.filepath_raw = os.path.join(outdir, "%s_tex.png" % ob.name)
        img.file_format = "PNG"
        img.save()
    img.pack()
    body = bpy.data.materials.new("%s_feathers" % ob.name)
    body.use_nodes = True
    nt = body.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.8
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.2
    eye = bpy.data.materials.new("%s_eye" % ob.name)
    eye.use_nodes = True
    eb = eye.node_tree.nodes["Principled BSDF"]
    eb.inputs["Base Color"].default_value = (*P["eye"], 1)
    eb.inputs["Roughness"].default_value = 0.35
    eb.inputs["Emission Color"].default_value = (*P["eye"], 1)
    eb.inputs["Emission Strength"].default_value = P["eye_glow"]
    eye_i = {i for i, nm in enumerate(names) if nm.endswith("_eye")}
    me = ob.data
    slot = [1 if p.material_index in eye_i else 0 for p in me.polygons]
    me.materials.clear()                      # clear() resets the indices: set them after
    me.materials.append(body)
    me.materials.append(eye)
    for p, j in zip(me.polygons, slot):
        p.material_index = j
    return img


def colours(img):
    import numpy as np
    px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)[:, :3]
    return len({tuple(c) for c in np.rint(px * 255).astype(int)})
