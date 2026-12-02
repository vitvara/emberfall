"""Four-legged monsters: an adjustable quadruped skeleton + a body mesh fitted to it (rat first, A1.1).

Run:  blender -b --python-exit-code 1 -P art/models/quadruped.py -- rat [--src <Rat.obj or OBJ-*.zip>]
Writes assets/models/quaternius/monsters/<kind>/<kind>.glb (git-ignored: built from a pack mesh) and
previews art/out/<kind>_body/<kind>_{34,side,pose,bones}.png (pose = bite test of the weights, bones = x-ray).
Clips idle / run / bite / die (A1.3) come from quadruped_anims.py, built from the same params; a kind lists
extra clips in cfg["clips"] (rat_queen: "lash").
The boar (A1.5) has no pack mesh: its body is made from code (boar_body.py), same rig builder, clips and painter.

A kind can be a variant of another: rat_queen = deep copy of the rat dict + "variant" (bloat, crown, tail
scars, eye size; prep_rat reads it) + its own palette in rat_paint.PALETTES. Same source, same rig params.

Source: the rat is Rat.obj from the OBJ animal pack (~/Downloads/OBJ-*.zip, see reports/a0_pack_search.md),
read straight from the zip, never copied into the repo. prep_rat reshapes it in raw units (straight tail with
a rebuilt tip, big cupped ears, bigger wider head) and adds parts (fangs, eye gems, a jagged fur ridge); the
body is decimated (X-symmetric) so all lands on src.tris, scaled to metres, slit at the mouth, smart-UV'd for
A1.2's paint, and given flat placeholder materials (grey, pink, teeth, eye, mouth).

Frame: metres, Z up, the beast faces -Y (Godot +Z after export), origin on the ground between the feet,
its left side is +X (".L"). Every bone's X axis is world +X, so pitching any bone (legs, spine, neck,
head, jaw, tail) is a rotation about its local X on both sides: + turns a forward-pointing tip down (jaw
opens, head dips), a backward-pointing tip up (tail lifts), a downward-pointing tip back (leg swings back).

Skeleton params (QUADRUPEDS[kind]["rig"]); a boar or a wolf is another dict, same builder:
  spine   pelvis (y, z), chest (y, z), arch (m, upward bulge), count (bones: hips, spine_1.., chest)
  neck    end (y, z): where the head starts (the neck runs from the chest point to it)
  head    length (m), pitch (deg from horizontal-forward, + = up)
  jaw     pivot (y, z), length, pitch; mouth = (z at the pivot, z at the jaw tip): the lip line. The mesh
          is slit along it in front of corner (y of the mouth corner) and lined with a dark mouth, skin
          under the line goes to the jaw (the auto weights blur the mouth)
  legs    front / hind: root (x, y, z) on the left side (mirrored to the right), bones = 4 x (length,
          angle in degrees from straight down, + = toward the head): upper, lower, cannon (meta-
          carpal / -tarsal) and foot (toes). Front legs hang off the chest, hind legs off the hips.
  tail    base (y, z), length (total), pitch = one angle per bone (deg from horizontal-backward, + = up);
          the bone count is len(pitch). Tail skin is weighted along the chain, not by bone heat.
  ears    optional: root, tip (x, y, z) of the left ear (mirrored); bones ear.L/.R on the head. A loose
          mesh island lying along an ear bone is weighted to it whole (twitches), the rest never is.
Bones: root, hips, spine_1.., chest, neck, head, jaw, ear.L/.R, {front,hind}_{upper,lower,cannon,foot}.{L,R},
tail_1..
"""
import copy
import glob
import math
import os
import sys
import tempfile
import zipfile

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import quadruped_anims  # noqa: E402  (clips: idle, run, bite, die)

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "models", "quaternius", "monsters")
PREVIEW = os.path.join(ROOT, "art", "out")

QUADRUPEDS = {
    "rat": {
        # source mesh: raw OBJ units -> metres (back ~0.56 m: knee-high to a 1.8 m hero, nose to rump ~1 m)
        "src": {"zip_glob": "~/Downloads/OBJ-*.zip", "member": "OBJ/Rat.obj", "scale": 0.25, "origin_y": 0.1,
                "tris": 2200},
        "colors": {"Grey": (0.13, 0.115, 0.105), "Pink": (0.46, 0.30, 0.28), "Teeth": (0.62, 0.55, 0.36),
                   "Eye": (0.55, 0.06, 0.03), "Mouth": (0.16, 0.035, 0.04)},
        "rig": {
            "spine": {"pelvis": (0.27, 0.36), "chest": (-0.16, 0.33), "arch": 0.04, "count": 4},
            "neck": {"end": (-0.27, 0.35)},
            "head": {"length": 0.32, "pitch": -7.0},
            "jaw": {"pivot": (-0.33, 0.275), "length": 0.20, "pitch": -6.0, "mouth": (0.258, 0.262),
                    "corner": -0.40},
            "legs": {
                "front": {"root": (0.085, -0.20, 0.27),
                          "bones": [(0.14, -27), (0.10, 25), (0.083, 65), (0.075, 84)]},
                "hind": {"root": (0.11, 0.29, 0.31),
                         "bones": [(0.16, 39), (0.19, -65), (0.175, 59), (0.072, 82)]},
            },
            "tail": {"base": (0.46, 0.19), "length": 0.775, "pitch": [-48, -12, 4, 14, 22]},
            "ears": {"root": (0.085, -0.235, 0.375), "tip": (0.13, -0.195, 0.58)},
        },
        "anim": {},                     # overrides for quadruped_anims.STYLE (none: the rat is the default)
        "clips": [],                    # extra clips beyond idle / run / bite / die
    },
}


def _variant(base, **over):
    """A new kind from another: deep copy of its dict, top-level keys replaced / dict keys merged."""
    d = copy.deepcopy(QUADRUPEDS[base])
    for k, v in over.items():
        if isinstance(v, dict) and isinstance(d.get(k), dict):
            d[k].update(v)
        else:
            d[k] = v
    return d


# Rat Queen (A1.4b): the rat ~1.25x as bloated sow, a straw-and-grain crown, a thick scarred tail, a big sick eye.
# The game scales her x2 (elite) on top of the rat's scale. bloat: x = flank widening, down = belly sag,
# up = back hump (fractions); the weight runs along the body (raw y), the legs and head are untouched.
QUADRUPEDS["rat_queen"] = _variant(
    "rat",
    src={"tris": 3000},
    colors={"Straw": (0.45, 0.38, 0.2), "Grain": (0.5, 0.36, 0.12)},
    variant={"bloat": {"x": 0.3, "down": 0.2, "up": 0.1, "y0": -0.35, "y1": 0.15, "y2": 1.45, "y3": 2.0},
             "tail_thick": 1.5, "eye_scale": 1.5, "crown": True},
    clips=["lash"],
)


# Rat Shaman (MB6d): a lean old rat (a little bigger than a plain one, x1.5 in game), bone antlers lashed to the skull
# with purple feathers hanging off them, a thin scarred tail, glowing violet eyes. Own palette in rat_paint.
QUADRUPEDS["rat_shaman"] = _variant(
    "rat",
    src={"tris": 2900},
    colors={"Straw": (0.75, 0.7, 0.55), "Grain": (0.35, 0.12, 0.4)},
    variant={"eye_scale": 1.4, "shaman": True},
)


# Rat King (DG8, look (a) folklore rat king): the rat, hulking and scarred, with a writhing mass of small rats knotted
# to his tail and clinging to his back. Each small rat is its own bone (knot_N, parent = the spine / tail bone it
# rides) so quadruped_anims wiggles them in every clip. knots: at = (x, y, z) in metres (z = the rat's belly),
# yaw = degrees (0 = head to the front, + turns left), pitch = nose up, size = 1 is ~0.22 m nose to rump.
# The game scales him up on top of the rat's scale.
QUADRUPEDS["rat_king"] = _variant(
    "rat",
    src={"tris": 4600},
    colors={"KFur": (0.1, 0.085, 0.075), "KPink": (0.4, 0.26, 0.24), "KEye": (0.7, 0.1, 0.05)},
    variant={"bloat": {"x": 0.18, "down": 0.1, "up": 0.22, "y0": -0.35, "y1": 0.15, "y2": 1.45, "y3": 2.0},
             "tail_thick": 1.9, "eye_scale": 1.6, "knots": True},
    clips=["lash"],
)
QUADRUPEDS["rat_king"]["rig"]["knots"] = [
    # clinging to his back and shoulders, heads up and out
    {"at": (0.00, 0.20, 0.56), "yaw": 25, "pitch": 10, "size": 1.0, "parent": "spine_2"},
    {"at": (0.13, -0.02, 0.56), "yaw": -50, "pitch": 13, "size": 0.9, "parent": "spine_2"},
    {"at": (-0.13, -0.05, 0.55), "yaw": 70, "pitch": 12, "size": 1.0, "parent": "spine_2"},
    {"at": (0.10, 0.30, 0.52), "yaw": 140, "pitch": 5, "size": 0.85, "parent": "spine_1"},
    {"at": (-0.04, -0.20, 0.55), "yaw": -20, "pitch": 15, "size": 0.8, "parent": "chest"},
    # the knot on his tail: five rats tangled round it, tails braided into it
    {"at": (0.00, 0.64, 0.20), "yaw": 160, "pitch": 3, "size": 1.0, "parent": "tail_3"},
    {"at": (0.09, 0.72, 0.26), "yaw": -110, "pitch": 10, "size": 0.9, "parent": "tail_3"},
    {"at": (-0.09, 0.70, 0.16), "yaw": 100, "pitch": -3, "size": 0.95, "parent": "tail_3"},
    {"at": (0.03, 0.80, 0.12), "yaw": 30, "pitch": 17, "size": 0.85, "parent": "tail_3"},
    {"at": (-0.04, 0.76, 0.30), "yaw": -170, "pitch": 13, "size": 0.8, "parent": "tail_3"},
]


# Boar (A1.5): same builder, its own rig; the body is made from code (boar_body.py), no pack mesh. Heavy barrel, high
# shoulder hump, short thick legs (hooves), a long wedge snout, a short tail. Gore = the bite clip as a head sweep.
QUADRUPEDS["boar"] = {
    "src": {"scale": 1.0, "origin_y": 0.0, "tris": 0},
    "builder": "boar",
    "colors": {"Grey": (0.10, 0.085, 0.07), "Pink": (0.2, 0.15, 0.13), "Teeth": (0.7, 0.65, 0.5),
               "Eye": (0.6, 0.08, 0.03)},
    "rig": {
        "spine": {"pelvis": (0.40, 0.66), "chest": (-0.30, 0.70), "arch": 0.03, "count": 4},
        "neck": {"end": (-0.62, 0.69)},
        "head": {"length": 0.66, "pitch": -22.0},
        "jaw": {"pivot": (-0.82, 0.52), "length": 0.44, "pitch": -22.0, "mouth": (0.50, 0.36)},
        "legs": {
            "front": {"root": (0.19, -0.30, 0.555),
                      "bones": [(0.23, -28), (0.21, 34), (0.12, -6), (0.09, 62)]},
            "hind": {"root": (0.21, 0.36, 0.54),
                     "bones": [(0.26, 42), (0.25, -52), (0.15, 32), (0.10, 62)]},
        },
        "tail": {"base": (0.62, 0.64), "length": 0.42, "pitch": [-50, -25, 0]},
        "ears": {"root": (0.13, -0.74, 0.80), "tip": (0.215, -0.79, 0.975)},
    },
    "anim": {
        "idle": {"look": 10.0, "nod": 4.0, "sniff": 2.0, "tail_sway": 5.0},
        "run": {"froude": 2.8, "duty": 0.42, "sweep": 0.88, "lift": (0.3, 0.2), "flex": 5.0, "pitch": 3.0,
                "bob": 0.03, "surge": 0.02, "tail": [-30, -10, 14], "ears": -20.0, "jaw": 2.0},
        "bite": {"length": 0.6, "hit": 0.36, "rear": 0.03, "lunge": 0.16, "jaw": 4.0, "step": 0.06, "tilt": 0.3, "gore": 1},
        "die": {"length": 1.3, "roll": 90.0, "bounce": 5.0},
    },
    "clips": [],
}

# Pumpkin boar (A1.6a): the boar as an Emberleaf elite. Same rig, clips and painter; only the palette differs
# (rust-orange gloom bristle, moss-green grime, ember eyes). The game's elite scale goes on top, as for the boar.
QUADRUPEDS["pumpkin_boar"] = _variant("boar")


# Grey wolf (A1.8): the Wolf.gltf mesh of the glTF pack (mesh only, from the zip; wolf_body.py), reshaped lean and leggy,
# on our rig. Params are fitted by eye to the reshaped mesh (the "bones" preview). No ear bones: the pack's ears are
# part of the head. The extra clip "howl" sits back and sings.
QUADRUPEDS["wolf"] = {
    "src": {"scale": 0.33, "tris": 2400, "eye": 1.0},
    "builder": "wolf",
    "colors": {"Grey": (0.2, 0.2, 0.21), "Pink": (0.06, 0.055, 0.055), "Teeth": (0.62, 0.58, 0.45),
               "Eye": (0.7, 0.45, 0.05), "Mouth": (0.15, 0.04, 0.045)},
    "rig": {
        "spine": {"pelvis": (0.32, 0.70), "chest": (-0.30, 0.72), "arch": 0.03, "count": 4},
        "neck": {"end": (-0.60, 0.86)},
        "head": {"length": 0.33, "pitch": -10.0},
        "jaw": {"pivot": (-0.70, 0.76), "length": 0.21, "pitch": -8.0, "mouth": (0.76, 0.785), "corner": -0.76},
        "legs": {
            "front": {"root": (0.10, -0.30, 0.64),
                      "bones": [(0.24, -14), (0.24, 16), (0.14, -2), (0.12, 82)]},
            "hind": {"root": (0.10, 0.30, 0.62),
                     "bones": [(0.24, 40), (0.30, -63), (0.28, 16), (0.11, 80)]},
        },
        "tail": {"base": (0.50, 0.74), "length": 0.52, "pitch": [-2, 0, 2, 4]},
    },
    "anim": {"run": {"sweep": 0.62, "lift": (0.16, 0.12), "froude": 2.0}, "bite": {"step": 0.08, "lunge": 0.3, "rear": 0.1}},
    "clips": ["howl"],
}


# ------------------------------------------------------------------ skeleton

def _down(angle):
    """Unit vector in the side plane: angle degrees from straight down, + toward the head (-Y)."""
    a = math.radians(angle)
    return Vector((0.0, -math.sin(a), -math.cos(a)))


def _fwd(pitch):
    a = math.radians(pitch)
    return Vector((0.0, -math.cos(a), math.sin(a)))


def _back(pitch):
    a = math.radians(pitch)
    return Vector((0.0, math.cos(a), math.sin(a)))


def skeleton_points(R):
    """{bone: (head, tail, parent)} in metres, from the params alone (no Blender needed)."""
    B = {"root": (Vector((0, 0, 0)), Vector((0, 0, 0.12)), None)}
    sp = R["spine"]
    p0 = Vector((0, sp["pelvis"][0], sp["pelvis"][1]))
    p1 = Vector((0, sp["chest"][0], sp["chest"][1]))
    n = sp["count"]
    pts = [p0.lerp(p1, i / n) + Vector((0, 0, 4 * sp["arch"] * (i / n) * (1 - i / n))) for i in range(n + 1)]
    names = ["hips"] + ["spine_%d" % i for i in range(1, n - 1)] + ["chest"]
    parent = "root"
    for i, nm in enumerate(names):
        B[nm] = (pts[i], pts[i + 1], parent)
        parent = nm
    chest = pts[-1]
    neck_end = Vector((0, R["neck"]["end"][0], R["neck"]["end"][1]))
    B["neck"] = (chest, neck_end, "chest")
    B["head"] = (neck_end, neck_end + _fwd(R["head"]["pitch"]) * R["head"]["length"], "neck")
    j = R["jaw"]
    jp = Vector((0, j["pivot"][0], j["pivot"][1]))
    B["jaw"] = (jp, jp + _fwd(j["pitch"]) * j["length"], "head")
    if "ears" in R:
        for side, sx in (("L", 1), ("R", -1)):
            e = R["ears"]
            B["ear." + side] = (Vector((e["root"][0] * sx, e["root"][1], e["root"][2])),
                                Vector((e["tip"][0] * sx, e["tip"][1], e["tip"][2])), "head")
    for leg, L in R["legs"].items():
        for side, sx in (("L", 1), ("R", -1)):
            p = Vector((L["root"][0] * sx, L["root"][1], L["root"][2]))
            parent = "chest" if leg == "front" else "hips"
            for nm, (ln, ang) in zip(("upper", "lower", "cannon", "foot"), L["bones"]):
                q = p + _down(ang) * ln
                bn = "%s_%s.%s" % (leg, nm, side)
                B[bn] = (p, q, parent)
                p, parent = q, bn
    t = R["tail"]
    p = Vector((0, t["base"][0], t["base"][1]))
    seg = t["length"] / len(t["pitch"])
    parent = "hips"
    for i, ang in enumerate(t["pitch"]):
        q = p + _back(ang) * seg
        bn = "tail_%d" % (i + 1)
        B[bn] = (p, q, parent)
        p, parent = q, bn
    for i, k in enumerate(R.get("knots", ())):
        c = Vector(k["at"])
        c.x = 0.0                           # (a bone is a short stick up from the rat's belly; x stays in the mesh)
        B["knot_%d" % (i + 1)] = (c, c + Vector((0, 0, 0.1)), k["parent"])
    return B


def build_armature(R, name):
    B = skeleton_points(R)
    arm_data = bpy.data.armatures.new(name + "_rig")
    arm = bpy.data.objects.new(name + "_rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for nm, (h, t, _p) in B.items():
        eb = arm_data.edit_bones.new(nm)
        eb.head, eb.tail = h, t
        d = (t - h).normalized()
        eb.align_roll(Vector((1, 0, 0)).cross(d))          # local X = world +X
    for nm, (h, _t, p) in B.items():
        if p:
            eb = arm_data.edit_bones[nm]
            eb.parent = arm_data.edit_bones[p]
            eb.use_connect = (eb.parent.tail - h).length < 1e-5
    arm_data.edit_bones["root"].use_deform = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm, B


# ------------------------------------------------------------------ source mesh

def find_src(cfg, args):
    src = args[args.index("--src") + 1] if "--src" in args else None
    if src is None:
        zips = sorted(glob.glob(os.path.expanduser(cfg["zip_glob"])))
        if not zips:
            raise SystemExit("no source: pass --src <obj or zip> (%s)" % cfg["zip_glob"])
        src = zips[-1]
    if src.endswith(".zip"):
        tmp = tempfile.mkdtemp(prefix="quadruped_")
        with zipfile.ZipFile(src) as z:
            stem = cfg["member"][:-4]
            for m in (stem + ".obj", stem + ".mtl"):
                if m in z.namelist():
                    z.extract(m, tmp)
        src = os.path.join(tmp, cfg["member"])
    return src


def import_obj(path):
    bpy.ops.wm.obj_import(filepath=path)
    ob = bpy.context.selected_objects[0]
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


def _smooth(x, e0, e1):
    t = min(1.0, max(0.0, (x - e0) / (e1 - e0)))
    return t * t * (3 - 2 * t)


def prep_rat(ob, V=None, K=(), scale=0.25, origin_y=0.1):
    """Raw OBJ units (head -Y, up Z, back 2.24 high, tail to y 4.7). Straightens the tail and rebuilds its
    curled tip, swaps the small pack ears for big cupped ones, makes the head bigger and wider, and returns
    the extra parts (ears, fangs, eye gems, a jagged fur ridge) as {material name: [faces]} for add_parts.
    V = cfg["variant"] (rat_queen): bloated flanks / belly, thick tail, bigger eyes, a crown of stalks."""
    V = V or {}
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    pink = me.materials.find("Pink")
    parts = {"Grey": [], "Pink": [], "Teeth": [], "Eye": []}
    if V.get("crown") or V.get("shaman"):
        parts.update({"Straw": [], "Grain": []})
    if V.get("knots"):
        parts.update({"KFur": [], "KPink": [], "KEye": []})
        _knots(parts, V, K, scale, origin_y)
    # tail: cut the curled end, centre the rest on x = 0, then extrude a tapering, lifting tip
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.y > 3.4], context="VERTS")
    tail = [v for v in bm.verts if v.co.y > 1.9]
    for v in tail:
        near = [w.co.x for w in tail if abs(w.co.y - v.co.y) < 0.08]
        v.co.x -= sum(near) / len(near) * _smooth(v.co.y, 1.95, 2.3)
    rim = [e for e in bm.edges if e.is_boundary and e.verts[0].co.y > 3.0]
    ring = list({v for e in rim for v in e.verts})
    ym = sum(v.co.y for v in ring) / len(ring)
    for v in ring:
        v.co.y = ym
    for step in range(4):
        ext = bmesh.ops.extrude_edge_only(bm, edges=rim)
        nv = [g for g in ext["geom"] if isinstance(g, bmesh.types.BMVert)]
        rim = [g for g in ext["geom"] if isinstance(g, bmesh.types.BMEdge)]
        cen = sum((v.co for v in nv), Vector()) / len(nv)
        for v in nv:
            v.co = cen + (v.co - cen) * 0.72 + Vector((0, 0.3, 0.05 + 0.03 * step))
    tipv = list({v for e in rim for v in e.verts})
    cen = sum((v.co for v in tipv), Vector()) / len(tipv)
    bmesh.ops.pointmerge(bm, verts=tipv, merge_co=cen + Vector((0, 0.25, 0.08)))
    for f in bm.faces:
        if f.calc_center_median().y > 3.3:
            f.material_index = pink
    # ears: drop the pack's little flaps (fill the holes), remember where they sat
    ear_bases = []
    for sx in (1, -1):
        ear_f = [f for f in bm.faces if f.material_index == pink and f.calc_center_median().z > 1.45
                 and -1.1 < f.calc_center_median().y < -0.6 and f.calc_center_median().x * sx > 0.1]
        ear_v = {v for f in ear_f for v in f.verts}
        ring = [v for v in ear_v if any(f.material_index != pink for f in v.link_faces)]
        ear_bases.append(sum((v.co for v in ring), Vector()) / len(ring))
        bmesh.ops.delete(bm, geom=ear_f, context="FACES_ONLY")
        loose = [v for v in bm.verts if not v.link_faces]
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    if "bloat" in V:
        b = V["bloat"]
        for v in bm.verts:
            w = _smooth(v.co.y, b["y0"], b["y1"]) * (1 - _smooth(v.co.y, b["y2"], b["y3"]))
            if w <= 0 or v.co.z < 0.35:
                continue
            lo = _smooth(v.co.z, 0.35, 1.0)                  # the leg roots / bottom edge stay put
            dz = v.co.z - 1.3
            v.co.x *= 1 + b["x"] * w * lo
            v.co.z += (dz * (b["down"] if dz < 0 else b["up"]) * w * lo)
    if "tail_thick" in V:
        for v in bm.verts:
            if v.co.y > 2.0:
                k = 1 + (V["tail_thick"] - 1) * _smooth(v.co.y, 2.0, 2.6) * (1 - _smooth(v.co.y, 3.4, 4.6))
                zc = 0.2 + 0.8 * (1 - _smooth(v.co.y, 2.0, 2.8))   # the tail's axis height along it
                v.co.x *= k
                v.co.z = zc + (v.co.z - zc) * k
    # head: bigger and wider (scaled about the back of the skull)
    c = Vector((0.0, -0.85, 1.35))
    for v in bm.verts:
        w = _smooth(-v.co.y, 0.6, 0.95) * _smooth(v.co.z, 0.75, 1.0)
        if w > 0:
            d = v.co - c
            v.co = v.co.lerp(c + Vector((d.x * 1.3, d.y * 1.08, d.z * 1.18)), w)
    ear_bases = [c + Vector(((b.x - c.x) * 1.3, (b.y - c.y) * 1.08, (b.z - c.z) * 1.18)) for b in ear_bases]
    bm.to_mesh(me)
    from mathutils.bvhtree import BVHTree
    bvh = BVHTree.FromBMesh(bm)
    bm.free()

    def surface(origin, direction):
        hit = bvh.ray_cast(origin, direction)
        return hit[0], hit[1]

    # big cupped ears: pink inside, grey back, opening forward and out, leaning back (menacing)
    outline = [(-0.13, 0.0), (-0.24, 0.17), (-0.27, 0.38), (-0.2, 0.57), (-0.06, 0.68),
               (0.09, 0.66), (0.22, 0.52), (0.27, 0.31), (0.2, 0.11), (0.12, 0.0)]
    for b, sx in zip(ear_bases, (1, -1)):
        up = Vector((0.45 * sx, 0.45, 1.0)).normalized()
        n = Vector((0.75 * sx, -1.0, 0.1))
        n = (n - up * n.dot(up)).normalized()
        wv = up.cross(n) * sx
        o = b - up * 0.08
        fr = [o + wv * x * 1.25 + up * y * 1.25 for x, y in outline]
        ctr = o + up * 0.38 * 1.25
        cf = ctr - n * 0.09
        bk = [p - n * 0.05 for p in fr]
        cb = ctr - n * 0.17
        k = len(fr)
        for i in range(k):
            a, bb = fr[i], fr[(i + 1) % k]
            if i != k - 1:
                parts["Pink"].append((cf, a, bb) if sx > 0 else (cf, bb, a))
                parts["Grey"].append((cb, bk[(i + 1) % k], bk[i]) if sx > 0 else (cb, bk[i], bk[(i + 1) % k]))
            q = (a, bk[i], bk[(i + 1) % k], bb) if sx > 0 else (a, bb, bk[(i + 1) % k], bk[i])
            parts["Grey"].append(q)
    if V.get("shaman"):
        _antlers(parts, surface)
    # eye gems: small flat octahedra set into the face, sick red
    for sx in (1, -1):
        p, nrm = surface(Vector((sx * 2.0, -1.55, 1.5)), Vector((-sx, 0, -0.1)).normalized())
        if p is None:
            continue
        t = Vector((0, -1, 0.25)).normalized()
        u = nrm.cross(t).normalized()
        cen = p - nrm * 0.015
        ek = V.get("eye_scale", 1.0)
        e = [cen + nrm * 0.06 * ek, cen + t * 0.12 * ek, cen + u * 0.075 * ek, cen - t * 0.095 * ek,
             cen - u * 0.075 * ek, cen - nrm * 0.04]
        ring = [e[1], e[2], e[3], e[4]]
        for i in range(4):
            a, bb = ring[i], ring[(i + 1) % 4]
            parts["Eye"].append((e[0], a, bb) if sx < 0 else (e[0], bb, a))
            parts["Eye"].append((e[5], bb, a) if sx < 0 else (e[5], a, bb))
    # fangs: two chunky yellow incisors under the nose, tapered square prisms leaning forward
    vs = me.vertices
    tip = min(vs, key=lambda v: v.co.y).co.copy()
    under = [v.co for v in vs if tip.y + 0.06 < v.co.y < tip.y + 0.2 and abs(v.co.x) < 0.12]
    zb = min(c.z for c in under)
    for sx in (1, -1):
        s = Vector((sx * 0.055, tip.y + 0.14, zb + 0.06))
        top = [s + Vector((dx * 0.045, dy * 0.04, 0)) for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        bot = [s + Vector((dx * 0.02 + sx * 0.01, dy * 0.015 - 0.06, -0.3)) for dx, dy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        parts["Teeth"].append(tuple(bot))
        for i in range(4):
            parts["Teeth"].append((top[i], top[(i + 1) % 4], bot[(i + 1) % 4], bot[i]))
    # fur ridge: pairs of jagged blades along the spine, leaning back and out
    for i, (y, h) in enumerate(((-0.55, 0.2), (-0.2, 0.28), (0.15, 0.34), (0.5, 0.38), (0.85, 0.34), (1.2, 0.26),
                                (1.5, 0.18))):
        p, nrm = surface(Vector((0, y, 4.0)), Vector((0, 0, -1)))
        if p is None:
            continue
        for sx in (1, -1):
            x0 = sx * (0.07 + 0.03 * (i % 2))
            base = p + Vector((x0, 0, -0.06))
            L, W = 0.32, 0.09
            q = [base + Vector((-W, -L / 2, 0)), base + Vector((W, -L / 2, 0)), base + Vector((W, L / 2, 0)),
                 base + Vector((-W, L / 2, 0))]
            apex = base + Vector((sx * 0.1, L * 0.75, h * (1.0 - 0.15 * (i % 2)) + 0.06))
            for j in range(4):
                parts["Grey"].append((q[j], q[(j + 1) % 4], apex))
    if V.get("crown"):
        _crown(parts, surface)
    return parts


def _prism(parts, mat, base, tip, w, up_hint=Vector((0, 0, 1))):
    """A tapered square stalk from base (half-width w) to tip (a point), as triangles."""
    d = (tip - base).normalized()
    u = d.cross(up_hint if abs(d.dot(up_hint)) < 0.9 else Vector((1, 0, 0))).normalized() * w
    v = d.cross(u).normalized() * w
    ring = [base + u + v, base - u + v, base - u - v, base + u - v]
    for i in range(4):
        parts[mat].append((ring[i], ring[(i + 1) % 4], tip))
    parts[mat].append(tuple(reversed(ring)))


def _antlers(parts, surface):
    """Bone antlers on the skull (raw units): from each side of the crown a main prong sweeping up and out, two
    short tines off it, and a feather (a long diamond) hanging off every tine. Straw = bone, Grain = feather."""
    for sx in (1, -1):
        p, _n = surface(Vector((sx * 0.28, -0.95, 4.0)), Vector((0, 0, -1)))
        if p is None:
            continue
        base = p + Vector((0, 0, -0.04))
        pts = [base, base + Vector((sx * 0.25, 0.0, 0.55)), base + Vector((sx * 0.6, 0.05, 1.0)), base + Vector((sx * 0.8, 0.0, 1.5))]
        for i in range(3):
            _prism(parts, "Straw", pts[i], pts[i + 1], 0.07 - 0.015 * i)
        for j, (at, d) in enumerate(((pts[1], Vector((sx * 0.4, -0.3, 0.55))), (pts[2], Vector((sx * 0.3, 0.4, 0.55))))):
            tip = at + d
            _prism(parts, "Straw", at, tip, 0.05)
            _ear_of_grain(parts, "Grain", tip - Vector((0, 0, 0.05)), Vector((sx * 0.15, 0.1, -1.0)), 0.7, 0.09)


def _ear_of_grain(parts, mat, base, d, length, w):
    """A grain ear: a stretched diamond (4 sides, pointed both ends) along d from base, not a ball."""
    d = d.normalized()
    u = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized() * w
    v = d.cross(u).normalized() * w
    mid = base + d * length * 0.4
    ring = [mid + u, mid + v, mid - u, mid - v]
    for i in range(4):
        parts[mat].append((base, ring[(i + 1) % 4], ring[i]))
        parts[mat].append((base + d * length, ring[i], ring[(i + 1) % 4]))


def _crown(parts, surface):
    """A crown of straw and grain stalks on the skull (raw units): a plaited straw band round the crown, tall
    stalks fanning up and out of it, every other one topped with a pointed grain ear, a few bent-over."""
    cx, cy, rx, ry = 0.0, -0.98, 0.3, 0.36
    n = 11
    pts = []
    for i in range(n):
        a = 2 * math.pi * i / n
        x, y = cx + math.cos(a) * rx, cy + math.sin(a) * ry
        p, _nr = surface(Vector((x, y, 4.0)), Vector((0, 0, -1)))
        pts.append(Vector((x, y, (p.z if p else 1.9) - 0.04)))
    # band: a closed square tube through the ring, a hand's width tall
    h, t = 0.13, 0.05
    for i in range(n):
        a, b = pts[i], pts[(i + 1) % n]
        out_a = Vector((a.x - cx, a.y - cy, 0)).normalized() * t
        out_b = Vector((b.x - cx, b.y - cy, 0)).normalized() * t
        q = [a - out_a, b - out_b, b + out_b, a + out_a]                       # bottom: in, in, out, out
        tp = [x + Vector((0, 0, h)) for x in q]
        for j, (c0, c1) in enumerate(((0, 1), (1, 2), (2, 3), (3, 0))):
            parts["Straw"].append((q[c0], q[c1], tp[c1], tp[c0]))
    # stalks
    for i, p in enumerate(pts):
        out = Vector((p.x - cx, p.y - cy, 0)).normalized()
        k = 0.30 + 0.12 * ((i * 5) % 3)
        height = (0.78, 1.02, 0.9)[i % 3]
        top = p + out * k * 0.5 + Vector((0, 0, h + height))
        if i % 4 == 3:                                                          # bent-over stalk
            mid = p + out * 0.08 + Vector((0, 0, h + height * 0.7))
            _prism(parts, "Straw", p + Vector((0, 0, h * 0.5)), mid, 0.045)
            top = mid + out * 0.34 + Vector((0, 0, -0.12))
            _prism(parts, "Straw", mid, top, 0.04)
        else:
            _prism(parts, "Straw", p + Vector((0, 0, h * 0.5)), top, 0.05)
        if i % 2 == 0:
            d = (top - p).normalized() if i % 4 != 3 else (top - mid).normalized()
            _ear_of_grain(parts, "Grain", top - d * 0.04, d, 0.3, 0.07)
    # three short straw tufts at the front of the brow
    for dx in (-0.12, 0.0, 0.12):
        p, _nr = surface(Vector((dx, cy - 0.3, 4.0)), Vector((0, 0, -1)))
        if p:
            _prism(parts, "Straw", p + Vector((0, 0, -0.03)), p + Vector((dx * 1.6, -0.2, 0.34)), 0.025)


def _mini_rat(parts, c, yaw, pitch, size):
    """One small rat (raw units, ~1 long x size): a tapering six-sided body, a pointed head with ears and eyes,
    four stub legs and a thin pink tail. c = centre of the belly, yaw/pitch in degrees (0 = nose to -Y)."""
    R = Matrix.Rotation(math.radians(yaw), 3, "Z") @ Matrix.Rotation(math.radians(-pitch), 3, "X")

    def P(x, y, z):
        return c + R @ (Vector((x, y, z)) * size)

    rings = [(-0.42, 0.2, 0.2), (-0.12, 0.27, 0.26), (0.22, 0.29, 0.26), (0.5, 0.2, 0.2)]   # y, half width, half height
    ring_pts = []
    for y, w, h in rings:
        ring_pts.append([P(math.cos(a * math.pi / 3) * w, y, 0.2 + math.sin(a * math.pi / 3) * h) for a in range(6)])
    for r in range(len(rings) - 1):
        for a in range(6):
            b = (a + 1) % 6
            parts["KFur"].append((ring_pts[r][a], ring_pts[r + 1][a], ring_pts[r + 1][b], ring_pts[r][b]))
    parts["KFur"].append(tuple(reversed(ring_pts[-1])))        # blunt rump
    # head: a pyramid from the neck ring to a nose point
    nose = P(0, -0.72, 0.2)
    for a in range(6):
        parts["KFur"].append((ring_pts[0][(a + 1) % 6], nose, ring_pts[0][a]))
    parts["KPink"].append((P(-0.05, -0.72, 0.22), P(0.0, -0.76, 0.15), P(0.05, -0.72, 0.22)))   # nose tip
    for sx in (1, -1):
        e0, e1, e2 = P(sx * 0.1, -0.52, 0.4), P(sx * 0.24, -0.42, 0.52), P(sx * 0.14, -0.3, 0.44)
        t = (e0 + e1 + e2) / 3 + (e1 - e0).cross(e2 - e0).normalized() * 0.07 * size     # a thick little flap, not a blade
        for f in ((e0, e1, e2), (e0, e1, t), (e1, e2, t), (e2, e0, t)):
            parts["KPink"].append(f)
        tip, ba, bb, bc = P(sx * 0.2, -0.56, 0.3), P(sx * 0.15, -0.6, 0.34), P(sx * 0.15, -0.5, 0.34), P(sx * 0.15, -0.55, 0.24)
        for f in ((tip, ba, bb), (tip, bb, bc), (tip, bc, ba)):
            parts["KEye"].append(f if sx > 0 else tuple(reversed(f)))
    # tail: short and thick, curling off the rump (no legs: the rats are hunched and clinging)
    _prism(parts, "KPink", P(0, 0.5, 0.2), P(0.05, 0.85, 0.22), 0.06)


def _knots(parts, V, K, scale, origin_y):
    """The King's small rats (K = cfg rig "knots", metres) as extra parts, in raw units."""
    for k in K:
        x, y, z = k["at"]
        c = Vector((x / scale, (y + origin_y) / scale, z / scale))
        _mini_rat(parts, c, k["yaw"], k["pitch"], k["size"] * (0.3 / scale))


def add_parts(parts, materials):
    """{material name: [faces as point tuples]} -> one mesh, material slots matching `materials`."""
    me = bpy.data.meshes.new("parts")
    bm = bmesh.new()
    for nm, faces in parts.items():
        mi = materials.index(nm)
        for f in faces:
            fv = bm.faces.new([bm.verts.new(p) for p in f])
            fv.material_index = mi
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    return me


def mouth_z(J, y):
    """z of the lip line at y (straight through the pivot and the jaw tip)."""
    tip_y = J["pivot"][0] - J["length"] * math.cos(math.radians(J["pitch"]))
    t = (y - J["pivot"][0]) / (tip_y - J["pivot"][0])
    return J["mouth"][0] + (J["mouth"][1] - J["mouth"][0]) * t


def cut_mouth(ob, J, mouth_mat):
    """Slit the snout along the lip line (in front of the corner) and line both lips with a dark fan, so
    the jaw opens into a mouth instead of stretching the cheek."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    soft = {i for i, m in enumerate(ob.data.materials) if m.name.endswith(("_grey", "_pink"))}
    y0, y1 = J["pivot"][0], J["pivot"][0] - 1.0
    z0, z1 = mouth_z(J, y0), mouth_z(J, y1)
    d = Vector((0, y1 - y0, z1 - z0)).normalized()
    no = Vector((1, 0, 0)).cross(d).normalized()           # points up-ish
    co = Vector((0, y0, z0))
    cy = J["corner"]
    faces = [f for f in bm.faces if f.material_index in soft and all(v.co.y < cy + 0.02 and v.co.z > 0.15
                                                                         for v in f.verts)]
    geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
    bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-4, plane_co=co, plane_no=no)
    on = lambda v: abs((v.co - co).dot(no)) < 2e-4
    cut = [e for e in bm.edges if on(e.verts[0]) and on(e.verts[1]) and len(e.link_faces) == 2
           and max(v.co.y for v in e.verts) < cy and any(f.material_index in soft for f in e.link_faces)]
    bmesh.ops.split_edges(bm, edges=cut)
    lips = [e for e in bm.edges if e.is_boundary and on(e.verts[0]) and on(e.verts[1])
            and max(v.co.y for v in e.verts) < cy + 1e-4]
    side = {}
    for e in lips:
        f = e.link_faces[0]
        up = (f.calc_center_median() - co).dot(no) > 0
        for v in e.verts:
            side.setdefault(v, up)
    inner = {}
    for up in (True, False):
        inner[up] = bm.verts.new(Vector((0, cy + 0.01, mouth_z(J, cy + 0.01) + (0.004 if up else -0.004))))
    for e in lips:
        up = side[e.verts[0]]
        f = bm.faces.new((e.verts[0], e.verts[1], inner[up]))
        f.material_index = mouth_mat
        if (f.normal.z > 0) == up:
            f.normal_flip()
    for v, up in side.items():                               # a hair of a gap: skin() sorts lips by side
        v.co += no * (0.0015 if up else -0.0015)
    bm.to_mesh(ob.data)
    bm.free()


def build_boar(kind, cfg):
    """A1.5: the body from boar_body.py (metres already), flat placeholder materials, triangulated, UV'd."""
    import boar_body
    ob = boar_body.build(kind, cfg, skeleton_points)
    for nm in ("Grey", "Pink", "Teeth", "Eye"):
        mat = bpy.data.materials.new("%s_%s" % (kind, nm.lower()))
        mat.diffuse_color = (*cfg["colors"][nm], 1)
        mat.roughness = 0.9
        ob.data.materials.append(mat)
    me = ob.data
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def build_body(kind, cfg, args):
    S = cfg["src"]
    if cfg.get("builder") == "boar":
        return build_boar(kind, cfg)
    if cfg.get("builder") == "wolf":
        import wolf_body
        return wolf_body.build(kind, cfg, args)
    ob = import_obj(find_src(S, args))
    ob.name = kind
    parts = prep_rat(ob, cfg.get("variant"), cfg["rig"].get("knots", ()), S["scale"], S["origin_y"]) if kind.startswith("rat") else {}
    # flat placeholder materials (A1.2 paints a texture); slots: the pack's, then the extra parts'
    names = [m.name for m in ob.data.materials] + [n for n in parts if n not in [m.name for m in ob.data.materials]]
    for i, nm in enumerate(names):
        mat = bpy.data.materials.new("%s_%s" % (kind, nm.lower()))
        mat.diffuse_color = (*cfg["colors"][nm], 1)
        mat.roughness = 0.9
        if i < len(ob.data.materials):
            ob.data.materials[i] = mat
        else:
            ob.data.materials.append(mat)
    # decimate the pack body (mirror-symmetric) so body + parts land on the tri budget
    extra = add_parts(parts, names) if parts else None
    n_extra = len(extra.polygons) if extra else 0
    tris_now = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    mod = ob.modifiers.new("dec", "DECIMATE")
    mod.ratio = (S["tris"] - n_extra) / tris_now
    mod.use_symmetry = True
    mod.symmetry_axis = "X"
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    if extra:
        fob = bpy.data.objects.new("parts", extra)
        bpy.context.scene.collection.objects.link(fob)
        for m in ob.data.materials:
            extra.materials.append(m)
        for o in bpy.context.selected_objects:
            o.select_set(False)
        fob.select_set(True)
        ob.select_set(True)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.join()
    # metres, origin on the ground between the feet
    me = ob.data
    me.transform(Matrix.Scale(S["scale"], 4) @ Matrix.Translation((0, -S["origin_y"], 0)))
    zmin = min(v.co.z for v in me.vertices)
    me.transform(Matrix.Translation((0, 0, -zmin)))
    J = cfg["rig"]["jaw"]
    if "corner" in J:
        names.append("Mouth")
        mm = bpy.data.materials.new("%s_mouth" % kind)
        mm.diffuse_color = (*cfg["colors"]["Mouth"], 1)
        me.materials.append(mm)
        cut_mouth(ob, J, len(me.materials) - 1)
    bm = bmesh.new()
    bm.from_mesh(me)
    bmesh.ops.triangulate(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    for p in me.polygons:
        p.use_smooth = False
    # UVs for A1.2's painted texture
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


# ------------------------------------------------------------------ skin

def _seg_t(p, a, b):
    ab = b - a
    return max(0.0, min(1.0, (p - a).dot(ab) / ab.length_squared))


def _islands(me):
    """Connected vertex sets of a mesh."""
    par = list(range(len(me.vertices)))

    def find(i):
        while par[i] != i:
            par[i] = par[par[i]]
            i = par[i]
        return i
    for e in me.edges:
        a, b = find(e.vertices[0]), find(e.vertices[1])
        if a != b:
            par[a] = b
    out = {}
    for i in range(len(par)):
        out.setdefault(find(i), []).append(i)
    return list(out.values())


def skin(ob, arm, B, R):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    groups = {g.name: g for g in ob.vertex_groups}
    for nm in B:
        if nm not in groups and nm != "root":
            groups[nm] = ob.vertex_groups.new(name=nm)
    idx = {g.index: g.name for g in ob.vertex_groups}
    me = ob.data
    W = []
    for v in me.vertices:
        W.append({idx[g.group]: g.weight for g in v.groups if g.weight > 1e-4})
    rigid = {i for i, m in enumerate(me.materials) if m.name.endswith(("_teeth", "_eye"))}
    tail_names = [n for n in B if n.startswith("tail_")]
    tb = B[tail_names[0]][0]
    j = R["jaw"]
    jp_y, jp_z = j["pivot"]
    jtip = B["jaw"][1]
    head_y = B["head"][0].y
    teeth_v = {vi for p in me.polygons if p.material_index in rigid for vi in p.vertices}
    crown_v = {vi for p in me.polygons if me.materials[p.material_index].name.endswith(("_straw", "_grain"))
               for vi in p.vertices}
    ear_v = {}
    for side in ("L", "R"):
        if "ear." + side in B:
            a, b, _ = B["ear." + side]
            for isl in _islands(me):
                if len(isl) < 200 and all((a.lerp(b, _seg_t(me.vertices[i].co, a, b)) - me.vertices[i].co).length
                                          < 0.07 for i in isl):
                    ear_v.update({i: "ear." + side for i in isl})
    mouth_v = {vi for p in me.polygons if me.materials[p.material_index].name.endswith("_mouth") for vi in p.vertices}
    knot_v = {vi for p in me.polygons if me.materials[p.material_index].name.endswith(("_kfur", "_kpink", "_keye"))
              for vi in p.vertices}
    knot_b = [n for n in B if n.startswith("knot_")]
    for v in me.vertices:
        co = v.co
        w = W[v.index]
        # left / right: no weight from the other side's legs
        side = "L" if co.x > 0 else "R"
        other = ".R" if side == "L" else ".L"
        if abs(co.x) > 0.005:
            for k in [k for k in w if k.endswith(other)]:
                del w[k]
        # tail: along the chain, blended at the joints, fading into the hips at the base
        if co.y > tb.y - 0.03 and co.z < tb.z + 0.08:
            best, bt, bd = None, 0.0, 1e9
            for i, n in enumerate(tail_names):
                a, b, _ = B[n]
                t = _seg_t(co, a, b)
                d = (a.lerp(b, t) - co).length
                if d < bd:
                    best, bt, bd = i, t, d
            tw = {}
            n = tail_names[best]
            if bt > 0.75 and best + 1 < len(tail_names):
                k = (bt - 0.75) / 0.5
                tw = {n: 1 - k, tail_names[best + 1]: k}
            elif bt < 0.25 and best > 0:
                k = (0.25 - bt) / 0.5
                tw = {n: 1 - k, tail_names[best - 1]: k}
            else:
                tw = {n: 1.0}
            f = _smooth(co.y, tb.y - 0.03, tb.y + 0.03)
            if best == 0 and f < 1:
                w = {k: x * (1 - f) for k, x in w.items()}
                for k, x in tw.items():
                    w[k] = w.get(k, 0) + x * f
            else:
                w = tw
        if v.index in knot_v and knot_b:       # a small rat rides its own bone: the nearest knot centre
            w = {min(knot_b, key=lambda n: (B[n][0] - co).length): 1.0}
        # head: fangs ride the head; under the mouth line forward of the pivot is the jaw
        if v.index in knot_v:
            pass
        elif v.index in teeth_v or v.index in crown_v:
            w = {"head": 1.0}
        elif co.y < jp_y + 0.01 and co.z > 0.15 and co.y < head_y:
            mz = mouth_z(j, co.y)
            if co.y < j.get("corner", jp_y) - 0.005:          # slit lips: hard split
                k = 1.0 if co.z < mz else 0.0
            else:
                k = 1.0 - _smooth(co.z, mz - 0.008, mz + 0.008)
            k *= _smooth(-co.y, -(jp_y + 0.01), -(jp_y - 0.02))
            if v.index in mouth_v:                          # the mouth lining is rigid: head or jaw
                k = 1.0 if co.z < mz else 0.0
                w = {"head": 1.0}
            if k > 0:
                hs = sum(x for x in w.values()) or 1.0
                w = {kk: x / hs * (1 - k) for kk, x in w.items()}
                w["jaw"] = w.get("jaw", 0) + k
            elif co.y < jp_y - 0.02:
                w.pop("jaw", None)
        # ears: their whole island rides the ear bone; no ear weight anywhere else
        if v.index in ear_v:
            w = {ear_v[v.index]: 1.0}
        else:
            for k in [k for k in w if k.startswith("ear.")]:
                del w[k]
        # loose parts the bone heat missed: the nearest bone
        if not w:
            near = min((n for n in B if n != "root"), key=lambda n: (B[n][0].lerp(B[n][1], _seg_t(co, B[n][0], B[n][1])) - co).length)
            w = {near: 1.0}
        # max 4 influences, normalised
        top = sorted(w.items(), key=lambda kv: -kv[1])[:4]
        s = sum(x for _, x in top)
        W[v.index] = {k: x / s for k, x in top} if s > 0 else {"hips": 1.0}
    for g in ob.vertex_groups:
        g.remove(range(len(me.vertices)))
    for v in me.vertices:
        for k, x in W[v.index].items():
            groups[k].add([v.index], x, "REPLACE")


# ------------------------------------------------------------------ export + previews

def export(path, ob, arm):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    arm.select_set(True)
    ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_skins=True,
                              export_animations=True, export_animation_mode="ACTIONS",
                              export_anim_slide_to_zero=False, export_apply=False, export_yup=True)


def _bone_sticks(B):
    """Thin square sticks for the bones (x-ray preview)."""
    me = bpy.data.meshes.new("sticks")
    bm = bmesh.new()
    for nm, (h, t, _p) in B.items():
        d = t - h
        if d.length < 1e-6:
            continue
        r = 0.01
        u = d.normalized().orthogonal().normalized() * r
        w = d.normalized().cross(u).normalized() * r
        a = [bm.verts.new(h + du) for du in (u, w, -u, -w)]
        b = bm.verts.new(t)
        for i in range(4):
            bm.faces.new((a[i], a[(i + 1) % 4], b))
        bm.faces.new(a[::-1])
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("sticks", me)
    bpy.context.scene.collection.objects.link(ob)
    mat = bpy.data.materials.new("stick")
    mat.diffuse_color = (1.0, 0.45, 0.05, 1)
    me.materials.append(mat)
    return ob


def _human_post():
    """A 1.8 m slab with a knee band at 0.45-0.5 m, for scale in the side view."""
    bpy.ops.mesh.primitive_cube_add(size=1, location=(-0.35, -0.75, 0.9), scale=(0.2, 0.25, 1.8))
    post = bpy.context.active_object
    m = bpy.data.materials.new("post")
    m.diffuse_color = (0.45, 0.47, 0.5, 1)
    post.data.materials.append(m)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(-0.35, -0.75, 0.475), scale=(0.22, 0.27, 0.05))
    band = bpy.context.active_object
    m2 = bpy.data.materials.new("band")
    m2.diffuse_color = (0.7, 0.2, 0.15, 1)
    band.data.materials.append(m2)
    return [post, band]


def _pose_test(arm):
    """Bite + trot-ish pose to check the weights."""
    pb = arm.pose.bones
    rot = {"jaw": 30, "head": -14, "neck": -8, "front_upper.L": -40, "front_lower.L": 60, "front_cannon.L": -30,
           "hind_upper.R": 25, "hind_lower.R": -20, "tail_1": 25, "tail_2": 20, "tail_3": 20, "tail_4": 15}
    for n, a in rot.items():
        if n not in pb:
            continue
        pb[n].rotation_mode = "XYZ"
        pb[n].rotation_euler = (math.radians(a), 0, 0)
    for n in ("tail_2", "tail_3"):
        if n in pb:
            pb[n].rotation_euler.z = math.radians(25)


def previews(kind, ob, arm, B):
    d = os.path.join(PREVIEW, "%s_body" % kind)
    os.makedirs(d, exist_ok=True)
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    sh = scn.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_shadows = True
    if scn.world is None:
        scn.world = bpy.data.worlds.new("w")
    scn.world.color = (0.20, 0.22, 0.24)
    scn.render.resolution_x, scn.render.resolution_y = 1000, 700
    bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("ground")
    gm.diffuse_color = (0.18, 0.2, 0.15, 1)
    ground.data.materials.append(gm)
    cd = bpy.data.cameras.new("cam")
    cd.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    centre = Vector((0, 0.15, 0.22))
    shots = []

    def shoot(name, az, el, scale, at=centre):
        a, e = math.radians(az), math.radians(el)
        dirv = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = at + dirv * 6
        cam.rotation_euler = (-dirv).to_track_quat("-Z", "Y").to_euler()
        cd.ortho_scale = scale
        p = os.path.join(d, "%s_%s.png" % (kind, name))
        scn.render.filepath = p
        bpy.ops.render.render(write_still=True)
        shots.append(p)

    shoot("34", -40, 34, 2.0)
    post = _human_post()
    shoot("side", -90, 0, 2.4, Vector((0, 0.2, 0.4)))
    for o in post:
        bpy.data.objects.remove(o, do_unlink=True)
    _pose_test(arm)
    sticks = _bone_sticks(B)
    sticks.hide_render = True
    shoot("pose", -70, 12, 1.3, Vector((0, -0.2, 0.3)))
    # x-ray bones in rest pose (debug)
    for pb in arm.pose.bones:
        pb.rotation_euler = (0, 0, 0)
    sticks.hide_render = False
    sh.show_xray = True
    sh.xray_alpha = 0.2
    shoot("bones", -90, 0, 2.2)
    sh.show_xray = False
    return shots


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    kinds = [a for a in args if a in QUADRUPEDS] or list(QUADRUPEDS)
    for kind in kinds:
        cfg = QUADRUPEDS[kind]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        ob = build_body(kind, cfg, args)
        arm, B = build_armature(cfg["rig"], kind)
        skin(ob, arm, B, cfg["rig"])
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import rat_paint
        if kind in rat_paint.PALETTES:                      # A1.2: painted fur atlas replaces the flat slots
            rat_paint.paint(ob, rat_paint.PALETTES[kind])
        clips = quadruped_anims.build_clips(arm, ob, cfg["rig"], B, cfg.get("anim"), cfg.get("clips", ()))
        tris = len(ob.data.polygons)
        path = os.path.join(OUT, kind, "%s.glb" % kind)
        export(path, ob, arm)
        print("[quadruped] clips: " + ", ".join("%s %.2fs" % (a.name, a.frame_range[1] / 30.0) for a in clips))
        dims = ob.dimensions
        print("[quadruped] %s: %d tris, %d bones, %.2f x %.2f x %.2f m -> %s" % (
            kind, tris, len(arm.data.bones), dims.x, dims.y, dims.z, path))
        if "nopreview" not in args:
            quadruped_anims.clear_pose(arm)
            for p in previews(kind, ob, arm, B):
                print("[quadruped] preview", p)
        if "noanimsheet" not in args:
            for p in quadruped_anims.contact_sheet(kind, ob, arm, clips, os.path.join(PREVIEW, "%s_anims" % kind)):
                print("[quadruped] anim preview", p)


if __name__ == "__main__":
    main()
