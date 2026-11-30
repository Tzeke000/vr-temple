# mount_look.py GUN.glb SIGHT.glb RAIL_Y Z OUT.png — (s7b-1116) a still of a sight clamped on a gun's rail at origin z (gun frame),
# 3/4 view from the shooter's right-rear, framed on the sight. Headless Blender, workbench (textures on).
import bpy, sys, math, mathutils
a = sys.argv[sys.argv.index("--") + 1:]; GUN, SIGHT, RY, Z, OUT = a[0], a[1], float(a[2]), float(a[3]), a[4]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=GUN); gun_objs = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=SIGHT)
for o in bpy.data.objects:
    if o not in gun_objs and o.parent is None: o.location = (0, -Z, RY)      # Godot (0, RY, Z) → blender (0, −Z, RY)
bpy.context.view_layer.update()
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"; sc.display.shading.light = "STUDIO"
sc.render.resolution_x = 450; sc.render.resolution_y = 300
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.5, 0.55, 0.6)
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); sc.collection.objects.link(cam); sc.camera = cam
tgt = mathutils.Vector((0, -Z, RY + 0.03))
cam.location = tgt + mathutils.Vector((0.32, 0.30, 0.16)); cam.data.lens = 50
cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.render.filepath = OUT; bpy.ops.render.render(write_still=True)
