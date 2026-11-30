# scope_eevee.py GLB OUT.png [view] — (b9rails2) a lit material still of one attachment (the coated glass glint shows), EEVEE
import bpy, sys, math
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; glb, out = a[0], a[1]; view = a[2] if len(a) > 2 else "q34"
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=glb)
objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for o in objs:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
ctr = (lo + hi) / 2; size = max(hi - lo)
s = bpy.context.scene
for eng in ("BLENDER_EEVEE_NEXT", "BLENDER_EEVEE"):
    try: s.render.engine = eng; break
    except Exception: pass
s.render.resolution_x = 1400; s.render.resolution_y = 800
w = bpy.data.worlds.new("w"); s.world = w; w.use_nodes = True
bg = w.node_tree.nodes["Background"]; bg.inputs[0].default_value = (0.55, 0.6, 0.68, 1); bg.inputs[1].default_value = 0.35
for (loc, en, sz) in [((0.25, -0.35, 0.3), 4.0, 0.3), ((-0.3, 0.2, 0.25), 2.0, 0.4), ((0.05, 0.45, 0.05), 3.0, 0.2)]:
    L = bpy.data.objects.new("L", bpy.data.lights.new("L", "AREA")); L.data.energy = en; L.data.size = sz
    L.location = ctr + Vector(loc); L.rotation_euler = (ctr - L.location).to_track_quat("-Z", "Y").to_euler(); s.collection.objects.link(L)
d = {"q34": Vector((0.7, -0.6, 0.35)), "eye": Vector((0.25, -1.0, 0.15)), "front": Vector((0.3, 1.0, 0.2))}[view].normalized()
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); s.collection.objects.link(cam)
cam.data.lens = 85; cam.location = ctr + d * size * 3.2; cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
s.camera = cam; s.render.filepath = out; bpy.ops.render.render(write_still=True)
