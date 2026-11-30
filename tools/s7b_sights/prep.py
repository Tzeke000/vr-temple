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
for o in list(bpy.data.objects):
    if o.type != "MESH": continue
    o.data = o.data.copy(); o.data.transform(o.matrix_world); o.parent = None; o.matrix_world = mathutils.Matrix()
for o in list(bpy.data.objects):
    if o.type != "MESH": bpy.data.objects.remove(o, do_unlink=True)
def G(v): return mathutils.Vector((v.x, v.z, -v.y))           # blender → Godot
def B(g): return mathutils.Vector((g[0], -g[2], g[1]))
AX = {"X": "X", "Y": "Z", "Z": "Y"}
M = mathutils.Matrix()
for ax, deg in C.get("rot", []):
    M = mathutils.Matrix.Rotation(math.radians(-deg if ax == "Z" else deg), 4, AX[ax]) @ M
for o in bpy.data.objects: o.data.transform(M)
def bounds(objs):
    P = [G(v.co) for o in objs for v in o.data.vertices]
    return mathutils.Vector([min(p[i] for p in P) for i in range(3)]), mathutils.Vector([max(p[i] for p in P) for i in range(3)])
lens = [o for o in bpy.data.objects if any(s in o.name for s in C.get("lens", []))]
body = [o for o in bpy.data.objects if o not in lens]
mn, mx = bounds(body)
s = float(C["length_m"]) / (mx.z - mn.z)
org = mathutils.Vector(((mn.x + mx.x) * 0.5, mn.y, (mn.z + mx.z) * 0.5))      # bottom of the clamp, centred
if "org_x" in C: org.x = float(C["org_x"])
T = mathutils.Matrix.Scale(s, 4) @ mathutils.Matrix.Translation(-B(org))
for o in bpy.data.objects: o.data.transform(T)
if lens:
    lm, lx = bounds(lens)
    lc = (lm + lx) * 0.5; lr = min(lx.x - lm.x, lx.y - lm.y) * 0.5
    if C.get("center_lens_x", True):             # the clamp sits under the optical axis (a battery cap / knob on one side skews the bounds)
        for o in bpy.data.objects: o.data.transform(mathutils.Matrix.Translation(B((-lc.x, 0, 0))))
        lc.x = 0.0
    print("LENS %.4f %.4f %.4f %.4f  size %.4f %.4f" % (lc.x, lc.y, lc.z, lr, lx.x - lm.x, lx.y - lm.y))
    for o in lens: bpy.data.objects.remove(o, do_unlink=True)
mn, mx = bounds(list(bpy.data.objects))
print("BOUNDS %.4f %.4f %.4f  %.4f %.4f %.4f" % (mn.x, mn.y, mn.z, mx.x, mx.y, mx.z))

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
