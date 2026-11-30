# pump shotgun prep (shotgun6b-1114, DK-49): the armory's "Classic Shotgun - Remington M31" by minghau (Sketchfab, CC BY 4.0 —
# already credited in CREDITS.txt) cut into a FRAME + a moving PUMP (the fore-end), with hand-placed COL_* boxes.
# The frame stays the armory's (Godot): muzzle along -Z, up +Y, the stock's butt at +Z — so the rack's hook data (armory.gd EXT) holds.
#   blender -b --factory-startup --python-exit-code 1 -P split_pump.py -- SRC.glb OUT.glb
import bpy, bmesh, sys, mathutils
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
src = [o for o in bpy.data.objects if o.type == "MESH"][0]
bpy.context.view_layer.update()
mw = src.matrix_world.copy()
# Godot (gx, gy, gz) = blender (x, z, -y)
def G(v): w = mw @ v; return (w.x, w.z, -w.y)
# the fore-end: every loose part whose Godot z-range lies inside the pump's span (measured: -0.672 .. -0.478)
Z0, Z1 = -0.675, -0.475
bm = bmesh.new(); bm.from_mesh(src.data); bm.verts.ensure_lookup_table()
seen = set(); pump_faces = []
for f in bm.faces:
    if f.index in seen: continue
    comp = []; stack = [f]; seen.add(f.index)
    while stack:
        q = stack.pop(); comp.append(q)
        for e in q.edges:
            for n in e.link_faces:
                if n.index not in seen: seen.add(n.index); stack.append(n)
    zs = [G(v.co)[2] for q in comp for v in q.verts]
    if min(zs) >= Z0 and max(zs) <= Z1: pump_faces += [q.index for q in comp]
bm.free()
print("PUMP faces", len(pump_faces), "of", len(src.data.polygons))
bpy.ops.object.select_all(action="DESELECT"); src.select_set(True); bpy.context.view_layer.objects.active = src
bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="DESELECT"); bpy.ops.object.mode_set(mode="OBJECT")
for i in pump_faces: src.data.polygons[i].select = True
bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.separate(type="SELECTED"); bpy.ops.object.mode_set(mode="OBJECT")
objs = [o for o in bpy.data.objects if o.type == "MESH"]
pump = [o for o in objs if o != src][0]
src.name = "Frame"; src.data.name = "Frame"; pump.name = "Pump"; pump.data.name = "Pump"
for o in (src, pump):
    if o.parent: 
        m = o.matrix_world.copy(); o.parent = None; o.matrix_world = m
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
# the pump's own origin at its centre (it slides along Godot +Z by the fore-end value)
bpy.context.view_layer.objects.active = pump; pump.select_set(True); src.select_set(False)
bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY", center="BOUNDS")
for o in (src, pump):
    bb = [o.matrix_world @ mathutils.Vector(c) for c in o.bound_box]
    g = [(v.x, v.z, -v.y) for v in bb]
    print("PART", o.name, len(o.data.polygons), [round(min(p[i] for p in g), 4) for i in range(3)], [round(max(p[i] for p in g), 4) for i in range(3)])
# COLLISION: boxes in Godot coords (centre, size) — barrel, tube + fore-end, receiver, stock (wrist + butt)
COLS = {"COL_barrel": ((0.012, 0.052, -0.63), (0.026, 0.026, 0.49)),
        "COL_tube": ((0.009, 0.024, -0.58), (0.036, 0.042, 0.20)),
        "COL_receiver": ((0.010, 0.036, -0.30), (0.036, 0.066, 0.19)),
        "COL_wrist": ((0.002, -0.005, -0.15), (0.034, 0.05, 0.13)),
        "COL_butt": ((-0.004, -0.03, 0.03), (0.04, 0.16, 0.19))}
for n, (c, s) in COLS.items():
    me = bpy.data.meshes.new(n); bmc = bmesh.new(); bmesh.ops.create_cube(bmc, size=1.0); bmc.to_mesh(me); bmc.free()
    o = bpy.data.objects.new(n, me); bpy.context.scene.collection.objects.link(o)
    o.location = (c[0], -c[2], c[1]); o.scale = (s[0], s[2], s[1])
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_apply=True, export_image_format="JPEG", export_jpeg_quality=88)
