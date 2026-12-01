"""Birds (A2 crow first): a parametric bird skeleton + a code-built body (crow_body.py), painted, animated, exported.

Run:  blender -b --python-exit-code 1 -P art/models/bird.py -- crow [nopreview] [noanimsheet]
Writes assets/models/quaternius/monsters/<kind>/<kind>.glb (same place as the boar; git-ignored) and previews
art/out/<kind>_body/<kind>_{34,side,top,scale,bones}.png + the clip sheets art/out/<kind>_anims/<kind>_anims_*.png.
Clips idle / fly / glide / peck / die come from bird_anims.py (see there); the painter is bird_paint.py.

Frame: metres, Z up, the bird faces -Y (Godot +Z after export), origin on the ground between the feet, its left
side is +X (".L"). Rest pose = standing on the ground with both wings spread flat (T-pose): the wing pieces are made
and weighted spread out; every clip folds or flaps them from there.

Skeleton (BIRDS[kind]["rig"]), all points (y, z) on the centre line or (x, y, z) on the left (mirrored):
  hips / chest / neck / head    the body chain (hips runs from the tail root to the breast; local X = world X, so
                                + rotation about X dips a forward-pointing tip, as on the quadrupeds)
  jaw                           lower beak, child of head (opens by + X rotation... down)
  tail_1 (coverts), tail_2 (middle feathers), tail_fan.L/R (outer feathers; yaw them out to open the fan)
  thigh / shin / tarsus / toe   .L/.R legs, parented to ROOT (not hips): the body can bob, bow and lunge over planted
                                feet without IK; in flight the clips tuck them back
  wing_upper / fore / hand / tip .L/.R arm chain (4 segments; local Y along the bone, local Z = up in rest)
  sec_in / sec_out / pri_in / pri_out .L/.R feather groups (children of upper / fore / hand / tip): the
                                secondaries and primaries ride these, so a folded wing stacks its feathers back along
                                the flank and over the tail, and the fingered primaries fan open / closed
Bones: root, hips, chest, neck, head, jaw, tail_1, tail_2, tail_fan.L/R, legs x 4 x 2, wing x 8 x 2 = 34.
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bird_anims  # noqa: E402
import crow_body  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "models", "quaternius", "monsters")
PREVIEW = os.path.join(ROOT, "art", "out")

BIRDS = {
    # Crow (A2, model M2): ~0.52 m beak to tail, ~1.0 m wingspan, ~0.26 m tall standing (a bit big for a crow,
    # so it reads next to the 1.8 m hero). Black-grey with an oily blue-violet sheen, pale sick eye.
    "crow": {
        "builder": "crow",
        "slots": ("feather", "quill", "beak", "leg", "eye"),
        "colors": {"feather": (0.03, 0.03, 0.035), "quill": (0.02, 0.02, 0.025), "beak": (0.04, 0.04, 0.04),
                   "leg": (0.05, 0.05, 0.05), "eye": (0.7, 0.68, 0.5)},
        "rig": {
            "hips": ((0.06, 0.150), (-0.02, 0.170)),
            "chest": (-0.075, 0.195),
            "neck": (-0.105, 0.235),
            "head": (-0.150, 0.240),
            "jaw": {"pivot": (-0.138, 0.229), "tip": (-0.212, 0.219)},
            "tail": {"root": (0.06, 0.150), "mid": (0.125, 0.140), "tip": (0.285, 0.118), "n": 3, "spread": 8.0,
                     "length": 0.175},
            "leg": {"hip": (0.030, 0.035, 0.140), "knee": (0.034, 0.010, 0.100), "ankle": (0.034, 0.030, 0.058),
                    "foot": (0.034, 0.012, 0.010), "toe": (0.034, -0.040, 0.004)},
            "wing": {"shoulder": (0.040, -0.035, 0.205), "elbow": (0.140, -0.030, 0.212),
                     "wrist": (0.270, -0.022, 0.212), "hand": (0.350, -0.012, 0.208), "tip": (0.390, 0.0, 0.204)},
            # feather rows per group: (x on the arm, angle deg from +X toward +Y, length, width, kind)
            "feathers": {
                "sec_in": [(0.068, 96, 0.128, 0.046, "sec"), (0.098, 94, 0.134, 0.046, "sec"),
                           (0.128, 92, 0.14, 0.046, "sec"),
                           (0.066, 96, 0.075, 0.052, "covert"), (0.10, 93, 0.075, 0.052, "covert"),
                           (0.132, 91, 0.07, 0.05, "covert")],
                "sec_out": [(0.162, 90, 0.145, 0.046, "sec"), (0.192, 88, 0.146, 0.046, "sec"),
                            (0.222, 86, 0.146, 0.046, "sec"), (0.252, 84, 0.145, 0.046, "sec"),
                            (0.17, 89, 0.072, 0.05, "covert"), (0.21, 86, 0.07, 0.05, "covert"),
                            (0.25, 83, 0.066, 0.048, "covert")],
                "pri_in": [(0.278, 81, 0.150, 0.034, "pri"), (0.300, 68, 0.165, 0.033, "pri"),
                           (0.322, 55, 0.178, 0.032, "pri"),
                           (0.29, 74, 0.068, 0.046, "covert"), (0.32, 60, 0.062, 0.042, "covert")],
                "pri_out": [(0.344, 42, 0.184, 0.031, "pri"), (0.364, 28, 0.172, 0.030, "pri"),
                            (0.380, 14, 0.150, 0.028, "pri"),
                            (0.362, 36, 0.056, 0.036, "covert")],
            },
        },
        "anim": {},
    },
}


# ------------------------------------------------------------------ skeleton

def _v(p, z=None):
    return Vector((0.0, p[0], p[1])) if len(p) == 2 else Vector(p)


def skeleton_points(R):
    """{bone: (head, tail, parent, roll)} in metres; roll "x" = local X is world X, "up" = local Z is world up."""
    B = {"root": (Vector((0, 0, 0)), Vector((0, 0, 0.05)), None, "x")}
    h0, h1 = _v(R["hips"][0]), _v(R["hips"][1])
    B["hips"] = (h0, h1, "root", "x")
    B["chest"] = (h1, _v(R["chest"]), "hips", "x")
    B["neck"] = (_v(R["chest"]), _v(R["neck"]), "chest", "x")
    B["head"] = (_v(R["neck"]), _v(R["head"]), "neck", "x")
    B["jaw"] = (_v(R["jaw"]["pivot"]), _v(R["jaw"]["tip"]), "head", "x")
    T = R["tail"]
    mid = _v(T["mid"])
    B["tail_1"] = (_v(T["root"]), mid, "hips", "x")
    B["tail_2"] = (mid, _v(T["tip"]), "tail_1", "x")
    a = math.radians(T["n"] * T["spread"])
    for side, sx in (("L", 1), ("R", -1)):
        d = Vector((sx * math.sin(a), math.cos(a), -0.14)).normalized()
        B["tail_fan." + side] = (mid, mid + d * T["length"] * 0.85, "tail_1", "x")
        mir = lambda p: Vector((p[0] * sx, p[1], p[2]))   # noqa: E731
        L = R["leg"]
        parent = "root"
        for nm, a_, b_ in (("thigh", "hip", "knee"), ("shin", "knee", "ankle"), ("tarsus", "ankle", "foot"),
                           ("toe", "foot", "toe")):
            B["%s.%s" % (nm, side)] = (mir(L[a_]), mir(L[b_]), parent, "x")
            parent = "%s.%s" % (nm, side)
        W = R["wing"]
        parent = "chest"
        for nm, a_, b_ in (("wing_upper", "shoulder", "elbow"), ("wing_fore", "elbow", "wrist"),
                           ("wing_hand", "wrist", "hand"), ("wing_tip", "hand", "tip")):
            B["%s.%s" % (nm, side)] = (mir(W[a_]), mir(W[b_]), parent, "up")
            parent = "%s.%s" % (nm, side)
        owner = {"sec_in": "wing_upper", "sec_out": "wing_fore", "pri_in": "wing_hand", "pri_out": "wing_tip"}
        for g, (h, t) in crow_body.group_bones(R).items():
            B["%s.%s" % (g, side)] = (mir(h), mir(t), "%s.%s" % (owner[g], side), "up")
    return B


def build_armature(B, name):
    arm_data = bpy.data.armatures.new(name + "_rig")
    arm = bpy.data.objects.new(name + "_rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    for nm, (h, t, _p, roll) in B.items():
        eb = arm_data.edit_bones.new(nm)
        eb.head, eb.tail = h, t
        d = (t - h).normalized()
        eb.align_roll(Vector((1, 0, 0)).cross(d) if roll == "x" else Vector((0, 0, 1)))
    for nm, (h, _t, p, _r) in B.items():
        if p:
            eb = arm_data.edit_bones[nm]
            eb.parent = arm_data.edit_bones[p]
            eb.use_connect = (eb.parent.tail - h).length < 1e-5
    arm_data.edit_bones["root"].use_deform = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


# ------------------------------------------------------------------ body

def build_body(kind, cfg, B):
    groups = [n for n in B if n != "root"]
    ob = crow_body.build(kind, cfg, B, groups)
    for nm in cfg["slots"]:
        mat = bpy.data.materials.new("%s_%s" % (kind, nm))
        mat.diffuse_color = (*cfg["colors"][nm], 1)
        mat.roughness = 0.9
        ob.data.materials.append(mat)
    for p in ob.data.polygons:
        p.use_smooth = False
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")
    return ob


def bind(ob, arm):
    ob.parent = arm
    mod = ob.modifiers.new("Armature", "ARMATURE")
    mod.object = arm


# ------------------------------------------------------------------ previews

def _bone_sticks(arm):
    me = bpy.data.meshes.new("sticks")
    bm = bmesh.new()
    for b in arm.data.bones:
        h, t = b.head_local, b.tail_local
        d = t - h
        if d.length < 1e-6:
            continue
        r = 0.004
        u = d.normalized().orthogonal().normalized() * r
        w = d.normalized().cross(u).normalized() * r
        a = [bm.verts.new(h + du) for du in (u, w, -u, -w)]
        tv = bm.verts.new(t)
        for i in range(4):
            bm.faces.new((a[i], a[(i + 1) % 4], tv))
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
    """A 1.8 m slab with a knee band, for scale."""
    out = []
    for loc, sc, col in (((-0.6, -0.2, 0.9), (0.25, 0.2, 1.8), (0.45, 0.47, 0.5, 1)),
                         ((-0.6, -0.2, 0.475), (0.27, 0.22, 0.05), (0.7, 0.2, 0.15, 1))):
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc, scale=sc)
        o = bpy.context.active_object
        m = bpy.data.materials.new("post")
        m.diffuse_color = col
        o.data.materials.append(m)
        out.append(o)
    return out


def previews(kind, ob, arm):
    d = os.path.join(PREVIEW, "%s_body" % kind)
    os.makedirs(d, exist_ok=True)
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    sh = scn.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE" if any(m and m.use_nodes for m in ob.data.materials) else "MATERIAL"
    sh.show_cavity = False
    sh.show_shadows = True
    if scn.world is None:
        scn.world = bpy.data.worlds.new("w")
    scn.world.color = (0.20, 0.22, 0.24)
    scn.render.resolution_x, scn.render.resolution_y = 1000, 700
    bpy.ops.mesh.primitive_plane_add(size=8, location=(0, 0, 0))
    ground = bpy.context.active_object
    ground.name = "Plane_ground"
    gm = bpy.data.materials.new("ground")
    gm.diffuse_color = (0.18, 0.2, 0.15, 1)
    ground.data.materials.append(gm)
    cd = bpy.data.cameras.new("cam")
    cd.type = "ORTHO"
    cam = bpy.data.objects.new("cam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    shots = []

    def shoot(name, az, el, scale, at):
        a, e = math.radians(az), math.radians(el)
        dirv = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        cam.location = at + dirv * 6
        cam.rotation_euler = (-dirv).to_track_quat("-Z", "Y").to_euler()
        cd.ortho_scale = scale
        p = os.path.join(d, "%s_%s.png" % (kind, name))
        scn.render.filepath = p
        bpy.ops.render.render(write_still=True)
        shots.append(p)

    c = Vector((0, 0.03, 0.17))
    shoot("34", -40, 30, 1.25, c)
    shoot("side", -90, 4, 0.75, c)
    shoot("top", 0, 89, 1.2, c)
    post = _human_post()
    shoot("scale", -90, 4, 2.2, Vector((0, -0.2, 0.95)))
    for o in post:
        bpy.data.objects.remove(o, do_unlink=True)
    sticks = _bone_sticks(arm)
    sh.show_xray = True
    sh.xray_alpha = 0.25
    shoot("bones", -35, 50, 1.2, c)
    sh.show_xray = False
    bpy.data.objects.remove(sticks, do_unlink=True)
    return shots


# ------------------------------------------------------------------ main

def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    kinds = [a for a in args if a in BIRDS] or list(BIRDS)
    import bird_paint
    import quadruped
    for kind in kinds:
        cfg = BIRDS[kind]
        bpy.ops.wm.read_factory_settings(use_empty=True)
        B = skeleton_points(cfg["rig"])
        arm = build_armature(B, kind)
        ob = build_body(kind, cfg, B)
        bind(ob, arm)
        if kind in bird_paint.PALETTES and "nopaint" not in args:
            img = bird_paint.paint(ob, bird_paint.PALETTES[kind],
                                   outdir=os.path.join(PREVIEW, "%s_body" % kind) if "savetex" in args else None)
            print("[bird] distinct texture colours:", bird_paint.colours(img))
        clips = bird_anims.build_clips(arm, ob, cfg["rig"], cfg.get("anim"))
        path = os.path.join(OUT, kind, "%s.glb" % kind)
        quadruped.export(path, ob, arm)
        print("[bird] clips: " + ", ".join("%s %.2fs" % (a.name, (a.frame_range[1] - a.frame_range[0]) / 30.0)
                                           for a in clips))
        dims = ob.dimensions
        print("[bird] %s: %d tris, %d bones, %.2f x %.2f x %.2f m -> %s" % (
            kind, len(ob.data.polygons), len(arm.data.bones), dims.x, dims.y, dims.z, path))
        if "nopreview" not in args:
            bird_anims.clear_pose(arm)
            for p in previews(kind, ob, arm):
                print("[bird] preview", p)
        if "noanimsheet" not in args:
            for p in bird_anims.contact_sheet(kind, ob, arm, clips, os.path.join(PREVIEW, "%s_anims" % kind)):
                print("[bird] anim preview", p)


if __name__ == "__main__":
    main()
