"""Look check: kinds side by side at the scale the game gives them (workbench render).
blender -b -P art/models/compare_quadrupeds.py -- rat:1 rat_queen:2   ->  art/out/compare_<kinds>.png
Each arg is kind:scale (the game's Models scale relative to the first)."""
import math
import os
import sys

import bpy
from mathutils import Vector

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
args = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
x = 0.0
for a in args:
    kind, k = a.split(":")
    k = float(k)
    bpy.ops.import_scene.gltf(filepath=os.path.join(ROOT, "assets/models/quaternius/monsters", kind, kind + ".glb"))
    top = [o for o in bpy.context.selected_objects if o.parent is None][0]
    top.scale = (k, k, k)
    bpy.context.view_layer.update()
    half = max(o.dimensions.y for o in bpy.context.selected_objects if o.type == "MESH") * 0.45 * k
    half = max(0.45 * k, half, 0.4)
    x += half + 0.3
    top.location = (x, 0, 0)
    x += half
scn = bpy.context.scene
scn.render.engine = "BLENDER_WORKBENCH"
sh = scn.display.shading
sh.light, sh.color_type, sh.show_shadows = "STUDIO", "TEXTURE", True
scn.world = bpy.data.worlds.new("w")
scn.world.color = (0.2, 0.22, 0.24)
scn.render.resolution_x, scn.render.resolution_y = 1400, 800
bpy.ops.mesh.primitive_plane_add(size=12, location=(x / 2, 0, 0))
cd = bpy.data.cameras.new("c")
cd.type, cd.ortho_scale = "ORTHO", x * 0.8 + 1.0
cam = bpy.data.objects.new("c", cd)
scn.collection.objects.link(cam)
scn.camera = cam
d = Vector((-0.55, -0.8, 0.45)).normalized()
at = Vector((x / 2, 0, 0.5))
cam.location = at + d * 8
cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
out = os.path.join(ROOT, "art", "out", "compare_%s.png" % "_".join(a.split(":")[0] for a in args))
scn.render.filepath = out
bpy.ops.render.render(write_still=True)
print("[compare]", out)
