"""Re-theme the Quaternius 'Bestiary - Dungeon Monsters Kit' (Imp, Puglin) to the Emberfall look (A0c).

Run:  blender -b -P art/models/bestiary_retex.py
In : assets/models/quaternius/bestiary/_src/T_<Name>_*.png  (textures from the zip) and
     assets/models/quaternius/bestiary/<Name>.glb (original, kept as _src/<Name>_orig.glb on first run)
Out: assets/models/quaternius/bestiary/<Name>.glb  (same meshes/rig/UVs; textures swapped in the glb)

The models are textured (not vertex coloured), so we repaint BaseColor_1 (UV layout untouched): the
original luminance drives a dull palette ramp (>=20 hand-picked colours per monster, interpolated),
low-saturation areas (bone, tusks, iron) use a separate ramp, noise adds hue drift and grime.
Emissive is dimmed to a faint ember glow, ORM is made fully rough/non-metal (AO kept), normal kept.
The glb is patched at the binary level (image bufferViews replaced), so the rig is bit-identical.
"""
import bpy, json, os, shutil, struct
import numpy as np

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
DIR = f"{ROOT}/assets/models/quaternius/bestiary"
SRC = f"{DIR}/_src"

def H(h):
    h = h.lstrip("#"); return [int(h[i:i+2], 16) / 255 for i in (0, 2, 4)]
def s2l(c): c = np.asarray(c, np.float32); return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def l2s(c): c = np.clip(c, 0, 1); return np.where(c <= .0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - .055)

# dark -> light, sRGB hex. 'skin' = saturated regions, 'hard' = low-saturation (bone/iron/tusk), 'deep' = near-black
PAL = {
 "Imp": {
  "skin": ["#1f1412","#2a1a16","#35201a","#40261d","#4c2e22","#583627","#653f2d","#734a34","#80563d","#8b6244"],
  "hard": ["#25231f","#322f29","#403c34","#4f4a40","#5f5849","#6f6757","#7e7664"],
  "deep": ["#0e0b0b","#151011","#1c1514"],
 },
 "Puglin": {
  "skin": ["#1c1a12","#25221a","#2f2b1e","#3a3524","#463f2b","#524a32","#5f5639","#6c623f","#796e47","#867b50"],
  "hard": ["#2a2822","#37342b","#454134","#554f40","#665f4d","#776f5a","#887f68"],
  "deep": ["#0d0c09","#14120e","#1b1812"],
 },
}
GAIN = {"Imp": 1.15, "Puglin": 1.94}              # Puglin ramp reads too dark in the gloom otherwise (1.55 -> 1.94, +25%)
EMISSIVE_SCALE = 0.30
EMBER = np.array([1.0, .62, .30], np.float32)   # tint so the glow reads as faint ember, not neon

def ramp(cols, t):
    cols = s2l(np.array([H(c) for c in cols], np.float32))
    t = np.clip(t, 0, .9999) * (len(cols) - 1); i = t.astype(int); f = (t - i)[..., None]
    return cols[i] * (1 - f) + cols[i + 1] * f

def smooth_noise(h, w, cells, seed):
    rng = np.random.default_rng(seed)
    g = rng.random((cells + 1, cells + 1)).astype(np.float32)
    ys = np.linspace(0, cells, h, endpoint=False, dtype=np.float32); xs = np.linspace(0, cells, w, endpoint=False, dtype=np.float32)
    y0 = ys.astype(int); x0 = xs.astype(int); fy = (ys - y0)[:, None]; fx = (xs - x0)[None, :]
    fy = fy * fy * (3 - 2 * fy); fx = fx * fx * (3 - 2 * fx)
    a = g[y0][:, x0]; b = g[y0][:, x0 + 1]; c = g[y0 + 1][:, x0]; d = g[y0 + 1][:, x0 + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

def load(path):
    im = bpy.data.images.load(path); im.colorspace_settings.name = 'Non-Color'
    w, h = im.size; a = np.empty(w * h * 4, np.float32); im.pixels.foreach_get(a)
    return a.reshape(h, w, 4), im

def save(arr, name):
    h, w, _ = arr.shape
    im = bpy.data.images.new(name, w, h, alpha=True); im.colorspace_settings.name = 'Non-Color'
    im.pixels.foreach_set(np.clip(arr, 0, 1).astype(np.float32).ravel()); im.file_format = 'PNG'
    p = f"{SRC}/themed_{name}.png"; im.filepath_raw = p; im.save(); return p

def paint(name):
    a, _ = load(f"{SRC}/T_{name}_BaseColor_1.png")      # raw bytes (Non-Color) = sRGB-encoded values
    h, w, _ = a.shape; rgb = a[..., :3]
    mx = rgb.max(-1); mn = rgb.min(-1); sat = (mx - mn) / np.maximum(mx, 1e-4)
    lum = rgb @ np.array([.30, .59, .11], np.float32)
    seed = sum(map(ord, name))
    big = smooth_noise(h, w, 6, seed); mid = smooth_noise(h, w, 24, seed + 1); fine = smooth_noise(h, w, 128, seed + 2)
    # normalise luminance so every monster uses its full ramp
    lo, hi = np.percentile(lum, 2), np.percentile(lum, 98)
    t = np.clip((lum - lo) / max(hi - lo, 1e-3), 0, 1)
    t = np.clip(t * .88 + (big - .5) * .22 + (mid - .5) * .12 + (fine - .5) * .06, 0, 1)
    P = PAL[name]
    skin = ramp(P["skin"], t); hard = ramp(P["hard"], t); deep = ramp(P["deep"], t)
    k = np.clip((.20 - sat) / .10, 0, 1)[..., None]              # low saturation -> hard ramp
    out = skin * (1 - k) + hard * k
    d = np.clip((.10 - lum) / .06, 0, 1)[..., None]              # near-black outlines/crevices -> deep ramp
    out = out * (1 - d) + deep * d
    # grime: darken broad patches, tiny hue drift keeps them from reading flat
    out *= (1 - .22 * np.clip(big * 1.6 - .5, 0, 1))[..., None]
    drift = (mid - .5)[..., None] * np.array([.05, .02, -.03], np.float32)
    out = np.clip(out * (1 + drift), 0, 1) * .94 * GAIN[name]
    res = np.concatenate([l2s(out), a[..., 3:4]], -1)
    base = save(res, f"{name}_BaseColor")
    e, _ = load(f"{SRC}/T_{name}_Emissive.png")
    el = e[..., :3].max(-1, keepdims=True)
    em = np.concatenate([np.clip(el * EMBER * EMISSIVE_SCALE, 0, 1), np.ones_like(el)], -1)
    emi = save(em, f"{name}_Emissive")
    o, _ = load(f"{SRC}/T_{name}_ORM.png")
    o[..., 1] = 1.0; o[..., 2] = 0.0                             # matte, non-metal; AO (R) kept
    orm = save(o, f"{name}_ORM")
    return {"T_%s_BaseColor_1" % name: base, "T_%s_BaseColor_1.png" % name: base, "T_%s_Emissive" % name: emi, "T_%s_ORM" % name: orm}

def patch(name, repl):
    orig = f"{SRC}/{name}_orig.glb"
    if not os.path.exists(orig): shutil.copy(f"{DIR}/{name}.glb", orig)
    b = open(orig, "rb").read()
    jl = struct.unpack("<I", b[12:16])[0]; j = json.loads(b[20:20 + jl])
    bl = struct.unpack("<I", b[20 + jl:24 + jl])[0]; blob = b[28 + jl:28 + jl + bl]
    bvs = j["bufferViews"]; chunks = []; off = 0
    new = {}
    for im in j["images"]:
        if im["name"] in repl: new[im["bufferView"]] = open(repl[im["name"]], "rb").read()
    for i, bv in enumerate(bvs):
        data = new.get(i, blob[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]])
        pad = (-off) % 4; chunks.append(b"\0" * pad); off += pad
        bv["byteOffset"] = off; bv["byteLength"] = len(data); chunks.append(data); off += len(data)
    pad = (-off) % 4; chunks.append(b"\0" * pad); off += pad
    j["buffers"][0]["byteLength"] = off
    for m in j["materials"]:
        m["emissiveFactor"] = [1, 1, 1]
        m.setdefault("extensions", {})["KHR_materials_emissive_strength"] = {"emissiveStrength": 1.0}
        m["pbrMetallicRoughness"]["metallicFactor"] = 0.0; m["pbrMetallicRoughness"]["roughnessFactor"] = 1.0
    js = json.dumps(j, separators=(",", ":")).encode(); js += b" " * ((-len(js)) % 4)
    bin_ = b"".join(chunks)
    out = struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + 8 + len(bin_)) + struct.pack("<I4s", len(js), b"JSON") + js + struct.pack("<I4s", len(bin_), b"BIN\0") + bin_
    open(f"{DIR}/{name}.glb", "wb").write(out); print("PATCHED", name, len(out))

for n in ("Imp", "Puglin"): patch(n, paint(n))
