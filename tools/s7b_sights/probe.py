# probe.py SRC.glb OUTDIR — (s7b-1116) dims, objects, materials, images of a downloaded sight model; saves each image (≤512 px) to look at
import bpy, sys, os, mathutils
a = sys.argv[sys.argv.index("--") + 1:]; SRC, OUT = a[0], a[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC); bpy.context.view_layer.update()
lo = mathutils.Vector((1e9,)*3); hi = -lo
for o in bpy.data.objects:
    if o.type != "MESH": continue
    for v in o.data.vertices:
        w = o.matrix_world @ v.co; lo = mathutils.Vector(map(min, lo, w)); hi = mathutils.Vector(map(max, hi, w))
    print("OBJ", o.name, len(o.data.polygons), [m.name for m in o.data.materials])
print("BOUNDS(blender xyz)", tuple(round(x, 4) for x in lo), tuple(round(x, 4) for x in hi), "size", tuple(round(x, 4) for x in hi - lo))
os.makedirs(OUT, exist_ok=True)
for im in bpy.data.images:
    if im.size[0] == 0: continue
    print("IMG", im.name, tuple(im.size))
    c = im.copy(); s = 512 / max(c.size)
    if s < 1: c.scale(int(c.size[0] * s), int(c.size[1] * s))
    c.filepath_raw = os.path.join(OUT, im.name.replace("/", "_") + ".png"); c.file_format = "PNG"; c.save()
