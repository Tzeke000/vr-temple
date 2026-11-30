# (b9rails-1123, list DK-9-2 / DK-9-3, Deploy 9B) headless Blender: build the rail attachments (the M16A4 itself: tools/m16model) from
# primitives — our own CC0 geometry, no downloaded model. Run: tools/b9rails/run.sh  (blender -b --factory-startup -P build.py -- OUTDIR)
#
# THE RAIL IS BUILT ONCE (picatinny(): MIL-STD-1913 profile, 10.0 mm slot pitch) and COPIED to every rail position — only its
# length + orientation change (Zeke 11-21 20:02 "build the rail once on the M16, then copy-paste it"). The copies are joined INTO the
# gun's Frame mesh with the gun's own material, so they read as machined into the receiver / handguard, never bolted on.
#
# Coordinates: every number below is in the GODOT gun frame (metres, −Z = the muzzle, +Y up, origin = the trigger, ABOVE the grip);
# g2b() turns them into Blender's (+Y forward, +Z up) so the glTF export lands back in Godot's frame. Dimensions: research doc
# /data/projects/vr_iris/research/b9rails_attachments_2026-11-24.md §2 (M16A4 + M1913 numbers, with sources).
import bpy, bmesh, sys, math, os
from mathutils import Vector, Matrix

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "/tmp/b9rails"

# ---- M1913 (Picatinny) profile, metres ----
RAIL_W = 0.0212        # top width 0.835 in
RAIL_H = 0.0094        # height above the mounting surface 0.370 in
SLOT_P = 0.0100        # slot pitch 0.394 in
SLOT_W = 0.0052        # slot width 0.206 in
SLOT_D = 0.0030        # slot depth 0.118 in
SPINE_W = 0.0156       # the neck under the dovetail flats

# ---- M16A4 (TM 9-1005-319-10 / FM 3-22.9 numbers; layout ours) ----
BORE_Y = 0.045         # bore axis above the trigger origin
RAIL_TOP = BORE_Y + 0.0302   # flat-top rail top 1.19 in over the bore (absolute co-witness height 1.41 in + 2.6 in iron line)
RAS_R = RAIL_TOP - RAIL_H - BORE_Y   # the M5 RAS quad rail's MOUNTING faces this far from the bore ⇒ every rail TOP sits 30.2 mm off the bore,
                                     # the top one level with the receiver rail (firearm.gd LAYOUT m16a4 "rails": d 0.0302)
Z_BUTT = 0.350         # butt plate (A2 stock, LOP 13.6 in to the trigger)
Z_UPPER_REAR = 0.078
Z_UPPER_FRONT = -0.118
Z_RAS_REAR = -0.125
Z_RAS_FRONT = -0.410   # rifle-length RAS ≈ 11.5 in
Z_FSB = -0.440         # front sight base on the gas block
Z_MUZZLE = -0.656      # 1006 mm overall: 20 in barrel + A2 compensator

def g2b(v):
    return Vector((v[0], -v[2], v[1]))

def mat(name, rgb, rough, metal):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    return m

def box(name, lo, hi, m, bevel=0.0012):
    """axis-aligned box between two GODOT corners"""
    a = g2b(lo); b = g2b(hi)
    c = (a + b) * 0.5; s = Vector((abs(b.x - a.x), abs(b.y - a.y), abs(b.z - a.z)))
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=c)
    o = bpy.context.active_object; o.name = name; o.scale = s
    bpy.ops.object.transform_apply(scale=True)
    if bevel > 0.0:
        md = o.modifiers.new("bv", "BEVEL"); md.width = min(bevel, min(s) * 0.45); md.segments = 2; md.limit_method = "ANGLE"
        bpy.ops.object.modifier_apply(modifier="bv")
    o.data.materials.append(m)
    return o

def profile(name, pts, hw, m, bevel=0.003):
    """a side PROFILE (GODOT (z, y) points, counter-clockwise seen from +X) extruded ±hw in x — stocks, grips, the magwell, the FSB"""
    me = bpy.data.meshes.new(name); bm = bmesh.new()
    L = [bm.verts.new(g2b((-hw, y, z))) for (z, y) in pts]; R = [bm.verts.new(g2b((hw, y, z))) for (z, y) in pts]
    bm.faces.new(L[::-1]); bm.faces.new(R)
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n; bm.faces.new((L[i], L[j], R[j], R[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    if bevel > 0.0:
        md = o.modifiers.new("bv", "BEVEL"); md.width = bevel; md.segments = 2; md.limit_method = "ANGLE"
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.ops.object.modifier_apply(modifier="bv")
    o.data.materials.append(m)
    return o

def cyl(name, r, z0, z1, m, at=(0.0, 0.0), r1=None, seg=28, axis="z"):
    """a cylinder along the GODOT z axis from z0 to z1 centred on (x, y) = at (r1: a cone's other end)"""
    depth = abs(z1 - z0); zc = (z0 + z1) * 0.5
    if r1 is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=seg, radius=r, depth=depth)
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=seg, radius1=r if z0 > z1 else r1, radius2=r1 if z0 > z1 else r, depth=depth)
    o = bpy.context.active_object; o.name = name
    o.rotation_euler = (math.radians(90.0), 0.0, 0.0)     # Blender Z → Blender −Y … then place
    bpy.ops.object.transform_apply(rotation=True)
    o.location = g2b((at[0], at[1], zc))
    bpy.ops.object.transform_apply(location=True)
    o.data.materials.append(m)
    return o

def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    o = bpy.context.active_object; o.name = name
    bpy.ops.object.shade_smooth_by_angle(angle=math.radians(35.0)) if hasattr(bpy.ops.object, "shade_smooth_by_angle") else None
    return o

# ---------- THE RAIL (built once) ----------
def picatinny(name, z_front, z_rear, m, xf=Matrix.Identity(4)):
    """one M1913 rail from z_front to z_rear (gun frame), its mounting surface at y 0, top at RAIL_H, then moved by `xf` (a GODOT-frame
    4×4: the rail's position + which way its top faces). Neck + dovetail flats + the cross-slot teeth every SLOT_P."""
    parts = []
    parts.append(box(name + "_neck", (-SPINE_W / 2, 0.0, z_front), (SPINE_W / 2, RAIL_H - SLOT_D - 0.0028, z_rear), m, 0.0006))
    parts.append(box(name + "_flat", (-RAIL_W / 2, RAIL_H - SLOT_D - 0.0028, z_front), (RAIL_W / 2, RAIL_H - SLOT_D, z_rear), m, 0.0008))
    n = int((z_rear - z_front) / SLOT_P)
    z0 = z_front + ((z_rear - z_front) - n * SLOT_P) * 0.5
    for i in range(n):                       # a tooth = the pitch minus one slot, the slot falls between teeth
        za = z0 + i * SLOT_P + SLOT_W * 0.5; zb = za + SLOT_P - SLOT_W
        parts.append(box(name + "_t%d" % i, (-RAIL_W / 2, RAIL_H - SLOT_D, za), (RAIL_W / 2, RAIL_H, zb), m, 0.0007))
    r = join(parts, name)
    # xf is in the GODOT frame: conjugate it into Blender's
    G2B = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
    r.data.transform(G2B @ xf @ G2B.inverted())
    return r

def rail_xf(slot, d, z=0.0):
    """the rail's frame: its mounting surface `d` from the bore axis on side `slot` (top / under / left / right) — +Y = outward"""
    ang = {"top": 0.0, "left": math.pi / 2, "under": math.pi, "right": -math.pi / 2}[slot]
    return Matrix.Translation(Vector((0.0, BORE_Y, 0.0))) @ Matrix.Rotation(ang, 4, "Z") @ Matrix.Translation(Vector((0.0, d, z)))

G2B = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))
def gxf(o, xf):
    """move an object's mesh by a GODOT-frame 4x4"""
    o.data.transform(G2B @ xf @ G2B.inverted())

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def export(path, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_yup=True, export_apply=True)
    print("WROTE", path)

# ---------- M16A4 ----------
# (m16model-1124) the primitive M16A4 that stood here is RETIRED: props/m16a4 is now the CC BY "low-poly FN M16A4" by D_U, cut by
# tools/m16model/cut_m16a4.py (Zeke's "guns must LOOK good" rule). This script builds only the rail attachments.

# ---------- ATTACHMENTS (sight frame: origin = the bottom of the rail clamp, +Y away from the rail, −Z forward) ----------
def clamp(m, L, w=0.026):
    """the rail clamp every attachment stands on: a jaw block over the rail + a cross-bolt knob (right side)"""
    return [box("jaw", (-w / 2, 0.0, -L / 2), (w / 2, 0.0085, L / 2), m, 0.0012),
            box("lip_l", (-w / 2, -0.0045, -L / 2), (-RAIL_W / 2 - 0.0004, 0.0, L / 2), m, 0.0008),
            box("lip_r", (RAIL_W / 2 + 0.0004, -0.0045, -L / 2), (w / 2, 0.0, L / 2), m, 0.0008),
            cyl("knob", 0.0045, -0.004, 0.004, m, at=(w / 2 + 0.003, 0.004), seg=12)]

def laser():
    clear(); m = mat("laser_body", (0.16, 0.15, 0.11), 0.7, 0.1); g = mat("laser_glass", (0.05, 0.02, 0.02), 0.1, 0.0)
    P = clamp(m, 0.030)
    P.append(box("body", (-0.016, 0.0085, -0.036), (0.016, 0.040, 0.030), m, 0.003))
    P.append(cyl("emitter", 0.0055, -0.036, -0.041, g, at=(0.0, 0.0245), seg=16))
    P.append(box("switch", (-0.006, 0.040, 0.010), (0.006, 0.044, 0.024), m, 0.001))
    export(os.path.join(OUT, "att_laser", "att_laser.glb"), [join(P, "Laser")])

def flashlight():
    clear(); m = mat("light_body", (0.03, 0.03, 0.03), 0.5, 0.4); g = mat("light_lens", (0.8, 0.8, 0.75), 0.05, 0.0)
    P = clamp(m, 0.032)
    P.append(box("riser", (-0.008, 0.0085, -0.012), (0.008, 0.012, 0.012), m, 0.001))
    P.append(cyl("tube", 0.0127, -0.050, 0.075, m, at=(0.0, 0.025)))
    P.append(cyl("bezel", 0.0175, -0.080, -0.050, m, at=(0.0, 0.025), r1=0.0128))
    P.append(cyl("lens", 0.0150, -0.0802, -0.0798, g, at=(0.0, 0.025)))
    P.append(cyl("tailcap", 0.0135, 0.075, 0.084, m, at=(0.0, 0.025), seg=16))
    export(os.path.join(OUT, "att_flashlight", "att_flashlight.glb"), [join(P, "Flashlight")])

def ridges(name, r, z0, z1, n, m, yc, depth=0.0008, at_x=0.0):
    """a KNURLED band: n raised rings along z0..z1 (power ring / eyepiece / turret grip read as machined, not a plain tube)"""
    P = []
    pitch = (z1 - z0) / n
    for i in range(n):
        za = z0 + i * pitch; P.append(cyl(name + "_k%d" % i, r + depth, za + pitch * 0.2, za + pitch * 0.8, m, at=(at_x, yc), seg=32))
    return P
def turret(name, m, mk, xf, h=0.020, r=0.0085):
    """an adjustment turret: a saddle boss, the knurled cap (12 grip ridges) and a white index line; built standing on +Y, then moved"""
    P = [cyl(name + "_boss", r * 0.8, -0.004, 0.0, m, at=(0.0, 0.0), seg=24)]
    P.append(cyl(name + "_cap", r, 0.0, h * 0.55, m, at=(0.0, 0.0), seg=28))
    P.append(cyl(name + "_top", r * 0.86, h * 0.55, h * 0.62, m, at=(0.0, 0.0), seg=28))
    for i in range(12):
        an = i * math.pi / 6.0
        rb = box(name + "_r%d" % i, (-0.0009, -0.0009, 0.0015), (0.0009, 0.0009, h * 0.53), m, 0.0)
        gxf(rb, Matrix.Rotation(an, 4, "Z") @ Matrix.Translation(Vector((r, 0.0, 0.0))))
        P.append(rb)
    P.append(box(name + "_idx", (-0.0006, r * 0.2, h * 0.62), (0.0006, r * 0.8, h * 0.625), mk, 0.0))
    o = join(P, name)
    gxf(o, xf @ Matrix.Rotation(math.radians(-90), 4, "X"))     # its +Z (built along the cylinder axis) → +Y, then placed
    return o
def rifle_scope(path, name, obj_z, obj_r, eye_z, eye_r, tube_r, yc, base, rings, turret_z, glass_rgb):
    """a rifle scope with real-looking detail (Zeke 11-24 "the 4x could use a little work"): rings with cap screws on a one-piece base,
    a 30 mm tube, the objective bell with a sunshade lip + COATED glass (a glint: near-mirror, tinted), a turret saddle with knurled
    elevation + windage caps and index lines, a magnification ring and a knurled eyepiece, the ocular glass recessed"""
    clear()
    m = mat("scope_body", (0.030, 0.031, 0.034), 0.42, 0.35)
    mk = mat("scope_mark", (0.85, 0.85, 0.82), 0.6, 0.0)
    gl = mat("scope_glass", glass_rgb, 0.02, 0.0)        # dark, glossy, dielectric: the sky's glint on coated glass
    P = []
    P.append(box("base", (-0.012, 0.0, base[0]), (0.012, 0.0065, base[1]), m, 0.0012))
    for zc in rings:
        P.append(box("ring_base", (-0.0125, 0.0, zc - 0.0095), (0.0125, yc - tube_r + 0.002, zc + 0.0095), m, 0.0015))
        P.append(cyl("ring", tube_r + 0.0035, zc - 0.0075, zc + 0.0075, m, at=(0.0, yc), seg=32))
        for sx in (-1, 1):
            P.append(box("ring_cap", (sx * (tube_r + 0.0015) - 0.003, yc - 0.0015, zc - 0.006), (sx * (tube_r + 0.0015) + 0.003, yc + 0.0015, zc + 0.006), m, 0.0008))
            P.append(cyl("ring_screw", 0.0017, zc - 0.0045, zc - 0.0035, mk if False else m, at=(sx * (tube_r + 0.0045), yc + 0.0005), seg=10))
    bell0 = obj_z + (obj_r - tube_r) * 2.2 + 0.012      # the bell's taper ends here
    P.append(cyl("tube", tube_r, bell0, eye_z - 0.040, m, at=(0.0, yc), seg=40))
    P.append(cyl("bell_taper", obj_r, obj_z + 0.012, bell0, m, at=(0.0, yc), r1=tube_r, seg=40))
    # the objective end is HOLLOW: the glass sits 8 mm down a bore in the bell (a boolean cut), so it reads as glass, not a lens cap
    bell = cyl("bell", obj_r, obj_z + 0.004, obj_z + 0.012, m, at=(0.0, yc), seg=40)
    lip = cyl("sunshade_lip", obj_r + 0.0008, obj_z, obj_z + 0.004, m, at=(0.0, yc), seg=40)
    for o in (bell, lip):
        cut = cyl("cut", obj_r - 0.0020, obj_z - 0.002, obj_z + 0.0080, m, at=(0.0, yc), seg=40)
        md = o.modifiers.new("cut", "BOOLEAN"); md.operation = "DIFFERENCE"; md.object = cut; md.solver = "EXACT"
        bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier="cut"); bpy.data.objects.remove(cut)
        P.append(o)
    P.append(cyl("obj_glass", obj_r - 0.0020, obj_z + 0.0080, obj_z + 0.0084, gl, at=(0.0, yc), seg=40))
    P.append(cyl("obj_retainer", obj_r - 0.0010, obj_z + 0.0074, obj_z + 0.0080, m, at=(0.0, yc), seg=40))
    # turret saddle + caps
    P.append(box("saddle", (-tube_r - 0.003, yc - 0.010, turret_z - 0.014), (tube_r + 0.003, yc + tube_r + 0.003, turret_z + 0.014), m, 0.004))
    P.append(turret("t_elev", m, mk, Matrix.Translation(Vector((0.0, yc + tube_r + 0.003, turret_z)))))
    P.append(turret("t_wind", m, mk, Matrix.Translation(Vector((tube_r + 0.003, yc, turret_z))) @ Matrix.Rotation(math.radians(-90), 4, "Z")))
    P.append(cyl("parallax", 0.0065, turret_z - 0.006, turret_z + 0.006, m, at=(0.0, yc), seg=20))
    # magnification ring + eyepiece
    P += ridges("power", tube_r + 0.002, eye_z - 0.040, eye_z - 0.026, 7, m, yc)
    P.append(cyl("power_ring", tube_r + 0.002, eye_z - 0.040, eye_z - 0.026, m, at=(0.0, yc), seg=40))
    P.append(box("power_mark", (-0.0007, yc + tube_r + 0.0025, eye_z - 0.036), (0.0007, yc + tube_r + 0.0032, eye_z - 0.030), mk, 0.0))
    P.append(cyl("eye_taper", eye_r, eye_z - 0.026, eye_z - 0.014, m, at=(0.0, yc), r1=tube_r + 0.002, seg=40))
    P += ridges("eye", eye_r, eye_z - 0.014, eye_z - 0.002, 6, m, yc, 0.0007)
    P.append(cyl("eyepiece", eye_r, eye_z - 0.014, eye_z, m, at=(0.0, yc), seg=40))
    P.append(cyl("eye_glass", eye_r - 0.0035, eye_z - 0.0030, eye_z - 0.0026, gl, at=(0.0, yc), seg=40))
    export(path, [join(P, name)])
def scope():
    # the 4x32 (envelope unchanged — gun_sight KINDS_B9 scope4 numbers): base z -0.055..0.035, objective z -0.125 r 21.5 mm, eyepiece
    # to z 0.095 r 19 mm, 30 mm tube at y 0.038, turrets at z -0.010
    rifle_scope(os.path.join(OUT, "att_scope", "att_scope.glb"), "Scope", -0.125, 0.0215, 0.095, 0.019, 0.015, 0.038, (-0.055, 0.035), (-0.040, 0.022), -0.010, (0.012, 0.035, 0.03))
def scope_short():
    # a SHORT 3x (compact, 15 cm): base z -0.035..0.035 (7 slots), objective z -0.075 r 17.5 mm, eyepiece to z 0.075 r 18 mm, tube y 0.034
    rifle_scope(os.path.join(OUT, "att_scope_short", "att_scope_short.glb"), "ScopeShort", -0.075, 0.0175, 0.075, 0.018, 0.015, 0.034, (-0.035, 0.035), (-0.024, 0.024), -0.002, (0.035, 0.025, 0.012))
def scope_long():
    # a LONG 8x50 (33 cm): base z -0.055..0.045 (10 slots), objective 50 mm (r 26 mm) at z -0.200, eyepiece to z 0.130 r 20 mm,
    # tube y 0.045 (high rings: the bell clears the rail by 19 mm)
    rifle_scope(os.path.join(OUT, "att_scope_long", "att_scope_long.glb"), "ScopeLong", -0.200, 0.026, 0.130, 0.020, 0.015, 0.045, (-0.055, 0.045), (-0.040, 0.030), -0.008, (0.015, 0.025, 0.045))
def peq():
    # a PEQ-style IR aiming laser box (generic, ours): 10 cm x 3.8 cm x 3.2 cm in FDE, a 3-slot clamp; front: the visible aim laser
    # (small) + the IR illuminator's focusing bezel (big); a mode dial on top, two activation buttons at the back, a battery cap on the side
    clear(); m = mat("peq_body", (0.33, 0.27, 0.18), 0.75, 0.05); d = mat("peq_dark", (0.03, 0.03, 0.03), 0.6, 0.2)
    g = mat("peq_glass", (0.05, 0.12, 0.06), 0.05, 0.5); gi = mat("peq_ir", (0.15, 0.03, 0.05), 0.05, 0.5)
    P = clamp(d, 0.032)
    P.append(box("body", (-0.019, 0.0085, -0.055), (0.019, 0.040, 0.045), m, 0.004))
    P.append(box("face", (-0.017, 0.011, -0.058), (0.017, 0.038, -0.055), d, 0.002))
    P.append(cyl("aim_emitter", 0.0040, -0.0605, -0.058, d, at=(-0.009, 0.030), seg=16))
    P.append(cyl("aim_glass", 0.0030, -0.0607, -0.0603, g, at=(-0.009, 0.030), seg=16))
    P.append(cyl("ir_bezel", 0.0085, -0.064, -0.058, d, at=(0.006, 0.022), seg=24))
    P += ridges("ir_focus", 0.0085, -0.064, -0.059, 4, d, 0.022, 0.0006, at_x=0.006)
    P.append(cyl("ir_glass", 0.0068, -0.0645, -0.0641, gi, at=(0.006, 0.022), seg=24))
    t = cyl("dial", 0.0085, 0.0, 0.006, d, at=(0.0, 0.0), seg=20); gxf(t, Matrix.Translation(Vector((0.0, 0.040, 0.010))) @ Matrix.Rotation(math.radians(-90), 4, "X")); P.append(t)
    P.append(box("dial_mark", (-0.0006, 0.0459, 0.004), (0.0006, 0.0466, 0.010), mat("peq_mark", (0.85, 0.85, 0.8), 0.6, 0.0), 0.0))
    for bz in (0.030, 0.040):
        P.append(box("button", (-0.006, 0.040, bz - 0.0035), (0.006, 0.0435, bz + 0.0035), d, 0.001))
    P.append(cyl("battery", 0.0090, -0.040, 0.040, m, at=(0.019, 0.026), seg=24))
    P.append(cyl("battery_cap", 0.0095, 0.040, 0.047, d, at=(0.019, 0.026), seg=24))
    export(os.path.join(OUT, "att_peq", "att_peq.glb"), [join(P, "PEQ")])
def ubgl():
    # a compact 40 mm under-barrel launcher: clamp ±0.05, receiver −0.05..0.075 (trigger + guard hanging below), tube to z −0.19 — the
    # whole body (z −0.19..0.075, 26.5 cm) fits the M16A4's 27.7 cm RAS under rail: tube behind the FSB, receiver ahead of the magwell
    clear(); m = mat("ubgl_body", (0.04, 0.042, 0.04), 0.6, 0.35); p = mat("ubgl_poly", (0.03, 0.03, 0.03), 0.8, 0.0)
    P = clamp(m, 0.120, 0.030)     # (b9rails2) a 12-slot clamp: an M203-class quick-attach (Zeke: no 40 mm on a Deagle's 10-slot rail)
    P.append(box("receiver", (-0.020, 0.0085, -0.050), (0.020, 0.040, 0.075), m, 0.003))
    P.append(cyl("tube", 0.0255, -0.190, -0.005, m, at=(0.0, 0.0350)))
    P.append(cyl("bore", 0.0205, -0.1905, -0.1895, p, at=(0.0, 0.0350)))
    P.append(box("guard", (-0.004, 0.040, 0.020), (0.004, 0.072, 0.070), m, 0.0012))
    P.append(box("trig", (-0.003, 0.040, 0.040), (0.003, 0.062, 0.046), m, 0.0008))
    export(os.path.join(OUT, "att_ubgl", "att_ubgl.glb"), [join(P, "UBGL")])

for f in ([globals()[a] for a in sys.argv[sys.argv.index("--") + 2:]] if len(sys.argv) > sys.argv.index("--") + 2 else []):   # (attach9c-1124) NOTHING by default: the laser module + the 3x short are downloaded models now too (tools/attach9c/run.sh) — name a part to rebuild it into a scratch OUT. (attach9b-1124) the 4x / long scope / PEQ / light / 40 mm are downloaded models now (tools/attach9b/run.sh) — never overwrite them
    f()
