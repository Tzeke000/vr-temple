# make_bolt.py — derive the crossbow BOLT (props/bolt/bolt.glb) from the target arrow (props/arrow/arrow.glb), headless Blender 5.2:
#   blender -b --factory-startup --python-exit-code 1 -P make_bolt.py -- <arrow.glb> <out bolt.glb>
# (lb7a-1116, list 7A) A crossbow shoots a SHORT, thick bolt with short vanes — not the bow's 0.78 m arrow (xb7a: it overhung the
# stirrup by 36 cm and its vanes sank 1.5 cm into the stock). Same mesh + textures (Zeke's Meshy arrow), vertices remapped along the
# shaft (Godot frame: nock +Y, tip −Y; glTF import in Blender = Z up, so the shaft runs along Blender Z):
#   head  y ≤ HEAD_Y   kept as-is (the bodkin point), shifted up to its new place
#   shaft HEAD_Y..FL_Y compressed to SHAFT_NEW and thickened ×SHAFT_R_K (a bolt is stockier than an arrow)
#   vanes y ≥ FL_Y     compressed ×FL_K along the shaft, and their reach past the shaft ×VANE_K (short bolt vanes); then FLATTENED
#                      to lie LEFT/RIGHT of the shaft (their up/down part ×FLAT) — on the crossbow's rail the bolt's local z is vertical
#                      (crossbow.gd turns it 90° about X), so no vane reaches below the shaft into the stock (xb7a: the arrow's X vanes
#                      sank 1.5 cm into it). The classic 2-fin bolt silhouette.
# Result: 0.38 m overall, still centred on its origin (nock +0.19, tip −0.19).
import bpy, sys, math
argv = sys.argv[sys.argv.index("--") + 1:]
SRC, OUT = argv[0], argv[1]
LEN0, LEN1 = 0.78, 0.38
HEAD_Y, FL_Y = -0.26, 0.19             # the arrow's head / fletching starts (arrow.glb.hulls.json, arrow_item.gd ARROW_PRIMS)
SHAFT_R = 0.008                        # past this radius = a vane
SHAFT_R_K, VANE_K = 1.3, 0.45
SHAFT_CORE = 0.0055                    # the bare shaft (r 5 mm) — thickened ×SHAFT_R_K; 5.5–8 mm (the nock, the vane roots) kept
FL_K = 0.5
FLAT = 0.2                             # a vane vertex's Godot-z (= Blender −y: vertical on the rail) × this
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=SRC)
head_len = HEAD_Y - (-LEN0 / 2)                    # 0.13
fl_len = (LEN0 / 2 - FL_Y) * FL_K                  # 0.10
shaft_new = LEN1 - head_len - fl_len               # 0.15
y_tip1 = -LEN1 / 2
def remap(y):
	if y <= HEAD_Y: return y_tip1 + (y - (-LEN0 / 2))
	if y <= FL_Y: return y_tip1 + head_len + (y - HEAD_Y) * shaft_new / (FL_Y - HEAD_Y)
	return y_tip1 + head_len + shaft_new + (y - FL_Y) * FL_K
n = 0; lo = 9; hi = -9; rmax = 0; vmax = 0
for ob in bpy.context.scene.objects:
	if ob.type != "MESH": continue
	mw = ob.matrix_world; mi = mw.inverted()
	for v in ob.data.vertices:
		w = mw @ v.co                                  # Blender world: Godot y = Blender z, Godot x = Blender x, Godot z = −Blender y
		y = w.z; rx, rz = w.x, w.y
		r = math.hypot(rx, rz)
		if r > 1e-6:
			rn = r * SHAFT_R_K if r <= SHAFT_CORE else (r if r <= SHAFT_R else SHAFT_R + (r - SHAFT_R) * VANE_K)   # thicken the bare shaft only (the 8 mm nock stays)
			if y <= HEAD_Y: rn = r                     # the head keeps its shape
			rx, rz = rx * rn / r, rz * rn / r
			if r > SHAFT_R and y > HEAD_Y: rz *= FLAT        # (rz = Blender y = −Godot z)
		w.x, w.y, w.z = rx, rz, remap(y)
		v.co = mi @ w
		n += 1; lo = min(lo, w.z); hi = max(hi, w.z); rmax = max(rmax, math.hypot(w.x, w.y))
		if w.z > -LEN1 / 2 + head_len: vmax = max(vmax, abs(w.y))
	ob.name = ob.name.replace("arrow", "bolt"); ob.data.name = ob.data.name.replace("arrow", "bolt")
print("BOLT verts %d  y %.4f .. %.4f  rmax %.4f  behind-the-head vertical reach %.4f  (head %.3f shaft %.3f vanes %.3f)" % (n, lo, hi, rmax, vmax, head_len, shaft_new, fl_len))
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", export_image_format="AUTO")
