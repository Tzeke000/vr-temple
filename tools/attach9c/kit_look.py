# (attach9c-1124) a copy of tools/b9rails2/kit_look.py that also shoots every setup's far side (q34b)
# kit_look.py SETUPS.json OUTDIR — (b9rails2-1124) Blender workbench stills of guns with attachments at the transforms the GAME's fit rule chose
# (tools/b9rails2/kit_setups.gd). Godot gun frame -> Blender via the glTF axis swap.
import bpy, sys, json, math
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index("--") + 1:]; S = json.load(open(a[0])); OUT = a[1]
C = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
def imp(path, xf=None):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    new = [o for o in bpy.context.scene.objects if o not in before]
    if xf is not None:
        e = bpy.data.objects.new("seat", None); bpy.context.scene.collection.objects.link(e)
        T = Matrix(((xf[0], xf[3], xf[6], xf[9]), (xf[1], xf[4], xf[7], xf[10]), (xf[2], xf[5], xf[8], xf[11]), (0, 0, 0, 1)))
        e.matrix_world = C @ T @ C.inverted()
        for o in new:
            if o.parent is None: o.parent = e
    return new
def shoot(objs, name, view, zoom=1.0, focus=None):
    lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
    for o in objs:
        if o.type != "MESH": continue
        for c in o.bound_box:
            w = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
    ctr = (lo + hi) / 2 if focus is None else Vector(focus); size = max(hi - lo) / zoom
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); bpy.context.scene.collection.objects.link(cam)
    cam.data.type = "ORTHO"; cam.data.ortho_scale = size * 1.08
    d = {"side": Vector((1, 0, 0)), "left": Vector((-1, 0, 0)), "q34": Vector((0.75, -0.55, 0.4)), "q34b": Vector((-0.7, 0.6, 0.35)), "under": Vector((0.3, 0.1, -1))}[view].normalized()
    cam.location = ctr + d * size * 2; cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
    s = bpy.context.scene; s.camera = cam; s.render.engine = "BLENDER_WORKBENCH"; s.render.resolution_x = 1400; s.render.resolution_y = 700
    s.display.shading.light = "STUDIO"; s.display.shading.color_type = "TEXTURE"   # (attach9b) TEXTURE: the downloaded models carry image textures (plain materials still show their colour); s.display.shading.show_cavity = True; s.display.shading.show_shadows = False
    s.world = bpy.data.worlds.new("w"); s.world.color = (0.72, 0.73, 0.76)
    s.render.filepath = OUT + "/" + name + ".png"; bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)
for st in S:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    objs = imp(st["gun"])
    if st["fold"] and st["fold_node"]:
        for o in objs:
            if o.name.startswith(st["fold_node"]): o.rotation_mode = "XYZ"; o.rotation_euler.x += math.radians(st["fold_deg"])
    for at in st["atts"]: objs += imp(at["glb"], at["xf"])
    shoot(objs, st["name"] + "_side", "side"); shoot(objs, st["name"] + "_q34", "q34")
    shoot(objs, st["name"] + "_q34b", "q34b")   # (attach9c) the far side too (left-rail attachments)
    if st["atts"]:                                 # (attach9c) + zoomed on the attachments (their mean seat, Godot gun frame → Blender)
        m = [sum(a["xf"][9 + i] for a in st["atts"]) / len(st["atts"]) for i in range(3)]
        f = (m[0], -m[2], m[1])
        shoot(objs, st["name"] + "_zq34", "q34", 2.4, f); shoot(objs, st["name"] + "_zq34b", "q34b", 2.4, f)
