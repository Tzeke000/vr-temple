"""FLYING CARS for Lumen (Zeke 11-01: "7 flying cars, each a different model"). Blender 5.2 headless, ONE job at a time:
    blender -b --factory-startup -P build_flycars.py -- sheet OUT.png [name ...]     orientation check (nose = red marker at +Y)
    blender -b --factory-startup -P build_flycars.py -- build OUT_DIR [name ...]     the game files

Per car: import the CC-BY GLB from downloads/flycars_1101/<slug>/ (fetched by lyric_scenes/lib/assets/fetch.py, licence
gate + SOURCE.json), drop junk (ground planes, lights, cameras, armatures/animation), join, NORMALISE (nose +Y = glTF −Z
= Godot forward, centred on x/y, belly at z 0, true length), then write:
  <name>.glb       NEAR: PBR materials + textures kept (≤ 1024 px), decimated to ≤ the budget (≤ 15k tris)
  <name>_far.glb   FAR: one vertex-colour surface (each face's base colour × its texture at the UV centroid, as the street
                   cars — world_objects/city_cars/build_cars.py), ~1.2k tris; the game swaps to it past FAR_FROM m
(flycars-1110: copied into the project repo at tools/flycars/ from world_objects/flycars/ (untracked) + Zeke's two models)
Sources + licences: project/props/flycars/SOURCES.md, CREDITS.txt ▸ FLYING CARS.
"""
import json
import math
import os
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector

SRC = "/data/projects/vr_iris/downloads/flycars_1101"
ZEKE = "/data/projects/vr_iris/assets_in/flying_cars_zeke"
# name: (slug, yaw deg that puts the nose on +Y AFTER the long axis is put on Y (0 or 180), true length m, near tri budget)
SPECS = {
    "skyliner":  ("hover_car_friedman", 180.0, 5.6, 14000),
    "airspeeder": ("airspeeder", 180.0, 4.6, 14000),
    "gullwing":  ("hovercar_merttetik", 180.0, 4.8, 13000),
    "atra":      ("atra", 180.0, 5.4, 14000),
    "glider":    ("a8_glider", 180.0, 5.2, 13500),
    "z32":       ("z32s", 180.0, 5.0, 12000),
    "raven":     ("hovercar_reizetsubou", 180.0, 4.9, 14000),
    "wedge":     ("cybercar_jfg", 180.0, 4.6, 3000),
    "davis":     ("futuristic_car_davis", 180.0, 5.0, 14000),
    "dylan":     ("scifi_car_dylan", 180.0, 5.0, 14000),
    # (flycars-1110, VR-230) ZEKE'S OWN MODELS (Meshy, 11-08): an absolute .glb path instead of a download slug; no SOURCE.json
    "firefighter": (ZEKE + "/flying_firefighter_ca.glb", 180.0, 7.0, 14000),
    "police":      (ZEKE + "/flying_police_car_god.glb", 180.0, 5.0, 14000),
}
ZEKE_SOURCE = {"name": None, "author": "Zeke (Tzeke000), modelled with Meshy", "licence": "own work (Zeke's, for Lumen)", "url": None}
FAR_TRIS = 1200


def srgb_to_lin(c):
    c = np.asarray(c, np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def tris_of(me):
    return sum(len(p.vertices) - 2 for p in me.polygons)


def wbbox(o):
    pts = np.array([list(o.matrix_world @ Vector(c)) for c in o.bound_box])
    return pts.min(0), pts.max(0)


def load(name):
    """import + clean + join + normalise → one mesh object with the original materials"""
    slug, yaw, true_len, _b = SPECS[name]
    if slug.endswith(".glb"): path = slug
    else:
        d = os.path.join(SRC, slug)
        path = os.path.join(d, next(f for f in sorted(os.listdir(d)) if f.endswith(".glb")))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    bpy.context.view_layer.update()
    for a in list(bpy.data.actions): bpy.data.actions.remove(a)
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH" and len(o.data.polygons) > 0]
    # junk: a ground / backdrop plane (flat and much bigger than the rest)
    sizes = {o: wbbox(o) for o in meshes}
    ext = sorted(float(np.max(b - a)) for a, b in sizes.values())
    med = ext[len(ext) // 2] if ext else 1.0
    keep = []
    for o in meshes:
        a, b = sizes[o]; s = b - a
        flat = s[2] < 0.02 * max(s[0], s[1])
        if flat and max(s[0], s[1]) > 3.0 * med and len(o.data.polygons) < 400:
            print("[fly] %s: drop ground-like %s %s" % (name, o.name, np.round(s, 2)), flush=True); continue
        if any(k in o.name.lower() for k in ("ground", "floor", "backdrop", "plane_bg", "shadow")):
            print("[fly] %s: drop %s" % (name, o.name), flush=True); continue
        keep.append(o)
    # bake world transforms into each mesh, then join
    for o in keep:
        me = o.data.copy(); me.transform(o.matrix_world); o.data = me
    new_objs = []
    for o in keep:
        n = bpy.data.objects.new(o.name + "_w", o.data); bpy.context.scene.collection.objects.link(n); new_objs.append(n)
    for o in list(bpy.context.scene.objects):
        if o not in new_objs: bpy.data.objects.remove(o, do_unlink=True)
    for o in new_objs: o.select_set(True)
    bpy.context.view_layer.objects.active = new_objs[0]
    if len(new_objs) > 1: bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active; ob.name = "fly_" + name; me = ob.data
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    lo, hi = co.min(0), co.max(0); c = (lo + hi) / 2
    yaw_r = (0.0 if (hi[1] - lo[1]) >= (hi[0] - lo[0]) else math.pi / 2) + math.radians(yaw)
    me.transform(Matrix.Rotation(yaw_r, 4, "Z") @ Matrix.Translation(Vector((-c[0], -c[1], 0.0))))
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    lo, hi = co.min(0), co.max(0)
    k = true_len / float(hi[1] - lo[1])
    me.transform(Matrix.Scale(k, 4)); lo, hi = lo * k, hi * k
    me.transform(Matrix.Translation(Vector((-(lo[0] + hi[0]) / 2, -(lo[1] + hi[1]) / 2, -lo[2]))))
    me.update()
    return ob


def dedupe_materials(ob):
    """identical glTF materials (same base colour/texture/metal/rough/alpha) → one slot (fewer draws in the game)"""
    me = ob.data
    def key(m):
        if m is None or not m.use_nodes: return ("none",)
        b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if b is None: return ("nob", m.name)
        imgs = tuple(sorted(n.image.name for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image))
        # (near-identical too: colours within 0.05, metal / rough within 0.1 — davis had 4 "black"s = 4 draws)
        q = {"Base Color": 0.05, "Metallic": 0.1, "Roughness": 0.1, "Alpha": 0.1, "Emission Strength": 0.25}
        f = lambda s: tuple(round(x / q[s]) for x in (b.inputs[s].default_value[:] if hasattr(b.inputs[s].default_value, "__len__") else [b.inputs[s].default_value]))
        return (imgs, f("Base Color"), f("Metallic"), f("Roughness"), f("Alpha"), f("Emission Strength"), m.blend_method if hasattr(m, "blend_method") else "")
    first = {}; remap = {}
    for i, m in enumerate(me.materials):
        k = key(m)
        if k not in first: first[k] = i
        remap[i] = first[k]
    if all(remap[i] == i for i in remap): return
    mi = np.empty(len(me.polygons), np.int32); me.polygons.foreach_get("material_index", mi)
    mi = np.array([remap.get(int(x), int(x)) for x in mi], np.int32)
    used = sorted(set(mi.tolist()))
    new_index = {u: j for j, u in enumerate(used)}
    mats = [me.materials[u] for u in used]
    me.materials.clear()                      # (this RESETS every face's material_index — set them after; 11-01 bug: one material)
    for m in mats: me.materials.append(m)
    me.polygons.foreach_set("material_index", np.array([new_index[int(x)] for x in mi], np.int32))
    me.update()


def decimate(ob, budget):
    me = ob.data
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0015)
    bm.to_mesh(me); bm.free()
    cur = tris_of(me)
    for _ in range(4):
        if cur <= budget: break
        mod = ob.modifiers.new("dec", "DECIMATE"); mod.decimate_type = "COLLAPSE"; mod.ratio = max(0.02, budget / cur * 0.98)
        mod.use_collapse_triangulate = True
        with bpy.context.temp_override(object=ob, active_object=ob, selected_objects=[ob]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
        cur = tris_of(me)
    return cur


_IMG = {}
def img_array(img):
    if img.name not in _IMG:
        w, h = img.size
        if w == 0 or h == 0: _IMG[img.name] = None
        else:
            px = np.empty(w * h * 4, np.float32); img.pixels.foreach_get(px)
            a = px.reshape(h, w, 4)
            if img.colorspace_settings.name == "sRGB": a = a.copy(); a[..., :3] = srgb_to_lin(a[..., :3])
            _IMG[img.name] = a
    return _IMG[img.name]


def mat_info(m):
    if m is None or not m.use_nodes: return (np.array([0.5, 0.5, 0.5]), None, 1.0, None)
    b = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if b is None: return (np.array([0.5, 0.5, 0.5]), None, 1.0, None)
    bc = b.inputs["Base Color"]; col = np.array(bc.default_value[:3], np.float64); img = None
    if bc.is_linked:
        n = bc.links[0].from_node; seen = 0
        while n is not None and n.type != "TEX_IMAGE" and seen < 6:
            nxt = None
            for i in n.inputs:
                if i.is_linked:
                    nxt = i.links[0].from_node
                    if nxt.type == "TEX_IMAGE": break
            n = nxt; seen += 1
        if n is not None and n.type == "TEX_IMAGE" and n.image is not None: img = n.image; col = np.ones(3)
    em = None
    es = b.inputs.get("Emission Strength"); ec = b.inputs.get("Emission Color")
    if es is not None and es.default_value > 0.5 and ec is not None and max(ec.default_value[:3]) > 0.3 and not ec.is_linked:
        em = np.array(ec.default_value[:3])
    return (col, img, float(b.inputs["Alpha"].default_value), em)


def far_copy(ob, name):
    """one vertex-colour surface (face colour baked), decimated to FAR_TRIS"""
    me = ob.data
    infos = [mat_info(m) for m in me.materials] or [mat_info(None)]
    bm = bmesh.new(); bm.from_mesh(me)
    uvl = bm.loops.layers.uv.active
    cl = bm.loops.layers.float_color.new("Col")
    for f in bm.faces:
        col, img, alpha, em = infos[min(f.material_index, len(infos) - 1)]
        rgb = col.copy()
        if img is not None and uvl is not None:
            arr = img_array(img)
            if arr is not None:
                u = sum(l[uvl].uv.x for l in f.loops) / len(f.loops); v = sum(l[uvl].uv.y for l in f.loops) / len(f.loops)
                h, w = arr.shape[:2]; rgb = rgb * arr[int((v % 1.0) * (h - 1)), int((u % 1.0) * (w - 1))][:3]
        if em is not None: rgb = np.maximum(rgb, em)
        if alpha < 0.6: rgb = np.array([0.03, 0.04, 0.05]) + rgb * 0.08
        for l in f.loops: l[cl] = (float(rgb[0]), float(rgb[1]), float(rgb[2]), 1.0)
    fm = bpy.data.meshes.new("far_" + name); bm.to_mesh(fm); bm.free()
    fo = bpy.data.objects.new("far_" + name, fm); bpy.context.scene.collection.objects.link(fo)
    bm = bmesh.new(); bm.from_mesh(fm); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.01); bm.to_mesh(fm); bm.free()
    cur = tris_of(fm)
    for _ in range(4):
        if cur <= FAR_TRIS * 1.1: break
        mod = fo.modifiers.new("dec", "DECIMATE"); mod.decimate_type = "COLLAPSE"; mod.ratio = FAR_TRIS / cur
        with bpy.context.temp_override(object=fo, active_object=fo, selected_objects=[fo]):
            bpy.ops.object.modifier_apply(modifier=mod.name)
        cur = tris_of(fm)
    fm.color_attributes.active_color = fm.color_attributes["Col"]
    fm.color_attributes.render_color_index = fm.color_attributes.active_color_index
    for l in list(fm.uv_layers): fm.uv_layers.remove(l)
    fm.materials.clear(); fm.materials.append(bpy.data.materials.new("flycar_far"))
    return fo, cur


def shrink_images(maxpx=1024):
    for im in bpy.data.images:
        w, h = im.size
        if max(w, h) > maxpx: im.scale(max(1, w * maxpx // max(w, h)), max(1, h * maxpx // max(w, h)))


def add_glow(ob, strength=3.0):
    """(flycars-1110) Zeke's Meshy cars come as ONE baked material with no emission, so at night they'd be the only dark cars
    in the fleet. Their lamps are painted into the atlas: the bright BLUE / CYAN texels (hue 185–235°, saturation > 0.35,
    value > 0.6) are the hover-pad rings, the thruster rings and the light-bar blues, and only those (fire 1.6 %, police 3.3 %
    of the texture). They become an emission map (base colour × that mask). White headlamps / red tail lamps are NOT lit:
    in the atlas they can't be told from the white (police) / red (fire) paint."""
    for m in ob.data.materials:
        if m is None or not m.use_nodes: continue
        nt = m.node_tree; b = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
        bc = b.inputs["Base Color"] if b else None
        if bc is None or not bc.is_linked or bc.links[0].from_node.type != "TEX_IMAGE": continue
        src = bc.links[0].from_node
        w, h = src.image.size
        px = np.empty(w * h * 4, np.float32); src.image.pixels.foreach_get(px); a = px.reshape(h, w, 4)
        r, g, bl = a[..., 0], a[..., 1], a[..., 2]
        mx = a[..., :3].max(2); mn = a[..., :3].min(2); d = np.maximum(mx - mn, 1e-6)
        sat = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0.0)
        hue = np.where(mx == r, ((g - bl) / d) % 6, np.where(mx == g, (bl - r) / d + 2, (r - g) / d + 4)) * 60.0
        mask = (hue > 185) & (hue < 235) & (sat > 0.35) & (mx > 0.6)
        out = a.copy(); out[..., :3] *= mask[..., None]; out[..., 3] = 1.0
        em = bpy.data.images.new(src.image.name + "_glow", w, h); em.colorspace_settings.name = src.image.colorspace_settings.name
        em.pixels.foreach_set(out.ravel()); em.pack()
        t = nt.nodes.new("ShaderNodeTexImage"); t.image = em
        if src.inputs["Vector"].is_linked: nt.links.new(src.inputs["Vector"].links[0].from_socket, t.inputs["Vector"])
        nt.links.new(t.outputs["Color"], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = strength
        print("[fly] %s: glow mask %.2f %% of %dx%d" % (ob.name, 100.0 * mask.mean(), w, h), flush=True)


def add_headlamps(ob, strength=4.0):
    """(flycars-1110) Zeke's cars' HEAD-LAMPS are painted near-white strips on the nose: faces in the front 12 % of the length,
    facing forward (normal · nose > 0.6), whose base-colour texel is bright + unsaturated (max > 0.8, saturation < 0.2) get a
    warm-white emissive lamp material (as the raven's, fix_lights.py). Measured: fire 4 faces / 0.04 m², police 18 / 0.03 m²
    — the strips, not the police car's white paint (its nose panels face up/sideways, not forward)."""
    me = ob.data
    m0 = me.materials[0]; b = next(n for n in m0.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    img = b.inputs["Base Color"].links[0].from_node.image
    w, h = img.size; px = np.empty(w * h * 4, np.float32); img.pixels.foreach_get(px); A = px.reshape(h, w, 4)
    lamp = bpy.data.materials.new("Headlamp_Warm"); lamp.use_nodes = True
    lb = next(n for n in lamp.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    lb.inputs["Base Color"].default_value = (1.0, 0.95, 0.85, 1.0); lb.inputs["Emission Color"].default_value = (1.0, 0.93, 0.8, 1.0)
    lb.inputs["Emission Strength"].default_value = strength; lb.inputs["Roughness"].default_value = 0.2
    me.materials.append(lamp); li = len(me.materials) - 1
    bm = bmesh.new(); bm.from_mesh(me); uvl = bm.loops.layers.uv.active
    y1 = max(v.co.y for v in bm.verts); L = y1 - min(v.co.y for v in bm.verts)
    n_lamp = 0
    for f in bm.faces:
        if f.calc_center_median().y < y1 - 0.12 * L or f.normal.y < 0.6: continue
        u = sum(l[uvl].uv.x for l in f.loops) / len(f.loops); v = sum(l[uvl].uv.y for l in f.loops) / len(f.loops)
        col = A[int((v % 1) * (h - 1)), int((u % 1) * (w - 1)), :3]
        mx = float(col.max()); sat = (mx - float(col.min())) / max(mx, 1e-6)
        if mx > 0.8 and sat < 0.2: f.material_index = li; n_lamp += 1
    bm.to_mesh(me); bm.free(); me.update()
    print("[fly] %s: %d head-lamp faces" % (ob.name, n_lamp), flush=True)


def export(ob, path, vcol=False):
    for o in bpy.context.scene.objects: o.select_set(o == ob)
    bpy.context.view_layer.objects.active = ob
    kw = dict(filepath=path, export_format="GLB", use_selection=True, export_apply=True, export_yup=True, export_normals=True)
    if vcol:
        kw.update(export_texcoords=False, export_vertex_color="ACTIVE", export_all_vertex_colors=False,
                  export_active_vertex_color_when_no_material=True, export_materials="PLACEHOLDER")
    else:
        kw.update(export_texcoords=True, export_materials="EXPORT", export_image_format="AUTO", export_vertex_color="NONE")
    bpy.ops.export_scene.gltf(**kw)


def dims_of(ob):
    me = ob.data
    co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    return co.min(0), co.max(0)


def sheet(out, names):
    """every car normalised, top view row + side view row, nose (+Y) marked red — textured workbench"""
    import tempfile
    tmp = tempfile.mkdtemp(prefix="flysheet_")
    for n in names:
        ob = load(n); export(ob, os.path.join(tmp, n + ".glb"))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    red = bpy.data.materials.new("nose"); red.diffuse_color = (1, 0, 0, 1)
    for i, n in enumerate(names):
        before = set(bpy.data.objects.keys())
        bpy.ops.import_scene.gltf(filepath=os.path.join(tmp, n + ".glb"))
        for o in [bpy.data.objects[k] for k in set(bpy.data.objects.keys()) - before]:
            if o.parent is None: o.location.x += i * 8.0
        bpy.ops.mesh.primitive_cube_add(size=0.5, location=(i * 8.0, 3.6, 0.25)); bpy.context.object.data.materials.append(red)
        bpy.ops.object.text_add(location=(i * 8.0 - 2.0, -4.6, 0)); t = bpy.context.object; t.data.body = n; t.scale = (0.9,) * 3
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "TEXTURE"
    sc.render.resolution_x = 1800; sc.render.resolution_y = 400
    cam = bpy.data.cameras.new("c"); cam.type = "ORTHO"; cam.ortho_scale = len(names) * 8.0
    co = bpy.data.objects.new("c", cam); sc.collection.objects.link(co); sc.camera = co
    sc.world = bpy.data.worlds.new("w"); sc.world.color = (0.35, 0.35, 0.38)
    sc.display.shading.show_shadows = False
    for view, loc, rot in (("top", ((len(names) - 1) * 4.0, 0, 30), (0, 0, 0)), ("side", ((len(names) - 1) * 4.0, -30, 1.5), (math.radians(90), 0, 0))):
        co.location = loc; co.rotation_euler = rot
        sc.render.filepath = out.replace(".png", "_%s.png" % view)
        bpy.ops.render.render(write_still=True)
    # 3/4 from the NOSE end (+Y), one still per car
    cam.type = "PERSP"; cam.lens = 35; sc.render.resolution_x = 450; sc.render.resolution_y = 300
    for i, n in enumerate(names):
        co.location = (i * 8.0 + 6.5, 8.5, 4.5)
        d = Vector((i * 8.0, 0, 0.8)) - co.location
        co.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = out.replace(".png", "_q%02d.png" % i)
        bpy.ops.render.render(write_still=True)


def build(out, names):
    os.makedirs(out, exist_ok=True)
    meta = {}
    p = os.path.join(out, "flycars_built.json")
    if os.path.exists(p): meta = json.load(open(p))
    for n in names:
        _IMG.clear()
        ob = load(n)
        src = tris_of(ob.data)
        dedupe_materials(ob)
        near = decimate(ob, SPECS[n][3])
        shrink_images()
        if SPECS[n][0].endswith(".glb"): add_glow(ob); add_headlamps(ob)
        lo, hi = dims_of(ob)
        export(ob, os.path.join(out, n + ".glb"))
        fo, far = far_copy(ob, n)
        export(fo, os.path.join(out, n + "_far.glb"), vcol=True)
        slug = SPECS[n][0]
        if slug.endswith(".glb"): sj = dict(ZEKE_SOURCE, name=os.path.basename(slug))
        else: sj = json.load(open(os.path.join(SRC, slug, "SOURCE.json")))
        meta[n] = {"src_tris": src, "tris": near, "far_tris": far, "materials": len(ob.data.materials),
                   "size": [round(float(x), 2) for x in (hi - lo)], "lo": [round(float(x), 2) for x in lo],
                   "hi": [round(float(x), 2) for x in hi], "source": {k: sj.get(k) for k in ("name", "author", "licence", "url")}}
        print("[fly] %-10s src %6d → near %6d (%d mats) far %5d  size %s" % (n, src, near, len(ob.data.materials), far, meta[n]["size"]), flush=True)
    json.dump(meta, open(p, "w"), indent=1)


argv = sys.argv[sys.argv.index("--") + 1:]
mode, dst, names = argv[0], argv[1], (argv[2:] or list(SPECS))
if mode == "sheet": sheet(dst, names)
else: build(dst, names)
