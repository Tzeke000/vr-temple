# (m16model-1124, list DK-9-3, Deploy 9B) headless Blender: cut "low-poly FN M16A4" by D_U (Sketchfab, CC BY 4.0 —
# https://sketchfab.com/3d-models/low-poly-fn-m16a4-941339d67df44dbe95dff3af046ae566, credited in CREDITS.txt) into the game's M16A4:
#   props/m16a4/m16a4.glb = Frame (every fixed part) + Bolt (the charging handle: firearm.gd L.part "Bolt") + RearSight (the flip-up leaf, on its hinge).
# The model's magazines + loose cartridges are DROPPED from the gun: it takes the shared 30-round STANAG prop (firearm_mag.gd "ar_30"),
# seated where the model's own magazine sat (MEASURE mag_* → firearm.gd LAYOUT m16a4 mag_seat).
# Frame = firearm.gd LAYOUT m16a4: origin under the trigger pin, bore axis at y 0.045, −Z = the muzzle, +X = the right side (the
# ejection port), uniformly scaled so the gun is 1,003 mm overall (M16A4, TM 9-1005-319-10).
# Run: tools/m16model/run.sh  (blender -b --factory-startup --python-exit-code 1 -P cut_m16a4.py -- SRC.glb OUT_PROPS_DIR)
# The source GLB is untrusted DATA: only Blender's glTF importer reads it. MEASURE lines = the numbers firearm.gd uses.
import bpy, sys, os, math
from mathutils import Vector, Matrix
from mathutils.bvhtree import BVHTree

a = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = a[0], a[1]
LENGTH = 1.003           # M16A4 overall length, m
BORE_Y = 0.045           # firearm.gd LAYOUT m16a4: the bore axis above the origin
TRIG_X = -1.13           # model units: the trigger's pivot (node "m16a4 trigga"), our origin's z
BORE_Z = 0.2198          # model units: the barrel / flash hider / bolt / stock nodes' height = the bore axis
DROP = ("ar15 30rnd", "55645")   # magazines + loose cartridges

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
pname = {o.name: (o.parent.name if o.parent else o.name) for o in meshes}
for o in meshes:                                   # bake every world transform into the mesh, unparent
    o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = Matrix.Identity(4)
gun = [o for o in meshes if not pname[o.name].startswith(DROP)]
xs = [v.co.x for o in gun for v in o.data.vertices]
S = LENGTH / (max(xs) - min(xs))
print("MEASURE model_length_units %.4f scale %.6f" % (max(xs) - min(xs), S))
# model (X = muzzle, Y = left, Z = up) → Blender gun frame (x = right, y = forward, z = up; the glTF export makes it Godot (x, z, −y))
M = Matrix.Translation(Vector((0.0, 0.0, BORE_Y))) @ Matrix.Scale(S, 4) @ Matrix.Rotation(math.radians(90.0), 4, "Z") \
    @ Matrix.Translation(Vector((-TRIG_X, 0.0, -BORE_Z)))
for o in meshes: o.data.transform(M)
def G(v): return Vector((v.x, v.z, -v.y))            # Blender gun frame → Godot gun frame
def gs(v): return "(%.4f, %.4f, %.4f)" % tuple(G(v))
def by(prefix): return [o for o in meshes if pname[o.name].startswith(prefix)]
def bounds(objs):
    P = [v.co for o in objs for v in o.data.vertices]
    lo = Vector((min(p.x for p in P), min(p.y for p in P), min(p.z for p in P))); hi = Vector((max(p.x for p in P), max(p.y for p in P), max(p.z for p in P)))
    return lo, hi
for o in meshes:
    lo, hi = bounds([o]); g0, g1 = G(lo), G(hi)
    print("MEASURE part %-34s godot x %.4f..%.4f y %.4f..%.4f z %.4f..%.4f verts %d" % (pname[o.name], g0.x, g1.x, g0.y, g1.y, min(g0.z, g1.z), max(g0.z, g1.z), len(o.data.vertices)))
glo, ghi = bounds(gun)
print("MEASURE gun_bounds godot lo %s hi %s" % (gs(Vector((glo.x, ghi.y, glo.z))), gs(Vector((ghi.x, glo.y, ghi.z)))))

# ---- the inserted (empty) magazine: its top at the well, its axis
mag = by("ar15 30rnd mag empty")
if mag:
    P = [v.co for o in mag for v in o.data.vertices]
    top = max(p.z for p in P)
    T = [p for p in P if p.z > top - 0.004]
    c = sum(T, Vector()) / len(T)
    print("MEASURE mag_top_centre %s  (top band verts %d, y-span %.4f..%.4f)" % (gs(Vector((c.x, c.y, top))), len(T), -max(p.y for p in T), -min(p.y for p in T)))
    for zz in [top - 0.02, top - 0.06, top - 0.10]:
        B = [p for p in P if abs(p.z - zz) < 0.003]
        if B: print("MEASURE mag_band y %.4f  z %.4f..%.4f  x %.4f..%.4f" % (zz, -max(p.y for p in B), -min(p.y for p in B), min(p.x for p in B), max(p.x for p in B)))

# ---- ray profiles of the gun (no magazines)
bm_objs = gun
import bmesh
bm = bmesh.new()
for o in bm_objs: bm.from_mesh(o.data)
bvh = BVHTree.FromBMesh(bm)
def ray(o, d):
    hit = bvh.ray_cast(Vector(o), Vector(d))
    return hit[0]
def profile(name, start, along, down, n, step):
    """cast `down` from start + i·step·along; returns [(s, depth_hit_point)]"""
    out = []
    for i in range(n):
        o = Vector(start) + Vector(along) * (i * step)
        h = ray(o, down)
        out.append((i * step, h))
    return out
def slots(name, prof, axis_val, coord, gzsign):
    """from a height profile find the slot centres (runs ≥ 2 mm deeper than the tooth tops)"""
    hs = [(s, coord(h)) for (s, h) in prof if h is not None]
    if not hs: print("MEASURE", name, "no hits"); return
    tops = sorted(v for _, v in hs)
    top = tops[int(len(tops) * 0.9)]
    runs = []; cur = None
    for s, v in hs:
        low = v < top - 0.0015
        if low and cur is None: cur = [s, s]
        elif low: cur[1] = s
        elif cur is not None: runs.append(cur); cur = None
    if cur: runs.append(cur)
    print("MEASURE %s tooth_top %.4f  hits %d  runs %d" % (name, top, len(hs), len(runs)))
    return top, runs

STEP = 0.0002
# top rails: receiver + handguard, along the bore (Blender +y forward), cast down at x = 0 from y=0.20 above
def topcoord(h): return h.z
def sidecoord_r(h): return h.x
def sidecoord_l(h): return -h.x
def undercoord(h): return -h.z
res = {}
for nm, x0, z0, d, coord in [("top", 0.0, 0.20, (0, 0, -1), topcoord), ("right", 0.20, BORE_Y, (-1, 0, 0), sidecoord_r),
                              ("left", -0.20, BORE_Y, (1, 0, 0), sidecoord_l), ("under", 0.0, -0.20, (0, 0, 1), undercoord)]:
    st = (x0, -0.40, z0) if nm != "top" else (0.0, -0.40, z0)
    pr = profile(nm, st, (0, 1, 0), d, int(1.10 / STEP), STEP)
    hs = [(st[1] + s, coord(h)) for (s, h) in pr if h is not None]
    res[nm] = hs
    # print a coarse profile (Godot z, height) every 5 mm
    line = []
    for i in range(0, len(hs), 25):
        line.append("%.3f:%.4f" % (-hs[i][0], hs[i][1]))
    print("PROFILE", nm, " ".join(line))
import json
os.makedirs("/tmp/m16model", exist_ok=True)
with open("/tmp/m16model/profiles.json", "w") as f:
    json.dump({k: [[-a, b] for a, b in v] for k, v in res.items()}, f)
print("MEASURE profiles written /tmp/m16model/profiles.json")

# ---- sights: front post top (barrel part, near its forward FSB) + the rear sight part
for pre in ["m16a4 20in barrel", "m16a4 iron sight", "m16a4 charging handle", "m16a4 grip", "m16a4 dust cover", "m16a4 handguard",
            "m16a4 flash hider", "m16a4 stock", "m16a4 upper", "m16a4 lower"]:
    ob = by(pre)
    if not ob: continue
    P = [v.co for o in ob for v in o.data.vertices]
    tp = max(P, key=lambda p: p.z)
    T = [p for p in P if p.z > tp.z - 0.003]
    c = sum(T, Vector()) / len(T)
    print("MEASURE top_of %-24s %s  (band %d verts, godot z %.4f..%.4f, x %.4f..%.4f)" % (pre, gs(Vector((c.x, c.y, tp.z))), len(T),
        -max(p.y for p in T), -min(p.y for p in T), min(p.x for p in T), max(p.x for p in T)))
bm.free()

# ---- the MAGAZINE prop (props/m16a4/m16a4_mag.glb, firearm_mag.gd kind "m16_30", platform stanag_556 = the AR's STANAG path):
# the model's INSERTED (empty) magazine, in the mag frame (origin on its axis, MAG_HALF below its top: plug at +Y top = KINDS top),
# "MagEmpty" = it, "Mag" = it + one of the model's 5.56 cartridges lying in the feed lips (nose forward) — the loaded look.
MAG_HALF = 0.0910
def gun_to_mag(objs, top_c):
    T = Matrix.Translation(Vector((-top_c.x, -top_c.y, -(top_c.z - MAG_HALF))))   # Blender frame: y = −Godot z
    for o in objs: o.data.transform(T)
mag_objs = by("ar15 30rnd mag empty")
MP = [v.co for o in mag_objs for v in o.data.vertices]
mtop = max(p.z for p in MP); TB = [p for p in MP if p.z > mtop - 0.004]
mc = Vector((0.0, (min(p.y for p in TB) + max(p.y for p in TB)) * 0.5, mtop))   # Blender gun frame: x 0 (the bore plane), mid of the top band
print("MEASURE mag_seat (godot) = (0, %.4f, %.4f)  top %.4f  MAG_HALF %.4f" % (mtop - MAG_HALF, -mc.y, mtop, MAG_HALF))
rnd = by("55645_14")                                   # the cartridge with its bullet (case + copper)
RP = [v.co for o in rnd for v in o.data.vertices]
rc = sum(RP, Vector()) / len(RP); rbot = min(p.z for p in RP)
# stood upright (+z = the nose) → lay it along the bore, nose forward (+y), its centre on the mag axis 5 mm under the lips
R = Matrix.Translation(Vector((0.0, mc.y, mtop - 0.0050))) @ Matrix.Rotation(math.radians(-90.0), 4, "X") @ Matrix.Translation(-rc)
for o in rnd: o.data.transform(R)
bpy.ops.object.select_all(action="DESELECT")
empty_copy = []
for o in mag_objs:
    c = o.copy(); c.data = o.data.copy(); bpy.context.scene.collection.objects.link(c); empty_copy.append(c)
gun_to_mag(mag_objs + rnd + empty_copy, mc)
def join2(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.active_object; o.name = name; o.data.name = name
    return o
magL = join2(mag_objs + rnd, "Mag"); magE = join2(empty_copy, "MagEmpty")
lo, hi = bounds([magL]); print("MEASURE export Mag verts %d godot lo %s hi %s" % (len(magL.data.vertices), gs(Vector((lo.x, hi.y, lo.z))), gs(Vector((hi.x, lo.y, hi.z)))))
mpath = os.path.join(OUT, "m16a4", "m16a4_mag.glb"); os.makedirs(os.path.dirname(mpath), exist_ok=True)
bpy.ops.object.select_all(action="DESELECT"); magL.select_set(True); magE.select_set(True)
bpy.ops.export_scene.gltf(filepath=mpath, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
print("WROTE", mpath)
for o in [magL, magE]: bpy.data.objects.remove(o, do_unlink=True)

# ---- export: Frame (joined) + Bolt (charging handle)
for o in list(bpy.context.scene.objects):
    if o.type == "MESH" and o.name in pname and pname[o.name].startswith(DROP): bpy.data.objects.remove(o, do_unlink=True)
for e in [o for o in bpy.context.scene.objects if o.type == "EMPTY"]: bpy.data.objects.remove(e, do_unlink=True)
# the rear flip-up sight's LEAF (the aperture tower above its housing, y > LEAF_Y) → "RearSight", its node origin ON the hinge, so
# firearm.gd folds it flat (+90° about X, the top goes back) while a scope sits on the receiver rail — a back-up iron sight folds down
LEAF_Y = 0.0938; HINGE = (0.0, 0.0935, 0.0274)      # GODOT frame (the housing's top is y 0.0933; the leaf is z 0.0256..0.0292)
import bmesh as _bm
rs = [o for o in bpy.context.scene.objects if o.type == "MESH" and pname[o.name].startswith("m16a4 iron sight")][0]
b = _bm.new(); b.from_mesh(rs.data)
leaf_faces = [f for f in b.faces if f.calc_center_median().z > LEAF_Y]    # Blender z = Godot y
leaf = _bm.new()
vmap = {}
for f in leaf_faces:
    vs = []
    for v in f.verts:
        if v not in vmap: vmap[v] = leaf.verts.new(v.co)
        vs.append(vmap[v])
    try: leaf.faces.new(vs)
    except ValueError: pass
_bm.ops.delete(b, geom=leaf_faces, context="FACES_ONLY")
_bm.ops.delete(b, geom=[v for v in b.verts if not v.link_faces], context="VERTS")
b.to_mesh(rs.data); b.free()
lm = bpy.data.meshes.new("RearSight"); leaf.to_mesh(lm); leaf.free()
lm.materials.append(rs.data.materials[0])
hb = Vector((HINGE[0], -HINGE[2], HINGE[1]))
lm.transform(Matrix.Translation(-hb))
rso = bpy.data.objects.new("RearSight", lm); bpy.context.scene.collection.objects.link(rso); rso.location = hb
pname[rso.name] = "rear sight leaf"
print("MEASURE rear_sight_leaf faces %d hinge %s" % (len(lm.polygons), str(HINGE)))
ch = [o for o in bpy.context.scene.objects if o.type == "MESH" and pname[o.name].startswith("m16a4 charging handle")]
fr = [o for o in bpy.context.scene.objects if o.type == "MESH" and o not in ch and o is not rso]
def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1: bpy.ops.object.join()
    o = bpy.context.active_object; o.name = name; o.data.name = name
    return o
frame = join(fr, "Frame"); boltn = join(ch, "Bolt")
for o in [frame, boltn]:
    lo, hi = bounds([o]); print("MEASURE export %s verts %d tris %d godot lo %s hi %s" % (o.name, len(o.data.vertices),
        sum(len(p.vertices) - 2 for p in o.data.polygons), gs(Vector((lo.x, hi.y, lo.z))), gs(Vector((hi.x, lo.y, hi.z)))))
path = os.path.join(OUT, "m16a4", "m16a4.glb"); os.makedirs(os.path.dirname(path), exist_ok=True)
bpy.ops.object.select_all(action="DESELECT"); frame.select_set(True); boltn.select_set(True); rso.select_set(True)
bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
print("WROTE", path)
