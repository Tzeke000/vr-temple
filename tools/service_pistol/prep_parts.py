# service pistol prep (guns6b-1114): Poly Haven "Service Pistol" (CC0) -> LUMEN's frame. Variant A (wood grips) only, cut to
# parts, decimated, re-rooted: origin = middle of the pistol grip, muzzle along Godot -Z, up +Y.
import bpy, mathutils, math, sys
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
keep = {"service_pistol_pistol_a": "Frame", "service_pistol_slide_a": "Slide", "service_pistol_hammer_a": "Hammer",
        "service_pistol_trigger_a": "Trigger", "service_pistol_magazine_loaded": "Mag", "service_pistol_magazine_empty": "MagEmpty",
        "service_pistol_bullet": "Round"}
DEC = {"Frame": 0.6, "Mag": 0.4, "MagEmpty": 0.6, "Slide": 0.8}
for o in list(bpy.data.objects):
    if o.name not in keep: bpy.data.objects.remove(o, do_unlink=True)
objs = {}
for o in list(bpy.data.objects):
    n = keep[o.name]; o.name = n; o.data.name = n; objs[n] = o
    if n in DEC:
        m = o.modifiers.new("dec", "DECIMATE"); m.ratio = DEC[n]
        bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="dec")
# the magazines into the magwell (grip-aligned; base plate flush with the frame bottom, gltf y -0.051)
MAGWELL = mathutils.Vector((float(argv[2]), 0.0, float(argv[3])))   # blender (x, -gz, gy)
objs["Mag"].location = MAGWELL; objs["MagEmpty"].location = MAGWELL
objs["Round"].location = (-0.054, 0.0, 0.022)    # the cartridge centred on the origin (its mesh sits at x 0.054, z -0.022)
bpy.context.view_layer.update()
# re-root: pivot (grip middle) to the origin, muzzle (+X) to blender +Y (= Godot -Z)
PIV = mathutils.Vector((float(argv[4]), 0.0, float(argv[5])))
R = mathutils.Matrix.Rotation(math.radians(90.0), 4, 'Z')
for o in objs.values():
    if o.parent is None: o.matrix_world = R @ mathutils.Matrix.Translation(-PIV) @ o.matrix_world
for o in objs.values():
    bb = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    print("PART", o.name, len(o.data.polygons), [round(min(v[i] for v in bb), 4) for i in range(3)], [round(max(v[i] for v in bb), 4) for i in range(3)], "origin", [round(x, 4) for x in o.matrix_world.translation])
# textures: diffuse kept 2K (engraving stays sharp), ARM + normal to 1K
for im in bpy.data.images:
    if im.size[0] >= 2048 and ("arm" in im.name or "nor" in im.name): im.scale(1024, 1024)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_image_format="JPEG", export_jpeg_quality=88)
