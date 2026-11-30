# xb7a-1116 (list 7A): MEASURE the crossbow model's tilt from its own geometry (not by eye): the PROD's long axis (PCA of the prod
# steel piece) must be the gun's X (right), the STOCK's long axis (PCA of the stock wood piece) its Z (muzzle −Z). Prints the
# rotation (Godot frame) that squares them, as a 3×3 for cuts.json "rotm", plus the residual angles before/after.
#   blender -b --factory-startup --python-exit-code 1 -P measure_tilt.py -- SRC.glb SCALE
import bpy, bmesh, sys, math, mathutils, numpy as np
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, SCALE = argv[0], float(argv[1])
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
def G(v): return (v[0], v[2], -v[1])
pieces = []
for o in bpy.data.objects:
    if o.type != "MESH": continue
    bm = bmesh.new(); bm.from_mesh(o.data); bm.transform(o.matrix_world); bm.faces.ensure_lookup_table()
    seen = set()
    for f in bm.faces:
        if f.index in seen: continue
        st = [f]; seen.add(f.index); vs = set()
        while st:
            q = st.pop()
            for v in q.verts: vs.add(v.index)
            for e in q.edges:
                for n in e.link_faces:
                    if n.index not in seen: seen.add(n.index); st.append(n)
        mat = o.data.materials[f.material_index].name if o.data.materials else ""
        bm.verts.ensure_lookup_table()
        P = np.array([G(bm.verts[i].co) for i in vs]) * SCALE
        P[:, 0] *= -1; P[:, 2] *= -1                       # cuts.json rot [Y,180]
        pieces.append((mat, P))
    bm.free()
def ext(P): return (P.max(0) - P.min(0)).max()
steel = sorted([p for m, p in pieces if m == "Steel"], key=lambda P: -ext(P))
wood = sorted([p for m, p in pieces if m == "Wood"], key=lambda P: -len(P))
rope = [p for m, p in pieces if m == "Rope"]
def pca(P):
    c = P.mean(0); w, V = np.linalg.eigh(np.cov((P - c).T)); return V[:, np.argmax(w)], c
prod = steel[0]; stock = wood[0]
ax_p, cp = pca(prod); ax_s, cs = pca(stock)
# the string's two tips (the rope ends farthest out) give the prod's chord independent of its curve
R_all = np.vstack(rope); L = R_all[np.argmin(R_all[:, 0])]; Rt = R_all[np.argmax(R_all[:, 0])]
chord = (Rt - L) / np.linalg.norm(Rt - L)
if ax_p[0] < 0: ax_p = -ax_p
if ax_s[2] > 0: ax_s = -ax_s                               # muzzle = −Z
print("PRODPCA", np.round(ax_p, 4), "CHORD", np.round(chord, 4), "STOCKPCA", np.round(ax_s, 4), "dot", round(float(ax_p @ ax_s), 4))
X = chord
F = ax_s - X * (X @ ax_s); F /= np.linalg.norm(F)          # forward (muzzle)
Z = -F; Y = np.cross(Z, X); Y /= np.linalg.norm(Y)
Rm = np.vstack([X, Y, Z])                                  # rows: model axes → new frame (v' = Rm v)
print("ROTM", [[round(float(x), 5) for x in r] for r in Rm])
pitch = math.degrees(math.asin(-F[1] if False else F[1])); roll = math.degrees(math.atan2(X[1], X[0])); yaw = math.degrees(math.atan2(-F[0], -F[2]))
print("TILT forward.y→pitch %.2f deg (−=nose down)  chord roll %.2f deg  yaw %.2f deg" % (pitch, roll, yaw))
for nm, P in (("prod", prod), ("stock", stock), ("rope", R_all)):
    Q = P @ Rm.T
    print("AFTER", nm, np.round(Q.min(0), 4), np.round(Q.max(0), 4))
