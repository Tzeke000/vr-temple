import bpy, bmesh, math, sys, mathutils
from mathutils import Vector
argv = sys.argv[sys.argv.index("--") + 1:]
OUT_GLB, OUT_PNG = argv[0], argv[1]
bpy.ops.wm.read_factory_settings(use_empty=True)

def mat(name, col, metal, rough):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*col, 1); b.inputs["Metallic"].default_value = metal; b.inputs["Roughness"].default_value = rough
    return m
M_METAL = mat("HelmetMetal", (0.62, 0.62, 0.64), 0.9, 0.32)
M_BAND = mat("HelmetBand", (0.85, 0.33, 0.08), 0.6, 0.4)
M_CREST = mat("Crest", (0.45, 0.012, 0.008), 0.0, 0.8)
M_INNER = mat("Inner", (0.08, 0.07, 0.07), 0.0, 0.9)

# 1) shell: a stretched UV sphere, lower half pulled down into cheek guards + a chin
bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=40, radius=0.125, location=(0, 0, 0))
shell = bpy.context.object; shell.name = "HelmetShell"
bm = bmesh.new(); bm.from_mesh(shell.data)
for v in bm.verts:
    x, y, z = v.co
    x *= 1.06; y *= 1.12; z *= 1.12
    if z < 0:
        z *= 1.55                                   # long Corinthian cheek guards
        if y < 0: y *= 1.0 + 0.25 * (-z / 0.2)      # face plate juts forward a little toward the chin
        if y > 0: y *= 0.92                         # back of the neck tighter
    v.co = Vector((x, y, z))
# open the bottom (where the neck goes)
bmesh.ops.delete(bm, geom=[v for v in bm.verts if v.co.z < -0.205], context='VERTS')
bm.to_mesh(shell.data); bm.free()
shell.data.materials.append(M_METAL)
# T-shaped face opening (Blender front = -Y)
def cutter(size, loc):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); c = bpy.context.object; c.scale = size; return c
shell.data.materials.append(M_INNER)
bpy.context.view_layer.objects.active = shell
sol = shell.modifiers.new("thick", 'SOLIDIFY'); sol.thickness = 0.008; sol.offset = -1; sol.material_offset = 1; sol.use_even_offset = True
bpy.ops.object.modifier_apply(modifier="thick")
eye = cutter((0.165, 0.16, 0.034), (0, -0.17, -0.005))
mouth = cutter((0.042, 0.16, 0.24), (0, -0.17, -0.13))
for c in (eye, mouth):
    mod = shell.modifiers.new("cut", 'BOOLEAN'); mod.operation = 'DIFFERENCE'; mod.object = c; mod.solver = 'EXACT'
    bpy.context.view_layer.objects.active = shell
    bpy.ops.object.modifier_apply(modifier=mod.name)
for c in (eye, mouth): bpy.data.objects.remove(c)
bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))

# 2) orange band around the helmet at cheek level
bpy.ops.mesh.primitive_torus_add(major_radius=0.128, minor_radius=0.006, major_segments=64, minor_segments=8, location=(0, 0, -0.06))
band = bpy.context.object; band.name = "Band"; band.scale = (1.0, 1.13, 1.0); band.data.materials.append(M_BAND)

# 3) crest: a metal ridge + layered red "horsehair" fans from forehead to the back of the neck
bpy.ops.mesh.primitive_cube_add(size=1, location=(0, 0.0, 0.142)); ridge = bpy.context.object
ridge.scale = (0.018, 0.25, 0.02); ridge.name = "CrestRidge"; ridge.data.materials.append(M_METAL)
crest = bpy.data.meshes.new("CrestMesh"); co = bpy.data.objects.new("Crest", crest); bpy.context.collection.objects.link(co)
bm = bmesh.new()
import random; random.seed(3)
N = 48
for layer, (wx, h, lean) in enumerate([(0.0, 0.115, 0.0), (-0.007, 0.1, -0.1), (0.007, 0.1, 0.1)]):
    prev = None
    for i in range(N + 1):
        t = i / N                                    # 0 = front (forehead), 1 = back
        ang = math.radians(-70 + 170 * t)            # around the top of the dome
        r = 0.14 * 1.12
        base = Vector((wx, -math.cos(math.radians(90) - ang) * r * 0.0 - math.sin(ang) * r * 1.0 * -1, math.cos(ang) * r))
        base = Vector((wx, math.sin(ang) * r, math.cos(ang) * r))
        out = base.normalized()
        hh = h * (0.55 + 0.45 * math.sin(math.pi * min(1.0, t * 1.15)))   # tallest over the crown, tapering
        hh *= 1.0 + random.uniform(-0.06, 0.06)
        tip = base + out * hh + Vector((lean * 0.03, 0.02 * t, 0))
        a = bm.verts.new(base - Vector((0.008, 0, 0))); b = bm.verts.new(base + Vector((0.008, 0, 0)))
        c = bm.verts.new(tip + Vector((0.004, 0, 0))); d = bm.verts.new(tip - Vector((0.004, 0, 0)))
        if prev:
            pa, pb, pc, pd = prev
            for f in ((pa, pb, b, a), (pb, pc, c, b), (pc, pd, d, c), (pd, pa, a, d)):
                try: bm.faces.new(f)
                except ValueError: pass
        prev = (a, b, c, d)
bm.to_mesh(crest); bm.free()
co.data.materials.append(M_CREST)
bpy.context.view_layer.objects.active = co; co.select_set(True); bpy.ops.object.shade_smooth()

# join into one object, origin at the HEAD BONE point (~ 8 cm under the eye slit)
for o in bpy.data.objects: o.select_set(o.type == 'MESH')
bpy.context.view_layer.objects.active = shell
bpy.ops.object.join(); helm = bpy.context.object; helm.name = "SpartanHelmet"
bpy.context.scene.cursor.location = (0, 0, -0.08)
bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
helm.location = (0, 0, 0)
bpy.ops.export_scene.gltf(filepath=OUT_GLB, export_format='GLB', use_selection=True, export_apply=True)

# preview render (3/4 front)
sc = bpy.context.scene
w = bpy.data.worlds.new("w"); sc.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (0.42, 0.42, 0.45, 1)
bpy.ops.object.light_add(type='AREA', location=(-0.5, -0.8, 0.6)); L = bpy.context.object; L.data.energy = 60; L.data.size = 0.6
L.rotation_euler = (math.radians(55), 0, math.radians(-30))
bpy.ops.object.light_add(type='AREA', location=(0.6, 0.4, 0.5)); L2 = bpy.context.object; L2.data.energy = 25; L2.data.size = 0.5
L2.rotation_euler = (math.radians(-60), math.radians(30), 0)
bpy.ops.object.camera_add(location=(0.42, -0.62, 0.1)); cam = bpy.context.object; sc.camera = cam
tr = cam.constraints.new('TRACK_TO'); tgt = bpy.data.objects.new("tgt", None); bpy.context.collection.objects.link(tgt); tgt.location = (0, 0, 0.12)
tr.target = tgt; tr.track_axis = 'TRACK_NEGATIVE_Z'; tr.up_axis = 'UP_Y'
cam.data.lens = 50
sc.render.engine = 'BLENDER_EEVEE' if 'BLENDER_EEVEE' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE_NEXT'
sc.render.resolution_x = 800; sc.render.resolution_y = 900; sc.render.filepath = OUT_PNG
bpy.ops.render.render(write_still=True)
cam.location = (0.0, -0.75, 0.05); sc.render.filepath = OUT_PNG.replace(".png", "_front.png")
bpy.ops.render.render(write_still=True)
print("HELMET DONE", len(helm.data.polygons), "faces")
