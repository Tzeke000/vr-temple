# rifle6b-1114 (DK-49): cut two licensed models into the Gun class's parts (Frame + a moving Bolt/charging knob + a separate
# MAGAZINE GLB + hand-placed COL_* boxes), in the GODOT frame the game uses: muzzle along −Z, up +Y, right +X.
#   blender -b --factory-startup --python-exit-code 1 -P cut_rifles.py -- ar  SRC.glb   OUT_GUN.glb OUT_MAG.glb
#   blender -b --factory-startup --python-exit-code 1 -P cut_rifles.py -- bolt SRC.gltf OUT_GUN.glb OUT_MAG.glb
# ar   = the armory's "AR-181" by Frostoise (Sketchfab, CC BY 4.0 — already credited): already in the armory's frame (kept, so the
#        rack hook data holds). Magazine = the loose parts of its 'Scope' material under the receiver; the moving part = the
#        right-side charging knob (an AR-18 family gun: side charging handle).
# bolt = Poly Haven "Bolt Action Rifle 7.62" by its Poly Haven author (CC0): lies along +X → turned so the muzzle is −Z, origin
#        moved to the wrist of the stock (the trigger hand); Bolt = its two bolt meshes; the box magazine = the loose parts under
#        the receiver; Round = its loose cartridge (hidden; the game's ejected case). Decimated, textures 1K.
import bpy, bmesh, sys, math, mathutils
argv = sys.argv[sys.argv.index("--") + 1:]
KIND, SRC, OUT, OUTMAG = argv[0], argv[1], argv[2], argv[3]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
bpy.context.view_layer.update()
# bake every object's world transform into its mesh (single objects, no parents)
for o in list(bpy.data.objects):
    if o.type != "MESH": continue
    o.data = o.data.copy(); o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
def G(v): return (v.x, v.z, -v.y)               # blender → Godot
def inbox(mn, mx, lo, hi): return all(mn[i] >= lo[i] and mx[i] <= hi[i] for i in range(3))

def split_loose(o, pick):
    """faces of loose parts of `o` for which pick(min, max, material) → a part name; returns {name: [face idx]}"""
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    seen = set(); out = {}
    for f in bm.faces:
        if f.index in seen: continue
        comp = []; st = [f]; seen.add(f.index)
        while st:
            q = st.pop(); comp.append(q)
            for e in q.edges:
                for n in e.link_faces:
                    if n.index not in seen: seen.add(n.index); st.append(n)
        P = [G(v.co) for q in comp for v in q.verts]
        mn = [min(p[i] for p in P) for i in range(3)]; mx = [max(p[i] for p in P) for i in range(3)]
        mat = o.data.materials[comp[0].material_index].name if o.data.materials else ""
        nm = pick(mn, mx, mat)
        if nm: out.setdefault(nm, []).extend(q.index for q in comp)
    bm.free()
    return out

def separate(o, faces, name):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="DESELECT"); bpy.ops.object.mode_set(mode="OBJECT")
    for i in faces: o.data.polygons[i].select = True
    before = set(bpy.data.objects)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.separate(type="SELECTED"); bpy.ops.object.mode_set(mode="OBJECT")
    n = [x for x in bpy.data.objects if x not in before][0]; n.name = name; n.data.name = name
    return n

def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for x in objs: x.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = name; o.data.name = name
    return o

M = mathutils.Matrix()
if KIND == "ar":
    src = [o for o in bpy.data.objects if o.type == "MESH"][0]
    parts = split_loose(src, lambda mn, mx, mat:
        "Mag" if mat == "Scope" and inbox(mn, mx, (-0.02, -0.16, -0.245), (0.02, 0.035, -0.12)) else
        "Bolt" if mat == "material" and inbox(mn, mx, (0.017, 0.066, -0.209), (0.031, 0.092, -0.196)) else None)
    mag = separate(src, parts["Mag"], "Mag")
    src2 = src
    p2 = split_loose(src2, lambda mn, mx, mat: "Bolt" if mat == "material" and inbox(mn, mx, (0.017, 0.066, -0.209), (0.031, 0.092, -0.196)) else None)
    bolt = separate(src2, p2["Bolt"], "Bolt")
    frame = src; frame.name = "Frame"; frame.data.name = "Frame"
    rnd = None
    COLS = {"COL_receiver": ((0.0, 0.075, -0.13), (0.05, 0.075, 0.24)),   # receiver + top rail (y 0.04..0.11)
            "COL_fore": ((0.0, 0.082, -0.36), (0.046, 0.062, 0.21)),       # handguard (z -0.46..-0.25)
            "COL_supp": ((0.0, 0.082, -0.55), (0.032, 0.058, 0.20)),       # suppressor (z -0.645..-0.447)
            "COL_grip": ((0.0, -0.045, -0.06), (0.026, 0.09, 0.12)),       # pistol grip + trigger guard
            "COL_stock": ((0.0, 0.035, 0.11), (0.034, 0.15, 0.19))}        # stock (z 0.02..0.205)
    MAGCOL = {"COL_mag": ((0.0, 0.0, 0.0), (0.024, 0.18, 0.11))}
else:
    objs = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
    main = objs["bolt_action_rifle_7_62"]
    parts = split_loose(main, lambda mn, mx, mat: "Mag" if inbox(mn, mx, (-0.243, -0.043, -0.0095), (-0.159, 0.0125, 0.0095)) else None)
    mag = separate(main, parts["Mag"], "Mag")
    bolt = join([objs["bolt_action_rifle_7_62_bolt_a"], objs["bolt_action_rifle_7_62_bolt_b"]], "Bolt")
    rnd = objs["bolt_action_rifle_7_62_bullet_54mm"]; rnd.name = "Round"; rnd.data.name = "Round"
    frame = join([main, objs["bolt_action_rifle_7_62_wrap"], objs["bolt_action_rifle_7_62_trigger"], objs["bolt_action_rifle_7_62_scope"]], "Frame")
    # Godot: origin → the wrist (old x −0.32, y −0.03), then turn +90° about up (old +X muzzle → −Z)
    O = mathutils.Vector((-0.32, 0.0, -0.03))           # blender coords of the wrist (Godot (−0.32, −0.03, 0))
    M = mathutils.Matrix.Rotation(math.radians(90), 4, "Z") @ mathutils.Matrix.Translation(-O)
    # (after M, Godot coords: muzzle z −0.916, butt z +0.315; the receiver top y ~0.08; the scope y 0.08..0.13 over z −0.06..0.17)
    COLS = {"COL_barrel": ((0.0, 0.05, -0.62), (0.03, 0.035, 0.6)),
            "COL_fore": ((0.0, 0.04, -0.22), (0.042, 0.07, 0.25)),
            "COL_receiver": ((0.0, 0.055, 0.0), (0.04, 0.08, 0.2)),
            "COL_scope": ((-0.004, 0.10, -0.113), (0.03, 0.05, 0.11)),       # the PU scope (z −0.167..−0.059, y 0.076..0.126)
            "COL_wrist": ((0.0, 0.0, 0.08), (0.036, 0.06, 0.1)),
            "COL_butt": ((0.0, -0.02, 0.22), (0.04, 0.15, 0.2))}
    MAGCOL = {"COL_mag": ((0.0, 0.0, 0.0), (0.02, 0.054, 0.082))}
for o in [frame, bolt, mag] + ([rnd] if rnd else []):
    o.data.transform(M)
# decimate heavy parts (keep shape; a hero gun in the hand stays ≤ ~12k tris)
for o, r in [(frame, 0.45 if KIND == "bolt" else 1.0), (bolt, 0.5 if KIND == "bolt" else 1.0), (mag, 0.5 if KIND == "bolt" else 1.0)]:
    if r < 1.0:
        m = o.modifiers.new("dec", "DECIMATE"); m.ratio = r
        bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="dec")
# the scope's glass: a plain dark tinted glass (its RGBA texture exported as a 1.9 MB PNG; the lens shader draws the eyepiece)
for mat in bpy.data.materials:
    if "glass" in mat.name.lower() and mat.use_nodes:
        nt = mat.node_tree
        for n in list(nt.nodes):
            if n.type == "TEX_IMAGE": nt.nodes.remove(n)
        bs = [n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"]
        if bs: bs[0].inputs["Base Color"].default_value = (0.02, 0.03, 0.04, 1.0); bs[0].inputs["Roughness"].default_value = 0.05
# 1K textures
for img in bpy.data.images:
    if img.size[0] > 1024: img.scale(1024, 1024)
def bounds(o):
    P = [G(v.co) for v in o.data.vertices]
    return [round(min(p[i] for p in P), 4) for i in range(3)], [round(max(p[i] for p in P), 4) for i in range(3)]
for o in [frame, bolt, mag] + ([rnd] if rnd else []): print("PART", o.name, len(o.data.polygons), *bounds(o))
# the magazine: its own origin at its bounds centre (Godot), exported alone
mn, mx = bounds(mag); c = [(mn[i] + mx[i]) * 0.5 for i in range(3)]
print("MAGCENTRE", [round(x, 4) for x in c], "HALF_H", round((mx[1] - mn[1]) * 0.5, 4), "SIZE", [round(mx[i] - mn[i], 4) for i in range(3)])
mag.data.transform(mathutils.Matrix.Translation(mathutils.Vector((-c[0], c[2], -c[1]))))
def add_cols(d, coll):
    out = []
    for n, (cc, s) in d.items():
        me = bpy.data.meshes.new(n); bmc = bmesh.new(); bmesh.ops.create_cube(bmc, size=1.0); bmc.to_mesh(me); bmc.free()
        me.transform(mathutils.Matrix.Diagonal((s[0], s[2], s[1], 1.0))); me.transform(mathutils.Matrix.Translation((cc[0], -cc[2], cc[1])))
        o = bpy.data.objects.new(n, me); bpy.context.scene.collection.objects.link(o); out.append(o)
    return out
gcols = add_cols(COLS, None)
def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_image_format="JPEG", export_jpeg_quality=85)
export([frame, bolt] + ([rnd] if rnd else []) + gcols, OUT)
mcols = add_cols(MAGCOL, None)
export([mag] + mcols, OUTMAG)
