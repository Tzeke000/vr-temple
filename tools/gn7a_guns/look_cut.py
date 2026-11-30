# look_cut.py GLB OUT.png [MAG.glb mx,my,mz] — side (+X) + top ortho stills of a cut gun in ITS frame (origin = grip), for checking
# LAYOUT points (spec.py draws them on). Writes OUT_side.png / OUT_top.png + OUT.json {span, c}.
import bpy, sys, math, mathutils, json
argv = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=argv[0])
if len(argv) > 3:
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=argv[2])
    g = [float(v) for v in argv[3].split(",")]
    for o in set(bpy.data.objects) - before:
        if o.parent is None: o.location = mathutils.Vector((g[0], -g[2], g[1]))
bpy.context.view_layer.update()
P = [o.matrix_world @ v.co for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
G = [(p.x, p.z, -p.y) for p in P]
mn = [min(p[i] for p in G) for i in range(3)]; mx = [max(p[i] for p in G) for i in range(3)]
c = [(mn[i] + mx[i]) / 2 for i in range(3)]; span = max(max(mx[i] - mn[i] for i in range(3)), (mx[1] - mn[1]) * 1.8) * 1.12   # (tall guns: fit the 900×500 frame)
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"
sc.render.resolution_x = 900; sc.render.resolution_y = 500
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = span
Bc = mathutils.Vector((c[0], -c[2], c[1]))
for nm, loc, rot in (("side", (5, 0, 0), (math.pi / 2, 0, math.pi / 2)), ("top", (0, 0, 5), (0, 0, math.pi / 2))):
    cam.location = mathutils.Vector(loc) + Bc; cam.rotation_euler = rot
    sc.render.filepath = argv[1] + "_" + nm + ".png"; bpy.ops.render.render(write_still=True)
json.dump({"span": span, "c": c, "mn": mn, "mx": mx}, open(argv[1] + ".json", "w"))
