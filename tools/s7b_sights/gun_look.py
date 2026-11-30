# gun_look.py GLB OUTPNG — (s7b-1116) a side view (from +X, Godot frame, ortho) of a gun model + its bounds, to MEASURE its top rail.
# Prints VIEW cz cy ext (Godot centre z/y + the ortho extent) so a pixel maps back to metres.
import bpy, sys, mathutils
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=a[0]); bpy.context.view_layer.update()
P = [o.matrix_world @ v.co for o in bpy.data.objects if o.type == "MESH" for v in o.data.vertices]
G = [(p.x, p.z, -p.y) for p in P]
mn = [min(g[i] for g in G) for i in range(3)]; mx = [max(g[i] for g in G) for i in range(3)]
cz, cy = (mn[2] + mx[2]) / 2, (mn[1] + mx[1]) / 2; ext = max(mx[2] - mn[2], mx[1] - mn[1]) * 1.1
print("VIEW %.4f %.4f %.4f" % (cz, cy, ext), "BOUNDS", [round(x, 3) for x in mn], [round(x, 3) for x in mx])
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"
sc.render.resolution_x = sc.render.resolution_y = 900
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = ext; cam.data.clip_end = 20
# Godot +X side → blender +X; look −X; up blender Z; image right = Godot −Z = blender +Y
cam.location = (5, -cz, cy) if False else (5, -(cz), cy)
cam.rotation_euler = mathutils.Matrix(((0, 1, 0), (0, 0, 1), (1, 0, 0))).transposed().to_euler()
sc.render.filepath = a[1]; bpy.ops.render.render(write_still=True)
