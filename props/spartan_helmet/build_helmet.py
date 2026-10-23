# Spartan helmet v3 — matched to the one on Zeke's dresser (camera, 10-23): matte grey, sharp ridges,
# straight angular eye slots with an orange liner showing through, tall red-orange crest on a raised holder. Iris. Blender 5.2 headless.
# args: -- <out.glb> <preview.png>
import bpy, bmesh, math, sys, random
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]
OUT_GLB, OUT_PNG = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)
random.seed(11)

def mat(name, col, metal, rough, emit=None):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Metallic"].default_value = metal; b.inputs["Roughness"].default_value = rough
    b.inputs['Specular IOR Level'].default_value = 0.5 if metal > 0.5 else 0.12
    return m
M_STEEL = mat("Steel", (0.55, 0.56, 0.58), 0.6, 0.5)
M_TRIM = mat("BronzeTrim", (0.4, 0.41, 0.43), 0.8, 0.5)       # cut edges: darker steel (name kept for the palette map)
M_INNER = mat("InnerDark", (0.50, 0.16, 0.035), 0.0, 0.8)    # orange liner (shows through the eye slot)
M_CREST = mat("Horsehair", (0.55, 0.05, 0.015), 0.0, 0.85)
M_HOLDER = mat("CrestHolder", (0.52, 0.53, 0.55), 0.6, 0.5)

R = 0.118
# --- shell: subdivided sphere sculpted into a Corinthian helmet (Blender front = -Y) ---
bpy.ops.mesh.primitive_uv_sphere_add(segments=72, ring_count=54, radius=R)
shell = bpy.context.object; shell.name = "HelmetShell"
bm = bmesh.new(); bm.from_mesh(shell.data)
for v in bm.verts:
    x, y, z = v.co
    x *= 1.02; y *= 1.13; z *= 1.06
    if z < 0:
        f = -z / R                                       # 0 at the equator .. 1 at the bottom
        z *= 1.0 + 0.62 * f                              # long cheek pieces
        if y < 0:                                        # FRONT: cheek pieces close toward the chin
            x *= 1.0 - 0.16 * f
            y *= 1.0 + 0.10 * f
        else:                                            # BACK: neck guard flares out
            flare = max(0.0, f - 0.35) * 0.9
            x *= 1.0 + flare * 0.45; y *= 1.0 + flare
    v.co = Vector((x, y, z))
# open the bottom: tilted cut, higher at the back for the neck
cut = [v for v in bm.verts if v.co.z < (-0.176 if v.co.y < 0 else -0.165 + 0.03 * max(v.co.y, 0) / R)]
bmesh.ops.delete(bm, geom=cut, context='VERTS')
bm.to_mesh(shell.data); bm.free()
shell.data.materials.append(M_STEEL); shell.data.materials.append(M_INNER); shell.data.materials.append(M_TRIM)
bpy.context.view_layer.objects.active = shell
sub = shell.modifiers.new('sub', 'SUBSURF'); sub.levels = 1
bpy.ops.object.modifier_apply(modifier='sub')
# sharp ridges (tent profiles pushed out along the radial): centre line over the crown + down the forehead,
# an angry V brow over the eyes, a crease down each cheek
# FACE PLATE (from Zeke's photos 10-23): below the brow the front is FLAT — a centre plate plus two angled
# cheek plates (a shallow V seen from above), meeting the round dome in a crease at the brow line.
bm = bmesh.new(); bm.from_mesh(shell.data)
BROW = 0.04
planes = [(Vector((0.0, -1.0, 0.0)), 0.128)]                                   # centre plate
for sx in (-1.0, 1.0):
    planes.append((Vector((sx * math.sin(math.radians(38)), -math.cos(math.radians(38)), 0.0)), 0.118))   # cheek plates
for v in bm.verts:
    if v.co.y > 0.0 or v.co.z > BROW: continue
    k = min(1.0, (BROW - v.co.z) / 0.025)                                        # fade in just under the brow
    for n, d in planes:
        dd = d + 0.06 * max(0.0, -v.co.z - 0.05)                                 # the plates lean out toward the chin
        over = v.co.dot(n) - dd
        if over > 0.0: v.co -= n * over * k
bm.to_mesh(shell.data); bm.free()
sol = shell.modifiers.new("thick", 'SOLIDIFY'); sol.thickness = 0.006; sol.offset = -1; sol.material_offset = 1; sol.material_offset_rim = 2; sol.use_even_offset = True
bpy.ops.object.modifier_apply(modifier="thick")
# face openings: two almond eyes either side of the nose guard + the vertical slit below the nose
def cutter_sphere(loc, scale, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=16, radius=1, location=loc); c = bpy.context.object
    c.scale = scale; c.rotation_euler = rot; return c
def cutter_box(loc, scale):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); c = bpy.context.object; c.scale = scale; return c
def cutter_outline(pts, y0=-0.21, y1=-0.055):
    me = bpy.data.meshes.new("cut"); ob = bpy.data.objects.new("cut", me); bpy.context.collection.objects.link(ob)
    bm = bmesh.new()
    f = [bm.verts.new((x, y0, z)) for x, z in pts]; b_ = [bm.verts.new((x, y1, z)) for x, z in pts]
    bm.faces.new(f); bm.faces.new(b_[::-1])
    n = len(pts)
    for i in range(n): bm.faces.new((f[i], b_[i], b_[(i + 1) % n], f[(i + 1) % n]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); bm.to_mesh(me); bm.free(); return ob
eye_r = [(0.0095, 0.003), (0.072, 0.006), (0.074, -0.014), (0.026, -0.016), (0.0145, -0.040), (0.0135, -0.085), (0.045, -0.24), (0.06, -0.32)]   # rectangular eyes; opening widens toward the chin
nose = [(-0.0095, -0.050), (-0.005, -0.058), (0.005, -0.058), (0.0095, -0.050)]
outline = eye_r + [(-x, z) for x, z in reversed(eye_r)] + nose
cutters = [cutter_outline(outline),
    cutter_sphere((-0.125, 0.025, -0.17), (0.06, 0.036, 0.062)),   # ear notches between cheek + neck guard
    cutter_sphere((0.125, 0.025, -0.17), (0.06, 0.036, 0.062)),
]
for c in cutters: c.data.materials.append(M_TRIM)
for c in cutters:
    mod = shell.modifiers.new("cut", 'BOOLEAN'); mod.operation = 'DIFFERENCE'; mod.object = c; mod.solver = 'EXACT'; mod.material_mode = 'TRANSFER'
    bpy.context.view_layer.objects.active = shell; bpy.ops.object.modifier_apply(modifier=mod.name)
for c in cutters: bpy.data.objects.remove(c)
# weld + smooth (v1 was 74% flat faces with duplicate verts — the faceted look)
for p in shell.data.polygons: p.use_smooth = True
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(28))
print('SMOOTH FRAC', sum(p.use_smooth for p in shell.data.polygons)/len(shell.data.polygons))

# --- bronze trim: brow line + bottom rim (thin tubes following the shell) ---
def trim_ring(z_at, scale_xy, name):
    bpy.ops.mesh.primitive_torus_add(major_radius=R * 1.0, minor_radius=0.0035, major_segments=96, minor_segments=8, location=(0, 0, z_at))
    t = bpy.context.object; t.name = name; t.scale = scale_xy; t.data.materials.append(M_TRIM); return t

# --- crest holder + horsehair fan (front → back over the crown) ---
crest_me = bpy.data.meshes.new("CrestMesh"); crest = bpy.data.objects.new("Crest", crest_me); bpy.context.collection.objects.link(crest)
bm = bmesh.new()
HOLD = 0.02                     # the crest band stands clear of the dome (photos)
def shell_top(t):
    ang = math.radians(-70 + 175 * t)
    rr = R * 1.06
    base = Vector((0, math.sin(ang) * rr * 1.13, math.cos(ang) * rr - 0.004))
    out = Vector((0, math.sin(ang), math.cos(ang))).normalized()
    return base, out
def arc(t):
    base, out = shell_top(t)
    h = 0.06 + 0.075 * math.sin(math.pi * min(1.0, t * 1.15)) ** 0.7
    if t > 0.85: h *= 1.0 + (t - 0.85) * 3.0                   # long tail down the back (Zeke liked v2's)
    return base + out * (HOLD + 0.007), out, h
def crest_pt(t, u, side):
    base, out, h = arc(t)
    p = base + out * h * u
    p.y += 0.05 * (u ** 1.6) * (0.3 + t)                        # combed back
    p.z -= 0.03 * (u ** 2.0) * t * t
    p.x = side * (0.009 + 0.028 * u ** 0.75) * (1.0 - 0.5 * abs(2 * t - 1) ** 3)
    return p
# the CREST BAND: a wide flat arched strap over the crown, clear of the dome, front end hooked forward
hb = bmesh.new(); prev = None
NB = 40
for i in range(NB + 1):
    t = 0.02 + 0.83 * i / NB; b0, o = shell_top(t)
    side = Vector((1, 0, 0)); b0 = b0 + o * HOLD
    if i == 0: b0 = b0 + Vector((0, -0.022, -0.006))                            # the forward hook at the brow
    q = [hb.verts.new(b0 - side * 0.022), hb.verts.new(b0 + side * 0.022),
         hb.verts.new(b0 + side * 0.022 + o * 0.007), hb.verts.new(b0 - side * 0.022 + o * 0.007)]
    if prev:
        for k in range(4): hb.faces.new((prev[k], prev[(k + 1) % 4], q[(k + 1) % 4], q[k]))
    else: hb.faces.new(q[::-1])
    prev = q
hb.faces.new(prev)
for t in (0.12, 0.8):                                                           # two posts hold it on the dome
    b0, o = shell_top(t)
    bmesh.ops.create_cube(hb, size=1.0, matrix=__import__("mathutils").Matrix.LocRotScale(b0 + o * (HOLD * 0.5), None, Vector((0.02, 0.02, HOLD + 0.01))))
hme = bpy.data.meshes.new("HolderMesh"); hb.to_mesh(hme); hb.free()
hob = bpy.data.objects.new("CrestHolder", hme); bpy.context.collection.objects.link(hob); hme.materials.append(M_HOLDER)
# core: a closed fan-shaped brush, cross-sections 10 rings x 14 pts
N, M = 48, 14
rings = []
for i in range(N + 1):
    t = i / N; ring = []
    for j in range(M):
        th = 2 * math.pi * j / M
        u = 0.5 - 0.5 * math.cos(th); side = math.sin(th)
        p = crest_pt(t, u, 1.0); p.x *= side
        ring.append(bm.verts.new(p))
    rings.append(ring)
for i in range(N):
    for j in range(M):
        bm.faces.new((rings[i][j], rings[i][(j + 1) % M], rings[i + 1][(j + 1) % M], rings[i + 1][j]))
bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
# hair strands over the core for texture
for k in range(1400):
    t = random.random(); side = random.choice((-1, 1)) * random.uniform(0.2, 1.0)
    w = random.uniform(0.0018, 0.003); prev = None
    u0 = random.uniform(0.1, 0.5); ext = random.uniform(1.02, 1.12)
    for s_ in range(6):
        u = u0 + (ext - u0) * s_ / 5
        p = crest_pt(t, u, side * 1.06)
        wv = Vector((0, w * (1 - 0.6 * s_ / 5), 0))
        a1 = bm.verts.new(p - wv); b1 = bm.verts.new(p + wv)
        if prev:
            try: bm.faces.new((prev[0], prev[1], b1, a1))
            except ValueError: pass
        prev = (a1, b1)
bm.to_mesh(crest_me); bm.free()
crest.data.materials.append(M_CREST)
for p in crest.data.polygons: p.use_smooth = True

# --- join, origin = the head-bone point (inside, ~6 cm below the eye line), export ---
for o in bpy.data.objects: o.select_set(o.type == 'MESH')
bpy.context.view_layer.objects.active = shell
bpy.ops.object.join(); helm = bpy.context.object; helm.name = "SpartanHelmet"
bpy.context.scene.cursor.location = (0, 0.01, -0.07)
bpy.ops.object.origin_set(type='ORIGIN_CURSOR'); helm.location = (0, 0, 0)
bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format='GLB', use_selection=True, export_apply=True)

# --- previews: front, 3/4, side ---
sc = bpy.context.scene
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.4, 0.4, 0.43, 1)
for loc, rot, e in [((-0.6, -0.8, 0.5), (55, 0, -35), 70), ((0.7, 0.3, 0.4), (-60, 35, 0), 30), ((0, 0.6, 0.9), (-35, 0, 180), 20)]:
    bpy.ops.object.light_add(type='AREA', location=loc); L = bpy.context.object; L.data.energy = e; L.data.size = 0.6
    L.rotation_euler = tuple(math.radians(a) for a in rot)
tgt = bpy.data.objects.new("tgt", None); bpy.context.collection.objects.link(tgt); tgt.location = (0, 0, 0.12)
bpy.ops.object.camera_add(location=(0, -0.75, 0.08)); cam = bpy.context.object; sc.camera = cam; cam.data.lens = 50
tr = cam.constraints.new('TRACK_TO'); tr.target = tgt; tr.track_axis = 'TRACK_NEGATIVE_Z'; tr.up_axis = 'UP_Y'
sc.render.engine = 'BLENDER_EEVEE' if 'BLENDER_EEVEE' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE_NEXT'
sc.render.resolution_x = 700; sc.render.resolution_y = 800
for name, loc in [("front", (0, -0.75, 0.08)), ("34", (0.45, -0.6, 0.12)), ("side", (0.75, 0.02, 0.06))]:
    cam.location = loc; sc.render.filepath = OUT_PNG.replace(".png", "_" + name + ".png"); bpy.ops.render.render(write_still=True)
print("HELMET DONE", len(helm.data.polygons), "faces")
