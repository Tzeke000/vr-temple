# xb7a-1116: ORTHO STILLS of the cut crossbow (props/crossbow) in the game's frame, to CHECK the squaring + the mechanism geometry:
#   side + top: the model, the string AT REST (green) and COCKED on the nut (red), the arrow on the rail (props/arrow, nock at the nut),
#   a horizontal + a vertical reference line through the origin;  hang: the FRONTIER board (grey), lip, peg, bin, label block, the
#   crossbow flat on its peg (front view + a side section). Numbers are scripts/crossbow.gd / scripts/armory.gd's (passed in argv).
#   blender -b --factory-startup --python-exit-code 1 -P stills.py -- CROSSBOW.glb ARROW.glb OUTDIR
import bpy, sys, math, mathutils, os
argv = sys.argv[sys.argv.index("--") + 1:]
XB, AR, OUT = argv[0], argv[1], argv[2]
def B(g): return mathutils.Vector((g[0], -g[2], g[1]))           # Godot → blender
TIP_L, TIP_R = (-0.462, 0.052, -0.222), (0.462, 0.052, -0.222)
REST_Z, LATCH_Z, STRING_Y, RAIL_Y, ALEN = -0.222, -0.108, 0.058, 0.062, 0.78
bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.color_type = "TEXTURE"
sc.display.shading.light = "FLAT"
sc.render.resolution_x = 900; sc.render.resolution_y = 450
W = bpy.data.worlds.new("w"); W.color = (0.12, 0.12, 0.14); sc.world = W
def mat(name, rgb):
    m = bpy.data.materials.new(name); m.diffuse_color = (*rgb, 1); return m
def rod(a, b, r, m, name):
    a, b = B(a), B(b); d = b - a
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=d.length, location=(a + b) / 2, vertices=8)
    o = bpy.context.active_object; o.name = name
    o.rotation_mode = "QUATERNION"; o.rotation_quaternion = mathutils.Vector((0, 0, 1)).rotation_difference(d.normalized())
    o.data.materials.append(m); o.color = (*m.diffuse_color[:3], 1); return o
def box(size_g, at_g, m, name):
    bpy.ops.mesh.primitive_cube_add(size=1, location=B(at_g)); o = bpy.context.active_object; o.name = name
    o.scale = (size_g[0], size_g[2], size_g[1]); o.data.materials.append(m); return o
def imp(path):
    before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=path); return [o for o in bpy.data.objects if o not in before]
green, red, yel, grey, wood, white = mat("g", (0.1, 0.9, 0.2)), mat("r", (0.95, 0.15, 0.1)), mat("y", (1, 0.85, 0.1)), mat("gr", (0.45, 0.45, 0.48)), mat("w", (0.5, 0.36, 0.24)), mat("wh", (0.9, 0.9, 0.9))
xb = imp(XB)
rod(TIP_L, (0, STRING_Y, REST_Z), 0.003, green, "rest_l"); rod(TIP_R, (0, STRING_Y, REST_Z), 0.003, green, "rest_r")
rod(TIP_L, (0, STRING_Y, LATCH_Z), 0.003, red, "cock_l"); rod(TIP_R, (0, STRING_Y, LATCH_Z), 0.003, red, "cock_r")
arrow = imp(AR)                                                          # arrow.glb: nock +Y, tip −Y (Godot) → turned: tip −Z
for o in arrow:
    if o.parent is None:
        o.matrix_world = mathutils.Matrix.Translation(B((0, RAIL_Y, LATCH_Z - ALEN * 0.5))) @ mathutils.Matrix.Rotation(math.radians(90), 4, "X") @ o.matrix_world
rod((-0.6, 0, 0), (0.6, 0, 0), 0.0015, yel, "refx"); rod((0, 0, -1.0), (0, 0, 0.4), 0.0015, yel, "refz")
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = "ORTHO"
def shot(name, loc_g, rot, scale, c_g):
    cam.data.ortho_scale = scale; cam.location = B(c_g) + mathutils.Vector(loc_g); cam.rotation_euler = rot
    sc.render.filepath = os.path.join(OUT, name + ".png"); bpy.ops.render.render(write_still=True)
shot("xb_side", (5, 0, 0), (math.pi / 2, 0, math.pi / 2), 1.35, (0, 0, -0.33))          # from +X: muzzle (−Z) to the right
shot("xb_top", (0, 0, 5), (0, 0, math.pi / 2), 1.35, (0, 0, -0.33))                      # from +Y: muzzle to the right, +X down
# ── the hang: rack frame (x across, y up, z out of the board); the crossbow turned 180° about Y, butt plug at XB_SLOT on the board
for o in [o for o in bpy.data.objects if o.name.startswith(("rest_", "refx", "refz"))]: bpy.data.objects.remove(o, do_unlink=True)
for o in arrow: o.hide_render = True
SLOT = (0.55, 0.80); BUTT_Z = 0.2889; HOOK = 0.012
place = mathutils.Matrix.Translation(B((SLOT[0], SLOT[1], HOOK + BUTT_Z))) @ mathutils.Matrix.Rotation(math.pi, 4, "Z")   # Godot Y = blender Z
for o in list(bpy.data.objects):
    if o.type == "MESH" and o not in arrow and o.parent is None and not o.name.startswith("rack_"): o.matrix_world = place @ o.matrix_world
box((2.4, 2.1, 0.04), (0, 1.15, -0.02), grey, "rack_board")
box((2.2, 0.03, 0.06), (0, 0.60, 0.03), grey, "rack_lip")
box((0.05, 0.03, 0.18), (SLOT[0], SLOT[1] + 0.0049 - 0.001 - 0.015, 0.09), wood, "rack_peg")
box((2.7, 0.1, 0.5), (0, 0.05, 0.1), grey, "rack_plinth")
for k, (sz, at) in enumerate([((0.24, 0.02, 0.18), (1.0, 0.11, 0.22)), ((0.24, 0.24, 0.015), (1.0, 0.22, 0.13)), ((0.24, 0.24, 0.015), (1.0, 0.22, 0.31)), ((0.015, 0.24, 0.18), (0.88, 0.22, 0.22)), ((0.015, 0.24, 0.18), (1.12, 0.22, 0.22))]):
    box(sz, at, wood, "rack_bin%d" % k)
for k in range(4): rod((0.92 + k * 0.053, 0.12, 0.17), (0.92 + k * 0.053, 0.90, 0.17), 0.005, yel, "rack_arrow%d" % k)
box((0.81, 0.24, 0.005), (-0.55, 0.89, 0.065), white, "rack_label_title"); box((1.12, 0.17, 0.005), (-0.55, 0.815, 0.066), white, "rack_label_sub")
box((1.42, 0.17, 0.005), (0.2185, 1.135, 0.065), white, "rack_label_double")
shot("xb_hang_front", (0, -5, 0), (math.pi / 2, 0, 0), 2.7, (0, 1.0, 0.3))               # from +Z (the room)
shot("xb_hang_side", (5, 0, 0), (math.pi / 2, 0, math.pi / 2), 1.4, (0.55, 0.75, 0.45))   # from +X: the board on the left
