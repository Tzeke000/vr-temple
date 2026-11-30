# SONIC CANNON (Aurelion Defense Division) — made by Iris, CC0. Two-handed, 0.82 m, muzzle -Z, up +Y, origin = the rear grip.
# Writes glTF coords directly (export_yup=False): X right, Y up, -Z = muzzle.
import bpy, bmesh, math, sys
from mathutils import Matrix, Vector
out=sys.argv[sys.argv.index("--")+1:][0]
bpy.ops.wm.read_factory_settings(use_empty=True)
def mat(name, col, metal=0.0, rough=0.5, emit=None, es=0.0):
    m=bpy.data.materials.new(name); m.use_nodes=True; b=m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value=(*col,1); b.inputs["Metallic"].default_value=metal; b.inputs["Roughness"].default_value=rough
    if emit: b.inputs["Emission Color"].default_value=(*emit,1); b.inputs["Emission Strength"].default_value=es
    return m
SHELL=mat("aurelion_white",(0.82,0.83,0.86),0.0,0.35); DARK=mat("graphite",(0.05,0.05,0.06),0.6,0.4)
GLOW=mat("sonic_cyan",(0.1,0.6,0.7),0.0,0.2,(0.2,0.9,1.0),4.0); GOLD=mat("aurelion_gold",(0.8,0.6,0.25),1.0,0.3)
bm=bmesh.new(); mats=[SHELL,DARK,GLOW,GOLD]
def add(geom_fn, mi, M):
    t=bmesh.new(); geom_fn(t); bmesh.ops.transform(t, matrix=M, verts=t.verts)
    for f in t.faces: f.material_index=mi
    me=bpy.data.meshes.new("t"); t.to_mesh(me); t.free(); bm.from_mesh(me); bpy.data.meshes.remove(me)
def cyl(r1,r2,d,seg=24):
    return lambda t: bmesh.ops.create_cone(t, cap_ends=True, segments=seg, radius1=r1, radius2=r2, depth=d)
def box(x,y,z):
    return lambda t: bmesh.ops.create_cube(t, size=1.0, matrix=Matrix.Diagonal((x,y,z,1)))
along=Matrix.Rotation(math.radians(90),4,'X')       # cone axis Z(blender local) stays Z: we build directly in glTF coords; cylinder axis = Z
T=Matrix.Translation
# main body: a tube from z=+0.10 (rear) to z=-0.42
add(cyl(0.055,0.055,0.52), 0, T((0,0.07,-0.16)))
# rear cap + emitter coil rings (gold) along the body
add(cyl(0.06,0.045,0.04), 1, T((0,0.07,0.12)))
for i,z in enumerate([-0.05,-0.12,-0.19,-0.26,-0.33]):
    add(cyl(0.064,0.064,0.014), 3 if i%2==0 else 2, T((0,0.07,z)))
# the horn: a flared dish at the muzzle (sound projector), radius 0.07 -> 0.15 over 0.22 m
add(cyl(0.065,0.15,0.22,32), 1, T((0,0.07,-0.53)))
for r,z in [(0.145,-0.638),(0.10,-0.63),(0.055,-0.62)]:      # glowing concentric rings inside the mouth
    add(cyl(r,r,0.008,32), 2, T((0,0.07,z)))
add(cyl(0.03,0.03,0.03), 1, T((0,0.07,-0.61)))                  # the transducer nub
# rear pistol grip (origin) + trigger guard, front vertical grip
add(box(0.032,0.12,0.045), 1, T((0,-0.03,0.0)) @ Matrix.Rotation(math.radians(-15),4,'X'))
add(box(0.012,0.012,0.06), 1, T((0,0.0,-0.05)))
add(box(0.03,0.11,0.04), 1, T((0,-0.025,-0.30)))
# top carry rail + an Aurelion-white fin
add(box(0.02,0.02,0.36), 3, T((0,0.135,-0.16)))
add(box(0.01,0.05,0.16), 0, T((0,0.15,0.02)))
# shoulder pad behind
add(box(0.05,0.10,0.06), 1, T((0,0.05,0.16)))
me=bpy.data.meshes.new("sonic_cannon"); bm.to_mesh(me); bm.free()
for m in mats: me.materials.append(m)
for p in me.polygons: p.use_smooth=False
ob=bpy.data.objects.new("sonic_cannon",me); bpy.context.scene.collection.objects.link(ob)
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_yup=False)
print("TRIS", sum(len(p.vertices)-2 for p in me.polygons))
