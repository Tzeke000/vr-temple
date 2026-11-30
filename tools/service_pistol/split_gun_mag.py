# guns6b-1114: split the prepped service pistol into the GUN glb (Frame/Slide/Hammer/Trigger/Round + COL_ boxes) and the MAG glb
# (Mag/MagEmpty upright, origin = the mag's centre, + a COL_ box). Godot frame: muzzle -Z, up +Y. blender = (X, -Z, Y).
import bpy, bmesh, mathutils, math, sys
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, GUN, MAG = argv[:3]
def G2B(v): return mathutils.Vector((v[0], -v[2], v[1]))
def load():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=SRC)
    return {o.name: o for o in bpy.data.objects}
def col_box(name, c, s, rx_deg=0.0):
    me = bpy.data.meshes.new(name); bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    o.scale = (s[0], s[2], s[1]); o.rotation_euler = (math.radians(rx_deg), 0, 0); o.location = G2B(c)
    return o
# --- measure the mag's rake (godot frame): top vs bottom vertex centres
o = load()
mg = o["Mag"]; vs = [mg.matrix_world @ v.co for v in mg.data.vertices]; vs = [(v.x, v.z, -v.y) for v in vs]
ys = sorted(v[1] for v in vs); lo, hi = ys[0], ys[-1]
bot = [v for v in vs if v[1] < lo + 0.15 * (hi - lo)]; top = [v for v in vs if v[1] > hi - 0.15 * (hi - lo)]
cb = [sum(v[i] for v in bot) / len(bot) for i in range(3)]; ct = [sum(v[i] for v in top) / len(top) for i in range(3)]
rake = math.degrees(math.atan2(-(ct[2] - cb[2]), ct[1] - cb[1]))
cen = [(a + b) / 2 for a, b in zip(cb, ct)]; L = math.dist(cb, ct)
print("MAGRAKE", round(rake, 2), "centre", [round(x, 4) for x in cen], "len", round(L, 4), "top", [round(x, 4) for x in ct], "bot", [round(x, 4) for x in cb])
# --- GUN
for n in ("Mag", "MagEmpty"): bpy.data.objects.remove(o[n], do_unlink=True)
col_box("COL_slide", (0, 0.0675, -0.033), (0.031, 0.033, 0.142))
col_box("COL_barrel", (0, 0.0665, -0.138), (0.017, 0.018, 0.068))
col_box("COL_dust", (0, 0.041, -0.040), (0.031, 0.022, 0.12))
col_box("COL_guard", (0, 0.022, -0.045), (0.012, 0.022, 0.05))
col_box("COL_grip", (0, -0.002, 0.012), (0.032, 0.10, 0.05), -rake)
bpy.ops.export_scene.gltf(filepath=GUN, export_format="GLB", export_apply=True, export_image_format="NONE")   # textures ship once, beside (service_pistol_*.jpg); the material is built in code (firearm.gd)
# --- MAG: upright, centred
o = load()
for n in list(o):
    if n not in ("Mag", "MagEmpty"): bpy.data.objects.remove(o[n], do_unlink=True)
M = mathutils.Matrix.Rotation(math.radians(float(argv[3])*rake), 4, 'X') @ mathutils.Matrix.Translation(-G2B(cen))
for n in ("Mag", "MagEmpty"):
    ob = bpy.data.objects[n]; ob.matrix_world = M @ ob.matrix_world
bpy.context.view_layer.update()
for n in ("Mag", "MagEmpty"):
    ob = bpy.data.objects[n]; bb = [ob.matrix_world @ v.co for v in ob.data.vertices]; bb = [(v.x, v.z, -v.y) for v in bb]
    print("MAGBB", n, [round(min(v[i] for v in bb), 4) for i in range(3)], [round(max(v[i] for v in bb), 4) for i in range(3)])
col_box("COL_mag", (0, 0.002, -0.006), (0.0175, L + 0.01, 0.036))
bpy.ops.export_scene.gltf(filepath=MAG, export_format="GLB", export_apply=True, export_image_format="NONE")   # textures ship once, beside (service_pistol_*.jpg); the material is built in code (firearm.gd)
# Textures (done beside this, PIL): diffuse kept 2K (q88), ARM + normal (GL) → 1K — props/service_pistol/service_pistol_{diff,arm,nor_gl}.jpg
