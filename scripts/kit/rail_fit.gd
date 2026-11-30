extends RefCounted
## RAIL FIT (b9rails2-1124, list DK-9-2, Deploy 9B — Zeke 11-24 08:5x): "ANY rail attachment fits ANY gun that has a rail, limited only by
## the rail LENGTH it needs vs the free rail on that gun … like real guns". ONE rule, no per-gun allow-lists:
##   an attachment kind declares its FOOTPRINT — the faces it mounts on (gun_sight KINDS "slots": a scope only on top, a laser/light on any
##   face, the 40 mm only under) + the rail length its clamp needs ("fit" z-range ⇒ rail_slots) — and its real VOLUMES ("parts").
##   A gun rail declares its measured length / slots (LAYOUT rail "z", "spans", "slot0", "pitch" — tools/b9rails2/rail_scan.gd profiles).
##   It may sit at a detent iff (1) its clamp lies on the rail's free span, (2) NOTHING of the gun's own model is inside its parts there
##   (sight towers, the front sight base, a trigger guard — measured on the MESH, the M16A4's folding leaf counted folded where the gun
##   folds it), (3) its parts don't overlap any attachment already on the gun (gun_sight.rail_detents, live).
## (1)+(2) depend only on the model + the declarations ⇒ BAKED per gun × rail × kind into data/firearms/rail_fit.json by
## tools/railfit_bake.gd (a 45k-vertex model is ~0.3 s of GDScript — never at runtime). GUARDS: harness unit/b9rails_unit F1–F4
## (the matrix, the table = the live mesh rule, the control, overlap).
const TABLE := "res://data/firearms/rail_fit.json"
const TOL := 0.001                   ## a vertex this close inside a part's face doesn't count (the clamp sits ON the rail's top face)
const SURF := 0.002                  ## …and the rail's own top (+2 mm: the 7B rail-fit tolerance, unit s7b R2) is the clamp's floor

static func rail_xf(slot: String, bore_y: float, d: float) -> Transform3D:
	var ang: float = {"top": 0.0, "left": PI * 0.5, "under": PI, "right": -PI * 0.5}.get(slot, 0.0)
	var b := Basis(Vector3.BACK, ang)
	return Transform3D(b, Vector3(0, bore_y, 0) + b * Vector3(0, d, 0))

## every rail a LAYOUT entry declares: [{name, slot, xf (gun frame), spans, pitch, slot0, copies}] — "rail" (the top one) first
static func gun_rails(L: Dictionary) -> Array:
	var out: Array = []
	if L.has("rail"):
		var R: Dictionary = L.rail
		out.append({"name": "Rail", "slot": "top", "xf": Transform3D(Basis(), Vector3(0, float(R.y), 0)), "spans": R.get("spans", [R.z]),
			"pitch": float(R.get("pitch", 0.01)), "slot0": float(R.get("slot0", NAN)), "z": R.z})
	for E in L.get("rails", []):
		out.append({"name": str(E.name), "slot": str(E.slot), "xf": rail_xf(str(E.slot), float(E.bore_y), float(E.d)), "spans": E.get("spans", [E.z]),
			"pitch": float(E.get("pitch", 0.01)), "slot0": float(E.get("slot0", NAN)), "z": E.z})
	return out

## a rail's length in SLOTS (its declared clear length ÷ its pitch) — what the report / matrix print
static func rail_slots(R: Dictionary) -> int:
	var n := 0.0
	for s in R.spans: n += (float(s[1]) - float(s[0])) / float(R.pitch)
	return int(floor(n + 0.25))

## how many attachments a rail can carry side by side (socket copies, firearm._build_more_rail): a long rail (≥ 12 slots: a RAS face)
## takes two (a light + a laser on one side, as real carbines carry them); the overlap rule decides if two really fit
static func rail_copies(R: Dictionary) -> int:
	return 2 if rail_slots(R) >= 12 else 1

## an attachment kind's real volumes (its "parts", else its coarse "body" box) — [[lo, hi], …] in its own frame
static func parts_of(KD: Dictionary) -> Array:
	return KD.get("parts", [KD.body])

## the rail length its clamp needs, in slots of `pitch`
static func needs_slots(fit: Array, pitch := 0.01) -> int:
	return int(ceil((float(fit[1]) - float(fit[0])) / pitch - 0.05))

## (m16model-1124) the M16A4's flip-up rear sight lays flat while a top-rail attachment reaches back past its from_z
static func fold_needed(Lx: Dictionary, z_seat: float, body_zmax: float) -> bool:
	return Lx.has("fold") and z_seat + body_zmax > float(Lx.fold.from_z)

## ═══ the model's vertices (gun frame) ═══
## skip = a node left out (the folding leaf), only = just that node
static func model_verts(path: String, skip := "", only := "") -> PackedVector3Array:
	var out := PackedVector3Array()
	var ps = load(path)
	if ps == null: return out
	var root: Node3D = ps.instantiate()
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var n: Node = it[0]; var xf: Transform3D = it[1]
		for c in n.get_children():
			var cx: Transform3D = xf * (c as Node3D).transform if c is Node3D else xf
			var cn := str(c.name)
			if c is MeshInstance3D and (c as MeshInstance3D).mesh and (skip == "" or cn != skip) and (only == "" or cn == only):
				var m: Mesh = (c as MeshInstance3D).mesh
				for si in m.get_surface_count():
					for v in (m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX] as PackedVector3Array): out.append(cx * v)
			stack.append([c, cx])
	root.free()
	return out

static func _node_xf(path: String, name: String) -> Transform3D:
	var ps = load(path)
	if ps == null: return Transform3D()
	var root: Node3D = ps.instantiate()
	var nd := root.find_child(name, true, false) as Node3D
	var xf: Transform3D = nd.transform if nd else Transform3D()
	root.free()
	return xf

## the model's SURFACE as points (gun frame): every triangle sampled on a barycentric grid ≤ `step` apart (+ its corners). A vertex test
## alone misses a big low-poly face crossing an attachment with no vertex inside it (a sight tower's flat side) — what you SEE is the surface.
static func model_points(path: String, skip := "", only := "", step := 0.003) -> PackedVector3Array:
	var out := PackedVector3Array()
	var ps = load(path)
	if ps == null: return out
	var root: Node3D = ps.instantiate()
	var stack: Array = [[root, Transform3D()]]
	while not stack.is_empty():
		var it: Array = stack.pop_back(); var n: Node = it[0]; var xf: Transform3D = it[1]
		for c in n.get_children():
			var cx: Transform3D = xf * (c as Node3D).transform if c is Node3D else xf
			var cn := str(c.name)
			if c is MeshInstance3D and (c as MeshInstance3D).mesh and (skip == "" or cn != skip) and (only == "" or cn == only):
				var f: PackedVector3Array = (c as MeshInstance3D).mesh.get_faces()
				for i in range(0, f.size(), 3):
					var a: Vector3 = cx * f[i]; var b: Vector3 = cx * f[i + 1]; var cc: Vector3 = cx * f[i + 2]
					var k: int = clampi(int(ceil(maxf(a.distance_to(b), maxf(b.distance_to(cc), cc.distance_to(a))) / step)), 1, 400)
					for u in k + 1:
						for v in k + 1 - u:
							out.append(a + (b - a) * (float(u) / k) + (cc - a) * (float(v) / k))
			stack.append([c, cx])
	root.free()
	return out

## {"body": surface points without the folding leaf, "up": the leaf upright, "fold": the leaf folded} (gun frame)
static func gun_geometry(L: Dictionary) -> Dictionary:
	var fnode: String = str(L.get("fold", {}).get("node", ""))
	var g := {"body": model_points(str(L.glb), fnode), "up": PackedVector3Array(), "fold": PackedVector3Array()}
	if fnode != "":
		g.up = model_points(str(L.glb), "", fnode)
		var hx: Transform3D = _node_xf(str(L.glb), fnode)
		var fx: Transform3D = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(float(L.fold.deg))), hx.origin) * hx.affine_inverse()
		var fd := PackedVector3Array()
		for q in g.up: fd.append(fx * q)
		g.fold = fd
	return g

## THE MESH RULE for one rail × one kind: the span detents (1) where no gun vertex is inside the kind's parts (2). → [ok detents, why-not
## list for the rejected ones (first 3)]. `geo` = gun_geometry(L); `lift` = a test offset of the rail along its normal (guard controls).
static func clear_detents(L: Dictionary, R: Dictionary, KD: Dictionary, fit: Array, geo: Dictionary, lift := 0.0) -> Array:
	var RS = load("res://scripts/rail_socket.gd")
	var ds: Array = RS.detents_spans(R.spans, float(fit[0]), float(fit[1]), float(R.pitch), float(R.slot0))
	if ds.is_empty(): return [[], ["rail too short: needs %d slots, has %d" % [needs_slots(fit, float(R.pitch)), rail_slots(R)]]]
	var xf: Transform3D = (R.xf as Transform3D) * Transform3D(Basis(), Vector3(0, lift, 0))
	var inv := xf.affine_inverse()
	var boxes: Array = parts_of(KD)
	var lo0 := Vector3(INF, INF, INF); var hi0 := Vector3(-INF, -INF, -INF)
	for bb in boxes:
		lo0 = lo0.min(bb[0] as Vector3); hi0 = hi0.max(bb[1] as Vector3)
	var z_lo: float = float(ds[0]) + lo0.z - 0.01; var z_hi: float = float(ds[-1]) + hi0.z + 0.01
	var near := _near(geo.body, inv, lo0, hi0, z_lo, z_hi)
	var near_up := _near(geo.up, inv, lo0, hi0, z_lo, z_hi)
	var near_fd := _near(geo.fold, inv, lo0, hi0, z_lo, z_hi)
	var ok: Array = []; var why: Array = []
	var top: bool = str(R.slot) == "top" and str(R.name) == "Rail"
	for z in ds:
		var folds: bool = top and fold_needed(L, float(z), float((KD.body[1] as Vector3).z))
		var n := _inside(near, boxes, float(z)) + _inside(near_fd if folds else near_up, boxes, float(z))
		if n == 0: ok.append(z)
		elif why.size() < 3: why.append("z %.4f: %d gun surface points inside" % [float(z), n])
	return [ok, why]

static func _near(vs: PackedVector3Array, inv: Transform3D, lo: Vector3, hi: Vector3, z_lo: float, z_hi: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for v in vs:
		var w: Vector3 = inv * v
		if w.x > lo.x and w.x < hi.x and w.y > -0.01 and w.y < hi.y and w.z > z_lo and w.z < z_hi: out.append(w)
	return out

static func _inside(vs: PackedVector3Array, boxes: Array, z: float) -> int:
	var n := 0
	for bb in boxes:
		var lo: Vector3 = (bb[0] as Vector3) + Vector3(TOL, 0.0, TOL); lo.y = maxf(lo.y, 0.0) + SURF
		var hi: Vector3 = (bb[1] as Vector3) - Vector3(TOL, TOL, TOL)
		for v in vs:
			var w: Vector3 = v - Vector3(0, 0, z)
			if w.x > lo.x and w.x < hi.x and w.y > lo.y and w.y < hi.y and w.z > lo.z and w.z < hi.z: n += 1
	return n

## the whole gun: {rail name: {kind: [detents]}} over every kind whose faces include that rail's face
static func bake_gun(L: Dictionary, GS) -> Dictionary:
	var geo := gun_geometry(L)
	var out := {}
	for R in gun_rails(L):
		var per := {}
		for k in GS.all_kinds():
			if not (str(R.slot) in GS.slots_of(k)): continue
			per[k] = clear_detents(L, R, GS.kind_def(k), GS.fit_of(k), geo)[0]
		out[R.name] = per
	return out

## the stamp a gun's baked rows were made under: its model's vertex count + its rail declarations + every kind's footprint and parts
static func stamp(L: Dictionary, GS, nverts: int) -> String:
	var s := "pts3mm|" + str(nverts) + "|" + str(L.get("rail", {})) + "|" + str(L.get("rails", [])) + "|" + str(L.get("fold", {}))
	for k in GS.all_kinds(): s += "|" + k + str(GS.slots_of(k)) + str(GS.fit_of(k)) + str(parts_of(GS.kind_def(k)))
	return s.md5_text()

## ═══ the table (read once) ═══
static var _table = null
static func table() -> Dictionary:
	if _table == null:
		_table = {}
		if FileAccess.file_exists(TABLE):
			var j = JSON.parse_string(FileAccess.get_file_as_string(TABLE))
			if j is Dictionary: _table = j
	return _table

## the baked detents of one gun's rail ({kind: [z…]}) — null = this gun isn't baked (the span-only rule applies, with a warning)
static func rail_table(gun_id: String, rail_name: String):
	var t: Dictionary = table()
	if not t.has(gun_id): return null
	return (t[gun_id] as Dictionary).get("rails", {}).get(rail_name, {})

## (3) two attachments' parts overlap (gun frame AABBs; a 90° turned box stays exact)? xa/xb = each one's pose in the gun frame
static func parts_overlap(KA: Dictionary, xa: Transform3D, KB: Dictionary, xb: Transform3D, tol := 0.0005) -> bool:
	for pa in parts_of(KA):
		var A: AABB = xa * AABB(pa[0], (pa[1] as Vector3) - (pa[0] as Vector3))
		A = A.grow(-tol)
		for pb in parts_of(KB):
			var B: AABB = xb * AABB(pb[0], (pb[1] as Vector3) - (pb[0] as Vector3))
			if A.intersects(B.grow(-tol)): return true
	return false
