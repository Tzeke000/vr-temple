"""CITY CARS, NEAR TIER (vehicles-1105, Zeke 11-04 in the headset: the green pickup, the white moving truck and the orange
taxis "look not rendered at all" up close, wheels not round). props/city_cars/*.glb are the FAR tier: voxel-remeshed +
decimated to 2.4-4.2k tris with UVs/textures dropped (world_objects/city_cars/build_cars.py). This builds the NEAR tier
from the same CC-BY sources, full detail: every material + texture + UV kept, real round wheels, nothing decimated except
the two very dense scans (sports 762k, police SUV 952k tris → TRI_BUDGET). Same frame as the far tier exactly (same yaw,
true length, centre, wheels on z = 0), so the game swaps one for the other in place.
  blender -b --factory-startup -P build_cars_hd.py -- OUT_DIR [name ...]
Writes per car OUT_DIR/<name>.glb + OUT_DIR/<name>.col.json (the COLLIDER: a watertight skin of the same car — glass
solidified, voxel-remeshed at COL_VOXEL, decimated to COL_TRIS — as a triangle soup in Godot coordinates, x right, y up,
nose −z; the game makes one shared ConcavePolygonShape3D per model from it). ★ The skin is a HOLLOW shell — after a rebuild
run tools/city_cars/car_core.py OUT_DIR (tools_venv) to add each car's solid core back (carhole-1105: the hole audit's H2).
THE INTERIOR (Zeke 11-04 "headrests and the top of the wheel poke through a flat grey slab"): comrade1280's passenger pack
has NO interior — a flat body-coloured slab at the window sill with headrest + wheel stubs on it, and an empty floor under
it. For those cars (SPECS interior="slab") the slab and everything on it is cut out (faces under the roof/glass — an upward
ray from them hits glass or the roof — inside the pillars) and a simple own-made cabin is built in its place: carpet,
door cards, dash, a steering wheel on the driver's (left) side, two front seats, a rear bench, a parcel shelf.
Materials are renamed by ROLE so the game can find them: <name>_paint (the dominant body material — the Kowloon tint goes
on it only), *_glass (see-through), car_seat / car_trim (the new cabin)."""
import math
import os
import sys
import json

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

CARS = "/data/iris_assets/cars"
# name: (slug, pack group or None, yaw rule, true length m (None = keep), interior)   — slug/group/yaw/length as build_cars.py
SPECS = {
    "sports":     ("sf_sports_car", None, 180.0, 4.63, ""),
    "police_suv": ("sf_police_suv", None, 180.0, 5.05, ""),
    "charger":    ("sf_police_charger", None, "flip", 5.10, ""),
    "taxi":       ("sf_civil_pack", "taxi", "pack", None, "slab"),
    "sedan":      ("sf_passenger_pack", "Sedan Body", "packflip", None, "slab"),
    "hatchback":  ("sf_passenger_pack", "Hatchback Body", "packflip", None, "slab"),
    "suv":        ("sf_passenger_pack", "SUV Body", "packflip", None, "slab"),
    "pickup":     ("sf_passenger_pack", "Pickup Body", "packflip", None, "slab"),
    "boxtruck":   ("sf_box_truck", None, "auto", None, ""),
}
TRI_BUDGET = 60000          ## the dense scans only (the rest are 5-30k as made)
MAX_TEX = 1024
COL_VOXEL = 0.015           ## m
COL_TRIS = 20000


def meshes_under(o):
    r = [o] if o.type == "MESH" else []
    for c in o.children:
        r += meshes_under(c)
    return r


def bbox(objs):
    pts = np.array([list(o.matrix_world @ Vector(c)) for o in objs for c in o.bound_box])
    return pts.min(0), pts.max(0)


def select(name):
    """(src mesh objects, yaw) — exactly build_cars.load's choice"""
    slug, group, yaw, true_len, _ = SPECS[name]
    before = set(bpy.data.objects.keys())
    bpy.ops.import_scene.gltf(filepath=os.path.join(CARS, slug, "model.glb"))
    new = [bpy.data.objects[n] for n in set(bpy.data.objects.keys()) - before]
    bpy.context.view_layer.update()
    if group:
        node = next(o for o in new if o.name.split(".")[0] == group or o.name == group)
        src = meshes_under(node)
        a, b = bbox(src)
        c = (a + b) / 2
        if slug == "sf_passenger_pack":
            ang = math.atan2(c[1], c[0])
            rad = Vector((math.cos(ang), math.sin(ang), 0)); tan = Vector((-rad.y, rad.x, 0))
            half_l = max(b[0] - a[0], b[1] - a[1]) / 2 + 0.2
            for o in new:
                if o.type == "MESH" and o.name.startswith("Wheel") and o not in src:
                    wa, wb = bbox([o]); d = Vector(((wa + wb) / 2).tolist()) - Vector(c.tolist())
                    if abs(d.dot(rad)) < half_l and abs(d.dot(tan)) < 1.3:
                        src.append(o)
        yaw_r = math.pi / 2 - math.atan2(c[1], c[0])
        if yaw == "packflip":
            yaw_r += math.pi
    else:
        src = [o for o in new if o.type == "MESH"]
        a, b = bbox(src)
        c = (a + b) / 2
        if yaw in ("flip", "auto"):
            yaw_r = (0.0 if (b[1] - a[1]) >= (b[0] - a[0]) else math.pi / 2) + (math.pi if yaw == "flip" else 0.0)
        else:
            yaw_r = math.radians(yaw)
    return new, src, Matrix.Rotation(yaw_r, 4, "Z") @ Matrix.Translation(Vector((-c[0], -c[1], 0.0))), true_len


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def is_glass(m):
    """see-through: blended with a low alpha, or named glass (not the box truck's opaque "Lights_and_Glass" lamp atlas)"""
    if m is None or not m.use_nodes:
        return False
    n = m.name.lower()
    bsdf = next((x for x in m.node_tree.nodes if x.type == "BSDF_PRINCIPLED"), None)
    a = float(bsdf.inputs["Alpha"].default_value) if bsdf is not None else 1.0
    blended = getattr(m, "surface_render_method", "") == "BLENDED"
    if "light" in n and not ("transp" in n or "transperent" in n):
        return False
    return a < 0.6 or ("glass" in n or "vitre" in n or "transp" in n) and (blended or a < 0.99 or "glass" in n)


def new_mat(name, rgb, rough):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = 0.0
    return m


def build(name):
    new, src, X, true_len = select(name)
    keep = []
    for o in src:
        if o.type != "MESH" or len(o.data.vertices) == 0:
            continue
        me = o.data.copy(); me.transform(X @ o.matrix_world)
        o.data = me; o.parent = None; o.matrix_world = Matrix.Identity(4)
        keep.append(o)
    for o in list(bpy.data.objects):
        if o not in keep:
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in keep:
        o.select_set(True)
    bpy.context.view_layer.objects.active = keep[0]
    if len(keep) > 1:
        bpy.ops.object.join()
    ob = keep[0]; ob.name = "car_" + name; me = ob.data; me.name = "car_" + name
    src_tris = tris_of(me)
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    lo, hi = co.min(0), co.max(0)
    k = (true_len / float(hi[1] - lo[1])) if true_len else 1.0
    me.transform(Matrix.Scale(k, 4))
    lo, hi = lo * k, hi * k
    me.transform(Matrix.Translation(Vector((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2]))))
    report = {"name": name, "src_tris": src_tris}
    if SPECS[name][4] == "slab":
        report["interior"] = fix_interior(ob)
    cur = tris_of(me)
    if cur > TRI_BUDGET:
        mod = ob.modifiers.new("dec", "DECIMATE"); mod.decimate_type = "COLLAPSE"; mod.ratio = TRI_BUDGET / cur
        mod.use_collapse_triangulate = True
        with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
    report["tris"] = tris_of(me)
    roles(ob, name)
    report["merged_flat"] = merge_flat(ob, name)
    for img in bpy.data.images:
        w, h = img.size
        if max(w, h) > MAX_TEX:
            s = MAX_TEX / max(w, h); img.scale(max(1, int(w * s)), max(1, int(h * s))); img.pack()
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    report["dims_LWH"] = [round(float(x), 3) for x in (np.ptp(co[:, 1]), np.ptp(co[:, 0]), np.ptp(co[:, 2]))]
    report["materials"] = [m.name for m in me.materials if m]
    return ob, report


def roles(ob, name):
    """rename materials by role: glass → <name>_glass*, the dominant opaque body material → <name>_paint"""
    me = ob.data
    area = {}
    for p in me.polygons:
        area[p.material_index] = area.get(p.material_index, 0.0) + p.area
    best, ba = -1, 0.0
    for i, m in enumerate(me.materials):
        if m is None or m.name.startswith("car_"):
            continue
        if is_glass(m):
            m.name = "%s_glass_%d" % (name, i)
            continue
        if area.get(i, 0.0) > ba:
            best, ba = i, area.get(i, 0.0)
    if best >= 0:
        me.materials[best].name = name + "_paint"


def flat_info(m):
    """an UNTEXTURED opaque material → (linear rgb, metallic, roughness); None if textured / glass / emissive / paint"""
    if m is None or not m.use_nodes or is_glass(m) or m.name.endswith("_paint"):
        return None
    b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if b is None or any(b.inputs[k].is_linked for k in ("Base Color", "Metallic", "Roughness", "Alpha")):
        return None
    es = b.inputs.get("Emission Strength"); ec = b.inputs.get("Emission Color")
    if es is not None and ec is not None and (ec.is_linked or es.default_value > 0.01 and max(ec.default_value[:3]) > 0.05):
        return None
    return (tuple(b.inputs["Base Color"].default_value[:3]), float(b.inputs["Metallic"].default_value), float(b.inputs["Roughness"].default_value))


def merge_flat(ob, name):
    """DRAW CALLS: one surface per material, and the dense scans have 13-35 (the Charger 35 — a precinct row of them near
    you was hundreds of draws). Every untextured opaque material → ONE of ≤ 4 shared "flat" materials (metal or not ×
    glossy or not) with its colour moved into the vertex colour (car_hd_import.gd turns vertex_color_use_as_albedo on)."""
    me = ob.data
    info = [flat_info(m) for m in me.materials]
    if sum(1 for i in info if i) < 2:
        return 0
    groups = {}
    for i, inf in enumerate(info):
        if inf:
            groups.setdefault(("m" if inf[1] >= 0.5 else "d") + ("g" if inf[2] < 0.45 else "r"), []).append(i)
    col = me.color_attributes.get("Col") or me.color_attributes.new("Col", "FLOAT_COLOR", "CORNER")
    data = np.ones(len(me.loops) * 4, np.float32).reshape(-1, 4)
    remap = {}
    for key, idxs in groups.items():
        mi = [info[i] for i in idxs]
        m = new_mat("%s_flat_%s" % (name, key), (1, 1, 1), float(np.mean([x[2] for x in mi])))
        b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Metallic"].default_value = float(np.mean([x[1] for x in mi]))
        me.materials.append(m)
        for i in idxs:
            remap[i] = len(me.materials) - 1
    for p in me.polygons:
        inf = info[p.material_index]
        if inf:
            for li in p.loop_indices:
                data[li, :3] = inf[0]
            p.material_index = remap[p.material_index]
    col.data.foreach_set("color", data.ravel())
    me.color_attributes.active_color = col
    # drop the now-unused slots
    used = sorted({p.material_index for p in me.polygons})
    old = list(me.materials); new_ix = {o: n for n, o in enumerate(used)}
    pidx = np.array([new_ix[p.material_index] for p in me.polygons], np.int32)
    me.materials.clear()
    for o in used:
        me.materials.append(old[o])
    me.polygons.foreach_set("material_index", pidx)
    return sum(len(v) for v in groups.values())


def fix_interior(ob):
    """cut the pack's sill-height slab + its stubs, build a cabin. → a small report"""
    me = ob.data
    bm = bmesh.new(); bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    glass_ix = {i for i, m in enumerate(me.materials) if is_glass(m)}
    H = max(v.co.z for v in bm.verts)
    bvh = BVHTree.FromBMesh(bm)
    roof = [f for f in bm.faces if f.normal.z > 0.8 and f.calc_center_median().z > 0.85 * H and f.material_index not in glass_ix]
    ry0 = min(f.calc_center_median().y for f in roof); ry1 = max(f.calc_center_median().y for f in roof)
    rx = max(abs(v.co.x) for f in roof for v in f.verts)

    def covered(p):           # an upward ray from p hits glass or the roof (it's INSIDE the cabin, not the hood/boot)
        hit = bvh.ray_cast(p + Vector((0, 0, 0.004)), Vector((0, 0, 1)), 3.0)
        if hit[0] is None:
            return False
        f = bm.faces[hit[2]]
        return f.material_index in glass_ix or hit[0].z > 0.82 * H

    slab = [f for f in bm.faces if f.normal.z > 0.9 and 0.40 * H < f.calc_center_median().z < 0.80 * H
            and abs(f.calc_center_median().x) < rx and f.material_index not in glass_ix and covered(f.calc_center_median())]
    if not slab:
        bm.free(); return {"slab": 0}
    zs = sorted(f.calc_center_median().z for f in slab)
    sz = zs[len(zs) // 2]                                 # the slab's height (median: stubs sit on it)
    sy0 = min(v.co.y for f in slab for v in f.verts); sy1 = max(v.co.y for f in slab for v in f.verts)
    inner = rx - 0.06
    # everything above the slab inside the pillars that is roofed over: the slab itself, headrest + wheel stubs
    dead = set(slab)
    for f in bm.faces:
        c = f.calc_center_median()
        if f in dead or f.material_index in glass_ix:
            continue
        if c.z > sz - 0.02 and c.z < 0.86 * H and abs(c.x) < inner - 0.02 and sy0 - 0.02 < c.y < sy1 + 0.02 and covered(c):
            dead.add(f)
    area = sum(f.calc_area() for f in slab)
    bmesh.ops.delete(bm, geom=list(dead), context="FACES")
    # (vehicles-1105b) what the cut leaves behind: a stub whose side faces straddled the sill (centre below it) stays as a
    # loose dark shard in the cabin — any connected piece now lying wholly INSIDE the cabin box is a leftover, not the body
    bm.faces.ensure_lookup_table()
    seen = set(); shards = []
    for f0 in bm.faces:
        if f0 in seen or f0.material_index in glass_ix:
            continue
        comp = []; stack = [f0]; seen.add(f0)
        while stack:
            f = stack.pop(); comp.append(f)
            for e in f.edges:
                for g in e.link_faces:
                    if g not in seen and g.material_index not in glass_ix:
                        seen.add(g); stack.append(g)
        vs = {v for f in comp for v in f.verts}
        if all(abs(v.co.x) < inner + 0.01 and sy0 - 0.05 < v.co.y < sy1 + 0.05 and sz - 0.35 < v.co.z < 0.9 * H for v in vs):
            shards.extend(comp)
    if shards:
        bmesh.ops.delete(bm, geom=shards, context="FACES")
    n_dead = len(dead) + len(shards)
    # the floor under it (an empty tub): the first thing a downward ray from the cabin's centre meets
    bvh = BVHTree.FromBMesh(bm)
    hit = bvh.ray_cast(Vector((0.0, (sy0 + sy1) / 2, sz - 0.01)), Vector((0, 0, -1)), 3.0)
    zf = hit[0].z if hit[0] is not None else sz - 0.5
    zf = min(zf, sz - 0.3)
    roof_in = 0.95 * H
    seat_m = new_mat("car_seat", (0.045, 0.045, 0.05), 0.92)
    trim_m = new_mat("car_trim", (0.02, 0.02, 0.022), 0.55)
    me.materials.append(seat_m); me.materials.append(trim_m)
    S = len(me.materials) - 2; T = len(me.materials) - 1

    def box(cx, cy, cz, sx, sy, szz, mi, tilt=0.0):
        r = bmesh.ops.create_cube(bm, size=1.0)
        M = Matrix.Translation((cx, cy, cz)) @ Matrix.Rotation(tilt, 4, "X") @ Matrix.Diagonal((sx, sy, szz, 1.0))
        bmesh.ops.transform(bm, matrix=M, verts=r["verts"])
        for f in {f for v in r["verts"] for f in v.link_faces}:
            f.material_index = mi; f.smooth = False

    def torus(c, n, R, r, mi, seg=20, rs=6):
        n = n.normalized(); u = n.orthogonal().normalized(); w = n.cross(u)
        ring = []
        for i in range(seg):
            a = math.tau * i / seg; d = u * math.cos(a) + w * math.sin(a)
            ring.append([bm.verts.new(c + d * (R + r * math.cos(math.tau * j / rs)) + n * (r * math.sin(math.tau * j / rs))) for j in range(rs)])
        for i in range(seg):
            for j in range(rs):
                f = bm.faces.new((ring[i][j], ring[(i + 1) % seg][j], ring[(i + 1) % seg][(j + 1) % rs], ring[i][(j + 1) % rs]))
                f.material_index = mi; f.smooth = True

    L = sy1 - sy0; W = 2 * inner
    box(0, (sy0 + sy1) / 2, zf + 0.012, W, L, 0.02, S)                                       # carpet
    for s in (-1, 1):                                                                         # door cards
        box(s * (inner - 0.02), (sy0 + sy1) / 2, (zf + sz) / 2, 0.04, L, sz - zf, T)
    dash_d = min(0.5, L * 0.22)
    box(0, sy1 - dash_d / 2, sz - 0.12, W, dash_d, 0.26, T)                                  # dash
    y_fs = sy1 - dash_d - 0.55                                                                # front seats' cushion centre
    seat_top = zf + min(0.32, (sz - zf) * 0.6)

    def ceil_at(y0, y1):      # (vehicles-1105b) the lowest roof/glass over a seat row (the roofline drops toward the back
        lo = roof_in          # window: a rear headrest built to the front's height went through the roof)
        for xx in (-inner * 0.75, -inner * 0.25, inner * 0.25, inner * 0.75):
            for k in range(5):
                h = bvh.ray_cast(Vector((xx, y0 + (y1 - y0) * k / 4, sz + 0.02)), Vector((0, 0, 1)), 3.0)
                if h[0] is not None:
                    lo = min(lo, h[0].z)
        return lo
    # a headrest's top (tilted) sits ~0.17 above back_top; keep 4 cm under the ceiling
    back_top = min(seat_top + 0.62, roof_in - 0.1, ceil_at(y_fs - 0.5, y_fs - 0.2) - 0.21)
    for s in (-1, 1):
        x = s * inner * 0.5
        box(x, y_fs, seat_top - 0.07, 0.5, 0.5, 0.14, S)                                     # cushion
        box(x, y_fs - 0.29, (seat_top + back_top) / 2 - 0.02, 0.5, 0.12, back_top - seat_top, S, tilt=-0.2)
        box(x, y_fs - 0.34, back_top + 0.06, 0.26, 0.1, 0.18, S, tilt=-0.2)                  # headrest
        box(x, y_fs, (zf + seat_top - 0.14) / 2, 0.4, 0.4, max(0.02, seat_top - 0.14 - zf), T)   # base
    box(0, y_fs + 0.05, zf + 0.16, 0.2, 0.7, 0.3, T)                                          # console
    sw_c = Vector((-inner * 0.5, sy1 - dash_d - 0.12, sz + 0.02))                              # LHD: driver on the left
    torus(sw_c, Vector((0, -1, 0.55)), 0.17, 0.018, T)
    box(sw_c.x, sw_c.y + 0.16, sw_c.z - 0.06, 0.06, 0.32, 0.06, T, tilt=0.5)                 # column
    y_rb = y_fs - max(0.8, min(0.92, (y_fs - sy0) - 0.32))   # (a crew cab's rear bench is tighter)
    rear = y_rb - 0.3 > sy0 - 0.12
    if rear:
        back_top = min(back_top, ceil_at(y_rb - 0.5, y_rb - 0.2) - 0.19)
        box(0, y_rb, seat_top - 0.06, W - 0.1, 0.48, 0.16, S)                                 # rear bench
        box(0, y_rb - 0.29, (seat_top + back_top) / 2 - 0.04, W - 0.1, 0.12, back_top - seat_top - 0.04, S, tilt=-0.22)
        for s in (-1, 1):
            box(s * inner * 0.5, y_rb - 0.34, back_top + 0.02, 0.26, 0.1, 0.16, S, tilt=-0.22)
        box(0, y_rb, (zf + seat_top - 0.14) / 2, W - 0.1, 0.44, max(0.02, seat_top - 0.14 - zf), T)
    back_y = (y_rb - 0.4) if rear else (y_fs - 0.42)
    if back_y > sy0 + 0.05:
        box(0, (sy0 + back_y) / 2, sz - 0.01, W, back_y - sy0, 0.02, T)                       # parcel shelf / cargo cover
    bm.to_mesh(me); bm.free()
    return {"slab_faces": len(slab), "slab_m2": round(area, 3), "cut_faces": n_dead, "sill_z": round(sz, 3), "floor_z": round(zf, 3),
            "cabin_y": [round(sy0, 3), round(sy1, 3)], "rear_seat": rear}


def collider(ob, name, out):
    """a watertight skin of the car → triangle soup (Godot coords) for ConcavePolygonShape3D"""
    c = ob.copy(); c.data = ob.data.copy(); bpy.context.scene.collection.objects.link(c)
    for m in list(c.modifiers):
        c.modifiers.remove(m)
    sol = c.modifiers.new("sol", "SOLIDIFY"); sol.thickness = 0.04; sol.offset = -1.0   # (inward: the outer skin stays where it is drawn)
    with bpy.context.temp_override(object=c, active_object=c, selected_objects=[c]):
        bpy.ops.object.modifier_apply(modifier=sol.name)
    c.data.remesh_voxel_size = COL_VOXEL
    with bpy.context.temp_override(object=c, active_object=c, selected_objects=[c]):
        bpy.ops.object.voxel_remesh()
    cur = tris_of(c.data)
    if cur > COL_TRIS:
        mod = c.modifiers.new("dec", "DECIMATE"); mod.decimate_type = "COLLAPSE"; mod.ratio = COL_TRIS / cur
        mod.use_collapse_triangulate = True
        with bpy.context.temp_override(object=c, active_object=c, selected_objects=[c]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
    bm = bmesh.new(); bm.from_mesh(c.data); bmesh.ops.triangulate(bm, faces=bm.faces)
    soup = []
    for f in bm.faces:
        for v in f.verts:                                    # Blender (x, y fwd, z up) → Godot (x, z, −y); winding kept
            soup += [round(v.co.x, 4), round(v.co.z, 4), round(-v.co.y, 4)]
    n = len(bm.faces); bm.free()
    bpy.data.objects.remove(c, do_unlink=True)
    json.dump({"v": 1, "voxel_m": COL_VOXEL, "tris": n, "faces": soup}, open(os.path.join(out, name + ".col.json"), "w"))
    return n


def main():
    argv = sys.argv[sys.argv.index("--") + 1:]
    out = argv[0]; names = argv[1:] or list(SPECS)
    os.makedirs(out, exist_ok=True)
    rows = []
    for name in names:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        ob, rep = build(name)
        rep["col_tris"] = collider(ob, name, out)
        for o in list(bpy.context.scene.objects):
            o.select_set(o == ob)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.export_scene.gltf(filepath=os.path.join(out, name + ".glb"), export_format="GLB", use_selection=True,
                                  export_apply=True, export_yup=True, export_image_format="AUTO",
                                  export_vertex_color="ACTIVE", export_all_vertex_colors=False)
        print("[carshd]", json.dumps(rep), flush=True)
        rows.append(rep)
    json.dump(rows, open(os.path.join(out, "cars_hd_built.json"), "w"), indent=1)


if __name__ == "__main__":
    main()
