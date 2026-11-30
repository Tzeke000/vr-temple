# x7a-1115 (list 7A, Zeke 11-15 "make them WORK"): turn the armory's five static exhibit models into WORKING gun models in the Gun
# class's frame (Godot: muzzle −Z, up +Y, right +X, origin = the trigger hand's grip) with their moving parts cut out.
#   blender -b --factory-startup --python-exit-code 1 -P cut_guns.py -- KIND SRC.glb OUT.glb [OUT_MAG.glb]
# The sources are the armory's own models (already credited in CREDITS.txt / props/ASSET_SOURCES.md, all CC BY 4.0):
#   smg          "SMG-M32" by Frostoise — kept in its frame (the armory's); Mag = its 'Cartridge' material (a separate GLB),
#                Bolt = the right-side charging knob.
#   revolver     "Revolver Navy Colt 1851 Silver" by johanpindeville — kept in its frame; Cylinder = the loose parts of the drum
#                (z −0.1135..−0.0655 around the bore) so the game can turn it a chamber per shot and swing it out.
#   laser_rifle  "Sci Fi Assault rifle laser blaster" by Artem.Goyko — the source points its muzzle at +Z (the armory hung it
#                that way and gripped it by the magazine): turned 180° about up, origin moved to the pistol grip.
#   railgun      "Sci-fi rifle M13-Gaus" by irons — the source is UPSIDE DOWN and back to front (the scope hung under it, the grip
#                loop stood on top): turned 180° about the bore's side axis (X), origin moved to the pistol grip.
#   heavy_cannon "Railgun Energy Cannon" by EvesStudio2008 — a turret on a pedestal: the pedestal (every loose part entirely below
#                y −0.055, the hoses kept) is cut off so it is a hand-held cannon, and TWO GRIP HANDLES are added under its bracket
#                (z −0.42 rear / −0.66 front, Ø 3.4 cm × 11 cm, dark rubber) — the source had nothing a hand could hold.
# No collision meshes: the game builds ≤ 4 authored boxes per gun (firearm.gd LAYOUT prims). Textures ≤ 1K.
import bpy, bmesh, sys, math, mathutils
argv = sys.argv[sys.argv.index("--") + 1:]
KIND, SRC, OUT = argv[0], argv[1], argv[2]
OUTMAG = argv[3] if len(argv) > 3 else ""
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.type != "MESH": continue
    o.data = o.data.copy(); o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
meshes = [o for o in bpy.data.objects if o.type == "MESH"]
src = meshes[0]
if len(meshes) > 1:
    bpy.ops.object.select_all(action="DESELECT")
    for x in meshes: x.select_set(True)
    bpy.context.view_layer.objects.active = src; bpy.ops.object.join(); src = bpy.context.view_layer.objects.active
def G(v): return (v.x, v.z, -v.y)               # blender → Godot
def inbox(mn, mx, lo, hi): return all(mn[i] >= lo[i] and mx[i] <= hi[i] for i in range(3))

def split_loose(o, pick):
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

def delete_faces(o, faces):
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.faces[i] for i in faces], context="FACES"); bm.to_mesh(o.data); bm.free()

def gmat(rot_axis=None, deg=0.0, origin=(0.0, 0.0, 0.0)):
    """a Godot-frame move: first translate by −origin (Godot), then turn `deg` about the Godot axis → as a Blender matrix"""
    O = mathutils.Vector((origin[0], -origin[2], origin[1]))
    R = mathutils.Matrix()
    if rot_axis == "Y": R = mathutils.Matrix.Rotation(math.radians(deg), 4, "Z")
    elif rot_axis == "X": R = mathutils.Matrix.Rotation(math.radians(deg), 4, "X")
    return R @ mathutils.Matrix.Translation(-O)

parts = []; mag = None
frame = src
if KIND == "smg":
    p = split_loose(src, lambda mn, mx, mat: "Mag" if mat == "Cartridge" else
        "Bolt" if mat == "Pipes" and inbox(mn, mx, (0.015, 0.064, -0.060), (0.024, 0.100, -0.046)) else None)
    mag = separate(src, p["Mag"], "Mag")
    p2 = split_loose(src, lambda mn, mx, mat: "Bolt" if mat == "Pipes" and inbox(mn, mx, (0.015, 0.064, -0.060), (0.024, 0.100, -0.046)) else None)
    parts.append(separate(src, p2["Bolt"], "Bolt"))
    M = mathutils.Matrix()
elif KIND == "revolver":
    p = split_loose(src, lambda mn, mx, mat: "Cylinder" if inbox(mn, mx, (-0.0135, 0.0265, -0.1135), (0.0225, 0.0645, -0.0655)) else None)
    parts.append(separate(src, p["Cylinder"], "Cylinder"))
    M = mathutils.Matrix()
elif KIND == "laser_rifle":
    M = gmat("Y", 180.0, (0.0, 0.0, -0.255))
elif KIND == "railgun":
    M = gmat("X", 180.0, (0.0, 0.0, 0.0))     # the grip origin is placed after the look (GRIP_AT below)
elif KIND == "heavy_cannon":
    p = split_loose(src, lambda mn, mx, mat: "Ped" if mx[1] < -0.055 and "hoses" not in mat else None)
    delete_faces(src, p.get("Ped", []))
    M = mathutils.Matrix()
else:
    raise SystemExit("unknown kind " + KIND)
if len(argv) > 4:                                   # an extra Godot origin shift (x,y,z) applied after the turn
    o = [float(v) for v in argv[4].split(",")]
    M = mathutils.Matrix.Translation(-mathutils.Vector((o[0], -o[2], o[1]))) @ M
if KIND == "heavy_cannon":                          # the two grip handles (Godot: x 0, y −0.065 → −0.175, at z −0.42 and −0.66)
    hm = bpy.data.materials.new("GripRubber"); hm.use_nodes = True
    bs = [n for n in hm.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]
    bs.inputs["Base Color"].default_value = (0.03, 0.03, 0.035, 1.0); bs.inputs["Roughness"].default_value = 0.8
    hs = []
    for z in (-0.42, -0.66):
        me = bpy.data.meshes.new("Handle"); bmh = bmesh.new()
        bmesh.ops.create_cone(bmh, cap_ends=True, segments=12, radius1=0.017, radius2=0.017, depth=0.11)
        bmh.to_mesh(me); bmh.free()
        me.transform(mathutils.Matrix.Translation((0.0, -z, -0.12)))      # blender (x, −zG, yG); the cone's axis is blender Z = Godot up
        me.materials.append(hm)
        h = bpy.data.objects.new("Handle", me); bpy.context.scene.collection.objects.link(h); hs.append(h)
    bpy.ops.object.select_all(action="DESELECT")
    for h in hs: h.select_set(True)
    frame.select_set(True); bpy.context.view_layer.objects.active = frame; bpy.ops.object.join(); frame = bpy.context.view_layer.objects.active
frame.name = "Frame"; frame.data.name = "Frame"
for o in [frame] + parts + ([mag] if mag else []): o.data.transform(M)
TEX_MAX = 512 if KIND == "heavy_cannon" else 1024    # (the cannon carries 16 images: 512² keeps its GLB small)
for img in bpy.data.images:
    if img.size[0] > TEX_MAX: img.scale(TEX_MAX, max(1, int(TEX_MAX * img.size[1] / img.size[0])))
def bounds(o):
    P = [G(v.co) for v in o.data.vertices]
    return [round(min(p[i] for p in P), 4) for i in range(3)], [round(max(p[i] for p in P), 4) for i in range(3)]
for o in [frame] + parts + ([mag] if mag else []): print("PART", o.name, len(o.data.polygons), *bounds(o))
def export(objs, path):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_image_format="JPEG", export_jpeg_quality=85)
if mag:
    mn, mx = bounds(mag); c = [(mn[i] + mx[i]) * 0.5 for i in range(3)]
    print("MAGCENTRE", [round(x, 4) for x in c], "HALF_H", round((mx[1] - mn[1]) * 0.5, 4), "SIZE", [round(mx[i] - mn[i], 4) for i in range(3)])
    mag.data.transform(mathutils.Matrix.Translation(mathutils.Vector((-c[0], c[2], -c[1]))))
export([frame] + parts, OUT)
if mag and OUTMAG: export([mag], OUTMAG)
