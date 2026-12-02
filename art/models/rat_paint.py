"""Paint a quadruped monster (rat first, A1.2): mangy fur from a >=20-colour gloomy palette, AO baked in.

Called by quadruped.py after skinning and before export:  rat_paint.paint(ob, PALETTES["rat"])
Needs the mesh's UVs. Bakes world position, normal, AO and the material slot of every texel (Cycles), paints
the atlas texel by texel in numpy (3-D noise on the baked position: fur strokes run along the body, clumps,
mangy bald patches, spine ridge, pale belly, grime), quantises each material to a ramp of hand-picked dull
colours (painted, hard-stepped look, >=20 colours in all), then swaps the flat placeholder slots for one
textured material (fur/skin/tail/teeth/mouth in one atlas) + the dim emissive eye material.

A palette is a dict (see PALETTES): ramps per pack material (dark -> light, sRGB hex) plus numbers for the
mange and fur look. A boar or a wolf is another dict, same painter.
Standalone preview:  blender -b -P art/models/rat_paint.py -- rat    (builds the body via quadruped, paints, renders
art/out/rat_paint/rat_{34,side}.png and the texture rat_tex.png)
"""
import math
import os
import sys

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PREVIEW = os.path.join(ROOT, "art", "out", "rat_paint")

PALETTES = {
    "rat": {
        "res": 1024,
        # fur: dark grey-brown, nine steps (slightly warm, dirty)
        "fur": ["#14110f", "#1a1613", "#211c18", "#2a2420", "#342c26", "#40362e", "#4d4137", "#5b4d40", "#6a5b4c"],
        "belly": ["#3a342f", "#464039", "#534c44", "#615950"],
        "ridge": ["#0c0a09", "#120f0d", "#191512"],
        # sore bald skin: pinkish grey, scabs and grime
        "skin": ["#3a3230", "#4a403c", "#5b4f49", "#6c5f58", "#7d6e66", "#8e7d73"],
        "scab": ["#2b1614", "#3a1c18", "#4a2a22"],
        # pink bits (ears, nose, feet, tail): dirty pink
        "pink": ["#3c2e2b", "#4e3c37", "#614b44", "#745a50", "#876a5c", "#997b69"],
        "grime": ["#17120f", "#221a15"],
        "teeth": ["#3a301a", "#574a26", "#7a6a38", "#9a8848"],
        "mouth": ["#1a0a0c", "#2a1013", "#3b171a"],
        "eye": (0.55, 0.06, 0.03), "eye_glow": 0.7,
        "lift": 2.3,  # overall brightening of the fur/skin ramps (painted dark, lit gloomy)
        "mange": 0.64,  # noise threshold for bald patches (lower = more bald)
        "belly_z": 0.16, "belly_top": 0.34,  # belly shade between these heights (m)
    },
}
# Rat Queen (A1.4b): the rat's palette + rot-green patches (rot ramp, `rot` = noise threshold, lower = more),
# straw / grain for the crown, pale scars across the tail (scars = how many ring scars; 0 = none), a sick eye.
PALETTES["rat_queen"] = dict(
    PALETTES["rat"],
    rot=["#1b2314", "#242f19", "#2f3b1e", "#3b4a24", "#4a5a2a", "#5b6a35"],
    rot_mark=["#10150c", "#161d0f"], rot_amount=0.60,
    scar=["#7b6258", "#927469", "#a88a7c"], scars=6,
    flat={"straw": "#6a5a30", "grain": "#7a5a1e"},   # thin crown parts keep a flat material (UV islands too small to paint)
    eye=(0.55, 0.72, 0.08), eye_glow=4.0,       # sickly yellow-green, bright enough to read as a glow
)

# Rat Shaman (MB6d): the rat's palette, greyer and mangier, bone antlers (flat straw slot) and violet feathers
# (flat grain slot), violet glowing eyes.
PALETTES["rat_shaman"] = dict(
    PALETTES["rat"],
    flat={"straw": "#b8ae92", "grain": "#6a2a7a"},
    eye=(0.55, 0.15, 0.75), eye_glow=4.0, mange=0.5,
)

# Rat King (DG8): the Queen's palette, less rot and more scars, a dull red eye; his small rats (flat parts, their UV
# islands are too tiny to paint) are dark grey-brown with dirty pink tails.
PALETTES["rat_king"] = dict(
    PALETTES["rat_queen"],
    rot_amount=0.9, scars=10,
    flat={"kfur": "#6a564c", "kpink": "#a67c70", "keye": "#d03a22"},
    lift=3.6,
    eye=(0.75, 0.08, 0.04), eye_glow=3.0,
)

# Boar (A1.5): mangy dark brown / grey-black bristle, a darker ridge down the mane, dark hoof + nose (the pink
# slot), pale yellowed tusks. Same painter; the belly band is higher because the boar stands higher.
PALETTES["boar"] = {
    "res": 1024,
    "fur": ["#0e0c0b", "#14110f", "#1b1714", "#231d18", "#2c241d", "#362c23", "#41352a", "#4e4033", "#5c4c3d"],
    "belly": ["#2c2723", "#383029", "#443b32", "#51473c"],
    "ridge": ["#080706", "#0d0b0a", "#130f0d"],
    "skin": ["#2f2a28", "#3b3431", "#483f3b", "#564b46", "#645852", "#72655d"],
    "scab": ["#2a1512", "#38201a", "#47291f"],
    "pink": ["#1c1715", "#262019", "#322a23", "#40362c", "#51453a", "#63554a"],
    "grime": ["#0f0c0a", "#18130f"],
    "teeth": ["#6e6548", "#8a8060", "#a69c78", "#c0b690"],
    "mouth": ["#1a0a0c", "#2a1013", "#3b171a"],
    "eye": (0.6, 0.07, 0.03), "eye_glow": 1.0,
    "lift": 2.7,
    "mange": 0.67,
    "belly_z": 0.32, "belly_top": 0.55,
}

# Grey wolf (A1.8): ash / charcoal greys with a faint cold-brown tint, a darker saddle down the back (saddle, between
# saddle_y = (y0, y1) metres), paler belly and throat, a near-black muzzle tip (y < muzzle_y), a dark nose (pink slot),
# no mange. Amber eyes with a dim glow. `lift` mostly keeps the painted ramp as is (gloomy overcast greys).
PALETTES["wolf"] = {
    "res": 1024,
    "fur": ["#303031", "#39393a", "#444444", "#504f4e", "#5d5b59", "#6a6764", "#777370", "#85807b", "#938d87"],
    "belly": ["#625c57", "#6f6862", "#7d756e", "#8b837b", "#9a9188"],
    "ridge": ["#2a2a2b", "#303031", "#363636"],
    "saddle": ["#454546", "#4c4b4b", "#545251", "#5d5a58", "#676360"],
    "muzzle": ["#121111", "#191717", "#211e1e", "#2a2625"],
    "skin": ["#3a3433", "#4a4240", "#5b5250"],
    "scab": ["#2a1512", "#38201a", "#47291f"],
    "pink": ["#141212", "#1b1818", "#231f1f", "#2c2726", "#363030", "#413a38"],
    "grime": ["#1a1816", "#252220"],
    "teeth": ["#8a8471", "#a39d87", "#bab49d", "#cfc9b2"],
    "mouth": ["#1a0a0c", "#2a1013", "#3b171a"],
    "eye": (0.82, 0.50, 0.05), "eye_glow": 0.8,
    "lift": 2.3, "v_base": 0.3, "v_clump": 0.28, "v_streak": 0.42,
    "mange": 2.0,
    "belly_z": 0.45, "belly_top": 0.7,
    "ridge_y": -0.55, "saddle_y": (-0.55, 0.5), "saddle_z": 0.66, "throat_y": -0.4, "throat_z": (0.5, 0.74), "belly_up": -0.3, "muzzle_y": -0.80,
}

# Pumpkin boar (A1.6a): the boar's structure, recoloured to a dirty, desaturated burnt-orange / rust bristle (no bright
# cartoon orange), a darker rust ridge, moss-green tinge in the grime (the pumpkin stem), yellowed tusks, ember eyes.
PALETTES["pumpkin_boar"] = {
    "res": 1024,
    "fur": ["#130e0a", "#1b130e", "#231911", "#2c1f14", "#352517", "#3f2b1a", "#4a321d", "#553921", "#614024"],
    "belly": ["#29211b", "#33291f", "#3e3125", "#4a3a2b"],
    "ridge": ["#0a0604", "#100a06", "#170e08"],
    "skin": ["#2f2418", "#3b2e1f", "#4a3a27", "#5a4831", "#6b5639", "#7d6441"],
    "scab": ["#2a1208", "#3a1c0c", "#4b2510"],
    "pink": ["#1d170f", "#2a2216", "#372d1e", "#463a27", "#574832", "#695a3e"],
    "grime": ["#131a0b", "#1c2410"],
    "teeth": ["#6b6035", "#877a4a", "#a39460", "#bdae7c"],
    "mouth": ["#1a0806", "#2a100b", "#3b1710"],
    "eye": (0.9, 0.38, 0.06), "eye_glow": 2.5,
    "lift": 2.7,
    "mange": 0.67,
    "belly_z": 0.32, "belly_top": 0.55,
}


# ------------------------------------------------------------------ helpers

def _hex(h):
    return tuple(int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5))


def _ramp(cols):
    import numpy as np
    return np.array([_hex(c) for c in cols], dtype=np.float32)


def _pick(ramp, v):
    """v in 0..1 (array) -> colours of the nearest ramp step (hard steps, painted look)."""
    import numpy as np
    n = len(ramp)
    i = np.clip(np.rint(np.clip(v, 0, 1) * (n - 1)).astype(int), 0, n - 1)
    return ramp[i]


def _smooth(x, a, b):
    import numpy as np
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


class _Noise:
    """Seeded 3-D value noise on a hashed lattice, vectorised."""

    def __init__(self, seed):
        import numpy as np
        rng = np.random.default_rng(seed)
        self.t = rng.random((64, 64, 64), dtype=np.float32)

    def __call__(self, x, y, z):
        import numpy as np
        xi, yi, zi = np.floor(x), np.floor(y), np.floor(z)
        fx, fy, fz = x - xi, y - yi, z - zi
        fx, fy, fz = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)
        xi, yi, zi = xi.astype(int), yi.astype(int), zi.astype(int)
        t = self.t
        out = 0.0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    w = (fx if dx else 1 - fx) * (fy if dy else 1 - fy) * (fz if dz else 1 - fz)
                    out = out + w * t[(xi + dx) & 63, (yi + dy) & 63, (zi + dz) & 63]
        return out


# ------------------------------------------------------------------ bake

def _emit_mat(name, color=None, attr=None, tex=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    for nd in list(nt.nodes):
        nt.nodes.remove(nd)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    em = nt.nodes.new("ShaderNodeEmission")
    nt.links.new(em.outputs[0], out.inputs[0])
    if attr:
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        nt.links.new(geo.outputs[attr], em.inputs["Color"])
    else:
        em.inputs["Color"].default_value = (*color, 1)
    if tex:
        nt.nodes.active = nt.nodes.new("ShaderNodeTexImage")
        nt.nodes.active.image = tex
    return mat


def bake_maps(ob, n):
    """pos / nrm / ao / slot id (index per texel, from emission) as numpy arrays, rows bottom to top."""
    import numpy as np
    scn = bpy.context.scene
    scn.render.engine = "CYCLES"
    scn.cycles.device = "CPU"
    scn.cycles.samples = 48
    if scn.world is None:
        scn.world = bpy.data.worlds.new("w")
    saved = [sl.material for sl in ob.material_slots]
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    res = {}
    k = len(saved)
    for key in ("pos", "nrm", "ids", "ao"):
        img = bpy.data.images.new("bake_" + key, n, n, alpha=False, float_buffer=True)
        if key == "ids":
            mats = [_emit_mat("id%d" % i, color=((i + 1) / 16.0,) * 3, tex=img) for i in range(k)]
        else:
            mats = [_emit_mat("b_" + key, color=(1, 1, 1), attr={"pos": "Position", "nrm": "Normal"}.get(key),
                              tex=img)] * k
        for sl, m in zip(ob.material_slots, mats):
            sl.material = m
        bpy.ops.object.bake(type="AO" if key == "ao" else "EMIT", margin=8, use_clear=True)
        px = np.array(img.pixels[:], dtype=np.float32).reshape(n, n, 4)
        res[key] = px[..., 0] if key in ("ids", "ao") else px[..., :3]
        bpy.data.images.remove(img)
        for m in set(mats):
            bpy.data.materials.remove(m)
    for sl, m in zip(ob.material_slots, saved):
        sl.material = m
    res["ids"] = np.clip(np.rint(res["ids"] * 16.0 - 1).astype(int), 0, k - 1)
    return res


# ------------------------------------------------------------------ paint

def paint_texels(maps, names, P, seed=7):
    """names = material slot names (lower case, e.g. rat_grey); returns float rgb array (n, n, 3) sRGB."""
    import numpy as np
    pos, nrm, ids, ao = maps["pos"], maps["nrm"], maps["ids"], np.clip(maps["ao"], 0, 1)
    n = pos.shape[0]
    x, y, z = pos[..., 0], pos[..., 1], pos[..., 2]
    nx, ny, nz = nrm[..., 0], nrm[..., 1], nrm[..., 2]
    N1, N2, N3, N4 = _Noise(seed), _Noise(seed + 1), _Noise(seed + 2), _Noise(seed + 3)
    # fur strokes run along the body (y); clumps are blobs; streaks are fine hairs
    streak = N1(x * 150, y * 26, z * 150) * 0.6 + N2(x * 300, y * 55, z * 300) * 0.4
    clump = N3(x * 38, y * 15, z * 38)
    patch = N4(x * 8, y * 6, z * 8) * 0.65 + N1(x * 19 + 5, y * 14, z * 19) * 0.35
    dirt = N2(x * 11 + 3, y * 9, z * 11)
    zb = _smooth(z, P["belly_z"], P["belly_top"])  # 0 low (belly/feet) .. 1 back
    up = np.clip(nz, -1, 1)
    # --- fur value
    v = P.get("v_base", 0.18) + P.get("v_clump", 0.50) * clump + P.get("v_streak", 0.30) * streak
    v = v + 0.16 * (up - 0.2)  # lit from above: back lighter, flanks darker
    belly = _smooth(P.get("belly_up", 0.15) - up, 0.0, 0.7) * (1 - zb * 0.5)
    ridge = _smooth(up, 0.55, 0.9) * _smooth(0.07 - np.abs(x), 0.0, 0.05)
    if "ridge_y" in P:                              # wolf: the dark ridge stops at the neck (no black stripe over the head)
        ridge = ridge * _smooth(y, P["ridge_y"], P["ridge_y"] + 0.1)
    v = v * (0.55 + 0.45 * ao) - 0.12 * dirt
    fur = _pick(_ramp(P["fur"]), v)
    bel = _pick(_ramp(P["belly"]), 0.15 + 0.7 * (0.5 * streak + 0.5 * clump) + 0.1 * ao)
    fur = np.where((belly > 0.5)[..., None], bel, fur)
    rid = _pick(_ramp(P["ridge"]), 0.2 + 0.8 * streak)
    fur = np.where((ridge > 0.35)[..., None], rid, fur)
    if "saddle" in P:                               # wolf: darker saddle down the back, paler throat, dark muzzle tip
        sy0, sy1 = P["saddle_y"]
        sm = _smooth(up, 0.15, 0.6) * _smooth(z, P.get("saddle_z", 0.0), P.get("saddle_z", 0.0) + 0.08) * _smooth(y, sy0, sy0 + 0.18) * (1 - _smooth(y, sy1 - 0.25, sy1))
        sm = sm * (0.7 + 0.5 * (patch - 0.5)) + 0.25 * (streak - 0.5) * sm
        fur = np.where((sm > 0.42)[..., None], _pick(_ramp(P["saddle"]), 0.15 + 0.8 * streak), fur)
        thr = ((ny < -0.45) | (up < -0.35)) & (y < P["throat_y"]) & (z > P["throat_z"][0]) & (z < P["throat_z"][1])
        fur = np.where(thr[..., None], bel, fur)
        mz = _smooth(P["muzzle_y"] - y, -0.02, 0.03) + 0.0 * x
        fur = np.where((mz > 0.5)[..., None], _pick(_ramp(P["muzzle"]), 0.2 + 0.8 * streak), fur)
    # --- mange: bald sore patches with a ragged, tufty edge
    m = patch + 0.22 * (streak - 0.5) - 0.10 * (1 - zb)
    bald = m > P["mange"]
    edge = (m > P["mange"] - 0.045) & ~bald
    sv = 0.12 + 0.5 * N3(x * 60, y * 40, z * 60) + 0.25 * (ao - 0.5) - 0.2 * _smooth(m, P["mange"], P["mange"] + 0.12)
    skin = _pick(_ramp(P["skin"]), sv)
    scab = (N4(x * 85, y * 85, z * 85) > 0.70) & bald
    skin = np.where(scab[..., None], _pick(_ramp(P["scab"]), N1(x * 140, y * 140, z * 140)), skin)
    fur = np.where(bald[..., None], skin, fur)
    fur = np.where(edge[..., None], _pick(_ramp(P["fur"]), 0.04 + 0.2 * streak), fur)
    # --- pink bits: dirty pink with grime in the folds, darker where the fur meets
    pv = 0.35 + 0.45 * N3(x * 50, y * 40, z * 50) + 0.45 * (ao - 0.6) + 0.1 * up
    pink = _pick(_ramp(P["pink"]), pv)
    gr = (dirt + 0.25 * (1 - ao) + 0.3 * (1 - zb) > 0.95)
    pink = np.where(gr[..., None], _pick(_ramp(P["grime"]), N2(x * 90, y * 90, z * 90)), pink) * 1.25
    # --- teeth: yellowed, dark at the root; mouth: dark red
    tv = 0.9 - 0.9 * _smooth(z, 0.17, 0.30) * 0.5 + 0.3 * (N1(x * 200, y * 200, z * 200) - 0.5) - 0.5 * (1 - ao)
    teeth = _pick(_ramp(P["teeth"]), tv)
    mouth = _pick(_ramp(P["mouth"]), 0.3 + 0.7 * N2(x * 90, y * 90, z * 90))
    if "rot" in P:                                  # rot-green patches: fur gone mouldy, dark spore specks inside
        r = N3(x * 9 + 7, y * 7, z * 9 + 2) * 0.6 + N1(x * 23, y * 17, z * 23) * 0.4 + 0.1 * (1 - zb)
        rot = r > P["rot_amount"]
        rv = 0.25 + 0.55 * N2(x * 55, y * 40, z * 55) + 0.3 * (ao - 0.5)
        rotc = _pick(_ramp(P["rot"]), rv)
        spore = N4(x * 110, y * 110, z * 110) > 0.78
        rotc = np.where(spore[..., None], _pick(_ramp(P["rot_mark"]), N1(x * 150, y * 150, z * 150)), rotc)
        fur = np.where(rot[..., None], rotc / 1.4, fur)   # (the lift below brightens it again)
        pink = np.where((r > P["rot_amount"] + 0.08)[..., None], rotc * 1.2, pink)
    if P.get("scars"):                              # tail scars (pink tail, y > 0.46 m): pale bands + a long gouge
        tl = y > 0.46
        band = (np.sin(y * 70 + 3 * N2(x * 20, y * 5, z * 20)) > 0.93) & tl & (y < 1.05)
        gouge = (np.abs(N3(x * 40, y * 9, z * 40) - 0.5) < 0.025) & tl
        scar = _pick(_ramp(P["scar"]), 0.3 + 0.6 * N1(x * 120, y * 120, z * 120))
        pink = np.where((band | gouge)[..., None], scar, pink)
    out = fur
    out = np.where((ids >= 0)[..., None], out * P.get("lift", 1.0), out)
    keyed = [("pink", pink), ("teeth", teeth), ("mouth", mouth)]
    for key, col in keyed:
        for i, nm in enumerate(names):
            if nm.endswith("_" + key):
                out = np.where((ids == i)[..., None], col, out)
    return np.clip(out, 0, 1)


def _srgb_to_lin(c):
    import numpy as np
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def paint(ob, P, seed=7, outdir=None):
    """Bake + paint `ob` (skinned, UV'd, slots rat_grey/pink/teeth/eye/mouth) and replace its materials."""
    import numpy as np
    n = P["res"]
    names = [sl.material.name.lower() for sl in ob.material_slots]
    maps = bake_maps(ob, n)
    rgb = paint_texels(maps, names, P, seed)
    # the eye mesh keeps its own emissive material; every other texel in the atlas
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
    # materials: slot 0 textured; the eye keeps a dim emissive red
    fur = bpy.data.materials.new("%s_fur" % ob.name)
    fur.use_nodes = True
    nt = fur.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = "Linear"
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.95
    for k in ("Specular IOR Level", "Specular"):
        if k in bsdf.inputs:
            bsdf.inputs[k].default_value = 0.1
    eye = bpy.data.materials.new("%s_eye" % ob.name)
    eye.use_nodes = True
    eb = eye.node_tree.nodes["Principled BSDF"]
    eb.inputs["Base Color"].default_value = (*P["eye"], 1)
    eb.inputs["Roughness"].default_value = 0.4
    eb.inputs["Emission Color"].default_value = (*P["eye"], 1)
    eb.inputs["Emission Strength"].default_value = P["eye_glow"]
    eye_i = [i for i, nm in enumerate(names) if nm.endswith("_eye")]
    me = ob.data
    own = [eye_i]            # slots that keep their own material: [eye, then each P["flat"] part]
    mats = [fur, eye]
    for key, hx in P.get("flat", {}).items():
        m = bpy.data.materials.new("%s_%s" % (ob.name, key))
        m.use_nodes = True
        fb = m.node_tree.nodes["Principled BSDF"]
        fb.inputs["Base Color"].default_value = (*_srgb_to_lin(_ramp([hx])[0]), 1)
        fb.inputs["Roughness"].default_value = 0.95
        own.append([i for i, nm in enumerate(names) if nm.endswith("_" + key)])
        mats.append(m)
    slot_of = [next((j + 1 for j, grp in enumerate(own) if p.material_index in grp), 0) for p in me.polygons]
    me.materials.clear()                      # clear() resets every polygon to slot 0: set indices after it
    for m in mats:
        me.materials.append(m)
    for p, j in zip(me.polygons, slot_of):
        p.material_index = j
    return img


def _colours(img):
    import numpy as np
    px = np.array(img.pixels[:], dtype=np.float32).reshape(-1, 4)[:, :3]
    return len({tuple(c) for c in np.rint(px * 255).astype(int)})


# ------------------------------------------------------------------ standalone preview

def preview(kind, ob, outdir):
    from mathutils import Vector
    os.makedirs(outdir, exist_ok=True)
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    sh = scn.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_cavity = False
    sh.show_shadows = True
    sh.show_specular_highlight = False
    scn.world = bpy.data.worlds.new("pw")
    scn.world.color = (0.20, 0.22, 0.24)
    scn.render.resolution_x, scn.render.resolution_y = 1000, 700
    bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
    g = bpy.context.active_object
    gm = bpy.data.materials.new("ground")
    gm.diffuse_color = (0.18, 0.2, 0.15, 1)
    g.data.materials.append(gm)
    cd = bpy.data.cameras.new("cam")
    cd.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    outs = []
    for name, az, el, scale, at in (("34", -34, 34, 1.8, Vector((0, 0.1, 0.25))),
                                    ("side", -90, 0, 1.8, Vector((0, 0.1, 0.3))),
                                    ("back", 150, 40, 1.8, Vector((0, 0.1, 0.25)))):
        a, e = math.radians(az), math.radians(el)
        d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = at + d * 6
        cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
        cd.ortho_scale = scale
        p = os.path.join(outdir, "%s_%s.png" % (kind, name))
        scn.render.filepath = p
        bpy.ops.render.render(write_still=True)
        outs.append(p)
    return outs


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    kind = args[0] if args else "rat"
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import quadruped as q
    cfg = q.QUADRUPEDS[kind]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = q.build_body(kind, cfg, args)
    arm, B = q.build_armature(cfg["rig"], kind)
    q.skin(ob, arm, B, cfg["rig"])
    img = paint(ob, PALETTES[kind], outdir=PREVIEW)
    print("[rat_paint] distinct texture colours:", _colours(img))
    for p in preview(kind, ob, PREVIEW):
        print("[rat_paint] preview", p)


if __name__ == "__main__":
    main()
