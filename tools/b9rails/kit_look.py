# kit_look.py PROPS_DIR OUT.png VIEW — (b9rails-1123) the M16A4 with attachments placed at their rail seats (firearm.gd rail_xf numbers)
# (m16model-1124) the D_U model's measured rails: d per face + detents ON its slots (slot0 + k·pitch: firearm.gd LAYOUT m16a4)
import bpy, sys, math
from mathutils import Matrix, Vector
a = sys.argv[sys.argv.index("--") + 1:]; P, out, view = a[0], a[1], a[2]
G2B = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
bpy.ops.wm.read_factory_settings(use_empty=True)
def place(glb, xf):
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=glb)
    for o in set(bpy.context.scene.objects) - before:
        if o.parent is None: o.matrix_world = G2B @ xf @ G2B.inverted() @ o.matrix_world
D = {"top": 0.0323, "left": 0.0296, "right": 0.0296, "under": 0.0284}
def slot(k, s0=-0.4204, p=0.011345): return s0 + k * p
def rail(slot, z, bore_y=0.045, d=None):
    d = D[slot] if d is None else d
    ang = {"top": 0.0, "left": math.pi / 2, "under": math.pi, "right": -math.pi / 2}[slot]
    R = Matrix.Rotation(ang, 4, "Z")
    o = Vector((0, bore_y, 0)) + (R.to_3x3() @ Vector((0, d, 0)))
    return Matrix.Translation(o + Vector((0, 0, z))) @ R
place(P + "/m16a4/m16a4.glb", Matrix.Identity(4))
place(P + "/m16a4/m16a4_mag.glb", Matrix.Translation(Vector((0, -0.0523, -0.0701))))
if view != "bare":
    place(P + "/att_scope/att_scope.glb", Matrix.Translation(Vector((0, 0.0773, slot(6, -0.1049, 0.01007)))))
    rs = bpy.context.scene.objects.get("RearSight")         # the scope's eyepiece is over it ⇒ the game folds the leaf flat (firearm.fold_needed)
    if rs: rs.rotation_mode = "XYZ"; rs.rotation_euler.x += math.radians(90.0)
    place(P + "/att_laser/att_laser.glb", rail("left", slot(10)))
    place(P + "/att_flashlight/att_flashlight.glb", rail("right", slot(10)))
    place(P + "/att_ubgl/att_ubgl.glb", rail("under", slot(17)))
objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for o in objs:
    for c in o.bound_box:
        w = o.matrix_world @ Vector(c); lo = Vector(map(min, lo, w)); hi = Vector(map(max, hi, w))
ctr = (lo + hi) / 2; size = max(hi - lo)
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); bpy.context.scene.collection.objects.link(cam)
cam.data.type = "ORTHO"; cam.data.ortho_scale = size * 1.05
d = {"bare": Vector((1, 0, 0.02)), "rq34": Vector((0.8, -0.6, 0.45)), "right": Vector((1, 0, 0.05)), "left": Vector((-1, 0, 0.05)), "q34": Vector((-0.8, -0.6, 0.45)), "front": Vector((0.25, 1, 0.25))}[view].normalized()
cam.location = ctr + d * size * 2; cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
s = bpy.context.scene; s.camera = cam; s.render.engine = "BLENDER_WORKBENCH"; s.render.resolution_x = 1400; s.render.resolution_y = 700
s.display.shading.light = "STUDIO"; s.display.shading.color_type = "MATERIAL"; s.display.shading.show_cavity = True
s.world = bpy.data.worlds.new("w"); s.world.color = (0.75, 0.75, 0.78)
s.render.filepath = out; bpy.ops.render.render(write_still=True)
