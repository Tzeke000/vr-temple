# (attach9c-1124, DK-9B round 2) + keep (object-name substrings: keep ONLY these — one item out of a SET), head_scale [frac, k] (a
# FLOODLIGHT variant: the front `frac` of the length widened k x round the lens axis — honestly our edit), add_mount [z0, z1, h, w] (a
# procedural rail clamp under a handheld light that has none — our own geometry), recolor (base colour override → sci-fi trims).
# (attach9b-1124, DK-9B attachments) a copy of tools/s7b_sights/prep.py, extended for rail attachments: keep_box (extract ONE part of a
# bigger model), max_mats (merge colour-only materials -> <= N surfaces = draws), GLASS per end (a scope's eyepiece + objective), emit
# (the laser/light lens object: its centre = the beam/light origin, printed as EMIT). Original header:
# (s7b-1116, list 7B) turn a downloaded Sketchfab CC-BY gun SIGHT (assets_in/sf_sights_7b/<slug>/model.glb) into a game sight
# in the SIGHT frame (Godot: the optical axis −Z = toward the target, up +Y, metres; ORIGIN = the bottom of the rail clamp, centred
# — the point that sits ON the rail's top line):
#   blender -b --factory-startup --python-exit-code 1 -P prep.py -- sights.json KIND SRC.glb OUT.glb [look PNGDIR]
# Config per kind (sights.json next to me): drop (object-name substrings to delete), lens (object-name substrings = the glass —
# deleted: the game draws its own reticle glass there; their bounds give the lens centre + radius), rot ([[axis, deg], …] Godot
# axes, in order), length_m (the real length along the optical axis — the model is scaled to it), faces (decimate target),
# tex (max px, ≤ 1024), blank_at ([[view, fx, fy, half_u, half_v], …] — see below: the brand LOGO TEXT is painted over; we name
# these sights generically and credit only the authors), center_lens_x (default true).
# Prints LENS x y z r (sight frame) + BOUNDS for sights.json/gun_sight.gd. "look" = 3 views (side / shooter's / top) as PNGs.
import bpy, bmesh, sys, math, mathutils, json, os
argv = sys.argv[sys.argv.index("--") + 1:]
CFG, KIND, SRC, OUT = argv[0], argv[1], argv[2], argv[3]
LOOK = argv[5] if len(argv) > 5 and argv[4] == "look" else ""
C = json.load(open(CFG))[KIND]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
bpy.context.view_layer.update()
for o in list(bpy.data.objects):
    if o.type == "MESH" and any(d in o.name for d in C.get("drop", [])): bpy.data.objects.remove(o, do_unlink=True)
if C.get("keep"):
    for o in list(bpy.data.objects):
        if o.type == "MESH" and not any(d in o.name for d in C["keep"]): bpy.data.objects.remove(o, do_unlink=True)
for o in list(bpy.data.objects):
    if o.type != "MESH": continue
    o.data = o.data.copy(); o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
def G(v): return mathutils.Vector((v.x, v.z, -v.y))           # blender → Godot
if "keep_box" in C:      # [[x0,y0,z0],[x1,y1,z1]] in BLENDER source coords: delete every face with a vertex outside (extract one part)
    lo_k, hi_k = mathutils.Vector(C["keep_box"][0]), mathutils.Vector(C["keep_box"][1])
    for o in list(bpy.data.objects):
        if o.type != "MESH": continue
        bm = bmesh.new(); bm.from_mesh(o.data)
        bad = [f for f in bm.faces if any(not all(lo_k[i] <= v.co[i] <= hi_k[i] for i in range(3)) for v in f.verts)]
        bmesh.ops.delete(bm, geom=bad, context="FACES"); bm.to_mesh(o.data); bm.free()
        if len(o.data.polygons) == 0: bpy.data.objects.remove(o, do_unlink=True)
def B(g): return mathutils.Vector((g[0], -g[2], g[1]))
AX = {"X": "X", "Y": "Z", "Z": "Y"}
M = mathutils.Matrix()
for ax, deg in C.get("rot", []):
    M = mathutils.Matrix.Rotation(math.radians(-deg if ax == "Z" else deg), 4, AX[ax]) @ M
for o in bpy.data.objects: o.data.transform(M)
if C.get("align_emit"):   # (attach9c) a model YAWED in its file: turn it about Y so its emitter's outward normal points −Z (the rail axis)
    eo = [o for o in bpy.data.objects if any(x in o.name for x in C.get("emit", []))]
    P = [G(v.co) for o in bpy.data.objects for v in o.data.vertices]; bc = sum(P, mathutils.Vector()) / len(P)
    ec = sum((G(v.co) for o in eo for v in o.data.vertices), mathutils.Vector()) / max(1, sum(len(o.data.vertices) for o in eo))
    nn = mathutils.Vector()
    for o in eo:
        for f in o.data.polygons:
            n = G(f.normal)
            if n.dot(ec - bc) > 0: nn += n * f.area
    ang = math.atan2(-nn.x, -nn.z)        # yaw that takes (nn.x, nn.z) onto (0, -1)
    Ry = mathutils.Matrix.Rotation(math.pi - ang, 4, "Z")      # Godot Y = Blender Z (checked on the LS321 look: −ang alone put the lens at the REAR)
    for o in bpy.data.objects: o.data.transform(Ry)
    n2 = mathutils.Vector()
    for o in eo:
        for f in o.data.polygons:
            n = G(f.normal)
            if n.dot(ec - bc) > 0: n2 += n * f.area
    print("ALIGN yaw %.1f deg  emitter normal before %s after %s" % (math.degrees(ang), tuple(round(x, 3) for x in nn.normalized()), tuple(round(x, 3) for x in n2.normalized())))
if C.get("align_clamp"):   # (attach9c) a model YAWED a few degrees in its file: the long axis (PCA in x-z) of its bottom slab (the clamp) onto Z
    P = [G(v.co) for o in bpy.data.objects for v in o.data.vertices]; y0 = min(p.y for p in P); yh = y0 + (max(p.y for p in P) - y0) * 0.12
    Q = [p for p in P if p.y <= yh]; mx_ = sum(p.x for p in Q) / len(Q); mz_ = sum(p.z for p in Q) / len(Q)
    sxx = sum((p.x - mx_) ** 2 for p in Q); szz = sum((p.z - mz_) ** 2 for p in Q); sxz = sum((p.x - mx_) * (p.z - mz_) for p in Q)
    th = 0.5 * math.atan2(2 * sxz, szz - sxx)          # the angle of the major axis from +Z toward +X
    if abs(th) > math.radians(45): th -= math.copysign(math.radians(90), th)
    for o in bpy.data.objects: o.data.transform(mathutils.Matrix.Rotation(-th, 4, "Z"))   # (the Kingslayer look: +th widened it)
    P2 = [G(v.co) for o in bpy.data.objects for v in o.data.vertices if G(v.co).y <= yh]
    print("ALIGNCLAMP yaw %.2f deg  clamp x-width before %.4f after %.4f" % (math.degrees(th), max(p.x for p in Q) - min(p.x for p in Q), max(p.x for p in P2) - min(p.x for p in P2)))
if "head_scale" in C:     # (attach9c) FLOOD variant: widen the head (front = min Godot z) round its axis, ramped over the front frac
    fr, kk = float(C["head_scale"][0]), float(C["head_scale"][1])
    P = [G(v.co) for o in bpy.data.objects for v in o.data.vertices]
    z0 = min(p.z for p in P); z1 = max(p.z for p in P); zc = z0 + (z1 - z0) * fr
    fp = [p for p in P if p.z <= z0 + 0.02 * (z1 - z0)]
    cx = (min(p.x for p in fp) + max(p.x for p in fp)) * 0.5; cy = (min(p.y for p in fp) + max(p.y for p in fp)) * 0.5
    for o in bpy.data.objects:
        for v in o.data.vertices:
            g = G(v.co)
            if g.z < zc:
                t = min(1.0, (zc - g.z) / max(1e-9, (zc - z0) * 0.6)); f = 1.0 + (kk - 1.0) * t
                g = mathutils.Vector((cx + (g.x - cx) * f, cy + (g.y - cy) * f, g.z)); v.co = B(g)
    print("HEAD x%.2f over the front %.0f%%" % (kk, fr * 100))
def bounds(objs):
    P = [G(v.co) for o in objs for v in o.data.vertices]
    return mathutils.Vector([min(p[i] for p in P) for i in range(3)]), mathutils.Vector([max(p[i] for p in P) for i in range(3)])
lens = [o for o in bpy.data.objects if any(s in o.name or s in "|".join(m.name for m in o.data.materials if m) for s in C.get("lens", []))]
emit = [o for o in bpy.data.objects if any(s in o.name for s in C.get("emit", []))]
body = [o for o in bpy.data.objects if o not in lens]
mn, mx = bounds(body)
s = float(C["length_m"]) / (mx.z - mn.z)
org = mathutils.Vector(((mn.x + mx.x) * 0.5, mn.y, (mn.z + mx.z) * 0.5))      # bottom of the clamp, centred
if "org_x" in C: org.x = float(C["org_x"])
T = mathutils.Matrix.Scale(s, 4) @ mathutils.Matrix.Translation(-B(org))
for o in bpy.data.objects: o.data.transform(T)
if "add_mount" in C:     # (attach9c) a procedural rail clamp [z0, z1, h, w] (sight frame, metres) under a light that has none
    mz0, mz1, mh, mw = (float(x) for x in C["add_mount"])
    for o in bpy.data.objects: o.data.transform(mathutils.Matrix.Translation(B((0, mh, 0))))
    # the block reaches the body's underside OVER ITS OWN z-range (a torch's tube is thinner than its head: the head set the origin — 11-24
    # sheet: a 2 cm gap between the floodlight's clamp and its tube) + 4 mm into it
    yb = min([G(v.co).y for o in bpy.data.objects for v in o.data.vertices if mz0 <= G(v.co).z <= mz1 and abs(G(v.co).x) <= mw * 2] or [mh])
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts: v.co = B(mathutils.Vector(((v.co.x) * 2 * mw, (v.co.y + 0.5) * (yb + 0.004), mz0 + (v.co.z + 0.5) * (mz1 - mz0))))
    me = bpy.data.meshes.new("Mount"); bm.to_mesh(me); bm.free()
    mm = bpy.data.materials.new("mount_black"); mm.use_nodes = True
    mm.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.03, 0.03, 0.035, 1); mm.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 0.6
    me.materials.append(mm); mo = bpy.data.objects.new("Mount", me); bpy.context.scene.collection.objects.link(mo)
    body.append(mo); print("MOUNT added z %.3f..%.3f h %.3f (to the underside y %.4f) w %.3f" % (mz0, mz1, mh, yb, mw))
if C.get("clamp_origin"):   # (attach9c) the origin's z = the middle of the CLAMP (the vertices ≤ fit_h over the rail line), not of the body:
    # a detent IS the origin (rail_socket.detents; b9rails G7 rays it into a slot) — a clamp at one end left the origin hanging off it
    fh0 = float(C.get("fit_h", 0.004)); cz = [G(v.co).z for o in bpy.data.objects for v in o.data.vertices if G(v.co).y <= fh0]
    dz = (min(cz) + max(cz)) * 0.5
    for o in bpy.data.objects: o.data.transform(mathutils.Matrix.Translation(B((0, 0, -dz))))
    print("CLAMPORG z shift %.4f" % -dz)
if lens:
    lm, lx = bounds(lens)
    lc = (lm + lx) * 0.5; lr = min(lx.x - lm.x, lx.y - lm.y) * 0.5
    if C.get("center_lens_x", True):             # the clamp sits under the optical axis (a battery cap / knob on one side skews the bounds)
        for o in bpy.data.objects: o.data.transform(mathutils.Matrix.Translation(B((-lc.x, 0, 0))))
        lc.x = 0.0
    print("LENS %.4f %.4f %.4f %.4f  size %.4f %.4f" % (lc.x, lc.y, lc.z, lr, lx.x - lm.x, lx.y - lm.y))
    P = [G(v.co) for o in lens for v in o.data.vertices]; zm = (lm.z + lx.z) * 0.5
    for nm, sel in (("EYE", [p for p in P if p.z >= zm]), ("OBJ", [p for p in P if p.z < zm])):
        if sel:
            a = mathutils.Vector([min(p[i] for p in sel) for i in range(3)]); b = mathutils.Vector([max(p[i] for p in sel) for i in range(3)])
            c = (a + b) * 0.5; print("GLASS %s %.4f %.4f %.4f r %.4f  z %.4f..%.4f" % (nm, c.x, c.y, c.z, min(b.x - a.x, b.y - a.y) * 0.5, a.z, b.z))
    if not C.get("keep_glass", False):
        for o in lens: bpy.data.objects.remove(o, do_unlink=True)
if emit:
    em, ex = bounds(emit); print("EMIT %.4f %.4f %.4f  front z %.4f" % ((em.x + ex.x) * 0.5, (em.y + ex.y) * 0.5, (em.z + ex.z) * 0.5, em.z))
mn, mx = bounds(list(bpy.data.objects))
print("BOUNDS %.4f %.4f %.4f  %.4f %.4f %.4f" % (mn.x, mn.y, mn.z, mx.x, mx.y, mx.z))
# (attach9b) the FOOTPRINT + PARTS for kit/rail_fit.gd, measured on the mesh (sight frame):
#   FIT = the z-range of the mount (every vertex within fit_h of the rail line y 0 = the clamp that sits ON the rail)
#   PARTS = the body cut into `slabs` slabs along z, each slab's bounds (a conservative volume: the fit rule's "nothing of the gun inside me")
#   FRONT = the centre of the front face (vertices within 3 mm of the front end, inside the lens radius `front_r` of its centre) = the
#   beam / light origin when the model has no separate lens object
def surf_points(objs, step=0.004):   # every triangle sampled <= step apart (a long low-poly tube has vertices only at its ends)
    out = []
    for o in objs:
        me = o.data; me.calc_loop_triangles()
        for t in me.loop_triangles:
            a, b, c = (G(me.vertices[i].co) for i in t.vertices)
            n = max(1, int(max((a - b).length, (b - c).length, (c - a).length) / step) + 1)
            for i in range(n + 1):
                for j in range(n + 1 - i):
                    u, v = i / n, j / n; out.append(a + (b - a) * u + (c - a) * v)
    return out
ALLP = surf_points(list(bpy.data.objects))
fh = float(C.get("fit_h", 0.004)); fz = [p.z for p in ALLP if p.y <= fh]
print("FIT %.4f %.4f" % (min(fz), max(fz)))
ns = int(C.get("slabs", 6)); z0, z1 = mn.z, mx.z; parts = []
for i in range(ns):
    a, b = z0 + (z1 - z0) * i / ns, z0 + (z1 - z0) * (i + 1) / ns
    sel = [p for p in ALLP if a - 1e-6 <= p.z <= b + 1e-6]
    if sel: parts.append("[Vector3(%.4f, %.4f, %.4f), Vector3(%.4f, %.4f, %.4f)]" % (min(p.x for p in sel), min(p.y for p in sel), a, max(p.x for p in sel), max(p.y for p in sel), b))
print("PARTS [" + ", ".join(parts) + "]")
if "front_r" in C:
    fr = [p for p in ALLP if p.z <= mn.z + 0.003]
    cx, cy = C.get("front_c", [None, None])
    cx = cx if cx is not None else (min(p.x for p in fr) + max(p.x for p in fr)) * 0.5
    cy = cy if cy is not None else (min(p.y for p in fr) + max(p.y for p in fr)) * 0.5
    print("FRONT %.4f %.4f %.4f" % (cx, cy, mn.z))

# ── views (side = from +X, shooter = from +Z looking down the axis, top = from +Y): ortho, image right/up in Godot terms ──
VIEWS = {"side": ((1, 0, 0), (0, 0, -1), (0, 1, 0)), "shooter": ((0, 0, 1), (1, 0, 0), (0, 1, 0)), "top": ((0, 1, 0), (1, 0, 0), (0, 0, -1))}
EXT = max(mx - mn) * 1.25; CEN = (mn + mx) * 0.5
def view_ray(nm, fx, fy):
    d, r, u = (mathutils.Vector(v) for v in VIEWS[nm])
    o = CEN + d * 1.0 + r * (fx - 0.5) * EXT + u * (0.5 - fy) * EXT
    return B(o), B(-d)
# ── BRAND LOGOS: blank_at [[view, fx, fy, half_u, half_v], …] — a ray from that pixel of the look image → the face it hits →
#    its UV → that rect painted with its median colour in EVERY image of the face's material (colour, normal, roughness …) ──
def uv_at(o, poly, loc):
    me = o.data; vs = [me.vertices[i].co for i in poly.vertices]
    w = mathutils.interpolate.poly_3d_calc(vs, loc)
    uvl = me.uv_layers.active.data
    uv = mathutils.Vector((0.0, 0.0))
    for k, li in enumerate(poly.loop_indices): uv += uvl[li].uv * w[k]
    return uv
def mat_images(mat):
    return [n.image for n in (mat.node_tree.nodes if mat and mat.node_tree else []) if n.type == "TEX_IMAGE" and n.image]
dg = bpy.context.evaluated_depsgraph_get()
for (vw, fx, fy, hu, hv) in C.get("blank_at", []):
    org, dr = view_ray(vw, fx, fy)
    hit, loc, nrm, fi, ho, hm = bpy.context.scene.ray_cast(dg, org, dr)
    if not hit: print("BLANKMISS", vw, fx, fy); continue
    poly = ho.data.polygons[fi]; uv = uv_at(ho, poly, loc)
    mat = ho.data.materials[poly.material_index] if ho.data.materials else None
    for im in mat_images(mat):
        w, h = im.size
        if w == 0: continue
        px = list(im.pixels); nc = im.channels
        x0, x1 = max(0, int((uv.x - hu) * w)), min(w, int((uv.x + hu) * w)); y0, y1 = max(0, int((uv.y - hv) * h)), min(h, int((uv.y + hv) * h))
        # median of a ring just OUTSIDE the rect (the clean surface around the lettering)
        ring = [(x, y) for y in range(max(0, y0 - 4), min(h, y1 + 4)) for x in range(max(0, x0 - 4), min(w, x1 + 4)) if not (x0 <= x < x1 and y0 <= y < y1)]
        med = [sorted(px[(y * w + x) * nc + c] for (x, y) in ring)[len(ring) // 2] for c in range(min(3, nc))]
        for y in range(y0, y1):
            for x in range(x0, x1):
                k = (y * w + x) * nc
                for c in range(len(med)): px[k + c] = med[c]
        im.pixels = px; im.update(); print("BLANK", vw, fx, fy, "->", ho.name, im.name, "uv %.3f %.3f" % (uv.x, uv.y), (x0, y0, x1, y1))
# one mesh, decimated
bpy.ops.object.select_all(action="DESELECT")
for o in bpy.data.objects: o.select_set(True)
bpy.context.view_layer.objects.active = bpy.data.objects[0]
bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active; ob.name = "Sight"
nf = len(ob.data.polygons); tgt = int(C.get("faces", 3000))
if nf > tgt:
    md = ob.modifiers.new("dec", "DECIMATE"); md.ratio = tgt / nf
    bpy.ops.object.modifier_apply(modifier="dec")
print("FACES", nf, "->", len(ob.data.polygons))
# (attach9b) <= max_mats surfaces: colour-only materials merged by nearest base colour (k-means), textured ones kept
def base_col(m):
    if not (m and m.node_tree): return None
    for n in m.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            if n.inputs["Base Color"].is_linked: return None
            return mathutils.Vector(n.inputs["Base Color"].default_value[:3])
    return None
mats = list(ob.data.materials); nmax = int(C.get("max_mats", 3))
if C.get("keep_mats"):    # (attach9c) faces of every material NOT named here join the first one named (small textured parts: switch, screws)
    km = [i for i, m in enumerate(mats) if m and any(k == m.name for k in C["keep_mats"])]
    for p in ob.data.polygons:
        if p.material_index not in km: p.material_index = km[0]
    print("KEEPMATS", [mats[i].name for i in km])
if C.get("scifi"):        # (attach9c) SCI-FI SHELL: one white-polymer body + a gunmetal clamp — our restyle (the reticle colour is the sci-fi part)
    # (fix9cguns, Zeke VR 11-26 14:04 "weird BLUE line stuff … one shows PINK") the emissive trim (faces with |n.x| > 0.75 in a y band) lit
    # the holo's whole side panels violet and the dot's tube in cyan wedges + bevel slivers — centroid picks on long triangles can't make a
    # stripe. Dropped (a 4 mm band at |n.x| > 0.9 still left wedges, in-engine stills).
    wm = bpy.data.materials.new("scifi_shell"); wm.use_nodes = True; bs = wm.node_tree.nodes["Principled BSDF"]
    bs.inputs["Base Color"].default_value = (0.82, 0.85, 0.9, 1); bs.inputs["Metallic"].default_value = 0.25; bs.inputs["Roughness"].default_value = 0.32
    dk = bpy.data.materials.new("scifi_dark"); dk.use_nodes = True; bd = dk.node_tree.nodes["Principled BSDF"]
    bd.inputs["Base Color"].default_value = (0.05, 0.06, 0.08, 1); bd.inputs["Metallic"].default_value = 0.6; bd.inputs["Roughness"].default_value = 0.4
    ob.data.materials.clear(); ob.data.materials.append(wm); ob.data.materials.append(dk)
    for p in ob.data.polygons: p.material_index = 1 if G(p.center).y < 0.006 else 0   # the clamp stays gunmetal
    mats = list(ob.data.materials)
used = sorted(set(p.material_index for p in ob.data.polygons))
if len(used) > nmax:
    plain = [i for i in used if base_col(mats[i]) is not None]; tex = [i for i in used if i not in plain]
    k = max(1, nmax - len(tex))
    area = {i: sum(p.area for p in ob.data.polygons if p.material_index == i) for i in plain}
    cent = [base_col(mats[i]) for i in sorted(plain, key=lambda i: -area[i])[:k]]
    for _ in range(12):
        grp = {j: [] for j in range(len(cent))}
        for i in plain: grp[min(range(len(cent)), key=lambda j: (base_col(mats[i]) - cent[j]).length)].append(i)
        cent = [sum((base_col(mats[i]) * area[i] for i in g), mathutils.Vector()) / max(1e-9, sum(area[i] for i in g)) if g else cent[j] for j, g in grp.items()]
    remap = {}
    for j, g in grp.items():
        if not g: continue
        rep = max(g, key=lambda i: area[i])
        for n in mats[rep].node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED": n.inputs["Base Color"].default_value = (cent[j].x, cent[j].y, cent[j].z, 1.0)
        for i in g: remap[i] = rep
    for p in ob.data.polygons: p.material_index = remap.get(p.material_index, p.material_index)
    print("MATS", len(used), "->", len(set(p.material_index for p in ob.data.polygons)))
# drop unused slots
keep = sorted(set(p.material_index for p in ob.data.polygons)); newi = {o: n for n, o in enumerate(keep)}
idx = [newi[p.material_index] for p in ob.data.polygons]; ml = [ob.data.materials[i] for i in keep]
ob.data.materials.clear()
for m in ml: ob.data.materials.append(m)
for p, i in zip(ob.data.polygons, idx): p.material_index = i
print("SURFACES", len(ml), [m.name for m in ml])
# textures: ≤ tex px, logo rects blanked
mx_px = int(C.get("tex", 1024))
for im in bpy.data.images:
    if im.size[0] == 0: continue
    if max(im.size) > mx_px:
        f = mx_px / max(im.size); im.scale(max(1, int(im.size[0] * f)), max(1, int(im.size[1] * f)))
os.makedirs(os.path.dirname(OUT) or ".", exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=False, export_image_format="JPEG", export_jpeg_quality=88)
print("WROTE", OUT, os.path.getsize(OUT))
if LOOK:
    os.makedirs(LOOK, exist_ok=True)
    sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"
    sc.display.shading.light = "STUDIO"; sc.render.resolution_x = sc.render.resolution_y = 300
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.55, 0.6, 0.65)
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.type = "ORTHO"; cam.data.ortho_scale = EXT; cam.data.clip_end = 10
    for nm, (d, r, u) in VIEWS.items():
        d, r, u = (B(mathutils.Vector(v)) for v in (d, r, u))
        cam.location = B(CEN) + d * 1.0
        cam.rotation_euler = mathutils.Matrix((r, u, d)).transposed().to_euler()
        sc.render.filepath = os.path.join(LOOK, "%s_%s.png" % (KIND, nm)); bpy.ops.render.render(write_still=True)
