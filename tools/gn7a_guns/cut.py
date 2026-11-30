# gn7a-1116 (list 7A, Zeke 11-16 "it would be nice to have some other ones as well"): turn the 10 new Sketchfab CC-BY weapon models
# (assets_in/sf_guns_1116/<slug>/model.glb, licence + author in each SOURCE.json) into WORKING gun models in the Gun class's frame
# (Godot: muzzle −Z, up +Y, right +X, metres, origin = the trigger hand's grip) with their moving parts cut out — x7a's way
# (tools/x7a_guns/cut_guns.py), but driven by a per-gun config (cuts.json next to me) instead of per-kind code:
#   blender -b --factory-startup --python-exit-code 1 -P cut.py -- CONFIG.json KIND SRC.glb OUTDIR [prep]
# Config per kind: drop (object-name substrings to delete: ground planes, exploded "part piles", loose display rounds), scale (×,
# applied to the imported world coords), rot ([[axis, deg], …] Godot axes, applied in order), origin (Godot point AFTER scale+rot that
# becomes 0,0,0), parts {Name: {objs:[substr]} | {box:[lo,hi]} | {boxes:[[lo,hi],…]} (pre-origin Godot frame, a loose piece wholly
# inside is taken) | {mat: name} | {vgroup: [bone names]} (skinned sources, guns8e5)}, mag (same selectors → a separate <kind>_mag.glb centred on its own middle), tex (max px).
# "prep" = no cuts: print the loose pieces (biggest first, Godot frame) + render gridded side/top/bottom stills to look at.
# No collision meshes: firearm.gd builds ≤ 4 authored boxes per gun (LAYOUT prims). Textures ≤ 1K.
import bpy, bmesh, sys, math, mathutils, json, os
argv = sys.argv[sys.argv.index("--") + 1:]
CFG, KIND, SRC, OUTD = argv[0], argv[1], argv[2], argv[3]
PREP = len(argv) > 4 and argv[4] == "prep"
C = json.load(open(CFG))[KIND]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.type == "MESH" and any(d in o.name for d in C.get("drop", [])): bpy.data.objects.remove(o, do_unlink=True)
for o in list(bpy.data.objects):
    if o.type != "MESH": continue
    o.data = o.data.copy(); o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
for o in bpy.data.objects:                       # (guns8e5) a skinned source: keep the BIND pose (the vertices as stored), drop the skin
    for md in list(o.modifiers):
        if md.type == "ARMATURE": o.modifiers.remove(md)
def G(v): return (v.x, v.z, -v.y)               # blender → Godot
def B(g): return mathutils.Vector((g[0], -g[2], g[1]))
AX = {"X": "X", "Y": "Z", "Z": "Y"}             # Godot axis → blender axis (Godot Z = −blender Y ⇒ the angle flips)
M = mathutils.Matrix.Scale(float(C.get("scale", 1.0)), 4)
for ax, deg in C.get("rot", []):
    M = mathutils.Matrix.Rotation(math.radians(-deg if ax == "Z" else deg), 4, AX[ax]) @ M
# (xb7a-1116) a MEASURED turn (tools/xb7a/measure_tilt.py: prod chord → X, stock PCA → −Z): rotm = 3×3 rows in the Godot frame
# (v' = rotm·v), applied after scale + rot — a tilt that isn't a whole number of degrees about one axis
if "rotm" in C:
    Rg = mathutils.Matrix(C["rotm"]); Pm = mathutils.Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))   # Godot → blender (B())
    M = (Pm @ Rg @ Pm.inverted()).to_4x4() @ M
for o in bpy.data.objects: o.data.transform(M)
# (xb7a-1116) whole materials the game draws itself (the crossbow's modelled string: the game draws a string it can pull) are cut away
for o in bpy.data.objects:
    dm = C.get("dropmat", [])
    if not dm or not o.data.materials: continue
    bm = bmesh.new(); bm.from_mesh(o.data)
    kill = [f for f in bm.faces if o.data.materials[f.material_index] and o.data.materials[f.material_index].name in dm]
    if kill: bmesh.ops.delete(bm, geom=kill, context="FACES")
    bm.to_mesh(o.data); bm.free()
def rot_about(ax, deg, pv):
    """a Godot-frame turn of `deg` about Godot axis `ax` through Godot point pv → a Blender matrix"""
    R = mathutils.Matrix.Rotation(math.radians(-deg if ax == "Z" else deg), 4, AX[ax])
    return mathutils.Matrix.Translation(B(pv)) @ R @ mathutils.Matrix.Translation(-B(pv))
# per-object fixes in the turned frame (e.g. a grip modelled skewed): objrot {substr: [axis, deg, pivot]}
for sub, (ax, deg, pv) in C.get("objrot", {}).items():
    for o in bpy.data.objects:
        if sub in o.name: o.data.transform(rot_about(ax, deg, pv))
def bounds_of(P):
    return [min(p[i] for p in P) for i in range(3)], [max(p[i] for p in P) for i in range(3)]
def inbox(mn, mx, lo, hi): return all(mn[i] >= lo[i] - 1e-4 and mx[i] <= hi[i] + 1e-4 for i in range(3))

def loose(o):
    """[(face indices, mn, mx, mat)] per connected piece (Godot frame)"""
    bm = bmesh.new(); bm.from_mesh(o.data); bm.faces.ensure_lookup_table()
    seen = set(); out = []
    for f in bm.faces:
        if f.index in seen: continue
        comp = []; st = [f]; seen.add(f.index)
        while st:
            q = st.pop(); comp.append(q)
            for e in q.edges:
                for n in e.link_faces:
                    if n.index not in seen: seen.add(n.index); st.append(n)
        mn, mx = bounds_of([G(v.co) for q in comp for v in q.verts])
        mat = o.data.materials[comp[0].material_index].name if o.data.materials and o.data.materials[comp[0].material_index] else ""
        out.append(([q.index for q in comp], mn, mx, mat))
    bm.free()
    return out

def separate(o, faces, name):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="DESELECT"); bpy.ops.object.mode_set(mode="OBJECT")
    for p in o.data.polygons: p.select = False
    for i in faces: o.data.polygons[i].select = True
    before = set(bpy.data.objects)
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.separate(type="SELECTED"); bpy.ops.object.mode_set(mode="OBJECT")
    n = [x for x in bpy.data.objects if x not in before][0]; n.name = name; n.data.name = name
    return n

def join(objs, name):
    objs = [o for o in objs if o]
    if not objs: return None
    bpy.ops.object.select_all(action="DESELECT")
    for x in objs: x.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; o.name = name; o.data.name = name
    return o

def take(sel, name, pool):
    """pull a selection out of the pool → (object, the pool's remaining objects)"""
    if "objs" in sel:
        got = [o for o in pool if any(s in o.name for s in sel["objs"])]
        return join(got, name), [o for o in pool if o not in got]
    frame = join(pool, "Frame_tmp")
    if "vgroup" in sel:
        # (guns8e5) a SKINNED source (the M79: one mesh, a bone per moving part) — a part = the faces whose every vertex is weighted
        # mostly (> 0.5) to one of these bones (the source author's own split: the reload animation swings exactly these faces)
        gi = {g.index for g in frame.vertex_groups if g.name in sel["vgroup"]}
        own = [any(e.group in gi and e.weight > 0.5 for e in v.groups) for v in frame.data.vertices]
        faces = [p.index for p in frame.data.polygons if all(own[i] for i in p.vertices)]
        if not faces: raise SystemExit("EMPTY vgroup selection for %s in %s" % (name, KIND))
        return separate(frame, faces, name), [frame]
    boxes = sel.get("boxes", [sel["box"]] if "box" in sel else [])
    fl = [f for (f, mn, mx, mat) in loose(frame)
          if ((boxes and any(inbox(mn, mx, b[0], b[1]) for b in boxes)) or ("mat" in sel and mat == sel["mat"]))
          and not ("mat" in sel and boxes and mat != sel["mat"])
          and all(sel.get("mn_max", [None] * 3)[i] is None or mn[i] < sel["mn_max"][i] for i in range(3))]
    faces = [i for f in fl for i in f]
    if not faces: raise SystemExit("EMPTY selection for %s in %s" % (name, KIND))
    return separate(frame, faces, name), [frame]

pool = [o for o in bpy.data.objects if o.type == "MESH"]
if PREP:
    fr = join(pool, "Frame")
    allP = [G(v.co) for v in fr.data.vertices]; mn, mx = bounds_of(allP)
    print("ALL", [round(x, 4) for x in mn], [round(x, 4) for x in mx])
    pcs = loose(fr); pcs.sort(key=lambda p: -max(p[2][i] - p[1][i] for i in range(3)))
    print("PIECES", len(pcs))
    for f, a, b, mat in pcs[:int(C.get("prep_n", 70))]:
        print("PC n=%4d mat=%-22s mn=%s mx=%s" % (len(f), mat[:22], [round(x, 4) for x in a], [round(x, 4) for x in b]))
    sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"
    sc.render.resolution_x = 900; sc.render.resolution_y = 500
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.type = "ORTHO"; span = max(mx[i] - mn[i] for i in range(3)) * 1.1; cam.data.ortho_scale = span
    c = [(mn[i] + mx[i]) / 2 for i in range(3)]
    meta = {"span": span, "c": c}
    # side: from +X (Godot), screen right = −Z (muzzle), up = +Y; top: from +Y, screen right = −Z, up = −X; bottom: from −Y
    for nm, loc, rot in (("side", (5, 0, 0), (math.pi / 2, 0, math.pi / 2)), ("top", (0, 0, 5), (0, 0, math.pi / 2)), ("left", (-5, 0, 0), (math.pi / 2, 0, -math.pi / 2))):
        cam.location = mathutils.Vector(loc) + B(c); cam.rotation_euler = rot
        sc.render.filepath = os.path.join(OUTD, KIND + "_prep_" + nm + ".png"); bpy.ops.render.render(write_still=True)
    json.dump(meta, open(os.path.join(OUTD, KIND + "_prep.json"), "w"))
    raise SystemExit(0)

parts = []; mag = None
for name, sel in C.get("parts", {}).items():
    o, pool = take(sel, name, pool); parts.append(o)
if "mag" in C: mag, pool = take(C["mag"], "Mag", pool)
frame = join(pool, "Frame")
# (gn7a) a moving part the source never modelled separately (the MP5's cocking handle): knob {name, at (pre-origin), r, len, axis X|Y|Z}
for kn in C.get("knobs", []):
    km = bpy.data.materials.new(kn["name"] + "Mat"); km.use_nodes = True
    kb = [n for n in km.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]
    kb.inputs["Base Color"].default_value = (0.04, 0.04, 0.045, 1.0); kb.inputs["Roughness"].default_value = 0.5; kb.inputs["Metallic"].default_value = 0.6
    me = bpy.data.meshes.new(kn["name"]); bmk = bmesh.new()
    bmesh.ops.create_cone(bmk, cap_ends=True, segments=10, radius1=kn["r"], radius2=kn["r"], depth=kn["len"])
    bmk.to_mesh(me); bmk.free()
    R = {"X": mathutils.Matrix.Rotation(math.radians(90), 4, "Y"), "Y": mathutils.Matrix(), "Z": mathutils.Matrix.Rotation(math.radians(90), 4, "X")}[kn.get("axis", "X")]
    me.transform(mathutils.Matrix.Translation(B(kn["at"])) @ R)   # the cone's axis is blender Z = Godot up; X/Z turn it
    me.materials.append(km)
    ko = bpy.data.objects.new(kn["name"], me); bpy.context.scene.collection.objects.link(ko); parts.append(ko)
# a part posed in the source (the double barrel was modelled BROKEN OPEN) is turned to its rest pose: partrot {Name: [axis, deg, pivot]}
for o in parts:
    if o.name in C.get("partrot", {}):
        ax, deg, pv = C["partrot"][o.name]; o.data.transform(rot_about(ax, deg, pv))
if float(C.get("decimate", 1.0)) < 1.0:            # a too-dense source (the plasma rifle: 35k faces) → collapse to this ratio
    for o in [frame] + parts:
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
        md = o.modifiers.new("dec", "DECIMATE"); md.ratio = float(C["decimate"]); bpy.ops.object.modifier_apply(modifier="dec")
O = C.get("origin", [0, 0, 0])
T = mathutils.Matrix.Translation(-B(O))
for o in [frame] + parts + ([mag] if mag else []): o.data.transform(T)
TEX_MAX = int(C.get("tex", 1024))
for img in bpy.data.images:
    if img.size[0] > TEX_MAX or img.size[1] > TEX_MAX:
        k = TEX_MAX / max(img.size[0], img.size[1]); img.scale(max(1, int(img.size[0] * k)), max(1, int(img.size[1] * k)))
def bounds(o):
    mn, mx = bounds_of([G(v.co) for v in o.data.vertices])
    return [round(x, 4) for x in mn], [round(x, 4) for x in mx]
for o in [frame] + parts + ([mag] if mag else []): print("PART", o.name, len(o.data.polygons), *bounds(o))
# the parts' ORIGIN = their own pivot (cfg "pivot": {Name: [x,y,z]} final frame) so the game can turn them about it; default (0,0,0)
for o in parts:
    pv = C.get("pivot", {}).get(o.name)              # given in the PRE-origin frame (like every other point here), or "centre"
    if pv == "centre":
        mn, mx = bounds(o); pv = [(mn[i] + mx[i]) * 0.5 for i in range(3)]
    elif pv: pv = [pv[i] - O[i] for i in range(3)]
    if pv:
        o.data.transform(mathutils.Matrix.Translation(-B(pv))); o.location = B(pv)
        print("PIVOT", o.name, [round(x, 4) for x in pv])
def export(objs, path):
    for o in objs: o.vertex_groups.clear()      # (guns8e5) no skin weights in the cut gun
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_image_format="JPEG", export_jpeg_quality=85)
os.makedirs(OUTD, exist_ok=True)
if mag:
    mn, mx = bounds(mag); c = [(mn[i] + mx[i]) * 0.5 for i in range(3)]
    print("MAGCENTRE", [round(x, 4) for x in c], "HALF_H", round((mx[1] - mn[1]) * 0.5, 4), "SIZE", [round(mx[i] - mn[i], 4) for i in range(3)])
    mag.data.transform(mathutils.Matrix.Translation(-B(c)))
export([frame] + parts, os.path.join(OUTD, KIND + ".glb"))
if mag: export([mag], os.path.join(OUTD, KIND + "_mag.glb"))
