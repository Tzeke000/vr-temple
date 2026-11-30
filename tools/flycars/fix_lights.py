"""FLYING-CAR LIGHTS (vehicles-1105, Zeke 11-04: one flying car had headlight AND tail-light problems; it flew off before he
could say which). Every one of the 7 was rendered front + back, day + night (shot.gd flylight_<model>_<front|back>[_night]):
  GLIDER  its head- and tail-light GLOWS are cards with a glow atlas (white flare, red tail bar, fan blades on BLACK, no
          alpha channel) made for ADDITIVE blending — drawn alpha-blended at alpha 1 they were two BLACK boards sticking out
          of the nose and two big RED rectangles off the tail. The near model is fixed at import (props/flycars/
          flycar_import.gd: additive + unshaded); here the FAR copy (vertex-colour bake, past 70 m) loses those card faces.
  RAVEN   its "headlights" were the author's red emissive material (named Sophie_Shirt_Red, used front AND back): red
          head-lamps. The nose faces of it get a warm-white lamp material; the tail keeps its red.
  blender -b --factory-startup -P fix_lights.py -- <project>/props/flycars"""
import bpy, bmesh, sys, os
from mathutils import Vector

D = sys.argv[sys.argv.index("--") + 1]


def load(p):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=p)
    return [o for o in bpy.data.objects if o.type == "MESH"]


def save(p, obs):
    for o in bpy.data.objects:
        o.select_set(o in obs)
    bpy.context.view_layer.objects.active = obs[0]
    bpy.ops.export_scene.gltf(filepath=p, export_format="GLB", use_selection=True, export_apply=True, export_yup=True,
                              export_image_format="AUTO", export_vertex_color="ACTIVE")


# ---- the glider: card boxes from the near model's glow material, then cut them out of the far copy
obs = load(os.path.join(D, "glider.glb"))
boxes = []
for o in obs:
    gi = [i for i, m in enumerate(o.data.materials) if m and m.node_tree and any(
        n.type == "BSDF_PRINCIPLED" and n.inputs["Alpha"].is_linked for n in m.node_tree.nodes)]
    bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world)
    seen = set()
    for f0 in bm.faces:
        if f0.material_index not in gi or f0.index in seen: continue
        st = [f0]; vs = []; seen.add(f0.index)
        while st:
            f = st.pop(); vs += [v.co.copy() for v in f.verts]
            for e in f.edges:
                for g in e.link_faces:
                    if g.material_index in gi and g.index not in seen: seen.add(g.index); st.append(g)
        lo = Vector([min(v[i] for v in vs) - 0.02 for i in range(3)]); hi = Vector([max(v[i] for v in vs) + 0.02 for i in range(3)])
        boxes.append((lo, hi))
    bm.free()
print("[flylights] glider glow cards:", len(boxes))
far = load(os.path.join(D, "glider_far.glb"))
cut = 0
for o in far:
    bm = bmesh.new(); bm.from_mesh(o.data)
    W = o.matrix_world
    dead = [f for f in bm.faces if any(all(lo[i] <= (W @ v.co)[i] <= hi[i] for i in range(3) for v in f.verts) for lo, hi in boxes)]
    cut += len(dead)
    bmesh.ops.delete(bm, geom=dead, context="FACES"); bm.to_mesh(o.data); bm.free()
print("[flylights] glider far: cut %d card faces" % cut)
save(os.path.join(D, "glider_far.glb"), far)

# ---- the raven: the nose's red emissive → warm-white head-lamps
obs = load(os.path.join(D, "raven.glb"))
lamp = bpy.data.materials.new("Headlamp_Warm"); lamp.use_nodes = True
b = next(n for n in lamp.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
b.inputs["Base Color"].default_value = (1.0, 0.95, 0.85, 1.0); b.inputs["Emission Color"].default_value = (1.0, 0.93, 0.8, 1.0)
b.inputs["Emission Strength"].default_value = 2.0; b.inputs["Roughness"].default_value = 0.2
n_front = 0
for o in obs:
    me = o.data
    ys = [(o.matrix_world @ v.co).y for v in me.vertices]; L0, L1 = min(ys), max(ys)
    red = [i for i, m in enumerate(me.materials) if m and m.name in ("Sophie_Shirt_Red", "Sophie_Shoes")]
    if not red: continue
    me.materials.append(lamp); li = len(me.materials) - 1
    for p in me.polygons:                                   # Blender +Y = the nose (glTF −Z = Godot forward)
        if p.material_index in red and (o.matrix_world @ p.center).y > L0 + 0.62 * (L1 - L0):
            p.material_index = li; n_front += 1
print("[flylights] raven: %d nose faces red → warm white" % n_front)
save(os.path.join(D, "raven.glb"), obs)
