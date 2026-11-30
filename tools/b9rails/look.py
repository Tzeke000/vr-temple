# look.py GLB OUT.png [side|q34|front] — a quick workbench still of one built model (b9rails-1123)
import bpy, sys, math
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; glb, out, view = a[0], a[1], (a[2] if len(a) > 2 else "side")
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for o in objs:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
ctr = (lo + hi) / 2; size = max(hi - lo)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); bpy.context.scene.collection.objects.link(cam)
cam.data.type = "ORTHO"; cam.data.ortho_scale = size * 1.1
d = {"side": Vector((1, 0, 0)), "left": Vector((-1, 0, 0)), "q34": Vector((0.8, -0.6, 0.45)), "front": Vector((0, -1, 0.05)), "top": Vector((0, 0, 1)), "under": Vector((0, 0.05, -1))}[view].normalized()
cam.location = ctr + d * size * 2
cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
bpy.context.scene.camera = cam
s = bpy.context.scene; s.render.engine = "BLENDER_WORKBENCH"; s.render.resolution_x = 1400; s.render.resolution_y = 700
s.display.shading.light = "STUDIO"; s.display.shading.color_type = "MATERIAL"; s.display.shading.show_cavity = True
s.world = bpy.data.worlds.new("w"); s.world.color = (0.75, 0.75, 0.78)
s.render.filepath = out; bpy.ops.render.render(write_still=True)
