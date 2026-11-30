"""build_sedan.py — the CITY CAR (props/car_sedan/sedan.glb, client-1031, Zeke 10-31 "the car looks like it's not rendered").
Blender 5.2 headless:  blender -b --factory-startup -P build_sedan.py -- OUT.glb [PAINT_HEX]
Source: "Generic passenger car pack" by comrade1280 (CC BY 4.0, Sketchfab 20f9af9b8a404d5cb022ac6fe87f21f5; licence checked
at download, /data/iris_assets/cars/sf_passenger_pack/SOURCE.json) — its "Sedan Body" group + the 4 wheels parked with it.
Unlike props/city_cars (vertex-colour LOD for 140 MultiMesh cars) this keeps the FULL PBR: albedo with baked AO + the pack's
glTF metallic-roughness map (G = roughness, B = metal: chrome / satin trim / gloss paint / rubber all distinct), UVs, normals.
Changes: paint recoloured (default deep red, like the old toy car), nose = Godot +Z (the old Kenney car's parking direction),
centred, wheels on y = 0, and the whole thing ÷ 1.6 because scripts/city.gd draws the car at CAR_SCALE 1.6 (the toy car's
up-scale) — so the game shows it at its TRUE size, 4.36 × 1.94 × 1.34 m. Clearcoat/glass/lamps are set at import
(sedan_import.gd: glTF has no clearcoat for Godot's importer).
(vehicles-1105, Zeke 11-04 "headrests + the top of the wheel poke through a flat grey slab"): the pack has no interior — a
body-coloured slab at the sill with stubs on it. tools/city_cars/build_cars_hd.py fix_interior cuts it out and builds a cabin
(seats, dash, wheel, door cards, carpet) at TRUE size, before the ÷ 1.6.)"""
import bpy, sys, os, math, numpy as np
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "city_cars"))
import build_cars_hd as HD
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index("--") + 1:]
OUT = argv[0]
PAINT = argv[1] if len(argv) > 1 else "7a0a10"
SRC = "/data/iris_assets/cars/sf_passenger_pack/model.glb"
SCALE = 1.0 / 1.6

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
bpy.context.view_layer.update()

def wbb(objs):
    cs = [o.matrix_world @ Vector(c) for o in objs for c in o.bound_box]
    return Vector([min(c[i] for c in cs) for i in range(3)]), Vector([max(c[i] for c in cs) for i in range(3)])

group = bpy.data.objects["Sedan Body"]
body = [o for o in group.children_recursive if o.type == "MESH"]
a, b = wbb(body); c = (a + b) / 2
ang = math.atan2(c.y, c.x)
rad = Vector((math.cos(ang), math.sin(ang), 0)); tan = Vector((-rad.y, rad.x, 0))
half_l = max(b.x - a.x, b.y - a.y) / 2 + 0.2
wheels = []
for o in bpy.data.objects:                        # the pack's wheels are separate top-level objects (as build_cars.py)
    if o.type == "MESH" and o.name.startswith("Wheel") and o not in body:
        wa, wb_ = wbb([o]); d = (wa + wb_) / 2 - c
        if abs(d.dot(rad)) < half_l and abs(d.dot(tan)) < 1.3: wheels.append(o)
assert len(wheels) == 4, [w.name for w in wheels]
# radial outward → +Y is the nose after build_cars' "packflip"; Blender −Y = glTF +Z = Godot +Z
yaw = math.pi / 2 - math.atan2(c.y, c.x) + math.pi + math.pi
X = Matrix.Rotation(yaw, 4, "Z") @ Matrix.Translation(Vector((-c.x, -c.y, 0.0)))     # (true size; ÷ 1.6 at the end)

keep = body + wheels
for o in keep:                                    # bake world transforms into the meshes, unparent
    me = o.data.copy(); me.transform(X @ o.matrix_world); o.data = me
    o.parent = None; o.matrix_world = Matrix.Identity(4)
for o in list(bpy.data.objects):
    if o not in keep: bpy.data.objects.remove(o, do_unlink=True)
# one Wheels object; body parts keep their own material (Body / Glass / Optics)
bpy.ops.object.select_all(action="DESELECT")
for w in wheels: w.select_set(True)
bpy.context.view_layer.objects.active = wheels[0]; bpy.ops.object.join(); wheels[0].name = "Wheels"
for o in body:
    o.name = {"Body": "Body", "Glass": "Glass", "Optics": "Lamps"}[o.data.materials[0].name.split("_")[0]]
    o.data.materials[0].name = "car_" + o.name.lower()
wheels[0].data.materials[0].name = "car_wheel"
zmin = min((o.matrix_world @ Vector(cc)).z for o in bpy.data.objects for cc in o.bound_box)
for o in bpy.data.objects: o.data.transform(Matrix.Translation((0, 0, -zmin)))
# the cabin: Body + Glass + Lamps joined (fix_interior finds the glass by material), then the slab out + seats in
bpy.ops.object.select_all(action="DESELECT")
for o in body: o.select_set(True)
bpy.context.view_layer.objects.active = body[0]; bpy.ops.object.join(); body[0].name = "Body"; body = [body[0]]
FLIP = Matrix.Rotation(math.pi, 4, "Z")               # fix_interior builds nose-to-+Y; this car's nose is −Y (a turn, not a mirror: the driver stays on the left)
body[0].data.transform(FLIP)
print("INTERIOR", HD.fix_interior(body[0]))
body[0].data.transform(FLIP)
for o in bpy.data.objects: o.data.transform(Matrix.Scale(SCALE, 4))

# PAINT: recolour only the gloss-paint texels (metal-rough map G≈0, B≈0 and a saturated albedo), keep the baked AO as luminance
m = bpy.data.materials["car_body"]
bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
alb = bsdf.inputs["Base Color"].links[0].from_node.image
mr = next(n for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image != alb).image
w, h = alb.size
A = np.empty(w * h * 4, np.float32); alb.pixels.foreach_get(A); A = A.reshape(h, w, 4)
M = np.empty(w * h * 4, np.float32); mr.pixels.foreach_get(M); M = M.reshape(h, w, 4)
paint = (M[..., 1] < 0.16) & (M[..., 2] < 0.06) & ((A[..., :3].max(-1) - A[..., :3].min(-1)) > 0.05)   # rough ≈ 0.1, no metal, tinted
lum = A[..., :3] @ np.array([0.2126, 0.7152, 0.0722])
ref = np.median(lum[paint])
col = np.array([int(PAINT[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])
shade = np.clip(lum / ref, 0.0, 1.25)[..., None]
A[..., :3] = np.where(paint[..., None], col[None, None, :] * shade, A[..., :3])
alb.pixels.foreach_set(A.ravel()); alb.update(); alb.pack()
print("PAINT texels %.1f %%  ref-lum %.3f" % (100.0 * paint.mean(), ref))
bpy.context.view_layer.update()
for o in bpy.data.objects:
    print("PART", o.name, len(o.data.polygons), "dims", tuple(round(v * 1.6, 2) for v in o.dimensions))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_yup=True, export_apply=True, export_image_format="AUTO")
