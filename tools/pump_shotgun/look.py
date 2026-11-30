# a quick look at the cut (workbench, side view): the pump pulled back by argv[2] m, tinted; out = argv[1] (PNG)
import bpy, sys, math
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT, BACK = argv[0], argv[1], float(argv[2])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
for o in bpy.data.objects:
    if o.name.startswith("COL_"): o.hide_render = True
    if o.name == "Pump": o.location.y -= BACK            # Godot +Z (back toward the butt) = blender -Y
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "TEXTURE"
sc.render.resolution_x = 900; sc.render.resolution_y = 300
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
cam.data.type = "ORTHO"; cam.data.ortho_scale = 1.05
cam.location = (1.0, 0.37, 0.0); cam.rotation_euler = (math.radians(90), 0, math.radians(90))
sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.8, 0.8, 0.8)
sc.render.filepath = OUT; bpy.ops.render.render(write_still=True)
